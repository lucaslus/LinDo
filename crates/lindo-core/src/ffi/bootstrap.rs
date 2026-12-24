// @contract
// Owned state:    none (delegates lifecycle to NATIVE_FFI_HOST)
// Inputs/Events:  lindo_core_start, FfiBootstrapState, FfiAccountSummary
// Forbidden:      panicking across C-ABI boundary
// Log tag:        [ffi.bootstrap]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib ffi::tests

use super::*;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct FfiAccountSummary {
    pub(super) profile: UserProfile,
    pub(super) needs_login: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct FfiBootstrapState {
    pub(super) current_user: Option<UserProfile>,
    pub(super) expired_username: Option<String>,
    pub(super) unread_notifications: i32,
    pub(super) saved_accounts: Vec<FfiAccountSummary>,
    pub(super) preferences: UserPreferences,
    pub(super) read_floors: HashMap<String, i32>,
    pub(super) drafts: HashMap<String, LocalDraftRecord>,
    pub(super) guest_drafts: HashMap<String, LocalDraftRecord>,
    pub(super) pinned_topics: Vec<PinnedTopicRecord>,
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
        let engine = BridgeEngine::new_for_app(initial_state);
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

