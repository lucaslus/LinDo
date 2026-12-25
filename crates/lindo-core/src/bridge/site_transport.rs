// @contract
// Owned state:    NEXT_REQ_ID, PENDING_CALLS (native macOS/iOS reply map), FetchRecovery, TimingBackoff
// Inputs/Events:  native_call, discourse_call, request*, upload*, note_timing_response
// Forbidden:      retrying non-idempotent writes on 5xx/timeout
// Log tag:        [bridge.site_transport]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test discourse_bdd

use super::*;

pub fn enable_high_refresh() {
    #[cfg(any(target_os = "macos", target_os = "ios"))]
    unsafe {
        lindo_bridge_enable_high_refresh();
    }
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
pub(super) type PendingMap = StdMutex<HashMap<i64, oneshot::Sender<Result<Value, String>>>>;
#[cfg(any(target_os = "macos", target_os = "ios"))]
pub(super) static NEXT_REQ_ID: AtomicI64 = AtomicI64::new(1);
#[cfg(any(target_os = "macos", target_os = "ios"))]
pub(super) static PENDING_CALLS: OnceLock<PendingMap> = OnceLock::new();

#[cfg(any(target_os = "macos", target_os = "ios"))]
pub(super) fn pending_map() -> &'static PendingMap {
    PENDING_CALLS.get_or_init(|| StdMutex::new(HashMap::new()))
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
pub(super) extern "C" fn on_native_bridge_reply(request: i64, raw: *const c_char) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        on_native_bridge_reply_inner(request, raw);
    }));
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
pub(super) fn on_native_bridge_reply_inner(request: i64, raw: *const c_char) {
    let text = if raw.is_null() {
        "{}".to_string()
    } else {
        unsafe { CStr::from_ptr(raw).to_string_lossy().into_owned() }
    };
    let parsed: Value = serde_json::from_str(&text).unwrap_or_else(|_| json!({"error": "Invalid JSON"}));
    if request == 0 {
        if let Some(redirect) = parsed
            .get("value")
            .and_then(|v| v.get("redirect"))
            .and_then(|v| v.as_str())
            .map(|s| s.to_string())
        {
            let left_site_window = parsed["value"]["leftSiteWindow"] == true;
            if let Some(app) = global_core_host().cloned() {
                spawn_async(async move {
                    if let Some(engine) = app.bridge_engine() {
                        let _ = engine.handle_window_redirect(&app, &redirect, left_site_window).await;
                    }
                });
            }
        } else if parsed
            .get("value")
            .and_then(|v| v.get("browserAuth"))
            .and_then(|v| v.as_bool())
            == Some(true)
        {
            if let Some(app) = global_core_host().cloned() {
                spawn_async(async move {
                    if let Some(engine) = app.bridge_engine() {
                        // The panel closed itself before notifying us. Let its account rollback finish first.
                        drop(engine.verify_lock.lock().await);
                        match engine.start_browser_one_click_auth(&app) {
                            Err(error) => { let _ = app.emit("lindo://auth-notice", error); }
                            Ok(_) => {
                                let _ = app.emit(
                                    "lindo://auth-notice",
                                    "已在默认浏览器打开授权页，点击「授权」并在浏览器弹窗确认「打开 Lindo」即可完成登录",
                                );
                                let _ = app.emit(
                                    "lindo://diag-event",
                                    json!({
                                        "level": "INFO",
                                        "category": "AUTH",
                                        "tag": "AuthPending",
                                        "summary": "已切换至默认浏览器授权页，等待点击「授权」返回"
                                    }),
                                );
                            }
                        }
                    }
                });
            }
        } else if let Some(target_mode) = parsed
            .get("value")
            .and_then(|v| v.get("switchNetworkMode"))
            .and_then(|v| v.as_str())
            .map(str::to_string)
        {
            if let Some(app) = global_core_host().cloned() {
                spawn_async(async move {
                    if let Some(engine) = app.bridge_engine() {
                        let _ = engine
                            .switch_site_window_network_mode(&app, &target_mode)
                            .await;
                    }
                });
            }
        } else if parsed
            .get("value")
            .and_then(|v| v.get("forceEchDirect"))
            .and_then(|v| v.as_bool())
            == Some(true)
        {
            if let Some(app) = global_core_host().cloned() {
                spawn_async(async move {
                    if let Some(engine) = app.bridge_engine() {
                        let _ = engine.switch_site_window_to_force_direct(&app).await;
                    }
                });
            }
        } else if let Some(net_sig) = parsed
            .get("value")
            .and_then(|v| v.get("networkChanged"))
            .and_then(|v| v.as_str())
            .map(|s| s.to_string())
        {
            if let Some(app) = global_core_host().cloned() {
                spawn_async(async move {
                    if let Some(engine) = app.bridge_engine() {
                        engine.on_network_changed(&app, &net_sig).await;
                    }
                });
            }
        } else {
            if let Some(diag) = parsed.get("value").and_then(|v| v.get("bridgeDiag")) {
                let level = diag.get("level").and_then(|v| v.as_str()).unwrap_or("WARN");
                let category = diag.get("category").and_then(|v| v.as_str()).unwrap_or("BRIDGE");
                let tag = diag.get("tag").and_then(|v| v.as_str()).unwrap_or("WebKit");
                let summary = diag
                    .get("summary")
                    .and_then(|v| v.as_str())
                    .unwrap_or("Apple WebKit bridge event");
                let detail = diag.get("detail").and_then(|v| v.as_str());
                if let Some(app) = global_core_host() {
                    emit_diag(app, level, category, tag, summary, detail);
                } else {
                    record_native_diag_ring(level, category, tag, summary, detail);
                }
            }
            if parsed
                .get("value")
                .and_then(|v| v.get("cfVerifyEvent"))
                .is_some()
            {
                if let Some(app) = global_core_host() {
                    if let Some(engine) = app.bridge_engine() {
                        engine.notify_verify_event();
                    }
                }
            }
        }
        return;
    }
    let sender = pending_map().lock().ok().and_then(|mut m| m.remove(&request));
    if let Some(tx) = sender {
        if let Some(err) = parsed.get("error").and_then(|e| e.as_str()) {
            let _ = tx.send(Err(err.to_string()));
        } else {
            let _ = tx.send(Ok(parsed.get("value").cloned().unwrap_or(Value::Null)));
        }
    }
}

#[cfg(test)]
tokio::task_local! {
    pub(crate) static TEST_NATIVE_CALL_HOOK: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync>;
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
#[doc(hidden)]
pub async fn native_call(method: &str, params: Value, timeout_secs: u64) -> Result<Value, String> {
    #[cfg(test)]
    if let Ok(res) = TEST_NATIVE_CALL_HOOK.try_with(|hook| hook(method, &params)) {
        return res;
    }
    #[cfg(target_os = "ios")]
    if crate::host_webview_ffi::has_webview_executor() {
        return crate::host_webview_ffi::dispatch_webview_command(method, params, timeout_secs)
            .await;
    }
    struct PendingNativeCallGuard {
        id: i64,
        completed: bool,
    }
    impl Drop for PendingNativeCallGuard {
        fn drop(&mut self) {
            if !self.completed {
                let mut map = pending_map().lock().unwrap();
                map.remove(&self.id);
            }
        }
    }

    let id = NEXT_REQ_ID.fetch_add(1, Ordering::Relaxed);
    let (tx, rx) = oneshot::channel();
    pending_map()
        .lock()
        .map_err(|_| "Bridge mutex poisoned".to_string())?
        .insert(id, tx);
    let mut pending_guard = PendingNativeCallGuard {
        id,
        completed: false,
    };
    let payload = json!({ "method": method, "params": params }).to_string();
    let c_payload = CString::new(payload).map_err(|_| "NUL byte in command".to_string())?;
    unsafe {
        lindo_bridge_command(id, c_payload.as_ptr(), on_native_bridge_reply);
    }
    match tokio::time::timeout(Duration::from_secs(timeout_secs), rx).await {
        Ok(Ok(res)) => {
            pending_guard.completed = true;
            res
        }
        Ok(Err(_)) => {
            pending_guard.completed = true;
            Err("Bridge channel closed".to_string())
        }
        Err(_) => Err(format!("Native WebKit command timed out: {method}")),
    }
}

#[cfg(not(any(target_os = "macos", target_os = "ios")))]
#[doc(hidden)]
pub async fn native_call(method: &str, params: Value, timeout_secs: u64) -> Result<Value, String> {
    #[cfg(test)]
    if let Ok(res) = TEST_NATIVE_CALL_HOOK.try_with(|hook| hook(method, &params)) {
        return res;
    }
    crate::platform_bridge::native_webview_call(global_core_host(), method, params, timeout_secs)
        .await
}


#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SiteHttpResponse {
    pub status: u16,
    pub body: String,
    pub is_challenge: bool,
    pub is_unauthenticated: bool,
    pub rate_limited_ms: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub diag: Option<SiteHttpDiag>,
}

// A missing duration is meaningful: keep the 429 and let the user decide when to retry.
pub(super) fn server_wait_ms(response: &Value, now_secs: i64) -> Option<u64> {
    server_wait_hint(response, now_secs).map(|(ms, _)| ms)
}

pub(super) fn server_wait_hint(response: &Value, now_secs: i64) -> Option<(u64, &'static str)> {
    if response["status"].as_u64() != Some(429) {
        return None;
    }
    let body = response["body"].as_str().unwrap_or("");
    let body = if body.trim_start().starts_with('<') { "" } else { body };
    // Reuse the canonical policy parser in priority order. A malformed higher-priority
    // header must not be credited for a duration obtained from a later source.
    let now_ms = now_secs.saturating_mul(1_000);
    for (source, retry, reset, payload) in [
        ("retry-after", response["retryAfter"].as_str(), None, ""),
        ("rate-limit-reset", None, response["rateLimitReset"].as_str(), ""),
        ("body", None, None, body),
    ] {
        if retry.is_none() && reset.is_none() && payload.is_empty() { continue; }
        let payload_opt = (!payload.is_empty()).then_some(payload);
        if let Some(ms) = crate::unified_net_guard::server_retry_after_ms(retry, reset, payload_opt, now_ms).filter(|m| *m > 0) {
            return Some(((ms as u64).min(604_800_000), source));
        }
    }
    None
}


pub(super) fn local_csrf_cooldown(reply: &Value) -> Option<SiteHttpResponse> {
    if reply["status"] != 429 || reply["localCooldown"] != true {
        return None;
    }
    Some(SiteHttpResponse {
        status: 429,
        body: reply["body"].as_str().unwrap_or_default().to_owned(),
        is_challenge: false,
        is_unauthenticated: false,
        rate_limited_ms: None,
        diag: Some(SiteHttpDiag {
            response_source: Some("local".into()),
            target_dispatched: Some(false),
            local_cooldown: true,
            ..Default::default()
        }),
    })
}

#[cfg(test)]
pub(super) fn login_preflight_needs_verification(status: u16, challenged: bool) -> Result<bool, &'static str> {
    match (status, challenged) {
        (429, _) => Err("站点请求较频繁，请稍后再试"),
        (_, true) => Ok(true),
        (200..=299, false) => Ok(false),
        (0, false) => Err("连接站点失败，请检查网络后重试"),
        _ => Err("站点暂时无法准备登录会话，请稍后再试"),
    }
}

impl SiteHttpResponse {
    pub(super) fn cooldown(remaining_ms: u64) -> Self {
        Self {
            status: 429,
            body: r#"{"errors":["请求较频繁，请稍后再试"],"localCooldown":true}"#.into(),
            is_challenge: false,
            is_unauthenticated: false,
            rate_limited_ms: Some(remaining_ms),
            diag: Some(SiteHttpDiag { local_cooldown: true, ..Default::default() }),
        }
    }

    /// Returned when a passive background poll is locally deferred because the hidden bridge
    /// is still lazy-uninitialized (cold guest) or idle-evicted on `about:blank`.
    /// MUST NEVER impersonate server HTTP 429 ("请求较频繁，请稍后再试").
    pub(super) fn idle_bridge_deferred() -> Self {
        Self {
            status: 503,
            body: r#"{"errors":["后台连接休眠中，已延后本次后台刷新"],"localDeferred":true}"#.into(),
            is_challenge: false,
            is_unauthenticated: false,
            rate_limited_ms: None,
            diag: Some(SiteHttpDiag { local_cooldown: true, ..Default::default() }),
        }
    }

    pub(super) fn challenge_backoff() -> Self {
        Self {
            status: 429,
            body: "站点安全检查返回 HTTP 429，可直接重试".into(),
            is_challenge: true,
            is_unauthenticated: false,
            rate_limited_ms: None,
            diag: Some(SiteHttpDiag { local_cooldown: true, is_challenge_429: true, ..Default::default() }),
        }
    }
}


pub(super) fn strip_forum_origin_path(url: &str) -> Option<&str> {
    let base = url.split(['?', '#']).next().unwrap_or(url);
    base.strip_prefix("https://linux.do")
        .or_else(|| base.strip_prefix("https://www.linux.do"))
}

pub(crate) fn is_interactive_search_url(url: &str) -> bool {
    matches!(
        strip_forum_origin_path(url),
        Some(
            "/search.json"
                | "/search/query.json"
                | "/u/search/users.json"
                | "/tags/filter/search"
                | "/tags/filter/search.json"
        )
    )
}

pub(super) fn is_exempt_interactive_bg_url(url: &str) -> bool {
    if is_interactive_search_url(url) {
        return true;
    }
    if let Some(path) = strip_forum_origin_path(url) {
        if let Some(rest) = path.strip_prefix("/t/") {
            if let Some(id_part) = rest.strip_suffix(".json") {
                if !id_part.is_empty() && id_part.chars().all(|c| c.is_ascii_digit()) {
                    return true;
                }
            }
        }
    }
    false
}


