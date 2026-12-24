use crate::bridge::{
    encode_qr_login_uri, is_qr_login_uri, now_epoch_ms, parse_qr_login_uri, BridgeEngine,
    ExpectedSession, UiActivityEventPayload,
};
use crate::domain_coordinators::{
    extract_first_shared_in_app_route_url, extract_in_app_route_url,
    global_chat_read_coordinator, global_notification_read_coordinator, resolve_feature_url,
    ChatChannelSnapshotInput, NotificationOverlayItemInput, NotificationReadCoordinatorState,
};
use crate::ech_desktop;
use crate::host::{
    ensure_tokio_runtime_handle, global_core_host, register_tokio_handle, spawn_async,
    BoxHostFuture, CoreHostBackend, CoreHostHandle,
};
use crate::legacy::{
    load_or_migrate_state, normalize_discover_section_order, normalize_pinned_topics,
    normalize_theme_style, prune_read_floors_map, save_state, set_lindo_home_dir,
    snapshot_active_account_state, tauri_state_path, try_save_state_to_path, LocalDraftRecord,
    PersistedState, PinnedTopicRecord, UserPreferences, UserProfile, MAX_PERSISTED_READ_FLOORS,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::cell::Cell;
use std::collections::HashMap;
use crate::sync::SafeMutex;
use std::ffi::{c_char, c_void, CStr, CString};
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};

fn sanitize_cstring(s: &str) -> CString {
    if s.as_bytes().contains(&0) {
        CString::new(s.replace('\0', "")).unwrap_or_else(|_| CString::new("").unwrap())
    } else {
        CString::new(s).unwrap_or_else(|_| CString::new("").unwrap())
    }
}

fn sanitize_cstring_owned(mut s: String) -> CString {
    if s.as_bytes().contains(&0) {
        s = s.replace('\0', "");
    }
    CString::new(s).unwrap_or_else(|_| CString::new("").unwrap())
}

#[inline]
fn arg_i32_clamped(args: &Value, key: &str, default: i32) -> i32 {
    args.get(key)
        .and_then(Value::as_i64)
        .map(|v| v.clamp(i32::MIN as i64, i32::MAX as i64) as i32)
        .unwrap_or(default)
}

pub type LindoCoreEventCallback = extern "C" fn(
    user_ctx: *mut c_void,
    call_id: u64,
    event_or_error_utf8: *const c_char,
    payload_json_utf8: *const c_char,
);

pub type LindoCoreOpenUrlCallback =
    extern "C" fn(user_ctx: *mut c_void, url_utf8: *const c_char) -> i32;

struct SendUserCtx(*mut c_void);
unsafe impl Send for SendUserCtx {}
unsafe impl Sync for SendUserCtx {}

thread_local! {
    static IN_FFI_HOST_CALLBACK: Cell<usize> = const { Cell::new(0) };
}

pub(crate) fn is_in_ffi_host_callback() -> bool {
    IN_FFI_HOST_CALLBACK.with(|d| d.get() > 0)
}

struct FfiCallbacks {
    user_ctx: SendUserCtx,
    event_cb: LindoCoreEventCallback,
    open_url_cb: Option<LindoCoreOpenUrlCallback>,
    generation: u64,
    in_flight_by_gen: HashMap<u64, usize>,
}

enum ActiveCallSlot {
    Starting,
    CancelledBeforeStart,
    Running(tokio::task::AbortHandle),
}

static ACTIVE_CALL_SEQ: AtomicU64 = AtomicU64::new(1);

struct NativeFfiHost {
    callbacks: Mutex<FfiCallbacks>,
    callbacks_cvar: Condvar,
    active_calls: SafeMutex<HashMap<u64, (u64, ActiveCallSlot)>>,
    app_version: Option<String>,
    foreground_visible: AtomicBool,
    engine: Arc<BridgeEngine>,
}

struct InFlightFfiCallbackGuard<'a> {
    host: &'a NativeFfiHost,
    generation: u64,
}

impl Drop for InFlightFfiCallbackGuard<'_> {
    fn drop(&mut self) {
        IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get().saturating_sub(1)));
        let mut guard = self
            .host
            .callbacks
            .lock()
            .unwrap_or_else(|p| p.into_inner());
        if let Some(cnt) = guard.in_flight_by_gen.get_mut(&self.generation) {
            *cnt = cnt.saturating_sub(1);
            if *cnt == 0 {
                guard.in_flight_by_gen.remove(&self.generation);
                self.host.callbacks_cvar.notify_all();
            }
        }
    }
}

impl NativeFfiHost {
    fn invoke_callback_owned(
        &self,
        call_id: u64,
        event_or_error: Option<&str>,
        payload_json: String,
    ) {
        let evt_c = event_or_error.map(sanitize_cstring);
        let payload_c = sanitize_cstring_owned(payload_json);
        let evt_ptr = evt_c.as_ref().map_or(ptr::null(), |c| c.as_ptr());
        let (cb, ctx, _guard) = {
            let mut guard = self.callbacks.lock().unwrap_or_else(|p| p.into_inner());
            let gen = guard.generation;
            *guard.in_flight_by_gen.entry(gen).or_insert(0) += 1;
            IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get().saturating_add(1)));
            (
                guard.event_cb,
                guard.user_ctx.0,
                InFlightFfiCallbackGuard {
                    host: self,
                    generation: gen,
                },
            )
        };
        cb(ctx, call_id, evt_ptr, payload_c.as_ptr());
    }
}

impl CoreHostBackend for NativeFfiHost {
    fn emit_json(&self, event: &str, payload: Value) {
        let text = serde_json::to_string(&payload).unwrap_or_else(|_| "null".to_string());
        self.invoke_callback_owned(0, Some(event), text);
    }

    fn open_external_url(&self, url: &str) -> Result<(), String> {
        let (open_url_cb, ctx, _guard) = {
            let mut guard = self.callbacks.lock().unwrap_or_else(|p| p.into_inner());
            let Some(cb) = guard.open_url_cb else {
                return Err("未配置系统浏览器打开回调".to_string());
            };
            let gen = guard.generation;
            *guard.in_flight_by_gen.entry(gen).or_insert(0) += 1;
            IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get().saturating_add(1)));
            (
                cb,
                guard.user_ctx.0,
                InFlightFfiCallbackGuard {
                    host: self,
                    generation: gen,
                },
            )
        };
        let url_c = CString::new(url).map_err(|_| "无效的授权链接".to_string())?;
        let rc = open_url_cb(ctx, url_c.as_ptr());
        if rc == 0 {
            Ok(())
        } else {
            Err("无法打开系统浏览器，请使用站内登录或跨端扫码登录".to_string())
        }
    }

    fn is_main_window_visible(&self) -> bool {
        self.foreground_visible.load(Ordering::Acquire)
    }

    fn app_version(&self) -> Option<String> {
        self.app_version.clone()
    }

    fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
        Some(Arc::clone(&self.engine))
    }

    fn native_webview_call(
        &self,
        method: &str,
        params: Value,
        timeout_secs: u64,
    ) -> BoxHostFuture<'static, Result<Value, String>> {
        let method = method.to_owned();
        Box::pin(async move {
            crate::host_webview_ffi::dispatch_webview_command(&method, params, timeout_secs).await
        })
    }
}