/// In-memory observations from the WebView cookie store at the reply URL.
#[derive(Clone)]
pub(super) struct ReplySessionSnapshot {
    pub(super) window: String,
    pub(super) generation: u64,
    pub(super) cookies: Option<HashMap<String, Vec<Vec<u8>>>>,
}

pub(super) fn reply_cookie_digests(result: &Value) -> Option<HashMap<String, Vec<Vec<u8>>>> {
    use sha2::{Digest, Sha256};
    let mut digests: HashMap<String, Vec<Vec<u8>>> = HashMap::new();
    for c in result["cookies"].as_array()? {
        let Some(name) = c["name"].as_str() else { continue; };
        if !matches!(name, "_t" | "_forum_session" | "_rt" | "cf_clearance") { continue; }
        let domain = c["domain"].as_str().unwrap_or("linux.do").trim_start_matches('.');
        let path = c["path"].as_str().unwrap_or("/");
        if domain != "linux.do" || !(path == "/" || path == "/posts.json") { continue; }
        if let Some(value) = c["value"].as_str().filter(|v| !v.is_empty()) {
            digests.entry(name.to_owned()).or_default().push(Sha256::digest(value.as_bytes()).to_vec());
        }
    }
    for values in digests.values_mut() { values.sort(); }
    Some(digests)
}

// Only foreground fetch failures before headers count. The navigation write lock
// drains sibling requests before the next bootstrap, including uncertain writes.
#[derive(Default)]
pub(super) struct FetchRecovery {
    pub(super) first: Option<(BootstrapKey, u64, Instant)>,
    pub(super) last_rebuild: Option<Instant>,
    pub(super) awaiting_success: Option<(BootstrapKey, u64, Instant)>,
}

impl FetchRecovery {
    pub(super) fn phase(value: &Value) -> Option<&'static str> {
        if value["originLost"] == true || value["netErr"].as_str()? == "deadline_before_dispatch"
            || value["responseStatus"].as_u64().is_some() || value["sharedCsrf"] == true
        { return None; }
        match value["phase"].as_str()? {
            "fetch" => Some("fetch"),
            "csrf" => Some("csrf"),
            _ => None,
        }
    }

    pub(super) fn confirmed(&mut self, key: BootstrapKey, nav: u64, now: Instant) -> Option<Duration> {
        let (owner, previous, started) = self.awaiting_success?;
        // A sibling which started before the failure may have completed late.
        if key != owner || nav <= previous { return None; }
        self.awaiting_success = None;
        Some(now.saturating_duration_since(started))
    }

    pub(super) fn failed(&mut self, key: BootstrapKey, nav: u64, now: Instant) -> bool {
        if self.last_rebuild.is_some_and(|t| now.saturating_duration_since(t) < Duration::from_secs(60)) {
            return false;
        }
        if let Some((owner, document, start)) = self.first {
            let gap = now.saturating_duration_since(start);
            if key == owner && document == nav && gap <= Duration::from_secs(60) {
                if gap < Duration::from_secs(4) { return false; }
                self.first = None;
                self.last_rebuild = Some(now);
                self.awaiting_success = Some((key, nav, now));
                return true;
            }
        }
        self.first = Some((key, nav, now));
        false
    }
}

impl BridgeRuntime {
    pub(super) fn record_timing_backoff(&mut self, account: u64, now: Instant) -> u64 {
        let now_ms = self.timing_backoff_clock.to_ms(now);
        let acct = (account & (i64::MAX as u64)) as i64;
        let ms = self.screentrack.lock().unwrap().timing_backoff.record(acct, now_ms);
        (ms.max(0) as u64) / 1_000
    }

    pub(super) fn pause_timing_backoff(&self, account: u64, now: Instant) -> Option<SiteHttpResponse> {
        let now_ms = self.timing_backoff_clock.to_ms(now);
        let acct = (account & (i64::MAX as u64)) as i64;
        let rem_ms = self.screentrack.lock().unwrap().timing_backoff.remaining(acct, now_ms);
        (rem_ms > 0).then(|| SiteHttpResponse::cooldown(rem_ms as u64))
    }

    pub(super) fn reset_timing_backoff(&mut self) {
        self.timing_backoff_clock.reset();
        self.screentrack.lock().unwrap().timing_backoff.reset();
    }
}


impl BridgeEngine {
    pub(super) fn is_allowed_forum_url(url: &str) -> bool {
        url == "https://linux.do"
            || url.starts_with("https://linux.do/")
            || url == "https://www.linux.do"
            || url.starts_with("https://www.linux.do/")
    }