static NATIVE_FFI_HOST: OnceLock<Arc<NativeFfiHost>> = OnceLock::new();
static START_INIT_LOCK: SafeMutex<()> = SafeMutex::new(());

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct FfiAccountSummary {
    profile: UserProfile,
    needs_login: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct FfiBootstrapState {
    current_user: Option<UserProfile>,
    expired_username: Option<String>,
    unread_notifications: i32,
    saved_accounts: Vec<FfiAccountSummary>,
    preferences: UserPreferences,
    read_floors: HashMap<String, i32>,
    drafts: HashMap<String, LocalDraftRecord>,
    guest_drafts: HashMap<String, LocalDraftRecord>,
    pinned_topics: Vec<PinnedTopicRecord>,
}

impl From<&PersistedState> for FfiBootstrapState {
    fn from(state: &PersistedState) -> Self {
        Self {
            current_user: state.current_user.clone(),
            expired_username: state.expired_username.clone(),
            unread_notifications: state.unread_notifications,
            saved_accounts: state
                .saved_accounts
                .iter()
                .map(|a| FfiAccountSummary {
                    profile: a.profile.clone(),
                    needs_login: a.needs_login,
                })
                .collect(),
            preferences: state.preferences.clone(),
            read_floors: state.read_floors.clone(),
            drafts: state.drafts.clone(),
            guest_drafts: state.guest_drafts.clone(),
            pinned_topics: state.pinned_topics.clone(),
        }
    }
}

fn cstr_to_string(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .ok()
        .map(|s| s.to_string())
}

fn optional_cstr_checked(ptr: *const c_char) -> Result<Option<String>, ()> {
    if ptr.is_null() {
        return Ok(None);
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map(|s| Some(s.to_string()))
        .map_err(|_| ())
}

#[no_mangle]
pub extern "C" fn lindo_core_start(
    app_data_dir_utf8: *const c_char,
    app_version_utf8: *const c_char,
    user_ctx: *mut c_void,
    event_cb: Option<LindoCoreEventCallback>,
    open_url_cb: Option<LindoCoreOpenUrlCallback>,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let Some(event_cb) = event_cb else {
            return -1;
        };
        // Reject re-entrant calls from inside ANY active FFI host or WebView callback BEFORE
        // acquiring START_INIT_LOCK so cross-domain quiesce can never deadlock.
        if is_in_ffi_host_callback() || crate::host_webview_ffi::is_in_webview_dispatch_callback() {
            return -4;
        }
        let _init_guard = START_INIT_LOCK.lock().unwrap();
        if let Some(existing) = NATIVE_FFI_HOST.get() {
            let mut guard = existing.callbacks.lock().unwrap_or_else(|p| p.into_inner());
            let prev_gen = guard.generation;
            guard.user_ctx = SendUserCtx(user_ctx);
            guard.event_cb = event_cb;
            guard.open_url_cb = open_url_cb;
            guard.generation = prev_gen.saturating_add(1);
            while guard
                .in_flight_by_gen
                .iter()
                .any(|(&g, &cnt)| g <= prev_gen && cnt > 0)
            {
                guard = existing
                    .callbacks_cvar
                    .wait(guard)
                    .unwrap_or_else(|p| p.into_inner());
            }
            return 0;
        }
        if app_data_dir_utf8.is_null() {
            return -2;
        }
        let Ok(raw_dir) = unsafe { CStr::from_ptr(app_data_dir_utf8) }.to_str() else {
            return -3;
        };
        let (host_encrypted, clean_dir) = if let Some(stripped) = raw_dir.trim().strip_prefix("host-encrypted://") {
            (true, stripped.trim())
        } else {
            (
                cfg!(any(target_os = "android", target_env = "ohos", target_os = "ios")),
                raw_dir.trim(),
            )
        };
        if clean_dir.is_empty() {
            return -2;
        }
        set_lindo_home_dir(PathBuf::from(clean_dir));
        crate::legacy::set_host_managed_encrypted_storage(host_encrypted);
        if host_encrypted {
            crate::legacy::purge_plaintext_state_files_at(std::path::Path::new(clean_dir));
        }
        let rt_handle = ensure_tokio_runtime_handle();
        register_tokio_handle(rt_handle);

        let initial_state = load_or_migrate_state();
        let engine = BridgeEngine::new(initial_state);
        let app_version = cstr_to_string(app_version_utf8)
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());

        let ffi_host = Arc::new(NativeFfiHost {
            callbacks: Mutex::new(FfiCallbacks {
                user_ctx: SendUserCtx(user_ctx),
                event_cb,
                open_url_cb,
                generation: 1,
                in_flight_by_gen: HashMap::new(),
            }),
            callbacks_cvar: Condvar::new(),
            active_calls: SafeMutex::new(HashMap::new()),
            app_version,
            foreground_visible: AtomicBool::new(true),
            engine,
        });
        let _ = NATIVE_FFI_HOST.set(Arc::clone(&ffi_host));
        let host_handle = CoreHostHandle::from_arc(ffi_host);
        BridgeEngine::bind_core_host(host_handle);
        crate::bridge::enable_high_refresh();
        0
    }))
    .unwrap_or(-99)
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SiteRequestArgs {
    url: String,
    method: String,
    #[serde(default)]
    form: Option<HashMap<String, String>>,
    #[serde(default)]
    headers: Option<HashMap<String, String>>,
    #[serde(default)]
    expected_session: Option<ExpectedSession>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SiteUploadArgs {
    filename: String,
    mime: String,
    data_base64: String,
    #[serde(default)]
    expected_session: Option<ExpectedSession>,
    #[serde(default)]
    upload_type: Option<String>,
    #[serde(default)]
    upload_id: Option<String>,
}

fn draft_owner_scope_key(state: &PersistedState) -> String {
    state
        .current_user
        .as_ref()
        .map(|u| u.username.to_ascii_lowercase())
        .unwrap_or_else(|| "__guest__".to_string())
}

fn verify_account_mutation_guard(
    args: &Value,
    state: &PersistedState,
    current_generation: u64,
) -> Result<(), String> {
    if state.account_change_pending {
        return Err("账号正在切换中，操作已取消".to_string());
    }
    if let Some(expected_gen) = args.get("expectedGeneration").and_then(Value::as_u64) {
        if expected_gen != current_generation {
            return Err("会话代次已变更，旧请求已丢弃".to_string());
        }
    }
    match args.get("expectedSession") {
        None | Some(Value::Null) => {
            if args.get("requireAnonymous").and_then(Value::as_bool) == Some(true)
                && state.current_user.is_some()
            {
                return Err("账号状态已变更为已登录，旧匿名请求已丢弃".to_string());
            }
        }
        Some(raw) => {
            let expected: ExpectedSession = serde_json::from_value(raw.clone())
                .map_err(|e| format!("invalid expectedSession: {e}"))?;
            expected.check(state, current_generation)?;
        }
    }
    Ok(())
}

async fn dispatch_ffi_command_json(
    host: &CoreHostHandle,
    engine: &Arc<BridgeEngine>,
    cmd: &str,
    args: Value,
) -> Result<String, String> {
    // Fast-path large response payloads directly to JSON strings without allocating an intermediate
    // `serde_json::Value` DOM tree.
    match cmd {
        "discourse_call" => {
            let op = args
                .get("op")
                .and_then(Value::as_str)
                .ok_or_else(|| "missing discourse_call op".to_string())?;
            let params = args.get("params").cloned().unwrap_or_else(|| json!({}));
            let val = engine.discourse_call(host, op, params).await?;
            serde_json::to_string(&val).map_err(|e| e.to_string())
        }
        "sync_host_ech_snapshot" => {
            let snap = crate::ech_desktop::parse_host_managed_ech_snapshot(&args)
                .map_err(|e| format!("invalid sync_host_ech_snapshot args: {e}"))?;
            let synced = crate::ech_desktop::sync_host_managed_ech_snapshot(snap);
            if !synced.mode.trim().is_empty() {
                let mut st = engine.state.lock().unwrap();
                st.preferences.ech_routing_mode = synced.mode.clone();
            }
            serde_json::to_string(&synced).map_err(|e| e.to_string())
        }
        "sync_host_session_auth" => {
            let sync_args: crate::bridge::HostSessionAuthSync = serde_json::from_value(args)
                .map_err(|e| format!("invalid sync_host_session_auth args: {e}"))?;
            let generation = engine.sync_host_session_auth(sync_args);
            Ok(json!({ "ok": true, "sessionGeneration": generation }).to_string())
        }
        "site_request" => {
            let parsed: SiteRequestArgs = serde_json::from_value(args)
                .map_err(|e| format!("invalid site_request args: {e}"))?;
            let resp = engine
                .request_for_session(
                    host,
                    &parsed.url,
                    &parsed.method,
                    parsed.form,
                    parsed.headers,
                    parsed.expected_session.as_ref(),
                )
                .await?;
            serde_json::to_string(&resp).map_err(|e| e.to_string())
        }
        "site_upload" => {
            let parsed: SiteUploadArgs = serde_json::from_value(args)
                .map_err(|e| format!("invalid site_upload args: {e}"))?;
            let resp = engine
                .upload(
                    host,
                    &parsed.filename,
                    &parsed.mime,
                    &parsed.data_base64,
                    parsed.expected_session.as_ref(),
                    parsed.upload_type.as_deref(),
                    parsed.upload_id.as_deref(),
                )
                .await?;
            serde_json::to_string(&resp).map_err(|e| e.to_string())
        }
        "site_fetch_media" => {
            let url = args.get("url").and_then(Value::as_str).unwrap_or_default();
            let media = engine.fetch_media(url).await?;
            serde_json::to_string(&media).map_err(|e| e.to_string())
        }
        _ => {
            let val = dispatch_ffi_command_with_state_path(
                host,
                engine,
                cmd,
                args,
                &tauri_state_path(),
            )
            .await?;
            serde_json::to_string(&val).map_err(|e| e.to_string())
        }
    }
}

static STATE_PERSIST_LOCK: OnceLock<tokio::sync::Mutex<()>> = OnceLock::new();

fn state_persist_lock() -> &'static tokio::sync::Mutex<()> {
    STATE_PERSIST_LOCK.get_or_init(|| tokio::sync::Mutex::new(()))
}

async fn save_state_blocking(candidate: PersistedState, path: PathBuf) -> Result<(), String> {
    tokio::task::spawn_blocking(move || try_save_state_to_path(&candidate, &path))
        .await
        .map_err(|e| format!("state persist task failed: {e}"))?
}

async fn save_default_state_blocking(candidate: PersistedState) {
    let _ = tokio::task::spawn_blocking(move || save_state(&candidate)).await;
}

async fn dispatch_ffi_command_with_state_path(
    host: &CoreHostHandle,
    engine: &Arc<BridgeEngine>,
    cmd: &str,
    args: Value,
    state_path: &Path,
) -> Result<Value, String> {
    match cmd {
        "bootstrap_state" => {
            engine.spawn_warmup();
            let _acct = engine.account_lock.read().await;
            let recent_browser_login_ms =
                engine.recent_browser_login_ms(std::time::Instant::now());
            let (session_generation, snapshot) = {
                let st = engine.state.lock().unwrap();
                (
                    engine.current_session_generation(),
                    FfiBootstrapState::from(&*st),
                )
            };
            let is_authorized = snapshot.current_user.is_some();
            let platform = if cfg!(target_os = "ios") {
                "ios"
            } else if cfg!(target_os = "macos") {
                "macos"
            } else if cfg!(target_os = "windows") {
                "windows"
            } else if cfg!(target_os = "android") {
                "android"
            } else if cfg!(all(target_os = "linux", target_env = "ohos")) {
                "harmony"
            } else {
                "linux"
            };
            let (pending_qr_deeplink, pending_qr_deeplink_error) =
                engine.take_pending_qr_deeplink();
            Ok(json!({
                "isAuthorized": is_authorized,
                "sessionGeneration": session_generation,
                "recentBrowserLoginMs": recent_browser_login_ms,
                "state": snapshot,
                "platform": platform,
                "pendingQrDeeplink": pending_qr_deeplink,
                "pendingQrDeeplinkError": pending_qr_deeplink_error,
            }))
        }
        "cancel_site_upload" => {
            let upload_id = args
                .get("uploadId")
                .and_then(Value::as_str)
                .unwrap_or_default();
            engine.cancel_upload(upload_id).await;
            Ok(Value::Null)
        }
        "site_verify" => {
            let login = args.get("login").and_then(Value::as_bool).unwrap_or(false);
            let is_dark = args.get("isDark").and_then(Value::as_bool).unwrap_or(true);
            let manual = args.get("manual").and_then(Value::as_bool).unwrap_or(true);
            let force_refresh = args
                .get("forceRefresh")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let preferred_url = args
                .get("url")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let passed = engine
                .verify_or_login_with_url(host, login, is_dark, manual, force_refresh, preferred_url)
                .await?;
            Ok(json!(passed))
        }
        "switch_site_window_to_force_direct" => {
            let snap = engine.switch_site_window_to_force_direct(host).await;
            serde_json::to_value(snap).map_err(|e| e.to_string())
        }
        "clear_pending_qr_deeplink" => {
            engine.clear_pending_qr_deeplink();
            Ok(Value::Null)
        }
        "start_browser_auth" => {
            let url = engine.start_browser_one_click_auth(host)?;
            Ok(json!(url))
        }
        "handle_auth_redirect" => {
            let uri = args.get("uri").and_then(Value::as_str).unwrap_or_default();
            let ok = engine.handle_auth_redirect(host, uri).await?;
            Ok(json!(ok))
        }
        "update_current_user" => {
            let profile: UserProfile = serde_json::from_value(
                args.get("profile").cloned().unwrap_or(Value::Null),
            )
            .map_err(|e| format!("invalid profile: {e}"))?;
            engine.refresh_active_profile(profile).await?;
            Ok(Value::Null)
        }
        "clear_expired_notice" => {
            let _persist = state_persist_lock().lock().await;
            let snapshot_opt = {
                let mut st = engine.state.lock().unwrap();
                if st.expired_username.take().is_some() {
                    Some(st.clone())
                } else {
                    None
                }
            };
            if let Some(snap) = snapshot_opt {
                save_default_state_blocking(snap).await;
            }
            Ok(Value::Null)
        }
        "switch_account" => {
            let username = args
                .get("username")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let ok = engine
                .switch_saved_account_at_path(host, username, state_path)
                .await?;
            Ok(json!(ok))
        }
        "logout_account" => {
            let remove_saved = args
                .get("removeSaved")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            engine.logout_at_path(host, remove_saved, state_path).await?;
            Ok(Value::Null)
        }
        "remove_saved_account" => {
            let username = args
                .get("username")
                .and_then(Value::as_str)
                .unwrap_or_default();
            engine
                .remove_saved_account_at_path(host, username, state_path)
                .await?;
            Ok(Value::Null)
        }
        "add_account_web_login" => {
            let is_dark = args.get("isDark").and_then(Value::as_bool).unwrap_or(true);
            let ok = engine.add_account_via_web(host, is_dark).await?;
            Ok(json!(ok))
        }
        "import_manual_credential" => {
            let raw_input = args
                .get("rawInput")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let is_dark = args.get("isDark").and_then(Value::as_bool).unwrap_or(true);
            let ok = engine
                .import_manual_credential(host, raw_input, is_dark)
                .await?;
            Ok(json!(ok))
        }
        "generate_qr_login" => {
            let grant = engine.create_qr_login(host).await?;
            serde_json::to_value(grant).map_err(|e| e.to_string())
        }
        "open_in_app_forum_panel" => {
            let url = args.get("url").and_then(Value::as_str).unwrap_or_default();
            let is_dark = args.get("isDark").and_then(Value::as_bool).unwrap_or(true);
            let compact = args.get("compact").and_then(Value::as_bool).unwrap_or(false);
            engine.open_forum_web_panel(url, is_dark, compact).await?;
            Ok(Value::Null)
        }
        "save_preferences" => {
            let incoming = args.get("preferences").cloned().unwrap_or(Value::Null);
            let existing = engine.state.lock().unwrap().preferences.clone();
            let mut preferences = merge_preferences_patch(&existing, incoming)?;
            preferences.theme_style = normalize_theme_style(&preferences.theme_style);
            preferences.discover_section_order =
                normalize_discover_section_order(&preferences.discover_section_order);
            let next_ech_mode = preferences.ech_routing_mode.clone();
            let (ech_mode_changed, state_snap) = {
                let _persist = state_persist_lock().lock().await;
                let (changed, snap) = {
                    let mut st = engine.state.lock().unwrap();
                    let changed = st.preferences.ech_routing_mode != next_ech_mode;
                    st.preferences = preferences;
                    (changed, st.clone())
                };
                save_default_state_blocking(snap.clone()).await;
                (changed, snap)
            };
            let _ = state_snap;
            if ech_mode_changed {
                engine.on_ech_mode_switched(host).await;
            } else {
                let mode_clone = next_ech_mode.clone();
                let snap = tokio::task::spawn_blocking(move || {
                    ech_desktop::refresh_status_snapshot(&mode_clone)
                })
                .await
                .unwrap_or_else(|_| ech_desktop::current_snapshot());
                ech_desktop::notify_ui_ech_updated(host, &snap);
            }
            Ok(Value::Null)
        }
        "get_ech_status" => {
            let mode_pref = engine
                .state
                .lock()
                .unwrap()
                .preferences
                .ech_routing_mode
                .clone();
            let snap = tokio::task::spawn_blocking(move || {
                ech_desktop::refresh_status_snapshot(&mode_pref)
            })
            .await
            .unwrap_or_else(|_| ech_desktop::current_snapshot());
            serde_json::to_value(snap).map_err(|e| e.to_string())
        }
        "get_diag_runtime_snapshot" => {
            let eng = Arc::clone(engine);
            let snap = tokio::task::spawn_blocking(move || eng.diag_runtime_snapshot())
                .await
                .map_err(|e| format!("diag runtime snapshot join error: {e}"))?;
            serde_json::to_value(snap).map_err(|e| e.to_string())
        }
        "clear_network_memory" => {
            ech_desktop::clear_network_memory()?;
            Ok(Value::Null)
        }
        "clear_local_caches" => {
            let res = engine.clear_local_caches();
            serde_json::to_value(res).map_err(|e| e.to_string())
        }
        "dismiss_reading_sync_verify_hint" => {
            engine.dismiss_reading_sync_verify_hint(Some(host), None);
            Ok(Value::Null)
        }
        "record_read_floor" => {
            let _acct = engine.account_lock.read().await;
            let topic_id = args.get("topicId").and_then(Value::as_i64).unwrap_or(0);
            let floor = args.get("floor").and_then(Value::as_i64).unwrap_or(0) as i32;
            if topic_id > 0 && floor > 0 {
                let _persist = state_persist_lock().lock().await;
                let snap_opt = {
                    let mut st = engine.state.lock().unwrap();
                    verify_account_mutation_guard(&args, &st, engine.current_session_generation())?;
                    let key = topic_id.to_string();
                    let prev = st.read_floors.get(&key).copied().unwrap_or(0);
                    if floor > prev {
                        st.read_floors.insert(key, floor);
                        if st.read_floors.len() > MAX_PERSISTED_READ_FLOORS {
                            prune_read_floors_map(&mut st.read_floors, MAX_PERSISTED_READ_FLOORS);
                        }
                        snapshot_active_account_state(&mut st);
                        Some(st.clone())
                    } else {
                        None
                    }
                };
                if let Some(snap) = snap_opt {
                    let _ = save_state_blocking(snap, state_path.to_path_buf()).await;
                }
            }
            Ok(Value::Null)
        }
        "clear_read_history" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let candidate = {
                let st = engine.state.lock().unwrap();
                verify_account_mutation_guard(&args, &st, engine.current_session_generation())?;
                let mut candidate = st.clone();
                candidate.read_floors.clear();
                snapshot_active_account_state(&mut candidate);
                candidate
            };
            save_state_blocking(candidate.clone(), state_path.to_path_buf()).await?;
            *engine.state.lock().unwrap() = candidate;
            Ok(Value::Null)
        }
        "save_local_draft" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let mut draft: LocalDraftRecord =
                serde_json::from_value(args.get("draft").cloned().unwrap_or(Value::Null))
                    .map_err(|e| format!("invalid draft: {e}"))?;
            let eff_key = args
                .get("key")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .unwrap_or_else(|| draft.key.trim().to_string());
            if eff_key.is_empty() {
                return Err("draft key cannot be empty".to_string());
            }
            draft.key = eff_key.clone();
            let (candidate, wm_key, assigned_seq) = {
                let st = engine.state.lock().unwrap();
                let current_gen = engine.current_session_generation();
                verify_account_mutation_guard(&args, &st, current_gen)?;
                let owner_scope = draft_owner_scope_key(&st);
                let wm_key = (current_gen, owner_scope, eff_key.clone());
                let existing_seq = st.drafts.get(&eff_key).map(|d| d.sequence).unwrap_or(0);
                let watermark_seq = engine
                    .draft_seq_watermarks
                    .lock()
                    .unwrap()
                    .get(&wm_key)
                    .copied()
                    .unwrap_or(0);
                let high_water_seq = existing_seq.max(watermark_seq);
                if draft.sequence > 0 && draft.sequence <= high_water_seq {
                    let latest = st.drafts.get(&eff_key).cloned();
                    return Ok(json!({
                        "saved": false,
                        "stale": true,
                        "sequence": high_water_seq,
                        "draft": latest,
                    }));
                }
                let assigned_seq = if draft.sequence > high_water_seq {
                    draft.sequence
                } else {
                    high_water_seq.saturating_add(1)
                };
                draft.sequence = assigned_seq;
                let mut candidate = st.clone();
                candidate.drafts.insert(eff_key, draft.clone());
                snapshot_active_account_state(&mut candidate);
                (candidate, wm_key, assigned_seq)
            };
            save_state_blocking(candidate.clone(), state_path.to_path_buf()).await?;
            *engine.state.lock().unwrap() = candidate;
            engine
                .draft_seq_watermarks
                .lock()
                .unwrap()
                .insert(wm_key, assigned_seq);
            Ok(json!({
                "saved": true,
                "stale": false,
                "sequence": assigned_seq,
                "draft": draft,
            }))
        }
        "delete_local_draft" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let key = args
                .get("key")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .trim();
            let max_sequence = args.get("maxSequence").and_then(Value::as_i64);
            if key.is_empty() {
                return Ok(json!({ "deleted": false }));
            }
            let delete_plan = {
                let st = engine.state.lock().unwrap();
                let current_gen = engine.current_session_generation();
                verify_account_mutation_guard(&args, &st, current_gen)?;
                let owner_scope = draft_owner_scope_key(&st);
                let wm_key = (current_gen, owner_scope, key.to_string());
                let prev_wm = engine
                    .draft_seq_watermarks
                    .lock()
                    .unwrap()
                    .get(&wm_key)
                    .copied()
                    .unwrap_or(0);
                if let Some(existing) = st.drafts.get(key) {
                    let existing_seq = existing.sequence;
                    if let Some(max_seq) = max_sequence {
                        if existing_seq > max_seq {
                            return Ok(json!({
                                "deleted": false,
                                "keptNewerSequence": existing_seq,
                            }));
                        }
                    }
                    let mut candidate = st.clone();
                    candidate.drafts.remove(key);
                    snapshot_active_account_state(&mut candidate);
                    let next_wm = prev_wm
                        .max(existing_seq)
                        .max(max_sequence.unwrap_or(existing_seq));
                    Some((candidate, wm_key, next_wm))
                } else {
                    if let Some(max_seq) = max_sequence {
                        if max_seq > prev_wm {
                            engine
                                .draft_seq_watermarks
                                .lock()
                                .unwrap()
                                .insert(wm_key, max_seq);
                        }
                    }
                    None
                }
            };
            if let Some((candidate, wm_key, next_wm)) = delete_plan {
                save_state_blocking(candidate.clone(), state_path.to_path_buf()).await?;
                *engine.state.lock().unwrap() = candidate;
                engine
                    .draft_seq_watermarks
                    .lock()
                    .unwrap()
                    .insert(wm_key, next_wm);
                return Ok(json!({ "deleted": true, "sequence": next_wm }));
            }
            Ok(json!({ "deleted": false }))
        }
        "save_pinned_topics" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let topics: Vec<PinnedTopicRecord> =
                serde_json::from_value(args.get("topics").cloned().unwrap_or(Value::Null))
                    .map_err(|e| format!("invalid pinned topics: {e}"))?;
            let normalized = normalize_pinned_topics(topics);
            let candidate = {
                let st = engine.state.lock().unwrap();
                verify_account_mutation_guard(&args, &st, engine.current_session_generation())?;
                let mut candidate = st.clone();
                candidate.pinned_topics = normalized.clone();
                snapshot_active_account_state(&mut candidate);
                candidate
            };
            save_state_blocking(candidate.clone(), state_path.to_path_buf()).await?;
            *engine.state.lock().unwrap() = candidate;
            serde_json::to_value(normalized).map_err(|e| e.to_string())
        }
        "set_unread_badge" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let count = args.get("count").and_then(Value::as_i64).unwrap_or(0) as i32;
            let chat_unread = args.get("chatUnread").and_then(Value::as_i64).map(|v| v as i32);
            let safe = count.max(0);
            let (total, epoch, snap_opt) = {
                let mut st = engine.state.lock().unwrap();
                verify_account_mutation_guard(&args, &st, engine.current_session_generation())?;
                let changed = st.unread_notifications != safe;
                st.unread_notifications = safe;
                let user_id = st.current_user.as_ref().map(|u| u.user_id);
                if let Some(chat) = chat_unread {
                    st.chat_badge = user_id.map(|id| (id, chat.max(0)));
                } else if st.chat_badge.is_some_and(|(id, _)| Some(id) != user_id) {
                    st.chat_badge = None;
                }
                let chat_count = st
                    .chat_badge
                    .filter(|(id, _)| Some(*id) == user_id)
                    .map_or(0, |(_, c)| c);
                let snap = if changed {
                    snapshot_active_account_state(&mut st);
                    Some(st.clone())
                } else {
                    None
                };
                (safe.saturating_add(chat_count), BridgeEngine::next_dock_badge_epoch(), snap)
            };
            if let Some(snap) = snap_opt {
                let _ = save_state_blocking(snap, state_path.to_path_buf()).await;
            }
            engine.set_dock_badge_with_epoch(total, epoch).await;
            Ok(Value::Null)
        }
        other => Err(format!("unknown lindo_core command: {other}")),
    }
}