    /// Normalize `https://www.linux.do/...` to the canonical `https://linux.do/...` origin so
    /// in-WebView `fetch()` never triggers cross-origin CORS preflight failures or drops host-only `_t`.
    pub fn canonicalize_forum_url(url: &str) -> std::borrow::Cow<'_, str> {
        if url == "https://www.linux.do" {
            std::borrow::Cow::Borrowed("https://linux.do")
        } else if let Some(rest) = url.strip_prefix("https://www.linux.do/") {
            std::borrow::Cow::Owned(format!("https://linux.do/{rest}"))
        } else {
            std::borrow::Cow::Borrowed(url)
        }
    }

    pub fn looks_like_challenge(body: &str) -> bool {
        if body.starts_with(CF_CHALLENGE_PREFIX) {
            return true;
        }
        let lower = body.to_lowercase();
        if lower.contains("error code: 1034") {
            return true;
        }
        (lower.contains("<html") || lower.contains("<!doctype html"))
            && (lower.contains("just a moment")
                || lower.contains("请稍候")
                || lower.contains("<title>something went wrong")
                || lower.contains("cf-turnstile")
                || lower.contains("challenges.cloudflare.com")
                || lower.contains("challenge-platform")
                || lower.contains("_cf_chl_opt"))
    }

    /// Authoritative Cloudflare challenge classifier:
    /// - `cf-mitigated: challenge` is an authoritative CF challenge signal on BOTH 403 AND 429/503 (never treat CF challenge 429 as a blind retryable rate limit!).
    /// - Explicit non-HTML responses (e.g. Discourse JSON 429/403) are never CF challenges.
    pub fn is_cf_challenge_response(
        status: u16,
        cf_header: &str,
        content_type: &str,
        raw_body: &str,
    ) -> bool {
        if raw_body.starts_with(CF_CHALLENGE_PREFIX) {
            return true;
        }
        if cf_header.to_ascii_lowercase().contains("challenge") {
            return true;
        }
        if status != 403 && status != 429 && status != 503 {
            return false;
        }
        let ct = content_type.to_ascii_lowercase();
        if !ct.is_empty() && !ct.contains("text/html") {
            return false;
        }
        crate::domains::verify_routing::is_status_aware_cf_challenge(
            status as i32,
            raw_body,
            cf_header,
        ) || Self::looks_like_challenge(raw_body)
    }

    pub(super) fn current_csrf_owner(&self) -> String {
        self.state
            .lock()
            .unwrap()
            .current_user
            .as_ref()
            .map(|u| u.username.to_ascii_lowercase())
            .unwrap_or_else(|| "__anon__".into())
    }

    pub(super) fn matching_verified_csrf(&self) -> Option<String> {
        let owner = self.current_csrf_owner();
        self.inner
            .lock()
            .unwrap()
            .pending_verified_csrf
            .as_ref()
            .and_then(|(saved_owner, tok)| {
                if saved_owner == &owner && !tok.is_empty() {
                    Some(tok.clone())
                } else {
                    None
                }
            })
    }

    pub(super) fn healthy_api_payload(body: &str) -> bool {
        let trimmed = body.trim_start();
        (trimmed.starts_with('{') || trimmed.starts_with('['))
            && serde_json::from_str::<serde::de::IgnoredAny>(trimmed).is_ok()
    }

    pub(super) fn is_unauthenticated_response(status: u16, body: &str) -> bool {
        if status == 401 {
            return true;
        }
        if status == 403 && !Self::looks_like_challenge(body) {
            return body.contains("\"not_logged_in\"")
                || body.contains("You need to be logged in");
        }
        false
    }

    pub(super) fn is_auth_sensitive_404_path(url: &str) -> bool {
        url.contains("/t/")
            || url.contains("/topics/private-messages")
            || url.contains("/notifications")
            || url.contains("/c/")
            || url.contains("/u/")
            || url.contains("/chat/")
            || url.contains("/session/current.json")
    }


    pub(super) fn mark_forum_ready(&self) {
        self.cf_429_classifier.lock().unwrap().reset();
        self.bg_challenge_tracker.lock().unwrap().reset();
        {
            let mut rt = self.inner.lock().unwrap();
            rt.origin_ready = true;
            rt.bootstrap_challenged = false;
            rt.pending_interactive_challenge = false;
            rt.last_challenge_url = None;
            rt.fg_challenge_until = None;
            rt.bg_challenge_until = None;
            rt.challenge_429_streak = 0;
            rt.cf_attention_notified = false;
        }
    }

    pub(super) fn reset_challenge_429_state(&self) {
        self.cf_429_classifier.lock().unwrap().reset();
        let mut rt = self.inner.lock().unwrap();
        rt.challenge_429_streak = 0;
        rt.fg_challenge_until = None;
        rt.media_cooldown_until = None;
    }

    pub(super) fn apply_verified_site_window_cooldown_reset(&self, needs_user: bool, saw_challenge: bool) {
        if needs_user || saw_challenge {
            self.reset_challenge_429_state();
        }
        if !needs_user {
            self.challenge_loop_detector
                .lock()
                .unwrap()
                .note_verify_passed(now_epoch_ms());
            if saw_challenge {
                let mut rt = self.inner.lock().unwrap();
                let until = Instant::now() + Duration::from_secs(20);
                rt.post_verify_bg_quiet_until =
                    Some(rt.post_verify_bg_quiet_until.map_or(until, |old| old.max(until)));
                rt.last_near_expiry_refresh_at = None;
            }
        }
    }

    /// A Cloudflare API challenge without a server wait arms a local backoff and exposes a manual action.
    #[cfg(test)]
    pub(super) fn record_fg_challenge_429_for_passive_attention(&self, challenge: bool, wait: Option<u64>, verifying: bool, now: Instant) -> bool {
        self.record_operation_challenge(challenge, wait, verifying, now, Some(0), true)
    }

    pub(super) fn challenge_read_key(session_gen: u64, method: &str, url: &str) -> u64 {
        use std::hash::{Hash, Hasher};
        let mut key = std::collections::hash_map::DefaultHasher::new();
        (session_gen, method).hash(&mut key);
        // In-place refresh can omit visit tracking. Preserve the floor and all other filters.
        if let Some((path, query)) = url.split_once('?').filter(|(p, _)| p.starts_with("https://linux.do/t/")) {
            path.hash(&mut key);
            for item in query.split('&').filter(|s| !s.starts_with("track_visit=")) {
                item.hash(&mut key);
            }
        } else {
            url.hash(&mut key);
        }
        key.finish()
    }

    pub(super) fn record_operation_challenge(
        &self,
        is_challenge_429: bool,
        server_wait_ms: Option<u64>,
        in_verification: bool,
        now: Instant,
        operation: Option<u64>,
        manual: bool,
    ) -> bool {
        if in_verification || !is_challenge_429 || server_wait_ms.is_some() {
            return false;
        }
        if self.verify_coord.lock().unwrap().pending_connection().is_some() {
            return false;
        }
        let mut classifier = self.cf_429_classifier.lock().unwrap();
        let until = classifier.for_operation(now, operation, manual);
        let mut rt = self.inner.lock().unwrap();
        if rt.fg_challenge_until != Some(until) {
            rt.fg_challenge_operation = operation;
            rt.rate_limit_epoch = rt.rate_limit_epoch.wrapping_add(1);
        }
        rt.challenge_429_streak = classifier.consecutive_hits();
        rt.fg_challenge_until = Some(until);
        let was_notified = rt.cf_attention_notified;
        rt.cf_attention_notified = true;
        !was_notified
    }

    pub(super) fn announce_ready_connection(app: &CoreHostHandle, round: u64, refresh_blocked: bool) {
        let _ = app.emit(
            "lindo://verify-pill",
            json!({ "visible": false, "round": round, "stage": "done" }),
        );
        let _ = app.emit("lindo://cf-attention-needed", false);
        let _ = app.emit(
            "lindo://verified",
            json!({ "refreshBlocked": refresh_blocked }),
        );
    }

    pub(super) async fn read_forum_for_recovery(
        &self,
        app: &CoreHostHandle,
        timeline: &VerificationTimeline,
        read: &RecoveryRead,
    ) -> (ReadResult, Value) {
        if read
            .session_generation
            .is_some_and(|generation| generation != self.session_generation.load(Ordering::Acquire))
        {
            return (ReadResult::Unavailable, json!({ "accountChanged": true }));
        }
        let owner = self
            .state
            .lock()
            .unwrap()
            .current_user
            .as_ref()
            .map(|u| u.username.to_ascii_lowercase())
            .unwrap_or_else(|| "__anon__".into());
        let timeouts = compute_bridge_timeouts(true, false, false);
        let script = build_http_bridge_script(
            read.target.url.as_str(),
            "GET",
            &read.headers,
            &None,
            &read.referrer,
            true,
            &owner,
            timeouts,
            true,
        );
        let rate_limit_epoch_at_dispatch = self.inner.lock().unwrap().rate_limit_epoch;
        let reply = native_call(
            "evaluate",
            json!({ "script": script }),
            timeouts.rust_ipc_timeout_secs,
        )
        .await
        .unwrap_or(Value::Null);
        let result = read.target.classify(&reply);
        if let Some(ms) = server_wait_ms(&reply, (now_epoch_ms() / 1000) as i64) {
            self.inner.lock().unwrap().extend_rate_limit(Instant::now(), Duration::from_millis(ms));
        } else if result == ReadResult::Ready {
            self.inner
                .lock()
                .unwrap()
                .clear_rate_limit_if_epoch(rate_limit_epoch_at_dispatch);
        }
        let detail = json!({ "round": timeline.round, "resource": read.target.label(),
            "originalRequest": read.session_generation.is_some(), "result": format!("{result:?}"),
            "httpStatus": reply["status"].as_u64(), "challengeHeader": result == ReadResult::Challenge,
            "expectedData": result == ReadResult::Ready, "originLost": reply["originLost"] == true });
        emit_diag(
            app,
            "INFO",
            "NETWORK",
            "ForumRead",
            "检查论坛读取结果",
            Some(&detail.to_string()),
        );
        (result, reply)
    }


    /// Execute any unified Discourse business operation (`crates/lindo-core/src/discourse/`) directly
    /// over `BridgeEngine::request_for_session` (`LindoHttpTransport`).
    pub async fn discourse_call(
        &self,
        app: &CoreHostHandle,
        op: &str,
        params: Value,
    ) -> Result<Value, String> {
        crate::discourse::execute_async(self, app, op, params).await
    }

    pub async fn request(
        &self,
        app: &CoreHostHandle,
        url: &str,
        method: &str,
        form: Option<HashMap<String, String>>,
        headers: Option<HashMap<String, String>>,
    ) -> Result<SiteHttpResponse, String> {
        self.request_for_session(app, url, method, form, headers, None).await
    }

    pub async fn request_for_session(
        &self,
        app: &CoreHostHandle,
        url: &str,
        method: &str,
        form: Option<HashMap<String, String>>,
        headers: Option<HashMap<String, String>>,
        expected_session: Option<&ExpectedSession>,
    ) -> Result<SiteHttpResponse, String> {
        let connection_probe = method == "GET" && url == "https://linux.do/about.json" &&
            headers.as_ref().is_some_and(|headers| {
                headers.iter().any(|(key, value)| key.eq_ignore_ascii_case("x-lindo-connection-probe") && value == "1")
            });
        let request = self.request_unlocked(app, url, method, form, headers, false, expected_session);
        let response = if connection_probe {
            tokio::time::timeout(Duration::from_secs(15), request).await
                .map_err(|_| "站点连接测试已超时，请稍后重试".to_string())??
        } else {
            request.await?
        };
        if response.status != 429 && response.is_challenge && self.verify_coord.lock().unwrap().pending_connection().is_some() {
            return Err(FORUM_CONNECTION_PENDING.into());
        }
        Ok(response)
    }

    // Automatic reading-time reports are not evidence that a reply can (or cannot)
    // be sent. A challenge pauses background traffic without changing write ownership.
    pub(super) fn note_timing_response(&self, now: Instant, challenge: bool, wait_ms: Option<u64>) {
        let mut rt = self.inner.lock().unwrap();
        if let Some(ms) = wait_ms {
            rt.record_wait(now, ms, true, false);
        }
        if challenge {
            let until = now + Duration::from_secs(30);
            rt.pause_background(until);
        }
    }

    pub(super) fn note_timings_hard_challenge(&self) -> bool {
        let carried_cf = {
            let raw = self.state.lock().unwrap().raw_cookies.clone();
            Self::parse_cookie_map(&raw).remove("cf_clearance")
        };
        let now_ms = now_epoch_ms() as i64;
        let rt = self.inner.lock().unwrap();
        let net_sig = rt.last_built_route_signature.clone();
        let mut st = rt.screentrack.lock().unwrap();
        let was_notified = st.reading_sync_verify_needed;
        let should_notify =
            st.note_timings_hard_challenge(carried_cf.as_deref(), &net_sig, now_ms);
        should_notify && !was_notified
    }

    pub fn canonical_route_signature(&self) -> String {
        self.inner.lock().unwrap().last_built_route_signature.clone()
    }

    pub fn current_cf_clearance(&self) -> Option<String> {
        let raw = self.state.lock().unwrap().raw_cookies.clone();
        Self::parse_cookie_map(&raw).remove("cf_clearance")
    }

    /// Hides the reading-sync verify pill when an interactive `/challenge` verify starts,
    /// while preserving `has_unresolved_timings_challenge`, `reading_sync_verify_armed_in_flight`,
    /// and `last_non_empty_timings_cf_key` so closing without passing arms the 15-minute snooze.
    pub fn hide_reading_sync_pill_for_verify_in_flight(&self, app: Option<&CoreHostHandle>) {
        let was_notified = {
            let rt = self.inner.lock().unwrap();
            let mut st = rt.screentrack.lock().unwrap();
            let prev = st.reading_sync_verify_needed;
            st.reading_sync_verify_needed = false;
            prev
        };
        if was_notified {
            if let Some(handle) = app {
                let _ = handle.emit("lindo://reading-sync-verify-needed", false);
            }
        }
    }

    pub fn clear_reading_sync_challenge_state(&self, app: Option<&CoreHostHandle>) {
        let was_notified = {
            let rt = self.inner.lock().unwrap();
            let mut st = rt.screentrack.lock().unwrap();
            let prev = st.reading_sync_verify_needed;
            st.note_timings_healthy();
            prev
        };
        if was_notified {
            if let Some(handle) = app {
                let _ = handle.emit("lindo://reading-sync-verify-needed", false);
            }
        }
    }

    pub fn dismiss_reading_sync_verify_hint(
        &self,
        app: Option<&CoreHostHandle>,
        carried_cf: Option<&str>,
    ) {
        let fallback_cf = if carried_cf.is_none() {
            let raw = self.state.lock().unwrap().raw_cookies.clone();
            Self::parse_cookie_map(&raw).remove("cf_clearance")
        } else {
            None
        };
        let eff_cf = carried_cf.or(fallback_cf.as_deref());
        let now_ms = now_epoch_ms() as i64;
        let was_notified = {
            let rt = self.inner.lock().unwrap();
            let net_sig = rt.last_built_route_signature.clone();
            let mut st = rt.screentrack.lock().unwrap();
            let prev = st.reading_sync_verify_needed;
            st.dismiss_verify_hint(eff_cf, &net_sig, now_ms);
            prev
        };
        if was_notified {
            if let Some(handle) = app {
                let _ = handle.emit("lindo://reading-sync-verify-needed", false);
            }
        }
    }

    pub fn arm_reading_sync_force_verify(&self) {
        let rt = self.inner.lock().unwrap();
        rt.screentrack.lock().unwrap().arm_force_verify();
    }

    pub fn consume_reading_sync_force_verify(&self) -> bool {
        let rt = self.inner.lock().unwrap();
        let consumed = rt
            .screentrack
            .lock()
            .unwrap()
            .consume_force_refresh_on_next_manual_verify();
        consumed
    }

    pub fn note_reading_sync_verify_finished_without_pass(&self, app: Option<&CoreHostHandle>) {
        let now_ms = now_epoch_ms() as i64;
        let was_notified = {
            let rt = self.inner.lock().unwrap();
            let net_sig = rt.last_built_route_signature.clone();
            let mut st = rt.screentrack.lock().unwrap();
            let prev = st.reading_sync_verify_needed;
            st.on_verification_finished_without_pass(&net_sig, now_ms);
            prev && !st.reading_sync_verify_needed
        };
        if was_notified {
            if let Some(handle) = app {
                let _ = handle.emit("lindo://reading-sync-verify-needed", false);
            }
        }
    }

    pub fn reset_reading_sync_challenge(&self, app: Option<&CoreHostHandle>, clear_dismiss: bool) {
        let was_notified = {
            let rt = self.inner.lock().unwrap();
            let mut st = rt.screentrack.lock().unwrap();
            let prev = st.reading_sync_verify_needed;
            st.reset(clear_dismiss);
            prev
        };
        if was_notified {
            if let Some(handle) = app {
                let _ = handle.emit("lindo://reading-sync-verify-needed", false);
            }
        }
    }

    pub fn reset_reading_timings_backoff(&self) {
        self.inner.lock().unwrap().reset_timing_backoff();
    }

    pub(super) fn reset_all_reading_sync_on_session_change(
        &self,
        app: Option<&CoreHostHandle>,
        scope_hint: Option<&str>,
    ) {
        self.reset_reading_sync_challenge(app, true);
        self.reset_reading_timings_backoff();
        crate::unified_net_guard::reset_reading_sync_for_session_change(scope_hint, true);
    }

    pub fn reading_sync_status_json(&self) -> Value {
        let rt = self.inner.lock().unwrap();
        let st = rt.screentrack.lock().unwrap().status_json();
        json!({
            "readingSyncVerifyNeeded": st["verifyNeeded"],
            "verifyNeeded": st["verifyNeeded"],
            "consecutiveChallenges": st["consecutiveChallenges"],
            "forceRefreshArmed": st["forceRefreshArmed"],
            "hasUnresolved": st["hasUnresolved"],
            "verifyArmedInFlight": st["verifyArmedInFlight"],
            "snoozedUntilMs": st["snoozedUntilMs"],
            "snoozedNetSig": st["snoozedNetSig"],
        })
    }

    pub(super) async fn request_unlocked(
        &self,
        app: &CoreHostHandle,
        url: &str,
        method: &str,
        form: Option<HashMap<String, String>>,
        headers: Option<HashMap<String, String>>,
        in_verification: bool,
        expected_session: Option<&ExpectedSession>,
    ) -> Result<SiteHttpResponse, String> {
        if !Self::is_allowed_forum_url(url) {
            return Err("Blocked non-forum URL".to_string());
        }
        let canonical_url = Self::canonicalize_forum_url(url);
        let url = canonical_url.as_ref();
        let session_gen = self.session_generation.load(Ordering::Acquire);
        let method_upper = method.to_uppercase();
        let has_host_api_key = self.inner.lock().unwrap().host_user_api_key.is_some();
        let (is_logged_in, csrf_owner) = {
            let st = self.state.lock().unwrap();
            if let Some(expected) = expected_session {
                expected.check(&st, session_gen)?;
            }
            match st.current_user.as_ref() {
                Some(u) if !u.username.trim().is_empty() => (true, u.username.to_ascii_lowercase()),
                Some(_) => (true, "__auth__".to_string()),
                None if has_host_api_key => (true, "__auth__".to_string()),
                None => (false, "__anon__".to_string()),
            }
        };
        let mut safe_headers = HashMap::new();
        safe_headers.insert(
            "Accept".to_string(),
            "application/json, text/javascript, */*; q=0.01".to_string(),
        );
        let mut is_background = false;
        let mut explicit_retry = false;
        let mut connection_probe = false;
        let mut expects_html = false;
        let mut custom_referrer = "https://linux.do/".to_string();
        if let Some(h) = headers {
            for (k, v) in h {
                let lower = k.to_lowercase();
                if lower == "x-lindo-force-retry" {
                    explicit_retry = v == "1";
                    continue;
                }
                if lower == "x-lindo-connection-probe" {
                    connection_probe = v == "1" && method_upper == "GET" && url == "https://linux.do/about.json";
                    continue;
                }
                if lower == "x-lindo-referer" || lower == "referer" {
                    if v.starts_with("https://linux.do/") {
                        custom_referrer = v;
                    }
                    continue;
                }
                if lower == "discourse-background" && v == "true" {
                    is_background = true;
                }
                if lower == "accept" && v.to_lowercase().starts_with("text/html") {
                    expects_html = true;
                }
                if !["cookie", "host", "origin", "referer", "user-agent", "content-length"]
                    .contains(&lower.as_str())
                {
                    safe_headers.insert(k, v);
                }
            }
        }

        let req_url_no_query = url.split(['?', '#']).next().unwrap_or(url);
        let is_timings_req = method_upper == "POST"
            && req_url_no_query == "https://linux.do/topics/timings";
        let is_telemetry_poll =
            is_timings_req || crate::net::challenge_classify::is_telemetry_poll_url(url);
        if is_telemetry_poll {
            is_background = true;
        }
        let is_write = method_upper != "GET" && method_upper != "HEAD";
        let passive_poll = BridgeRuntime::is_passive_poll(is_background, &method_upper, url);
        let interactive_search = !is_write && !passive_poll && is_interactive_search_url(url);
        let req_priority = if (is_background && !interactive_search) || is_timings_req {
            RequestPriority::Low
        } else if is_write {
            RequestPriority::High
        } else {
            RequestPriority::Normal
        };

        let cooldown_wait_ms: u64 = 0;
        let mut pace_wait_ms: u64 = 0;
        let mut retried = false;
        let silent_cf_revalidated = false;
        let verify_attempted = false;
        let verify_round: Option<u64> = None;
        let verify_cooldown_ms: u64 = 0;
        let ineffective_clearance = false;
        let mut joined_active_verify = false;

        {
            let rt = self.inner.lock().unwrap();
            if !in_verification {
                if rt.login_window_open { return Err("正在确认登录账号，请稍后再试".into()); }
                if should_defer_passive_poll_for_lazy_or_evicted_bridge(
                    passive_poll,
                    in_verification,
                    rt.initialized,
                    is_logged_in,
                    rt.bridge_evicted_idle,
                ) {
                    return Ok(SiteHttpResponse::idle_bridge_deferred());
                }
                if rt.verifying {
                    if is_background || is_timings_req {
                        return Ok(SiteHttpResponse {
                            status: 403,
                            body: format!("{CF_CHALLENGE_PREFIX}verifying"),
                            is_challenge: true,
                            is_unauthenticated: false,
                            rate_limited_ms: None,
                            diag: Some(SiteHttpDiag {
                                local_cooldown: true,
                                ..Default::default()
                            }),
                        });
                    }
                    joined_active_verify = true;
                }
                if is_timings_req {
                    if let Some(response) = rt.pause_timing_backoff(session_gen, Instant::now()) {
                        return Ok(response);
                    }
                }
                if is_background && !(explicit_retry && interactive_search) {
                    if let Some(response) = rt.background_backoff(Instant::now()) {
                        return Ok(response);
                    }
                }
            }
        }

        let _active_bridge_op = (!passive_poll && !in_verification).then(|| self.enter_active_bridge_op());

        if joined_active_verify {
            return Err("请先完成已打开的站点验证，再重试操作".into());
        }
        // Reuse failures on the same route. Only an explicit probe on a changed
        // network may discard a cached failure. It still joins a live flight.
        #[cfg(windows)]
        let fresh_probe = connection_probe && !is_background && crate::ech_desktop::windows_route_change_pending();
        #[cfg(not(windows))]
        let fresh_probe = false;
        let mut bootstrap_ticket = (!in_verification && !self.has_ready_origin())
            .then(|| self.queue_bootstrap(explicit_retry || fresh_probe, is_background));

        if !expects_html {
            safe_headers
                .entry("X-Requested-With".to_string())
                .or_insert_with(|| "XMLHttpRequest".to_string());
            if is_timings_req {
                safe_headers
                    .entry("Discourse-Background".to_string())
                    .or_insert_with(|| "true".to_string());
                safe_headers
                    .entry("X-SILENCE-LOGGER".to_string())
                    .or_insert_with(|| "true".to_string());
            } else if !is_background {
                safe_headers
                    .entry("Discourse-Present".to_string())
                    .or_insert_with(|| "true".to_string());
            }
            if is_logged_in {
                safe_headers
                    .entry("Discourse-Logged-In".to_string())
                    .or_insert_with(|| "true".to_string());
            }
        }
        if let Some((api_key, client_id)) = self.host_user_api_key_if_no_browser_t(url) {
            let has_key = safe_headers
                .keys()
                .any(|k| k.eq_ignore_ascii_case("user-api-key"));
            if !has_key {
                safe_headers.insert("User-Api-Key".to_string(), api_key);
                if !client_id.is_empty() {
                    safe_headers
                        .entry("User-Api-Client-Id".to_string())
                        .or_insert(client_id);
                }
            }
        }

        let creating_post = !is_background && method_upper == "POST" && url == "https://linux.do/posts.json";
        let is_ai_summary = !is_background && url.contains("/discourse-ai/summarization/");
        let bridge_timeouts = if creating_post {
            crate::net_policy::POST_CREATION_TIMEOUTS
        } else if is_ai_summary {
            crate::net_policy::AI_SUMMARY_TIMEOUTS
        } else {
            compute_bridge_timeouts(!is_write, is_background, is_timings_req)
        };
        // Optional polls and private reads must not fan out into a JS guest read,
        // a native replay and a separate session confirmation on a single denial.
        let single_auth_read = is_background || matches!(url.split('?').next().unwrap_or(url),
            "https://linux.do/read.json" | "https://linux.do/search.json" |
            "https://linux.do/search/query.json" | "https://linux.do/u/search/users.json");
        let build_script = |force_no_store: bool, req_key: &str| -> String {
            build_http_bridge_script_with_req_key(
                url,
                &method_upper,
                &safe_headers,
                &form,
                &custom_referrer,
                force_no_store,
                &csrf_owner,
                bridge_timeouts,
                single_auth_read,
                Some(req_key),
            )
        };

        let original_read = || {
            if is_background || expects_html || form.is_some() { return None; }
            ForumReadTarget::from_request(&method_upper, url).map(|target| RecoveryRead {
                target, headers: safe_headers.clone(), referrer: custom_referrer.clone(), session_generation: Some(session_gen),
            })
        };

        let idempotent = !in_verification && !connection_probe && (method_upper == "GET" || method_upper == "HEAD");
        let operation = (idempotent && !is_background)
            .then(|| Self::challenge_read_key(session_gen, &method_upper, url));
        // Background identity checks must not trigger a second recovery+replay chain
        // alongside the independent session/document confirmation below.
        let passive_auth_read = idempotent && is_background
            && !is_logout_exempt_from_session_recovery(&method_upper, url)
            && (url.starts_with("https://linux.do/session/current.json")
                || url.starts_with("https://linux.do/notifications.json")
                || url.starts_with("https://linux.do/chat/api/me/channels"));
        let explicit_retry = self.inner.lock().unwrap().claim_retry(Instant::now(), operation, explicit_retry);
        let guard_write = is_write && !in_verification && !url.contains("/session/otp/") &&
            !url.contains("/user-api-key") && !is_logout_exempt_from_session_recovery(&method_upper, url);
        if guard_write { self.check_write_session(session_gen)?; }
        let mut budget = AttemptBudget::for_request(idempotent);
        let call_deadline = if is_ai_summary {
            CallDeadline::new(Duration::from_secs(56), Instant::now())
        } else {
            CallDeadline::for_request(idempotent, is_background, Instant::now())
        };
        let mut auth_replayed = false;
        let mut force_no_store_replay = false;
        let dispatch_backoff = |rt: &BridgeRuntime| {
            let now = Instant::now();
            if is_timings_req {
                if let Some(response) = rt.pause_timing_backoff(session_gen, now) { return Some(response); }
            }
            rt.request_backoff_for_dispatch(now, operation, explicit_retry).or_else(|| {
                if is_background && !(explicit_retry && interactive_search) {
                    rt.background_backoff(now).or_else(|| {
                        if passive_poll { rt.passive_poll_post_verify_backoff(now) } else { None }
                    })
                } else {
                    None
                }
            })
        };
        let route_start = crate::ech_desktop::diagnostic_route();
        let mut rate_limit_epoch_at_dispatch: u64;
        let route_ticket = crate::ech_desktop::route_ticket();

        // Execute fetch inside scoped `account_lock.read()` + `PriorityGate` (always released before verification!)
        let (eval_res, request_navigation, cf_at_dispatch, verify_round_at_dispatch) = loop {
            {
                let rt = self.inner.lock().unwrap();
                if is_background && !in_verification && !(explicit_retry && interactive_search) {
                    let now = Instant::now();
                    if let Some(response) = rt.background_backoff(now).or_else(|| {
                        if passive_poll { rt.passive_poll_post_verify_backoff(now) } else { None }
                    }) {
                        return Ok(response);
                    }
                }
                rate_limit_epoch_at_dispatch = rt.rate_limit_epoch;
            }
            if !in_verification && call_deadline.is_expired(Instant::now()) {
                return Err("请求超出端到端逻辑时限，请稍后重试".to_string());
            }
            let _acct = if in_verification {
                None
            } else {
                Some(self.account_lock.read().await)
            };
            if !in_verification && self.session_generation.load(Ordering::Acquire) != session_gen {
                return Err("账号会话已切换，请求已取消".to_string());
            }

            let _permit = if in_verification {
                None
            } else {
                Some(self.priority_gate.acquire(req_priority).await)
            };
            let _fg_guard = if !in_verification && !is_background {
                Some(FgRequestGuard::enter(&self.active_fg_requests))
            } else {
                None
            };

            if !in_verification {
                {
                    let rt = self.inner.lock().unwrap();
                    if rt.login_window_open {
                        return Err("正在确认登录账号，请稍后再试".into());
                    }
                    if let Some(response) = dispatch_backoff(&rt) {
                        return Ok(response);
                    }
                    rate_limit_epoch_at_dispatch = rt.rate_limit_epoch;
                }
                let now_pace = Instant::now();
                if !is_background && !connection_probe {
                    self.bg_pacer.lock().unwrap().note_foreground(now_pace);
                }
                let min_floor = if (is_background && !interactive_search) || is_timings_req { 1.6 } else { 0.0 };
                let window_wait = self.sliding_pacer.lock().unwrap().reserve(now_pace);
                let bucket_wait = self.api_pacer.lock().unwrap().reserve(now_pace, min_floor);
                let ech_micro_wait = self
                    .ech_micro_pacer
                    .lock()
                    .unwrap()
                    .reserve(crate::ech_desktop::current_snapshot().active, now_pace);
                let bg_lane_wait = if is_background && (!is_write || is_timings_req) {
                    self.bg_pacer
                        .lock()
                        .unwrap()
                        .reserve(now_pace, is_exempt_interactive_bg_url(url))
                } else {
                    Duration::ZERO
                };
                // The low-priority gate serializes background dispatch, but
                // fast replies can still bunch up on resume. Overlap all waits.
                let poll_wait = if passive_poll {
                    self.inner.lock().unwrap().passive_poll_wait(now_pace)
                } else {
                    Duration::ZERO
                };
                let pace_wait = window_wait
                    .max(bucket_wait)
                    .max(ech_micro_wait)
                    .max(bg_lane_wait)
                    .max(poll_wait);
                if !pace_wait.is_zero() {
                    let rem_ms = call_deadline.remaining_ms(now_pace);
                    if pace_wait.as_millis() as u64 >= rem_ms {
                        return Err(if passive_poll {
                            "后台检查已超时，等待下次刷新"
                        } else {
                            "请求排队已超出端到端时限，请稍后重试"
                        }
                        .to_string());
                    }
                    pace_wait_ms += pace_wait.as_millis() as u64;
                    tokio::time::sleep(pace_wait).await;
                    if is_background {
                        let rt = self.inner.lock().unwrap();
                        if let Some(response) = dispatch_backoff(&rt) {
                            return Ok(response);
                        }
                    }
                }
                let pending = self.verify_coord.lock().unwrap().pending_forum_read();
                if let Some(pending) = pending {
                    let read = original_read().ok_or(FORUM_CONNECTION_PENDING)?;
                    let _verify = self.verify_lock.try_lock().map_err(|_| FORUM_CONNECTION_PENDING)?;
                    let _nav = self.nav_lock.read().await;
                    let pending_cf = {
                        let raw = self.state.lock().unwrap().raw_cookies.clone();
                        Self::parse_cookie_map(&raw).remove("cf_clearance")
                    };
                    let (result, reply) = self.read_forum_for_recovery(app, &pending.timeline, &read).await;
                    if result.reached_forum() {
                        self.mark_forum_ready();
                        if self.verify_coord.lock().unwrap().finish_pending_connection(pending.timeline.round, Instant::now()) {
                            self.challenge_loop_detector
                                .lock()
                                .unwrap()
                                .note_verify_passed(now_epoch_ms());
                            {
                                let mut rt = self.inner.lock().unwrap();
                                let until = Instant::now() + Duration::from_secs(20);
                                rt.post_verify_bg_quiet_until =
                                    Some(rt.post_verify_bg_quiet_until.map_or(until, |old| old.max(until)));
                            }
                            let mut timeline = pending.timeline;
                            let (level, summary) = timeline.finish_recovery(OriginRecovery::Ready);
                            timeline.log(app, level, summary);
                            Self::announce_ready_connection(app, timeline.round, pending.target.url == read.target.url);
                        }
                        let round_now = self.verify_coord.lock().unwrap().last_passed_round();
                        break (reply, self.nav_nonce_seq.load(Ordering::Acquire), pending_cf, round_now);
                    }
                    if result != ReadResult::Challenge && reply["status"].as_u64().is_some_and(|n| n >= 400) {
                        let round_now = self.verify_coord.lock().unwrap().last_passed_round();
                        break (reply, self.nav_nonce_seq.load(Ordering::Acquire), pending_cf, round_now);
                    }
                    return Err(FORUM_CONNECTION_PENDING.into());
                }
                self.ensure_ready_with_ticket(false, bootstrap_ticket.take()).await?;
                let (verifying_now, boot_challenged) = {
                    let rt = self.inner.lock().unwrap();
                    if rt.login_window_open { return Err("正在确认登录账号，请稍后再试".into()); }
                    if let Some(response) = dispatch_backoff(&rt) {
                        return Ok(response);
                    }
                    (rt.verifying, rt.bootstrap_challenged)
                };
                // P1-2: the hidden page may have passed its non-interactive challenge after bootstrap
                // stopped waiting. Re-check (throttled) before answering with the local challenge.
                let boot_challenged = boot_challenged
                    && !(!verifying_now && self.recheck_bootstrap_challenge().await);
                if verifying_now || boot_challenged {
                    if boot_challenged && method_upper == "GET" {
                        if !url.contains("/session/") && !url.contains("/user-api-key/") {
                            let mut rt = self.inner.lock().unwrap();
                            // P1-3: background reads only fill an empty slot (never override a foreground URL).
                            if !is_background
                                || (rt.last_challenge_url.is_none() && is_reprobeable_challenge_url(&method_upper, url))
                            {
                                rt.last_challenge_url = Some(url.to_string());
                            }
                        }
                    }
                    let _ = (is_timings_req, boot_challenged, verifying_now);
                    return Ok(SiteHttpResponse {
                        status: 403,
                        body: format!("{CF_CHALLENGE_PREFIX}verifying"),
                        is_challenge: true,
                        is_unauthenticated: false,
                        rate_limited_ms: None,
                        diag: Some(SiteHttpDiag {
                            local_cooldown: true,
                            pace_wait_ms,
                            cooldown_wait_ms,
                            ..Default::default()
                        }),
                    });
                }


            }

            let cf_at_dispatch = {
                let raw = self.state.lock().unwrap().raw_cookies.clone();
                Self::parse_cookie_map(&raw).remove("cf_clearance")
            };
            let verify_round_at_dispatch = self.verify_coord.lock().unwrap().last_passed_round();
            static REQ_KEY_SEQ: AtomicU64 = AtomicU64::new(1);
            let req_key = format!("rk_{}", REQ_KEY_SEQ.fetch_add(1, Ordering::Relaxed));
            let script = build_script(force_no_store_replay, &req_key);
            struct JsHttpAbortOnDrop {
                req_key: Option<String>,
            }
            impl Drop for JsHttpAbortOnDrop {
                fn drop(&mut self) {
                    if let Some(key) = self.req_key.take() {
                        let cancel_js = format!(
                            "(() => {{ try {{ if (typeof window.__lindoCoreCancelHttp === 'function') window.__lindoCoreCancelHttp({}); }} catch (_) {{}} return true; }})()",
                            json!(key)
                        );
                        spawn_async(async move {
                            let _ = native_call("evaluate", json!({ "script": cancel_js }), 2).await;
                        });
                    }
                }
            }
            let eval_started = Instant::now();
            let fetch_owner = self.bootstrap_key();
            let navigation;
            let raw_eval = if in_verification {
                navigation = self.nav_nonce_seq.load(Ordering::Acquire);
                let mut abort_guard = JsHttpAbortOnDrop { req_key: Some(req_key) };
                let out = native_call(
                    "evaluate",
                    json!({ "script": script }),
                    bridge_timeouts.rust_ipc_timeout_secs,
                )
                .await;
                abort_guard.req_key = None;
                out
            } else {
                let _nav = self.nav_lock.read().await;
                // A single low-priority permit is held through dispatch.
                // Stamp actual bridge handoff, never a cancelled reservation.
                if is_background {
                    let mut rt = self.inner.lock().unwrap();
                    if let Some(response) = dispatch_backoff(&rt) {
                        return Ok(response);
                    }
                    let now = Instant::now();
                    if call_deadline.is_expired(now) {
                        return Err(if passive_poll {
                            "后台检查已超时，等待下次刷新"
                        } else {
                            "请求超出端到端逻辑时限，请稍后重试"
                        }
                        .into());
                    }
                    if passive_poll {
                        rt.last_passive_poll = Some(now);
                    }
                } else if call_deadline.is_expired(Instant::now()) {
                    return Err("请求超出端到端逻辑时限，请稍后重试".into());
                }
                // Bootstrap may have navigated since the request started. Bind the response to the document that sent it.
                navigation = self.nav_nonce_seq.load(Ordering::Acquire);
                let using_host_api_key = safe_headers
                    .keys()
                    .any(|k| k.eq_ignore_ascii_case("user-api-key"));
                if creating_post
                    && is_logged_in
                    && !using_host_api_key
                    && self.log_reply_session(app, session_gen).await == Some(false)
                {
                    emit_diag(app, "WARN", "AUTH", "WriteSession", "浏览器缺少登录凭据，未提交内容",
                        Some("local=true sent=false reason=browser_session_missing"));
                    return Err("浏览器登录状态已丢失，本次操作未发送。请重新登录后重试".into());
                }
                if self.session_generation.load(Ordering::Acquire) != session_gen {
                    return Err("账号会话已切换，请求已取消".to_string());
                }
                if let Some(expected) = expected_session {
                    expected.check(&self.state.lock().unwrap(), session_gen)?;
                }
                if guard_write { self.check_write_session(session_gen)?; }
                if let Some(response) = dispatch_backoff(&self.inner.lock().unwrap()) {
                    return Ok(response);
                }
                let mut abort_guard = JsHttpAbortOnDrop { req_key: Some(req_key) };
                let out = native_call(
                    "evaluate",
                    json!({ "script": script }),
                    bridge_timeouts.rust_ipc_timeout_secs,
                )
                .await;
                abort_guard.req_key = None;
                out
            };

            if !in_verification {
                if let Ok(value) = &raw_eval {
                    let mut rt = self.inner.lock().unwrap();
                    if fetch_owner.0 == session_gen && fetch_owner == self.bootstrap_key()
                        && navigation == self.nav_nonce_seq.load(Ordering::Acquire)
                        && !rt.verifying && !rt.login_window_open && !rt.bootstrap_challenged && rt.origin_ready
                    {
                        let now = Instant::now();
                        if value["status"].as_u64().is_some_and(|v| v >= 100) && value["localCooldown"] != true {
                            rt.fetch_recovery.first = None;
                        } else if let Some(phase) = FetchRecovery::phase(value) {
                            let scheduled = !is_background && dispatch_backoff(&rt).is_none()
                                && rt.fetch_recovery.failed(fetch_owner, navigation, now);
                            if scheduled {
                                rt.origin_ready = false;
                                rt.record_wait(now, 10_000, true, false);
                            }
                            drop(rt);
                            emit_diag(app, "WARN", "NETWORK", "TransportRecovery", "未收到响应头",
                                Some(&json!({
                                    "phase": phase, "navigation": navigation, "background": is_background,
                                    "elapsedMs": eval_started.elapsed().as_millis(), "scheduled": scheduled,
                                    "targetDispatched": value["targetDispatched"].as_bool(),
                                    "timerFired": value["timedOut"].as_bool(),
                                }).to_string()));
                        }
                    }
                }
            }

            if creating_post {
                let failure_phase = match &raw_eval {
                    Ok(v) if v.get("netErr").is_some() || v["originLost"] == true => {
                        Some(v["phase"].as_str().unwrap_or("unknown"))
                    }
                    Err(_) => Some("native_evaluate"),
                    _ => None,
                };
                if let Some(phase) = failure_phase {
                    let value = raw_eval.as_ref().ok();
                    let local_timeout = value.and_then(|v| v["timedOut"].as_bool());
                    let status = value.and_then(|v| v["responseStatus"].as_u64());
                    emit_diag(app, "WARN", "NETWORK", "PostTransport", "发布请求中断",
                        Some(&json!({
                            "phase": phase, "elapsedMs": eval_started.elapsed().as_millis(),
                            "localTimerFired": local_timeout, "responseStatus": status,
                            "fetchTimeoutMs": bridge_timeouts.fetch_timeout_ms, "hardCapMs": bridge_timeouts.js_hard_cap_ms,
                        }).to_string()));
                    let message = if matches!(phase, "init" | "csrf" | "csrf_body" | "csrf_shared" | "cancelled_before_dispatch")
                        && value.is_some_and(|v| v["targetDispatched"] == false) {
                        "发送前的连接准备中断，内容尚未提交，请稍后再试"
                    } else if form.as_ref().is_some_and(|f| f.contains_key("topic_id")) {
                        "未收到完整的回复回执，请先查看话题，确认后再决定是否重发"
                    } else if form.as_ref().and_then(|f| f.get("archetype")).is_some_and(|a| a == "private_message") {
                        "未收到完整的私信回执，请先查看已发送的私信，再决定是否重发"
                    } else {
                        "未收到完整的发帖回执，请先查看话题列表，再决定是否重发"
                    };
                    return Err(message.into());
                }
            }

            // Check transient network/origin failure or retryable 502/503/504 (STRICTLY idempotent GET/HEAD only!)
            // On IPC timeout/channel error (`Err`), probe actual WebView status/origin instead of blindly assuming
            // `originLost = true` (which previously force-reloaded `/about` and aborted sibling in-flight fetches!).
            let (is_net_or_origin_err, is_origin_lost, is_transient_5xx) = match &raw_eval {
                Ok(v) if v.is_object() => {
                    let origin_lost = v.get("originLost").and_then(|b| b.as_bool()) == Some(true);
                    let net_err = v.get("netErr").is_some();
                    let st = v.get("status").and_then(|s| s.as_u64()).unwrap_or(0) as u16;
                    let cf = v.get("challenge").and_then(|s| s.as_str()).unwrap_or("");
                    let ct = v.get("contentType").and_then(|s| s.as_str()).unwrap_or("");
                    let bd = v.get("body").and_then(|s| s.as_str()).unwrap_or("");
                    let is_cf = Self::is_cf_challenge_response(st, cf, ct, bd);
                    (
                        origin_lost || net_err,
                        origin_lost,
                        !origin_lost && !net_err && is_transient_retryable_status(st, is_cf),
                    )
                }
                _ => {
                    let terminated = native_call("status", json!({}), 3)
                        .await
                        .ok()
                        .and_then(|s| s.get("processTerminated")?.as_bool())
                        .unwrap_or(false);
                    let origin_ok = if terminated {
                        false
                    } else {
                        native_call(
                            "evaluate",
                            json!({
                                "isolated": true,
                                "script": "location.origin === 'https://linux.do'"
                            }),
                            3,
                        )
                        .await
                        .ok()
                        .and_then(|b| b.as_bool())
                        .unwrap_or(true)
                    };
                    (true, !origin_ok, false)
                }
            };

            if (is_net_or_origin_err || is_transient_5xx)
                && idempotent
                && !self.inner.lock().unwrap().verifying
            {
                if let Some(attempt_idx) = budget.try_consume_transient() {
                    retried = true;
                    if is_origin_lost {
                        self.inner.lock().unwrap().origin_ready = false;
                        let _ = self.ensure_ready(true).await;
                    } else {
                        let wait_ms = transient_backoff_ms(attempt_idx, rand::random::<f64>());
                        // Release permit during backoff sleep so other lanes keep moving!
                        drop(_fg_guard);
                        drop(_permit);
                        drop(_acct);
                        tokio::time::sleep(Duration::from_millis(wait_ms)).await;
                    }
                    continue;
                }
            }

            let forum_write = creating_post || (is_write && url.starts_with("https://linux.do/posts/"));
            let unconfirmed = "发布结果暂未确认，草稿已保留，请先查看原帖或话题列表再决定是否重发";
            let val = raw_eval.map_err(|err| if forum_write { unconfirmed.to_string() } else { err })?;
            if forum_write && val["targetDispatched"] != false && (val["originLost"] == true || val["netErr"].is_string()) {
                return Err(unconfirmed.into());
            }
            if val.get("originLost").and_then(|v| v.as_bool()) == Some(true) {
                return Err("内置网页上下文正在唤醒，请重试".to_string());
            }
            if let Some(net_err) = val.get("netErr").and_then(|v| v.as_str()) {
                return Err(format!("网络请求超时或中断: {net_err}"));
            }

            if let Some(local) = local_csrf_cooldown(&val) {
                return Ok(local);
            }
            if idempotent
                && !single_auth_read
                && !auth_replayed
                && is_logged_in
                && !is_timings_req
                && !url.contains("/session/otp/")
            {
                let st = val.get("status").and_then(|v| v.as_u64()).unwrap_or(0) as u16;
                let cf = val.get("challenge").and_then(|v| v.as_str()).unwrap_or("");
                let ct = val.get("contentType").and_then(|v| v.as_str()).unwrap_or("");
                let bd = val.get("body").and_then(|v| v.as_str()).unwrap_or("");
                let discourse_user = val
                    .get("discourseUser")
                    .and_then(|v| v.as_str())
                    .unwrap_or("");
                let is_cf = Self::is_cf_challenge_response(st, cf, ct, bd);
                let is_unauth_err = !is_cf && Self::is_unauthenticated_response(st, bd);
                let is_session_404 = !is_cf && st == 404 && url.contains("/session/current.json");
                let is_suspect_pm_or_restricted_404 = !is_cf
                    && !is_background
                    && st == 404
                    && method_upper == "GET"
                    && discourse_user.is_empty()
                    && Self::is_auth_sensitive_404_path(url);

                if !is_logout_exempt_from_session_recovery(&method_upper, url)
                    && (is_unauth_err || is_session_404 || is_suspect_pm_or_restricted_404)
                {
                    auth_replayed = true;
                    // Release concurrency permit & account lock before verifying/recovering cookies!
                    drop(_fg_guard);
                    drop(_permit);
                    drop(_acct);
                    if self.shared_session_recovery(session_gen, navigation, is_background, self.recover_session_for_replay()).await {
                        if self.session_generation.load(Ordering::Acquire) != session_gen {
                            return Err("账号会话已切换，请求已取消".to_string());
                        }
                        retried = true;
                        force_no_store_replay = true;
                        continue;
                    }
                }
            }

            break (val, navigation, cf_at_dispatch, verify_round_at_dispatch);
        };

        // Post-fetch session generation double-guard: discard stale-account responses if account switched mid-flight!
        if !in_verification && self.session_generation.load(Ordering::Acquire) != session_gen {
            return Err("账号会话已切换，过期响应已丢弃".to_string());
        }

        let logged_out_hdr = eval_res
            .get("loggedOutHeader")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if !in_verification
            && !single_auth_read
            && !auth_replayed
            && eval_res["status"].as_u64().is_some_and(|s| (200..300).contains(&s))
            && eval_res["challenge"].as_str().is_none_or(str::is_empty)
            && is_logged_in
            && !logged_out_hdr.is_empty()
            && !is_logout_exempt_from_session_recovery(&method_upper, url)
        {
            if let Some(eng) = app.bridge_engine() {
                let eng_clone = Arc::clone(&eng);
                let app_clone = app.clone();
                spawn_async(async move {
                    if eng_clone.shared_session_recovery(session_gen, request_navigation, true, eng_clone.recover_session_for_replay()).await {
                        if let Some((username, _)) = eng_clone.passive_identity(session_gen, request_navigation) {
                            let _ = app_clone.emit(
                                "lindo://session-login-hint",
                                json!({ "username": username, "needed": false }),
                            );
                        }
                        emit_diag(
                            &app_clone,
                            "INFO",
                            "AUTH",
                            "LoggedOutHeaderHeal",
                            "捕获 discourse-logged-out 弱信号，已单飞复核并同步会话",
                            None,
                        );
                    }
                });
            }
        }

        let status = eval_res
            .get("status")
            .and_then(|v| v.as_u64())
            .ok_or_else(|| "Empty WebKit fetch status".to_string())? as u16;
        if auth_replayed && (200..300).contains(&status) {
            if let Some((username, _)) = self.passive_identity(session_gen, request_navigation) {
                let _ = app.emit(
                    "lindo://session-login-hint",
                    json!({ "username": username, "needed": false }),
                );
            }
            emit_diag(
                app,
                "INFO",
                "AUTH",
                "SessionRecovered",
                "检测到瞬态登录态未生效，已自动同步会话并恢复请求",
                Some(&format!("method={method_upper} status={status}")),
            );
        }
        let raw_body = eval_res
            .get("body")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let cf_header = eval_res
            .get("challenge")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        let raw_content_type = eval_res
            .get("contentType")
            .and_then(|v| v.as_str())
            .unwrap_or("");

        // Authoritative Cloudflare challenge detection & transparent server response passthrough:
        // - `403` / `429` / `503` with `cf-mitigated: challenge` (or HTML challenge page) is classified truthfully as a challenge.
        // - Genuine Discourse 429 responses pass straight through with their authentic server body & `Retry-After` without local lockouts.
        let is_challenge =
            Self::is_cf_challenge_response(status, cf_header, raw_content_type, &raw_body);
        let is_challenge_429 = status == 429 && is_challenge;
        let body = if is_challenge {
            if raw_body.starts_with(CF_CHALLENGE_PREFIX) {
                raw_body
            } else {
                format!("{CF_CHALLENGE_PREFIX}{raw_body}")
            }
        } else {
            raw_body
        };
        let had_unauth_logged_hdr = eval_res
            .get("hadUnauthLoggedHeader")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let is_unauth = Self::is_unauthenticated_response(status, &body);

        let is_shared_csrf =
            eval_res["responseSource"] == "csrf" && eval_res["sharedCsrf"] == true;
        let wait_hint = server_wait_hint(&eval_res, (now_epoch_ms() / 1000) as i64);
        let rate_limited_ms = wait_hint.map(|(ms, _)| ms);
        if status == 429 {
            let now = Instant::now();
            if !is_shared_csrf {
                self.api_pacer.lock().unwrap().on_rate_limit(now);
            }
            if !is_shared_csrf && (is_timings_req || (is_challenge && !is_background)) {
                let secs = self.inner.lock().unwrap().record_timing_backoff(session_gen, now);
                emit_diag(app, "INFO", "NETWORK", "BackgroundPause", "延后阅读时长上报",
                    Some(&format!("timings={is_timings_req} challenge={is_challenge} status=429 pauseSecs={secs} serverWaitMs={rate_limited_ms:?}")));
            }
            // A bare 429 is local pressure, not a server countdown or a challenge.
            if let Some(ms) = rate_limited_ms.or_else(|| (!is_challenge).then_some(4_000)) {
                let is_json_429 = !is_challenge && body.trim_start().starts_with('{');
                let lower_req_url = url.to_ascii_lowercase();
                let is_search_endpoint = lower_req_url.contains("/search.json")
                    || lower_req_url.contains("/search/query.json")
                    || lower_req_url.contains("/u/search/users.json")
                    || lower_req_url.contains("/tags/filter/search");
                // Action-scoped Discourse JSON 429s (write actions or search rate limits) must not lock out
                // unrelated foreground reads globally; only pace/cool background traffic.
                let is_action_only_429 = is_json_429 && (is_write || is_search_endpoint);
                let mut rt = self.inner.lock().unwrap();
                if !is_timings_req {
                    if is_background || !is_action_only_429 {
                        rt.record_wait(now, ms, is_background, false);
                    } else if is_search_endpoint {
                        rt.record_wait(now, ms.min(15_000), true, false);
                    }
                }
            }
        }
        // Keep the raw challenge flag for diagnostics, but a server deadline
        // takes precedence over prompting, invalidating clearance or changing routes.
        let wait_only = status == 429 && rate_limited_ms.is_some();
        if is_timings_req {
            self.note_timing_response(Instant::now(), is_challenge && !wait_only, rate_limited_ms);
            if is_challenge && !is_challenge_429 && !wait_only && self.note_timings_hard_challenge() {
                let _ = app.emit("lindo://reading-sync-verify-needed", true);
            } else if (200..300).contains(&status) && !is_challenge {
                self.clear_reading_sync_challenge_state(Some(app));
            }
            if is_challenge_429 && !wait_only {
                self.challenge_loop_detector.lock().unwrap().note_background_challenge_429(now_epoch_ms());
            }
        } else if is_challenge && !wait_only && !is_shared_csrf {
            if is_write && !is_challenge_429 && !is_telemetry_poll {
                self.verify_coord.lock().unwrap().note_write_challenge();
            }
            let had_healthy_cf = self.cf_authority.lock().unwrap().has_healthy_incumbent();
            let current_cf = {
                let raw = self.state.lock().unwrap().raw_cookies.clone();
                Self::parse_cookie_map(&raw).remove("cf_clearance")
            };
            let current_verify_round = self.verify_coord.lock().unwrap().last_passed_round();
            // Attribute a challenge only to the clearance actually dispatched, and never poison
            // a fresher ticket rotated by a newer verification round while this fetch was in flight.
            let can_mark_dispatched_cf = current_verify_round == verify_round_at_dispatch
                && match (&cf_at_dispatch, &current_cf) {
                    (Some(dispatched), Some(cur)) => dispatched == cur,
                    (Some(_), None) => true,
                    (None, None) => true,
                    (None, Some(_)) => false,
                };
            if is_background {
                let now = Instant::now();
                let (bg_escalated, bg_write_streak) = {
                    let mut tr = self.bg_challenge_tracker.lock().unwrap();
                    let esc = tr.note_background_challenge_classified(
                        is_write,
                        had_healthy_cf,
                        is_telemetry_poll,
                        now,
                    );
                    (esc, tr.consecutive_write_hits())
                };
                if is_challenge_429 {
                    self.challenge_loop_detector
                        .lock()
                        .unwrap()
                        .note_background_challenge_429(now_epoch_ms());
                    self.emit_challenge_loop_hint_if_changed(app);
                }
                if bg_escalated && !is_telemetry_poll && !is_challenge_429 && can_mark_dispatched_cf {
                    self.cf_authority
                        .lock()
                        .unwrap()
                        .note_challenged(cf_at_dispatch.as_deref());
                }
                let mut rt = self.inner.lock().unwrap();
                let bg_cool_secs = if is_write && bg_write_streak == 1 && !bg_escalated {
                    10
                } else {
                    30
                };
                rt.pause_background(now + Duration::from_secs(bg_cool_secs));
            } else {
                if !is_challenge_429 && can_mark_dispatched_cf {
                    self.cf_authority
                        .lock()
                        .unwrap()
                        .note_challenged(cf_at_dispatch.as_deref());
                }
                let emit_cf_attention = if is_challenge_429 {
                    let now_ms = now_epoch_ms();
                    let ech_snap = crate::ech_desktop::current_snapshot();
                    let (rotated_sticky, pass_age, chl_count) = {
                        let mut det = self.challenge_loop_detector.lock().unwrap();
                        det.note_challenge_429(now_ms);
                        let rot = det.should_rotate_ech_sticky_ip_on_challenge_429(
                            ech_snap.active,
                            in_verification,
                            now_ms,
                        );
                        (
                            rot,
                            det.last_pass_age_secs(now_ms),
                            det.recent_challenge_429_count(now_ms),
                        )
                    };
                    if rotated_sticky {
                        let _ = lindo_ech::rotate_sticky_ip_for_challenge();
                        emit_diag(
                            app,
                            "INFO",
                            "NETWORK",
                            "EchGateway",
                            "短间隔重复触发 challenge-429，已轮换 ECH stickyIp 边缘节点 (30m 冷宫)",
                            Some(&format!(
                                "stickyIp={} lastPassAge={}s chl429={chl_count}",
                                if ech_snap.sticky_ip.is_empty() { "auto" } else { &ech_snap.sticky_ip },
                                pass_age.map(|v| v as i64).unwrap_or(-1)
                            )),
                        );
                    }
                    self.emit_challenge_loop_hint_if_changed(app);
                    let emit = self.record_operation_challenge(
                        true, rate_limited_ms, in_verification, Instant::now(), operation, explicit_retry,
                    );
                    if !in_verification
                        && can_mark_dispatched_cf
                        && self.verify_coord.lock().unwrap().pending_connection().is_none()
                        && self.cf_429_classifier.lock().unwrap().session_hits() >= 2
                    {
                        self.cf_authority
                            .lock()
                            .unwrap()
                            .note_challenged_soft_429(cf_at_dispatch.as_deref());
                    }
                    emit
                } else if !in_verification
                    && self.verify_coord.lock().unwrap().pending_connection().is_none()
                {
                    let now_ms = now_epoch_ms();
                    let ech_snap = crate::ech_desktop::current_snapshot();
                    let (rotated_sticky, pass_age, chl_count) = {
                        let mut det = self.challenge_loop_detector.lock().unwrap();
                        let rot = det.should_rotate_ech_sticky_ip_on_challenge_429(
                            ech_snap.active,
                            in_verification,
                            now_ms,
                        );
                        (
                            rot,
                            det.last_pass_age_secs(now_ms),
                            det.recent_challenge_429_count(now_ms),
                        )
                    };
                    if rotated_sticky {
                        let _ = lindo_ech::rotate_sticky_ip_for_challenge();
                        emit_diag(
                            app,
                            "INFO",
                            "NETWORK",
                            "EchGateway",
                            "过盾后短间隔再次触发前台挑战，已轮换 ECH stickyIp 边缘节点 (30m 冷宫)",
                            Some(&format!(
                                "stickyIp={} lastPassAge={}s chl429={chl_count}",
                                if ech_snap.sticky_ip.is_empty() { "auto" } else { &ech_snap.sticky_ip },
                                pass_age.map(|v| v as i64).unwrap_or(-1)
                            )),
                        );
                    }
                    self.inner.lock().unwrap().cf_attention_notified = true;
                    true
                } else {
                    false
                };
                if emit_cf_attention {
                    let _ = app.emit("lindo://cf-attention-needed", true);
                }
            }
        } else if (200..300).contains(&status) {
            let now = Instant::now();
            let recovery = self.inner.lock().unwrap().fetch_recovery.confirmed(self.bootstrap_key(), request_navigation, now);
            if let Some(elapsed) = recovery {
                emit_diag(app, "INFO", "NETWORK", "TransportRecovery", "恢复后首次收到成功响应",
                    Some(&format!("status={status} navigation={request_navigation} elapsedMs={} background={is_background}",
                        elapsed.as_millis())));
            }
            self.api_pacer.lock().unwrap().on_success(now);
            let same_epoch = self.inner.lock().unwrap().rate_limit_epoch == rate_limit_epoch_at_dispatch;
            let confirmed_read = operation.is_some()
                && same_epoch
                && !had_unauth_logged_hdr
                && Self::healthy_api_payload(&body);
            if confirmed_read {
                crate::ech_desktop::record_route_success(route_ticket);
            }
            let is_non_telemetry_write = is_write && !is_telemetry_poll;
            let healthy_after_challenge = !is_background && same_epoch
                && (confirmed_read || is_non_telemetry_write)
                && self.cf_429_classifier.lock().unwrap().confirm_read(operation, now, explicit_retry);
            let has_unresolved_bg_writes = {
                let mut tr = self.bg_challenge_tracker.lock().unwrap();
                if !is_telemetry_poll {
                    tr.note_healthy_response(is_write);
                }
                tr.has_unresolved_write_challenges()
            };
            let has_any_unresolved_writes = if !is_background {
                let mut coord = self.verify_coord.lock().unwrap();
                coord.note_healthy_response(is_non_telemetry_write, has_unresolved_bg_writes);
                has_unresolved_bg_writes || coord.has_unresolved_write_challenge()
            } else {
                if is_non_telemetry_write
                    && !has_unresolved_bg_writes
                    && self.cf_authority.lock().unwrap().has_healthy_incumbent()
                {
                    self.verify_coord
                        .lock()
                        .unwrap()
                        .note_healthy_response(true, false);
                }
                has_unresolved_bg_writes
                    || self
                        .verify_coord
                        .lock()
                        .unwrap()
                        .has_unresolved_write_challenge()
            };
            let clear_banner = {
                let mut rt = self.inner.lock().unwrap();
                if healthy_after_challenge {
                    rt.challenge_429_streak = 0;
                    rt.fg_challenge_until = None;
                }
                if !is_background {
                    if confirmed_read {
                        rt.clear_rate_limit_if_epoch(rate_limit_epoch_at_dispatch);
                    }
                    rt.bootstrap_challenged = false;
                    // Never clear `bg_challenge_until` or hide `cf-attention-needed` on a foreground GET 200
                    // while ANY write challenge (foreground or background) remains unresolved!
                    if !has_any_unresolved_writes && healthy_after_challenge {
                        rt.bg_challenge_until = None;
                        rt.pending_interactive_challenge = false;
                        rt.last_challenge_url = None;
                        if rt.cf_attention_notified {
                            rt.cf_attention_notified = false;
                            true
                        } else {
                            false
                        }
                    } else {
                        false
                    }
                } else if is_non_telemetry_write && !has_any_unresolved_writes {
                    rt.bg_challenge_until = None;
                    rt.pending_interactive_challenge = false;
                    if rt.cf_attention_notified {
                        rt.cf_attention_notified = false;
                        true
                    } else {
                        false
                    }
                } else {
                    false
                }
            };
            if clear_banner {
                let _ = app.emit("lindo://cf-attention-needed", false);
            }
            if !is_background && !has_any_unresolved_writes {
                let live_cf = {
                    let raw = self.state.lock().unwrap().raw_cookies.clone();
                    Self::parse_cookie_map(&raw).remove("cf_clearance")
                };
                if let Some(cf_val) = live_cf {
                    let ts = now_epoch_ms();
                    let mut auth = self.cf_authority.lock().unwrap();
                    if healthy_after_challenge
                        || (is_non_telemetry_write && same_epoch && !had_unauth_logged_hdr)
                    {
                        auth.rehabilitate_soft_429_if_confirmed(Some(&cf_val), ts);
                    }
                    auth.confirm_healthy(&cf_val, ts);
                }
            }
        }

        if !in_verification && is_challenge && method_upper == "GET" {
            if !url.contains("/session/") && !url.contains("/user-api-key/") {
                let mut rt = self.inner.lock().unwrap();
                // P1-3: record background challenges too (e.g. `/latest.json` 429 cf-mitigated=challenge),
                // so verify completion can re-probe the URL that was actually blocked. A background
                // read only fills an empty slot and never overrides the foreground URL.
                if !is_background
                    || (rt.last_challenge_url.is_none() && is_reprobeable_challenge_url(&method_upper, url))
                {
                    rt.last_challenge_url = Some(url.to_string());
                }
            }
        }

        if !in_verification && is_challenge && method_upper == "POST" && url == "https://linux.do/posts.json" {
            if let Some(id) = form.as_ref().and_then(|f| f.get("topic_id")).and_then(|id| id.parse::<u64>().ok()) {
                self.inner.lock().unwrap().last_challenge_url = Some(format!("https://linux.do/t/{id}"));
            }
        }

        // Sync rotated _t cookies synchronously on writes/auth, and asynchronously in background on periodic reads so UI never waits!
        if !in_verification && (200..400).contains(&status) && !is_challenge {
            let should_sync = {
                let mut rt = self.inner.lock().unwrap();
                let elapsed_ok = rt
                    .last_cookie_sync
                    .map(|t| t.elapsed() >= Duration::from_secs(20))
                    .unwrap_or(true);
                if !idempotent || url.contains("/session/") || elapsed_ok {
                    rt.last_cookie_sync = Some(Instant::now());
                    true
                } else {
                    false
                }
            };
            if should_sync {
                let expect_auth = url.contains("/session/otp/");
                if !idempotent || url.contains("/session/") {
                    let _ = self.sync_cookies_from_webkit(expect_auth).await;
                } else if let Some(eng) = app.bridge_engine() {
                    let eng_clone = Arc::clone(&eng);
                    spawn_async(async move {
                        let _ = eng_clone.sync_cookies_from_webkit(false).await;
                    });
                }
            }
        }

        // A response from Discourse's identity endpoint can clear a stale re-login hint
        // immediately on authenticated 200, while `needed == true` is deferred to
        // `confirm_passive_expiry` -> `observe_guest_session` so an unconfirmed single 404
        // (or an interrupted pre-verify check) never leaves a false re-login banner stuck.
        if !in_verification && is_logged_in && method_upper == "GET" && url == "https://linux.do/session/current.json" {
            if let Some((username, _)) = self.passive_identity(session_gen, request_navigation) {
                if Self::session_login_hint(&eval_res, &username) == Some(false) {
                    let key = self.session_recovery_key(session_gen, request_navigation);
                    let mut rt = self.inner.lock().unwrap();
                    rt.session_auth.note_authenticated_evidence();
                    if rt.writes_paused(key, Instant::now()) { rt.uncertain_session = None; }
                    drop(rt);
                    let _ = app.emit("lindo://session-login-hint", json!({ "username": username, "needed": false }));
                }
            }
        }

        // Throttled non-blocking passive session expiry check (eliminates 4x synchronous request storm per click when `_t` expires!)
        let session_rejected = url.contains("/session/current.json")
            && !is_challenge
            && (status == 404
                || (status == 403
                    && (body.contains("\"invalid_access\"")
                        || body.contains("\"not_logged_in\""))));
        let weak_background_signal = passive_auth_read && !logged_out_hdr.is_empty();
        if !in_verification && !is_challenge && status != 429
            && (is_unauth || had_unauth_logged_hdr || session_rejected || weak_background_signal)
        {
            if let (Some(key), Some(eng)) = (
                self.session_recovery_key(session_gen, request_navigation),
                app.bridge_engine(),
            ) {
                if self.inner.lock().unwrap().begin_expiry_check(key, Instant::now()) {
                    let eng_clone = Arc::clone(&eng);
                    let app_clone = app.clone();
                    spawn_async(async move {
                        eng_clone.confirm_passive_expiry(
                            &app_clone, session_gen, request_navigation, key, passive_auth_read,
                        ).await;
                    });
                }
            }
        }

        let cf_ray = eval_res
            .get("cfRay")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .map(|s| s.trim().to_string());
        let retry_after = eval_res
            .get("retryAfter")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .map(|s| s.trim().to_string());
        let content_type = eval_res
            .get("contentType")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .map(|s| s.trim().to_string());
        let request_id = eval_res
            .get("requestId")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .map(|s| s.trim().to_string());
        let csrf_refreshed = eval_res
            .get("csrfRefreshed")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let guest_fallback = eval_res
            .get("guestFallback")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let body_bytes = body.len();

        if !in_verification && self.session_generation.load(Ordering::Acquire) != session_gen {
            return Err("账号会话已切换，过期响应已丢弃".to_string());
        }

        Ok(SiteHttpResponse {
            status,
            body,
            is_challenge,
            is_unauthenticated: is_unauth,
            rate_limited_ms,
            diag: Some(SiteHttpDiag {
                cf_ray,
                cf_mitigated: if cf_header.is_empty() {
                    None
                } else {
                    Some(cf_header.to_string())
                },
                retry_after,
                content_type,
                request_id,
                local_cooldown: false,
                is_challenge_429,
                pace_wait_ms,
                cooldown_wait_ms,
                retried,
                silent_cf_revalidated,
                verify_attempted,
                verify_round,
                verify_cooldown_ms,
                ineffective_clearance,
                csrf_refreshed,
                guest_fallback,
                body_bytes,
                ..SiteHttpDiag::response_context(&eval_res, route_start, wait_hint.map(|(_, source)| source))
            }),
        })
    }


    pub(super) fn check_write_session(&self, generation: u64) -> Result<(), String> {
        let key = self.session_recovery_key(generation, self.nav_nonce_seq.load(Ordering::Acquire));
        if self.inner.lock().unwrap().writes_paused(key, Instant::now()) {
            return Err("登录状态暂时无法确认，本次操作未发送。请检查登录状态后重试".into());
        }
        Ok(())
    }

    pub(super) fn check_upload_runtime_guard(&self) -> Result<Option<SiteHttpResponse>, String> {
        self.check_write_session(self.session_generation.load(Ordering::Acquire))?;
        let rt = self.inner.lock().unwrap();
        if rt.login_window_open {
            return Err("正在确认登录账号，请稍后再试".to_string());
        }
        if rt.verifying || rt.bootstrap_challenged {
            return Ok(Some(SiteHttpResponse {
                status: 403,
                body: format!("{CF_CHALLENGE_PREFIX}verifying"),
                is_challenge: true,
                is_unauthenticated: false,
                rate_limited_ms: None,
                diag: Some(SiteHttpDiag {
                    local_cooldown: true,
                    ..Default::default()
                }),
            }));
        }
        Ok(rt.upload_backoff(Instant::now()))
    }

    pub async fn cancel_upload(&self, upload_id: &str) {
        let clean = upload_id.trim();
        if clean.is_empty() {
            return;
        }
        let key_json = serde_json::to_string(clean).unwrap_or_else(|_| "\"\"".to_string());
        let script = format!(
            r#"(() => {{
                const k = {key_json};
                if (!k) return false;
                window.__lindoCancelledUploads = window.__lindoCancelledUploads || {{}};
                const nowMs = Date.now();
                const cancelKeys = Object.keys(window.__lindoCancelledUploads);
                if (cancelKeys.length >= 128) {{
                    for (const ck of cancelKeys) {{
                        if (!window.__lindoCancelledUploads[ck] || nowMs - window.__lindoCancelledUploads[ck] > 300000) {{
                            delete window.__lindoCancelledUploads[ck];
                        }}
                    }}
                    const remaining = Object.keys(window.__lindoCancelledUploads);
                    if (remaining.length >= 128) {{
                        remaining.sort((a, b) => (window.__lindoCancelledUploads[a] || 0) - (window.__lindoCancelledUploads[b] || 0));
                        for (let i = 0; i <= remaining.length - 128; i++) {{
                            delete window.__lindoCancelledUploads[remaining[i]];
                        }}
                    }}
                }}
                window.__lindoCancelledUploads[k] = nowMs;
                const map = window.__lindoActiveUploads;
                const fn = map && map[k];
                if (typeof fn === 'function') {{
                    delete map[k];
                    try {{ fn(); }} catch (_) {{}}
                    return true;
                }}
                return false;
            }})()"#
        );
        let _ = native_call("evaluate", json!({ "script": script }), 5).await;
    }

    pub async fn upload(
        &self,
        app: &CoreHostHandle,
        filename: &str,
        mime: &str,
        data_base64: &str,
        expected_session: Option<&ExpectedSession>,
        upload_type: Option<&str>,
        upload_id: Option<&str>,
    ) -> Result<SiteHttpResponse, String> {
        let session_gen = self.session_generation.load(Ordering::Acquire);
        if let Some(expected) = expected_session {
            expected.check(&self.state.lock().unwrap(), session_gen)?;
        }
        let _active_bridge_op = self.enter_active_bridge_op();
        let resolved_upload_type = upload_type
            .map(str::trim)
            .filter(|v| !v.is_empty())
            .unwrap_or("composer");
        static UPLOAD_KEY_SEQ: AtomicU64 = AtomicU64::new(1);
        let resolved_upload_id = upload_id
            .map(str::trim)
            .filter(|v| !v.is_empty())
            .map(ToOwned::to_owned)
            .unwrap_or_else(|| format!("up_{}", UPLOAD_KEY_SEQ.fetch_add(1, Ordering::Relaxed)));
        let csrf_owner = self.current_csrf_owner();
        let has_browser_t = {
            let raw = self.state.lock().unwrap().raw_cookies.clone();
            Self::parse_cookie_map(&raw)
                .get("_t")
                .is_some_and(|v| !v.trim().is_empty())
        };
        let (upload_user_api_key, upload_user_api_client_id) = if !has_browser_t {
            self.inner
                .lock()
                .unwrap()
                .host_user_api_key
                .clone()
                .unwrap_or_default()
        } else {
            (String::new(), String::new())
        };
        let cfg = json!({
            "name": filename,
            "mime": mime,
            "data": data_base64,
            "uploadType": resolved_upload_type,
            "uploadId": resolved_upload_id,
            "csrfOwner": csrf_owner,
            "userApiKey": upload_user_api_key,
            "userApiClientId": upload_user_api_client_id
        });
        let script = format!(
            r#"(() => new Promise((resolve) => {{
                const c = {cfg};
                const uid = c.uploadId || '';
                const hardCapMs = 96000;
                const readResetHdr = (h) =>
                    h.get('x-ratelimit-reset') || h.get('ratelimit-reset') || h.get('x-rate-limit-reset');
                let settled = false;
                let activeCtrl = null;
                const cleanupUid = () => {{
                    if (!uid) return;
                    if (window.__lindoActiveUploads) delete window.__lindoActiveUploads[uid];
                    if (window.__lindoCancelledUploads) delete window.__lindoCancelledUploads[uid];
                }};
                const finish = (payload) => {{
                    if (settled) return;
                    settled = true;
                    clearTimeout(hardTimer);
                    cleanupUid();
                    resolve(payload);
                }};
                if (uid) {{
                    if (window.__lindoCancelledUploads && window.__lindoCancelledUploads[uid]) {{
                        return finish({{ netErr: 'upload_aborted_by_user', originLost: false }});
                    }}
                    window.__lindoActiveUploads = window.__lindoActiveUploads || {{}};
                    window.__lindoActiveUploads[uid] = () => {{
                        try {{ if (activeCtrl) activeCtrl.abort(); }} catch (_) {{}}
                        finish({{ netErr: 'upload_aborted_by_user', originLost: false }});
                    }};
                }}
                const hardTimer = setTimeout(() => {{
                    try {{ if (activeCtrl) activeCtrl.abort(); }} catch (_) {{}}
                    let originLostNow = false;
                    try {{ originLostNow = location.origin !== 'https://linux.do'; }} catch (_) {{ originLostNow = true; }}
                    finish({{ netErr: 'upload_js_hard_timeout:96000ms', originLost: originLostNow }});
                }}, hardCapMs);
                (async () => {{
                    try {{
                        if (location.origin !== 'https://linux.do') return finish({{ beforeDispatch: true }});
                        const owner = (typeof c.csrfOwner === 'string' && c.csrfOwner.length > 0) ? c.csrfOwner : '__anon__';
                        if (typeof window.__lindoCsrfOwner === 'string' && window.__lindoCsrfOwner.length > 0 && window.__lindoCsrfOwner !== owner) {{
                            window.__lindoCsrf = null;
                            window.__lindoIgnoreDomCsrf = true;
                            window.__lindoCsrfCooldownUntil = 0;
                        }}
                        window.__lindoCsrfOwner = owner;
                        const fetchUploadCsrf = async () => {{
                            const csrfCtrl = new AbortController();
                            activeCtrl = csrfCtrl;
                            const csrfTimer = setTimeout(() => {{ try {{ csrfCtrl.abort(); }} catch (_) {{}} }}, 10000);
                            let csrfRes;
                            try {{
                                csrfRes = await fetch('/session/csrf.json', {{ credentials: 'include', cache: 'no-store', signal: csrfCtrl.signal }});
                            }} finally {{
                                clearTimeout(csrfTimer);
                            }}
                            if (!csrfRes.ok) return {{ err: {{ responseSource: 'csrf', targetDispatched: false, status: csrfRes.status, body: await csrfRes.text(), challenge: csrfRes.headers.get('cf-mitigated'), cfRay: csrfRes.headers.get('cf-ray'), contentType: csrfRes.headers.get('content-type'), retryAfter: csrfRes.headers.get('Retry-After'), rateLimitReset: readResetHdr(csrfRes.headers) }} }};
                            const tok = (await csrfRes.json()).csrf || '';
                            if (tok) {{
                                window.__lindoCsrf = tok;
                                window.__lindoCsrfCooldownUntil = 0;
                            }}
                            return {{ token: tok }};
                        }};
                        const uploadHeaders = {{
                            'Accept': 'application/json, text/javascript, */*; q=0.01',
                            'X-Requested-With': 'XMLHttpRequest',
                            'Discourse-Present': 'true'
                        }};
                        let usedCachedCsrf = false;
                        if (c.userApiKey) {{
                            uploadHeaders['User-Api-Key'] = c.userApiKey;
                            if (c.userApiClientId) uploadHeaders['User-Api-Client-Id'] = c.userApiClientId;
                        }} else {{
                            let token = (window.__lindoCsrfOwner === owner ? window.__lindoCsrf : '') || (!window.__lindoIgnoreDomCsrf && document.querySelector('meta[name="csrf-token"]')?.content) || '';
                            if (token) {{
                                usedCachedCsrf = true;
                            }} else {{
                                const fresh = await fetchUploadCsrf();
                                if (fresh.err) return finish(fresh.err);
                                token = fresh.token || '';
                            }}
                            if (!token) return finish({{ responseSource: 'local', targetDispatched: false, status: 422, body: '{{"errors":["请先完成登录"]}}' }});
                            uploadHeaders['X-CSRF-Token'] = token;
                        }}
                        const bin = atob(c.data);
                        const bytes = new Uint8Array(bin.length);
                        for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
                        const buildForm = () => {{
                            const form = new FormData();
                            form.append('upload_type', c.uploadType || 'composer');
                            form.append('type', c.uploadType || 'composer');
                            form.append('synchronous', 'true');
                            form.append('files[]', new Blob([bytes], {{ type: c.mime }}), c.name);
                            return form;
                        }};
                        const postUpload = () => new Promise((resUp, rejUp) => {{
                            const xhr = new XMLHttpRequest();
                            let upDone = false;
                            let stallTimer = null;
                            const stallCapMs = 15000;
                            const upTimer = setTimeout(() => {{
                                try {{ xhr.abort(); }} catch (_) {{}}
                                rejUp(new Error('upload_request_timeout:85000ms'));
                            }}, 85000);
                            const clearTimers = () => {{
                                clearTimeout(upTimer);
                                if (stallTimer) {{
                                    clearTimeout(stallTimer);
                                    stallTimer = null;
                                }}
                            }};
                            const armStallTimer = () => {{
                                if (upDone || settled) return;
                                if (stallTimer) clearTimeout(stallTimer);
                                stallTimer = setTimeout(() => {{
                                    if (upDone || settled) return;
                                    try {{ xhr.abort(); }} catch (_) {{}}
                                    rejUp(new Error('upload_stalled_no_progress:15000ms'));
                                }}, stallCapMs);
                            }};
                            activeCtrl = {{ abort: () => {{ clearTimers(); try {{ xhr.abort(); }} catch (_) {{}} }} }};
                            xhr.open('POST', '/uploads.json', true);
                            xhr.withCredentials = true;
                            for (const [k, v] of Object.entries(uploadHeaders)) {{
                                try {{ xhr.setRequestHeader(k, v); }} catch (_) {{}}
                            }}
                            if (xhr.upload) {{
                                xhr.upload.onprogress = () => {{ armStallTimer(); }};
                                xhr.upload.onload = () => {{
                                    upDone = true;
                                    if (stallTimer) {{
                                        clearTimeout(stallTimer);
                                        stallTimer = null;
                                    }}
                                }};
                            }}
                            xhr.onload = () => {{
                                clearTimers();
                                const hdrs = {{
                                    get: (name) => {{
                                        try {{ return xhr.getResponseHeader(name); }} catch (_) {{ return null; }}
                                    }}
                                }};
                                resUp({{
                                    r: {{ status: xhr.status, headers: hdrs }},
                                    bodyText: typeof xhr.responseText === 'string' ? xhr.responseText : ''
                                }});
                            }};
                            xhr.onerror = () => {{
                                clearTimers();
                                rejUp(new Error('upload_network_error'));
                            }};
                            xhr.onabort = () => {{
                                clearTimers();
                                rejUp(new Error('upload_aborted'));
                            }};
                            armStallTimer();
                            xhr.send(buildForm());
                        }});
                        let {{ r, bodyText }} = await postUpload();
                        if (!c.userApiKey && !r.headers.get('cf-mitigated') && (r.status === 403 || r.status === 422) && /csrf|authenticity token/i.test(bodyText || '')) {{
                            window.__lindoCsrf = null;
                            window.__lindoIgnoreDomCsrf = true;
                            if (usedCachedCsrf && !settled) {{
                                const fresh = await fetchUploadCsrf();
                                if (fresh.err) return finish(fresh.err);
                                if (fresh.token && !settled) {{
                                    uploadHeaders['X-CSRF-Token'] = fresh.token;
                                    const retried = await postUpload();
                                    r = retried.r;
                                    bodyText = retried.bodyText;
                                }}
                            }}
                        }}
                        return finish({{ responseSource: 'target', targetDispatched: true, status: r.status, body: bodyText, challenge: r.headers.get('cf-mitigated'), cfRay: r.headers.get('cf-ray'), contentType: r.headers.get('content-type'), retryAfter: r.headers.get('Retry-After'), rateLimitReset: readResetHdr(r.headers) }});
                    }} catch (err) {{
                        let originLostNow = false;
                        try {{ originLostNow = location.origin !== 'https://linux.do'; }} catch (_) {{ originLostNow = true; }}
                        return finish({{ netErr: String((err && err.message) || err || 'Upload failed'), originLost: originLostNow }});
                    }}
                }})();
            }}))()"#
        );

        struct JsUploadAbortOnDrop {
            upload_id: Option<String>,
        }
        impl Drop for JsUploadAbortOnDrop {
            fn drop(&mut self) {
                if let Some(uid) = self.upload_id.take() {
                    let cancel_js = format!(
                        "(() => {{ try {{ window.__lindoCancelledUploads = window.__lindoCancelledUploads || {{}}; window.__lindoCancelledUploads[{id}] = true; if (window.__lindoActiveUploads && typeof window.__lindoActiveUploads[{id}] === 'function') window.__lindoActiveUploads[{id}](); }} catch (_) {{}} return true; }})()",
                        id = json!(uid)
                    );
                    spawn_async(async move {
                        let _ = native_call("evaluate", json!({ "script": cancel_js }), 2).await;
                    });
                }
            }
        }

        let verify_attempted = false;
        let verify_round: Option<u64> = None;
        let verify_cooldown_ms: u64 = 0;
        let ineffective_clearance = false;
        let mut origin_reloaded_once = false;

        let route_start = crate::ech_desktop::diagnostic_route();
        let (res, dispatched_cf, dispatched_verify_pass_epoch): (Value, Option<String>, u64) = loop {
            let _acct = self.account_lock.read().await;
            if self.session_generation.load(Ordering::Acquire) != session_gen {
                return Err("账号会话已切换，上传已取消".to_string());
            }
            let _permit = self.priority_gate.acquire(RequestPriority::High).await;
            let _fg = FgRequestGuard::enter(&self.active_fg_requests);
            if let Some(guarded) = self.check_upload_runtime_guard()? {
                return Ok(guarded);
            }
            self.ensure_ready(false).await?;
            if let Some(guarded) = self.check_upload_runtime_guard()? {
                return Ok(guarded);
            }

            let cur_dispatched_cf = {
                let raw = self.state.lock().unwrap().raw_cookies.clone();
                Self::parse_cookie_map(&raw)
                    .remove("cf_clearance")
                    .map(|v| v.trim().to_string())
                    .filter(|v| !v.is_empty())
            };
            let cur_verify_pass_epoch = self.cf_authority.lock().unwrap().verify_pass_epoch;
            let eval_val = {
                let _nav = self.nav_lock.read().await;
                if self.session_generation.load(Ordering::Acquire) != session_gen {
                    return Err("账号会话已切换，上传已取消".to_string());
                }
                if let Some(expected) = expected_session {
                    expected.check(&self.state.lock().unwrap(), session_gen)?;
                }
                let mut upload_abort_guard = JsUploadAbortOnDrop {
                    upload_id: Some(resolved_upload_id.clone()),
                };
                let evaluated = native_call("evaluate", json!({ "script": script }), 105).await?;
                upload_abort_guard.upload_id = None;
                evaluated
            };
            if eval_val.get("beforeDispatch").and_then(|v| v.as_bool()) == Some(true) {
                if !origin_reloaded_once {
                    origin_reloaded_once = true;
                    self.inner.lock().unwrap().origin_ready = false;
                    self.ensure_ready(true).await?;
                    continue;
                }
                return Err("内置网页上下文正在唤醒，请重试上传".to_string());
            }
            if let Some(net_err) = eval_val.get("netErr").and_then(|v| v.as_str()) {
                return Err(format!("上传请求超时或中断: {net_err}"));
            }
            break (eval_val, cur_dispatched_cf, cur_verify_pass_epoch);
        };

        let status = res.get("status").and_then(|v| v.as_u64()).unwrap_or(500) as u16;
        let body = res.get("body").and_then(|v| v.as_str()).unwrap_or("").to_string();
        let cf_hdr = res.get("challenge").and_then(|v| v.as_str()).unwrap_or("");
        let ct_hdr = res.get("contentType").and_then(|v| v.as_str()).unwrap_or("");
        let is_challenge = Self::is_cf_challenge_response(status, cf_hdr, ct_hdr, &body);
        let is_challenge_429 = status == 429 && is_challenge;
        let is_unauthenticated = Self::is_unauthenticated_response(status, &body);
        let wait_hint = server_wait_hint(&res, (now_epoch_ms() / 1000) as i64);
        let rate_limited_ms = wait_hint.map(|(ms, _)| ms);
        if let Some(ms) = rate_limited_ms.or_else(|| (status == 429 && !is_challenge).then_some(4_000)) {
            self.inner.lock().unwrap().record_wait(Instant::now(), ms, false, true);
        }
        if is_challenge && rate_limited_ms.is_none() {
            if !is_challenge_429 {
                self.verify_coord.lock().unwrap().note_write_challenge();
                // M5: Attribute challenge strictly to the pre-dispatch `cf_clearance` (and only if no
                // active verify pass — rotated OR verified_without_rotation — completed while this
                // up-to-105s upload was in flight).
                if let Some(cf) = dispatched_cf.as_deref() {
                    let mut auth = self.cf_authority.lock().unwrap();
                    if auth.verify_pass_epoch == dispatched_verify_pass_epoch {
                        auth.note_challenged(Some(cf));
                    }
                }
                self.inner.lock().unwrap().last_challenge_url = None;
            }
            let emit_cf_attention = if is_challenge_429 {
                self.challenge_loop_detector
                    .lock()
                    .unwrap()
                    .note_challenge_429(now_epoch_ms());
                self.emit_challenge_loop_hint_if_changed(app);
                self.record_operation_challenge(true, rate_limited_ms, false, Instant::now(), None, false)
            } else if self.verify_coord.lock().unwrap().pending_connection().is_none() {
                self.inner.lock().unwrap().cf_attention_notified = true;
                true
            } else {
                false
            };
            if emit_cf_attention {
                let _ = app.emit("lindo://cf-attention-needed", true);
            }
        } else if (200..300).contains(&status) && !is_challenge {
            let now = Instant::now();
            self.api_pacer.lock().unwrap().on_success(now);
            let healthy_after_challenge = self.cf_429_classifier.lock().unwrap().confirm(None, now);
            let has_bg_writes = {
                let mut tr = self.bg_challenge_tracker.lock().unwrap();
                tr.note_healthy_response(true);
                tr.has_unresolved_write_challenges()
            };
            let any_unresolved = {
                let mut coord = self.verify_coord.lock().unwrap();
                coord.note_healthy_response(true, has_bg_writes);
                has_bg_writes || coord.has_unresolved_write_challenge()
            };
            let clear_banner = {
                let mut rt = self.inner.lock().unwrap();
                if healthy_after_challenge && !any_unresolved && rt.cf_attention_notified {
                    rt.cf_attention_notified = false;
                    true
                } else {
                    false
                }
            };
            if clear_banner {
                let _ = app.emit("lindo://cf-attention-needed", false);
            }
        }
        let body_bytes = body.len();
        Ok(SiteHttpResponse {
            status,
            body,
            is_challenge,
            is_unauthenticated,
            rate_limited_ms,
            diag: Some(SiteHttpDiag {
                retry_after: res["retryAfter"].as_str().filter(|s| !s.is_empty()).map(str::to_owned),
                is_challenge_429,
                cf_ray: res.get("cfRay").and_then(|v| v.as_str()).map(|s| s.to_string()),
                cf_mitigated: if cf_hdr.is_empty() {
                    None
                } else {
                    Some(cf_hdr.to_string())
                },
                content_type: if ct_hdr.is_empty() {
                    None
                } else {
                    Some(ct_hdr.to_string())
                },
                verify_attempted,
                verify_round,
                verify_cooldown_ms,
                ineffective_clearance,
                body_bytes,
                ..SiteHttpDiag::response_context(&res, route_start, wait_hint.map(|(_, source)| source))
            }),
        })
    }

}