#[no_mangle]
pub extern "C" fn lindo_core_invoke(
    call_id: u64,
    cmd_utf8: *const c_char,
    args_json_utf8: *const c_char,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if call_id == 0 {
            return -4;
        }
        let (Some(ffi_host), Some(host_handle)) =
            (NATIVE_FFI_HOST.get().cloned(), global_core_host().cloned())
        else {
            return -1;
        };
        let Some(cmd) = cstr_to_string(cmd_utf8) else {
            return -2;
        };
        let args: Value = match optional_cstr_checked(args_json_utf8) {
            Err(()) => return -3,
            Ok(None) => json!({}),
            Ok(Some(raw)) if raw.trim().is_empty() => json!({}),
            Ok(Some(raw)) => match serde_json::from_str(&raw) {
                Ok(val) => val,
                Err(_) => return -3,
            },
        };

        let call_seq = ACTIVE_CALL_SEQ.fetch_add(1, Ordering::Relaxed);
        // Reserve `call_id` BEFORE spawning so duplicate active `call_id`s are rejected (-5)
        // instead of overwriting another in-flight task's AbortHandle or cross-removing it on exit.
        {
            let mut active = ffi_host.active_calls.lock().unwrap();
            if active.contains_key(&call_id) {
                return -5;
            }
            active.insert(call_id, (call_seq, ActiveCallSlot::Starting));
        }

        let rt = ensure_tokio_runtime_handle();
        let engine = Arc::clone(&ffi_host.engine);
        let inner_handle = rt.spawn(async move {
            dispatch_ffi_command_json(&host_handle, &engine, &cmd, args).await
        });
        let abort_handle = inner_handle.abort_handle();
        {
            let mut active = ffi_host.active_calls.lock().unwrap();
            if let Some((stored_seq, slot)) = active.get_mut(&call_id) {
                if *stored_seq == call_seq {
                    match slot {
                        ActiveCallSlot::CancelledBeforeStart => {
                            abort_handle.abort();
                            active.remove(&call_id);
                        }
                        ActiveCallSlot::Starting => {
                            *slot = ActiveCallSlot::Running(abort_handle);
                        }
                        ActiveCallSlot::Running(_) => {}
                    }
                }
            }
        }
        let ffi_host_wait = Arc::clone(&ffi_host);
        rt.spawn(async move {
            let outcome = inner_handle.await;
            {
                let mut active = ffi_host_wait.active_calls.lock().unwrap();
                if active.get(&call_id).is_some_and(|(seq, _)| *seq == call_seq) {
                    active.remove(&call_id);
                }
            }
            match outcome {
                Ok(Ok(text)) => {
                    ffi_host_wait.invoke_callback_owned(call_id, None, text);
                }
                Ok(Err(err)) => {
                    ffi_host_wait.invoke_callback_owned(call_id, Some(&err), "null".to_string());
                }
                Err(join_err) if join_err.is_cancelled() => {
                    ffi_host_wait.invoke_callback_owned(
                        call_id,
                        Some("request_cancelled"),
                        "null".to_string(),
                    );
                }
                Err(join_err) => {
                    ffi_host_wait.invoke_callback_owned(
                        call_id,
                        Some(&format!("internal async panic: {join_err}")),
                        "null".to_string(),
                    );
                }
            }
        });
        0
    }))
    .unwrap_or(-99)
}

#[no_mangle]
pub extern "C" fn lindo_core_cancel(call_id: u64) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if call_id == 0 {
            return 0;
        }
        let Some(ffi_host) = NATIVE_FFI_HOST.get() else {
            return -1;
        };
        let mut active = ffi_host.active_calls.lock().unwrap();
        match active.remove(&call_id) {
            Some((_, ActiveCallSlot::Running(handle))) => {
                handle.abort();
                1
            }
            Some((seq, ActiveCallSlot::Starting)) => {
                active.insert(call_id, (seq, ActiveCallSlot::CancelledBeforeStart));
                1
            }
            Some((seq, ActiveCallSlot::CancelledBeforeStart)) => {
                active.insert(call_id, (seq, ActiveCallSlot::CancelledBeforeStart));
                0
            }
            None => 0,
        }
    }))
    .unwrap_or(-99)
}

static HOST_NET_EVENT_SEQ: AtomicU64 = AtomicU64::new(1);

pub(crate) fn notify_ffi_host_network_changed(snapshot: Option<String>) {
    let parsed_sig = snapshot
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "{}")
        .map(|raw| {
            serde_json::from_str::<Value>(raw)
                .ok()
                .and_then(|v| {
                    v.get("signature")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(ToOwned::to_owned)
                })
                .unwrap_or_else(|| raw.to_string())
        });
    let native_sig = parsed_sig.unwrap_or_else(|| {
        format!(
            "host_net_event:{}",
            HOST_NET_EVENT_SEQ.fetch_add(1, Ordering::Relaxed)
        )
    });
    if let (Some(ffi_host), Some(host_handle)) =
        (NATIVE_FFI_HOST.get().cloned(), global_core_host().cloned())
    {
        spawn_async(async move {
            ffi_host
                .engine
                .on_network_changed(&host_handle, &native_sig)
                .await;
        });
    }
}

#[no_mangle]
pub extern "C" fn lindo_core_set_foreground(active: i32) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let is_active = active != 0;
        if let Some(ffi_host) = NATIVE_FFI_HOST.get() {
            ffi_host
                .foreground_visible
                .store(is_active, Ordering::Release);
        }
        crate::bridge::set_main_window_active(is_active);
        if let (Some(ffi_host), Some(host_handle)) =
            (NATIVE_FFI_HOST.get().cloned(), global_core_host().cloned())
        {
            let now_ms = now_epoch_ms();
            spawn_async(async move {
                ffi_host
                    .engine
                    .handle_foreground_transition(&host_handle, is_active, now_ms)
                    .await;
            });
        }
    }));
}

#[no_mangle]
pub extern "C" fn lindo_core_notify_ui_activity(activity_json_utf8: *const c_char) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let (Some(ffi_host), Some(host_handle)) = (NATIVE_FFI_HOST.get(), global_core_host())
        else {
            return;
        };
        let Some(raw) = cstr_to_string(activity_json_utf8) else {
            return;
        };
        if let Ok(payload) = serde_json::from_str::<UiActivityEventPayload>(&raw) {
            ffi_host.engine.handle_ui_activity_event(host_handle, payload);
        }
    }));
}

pub fn call_sync_str(cmd: &str, args_json: &str) -> String {
    let args: Value = if args_json.trim().is_empty() {
        json!({})
    } else {
        match serde_json::from_str(args_json) {
            Ok(v) => v,
            Err(err) => {
                return serde_json::to_string(&json!({
                    "ok": false,
                    "error": format!("invalid args_json: {err}")
                }))
                .unwrap_or_else(|_| "{\"ok\":false,\"error\":\"invalid args_json\"}".to_string());
            }
        }
    };

    let out = match cmd {
        "is_qr_login_uri" => {
            let uri = args.get("uri").and_then(Value::as_str).unwrap_or_default();
            json!({ "ok": true, "value": is_qr_login_uri(uri) })
        }
        "parse_qr_login_uri" => {
            let uri = args.get("uri").and_then(Value::as_str).unwrap_or_default();
            let now = match args.get("nowMs") {
                Some(v) => v
                    .as_i64()
                    .map(|n| n.max(0) as u64)
                    .or_else(|| v.as_u64())
                    .unwrap_or_else(now_epoch_ms),
                None => now_epoch_ms(),
            };
            match parse_qr_login_uri(uri, now) {
                Ok(payload) => json!({ "ok": true, "value": payload }),
                Err(err) => json!({ "ok": false, "error": err }),
            }
        }
        "encode_qr_login_uri" => {
            let api_key = args.get("apiKey").and_then(Value::as_str).unwrap_or_default();
            let otp = args.get("otp").and_then(Value::as_str).unwrap_or_default();
            let username = args
                .get("username")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let exp = args.get("expiresAtEpochMs").and_then(Value::as_u64).unwrap_or(0);
            json!({ "ok": true, "value": encode_qr_login_uri(api_key, otp, username, exp) })
        }
        "extract_in_app_route_url" => {
            let uri = args.get("uri").and_then(Value::as_str);
            json!({ "ok": true, "value": extract_in_app_route_url(uri) })
        }
        "extract_first_shared_in_app_route_url" => {
            let text = args
                .get("sharedText")
                .or_else(|| args.get("text"))
                .and_then(Value::as_str);
            json!({ "ok": true, "value": extract_first_shared_in_app_route_url(text) })
        }
        "resolve_feature_url" => {
            let uri = args.get("uri").and_then(Value::as_str).unwrap_or_default();
            json!({ "ok": true, "value": resolve_feature_url(uri) })
        }
        "chat_read_ensure_owner" => {
            let username = args.get("username").and_then(Value::as_str);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let changed = guard.ensure_owner(username);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "chat_read_ack_local" => {
            let username = args.get("username").and_then(Value::as_str);
            let channel_id = arg_i32_clamped(&args, "channelId", 0);
            let through_message_id = args
                .get("throughMessageId")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let (ack_changed, persist_changed) =
                guard.acknowledge_local_read(username, channel_id, through_message_id);
            let exported = persist_changed.then(|| guard.export());
            json!({
                "ok": true,
                "value": {
                    "ackChanged": ack_changed,
                    "changed": persist_changed,
                    "exported": exported
                }
            })
        }
        "chat_read_confirm_server" => {
            let username = args.get("username").and_then(Value::as_str);
            let channel_id = arg_i32_clamped(&args, "channelId", 0);
            let through_message_id = args
                .get("throughMessageId")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let changed = guard.on_server_mark_read_confirmed(username, channel_id, through_message_id);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "chat_read_discard_pending" => {
            let username = args.get("username").and_then(Value::as_str);
            let channel_id = arg_i32_clamped(&args, "channelId", 0);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let changed = guard.discard_pending_channel(username, channel_id);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "chat_read_reconcile_channels" => {
            let username = args.get("username").and_then(Value::as_str);
            let channels: Vec<ChatChannelSnapshotInput> = args
                .get("channels")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let changed = guard.reconcile_channel_snapshot(username, &channels);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "chat_read_snapshot" => {
            let username = args.get("username").and_then(Value::as_str);
            let guard = global_chat_read_coordinator().lock().unwrap();
            json!({
                "ok": true,
                "value": {
                    "localReadThrough": guard.snapshot_local_read_through(username),
                    "serverConfirmedThrough": guard.snapshot_server_confirmed_through(username),
                    "pendingReads": guard.snapshot_pending_reads(username),
                }
            })
        }
        "chat_read_export" => {
            let guard = global_chat_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.export() })
        }
        "chat_read_restore" => {
            let encoded = args.get("encoded").and_then(Value::as_str);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            guard.restore(encoded);
            json!({ "ok": true, "value": true })
        }
        "chat_read_clear" => {
            let persist = args.get("persist").and_then(Value::as_bool).unwrap_or(false);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            guard.clear();
            let exported = persist.then(String::new);
            json!({ "ok": true, "value": { "cleared": true, "exported": exported } })
        }
        "notif_read_ensure_owner" => {
            let username = args.get("username").and_then(Value::as_str);
            let scope = args.get("scope").and_then(Value::as_str);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let changed = guard.ensure_owner(username);
            if changed {
                crate::unified_net_guard::reset_scope_forum_unread(scope);
            }
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "notif_read_ack_single" => {
            let id = arg_i32_clamped(&args, "id", 0);
            let was_unread = args
                .get("wasUnreadOnServer")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let (added, persist_changed) = guard.acknowledge_single_read(id, was_unread);
            let exported = persist_changed.then(|| guard.export());
            json!({
                "ok": true,
                "value": { "added": added, "changed": persist_changed, "exported": exported }
            })
        }
        "notif_read_ack_all" => {
            let known_ids: Vec<i32> = args
                .get("knownIds")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let changed = guard.acknowledge_all_read(&known_ids);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "notif_read_confirm_server" => {
            let id = arg_i32_clamped(&args, "id", 0);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let changed = guard.on_server_mark_read_confirmed(id);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "notif_read_discard_pending" => {
            let id = arg_i32_clamped(&args, "id", 0);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let changed = guard.discard_pending_id(id);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "notif_read_overlay" => {
            let items: Vec<NotificationOverlayItemInput> = args
                .get("items")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            let from_authoritative = args
                .get("fromAuthoritativeServerPayload")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let is_page_zero = args
                .get("isAuthoritativePageZero")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let page_size_limit = args
                .get("pageSizeLimit")
                .and_then(Value::as_u64)
                .unwrap_or(60)
                .max(1) as usize;
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let (read_flags, changed) = guard.overlay_notifications(
                &items,
                from_authoritative,
                is_page_zero,
                page_size_limit,
            );
            let exported = changed.then(|| guard.export());
            json!({
                "ok": true,
                "value": { "readFlags": read_flags, "changed": changed, "exported": exported }
            })
        }
        "notif_read_adjust_unread" => {
            let server_reported = arg_i32_clamped(&args, "serverReportedUnread", 0);
            let guard = global_notification_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.adjust_external_server_unread_count(server_reported) })
        }
        "notif_read_resolve_unread" => {
            let prev_cached = arg_i32_clamped(&args, "previousCachedCount", 0);
            let page_size_limit = args
                .get("pageSizeLimit")
                .and_then(Value::as_u64)
                .unwrap_or(60)
                .max(1) as usize;
            let pm_flags_opt: Option<Vec<bool>> = args
                .get("isPrivateMessageFlags")
                .or_else(|| args.get("pmFlags"))
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok());
            let resolved = if let Some(items_val) = args.get("items").and_then(Value::as_array) {
                let mut read_flags = Vec::with_capacity(items_val.len());
                let mut pm_flags = Vec::with_capacity(items_val.len());
                for item in items_val {
                    read_flags.push(item.get("read").and_then(Value::as_bool).unwrap_or(false));
                    pm_flags.push(
                        item.get("isPrivateMessage")
                            .and_then(Value::as_bool)
                            .unwrap_or(false),
                    );
                }
                NotificationReadCoordinatorState::resolve_authoritative_unread_count_with_pm(
                    &read_flags,
                    &pm_flags,
                    prev_cached,
                    page_size_limit,
                )
            } else {
                let read_flags: Vec<bool> = args
                    .get("readFlags")
                    .cloned()
                    .and_then(|v| serde_json::from_value(v).ok())
                    .unwrap_or_default();
                if let Some(pm_flags) = pm_flags_opt {
                    NotificationReadCoordinatorState::resolve_authoritative_unread_count_with_pm(
                        &read_flags,
                        &pm_flags,
                        prev_cached,
                        page_size_limit,
                    )
                } else {
                    NotificationReadCoordinatorState::resolve_authoritative_unread_count(
                        &read_flags,
                        prev_cached,
                        page_size_limit,
                    )
                }
            };
            json!({ "ok": true, "value": resolved })
        }
        "notif_read_snapshot_pending" => {
            let guard = global_notification_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.snapshot_pending_ids() })
        }
        "notif_read_is_locally_read" => {
            let id = arg_i32_clamped(&args, "id", 0);
            let guard = global_notification_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.is_locally_read(id) })
        }
        "notif_read_filter_locally_read" => {
            let ids: Vec<i32> = args
                .get("ids")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(|v| {
                            v.as_i64()
                                .map(|n| n.clamp(i32::MIN as i64, i32::MAX as i64) as i32)
                        })
                        .collect()
                })
                .unwrap_or_default();
            let guard = global_notification_read_coordinator().lock().unwrap();
            let matched: Vec<i32> = ids
                .into_iter()
                .filter(|&id| id > 0 && guard.is_locally_read(id))
                .collect();
            json!({ "ok": true, "value": matched })
        }
        "notif_read_export" => {
            let guard = global_notification_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.export() })
        }
        "notif_read_restore" => {
            let encoded = args.get("encoded").and_then(Value::as_str);
            let scope = args.get("scope").and_then(Value::as_str);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            guard.restore(encoded);
            crate::unified_net_guard::reset_scope_forum_unread(scope);
            json!({ "ok": true, "value": true })
        }
        "notif_read_clear" => {
            let persist = args.get("persist").and_then(Value::as_bool).unwrap_or(false);
            let scope = args.get("scope").and_then(Value::as_str);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            guard.clear();
            crate::unified_net_guard::reset_scope_forum_unread(scope);
            let exported = persist.then(String::new);
            json!({ "ok": true, "value": { "cleared": true, "exported": exported } })
        }
        "ug_sync_host_ech_snapshot" => {
            match crate::ech_desktop::parse_host_managed_ech_snapshot(&args) {
                Ok(snap) => {
                    let synced = crate::ech_desktop::sync_host_managed_ech_snapshot(snap);
                    if !synced.mode.trim().is_empty() {
                        if let Some(host) = NATIVE_FFI_HOST.get() {
                            let mut st = host.engine.state.lock().unwrap();
                            st.preferences.ech_routing_mode = synced.mode.clone();
                        }
                    }
                    json!({ "ok": true, "value": synced })
                }
                Err(err) => json!({ "ok": false, "error": err }),
            }
        }
        "ug_sync_host_session_auth" => {
            match serde_json::from_value::<crate::bridge::HostSessionAuthSync>(args.clone()) {
                Ok(sync_args) => {
                    if let Some(host) = NATIVE_FFI_HOST.get() {
                        let generation = host.engine.sync_host_session_auth(sync_args);
                        json!({ "ok": true, "value": { "sessionGeneration": generation } })
                    } else {
                        json!({ "ok": false, "error": "lindo-core async engine not started" })
                    }
                }
                Err(err) => json!({ "ok": false, "error": format!("invalid session auth sync: {err}") }),
            }
        }
        "ug_net_dismiss_reading_sync_hint" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                let cf = args
                    .get("carriedCf")
                    .or_else(|| args.get("currentCf"))
                    .or_else(|| args.get("cfClearance"))
                    .and_then(Value::as_str);
                host.engine
                    .dismiss_reading_sync_verify_hint(crate::host::global_core_host(), cf);
            }
            if let Some(val) = crate::unified_net_guard::dispatch_sync_command(cmd, &args) {
                json!({ "ok": true, "value": val })
            } else {
                json!({ "ok": true, "value": true })
            }
        }
        "ug_net_arm_reading_sync_force_verify" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine.arm_reading_sync_force_verify();
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_consume_reading_sync_force_verify" => {
            let engine_armed = NATIVE_FFI_HOST
                .get()
                .is_some_and(|host| host.engine.consume_reading_sync_force_verify());
            let ug_armed = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .and_then(|v| v.as_bool())
                .unwrap_or(false);
            json!({ "ok": true, "value": engine_armed || ug_armed })
        }
        "ug_net_on_verify_finished_without_pass" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine
                    .note_reading_sync_verify_finished_without_pass(crate::host::global_core_host());
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_reset_reading_sync_challenge" => {
            let clear_dismiss = args
                .get("clearDismiss")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine
                    .reset_reading_sync_challenge(crate::host::global_core_host(), clear_dismiss);
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_note_reading_sync_healthy" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine
                    .clear_reading_sync_challenge_state(crate::host::global_core_host());
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_reset_on_network_change" => {
            let reset_reading_sync = args
                .get("resetReadingSync")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            if reset_reading_sync {
                if let Some(host) = NATIVE_FFI_HOST.get() {
                    host.engine
                        .reset_reading_sync_challenge(crate::host::global_core_host(), true);
                    host.engine.reset_reading_timings_backoff();
                }
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_reset_reading_timings" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine.reset_reading_timings_backoff();
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!(true));
            json!({ "ok": true, "value": val })
        }
        "ug_net_reading_sync_status" => {
            let ug_val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            if let Some(host) = NATIVE_FFI_HOST.get() {
                let mut merged = ug_val;
                let eng = host.engine.reading_sync_status_json();
                if let (Some(dst), Some(src)) = (merged.as_object_mut(), eng.as_object()) {
                    let needed = dst
                        .get("readingSyncVerifyNeeded")
                        .or_else(|| dst.get("verifyNeeded"))
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                        || src
                            .get("readingSyncVerifyNeeded")
                            .or_else(|| src.get("verifyNeeded"))
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                    let has_unresolved = dst
                        .get("hasUnresolved")
                        .or_else(|| dst.get("hasUnresolvedTimingsChallenge"))
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                        || src
                            .get("hasUnresolved")
                            .or_else(|| src.get("hasUnresolvedTimingsChallenge"))
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                    let force_refresh = dst
                        .get("forceRefreshArmed")
                        .or_else(|| dst.get("forceRefreshClearanceOnNextManualVerify"))
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                        || src
                            .get("forceRefreshArmed")
                            .or_else(|| src.get("forceRefreshClearanceOnNextManualVerify"))
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                    let in_flight = dst
                        .get("verifyArmedInFlight")
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                        || src
                            .get("verifyArmedInFlight")
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                    let consecutive = dst
                        .get("consecutiveChallenges")
                        .or_else(|| dst.get("streak"))
                        .and_then(Value::as_u64)
                        .unwrap_or(0)
                        .max(
                            src.get("consecutiveChallenges")
                                .or_else(|| src.get("streak"))
                                .and_then(Value::as_u64)
                                .unwrap_or(0),
                        );
                    let snoozed_until = dst
                        .get("snoozedUntilMs")
                        .and_then(Value::as_i64)
                        .unwrap_or(0)
                        .max(
                            src.get("snoozedUntilMs")
                                .and_then(Value::as_i64)
                                .unwrap_or(0),
                        );
                    dst.insert("readingSyncVerifyNeeded".to_string(), json!(needed));
                    dst.insert("verifyNeeded".to_string(), json!(needed));
                    dst.insert("hasUnresolved".to_string(), json!(has_unresolved));
                    dst.insert(
                        "hasUnresolvedTimingsChallenge".to_string(),
                        json!(has_unresolved),
                    );
                    dst.insert("forceRefreshArmed".to_string(), json!(force_refresh));
                    dst.insert(
                        "forceRefreshClearanceOnNextManualVerify".to_string(),
                        json!(force_refresh),
                    );
                    dst.insert("verifyArmedInFlight".to_string(), json!(in_flight));
                    dst.insert("consecutiveChallenges".to_string(), json!(consecutive));
                    dst.insert("streak".to_string(), json!(consecutive));
                    dst.insert("snoozedUntilMs".to_string(), json!(snoozed_until));
                }
                json!({ "ok": true, "value": merged })
            } else {
                json!({ "ok": true, "value": ug_val })
            }
        }
        _ => {
            if let Some(res) = crate::discourse::try_dispatch_sync_command(cmd, &args) {
                match res {
                    Ok(val) => json!({ "ok": true, "value": val }),
                    Err(err) => json!({ "ok": false, "error": err }),
                }
            } else if let Some(val) = crate::unified_net_guard::dispatch_sync_command(cmd, &args) {
                json!({ "ok": true, "value": val })
            } else {
                json!({ "ok": false, "error": format!("unknown sync command: {cmd}") })
            }
        }
    };

    serde_json::to_string(&out).unwrap_or_else(|_| "{}".to_string())
}

#[no_mangle]
pub extern "C" fn lindo_core_call_sync(
    cmd_utf8: *const c_char,
    args_json_utf8: *const c_char,
) -> *mut c_char {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let cmd = cstr_to_string(cmd_utf8).unwrap_or_default();
        let args_str = cstr_to_string(args_json_utf8).unwrap_or_else(|| "{}".to_string());
        let serialized = call_sync_str(&cmd, &args_str);
        sanitize_cstring(&serialized).into_raw()
    }))
    .unwrap_or_else(|_| {
        sanitize_cstring("{\"ok\":false,\"error\":\"internal panic in lindo_core_call_sync\"}")
            .into_raw()
    })
}

/// Releases an owned C string previously returned by [`lindo_core_call_sync`].
///
/// # Safety
/// - `ptr` must either be `NULL` (a safe no-op) or a non-null pointer originally allocated and
///   returned by [`lindo_core_call_sync`] via `CString::into_raw`.
/// - Each returned pointer may be passed to `lindo_core_free_string` at most once.
/// - Callers must NEVER pass pointers borrowed during [`LindoCoreEventCallback`] /
///   [`LindoCoreOpenUrlCallback`] or pointers allocated outside Rust's allocator.
#[no_mangle]
pub unsafe extern "C" fn lindo_core_free_string(ptr: *mut c_char) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if !ptr.is_null() {
            let _ = unsafe { CString::from_raw(ptr) };
        }
    }));
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bridge::{
        ChallengeLoopHintPayload, LOOP_HINT_ENV_DIRECT, LOOP_HINT_ENV_FAKE_IP,
        LOOP_HINT_ENV_SYSTEM_PROXY, LOOP_HINT_ENV_TUN,
    };

    #[test]
    fn ffi_sync_qr_login_roundtrip_matches_v2_contract() {
        let cmd_enc = CString::new("encode_qr_login_uri").unwrap();
        let args_enc = CString::new(
            json!({
                "apiKey": "ak_live_123",
                "otp": "otp_xyz",
                "username": "lucas",
                "expiresAtEpochMs": 4_102_444_800_000u64
            })
            .to_string(),
        )
        .unwrap();
        let raw_ptr = lindo_core_call_sync(cmd_enc.as_ptr(), args_enc.as_ptr());
        assert!(!raw_ptr.is_null());
        let encoded_resp: Value =
            serde_json::from_str(unsafe { CStr::from_ptr(raw_ptr) }.to_str().unwrap()).unwrap();
        unsafe { lindo_core_free_string(raw_ptr) };
        unsafe { lindo_core_free_string(ptr::null_mut()) };

        assert_eq!(encoded_resp["ok"], true);
        let uri = encoded_resp["value"].as_str().unwrap();
        assert!(uri.starts_with("lindo://qr-login?v=2&"));

        let cmd_parse = CString::new("parse_qr_login_uri").unwrap();
        let args_parse = CString::new(json!({ "uri": uri, "nowMs": 1_765_900_000_000u64 }).to_string()).unwrap();
        let parse_ptr = lindo_core_call_sync(cmd_parse.as_ptr(), args_parse.as_ptr());
        let parsed_resp: Value =
            serde_json::from_str(unsafe { CStr::from_ptr(parse_ptr) }.to_str().unwrap()).unwrap();
        unsafe { lindo_core_free_string(parse_ptr) };

        assert_eq!(parsed_resp["ok"], true);
        assert_eq!(parsed_resp["value"]["username"], "lucas");
        assert_eq!(parsed_resp["value"]["apiKey"], "ak_live_123");
        assert_eq!(parsed_resp["value"]["otp"], "otp_xyz");
    }

    #[test]
    fn partial_preferences_patch_preserves_unspecified_fields() {
        let mut base = UserPreferences::default();
        base.compact_feed = false;
        base.reader_font_step = 2;
        base.discover_section_order = vec![
            "ecosystem".into(),
            "categories".into(),
            "tags".into(),
            "hot-topics".into(),
        ];
        let merged = merge_preferences_patch(
            &base,
            json!({
                "appearance": "light",
                "themeOption": "GEEK_BLUE"
            }),
        )
        .unwrap();
        assert_eq!(merged.appearance, "light");
        assert_eq!(merged.theme_option, "GEEK_BLUE");
        assert!(!merged.compact_feed);
        assert_eq!(merged.reader_font_step, 2);
        assert_eq!(merged.discover_section_order[0], "ecosystem");
    }

    #[test]
    fn export_cross_language_swift_contract_fixtures() {
        use crate::bridge::SiteHttpResponse;
        use crate::ech_desktop::EchDesktopSnapshot;

        let profile = UserProfile {
            user_id: 42,
            username: "alice".into(),
            display_name: "Alice Wonderland".into(),
            avatar_template: "/user_avatar/linux.do/alice/{size}/1.png".into(),
            animated_avatar: None,
            trust_level: 3,
            user_title: Some("活跃会员".into()),
            can_use_templates: Some(true),
            admin: false,
            moderator: true,
        };
        let draft = LocalDraftRecord {
            key: "new_topic".into(),
            action: "createTopic".into(),
            topic_id: None,
            post_id: None,
            reply_to_post_number: None,
            category_id: Some(4),
            title: "Rust 跨端核心测试草稿".into(),
            raw: "这是草稿正文内容".into(),
            tags: vec!["rust".into(), "ios".into()],
            sequence: 3,
            updated_at: 1_765_950_000_000,
        };
        let mut persisted = PersistedState::default();
        persisted.current_user = Some(profile.clone());
        persisted.unread_notifications = 5;
        persisted.read_floors.insert("1024".into(), 18);
        persisted.drafts.insert(draft.key.clone(), draft);
        let boot_state = FfiBootstrapState::from(&persisted);

        let bundle = json!({
            "bootstrap": {
                "isAuthorized": true,
                "sessionGeneration": 7u64,
                "recentBrowserLoginMs": 0u64,
                "state": boot_state,
                "platform": "ios",
            },
            "responses": {
                "ok200": SiteHttpResponse {
                    status: 200,
                    body: "{\"topic_list\":{\"topics\":[]}}".into(),
                    is_challenge: false,
                    is_unauthenticated: false,
                    rate_limited_ms: None,
                    diag: None,
                },
                "unauth401": SiteHttpResponse {
                    status: 401,
                    body: "{\"errors\":[\"not logged in\"]}".into(),
                    is_challenge: false,
                    is_unauthenticated: true,
                    rate_limited_ms: None,
                    diag: None,
                },
                "rateLimit429": SiteHttpResponse {
                    status: 429,
                    body: "{\"extras\":{\"wait_seconds\":12}}".into(),
                    is_challenge: false,
                    is_unauthenticated: false,
                    rate_limited_ms: Some(12_000),
                    diag: None,
                },
                "challenge403": SiteHttpResponse {
                    status: 403,
                    body: "<html>Just a moment...</html>".into(),
                    is_challenge: true,
                    is_unauthenticated: false,
                    rate_limited_ms: None,
                    diag: None,
                },
            },
            "echSnapshot": EchDesktopSnapshot {
                supported: true,
                active: true,
                mode: "smart_auto".into(),
                listen_port: 18443,
                sticky_ip: "104.26.10.2".into(),
                proxy_or_vpn_active: false,
                tun_active: false,
                upstream_fake_ip: false,
                http_proxy: String::new(),
                route_iface: "en0".into(),
                vpn_yielded: false,
                ech_handshake_count: 3,
                last_ech_accepted: true,
                status_subtitle: "智能 ECH 已激活".into(),
                diag_line: "mode=smart_auto ech=true".into(),
            },
            "events": {
                "verifyPill": { "visible": true, "round": 2u64, "stage": "recovering" },
                "challengeLoopShow": ChallengeLoopHintPayload::new(
                    true,
                    LOOP_HINT_ENV_SYSTEM_PROXY,
                    "smart_auto",
                ),
                "challengeLoopTun": ChallengeLoopHintPayload::new(
                    true,
                    LOOP_HINT_ENV_TUN,
                    "smart_auto",
                ),
                "challengeLoopFakeIp": ChallengeLoopHintPayload::new(
                    true,
                    LOOP_HINT_ENV_FAKE_IP,
                    "smart_auto",
                ),
                "challengeLoopDirect": ChallengeLoopHintPayload::new(
                    true,
                    LOOP_HINT_ENV_DIRECT,
                    "smart_auto",
                ),
                "challengeLoopHide": ChallengeLoopHintPayload::new(
                    false,
                    LOOP_HINT_ENV_DIRECT,
                    "smart_auto",
                ),
                "sessionLoginHint": { "username": "alice", "needed": true },
            }
        });

        assert_eq!(bundle["responses"]["ok200"]["isUnauthenticated"], false);
        assert_eq!(bundle["responses"]["unauth401"]["isUnauthenticated"], true);
        assert_eq!(bundle["responses"]["rateLimit429"]["rateLimitedMs"], 12_000);
        assert_eq!(bundle["responses"]["challenge403"]["isChallenge"], true);
        assert_eq!(
            bundle["bootstrap"]["state"]["currentUser"]["displayName"],
            "Alice Wonderland"
        );

        if let Ok(out_path) = std::env::var("LINDO_SWIFT_CONTRACT_FIXTURE_OUT") {
            if !out_path.trim().is_empty() {
                std::fs::write(out_path, serde_json::to_string_pretty(&bundle).unwrap()).unwrap();
            }
        }
    }

    struct DummyTestHost;
    impl CoreHostBackend for DummyTestHost {
        fn emit_json(&self, _event: &str, _payload: Value) {}
        fn open_external_url(&self, _url: &str) -> Result<(), String> {
            Ok(())
        }
        fn is_main_window_visible(&self) -> bool {
            true
        }
        fn app_version(&self) -> Option<String> {
            Some("1.1.66-beta.1".to_string())
        }
        fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
            None
        }
    }

    fn make_test_user(id: i64, username: &str) -> UserProfile {
        UserProfile {
            user_id: id,
            username: username.to_string(),
            display_name: username.to_string(),
            avatar_template: String::new(),
            animated_avatar: None,
            trust_level: 2,
            user_title: None,
            can_use_templates: None,
            admin: false,
            moderator: false,
        }
    }

    #[tokio::test]
    async fn ffi_draft_and_badge_commands_enforce_session_ownership_sequence_and_disk_errors() {
        use crate::legacy::{apply_switch_saved_account_state, SavedAccountEntry};

        let dir = std::env::temp_dir().join(format!(
            "lindo_ffi_draft_isolation_{}",
            uuid::Uuid::new_v4().simple()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let state_path = dir.join("tauri_state.json");
        let host = CoreHostHandle::from_arc(Arc::new(DummyTestHost));

        let mut initial = PersistedState::default();
        initial.current_user = Some(make_test_user(101, "alice"));
        initial.raw_cookies = "_t=alice_tok".into();
        initial.unread_notifications = 7;
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(101, "alice"),
            cookies: "_t=alice_tok".into(),
            needs_login: false,
            unread_notifications: 7,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(202, "bob"),
            cookies: "_t=bob_tok".into(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });

        let engine = BridgeEngine::new(initial);
        let alice_gen = engine.current_session_generation();

        // 1. Alice saves v1 draft on real disk
        let save_v1 = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "Alice v1",
                    "sequence": 1,
                    "updatedAt": 1000
                }
            }),
            &state_path,
        )
        .await
        .expect("Alice v1 save succeeds");
        assert_eq!(save_v1["saved"], true);
        assert_eq!(save_v1["sequence"], 1);

        // 2. R2-03: Block `.json.tmp` with a directory -> save v2 and delete MUST fail and keep v1 in memory & disk!
        let tmp_blocker = state_path.with_extension("json.tmp");
        std::fs::create_dir_all(&tmp_blocker).unwrap();
        let blocked_save = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "Alice v2 disk fail",
                    "sequence": 2,
                    "updatedAt": 2000
                }
            }),
            &state_path,
        )
        .await;
        assert!(blocked_save.is_err(), "disk write failure must return Err over FFI");
        assert_eq!(
            engine.state.lock().unwrap().drafts["topic_42_reply_3"].raw,
            "Alice v1",
            "in-memory state must roll back when disk write fails"
        );
        let blocked_del = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "delete_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen }
            }),
            &state_path,
        )
        .await;
        assert!(blocked_del.is_err(), "disk delete failure must return Err over FFI");
        let disk_after_fault: PersistedState =
            serde_json::from_str(&std::fs::read_to_string(&state_path).unwrap()).unwrap();
        assert_eq!(disk_after_fault.drafts["topic_42_reply_3"].raw, "Alice v1");
        std::fs::remove_dir_all(&tmp_blocker).unwrap();

        // 3. R2-02: Monotonic sequence & versioned delete (`maxSequence`)
        let save_v3 = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "Alice newer v3",
                    "sequence": 3,
                    "updatedAt": 3000
                }
            }),
            &state_path,
        )
        .await
        .unwrap();
        assert_eq!(save_v3["sequence"], 3);

        // Out-of-order late save with sequence=2 must NOT overwrite sequence=3
        let stale_save = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "Alice late v2",
                    "sequence": 2,
                    "updatedAt": 2500
                }
            }),
            &state_path,
        )
        .await
        .unwrap();
        assert_eq!(stale_save["stale"], true);
        assert_eq!(
            engine.state.lock().unwrap().drafts["topic_42_reply_3"].raw,
            "Alice newer v3"
        );

        // Late publish receipt for sequence=1 must NOT delete sequence=3!
        let guarded_del = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "delete_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "maxSequence": 1,
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen }
            }),
            &state_path,
        )
        .await
        .unwrap();
        assert_eq!(guarded_del["deleted"], false);
        assert_eq!(guarded_del["keptNewerSequence"], 3);
        assert!(engine.state.lock().unwrap().drafts.contains_key("topic_42_reply_3"));

        // 4. R2-01 & R2-07: Switch to Bob, then send late Alice save/delete/badge commands -> ALL rejected!
        {
            let mut st = engine.state.lock().unwrap();
            assert!(apply_switch_saved_account_state(&mut st, "bob").is_some());
            try_save_state_to_path(&st, &state_path).unwrap();
        }
        let bob_boot = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "bootstrap_state",
            json!({}),
            &state_path,
        )
        .await
        .unwrap();
        assert_eq!(bob_boot["state"]["currentUser"]["username"], "bob");
        assert_eq!(
            bob_boot["state"]["unreadNotifications"], 0,
            "Bob must not inherit Alice's unread=7"
        );

        let cross_acct_save = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "private Alice leaked!",
                    "sequence": 9,
                    "updatedAt": 9000
                }
            }),
            &state_path,
        )
        .await;
        assert!(cross_acct_save.is_err(), "Alice's delayed draft save must be rejected when Bob is active");

        let cross_acct_badge = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "set_unread_badge",
            json!({
                "count": 99,
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen }
            }),
            &state_path,
        )
        .await;
        assert!(cross_acct_badge.is_err(), "Alice's delayed unread badge update must be rejected for Bob");

        let disk_bob: PersistedState =
            serde_json::from_str(&std::fs::read_to_string(&state_path).unwrap()).unwrap();
        assert_eq!(disk_bob.current_user.as_ref().unwrap().username, "bob");
        assert!(disk_bob.drafts.is_empty(), "Bob's disk drafts must stay completely clean");
        assert_eq!(disk_bob.unread_notifications, 0);

        let _ = std::fs::remove_dir_all(&dir);
    }

    struct RecordingTestHost {
        events: std::sync::Mutex<Vec<(String, Value)>>,
    }

    impl RecordingTestHost {
        fn new() -> Self {
            Self {
                events: std::sync::Mutex::new(Vec::new()),
            }
        }
        fn count_event(&self, name: &str) -> usize {
            self.events
                .lock()
                .unwrap()
                .iter()
                .filter(|(e, _)| e == name)
                .count()
        }
    }

    impl CoreHostBackend for RecordingTestHost {
        fn emit_json(&self, event: &str, payload: Value) {
            self.events
                .lock()
                .unwrap()
                .push((event.to_string(), payload));
        }
        fn open_external_url(&self, _url: &str) -> Result<(), String> {
            Ok(())
        }
        fn is_main_window_visible(&self) -> bool {
            true
        }
        fn app_version(&self) -> Option<String> {
            Some("1.1.66-beta.1".to_string())
        }
        fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
            None
        }
    }

    #[tokio::test]
    async fn round3_logout_disk_faults_switch_rollback_guest_drafts_post_delete_stale_and_dock_badge() {
        use crate::bridge::TEST_NATIVE_CALL_HOOK;
        use crate::legacy::{load_or_migrate_state_from_paths, SavedAccountEntry};
        use std::sync::atomic::{AtomicBool, AtomicUsize};

        let dir = std::env::temp_dir().join(format!(
            "lindo_ffi_round3_{}",
            uuid::Uuid::new_v4().simple()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let state_path = dir.join("tauri_state.json");
        let legacy_path = dir.join("session.properties");
        let tmp_blocker = state_path.with_extension("json.tmp");

        let rec_host = Arc::new(RecordingTestHost::new());
        let host = CoreHostHandle::from_arc(Arc::clone(&rec_host) as Arc<dyn CoreHostBackend>);

        let mut bob_drafts = HashMap::new();
        bob_drafts.insert(
            "new_topic".to_string(),
            LocalDraftRecord {
                key: "new_topic".into(),
                action: "createTopic".into(),
                topic_id: None,
                post_id: None,
                reply_to_post_number: None,
                category_id: Some(7),
                title: "Bob existing title".into(),
                raw: "Bob existing body".into(),
                tags: Vec::new(),
                sequence: 4,
                updated_at: 1000,
            },
        );

        let mut initial = PersistedState::default();
        initial.current_user = Some(make_test_user(101, "alice"));
        initial.raw_cookies = "_t=alice_secret_tok".into();
        initial.unread_notifications = 7;
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(101, "alice"),
            cookies: "_t=alice_secret_tok".into(),
            needs_login: false,
            unread_notifications: 7,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(202, "bob"),
            cookies: "_t=bob_secret_tok".into(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: bob_drafts,
            pinned_topics: Vec::new(),
        });
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(303, "charlie"),
            cookies: "_t=charlie_secret_tok".into(),
            needs_login: false,
            unread_notifications: 3,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        try_save_state_to_path(&initial, &state_path).unwrap();

        let engine = BridgeEngine::new(initial);
        let fail_first_set_cookies = Arc::new(AtomicBool::new(false));
        let block_second_disk_write_on_reset = Arc::new(AtomicBool::new(false));
        let set_cookies_calls = Arc::new(AtomicUsize::new(0));
        let dock_badges: Arc<std::sync::Mutex<Vec<String>>> =
            Arc::new(std::sync::Mutex::new(Vec::new()));

        let fail_sc = Arc::clone(&fail_first_set_cookies);
        let block_2nd = Arc::clone(&block_second_disk_write_on_reset);
        let sc_calls = Arc::clone(&set_cookies_calls);
        let badges_ref = Arc::clone(&dock_badges);
        let tmp_for_hook = tmp_blocker.clone();

        let hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "init" | "navigate" | "sweepAuthCookies" | "deleteCookie" => Ok(json!(true)),
                "resetAccountBrowser" => {
                    // When armed, block the 2nd (final commit) disk write right after the 1st write succeeded!
                    if block_2nd.swap(false, Ordering::SeqCst) {
                        let _ = std::fs::create_dir_all(&tmp_for_hook);
                    }
                    Ok(json!(true))
                }
                "cookies" => Ok(json!({ "cookies": [] })),
                "evaluate" => Ok(json!(true)),
                "setCookies" => {
                    sc_calls.fetch_add(1, Ordering::SeqCst);
                    if fail_sc.swap(false, Ordering::SeqCst) {
                        return Err("simulated WebKit setCookies failure".to_string());
                    }
                    Ok(json!(true))
                }
                "setDockBadge" => {
                    let lbl = params
                        .get("label")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string();
                    badges_ref.lock().unwrap().push(lbl);
                    Ok(json!(true))
                }
                _ => Ok(Value::Null),
            });

        TEST_NATIVE_CALL_HOOK
            .scope(hook, async {
                // --- R3-07: Save v2 -> Delete maxSequence=2 -> Late Save v1 MUST be rejected on disk & memory ---
                let gen1 = engine.current_session_generation();
                assert_eq!(gen1, 1);
                let s_v2 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "topic_42_reply_3",
                        "expectedGeneration": gen1,
                        "expectedSession": { "username": "alice", "generation": gen1 },
                        "draft": {
                            "key": "topic_42_reply_3",
                            "action": "reply",
                            "topicId": 42,
                            "replyToPostNumber": 3,
                            "title": "",
                            "raw": "v2 content",
                            "sequence": 2,
                            "updatedAt": 2000
                        }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(s_v2["saved"], true);

                let d_v2 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "delete_local_draft",
                    json!({
                        "key": "topic_42_reply_3",
                        "maxSequence": 2,
                        "expectedGeneration": gen1,
                        "expectedSession": { "username": "alice", "generation": gen1 }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(d_v2["deleted"], true);

                let late_v1 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "topic_42_reply_3",
                        "expectedGeneration": gen1,
                        "expectedSession": { "username": "alice", "generation": gen1 },
                        "draft": {
                            "key": "topic_42_reply_3",
                            "action": "reply",
                            "topicId": 42,
                            "replyToPostNumber": 3,
                            "title": "",
                            "raw": "resurrected v1",
                            "sequence": 1,
                            "updatedAt": 1000
                        }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(late_v1["saved"], false, "R3-07: late v1 after v2 delete must not save");
                assert_eq!(late_v1["stale"], true);
                let reloaded_after_del = load_or_migrate_state_from_paths(&state_path, &legacy_path);
                assert!(
                    !reloaded_after_del.drafts.contains_key("topic_42_reply_3"),
                    "R3-07: deleted draft must remain absent on disk after late v1 save"
                );

                // --- R3-03: Switch Alice -> Bob fails on `setCookies` -> rolls back to Alice, bumps gen to 2, emits state-updated ---
                let events_before = rec_host.count_event("lindo://state-updated");
                fail_first_set_cookies.store(true, Ordering::SeqCst);
                let failed_switch = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "switch_account",
                    json!({ "username": "bob" }),
                    &state_path,
                )
                .await;
                assert!(failed_switch.is_err(), "setCookies failure must return Err");
                let gen2 = engine.current_session_generation();
                assert_eq!(gen2, 2, "session_generation incremented monotonically");
                assert!(
                    rec_host.count_event("lindo://state-updated") > events_before,
                    "R3-03: rollback must emit lindo://state-updated so host syncs new generation"
                );
                assert!(!engine.state.lock().unwrap().account_change_pending);
                assert_eq!(
                    engine.state.lock().unwrap().current_user.as_ref().unwrap().username,
                    "alice"
                );
                // Old generation 1 write rejected, refreshed generation 2 write succeeds!
                assert!(dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "topic_88",
                        "expectedGeneration": 1,
                        "expectedSession": { "username": "alice", "generation": 1 },
                        "draft": { "key": "topic_88", "action": "reply", "raw": "old gen", "sequence": 1 }
                    }),
                    &state_path,
                )
                .await
                .is_err());
                assert!(dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "topic_88",
                        "expectedGeneration": gen2,
                        "expectedSession": { "username": "alice", "generation": gen2 },
                        "draft": { "key": "topic_88", "action": "reply", "raw": "new gen ok", "sequence": 1 }
                    }),
                    &state_path,
                )
                .await
                .is_ok());

                // --- R3-10: Native dock/app-icon badge updates immediately on offline account switch (7 -> 0 -> 3) ---
                dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "set_unread_badge",
                    json!({
                        "count": 7,
                        "expectedGeneration": gen2,
                        "expectedSession": { "username": "alice", "generation": gen2 }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(dock_badges.lock().unwrap().last().map(String::as_str), Some("7"));

                // Switch Alice (7) -> Bob (0): native badge immediately becomes "" (0) without needing online notifications fetch!
                let sw_bob = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "switch_account",
                    json!({ "username": "bob" }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(sw_bob, json!(true));
                assert_eq!(
                    dock_badges.lock().unwrap().last().map(String::as_str),
                    Some(""),
                    "R3-10: switching 7 -> 0 must immediately clear native app icon badge"
                );

                // Switch Bob (0) -> Charlie (3): native badge immediately becomes "3"!
                let sw_charlie = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "switch_account",
                    json!({ "username": "charlie" }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(sw_charlie, json!(true));
                assert_eq!(
                    dock_badges.lock().unwrap().last().map(String::as_str),
                    Some("3"),
                    "R3-10: switching 0 -> 3 must immediately update native app icon badge to 3"
                );

                // --- R3-01: Block 1st write AND block 2nd (final) write during logout_account ---
                // Fault A: Block 1st write (`begin_account_change`)
                std::fs::create_dir_all(&tmp_blocker).unwrap();
                let logout_fault_1 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "logout_account",
                    json!({ "removeSaved": false }),
                    &state_path,
                )
                .await;
                assert!(logout_fault_1.is_err(), "R3-01: 1st disk write failure must fail logout");
                assert_eq!(
                    engine.state.lock().unwrap().current_user.as_ref().unwrap().username,
                    "charlie",
                    "R3-01: failed logout must not falsely turn memory into guest"
                );
                std::fs::remove_dir_all(&tmp_blocker).unwrap();

                // Fault B: Allow 1st write, block 2nd (final commit) write!
                block_second_disk_write_on_reset.store(true, Ordering::SeqCst);
                let logout_fault_2 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "logout_account",
                    json!({ "removeSaved": true }),
                    &state_path,
                )
                .await;
                assert!(logout_fault_2.is_err(), "R3-01: final disk write failure must fail logout");
                assert_eq!(
                    engine.state.lock().unwrap().current_user.as_ref().unwrap().username,
                    "charlie",
                    "R3-01: final disk failure must roll back active user to match disk"
                );
                std::fs::remove_dir_all(&tmp_blocker).unwrap();

                // Unblocked retry of logout succeeds AND cold-reloading from disk stays guest with empty `_t`!
                dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "logout_account",
                    json!({ "removeSaved": false }),
                    &state_path,
                )
                .await
                .expect("retry logout after disk unblocked succeeds");
                let disk_logged_out = load_or_migrate_state_from_paths(&state_path, &legacy_path);
                assert!(disk_logged_out.current_user.is_none(), "R3-01: cold reload after logout is guest");
                assert!(!disk_logged_out.raw_cookies.contains("_t="), "R3-01: auth cookie wiped on disk");

                // --- R3-02: Guest draft saved in guest state survives switching into Bob AND preserves Bob's own `new_topic` ---
                let guest_gen = engine.current_session_generation();
                let guest_save = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "new_topic",
                        "expectedGeneration": guest_gen,
                        "requireAnonymous": true,
                        "draft": {
                            "key": "new_topic",
                            "action": "createTopic",
                            "title": "Guest Draft Title",
                            "raw": "Guest Draft Body",
                            "sequence": 1,
                            "updatedAt": 5000
                        }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(guest_save["saved"], true);

                // Switch into Bob (who ALSO has his own `new_topic` draft!)
                dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "switch_account",
                    json!({ "username": "bob" }),
                    &state_path,
                )
                .await
                .unwrap();
                let disk_bob_with_guest = load_or_migrate_state_from_paths(&state_path, &legacy_path);
                assert_eq!(
                    disk_bob_with_guest.drafts["new_topic"].raw,
                    "Bob existing body",
                    "R3-02: Bob's own same-key draft must remain intact"
                );
                assert_eq!(
                    disk_bob_with_guest.guest_drafts["new_topic"].raw,
                    "Guest Draft Body",
                    "R3-02: Guest draft must be preserved in guestDrafts on disk"
                );

                // Logging out back to guest restores the guest draft!
                dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "logout_account",
                    json!({ "removeSaved": false }),
                    &state_path,
                )
                .await
                .unwrap();
                let disk_back_to_guest = load_or_migrate_state_from_paths(&state_path, &legacy_path);
                assert_eq!(
                    disk_back_to_guest.drafts["new_topic"].raw,
                    "Guest Draft Body",
                    "R3-02: logging out restores preserved guest draft"
                );
            })
            .await;

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn reentrant_lindo_core_start_inside_callback_returns_minus4_without_deadlock() {
        extern "C" fn dummy_cb(
            _user_ctx: *mut c_void,
            _call_id: u64,
            _event_or_error: *const c_char,
            _payload_json: *const c_char,
        ) {
        }

        // Simulate being inside an active FFI callback on the current thread.
        IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get() + 1));
        let dir_c = CString::new("/tmp/lindo-reentrant-test").unwrap();
        let ver_c = CString::new("1.1.77-test").unwrap();
        let rc = lindo_core_start(
            dir_c.as_ptr(),
            ver_c.as_ptr(),
            std::ptr::null_mut(),
            Some(dummy_cb),
            None,
        );
        IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get().saturating_sub(1)));
        assert_eq!(rc, -4);
    }

    #[test]
    fn active_call_slot_rejects_duplicate_call_id_and_guards_seq_removal() {
        let mut active: HashMap<u64, (u64, ActiveCallSlot)> = HashMap::new();
        let seq1 = ACTIVE_CALL_SEQ.fetch_add(1, Ordering::Relaxed);
        active.insert(77, (seq1, ActiveCallSlot::Starting));
        assert!(active.contains_key(&77), "duplicate call_id must be detected before spawn");

        // Cancelling before start transitions slot to CancelledBeforeStart so late registration aborts immediately
        if let Some((seq, ActiveCallSlot::Starting)) = active.remove(&77) {
            active.insert(77, (seq, ActiveCallSlot::CancelledBeforeStart));
        }
        assert!(matches!(
            active.get(&77),
            Some((s, ActiveCallSlot::CancelledBeforeStart)) if *s == seq1
        ));
        active.remove(&77);

        // Newer seq on same call_id cannot be removed by an older task's cleanup
        let seq2 = ACTIVE_CALL_SEQ.fetch_add(1, Ordering::Relaxed);
        active.insert(77, (seq2, ActiveCallSlot::Starting));
        if active.get(&77).is_some_and(|(s, _)| *s == seq1) {
            active.remove(&77);
        }
        assert!(active.contains_key(&77), "stale seq cleanup must never remove newer call_id slot");
    }
}

fn merge_preferences_patch(
    existing: &UserPreferences,
    patch: Value,
) -> Result<UserPreferences, String> {
    let mut merged = serde_json::to_value(existing).map_err(|e| format!("serialize prefs: {e}"))?;
    match patch {
        Value::Object(map) => {
            if let Some(base_map) = merged.as_object_mut() {
                for (k, v) in map {
                    if !v.is_null() {
                        base_map.insert(k, v);
                    }
                }
            }
            serde_json::from_value(merged).map_err(|e| format!("invalid preferences: {e}"))
        }
        other => serde_json::from_value(other).map_err(|e| format!("invalid preferences: {e}")),
    }
}
