// @contract
// Owned state:    verification window lifecycle inside BridgeEngine.inner (via domains::verify_routing)
// Inputs/Events:  verify_or_login*, complete_site_window, run_verify_loop, settle_post_challenge_origin_404_in_place
// Forbidden:      whitewashing challenged cf_clearance before post-sync status verification
// Log tag:        [net.verify_coordinator]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test verify_bdd

use super::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum OriginRecovery {
    Ready,
    Challenged,
    Unavailable,
}

pub(super) enum InPlaceSettleOutcome {
    Completed(SiteWindowResult),
    ResumePolling,
    TimedOutUnverified,
}
pub(super) struct RecoveryRead {
    pub(super) target: ForumReadTarget,
    pub(super) headers: HashMap<String, String>,
    pub(super) referrer: String,
    pub(super) session_generation: Option<u64>,
}

impl VerificationTimeline {
    pub(super) fn log(&self, app: &CoreHostHandle, level: &str, summary: &str) {
        emit_diag(app, level, "AUTH", "VerifyRound", summary, Some(&json!(self).to_string()));
    }

    #[cfg(test)]
    pub(super) async fn record_page_pass(
        &mut self,
        shown: bool,
        hide: impl std::future::Future<Output = Result<Value, String>>,
        on_passed: impl FnOnce(&Self),
    ) {
        self.panel_shown = shown;
        self.web_passed_at_ms = Some(now_epoch_ms());
        on_passed(self);
        if shown && hide.await.is_ok() {
            self.panel_closed_at_ms = Some(now_epoch_ms());
        }
    }

    pub(super) fn finish_recovery(&mut self, recovery: OriginRecovery) -> (&'static str, &'static str) {
        match recovery {
            OriginRecovery::Ready => {
                self.connection_ready_at_ms = Some(now_epoch_ms());
                ("INFO", "验证后的连接已恢复")
            }
            OriginRecovery::Challenged => ("WARN", "论坛读取仍收到站点验证，已停止自动重试"),
            OriginRecovery::Unavailable => ("WARN", "网页验证已通过，连接暂未恢复"),
        }
    }
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UiActivityEventPayload {
    pub composer_open: Option<bool>,
    pub typing_active: Option<bool>,
    pub ime_composing: Option<bool>,
    pub window_visible: Option<bool>,
}

/// Standalone, VM-testable Desktop WebView HTTP bridge script template (`__LINDO_CFG_JSON__` placeholder).
/// Enforces:
/// 1. At-most-once settlement with an outer JS `hardCapMs` timer (`rust_ipc_timeout_secs * 1000 >= js_hard_cap_ms + 5_000`),
///    guaranteeing JS resolves structured `{ netErr, originLost, timedOut }` BEFORE Rust IPC ever times out.
/// 2. Account-scoped CSRF owner isolation (`window.__lindoCsrfOwner`), clearing stale cached tokens across account switches
///    without penalizing fresh WebView boot.
/// 3. Remaining-budget-clamped `AbortController` timeouts across CSRF fetch, primary fetch, guest fallback, and `BAD CSRF` retry.

#[derive(Clone, Copy)]
pub(super) enum SiteWindow<'a> {
    Verification,
    Login,
    Otp(&'a str),
    ImportedAccount(&'a str),
}

// The login probe can contain an account, the CSRF token and a navigation nonce.
// Only fixed phase names and bounded numeric/enum fields may enter diagnostics.
pub(super) fn login_observation(page: &Value) -> &'static str {
    match page["state"].as_str() {
        Some("login") if page["challengePage"] == true => "login_challenge",
        Some("login") => "login",
        Some("challenge") => "interstitial",
        Some("lookupChallenge") => "lookup_challenge",
        Some("ready") => "identity_ready",
        Some("guest") => "guest",
        Some("waiting") if page["rateLimitAttempt"].is_number() => "lookup_limited",
        Some("waiting") => "lookup_pending",
        Some("denied") => "lookup_denied",
        Some("error") => "lookup_error",
        _ if page.is_null() => "previous_document",
        _ => "awaiting_login",
    }
}

pub(super) fn site_window_evidence(status: &Value, probe: &Value) -> Value {
    let source = probe["waitSource"].as_str()
        .filter(|s| matches!(*s, "retry-after" | "rate-limit-reset" | "body" | "local"));
    json!({
        "http": status["mainFrameStatus"].as_u64().filter(|code| (100..=599).contains(code)),
        "mainFrameChallenge": status["mainFrameChallenge"].as_bool(),
        "loading": status["loading"].as_bool(),
        "committed": status["originCommitted"].as_bool(),
        "pending": status["documentPending"].as_bool(),
        "interactive": status["interactiveRequired"].as_bool(),
        "postChallengeNavs": status["postChallengeNavs"].as_u64(),
        "reloadEpoch": status["reloadEpoch"].as_u64(),
        "navigationError": status["navigationErrorCode"].as_i64().filter(|c| *c >= 0),
        "subframeAllowed": status["subframeAllowed"].as_u64(),
        "subframeBlocked": status["subframeBlocked"].as_u64(),
        "waitSource": source,
        "waitMs": source.and_then(|_| probe["waitMs"].as_u64()).filter(|v| *v <= 604_800_000),
    })
}

// A 403 by itself can be a usable challenge. Never interrupt a login or a
// visible interaction, and do not count repeated samples of the same socket.
#[derive(Default)]
pub(super) struct VerificationTransport {
    pub(super) first_failure: Option<Duration>,
    pub(super) interaction: bool,
    pub(super) challenge_responses: u64,
    pub(super) first_challenge_at: Option<Duration>,
    pub(super) prev_loading: bool,
}

impl VerificationTransport {
    const CHALLENGE_LOOP_MIN_RESPONSES: u64 = 3;
    const CHALLENGE_LOOP_IMMEDIATE_RESPONSES: u64 = 4;
    const CHALLENGE_LOOP_MIN_ELAPSED: Duration = Duration::from_secs(8);

    pub(super) fn challenge_looping(&mut self, status: &Value, elapsed: Duration) -> bool {
        if status["cancelled"] == true || status["userReloading"] == true {
            return false;
        }
        let loading = status["loading"] == true;
        if let Some(reported) = status["mainFrameChallengeCount"].as_u64() {
            if reported > self.challenge_responses {
                if self.first_challenge_at.is_none() {
                    self.first_challenge_at = Some(elapsed);
                }
                self.challenge_responses = reported;
            }
        } else {
            let challenged = status["mainFrameChallenge"] == true;
            if challenged && (self.prev_loading || self.challenge_responses == 0) && !loading {
                if self.first_challenge_at.is_none() {
                    self.first_challenge_at = Some(elapsed);
                }
                self.challenge_responses += 1;
            }
        }
        self.prev_loading = loading;
        if self.challenge_responses >= Self::CHALLENGE_LOOP_IMMEDIATE_RESPONSES {
            return true;
        }
        self.challenge_responses >= Self::CHALLENGE_LOOP_MIN_RESPONSES
            && self
                .first_challenge_at
                .is_some_and(|first| elapsed.saturating_sub(first) >= Self::CHALLENGE_LOOP_MIN_ELAPSED)
    }

    pub(super) fn stalled(&mut self, status: &Value, tunnel: Option<(Duration, &str)>, age: Duration) -> bool {
        self.interaction |= status["interactiveRequired"] == true;
        if self.interaction { return false; }
        let Some((at, stage)) = tunnel else { return false };
        if stage == "exchanged" {
            self.first_failure = None;
            return false;
        }
        if !matches!(stage, "closed_before_reply" | "connect_failed" | "connect_timeout" | "connect_rejected" | "io_error") {
            return false;
        }
        let first = *self.first_failure.get_or_insert(at);
        at.saturating_sub(first) >= Duration::from_secs(4)
            && age >= Duration::from_secs(30)
            && status["mainFrameChallenge"] == true
            && status["loading"] == false && status["documentPending"] != true
            && status["userReloading"] != true && status["cancelled"] != true
    }

    /// Fast broken-challenge detector (3.2s+) active across ALL SiteWindow kinds (Verification,
    /// Login, and OTP callback) so users stuck behind a split-routed proxy immediately get a
    /// one-click "切换内置直连并重试" rescue instead of staring at a blank spinner for 300s.
    pub(super) fn broken_tunnel_fast(
        &mut self,
        status: &Value,
        tunnel: Option<(Duration, &str)>,
        age: Duration,
        saw_challenge: bool,
    ) -> bool {
        self.interaction |= status["interactiveRequired"] == true;
        if self.interaction || status["cancelled"] == true || status["userReloading"] == true {
            return false;
        }
        let Some((_, stage)) = tunnel else { return false };
        if stage == "exchanged" {
            return false;
        }
        if !matches!(
            stage,
            "closed_before_reply"
                | "connect_failed"
                | "connect_timeout"
                | "connect_rejected"
                | "io_error"
        ) {
            return false;
        }
        age >= Duration::from_millis(3_200)
            && (status["mainFrameChallenge"] == true || saw_challenge)
    }

    /// Delegates to Core's pure single-track `should_flag_slow_direct_under_vpn_stall` predicate:
    /// when `ech_active && !vpn_yielded` (physical NIC bypass already isolated ECH + Turnstile
    /// completely outside the user's VPN/TUN), NEVER falsely blame VPN or prompt switching to proxy.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn slow_direct_under_vpn_stall(
        &mut self,
        status: &Value,
        tunnel: Option<(Duration, &str)>,
        age: Duration,
        saw_challenge: bool,
        is_force_direct: bool,
        proxy_or_vpn_active: bool,
        ech_active: bool,
        vpn_yielded: bool,
    ) -> bool {
        self.interaction |= status["interactiveRequired"] == true;
        crate::domains::verify_routing::should_flag_slow_direct_under_vpn_stall(
            is_force_direct,
            proxy_or_vpn_active,
            ech_active,
            vpn_yielded,
            self.interaction,
            status["cancelled"] == true || status["userReloading"] == true,
            tunnel.map(|(_, stage)| stage),
            age.as_millis() as u64,
            status["mainFrameChallenge"] == true || saw_challenge,
        )
    }
}
pub(super) struct SiteWindowRescueGuard<'a> {
    pub(super) app: &'a CoreHostHandle,
}

impl Drop for SiteWindowRescueGuard<'_> {
    fn drop(&mut self) {
        let _ = self.app.emit("lindo://site-window-rescue", json!({ "visible": false }));
    }
}


#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum FallbackRescueDecision {
    Recovered { username: String },
    ConfirmedGuest,
    PreserveAndBackoff(&'static str),
}

pub(super) enum GuestSessionObservation {
    Authenticated,
    ConfirmedGuest(ConfirmedGuestSession),
    Inconclusive,
}

pub(super) enum SiteWindowResult {
    RateLimited(u64),
    TransportStalled,
    Completed,
    OriginReachedWithoutChallenge,
    Closed,
    SessionExpired(ConfirmedGuestSession),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum LoginProbeRecoveryAction {
    Continue,
    NavigateToLoginInPlace { notice: &'static str },
    ReloadInPlace { notice: &'static str },
    Fail(&'static str),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum UnchallengedVerifyOriginDecision {
    /// JSON `/session/csrf.json` probe succeeded (200..300 JSON, non-challenge) -> treat connection as restored & complete.
    CompleteAsHealthyApi,
    /// JSON `/session/csrf.json` hit CF challenge (403/429/503 challenge) and `/challenge` was not yet attempted -> escalate once to `/challenge`.
    EscalateToChallengeRoute,
    /// `/challenge` was already attempted (or probe failed without challenge) -> report honest unchallenged origin.
    ReportOriginWithoutChallenge,
}

pub(crate) fn decide_unchallenged_verify_origin_action(
    probe_status: u16,
    probe_challenged: bool,
    probe_has_json_csrf: bool,
    challenge_route_attempted: bool,
) -> UnchallengedVerifyOriginDecision {
    if !probe_challenged && (200..300).contains(&probe_status) && probe_has_json_csrf {
        UnchallengedVerifyOriginDecision::CompleteAsHealthyApi
    } else if probe_challenged && !challenge_route_attempted {
        UnchallengedVerifyOriginDecision::EscalateToChallengeRoute
    } else {
        UnchallengedVerifyOriginDecision::ReportOriginWithoutChallenge
    }
}

/// P1-3: the challenged request worth re-probing after a verify window completes: a same-origin
/// forum JSON GET (e.g. `/latest.json`, `/t/1/posts.json`). Session/auth endpoints are excluded.
pub(crate) fn is_reprobeable_challenge_url(method: &str, url: &str) -> bool {
    if !method.eq_ignore_ascii_case("GET") {
        return false;
    }
    let Some(rest) = url
        .strip_prefix("https://linux.do/")
        .or_else(|| url.strip_prefix("https://www.linux.do/"))
    else {
        return false;
    };
    let path = rest.split(['?', '#']).next().unwrap_or_default();
    if path.is_empty() || path.starts_with("session/") || path.starts_with("user-api-key/") {
        return false;
    }
    path.ends_with(".json")
        || path.starts_with("chat/api/")
        || path == "tags/filter/search"
        || path.starts_with("tags/filter/search/")
        || path.starts_with("discourse-ai/summarization/")
        || path.starts_with("u/search/")
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum ChallengedPathReprobeDecision {
    /// The originally blocked URL answers normally (or the probe was inconclusive): complete as today.
    Complete,
    /// `/session/csrf.json` passed on an unchallenged HTML page, the blocked URL hit a non-429 hard
    /// challenge (e.g. 403/503), and `/challenge` has not been attempted yet -> escalate once to
    /// `https://linux.do/challenge` so the user can solve Turnstile on the first try.
    EscalateToChallengeRoute,
    /// The blocked URL is 429 (rate-rule challenge) or still challenged after `/challenge` was
    /// already attempted: another verification cannot clear it. Cool down instead of looping.
    PathScopedRateLimit,
    /// Reprobe reached Discourse origin cleanly (not a CF challenge), but Discourse rejected the
    /// session (`401` or non-challenge `403 not_logged_in`/`invalid_access`). Route into
    /// guest-session confirmation/rescue instead of pretending verification restored a broken screen.
    AuthDenied,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum ReprobeChallengedPathOutcome {
    Complete,
    EscalateToChallengeRoute { status: u16 },
    RateLimited(u64),
    AuthDenied { status: u16 },
}

#[cfg(test)]
pub(crate) fn decide_challenged_path_reprobe(
    probe_status: u16,
    probe_challenged: bool,
    challenge_route_attempted: bool,
) -> ChallengedPathReprobeDecision {
    decide_challenged_path_reprobe_with_auth(
        probe_status,
        probe_challenged,
        probe_status == 401,
        challenge_route_attempted,
    )
}

pub(crate) fn decide_challenged_path_reprobe_with_auth(
    probe_status: u16,
    probe_challenged: bool,
    probe_unauthenticated: bool,
    challenge_route_attempted: bool,
) -> ChallengedPathReprobeDecision {
    use crate::domains::verify_routing::{BlockedPathReprobeDecision, VerifySessionStateMachine};
    match VerifySessionStateMachine::decide_challenged_path_reprobe_with_auth(
        probe_status,
        probe_challenged,
        probe_unauthenticated,
        challenge_route_attempted,
    ) {
        BlockedPathReprobeDecision::Complete => ChallengedPathReprobeDecision::Complete,
        BlockedPathReprobeDecision::EscalateToChallengeRoute => {
            ChallengedPathReprobeDecision::EscalateToChallengeRoute
        }
        BlockedPathReprobeDecision::PathScopedRateLimit => {
            ChallengedPathReprobeDecision::PathScopedRateLimit
        }
        BlockedPathReprobeDecision::AuthDenied => ChallengedPathReprobeDecision::AuthDenied,
    }
}


#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct VerifyPollStepEvaluation {
    pub connection_result: Option<bool>,
    pub saw_challenge: bool,
    pub challenge_active: bool,
    pub observation: &'static str,
}
#[derive(Debug, Clone)]
pub struct AttachmentSessionSnapshot {
    pub cookie_header: String,
    pub user_agent: String,
    pub is_logged_in: bool,
    pub bootstrap_challenged: bool,
    pub origin_ready: bool,
}

#[derive(Debug, Clone)]
pub struct WebViewAttachmentFetchResult {
    pub status: u16,
    pub content_type: String,
    pub content_disposition: String,
    pub final_url: String,
    pub cf_mitigated: String,
    pub bytes: Vec<u8>,
    pub fallback_to_http: bool,
    pub fallback_reason: String,
}

/// Aligns with Android `SilentVerifyPolicy.shouldAllowProactivePrewarm`:
/// Unauthenticated guest/Welcome sessions must never auto-escalate background cold-start or
/// near-expiry prewarms into interactive security modals.
#[cfg(test)]
pub(crate) fn should_allow_proactive_prewarm(has_authenticated_user: bool) -> bool {
    has_authenticated_user
}

#[cfg(test)]
pub(crate) fn resolve_proactive_cf_presentation(
    reason: &str,
    has_authenticated_user: bool,
    main_window_visible: bool,
    composer_open: bool,
) -> VerifyPresentation {
    if matches!(reason, "cold_start" | "near_expiry") && !should_allow_proactive_prewarm(has_authenticated_user) {
        return VerifyPresentation::Silent;
    }
    if main_window_visible && !composer_open {
        VerifyPresentation::Proactive
    } else {
        VerifyPresentation::Silent
    }
}


impl BridgeEngine {
    pub async fn switch_site_window_to_force_direct(
        &self,
        app: &CoreHostHandle,
    ) -> crate::ech_desktop::EchDesktopSnapshot {
        self.switch_site_window_network_mode(app, "ech_force_direct").await
    }

    pub(super) async fn persist_state_snapshot_async(snap: Option<PersistedState>) {
        if let Some(snapshot_state) = snap {
            if !crate::legacy::is_host_managed_encrypted_storage() {
                let _ = tokio::task::spawn_blocking(move || save_state(&snapshot_state)).await;
            }
        }
    }

    pub async fn switch_site_window_network_mode(
        &self,
        app: &CoreHostHandle,
        target_mode_raw: &str,
    ) -> crate::ech_desktop::EchDesktopSnapshot {
        let target_mode = crate::net::ech_routing::parse_ech_routing_mode(target_mode_raw);
        let state_to_save = {
            let mut st = self.state.lock().unwrap();
            if st.preferences.ech_routing_mode != target_mode {
                st.preferences.ech_routing_mode = target_mode.to_string();
                st.preferences.ech_default_direct_v71_migrated = true;
                st.preferences.ech_proxy_first_v126_migrated = true;
                (!crate::legacy::is_host_managed_encrypted_storage()).then(|| st.clone())
            } else {
                None
            }
        };
        Self::persist_state_snapshot_async(state_to_save).await;
        self.on_ech_mode_switched(app).await;
        self.site_window_force_direct_reload.fetch_add(1, Ordering::AcqRel);
        self.verify_event_notify.notify_one();
        let snap = crate::ech_desktop::current_snapshot();
        if target_mode == "ech_force_direct" && snap.vpn_yielded {
            let _ = app.emit(
                "lindo://auth-notice",
                "当前全局 TUN 拦截了物理直连，请将代理临时切为全局模式（Global）后重试。",
            );
        }
        snap
    }

    pub fn notify_verify_event(&self) {
        self.verify_event_notify.notify_one();
    }


    pub(super) fn current_is_dark(&self) -> bool {
        self.state
            .lock()
            .map(|st| st.preferences.appearance != "light")
            .unwrap_or(true)
    }

    pub(super) fn next_nav_nonce(&self) -> String {
        format!(
            "nav_{}_{}",
            now_epoch_ms(),
            self.nav_nonce_seq.fetch_add(1, Ordering::Relaxed)
        )
    }

    pub(super) async fn stamp_leaving_nonce(&self, nonce: &str) {
        let js = format!(
            "(() => {{ try {{ window.__lindoLeavingNonce = {}; }} catch (_) {{}} return true; }})()",
            json!(nonce)
        );
        let _ = native_call("evaluate", json!({ "isolated": true, "script": js }), 3).await;
    }

    // Login and Connect can leave the forum origin. The normal verification flow uses a forum read.
    pub(super) async fn park_hidden_bridge_frame() {
        #[cfg(any(
            target_os = "macos",
            target_os = "windows",
            target_os = "ios",
            target_os = "android",
            target_env = "ohos"
        ))]
        {
            let _ = native_call("parkHiddenFrame", json!({}), 3).await;
        }
    }

    pub(super) fn extract_forum_cookie_value(store: &Value, cookie_name: &str) -> String {
        store
            .get("cookies")
            .and_then(Value::as_array)
            .and_then(|arr| {
                arr.iter()
                    .filter(|item| {
                        Self::is_forum_root_cookie_domain(item)
                            && item.get("name").and_then(Value::as_str) == Some(cookie_name)
                            && item
                                .get("value")
                                .and_then(Value::as_str)
                                .is_some_and(|v| !v.trim().is_empty())
                    })
                    .max_by_key(|item| item.get("hostOnly").and_then(Value::as_bool).unwrap_or(false))
                    .and_then(|item| item.get("value").and_then(Value::as_str))
                    .map(|v| v.trim().to_string())
            })
            .unwrap_or_default()
    }

    pub(super) fn schedule_desktop_post_login_settle(
        &self,
        app: &CoreHostHandle,
        expected_gen: u64,
        baseline_rt: String,
        initially_finished: bool,
    ) {
        let seq = self
            .post_login_settle_seq
            .fetch_add(1, Ordering::AcqRel)
            .wrapping_add(1);
        if app.bridge_engine().is_none() {
            return;
        }
        let app_clone = app.clone();
        spawn_async(async move {
            if let Some(eng) = app_clone.bridge_engine() {
                eng.run_post_login_settle_loop(
                    &app_clone,
                    expected_gen,
                    seq,
                    baseline_rt,
                    initially_finished,
                    Duration::from_millis(750),
                )
                .await;
            }
        });
    }

    /// Keeps the hidden post-login Discourse document live & un-throttled until Discourse's
    /// post-boot initializers (`initializers/fingerprint` -> `_rt` rotation, `/srv/pv`) settle
    /// according to the single-track `SessionAuthStateMachine::evaluate_post_login_settle_tick`
    /// policy (aligned 1:1 with Android `MainActivity.parkAuthenticatedLoginWebViewForSettle`
    /// and HarmonyOS `WebModalOverlay.beginPostLoginSettle`), and ONLY THEN neutralizes the
    /// DOM and parks the hidden bridge frame to reclaim RAM/CPU.
    pub(super) async fn run_post_login_settle_loop(
        &self,
        app: &CoreHostHandle,
        expected_gen: u64,
        seq: u64,
        mut baseline_rt: String,
        initially_finished: bool,
        poll_interval: Duration,
    ) -> Option<&'static str> {
        let parked_at = Instant::now();
        let mut page_finished_at: Option<Instant> = initially_finished.then_some(parked_at);
        let mut rt_rotated = false;

        let is_session_matching = || -> bool {
            if self.post_login_settle_seq.load(Ordering::Acquire) != seq
                || self.session_generation.load(Ordering::Acquire) != expected_gen
            {
                return false;
            }
            let user_ok = {
                let st = self.state.lock().unwrap();
                st.current_user.is_some() && !st.account_change_pending
            };
            if !user_ok {
                return false;
            }
            let rt = self.inner.lock().unwrap();
            !rt.verifying
                && !rt.login_window_open
                && !rt.bridge_evicted_idle
        };

        loop {
            if !poll_interval.is_zero() {
                tokio::time::sleep(poll_interval).await;
            }
            let still_matching = is_session_matching();
            if still_matching {
                if page_finished_at.is_none() {
                    if let Ok(st) = native_call("status", json!({}), 3).await {
                        if st["loading"] != true && st["documentPending"] != true {
                            page_finished_at = Some(Instant::now());
                        }
                    }
                }
                if let Ok(store) = native_call("cookies", json!({}), 4).await {
                    let live_rt = Self::extract_forum_cookie_value(&store, "_rt");
                    if !live_rt.is_empty() && live_rt != baseline_rt {
                        rt_rotated = true;
                        baseline_rt = live_rt;
                    }
                }
            }

            let parked_elapsed_ms = parked_at.elapsed().as_millis().min(i64::MAX as u128) as i64;
            let finished_elapsed_ms = page_finished_at
                .map(|at| at.elapsed().as_millis().min(i64::MAX as u128) as i64);
            match crate::domains::session_auth::SessionAuthStateMachine::evaluate_post_login_settle_tick(
                parked_elapsed_ms,
                finished_elapsed_ms,
                rt_rotated,
                still_matching && is_session_matching(),
            ) {
                crate::domains::session_auth::PostLoginSettleDecision::Continue => {
                    if poll_interval.is_zero() {
                        tokio::task::yield_now().await;
                    }
                }
                crate::domains::session_auth::PostLoginSettleDecision::AbortSessionChanged => {
                    emit_diag(
                        app,
                        "INFO",
                        "AUTH",
                        "PostLoginSettle",
                        "登录后静置已礼让新会话或验证流程",
                        Some(&format!(
                            "rtRotated={rt_rotated} pageFinished={} parkedMs={parked_elapsed_ms}",
                            page_finished_at.is_some()
                        )),
                    );
                    return None;
                }
                crate::domains::session_auth::PostLoginSettleDecision::Complete(reason) => {
                    if !is_session_matching() {
                        return None;
                    }
                    if let Ok((_, snapshot)) = self
                        .sync_cookies_from_webkit_verified_with_snapshot(false, true)
                        .await
                    {
                        let live_rt = Self::extract_forum_cookie_value(&snapshot, "_rt");
                        if !live_rt.is_empty() && live_rt != baseline_rt {
                            rt_rotated = true;
                        }
                        if is_session_matching() {
                            let digests = reply_cookie_digests(&snapshot);
                            let mut rt = self.inner.lock().unwrap();
                            if let Some(ref mut win) = rt.last_user_window {
                                if win.generation == expected_gen {
                                    win.cookies = digests;
                                }
                            }
                        }
                    }
                    // Only neutralize & park when no exclusive nav/verify grabbed `nav_lock.write()`.
                    if let Ok(_nav_read) = self.nav_lock.try_read() {
                        if is_session_matching() {
                            let settle_finalize_js = format!(
                                r#"(() => {{
                                    const mbConfig = ({extract_mb});
                                    if (location.origin === 'https://linux.do') {{
                                        {neutralize}
                                    }}
                                    return {{ ok: true, mbConfig }};
                                }})()"#,
                                extract_mb = super::message_bus::EXTRACT_MESSAGE_BUS_CONFIG_JS,
                                neutralize = NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS,
                            );
                            if let Ok(fin) =
                                native_call("evaluate", json!({ "script": settle_finalize_js }), 4)
                                    .await
                            {
                                if let Some(mb_cfg) = fin.get("mbConfig").filter(|v| !v.is_null()) {
                                    self.apply_dom_message_bus_config(mb_cfg);
                                }
                            }
                            if is_session_matching() {
                                Self::park_hidden_bridge_frame().await;
                            }
                        }
                    }
                    emit_diag(
                        app,
                        "INFO",
                        "AUTH",
                        "PostLoginSettle",
                        "登录后静置收敛完成，已回收隐藏页并同步最新会话指纹",
                        Some(&format!(
                            "reason={reason} rtRotated={rt_rotated} pageFinished={} parkedMs={parked_elapsed_ms}",
                            page_finished_at.is_some()
                        )),
                    );
                    return Some(reason);
                }
            }
        }
    }

    pub(super) async fn restore_about_origin_context(&self) -> OriginRecovery {
        self.restore_about_origin_context_after_verify(false).await
    }

    pub(super) async fn restore_about_origin_context_after_verify(
        &self,
        preserve_verified_origin_on_block: bool,
    ) -> OriginRecovery {
        // Fast path: if the bridge WebView is ALREADY committed on a clean non-challenged `https://linux.do`
        // document (excluding protected auth/challenge paths that cannot be neutralized), reuse it in-place
        // (<5ms) without navigating to `/about`!
        // Note: when `preserve_verified_origin_on_block == false` (close-time clearance salvage / failed verify
        // recovery), a synthetic local `/__lindo_bridge__` document MUST NOT satisfy `already_clean_origin`
        // because we need a real network load of `/about` to confirm Cloudflare clearance passes.
        let allow_synthetic_bridge_doc = preserve_verified_origin_on_block;
        let already_clean_origin = native_call(
            "evaluate",
            json!({
                "isolated": true,
                "script": format!(r#"(() => {{
                    if (location.origin !== 'https://linux.do' || document.readyState === 'loading') return false;
                    if (/^\/(?:challenge|login|session\/otp)(?:\/|$)/i.test(location.pathname || '')) return false;
                    if (!{allow_syn} && location.pathname === '/__lindo_bridge__') return false;
                    const page = ({FORUM_DOCUMENT})(document);
                    return !page.challenge && !!(page.forum || page.csrf || document.querySelector({ready_sel}));
                }})()"#,
                allow_syn = allow_synthetic_bridge_doc,
                ready_sel = if allow_synthetic_bridge_doc {
                    "'header.d-header, meta[name=\"lindo-bridge-document\"]'"
                } else {
                    "'header.d-header'"
                })
            }),
            3,
        )
        .await
        .ok()
        .and_then(|v| v.as_bool())
        .unwrap_or(false);

        let fallback_csrf = self.matching_verified_csrf().unwrap_or_default();
        let csrf_owner = self.current_csrf_owner();
        if already_clean_origin {
            let sync_js = format!(
                "(() => {{ const domTok = document.querySelector('meta[name=\"csrf-token\"]')?.content || ''; const fb = {fb_json}; const tok = domTok || fb || window.__lindoCsrf || null; if (tok) {{ window.__lindoCsrfOwner = {owner_json}; window.__lindoCsrf = tok; window.__lindoIgnoreDomCsrf = false; }} window.__lindoCsrfCooldownUntil = 0; window.__lindoCsrfPromise = null; {neutralize} return true; }})()",
                fb_json = json!(fallback_csrf),
                owner_json = json!(csrf_owner),
                neutralize = NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS,
            );
            let _ = native_call("evaluate", json!({ "script": sync_js }), 3).await;
            Self::park_hidden_bridge_frame().await;
            let mut rt = self.inner.lock().unwrap();
            rt.origin_ready = true;
            rt.bootstrap_challenged = false;
            return OriginRecovery::Ready;
        }

        // 0-RTT post-verify fast path: after `/challenge` reached origin 404 and fresh clearance
        // has ALREADY been verified & persisted (`preserve_verified_origin_on_block == true`), the
        // hidden WebView is already committed on real `https://linux.do` origin (non-challenged).
        // Neutralize the hidden 404 document in-place and rename pathname to `/__lindo_bridge__`
        // via same-origin `history.replaceState`, eliminating a 2–3s synchronous `/about` reload
        // while `verify_lock` + `nav_lock` are held. Close-time salvage (`false`) still runs `/about`.
        if preserve_verified_origin_on_block {
            let settled_non_challenge_origin = native_call(
                "evaluate",
                json!({
                    "isolated": true,
                    "script": format!(
                        "(() => {{ if (location.origin !== 'https://linux.do' || !document.documentElement) return false; if (/^\\/(?:login|session\\/otp)(?:\\/|$)/i.test(location.pathname || '')) return false; const page = ({FORUM_DOCUMENT})(document); return !page.challenge; }})()"
                    )
                }),
                3,
            )
            .await
            .ok()
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
            if settled_non_challenge_origin {
                let preserve_js = format!(
                    "(() => {{ try {{ window.stop(); }} catch (_) {{}} {quiet_bus} try {{ history.replaceState(null, '', '/__lindo_bridge__'); }} catch (_) {{}} try {{ if (document && document.documentElement) {{ document.documentElement.innerHTML = '<head><meta name=\"lindo-bridge-document\" content=\"1\"><style id=\"__lindo_bridge_quiet\">*{{animation:none!important;transition:none!important;}}</style><title>LinDo Bridge</title></head><body></body>'; }} }} catch (_) {{}} const fb = {fb_json}; if (fb) {{ window.__lindoCsrfOwner = {owner_json}; window.__lindoCsrf = fb; }} window.__lindoIgnoreDomCsrf = true; window.__lindoCsrfCooldownUntil = 0; window.__lindoCsrfPromise = null; return true; }})()",
                    fb_json = json!(fallback_csrf),
                    owner_json = json!(csrf_owner),
                    quiet_bus = QUIET_DISCOURSE_MESSAGE_BUS_JS,
                );
                let _ = native_call("evaluate", json!({ "script": preserve_js }), 3).await;
                Self::park_hidden_bridge_frame().await;
                let mut rt = self.inner.lock().unwrap();
                rt.origin_ready = true;
                rt.bootstrap_challenged = false;
                return OriginRecovery::Ready;
            }
        }

        let nonce = self.next_nav_nonce();
        self.stamp_leaving_nonce(&nonce).await;
        // Always keep `backgroundBootstrap: true` so Windows WebView2 keeps `HIDDEN_BOOTSTRAP_ONLY`
        // enabled and never downloads/compiles the 35 MB Ember SPA inside the hidden bridge.
        // Pass a dedicated `allowSyntheticBootstrap` flag for mobile hosts (Android/HarmonyOS):
        // true allows the 0-RTT synthetic `/__lindo_bridge__` document after verified pass;
        // false forces a real network `/about` fetch during close-time salvage so Cloudflare clearance
        // is genuinely confirmed over the network.
        let _ = native_call(
            "navigate",
            json!({
                "url": "https://linux.do/about",
                "backgroundBootstrap": true,
                "allowSyntheticBootstrap": allow_synthetic_bridge_doc
            }),
            6,
        )
        .await;
        let probe_script = format!(
            r#"(() => {{
                if (location.origin !== 'https://linux.do') return {{ state: 'waiting' }};
                if (window.__lindoLeavingNonce === {nonce_json}) return {{ state: 'waiting' }};
                const onSyntheticBridge = {allow_syn} && location.pathname === '/__lindo_bridge__';
                if (!onSyntheticBridge && location.pathname.indexOf('/about') !== 0) return {{ state: 'waiting' }};
                if (document.readyState === 'loading') return {{ state: 'waiting' }};
                if (({FORUM_DOCUMENT})(document).challenge) return {{ state: 'challenge' }};
                return {{ state: document.querySelector({probe_sel}) ? 'ready' : 'waiting' }};
            }})()"#,
            nonce_json = json!(nonce),
            allow_syn = allow_synthetic_bridge_doc,
            probe_sel = if allow_synthetic_bridge_doc {
                "'meta[name=\"csrf-token\"], #data-preloaded, header.d-header, meta[name=\"lindo-bridge-document\"]'"
            } else {
                "'meta[name=\"csrf-token\"], #data-preloaded, header.d-header'"
            }
        );
        let deadline = Instant::now() + Duration::from_secs(6);
        let mut saw_challenge = false;
        while Instant::now() < deadline {
            let state_str = native_call(
                "evaluate",
                json!({
                    "isolated": true,
                    "script": probe_script
                }),
                4,
            )
            .await
            .ok()
            .and_then(|v| v.get("state")?.as_str().map(|s| s.to_string()));
            match state_str.as_deref() {
                Some("ready") => {
                    let ready_js = format!(
                        "(() => {{ const domTok = document.querySelector('meta[name=\"csrf-token\"]')?.content || ''; const fb = {fb_json}; const tok = domTok || fb || null; if (tok) {{ window.__lindoCsrfOwner = {owner_json}; }} window.__lindoCsrf = tok; window.__lindoIgnoreDomCsrf = !domTok && !tok; window.__lindoCsrfCooldownUntil = 0; window.__lindoCsrfPromise = null; {neutralize} return true; }})()",
                        fb_json = json!(fallback_csrf),
                        owner_json = json!(csrf_owner),
                        neutralize = NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS,
                    );
                    let _ = native_call("evaluate", json!({ "script": ready_js }), 4).await;
                    Self::park_hidden_bridge_frame().await;
                    let mut rt = self.inner.lock().unwrap();
                    rt.origin_ready = true;
                    rt.bootstrap_challenged = false;
                    return OriginRecovery::Ready;
                }
                Some("challenge") => {
                    saw_challenge = true;
                    if preserve_verified_origin_on_block {
                        break;
                    }
                }
                _ => {}
            }
            tokio::time::sleep(Duration::from_millis(65)).await;
        }
        if preserve_verified_origin_on_block {
            // Avoid re-poisoning `bootstrap_challenged = true` if `/about` hits a transient 429 rate-limit
            // challenge immediately after Turnstile already verified/rotated `cf_clearance`!
            let on_linux_do_origin = native_call(
                "evaluate",
                json!({
                    "isolated": true,
                    "script": "(() => location.origin === 'https://linux.do')()"
                }),
                3,
            )
            .await
            .ok()
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
            if on_linux_do_origin {
                let preserve_js = format!(
                    "(() => {{ try {{ window.stop(); }} catch (_) {{}} {quiet_bus} try {{ if (document && document.documentElement) {{ document.documentElement.innerHTML = '<head><meta name=\"lindo-bridge-document\" content=\"1\"><style id=\"__lindo_bridge_quiet\">*{{animation:none!important;transition:none!important;}}</style><title>LinDo Bridge</title></head><body></body>'; }} }} catch (_) {{}} const fb = {fb_json}; if (fb) {{ window.__lindoCsrfOwner = {owner_json}; window.__lindoCsrf = fb; }} window.__lindoIgnoreDomCsrf = true; window.__lindoCsrfCooldownUntil = 0; window.__lindoCsrfPromise = null; return true; }})()",
                    fb_json = json!(fallback_csrf),
                    owner_json = json!(csrf_owner),
                    quiet_bus = QUIET_DISCOURSE_MESSAGE_BUS_JS,
                );
                let _ = native_call("evaluate", json!({ "script": preserve_js }), 3).await;
                Self::park_hidden_bridge_frame().await;
                let mut rt = self.inner.lock().unwrap();
                rt.origin_ready = true;
                rt.bootstrap_challenged = false;
                return OriginRecovery::Ready;
            }
            Self::park_hidden_bridge_frame().await;
            let mut rt = self.inner.lock().unwrap();
            rt.origin_ready = false;
            rt.bootstrap_challenged = false;
            return OriginRecovery::Unavailable;
        }
        let _ = native_call(
            "evaluate",
            json!({ "script": "(() => { window.__lindoCsrf = null; window.__lindoIgnoreDomCsrf = true; return true; })()" }),
            4,
        )
        .await;
        Self::park_hidden_bridge_frame().await;
        let mut rt = self.inner.lock().unwrap();
        rt.origin_ready = false;
        if saw_challenge {
            rt.bootstrap_challenged = true;
            OriginRecovery::Challenged
        } else {
            OriginRecovery::Unavailable
        }
    }


    pub async fn verify_or_login(
        &self,
        app: &CoreHostHandle,
        login: bool,
        is_dark: bool,
        manual: bool,
    ) -> Result<bool, String> {
        self.verify_or_login_with_options(app, login, is_dark, manual, false)
            .await
    }

    pub async fn verify_or_login_with_options(
        &self,
        app: &CoreHostHandle,
        login: bool,
        is_dark: bool,
        manual: bool,
        force_refresh: bool,
    ) -> Result<bool, String> {
        self.verify_or_login_with_url(app, login, is_dark, manual, force_refresh, None)
            .await
    }

    pub async fn verify_or_login_with_url(
        &self,
        app: &CoreHostHandle,
        login: bool,
        is_dark: bool,
        manual: bool,
        force_refresh: bool,
        preferred_url: Option<&str>,
    ) -> Result<bool, String> {
        let armed_reading_sync_force = if manual && !login {
            let engine_armed = self.consume_reading_sync_force_verify();
            let ug_armed =
                crate::unified_net_guard::consume_reading_sync_force_verify_canonical_scopes();
            engine_armed || ug_armed
        } else {
            false
        };
        let effective_force_refresh = manual && !login && (force_refresh || armed_reading_sync_force);
        if !login {
            let wait = self.inner.lock().unwrap().rate_limit_response(Instant::now());
            if let Some(ms) = wait.and_then(|r| r.rate_limited_ms) {
                let _ = app.emit("lindo://auth-notice", format!("请求过于频繁，请在 {} 秒后重试。", ms.div_ceil(1000)));
                return Ok(false);
            }
            if manual {
                // If a headless auto-verify flight is ALREADY running on the persistent WebView,
                // upgrade its presentation to `Manual` in-place (revealing the existing sheet in
                // 0ms without double-navigating) and join its result instead of failing `try_lock`.
                // If `effective_force_refresh` (or an unresolved write challenge) is active, also
                // set `escalate_to_challenge` so a `/` or `/t/...` load upgrades immediately to `/challenge`.
                let upgraded_rx = {
                    let net_sig = self.canonical_route_signature();
                    let mut coord = self.verify_coord.lock().unwrap();
                    coord.clear_user_dismiss();
                    if coord.is_active() {
                        if effective_force_refresh || coord.has_unresolved_write_challenge() {
                            coord.request_active_escalate_to_challenge();
                        }
                        match coord.join_or_start_with_context(
                            VerifyPresentation::Manual,
                            Instant::now(),
                            false,
                            true,
                            &net_sig,
                        ) {
                            VerifyJoin::Follower { rx, .. } => Some(rx),
                            _ => None,
                        }
                    } else {
                        None
                    }
                };
                if let Some(mut rx) = upgraded_rx {
                    self.site_window_force_reveal.store(true, Ordering::Release);
                    self.notify_verify_event();
                    loop {
                        if let Some(out) = *rx.borrow() {
                            return Ok(out.passed);
                        }
                        if rx.changed().await.is_err() {
                            let final_out = *rx.borrow();
                            return Ok(final_out.is_some_and(|o| o.passed));
                        }
                    }
                }
            }
        }
        if login && self.inner.lock().unwrap().login_window_open {
            let _ = native_call(
                "show",
                json!({ "dark": is_dark, "login": true, "forumConnection": false }),
                5,
            )
            .await;
            return Ok(false);
        }
        let window = if login { SiteWindow::Login } else { SiteWindow::Verification };
        self.verify_internal(app, window, is_dark, effective_force_refresh, preferred_url).await
    }

    pub async fn verify_with_otp(
        &self,
        app: &CoreHostHandle,
        otp_token: &str,
        is_dark: bool,
    ) -> Result<bool, String> {
        self.verify_internal(app, SiteWindow::Otp(otp_token), is_dark, false, None)
            .await
    }

    pub(super) async fn verify_internal(
        &self,
        app: &CoreHostHandle,
        window: SiteWindow<'_>,
        is_dark: bool,
        effective_force_refresh: bool,
        preferred_url: Option<&str>,
    ) -> Result<bool, String> {
        let result = self
            .complete_site_window_with_mode(
                app,
                window,
                is_dark,
                effective_force_refresh,
                preferred_url,
                crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive,
                None,
                None,
                None,
                None,
                None,
            )
            .await;
        if matches!(result, Ok(true)) {
            if !matches!(window, SiteWindow::Verification) {
                // The home screen can issue requests as soon as it receives this event.
                self.emit_state_updated(app, false);
            } else {
                let round = self.verify_coord.lock().unwrap().current_round().max(1);
                Self::announce_ready_connection(app, round, true);
            }
        }
        result
    }

    #[cfg(test)]
    pub(super) async fn complete_site_window(
        &self,
        app: &CoreHostHandle,
        window: SiteWindow<'_>,
        is_dark: bool,
        effective_force_refresh: bool,
        preferred_url: Option<&str>,
    ) -> Result<bool, String> {
        self.complete_site_window_with_mode(
            app,
            window,
            is_dark,
            effective_force_refresh,
            preferred_url,
            crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive,
            None,
            None,
            None,
            None,
            None,
        )
        .await
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) async fn complete_site_window_with_mode(
        &self,
        app: &CoreHostHandle,
        window: SiteWindow<'_>,
        is_dark: bool,
        effective_force_refresh: bool,
        preferred_url: Option<&str>,
        window_mode: crate::domains::verify_routing::AutoVerifyWindowMode,
        flight_round: Option<u64>,
        live_presentation: Option<&std::sync::atomic::AtomicU8>,
        escalate_to_challenge: Option<&std::sync::atomic::AtomicBool>,
        escalate_notify: Option<&tokio::sync::Notify>,
        panel_shown_out: Option<&std::sync::atomic::AtomicBool>,
    ) -> Result<bool, String> {
        let _guard = if window_mode
            == crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive
            && !self.inner.lock().unwrap().verify_loop_active
        {
            match self.verify_lock.try_lock() {
                Ok(g) => g,
                Err(_) => self.verify_lock.lock().await,
            }
        } else {
            let Ok(g) = self.verify_lock.try_lock() else {
                return Ok(false);
            };
            g
        };
        let _active_verify_op = self.enter_active_bridge_op();
        let changes_account = !matches!(window, SiteWindow::Verification);
        self.post_login_settle_seq.fetch_add(1, Ordering::AcqRel);
        self.inner.lock().unwrap().pending_post_login_settle = None;
        let _flag = VerifyingFlagGuard::enter(&self.inner, changes_account);
        self.site_window_force_reveal.store(false, Ordering::Release);
        self.cancel_active_message_bus_poll();
        let _account = if changes_account { Some(self.account_lock.write().await) } else { None };
        let _navigation = self.nav_lock.write().await;
        // A pending background sync must see either the old account or the committed new identity.
        let _cookies = if changes_account { Some(self.cookie_lock.lock().await) } else { None };
        let previous = if changes_account { Some(self.begin_account_change().await?) } else { None };
        let pre_verify_cf = if !changes_account {
            let raw = self.state.lock().unwrap().raw_cookies.clone();
            Self::parse_cookie_map(&raw).remove("cf_clearance")
        } else {
            None
        };
        let mut initial_jar_clearances: std::collections::HashSet<String> =
            std::collections::HashSet::new();
        let mut requires_tier2_salvage = !changes_account
            && crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                effective_force_refresh,
                self.verify_coord
                    .lock()
                    .unwrap()
                    .has_unresolved_write_challenge()
                    || self
                        .bg_challenge_tracker
                        .lock()
                        .unwrap()
                        .has_unresolved_write_challenges(),
                false,
            );
        let started = Instant::now();
        self.inner.lock().unwrap().verify_loop_active = true;
        let outcome = self
            .run_verify_loop_with_mode(
                app,
                window,
                is_dark,
                effective_force_refresh,
                preferred_url,
                &mut initial_jar_clearances,
                window_mode,
                live_presentation,
                escalate_to_challenge,
                escalate_notify,
                panel_shown_out,
                &mut requires_tier2_salvage,
            )
            .await;
        // Seal the joinable `ActiveVerifyFlight` IMMEDIATELY when `run_verify_loop_with_mode`
        // finishes (BEFORE the up-to-6s `restore_about_origin_context()` cleanup runs!) so manual
        // `"去验证"` clicks during cleanup NEVER join an already-aborted `SilentOnly` flight.
        self.inner.lock().unwrap().verify_loop_active = false;
        if !changes_account {
            let _ = self
                .verify_coord
                .lock()
                .unwrap()
                .seal_active_flight(flight_round);
        }
        let live_pres_final = live_presentation
            .map(|p| VerifyPresentation::from_u8(p.load(Ordering::Acquire)));
        let was_manual_window = window_mode
            == crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive
            || live_pres_final == Some(VerifyPresentation::Manual);
        let outcome_was_closed = matches!(outcome, Ok(SiteWindowResult::Closed));
        let reason = match &outcome {
            Ok(SiteWindowResult::Completed) => "completed",
            Ok(SiteWindowResult::TransportStalled) => "transport_stalled",
            Ok(SiteWindowResult::RateLimited(_)) => "rate_limited",
            Ok(SiteWindowResult::OriginReachedWithoutChallenge) => "no_challenge",
            Ok(SiteWindowResult::SessionExpired(_)) => "expired",
            Ok(SiteWindowResult::Closed) => "closed",
            Err(_) => "error",
        };
        emit_diag(app, "INFO", "AUTH", "SiteWindow", "站点窗口结束",
            Some(&format!("outcome={reason} accountChange={changes_account} elapsedMs={}", started.elapsed().as_millis())));
        let mut result = match outcome {
            Ok(SiteWindowResult::RateLimited(ms)) => {
                let _ = native_call("hide", json!({}), 5).await;
                self.inner.lock().unwrap().origin_ready = false;
                if !changes_account {
                    self.note_reading_sync_verify_finished_without_pass(Some(app));
                }
                let _ = app.emit(
                    "lindo://auth-notice",
                    format!("站点限制了请求频率，请在 {} 秒后重试。", ms.div_ceil(1000)),
                );
                return Ok(false);
            }
            Ok(SiteWindowResult::TransportStalled) => {
                // Avoid another /about navigation on a known-broken path. Keep the
                // challenge pending for an explicit retry after the network recovers.
                let _ = native_call("hide", json!({}), 5).await;
                {
                    let mut rt = self.inner.lock().unwrap();
                    rt.origin_ready = false;
                    rt.bootstrap_challenged = true;
                    rt.cf_attention_notified = true;
                    rt.pause_background(Instant::now() + Duration::from_secs(30));
                }
                if !changes_account {
                    self.note_reading_sync_verify_finished_without_pass(Some(app));
                }
                let _ = app.emit("lindo://cf-attention-needed", true);
                let _ = app.emit("lindo://auth-notice", "验证连接超时，请稍后重试");
                return Ok(false);
            }
            Ok(SiteWindowResult::OriginReachedWithoutChallenge) => {
                // Neutralize the hidden Discourse SPA before parking so Windows/macOS renderers don't
                // stay resident at 800MB+ running background MessageBus after an unchallenged load.
                let _ = native_call(
                    "evaluate",
                    json!({ "script": format!("(() => {{ if (location.origin === 'https://linux.do') {{ {NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS} }} return true; }})()") }),
                    3,
                )
                .await;
                let _ = native_call("hide", json!({}), 5).await;
                self.reset_challenge_429_state();
                self.clear_reading_sync_challenge_state(Some(app));
                {
                    let mut rt = self.inner.lock().unwrap();
                    rt.cf_attention_notified = false;
                    rt.bootstrap_challenged = false;
                    rt.origin_ready = false;
                    rt.last_challenge_url = None;
                }
                let _ = app.emit("lindo://cf-attention-needed", false);
                if was_manual_window {
                    let _ = app.emit("lindo://cf-origin-without-challenge", ());
                }
                emit_diag(app, "INFO", "AUTH", "SiteWindow", "已到达站点，本轮没有可完成的挑战", None);
                return Ok(false);
            }
            Ok(SiteWindowResult::SessionExpired(guest)) => {
                let _ = native_call("hide", json!({}), 5).await;
                drop(_cookies);
                drop(_navigation);
                drop(_account);
                self.expire_confirmed_session(app, guest).await;
                return Ok(false);
            }
            result => result.map(|outcome| matches!(outcome, SiteWindowResult::Completed)),
        };
        if !matches!(result, Ok(true)) {
            let _ = native_call("hide", json!({}), 5).await;
            if let Some(cookies) = previous {
                if let Err(error) = self.restore_login_account(&cookies).await {
                    emit_diag(app, "ERROR", "AUTH", "AccountRestore", "原账号会话恢复失败", None);
                    result = Err(format!("无法恢复原账号会话，请重新选择账号。{error}"));
                }
                let _ = app.emit("lindo://state-updated", ());
            } else {
                // Fast close-time salvage: if the user manually closed `/challenge` after Cloudflare
                // had ALREADY minted a fresh `cf_clearance`, confirm via a same-origin `/session/csrf.json`
                // probe (plus Tier-2 `/challenge` non-challenge 404 confirmation whenever `requires_tier2_salvage`
                // is active so a half-baked Tier-1 cookie NEVER falsely reports write verification complete!).
                let mut fast_salvage_origin_ready = false;
                let mut salvaged_live_fresh_cf: Option<String> = None;
                let mut tier2_salvage_confirmed = !requires_tier2_salvage;
                let mut tier2_salvage_rejected = false;
                if outcome_was_closed {
                    let live_fresh_cf = native_call("cookies", json!({ "checkClearance": true }), 3)
                        .await
                        .ok()
                        .and_then(|val| {
                            val.get("cookies")?.as_array().and_then(|arr| {
                                arr.iter()
                                    .rev()
                                    .filter(|item| {
                                        item.get("name").and_then(|n| n.as_str()) == Some("cf_clearance")
                                            && Self::is_forum_clearance(item)
                                    })
                                    .filter_map(|item| item.get("value")?.as_str().map(str::trim))
                                    .find(|cf| {
                                        !cf.is_empty()
                                            && pre_verify_cf.as_deref() != Some(*cf)
                                            && !initial_jar_clearances.contains(*cf)
                                            && !self.cf_authority.lock().unwrap().is_challenged(cf)
                                    })
                                    .map(str::to_string)
                            })
                        });
                    if let Some(fresh_cf) = live_fresh_cf {
                        let csrf_owner = self.current_csrf_owner();
                        let salvage_probe_js = Self::build_clearance_origin_probe_js(
                            &csrf_owner,
                            requires_tier2_salvage,
                            3_200,
                        );
                        if let Ok(probe_val) =
                            native_call("evaluate", json!({ "script": salvage_probe_js }), 5).await
                        {
                            let (on_origin, probe_ok, probe_status, probe_challenged) =
                                Self::interpret_clearance_origin_probe(
                                    &probe_val,
                                    requires_tier2_salvage,
                                );
                            if on_origin && probe_ok {
                                fast_salvage_origin_ready = true;
                                tier2_salvage_confirmed = true;
                                salvaged_live_fresh_cf = Some(fresh_cf);
                                let _ = self.restore_about_origin_context_after_verify(true).await;
                            } else if on_origin
                                && (probe_challenged || matches!(probe_status, 403 | 429 | 503))
                            {
                                // Cloudflare explicitly rejected this intermediate / Tier-1-only
                                // `cf_clearance` on Tier-2 `/challenge` (or `/session/csrf.json`).
                                // Mark it challenged immediately so Tier-1 `/about` recovery NEVER
                                // whitewashes it as `verifiedClearance: true` and the next verify
                                // window purges it up front.
                                self.cf_authority
                                    .lock()
                                    .unwrap()
                                    .note_challenged(Some(&fresh_cf));
                                tier2_salvage_rejected = true;
                            }
                        }
                    }
                }
                let recovery = if fast_salvage_origin_ready {
                    OriginRecovery::Ready
                } else {
                    self.restore_about_origin_context().await
                };
                if recovery == OriginRecovery::Challenged {
                    self.inner.lock().unwrap().cf_attention_notified = true;
                    let _ = app.emit("lindo://cf-attention-needed", true);
                } else if outcome_was_closed && recovery == OriginRecovery::Ready {
                    // When Tier-2 confirmation is required (e.g. unresolved `POST /posts.json` write
                    // challenge or `/challenge` route) and was NOT yet confirmed before `/about`
                    // settled, never accept Tier-1 `/about` `OriginRecovery::Ready` alone: probe any
                    // unchallenged fresh cookie that flushed late during `/about` recovery (even if an
                    // earlier intermediate cookie was already rejected and blacklisted in `cf_authority`),
                    // and block salvage if Tier-2 is still not confirmed.
                    if requires_tier2_salvage && !tier2_salvage_confirmed {
                        let late_fresh_cf =
                            native_call("cookies", json!({ "checkClearance": true }), 3)
                                .await
                                .ok()
                                .and_then(|val| {
                                    val.get("cookies")?.as_array().and_then(|arr| {
                                        arr.iter()
                                            .rev()
                                            .filter(|item| {
                                                item.get("name").and_then(|n| n.as_str())
                                                    == Some("cf_clearance")
                                                    && Self::is_forum_clearance(item)
                                            })
                                            .filter_map(|item| {
                                                item.get("value")?.as_str().map(str::trim)
                                            })
                                            .find(|cf| {
                                                !cf.is_empty()
                                                    && pre_verify_cf.as_deref() != Some(*cf)
                                                    && !initial_jar_clearances.contains(*cf)
                                                    && !self
                                                        .cf_authority
                                                        .lock()
                                                        .unwrap()
                                                        .is_challenged(cf)
                                            })
                                            .map(str::to_string)
                                    })
                                });
                        if let Some(fresh_cf) = late_fresh_cf {
                            let csrf_owner = self.current_csrf_owner();
                            let late_probe_js =
                                Self::build_clearance_origin_probe_js(&csrf_owner, true, 3_200);
                            if let Ok(probe_val) =
                                native_call("evaluate", json!({ "script": late_probe_js }), 5).await
                            {
                                let (on_origin, probe_ok, probe_status, probe_challenged) =
                                    Self::interpret_clearance_origin_probe(&probe_val, true);
                                if on_origin && probe_ok {
                                    tier2_salvage_confirmed = true;
                                    tier2_salvage_rejected = false;
                                    salvaged_live_fresh_cf = Some(fresh_cf);
                                } else if on_origin
                                    && (probe_challenged || matches!(probe_status, 403 | 429 | 503))
                                {
                                    self.cf_authority
                                        .lock()
                                        .unwrap()
                                        .note_challenged(Some(&fresh_cf));
                                    tier2_salvage_rejected = true;
                                }
                            }
                        }
                    }
                    if tier2_salvage_rejected || (requires_tier2_salvage && !tier2_salvage_confirmed) {
                        let has_unresolved_write_now = self
                            .verify_coord
                            .lock()
                            .unwrap()
                            .has_unresolved_write_challenge()
                            || self
                                .bg_challenge_tracker
                                .lock()
                                .unwrap()
                                .has_unresolved_write_challenges();
                        if tier2_salvage_rejected || has_unresolved_write_now {
                            self.inner.lock().unwrap().cf_attention_notified = true;
                            let _ = app.emit("lindo://cf-attention-needed", true);
                        }
                        if tier2_salvage_rejected {
                            emit_diag(
                                app,
                                "WARN",
                                "AUTH",
                                "SiteWindow",
                                "关窗后检测到新 cf_clearance 未通过二阶验证，已拒绝误标通过并保留待验证状态",
                                None,
                            );
                        }
                    } else {
                    // Defense-in-depth: if the user manually closed the sheet after Turnstile had already
                    // minted a fresh unchallenged `cf_clearance` in WebKit (and `/session/csrf.json` or `/about`
                    // confirmed clean origin access), commit via `cf_authority.commit_verified_clearance`
                    // (advancing `verify_pass_epoch` + 30s rotation protection) and emit ONE authoritative
                    // `verifiedClearance: true` persistence payload.
                    let salvage_snap = self.capture_session_sync_snapshot();
                    if let Ok((_, snapshot)) = self
                        .sync_cookies_from_webkit_with_emit_and_snap(
                            false,
                            true,
                            salvaged_live_fresh_cf.as_deref(),
                            false,
                            false,
                            Some(salvage_snap.clone()),
                        )
                        .await
                    {
                        let post_verify_cf = {
                            let raw = self.state.lock().unwrap().raw_cookies.clone();
                            Self::parse_cookie_map(&raw).remove("cf_clearance")
                        };
                        let post_cf_blocked = post_verify_cf.as_deref().is_some_and(|cf| {
                            initial_jar_clearances.contains(cf)
                                || self.cf_authority.lock().unwrap().is_challenged(cf)
                        });
                        if Self::should_salvage_closed_verification_clearance(
                            outcome_was_closed,
                            true,
                            pre_verify_cf.as_deref(),
                            post_verify_cf.as_deref(),
                            post_cf_blocked,
                        ) {
                            let confirmed_cf = post_verify_cf.clone().unwrap_or_default();
                            let now_ms = now_epoch_ms();
                            let mut persist_state_snap: Option<PersistedState> = None;
                            let mut persist_cookie_event: Option<Value> = None;
                            {
                                let mut st = self.state.lock().unwrap();
                                if self.matches_session_sync_snapshot(&st, &salvage_snap) {
                                    let effective_ts = {
                                        let mut auth = self.cf_authority.lock().unwrap();
                                        auth.commit_verified_clearance(&confirmed_cf, now_ms);
                                        auth.updated_at_ms
                                    };
                                    st.cf_clearance_updated_at_ms =
                                        if effective_ts > 0 { effective_ts } else { now_ms };
                                    if crate::legacy::is_host_managed_encrypted_storage() {
                                        let cmap = Self::parse_cookie_map(&st.raw_cookies);
                                        persist_cookie_event = Some(json!({
                                            "rawCookies": st.raw_cookies,
                                            "hasT": cmap.get("_t").is_some_and(|v| !v.trim().is_empty()) && st.current_user.is_some(),
                                            "hasCfClearance": cmap.get("cf_clearance").is_some_and(|v| !v.trim().is_empty()),
                                            "verifiedClearance": true,
                                            "verifiedWithoutRotation": false,
                                            "cfClearanceUpdatedAtMs": st.cf_clearance_updated_at_ms,
                                            "sessionGeneration": salvage_snap.host_gen.unwrap_or(salvage_snap.rust_gen),
                                            "rustSessionGeneration": salvage_snap.rust_gen,
                                            "username": st.current_user.as_ref().map(|u| u.username.clone()),
                                            "isLoggedIn": st.current_user.is_some(),
                                        }));
                                    } else {
                                        persist_state_snap = Some(st.clone());
                                    }
                                }
                            }
                            Self::persist_state_snapshot_async(persist_state_snap).await;
                            if let Some(payload) = persist_cookie_event {
                                let still_matches = {
                                    let st = self.state.lock().unwrap();
                                    self.matches_session_sync_snapshot(&st, &salvage_snap)
                                };
                                if still_matches {
                                    let _ = app.emit("lindo://persist-session-cookies", payload);
                                }
                            }
                            let window_id = uuid::Uuid::new_v4().to_string();
                            let _ = native_call(
                                "evaluate",
                                json!({
                                    "script": format!(
                                        "(() => {{ try {{ sessionStorage.setItem('__lindoUserWindow', {}); }} catch (_) {{}} return true; }})()",
                                        json!(window_id)
                                    )
                                }),
                                3,
                            )
                            .await;
                            let cookies = reply_cookie_digests(&snapshot);
                            self.apply_verified_site_window_cooldown_reset(false, true);
                            self.clear_reading_sync_challenge_state(Some(app));
                            {
                                let mut rt = self.inner.lock().unwrap();
                                rt.origin_ready = true;
                                rt.bootstrap_challenged = false;
                                rt.cf_attention_notified = false;
                                rt.bg_challenge_until = None;
                                rt.last_challenge_url = None;
                                rt.last_user_window = Some(ReplySessionSnapshot {
                                    window: window_id,
                                    generation: self.session_generation.load(Ordering::Acquire),
                                    cookies,
                                });
                            }
                            let _ = app.emit("lindo://cf-attention-needed", false);
                            emit_diag(
                                app,
                                "INFO",
                                "AUTH",
                                "SiteWindow",
                                "关窗后检测到新签发 cf_clearance 且站点已放行，已回写并完成验证",
                                None,
                            );
                            result = Ok(true);
                        }
                    }
                    }
                }
                if !matches!(result, Ok(true)) {
                    self.note_reading_sync_verify_finished_without_pass(Some(app));
                    if outcome_was_closed
                        && window_mode
                            == crate::domains::verify_routing::AutoVerifyWindowMode::HeadlessPopOnDemand
                    {
                        let net_sig = self.canonical_route_signature();
                        self.verify_coord
                            .lock()
                            .unwrap()
                            .record_user_dismiss(&net_sig, Instant::now());
                    }
                }
            }
        }
        let post_login_seed = if matches!(result, Ok(true)) {
            self.inner.lock().unwrap().pending_post_login_settle.take()
        } else {
            self.inner.lock().unwrap().pending_post_login_settle = None;
            None
        };
        drop(_cookies);
        drop(_navigation);
        drop(_account);
        drop(_flag);
        drop(_active_verify_op);
        drop(_guard);
        if let Some((expected_gen, baseline_rt, page_finished)) = post_login_seed {
            self.schedule_desktop_post_login_settle(app, expected_gen, baseline_rt, page_finished);
        }
        result
    }

    pub(crate) fn extract_topic_id_from_url(url: &str) -> Option<u64> {
        let path = url
            .strip_prefix("https://linux.do")
            .or_else(|| url.strip_prefix("https://www.linux.do"))
            .unwrap_or(url)
            .split(['?', '#'])
            .next()
            .unwrap_or("");
        let rest = path.strip_prefix("/t/")?;
        for seg in rest.split('/') {
            let clean = seg.strip_suffix(".json").unwrap_or(seg);
            if !clean.is_empty() && clean.chars().all(|c| c.is_ascii_digit()) {
                if let Ok(id) = clean.parse::<u64>() {
                    if id > 0 {
                        return Some(id);
                    }
                }
            }
        }
        None
    }

    pub(super) fn verification_result(page: &Value, closed: bool) -> Option<bool> {
        if page["forum"] == true && page["challenge"] != true {
            Some(true)
        } else {
            closed.then_some(false)
        }
    }

    pub(super) fn main_frame_status_blocks_verification(status: &Value) -> bool {
        if status["mainFrameChallenge"] == true {
            return true;
        }
        status["mainFrameStatus"]
            .as_i64()
            .is_some_and(|code| code >= 400)
    }

    pub(crate) fn evaluate_verify_poll_step(
        page: &Value,
        status: &Value,
        closed: bool,
        prev_saw_challenge: bool,
    ) -> VerifyPollStepEvaluation {
        // Never force-complete when `page["reason"] == "widget"`:
        // `DESKTOP_VERIFY_PAGE_PROBE_JS` already classifies hidden / 0x0 passive Turnstile nodes
        // as `forum_with_idle_widget` (`forum: true`), so `reason == "widget"` strictly indicates
        // a visibly sized interactive Turnstile widget that the user has not completed yet.
        let connection_result = Self::verification_result_with_status(page, status, closed);
        let challenge_active = page["challenge"] == true;
        let saw_challenge = prev_saw_challenge
            || status["mainFrameChallenge"] == true
            || status["observedMainFrameChallenge"] == true
            || challenge_active;
        let observation = match page["reason"].as_str() {
            Some("interstitial") => "interstitial",
            Some("widget") => "widget",
            Some("forum_with_idle_widget") => "forum_with_idle_widget",
            _ if connection_result == Some(true) => "forum",
            _ if page.is_null() => "previous_document",
            _ => "awaiting_forum",
        };
        VerifyPollStepEvaluation {
            connection_result,
            saw_challenge,
            challenge_active,
            observation,
        }
    }

    pub(super) fn verification_result_with_status(page: &Value, status: &Value, closed: bool) -> Option<bool> {
        if status["documentPending"] == true || Self::main_frame_status_blocks_verification(status) {
            return closed.then_some(false);
        }
        Self::verification_result(page, closed)
    }

    pub(super) fn verify_poll_interval(loading: bool, origin_committed: bool, needs_user: bool) -> Duration {
        Self::verify_poll_interval_for_state(loading, origin_committed, needs_user, false)
    }

    pub(super) fn verify_poll_interval_for_state(
        loading: bool,
        origin_committed: bool,
        needs_user: bool,
        challenge_active: bool,
    ) -> Duration {
        if challenge_active && !loading {
            // While an interactive Cloudflare challenge is stationary on screen (during Verification,
            // Login, or OTP), back off polling to minimize JS probes (especially on Windows WebView2
            // pageWorld); `verify_event_notify` still wakes the loop immediately on navigation commit.
            Duration::from_millis(650)
        } else if !needs_user && (loading || origin_committed) {
            Duration::from_millis(100)
        } else {
            Duration::from_millis(200)
        }
    }

    pub(super) fn should_skip_verify_evaluate(status: &Value, needs_user: bool) -> bool {
        status["documentPending"] == true || (!needs_user && Self::main_frame_status_blocks_verification(status))
    }

    pub(super) fn build_clearance_origin_probe_js(
        csrf_owner: &str,
        require_tier2_challenge: bool,
        timeout_ms: u64,
    ) -> String {
        format!(
            r#"(async () => {{
                if (location.origin !== 'https://linux.do') {{
                    return {{ onOrigin: false, ok: false, csrfOk: false, status: 0, challenged: false, tier2Checked: false, tier2Status: null, tier2Challenged: false }};
                }}
                const isChallengedResp = (r, txt) => {{
                    const cf = (r.headers.get('cf-mitigated') || '').toLowerCase();
                    const ct = (r.headers.get('content-type') || '').toLowerCase();
                    const bodyChl = /cf-turnstile|challenges\.cloudflare\.com|_cf_chl_opt|Just a moment/i.test(txt || '');
                    return cf.includes('challenge') || ((r.status === 403 || r.status === 429 || r.status === 503) && (bodyChl || (r.status !== 429 && ct.includes('text/html'))));
                }};
                const ctrl = new AbortController();
                const t = setTimeout(() => ctrl.abort(), {timeout_ms});
                try {{
                    const csrfFetch = fetch('https://linux.do/session/csrf.json', {{
                        method: 'GET',
                        credentials: 'include',
                        cache: 'no-store',
                        headers: {{ 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' }},
                        signal: ctrl.signal
                    }});
                    const tier2Fetch = {require_tier2}
                        ? fetch('https://linux.do/challenge', {{
                            method: 'GET',
                            credentials: 'include',
                            cache: 'no-store',
                            headers: {{ 'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8' }},
                            signal: ctrl.signal
                        }})
                        : Promise.resolve(null);
                    const [r, r2] = await Promise.all([csrfFetch, tier2Fetch]);
                    const [txt, txt2] = await Promise.all([
                        r.text(),
                        r2 ? r2.text() : Promise.resolve('')
                    ]);
                    let csrf = '';
                    if (txt && txt.trim().startsWith('{{')) {{
                        try {{ csrf = String((JSON.parse(txt) || {{}}).csrf || ''); }} catch (_) {{}}
                    }}
                    const csrfChallenged = isChallengedResp(r, txt);
                    const csrfOk = !csrfChallenged && r.status >= 200 && r.status < 300 && csrf.length > 0;
                    if (!csrfOk) {{
                        return {{ onOrigin: true, ok: false, csrfOk: false, status: r.status, challenged: csrfChallenged, tier2Checked: false, tier2Status: null, tier2Challenged: false }};
                    }}
                    let tier2Status = null;
                    if (r2) {{
                        const chl2 = isChallengedResp(r2, txt2);
                        tier2Status = r2.status;
                        const tier2Ok = !chl2 && (r2.status === 404 || (r2.status >= 200 && r2.status < 400));
                        if (!tier2Ok) {{
                            return {{ onOrigin: true, ok: false, csrfOk: true, status: r2.status, challenged: chl2, tier2Checked: true, tier2Status: r2.status, tier2Challenged: chl2 }};
                        }}
                    }}
                    window.__lindoCsrfOwner = {owner};
                    window.__lindoCsrf = csrf;
                    window.__lindoIgnoreDomCsrf = false;
                    window.__lindoCsrfCooldownUntil = 0;
                    return {{ onOrigin: true, ok: true, csrfOk: true, status: r.status, challenged: false, tier2Checked: {require_tier2}, tier2Status, tier2Challenged: false }};
                }} catch (_) {{
                    return {{ onOrigin: true, ok: false, csrfOk: false, status: 0, challenged: false, tier2Checked: false, tier2Status: null, tier2Challenged: false }};
                }} finally {{
                    clearTimeout(t);
                }}
            }})()"#,
            timeout_ms = timeout_ms.max(1_000),
            require_tier2 = require_tier2_challenge,
            owner = json!(csrf_owner),
        )
    }

    pub(crate) fn interpret_clearance_origin_probe(
        probe_val: &Value,
        requires_tier2: bool,
    ) -> (bool, bool, u64, bool) {
        if let Some(flag) = probe_val.as_bool() {
            let ok = flag && !requires_tier2;
            return (true, ok, if ok { 200 } else { 0 }, false);
        }
        let on_origin = probe_val["onOrigin"] == true;
        let status = probe_val["status"].as_u64().unwrap_or(0);
        let challenged =
            probe_val["challenged"] == true || probe_val["tier2Challenged"] == true;
        let ok = if !on_origin || challenged || probe_val["ok"] != true {
            false
        } else if probe_val.get("tier2Checked").is_some() {
            crate::domains::verify_routing::is_tier2_challenge_probe_satisfied(
                requires_tier2,
                probe_val["csrfOk"] == true,
                probe_val["tier2Status"].as_u64(),
                probe_val["tier2Challenged"] == true,
            )
        } else {
            !requires_tier2
        };
        (on_origin, ok, status, challenged)
    }

    pub(crate) fn should_salvage_closed_verification_clearance(
        outcome_was_closed: bool,
        origin_recovered_ready: bool,
        pre_verify_cf: Option<&str>,
        post_verify_cf: Option<&str>,
        post_cf_challenged: bool,
    ) -> bool {
        crate::domains::verify_routing::VerifySessionStateMachine::should_salvage_closed_clearance(
            outcome_was_closed,
            origin_recovered_ready,
            pre_verify_cf,
            post_verify_cf,
            post_cf_challenged,
        )
    }

    pub(super) fn build_post_verify_finalize_script(
        window_id: &str,
        csrf_owner: &str,
        stop_page: bool,
    ) -> String {
        let quiet_or_neutralize = if stop_page {
            NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS
        } else {
            QUIET_DISCOURSE_MESSAGE_BUS_JS
        };
        format!(
            r#"(() => {{
                const mbConfig = ({extract_mb});
                try {{ sessionStorage.setItem('__lindoUserWindow', {win}); }} catch (_) {{}}
                try {{
                    const domTok = document.querySelector('meta[name="csrf-token"]')?.content || '';
                    if (domTok) {{
                        window.__lindoCsrfOwner = {owner};
                        window.__lindoCsrf = domTok;
                        window.__lindoIgnoreDomCsrf = false;
                    }}
                    window.__lindoCsrfCooldownUntil = 0;
                    window.__lindoCsrfPromise = null;
                }} catch (_) {{}}
                {quiet_or_neutralize}
                return {{ ok: true, mbConfig }};
            }})()"#,
            extract_mb = super::message_bus::EXTRACT_MESSAGE_BUS_CONFIG_JS,
            win = json!(window_id),
            owner = json!(csrf_owner),
        )
    }

    /// P1-3: re-probes the originally challenged forum JSON URL from the verify window document
    /// (same fetch style as the `/session/csrf.json` probe). When the blocked URL still hits a
    /// non-429 hard challenge (`403`/`503`) and `/challenge` has not been attempted yet, escalates
    /// once to `/challenge` so the user can clear it on the first try; otherwise (429 or still
    /// challenged after `/challenge`) arms the 30 s -> 60 s path-scoped cooldown so the verify
    /// window is not reopened in a loop.
    pub(super) async fn reprobe_challenged_path(
        &self,
        app: &CoreHostHandle,
        blocked_url: &str,
        challenge_route_attempted: bool,
    ) -> ReprobeChallengedPathOutcome {
        let probe_js = format!(
            r#"(async () => {{
                const ctrl = new AbortController();
                const t = setTimeout(() => ctrl.abort(), 3200);
                try {{
                    const r = await fetch({url}, {{
                        method: 'GET',
                        credentials: 'include',
                        cache: 'no-store',
                        headers: {{ 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' }},
                        signal: ctrl.signal
                    }});
                    const cf = (r.headers.get('cf-mitigated') || '').toLowerCase();
                    const ct = (r.headers.get('content-type') || '').toLowerCase();
                    const txt = await r.text();
                    const bodyChl = /cf-turnstile|challenges\.cloudflare\.com|_cf_chl_opt|Just a moment/i.test(txt);
                    const challenged = cf.includes('challenge') || ((r.status === 403 || r.status === 429 || r.status === 503) && (bodyChl || (r.status !== 429 && ct.includes('text/html'))));
                    const unauthenticated = !challenged && (r.status === 401 || (r.status === 403 && /not_logged_in|You need to be logged in/i.test(txt)));
                    return {{ status: r.status, challenged, unauthenticated,
                        retryAfter: r.headers.get('retry-after'),
                        rateLimitReset: r.headers.get('x-ratelimit-reset') || r.headers.get('ratelimit-reset') || r.headers.get('x-rate-limit-reset'),
                        body: r.status === 429 && txt.trim().startsWith('{{') ? txt.slice(0, 4096) : '' }};
                }} catch (_) {{
                    return {{ status: 0, challenged: false, unauthenticated: false }};
                }} finally {{
                    clearTimeout(t);
                }}
            }})()"#,
            url = json!(blocked_url)
        );
        let probe = native_call("evaluate", json!({ "script": probe_js }), 5)
            .await
            .unwrap_or(Value::Null);
        let status = probe["status"].as_u64().unwrap_or(0) as u16;
        let challenged = probe["challenged"] == true;
        let unauthenticated = probe["unauthenticated"] == true;
        let decision = decide_challenged_path_reprobe_with_auth(
            status,
            challenged,
            unauthenticated,
            challenge_route_attempted,
        );
        emit_diag(app, "INFO", "NETWORK", "SiteWindow", "验证窗口复测原受阻接口",
            Some(&format!("status={status} challenged={challenged} unauth={unauthenticated} challengeAttempted={challenge_route_attempted} decision={decision:?}")));
        match decision {
            ChallengedPathReprobeDecision::Complete => ReprobeChallengedPathOutcome::Complete,
            ChallengedPathReprobeDecision::AuthDenied => {
                ReprobeChallengedPathOutcome::AuthDenied { status }
            }
            ChallengedPathReprobeDecision::EscalateToChallengeRoute => {
                ReprobeChallengedPathOutcome::EscalateToChallengeRoute { status }
            }
            ChallengedPathReprobeDecision::PathScopedRateLimit => {
                ReprobeChallengedPathOutcome::RateLimited(
                    self.arm_challenged_path_cooldown(app, blocked_url, Some(&probe)).await,
                )
            }
        }
    }

    pub(super) async fn arm_challenged_path_cooldown(
        &self,
        app: &CoreHostHandle,
        blocked_url: &str,
        probe: Option<&Value>,
    ) -> u64 {
        let now = Instant::now();
        let session_gen = self.session_generation.load(Ordering::Acquire);
        let read_key = Self::challenge_read_key(session_gen, "GET", blocked_url);
        // Escalates 30 s -> 60 s when the same read is still blocked after another verification.
        let (until, hits) = {
            let mut classifier = self.cf_429_classifier.lock().unwrap();
            let until = classifier.for_operation(now, Some(read_key), true);
            (until, classifier.consecutive_hits())
        };
        let server_wait = probe
            .and_then(|p| server_wait_hint(p, (now_epoch_ms() / 1000) as i64))
            .map(|(ms, _)| ms);
        // The classifier returns the still-running window of the original challenge when the user
        // verified quickly; never cool down for less than the first 429 backoff (30 s).
        let wait_ms = (until.saturating_duration_since(now).as_millis() as u64)
            .max(server_wait.unwrap_or(0))
            .max(CHALLENGED_PATH_MIN_COOLDOWN_MS);
        {
            let mut rt = self.inner.lock().unwrap();
            let until = now + Duration::from_millis(wait_ms);
            rt.fg_challenge_until = Some(rt.fg_challenge_until.map_or(until, |old| old.max(until)));
            // No owning operation: every read gets a plain cooldown, none re-offers verification.
            rt.fg_challenge_operation = None;
            rt.rate_limit_epoch = rt.rate_limit_epoch.wrapping_add(1);
            rt.challenge_429_streak = hits;
            rt.pause_background(now + Duration::from_millis(wait_ms));
            // The HTML origin and the csrf probe both passed, so the hidden origin itself is not challenged.
            rt.bootstrap_challenged = false;
            rt.cf_attention_notified = false;
        }
        // Same as the no-challenge exit: don't leave the full forum SPA (MessageBus polling) running
        // in the hidden WebView while the site is rate limiting us.
        let _ = native_call(
            "evaluate",
            json!({ "script": format!("(() => {{ if (location.origin === 'https://linux.do') {{ {NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS} }} return true; }})()") }),
            3,
        )
        .await;
        let _ = app.emit("lindo://cf-attention-needed", false);
        emit_diag(app, "WARN", "NETWORK", "SiteWindow", "原受阻接口仍被限流/挑战，按路径限流冷却，不判定验证成功",
            Some(&format!("waitMs={wait_ms} hits={hits} serverWait={server_wait:?}")));
        wait_ms
    }

    pub(super) fn verification_page(challenged_url: Option<&str>) -> String {
        challenged_url.and_then(Self::extract_topic_id_from_url)
            .map(|id| format!("https://linux.do/t/{id}"))
            .unwrap_or_else(|| "https://linux.do/".to_string())
    }

    pub(super) fn decide_login_probe_recovery(
        state: Option<&str>,
        is_otp_window: bool,
        has_rate_limit_attempt: bool,
        fallback_to_login_attempted: bool,
        lookup_challenge_reloads: u8,
    ) -> LoginProbeRecoveryAction {
        match state {
            Some("error") if has_rate_limit_attempt => {
                LoginProbeRecoveryAction::Fail("站点暂时限制了登录状态查询，请稍后重试")
            }
            Some("guest") => {
                if !fallback_to_login_attempted {
                    LoginProbeRecoveryAction::NavigateToLoginInPlace {
                        notice: if is_otp_window {
                            "一次性授权链接在人机验证期间已失效，已保留当前验证状态并跳转登录页，请直接完成登录。"
                        } else {
                            "站点尚未确认登录账号，已在当前窗口重新打开登录页，请继续完成登录。"
                        },
                    }
                } else {
                    LoginProbeRecoveryAction::Fail("站点页面尚未确认登录账号，请重新打开登录。")
                }
            }
            Some("lookupChallenge") => {
                if lookup_challenge_reloads < 2 {
                    LoginProbeRecoveryAction::ReloadInPlace {
                        notice: "站点要求继续完成安全确认，请在当前窗口操作。",
                    }
                } else {
                    LoginProbeRecoveryAction::Fail("站点要求确认登录状态，请重新打开登录并按站点页面提示操作。")
                }
            }
            Some("error" | "denied") => {
                LoginProbeRecoveryAction::Fail("站点未能确认当前登录账号，请稍后重试")
            }
            _ => LoginProbeRecoveryAction::Continue,
        }
    }

    /// Strips stale/poisoned `cf_clearance` from persisted state, marks it challenged in
    /// `cf_authority`, and clears the native browser CookieStore before navigating to `/challenge`
    /// or reloading verification after an exit-IP route switch (`ech_force_direct` <-> `smart_auto`).
    /// Prevents Cloudflare "Stuck looping?" caused by sending a poisoned or wrong-IP clearance.
    pub(super) async fn purge_challenged_clearance_before_challenge_nav(
        &self,
        initial_jar_clearances: &mut std::collections::HashSet<String>,
    ) {
        let (carried_cf, state_to_save) = {
            let mut st = self.state.lock().unwrap();
            let cf = Self::parse_cookie_map(&st.raw_cookies).remove("cf_clearance");
            let stripped = crate::net_policy::strip_cf_cookies_preserving_session(&st.raw_cookies);
            let snap = if stripped != st.raw_cookies {
                st.raw_cookies = stripped;
                (!crate::legacy::is_host_managed_encrypted_storage()).then(|| st.clone())
            } else {
                None
            };
            (cf, snap)
        };
        Self::persist_state_snapshot_async(state_to_save).await;
        if let Some(cf) = carried_cf.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            initial_jar_clearances.insert(cf.to_string());
        }
        if let Ok(val) = native_call("cookies", json!({ "checkClearance": true }), 3).await {
            if let Some(arr) = val.get("cookies").and_then(|c| c.as_array()) {
                for item in arr {
                    if item.get("name").and_then(|n| n.as_str()) == Some("cf_clearance")
                        && Self::is_forum_clearance(item)
                    {
                        if let Some(v) = item.get("value").and_then(|v| v.as_str()).map(str::trim) {
                            if !v.is_empty() {
                                initial_jar_clearances.insert(v.to_string());
                                self.cf_authority.lock().unwrap().note_challenged(Some(v));
                            }
                        }
                    }
                }
            }
        }
        self.cf_authority
            .lock()
            .unwrap()
            .note_challenged(carried_cf.as_deref());
        let _ = native_call(
            "clearForumClearance",
            json!({}),
            crate::platform_bridge::COOKIE_OPERATION_SECS,
        )
        .await;
    }

    #[allow(dead_code)]
    pub(super) async fn run_verify_loop(
        &self,
        app: &CoreHostHandle,
        window: SiteWindow<'_>,
        is_dark: bool,
        effective_force_refresh: bool,
        preferred_url: Option<&str>,
        initial_jar_clearances: &mut std::collections::HashSet<String>,
    ) -> Result<SiteWindowResult, String> {
        let mut dummy_tier2 = false;
        self.run_verify_loop_with_mode(
            app,
            window,
            is_dark,
            effective_force_refresh,
            preferred_url,
            initial_jar_clearances,
            crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive,
            None,
            None,
            None,
            None,
            &mut dummy_tier2,
        )
        .await
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) async fn run_verify_loop_with_mode(
        &self,
        app: &CoreHostHandle,
        window: SiteWindow<'_>,
        is_dark: bool,
        mut effective_force_refresh: bool,
        preferred_url: Option<&str>,
        initial_jar_clearances: &mut std::collections::HashSet<String>,
        window_mode: crate::domains::verify_routing::AutoVerifyWindowMode,
        live_presentation: Option<&std::sync::atomic::AtomicU8>,
        escalate_to_challenge: Option<&std::sync::atomic::AtomicBool>,
        escalate_notify: Option<&tokio::sync::Notify>,
        panel_shown_out: Option<&std::sync::atomic::AtomicBool>,
        tier2_required_out: &mut bool,
    ) -> Result<SiteWindowResult, String> {
        let started = Instant::now();
        // Pre-warm `challenges.cloudflare.com` asynchronously in EchDirect mode while `/challenge`
        // or the forum page is loading so Turnstile's first CONNECT hits a warm TLS-verified IP.
        lindo_ech::prewarm_challenge_host();
        #[cfg(windows)]
        if matches!(window, SiteWindow::Login | SiteWindow::Otp(_) | SiteWindow::Verification) {
            self.sync_windows_navigation_route();
        }
        self.init_browser().await?;
        let needs_user = !matches!(window, SiteWindow::Verification);
        // P1-3: the blocked forum JSON read that opened this verification. Captured up front because
        // the loop may clear `last_challenge_url` (root fallback) before the csrf probe runs.
        let challenged_reprobe_url = if needs_user {
            None
        } else {
            self.inner
                .lock()
                .unwrap()
                .last_challenge_url
                .clone()
                .filter(|url| is_reprobeable_challenge_url("GET", url))
        };
        let mut challenged_path_reprobed = false;
        let mut reprobe_auth_denied = false;
        let pre_verify_cf_for_sm = {
            let raw = self.state.lock().unwrap().raw_cookies.clone();
            Self::parse_cookie_map(&raw).remove("cf_clearance")
        };
        let mut deferred_stage2_purge_on_origin404 = false;
        let mut effective_window_mode = window_mode;
        let mut had_unresolved_write = if matches!(window, SiteWindow::Verification) {
            self.verify_coord
                .lock()
                .unwrap()
                .has_unresolved_write_challenge()
                || self
                    .bg_challenge_tracker
                    .lock()
                    .unwrap()
                    .has_unresolved_write_challenges()
        } else {
            false
        };
        let route_directly_to_challenge = if matches!(window, SiteWindow::Verification) {
            let last_pass_age = self
                .challenge_loop_detector
                .lock()
                .unwrap()
                .last_pass_age_secs(now_epoch_ms());
            crate::domains::verify_routing::should_route_verification_directly_to_challenge(
                effective_force_refresh,
                had_unresolved_write,
                last_pass_age,
            )
        } else {
            false
        };
        if !needs_user
            && crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                effective_force_refresh,
                had_unresolved_write,
                route_directly_to_challenge,
            )
        {
            *tier2_required_out = true;
        }
        let mut target = match window {
            SiteWindow::Login | SiteWindow::Otp(_) => {
                native_call("sweepAuthCookies", json!({"mode":"clear"}), 8).await?;
                if let SiteWindow::Otp(token) = window {
                    let mut url = url::Url::parse("https://linux.do/session/otp/").unwrap();
                    url.path_segments_mut().unwrap().pop_if_empty().push(token);
                    url.to_string()
                } else {
                    "https://linux.do/login".to_string()
                }
            }
            SiteWindow::ImportedAccount(cookies) => {
                self.replace_account_cookies_locked(cookies).await?;
                let me = self.request_unlocked(app, "https://linux.do/session/current.json", "GET", None, None, true, None).await?;
                if !me.is_challenge {
                    let data: Value = serde_json::from_str(&me.body).unwrap_or(Value::Null);
                    let profile = Self::user_from_json(&data["current_user"])
                        .ok_or("凭证校验未通过，请重新登录")?;
                    let unread = Self::login_unread(&data["current_user"]);
                    return Ok(if self.commit_browser_login(app, profile, unread).await?.is_some() { SiteWindowResult::Completed } else { SiteWindowResult::Closed });
                }
                "https://linux.do/".to_string()
            }
            SiteWindow::Verification => {
                // Ensure `_t` is present and XPC-flushed in WKHTTPCookieStore BEFORE navigating to the forum
                // so a cold-start or cross-build launch never lands on a false guest document after Turnstile.
                if self.state.lock().unwrap().current_user.is_some()
                    && !self.is_pure_host_user_api_key_session()
                {
                    let _ = self.seed_session_verified(true).await;
                }
                if route_directly_to_challenge {
                    // Hide the UI pill while `/challenge` is open, but KEEP unresolved/in-flight
                    // reading-sync state intact so closing/stalling without passing still arms the
                    // 15-minute `READING_SYNC_UNRESOLVED_VERIFY_SNOOZE_MS` cooldown.
                    self.hide_reading_sync_pill_for_verify_in_flight(Some(app));
                    // Protect healthy / freshly-minted (<25s) forum `cf_clearance` from up-front
                    // deletion when opening `/challenge`: only purge up front if the ticket is
                    // already challenged; otherwise defer Stage-2 purge strictly to when `/challenge`
                    // reaches `origin404` unrotated.
                    let (has_healthy_incumbent, sticky_unconfirmed) = {
                        let auth = self.cf_authority.lock().unwrap();
                        (
                            auth.has_healthy_incumbent(),
                            auth.is_sticky_ip_rotation_unconfirmed(),
                        )
                    };
                    let recent_pass = self
                        .challenge_loop_detector
                        .lock()
                        .unwrap()
                        .last_pass_age_secs(now_epoch_ms())
                        .is_some_and(|age| (0..=25).contains(&age));
                    if crate::domains::verify_routing::should_pre_purge_clearance_before_challenge(
                        effective_force_refresh,
                        had_unresolved_write,
                        has_healthy_incumbent,
                        recent_pass,
                        sticky_unconfirmed,
                    ) {
                        self.purge_challenged_clearance_before_challenge_nav(
                            initial_jar_clearances,
                        )
                        .await;
                    } else {
                        deferred_stage2_purge_on_origin404 = true;
                    }
                    "https://linux.do/challenge".to_string()
                } else if let Some(pref) = preferred_url
                    .map(str::trim)
                    .filter(|u| !u.is_empty() && Self::is_allowed_forum_url(u))
                {
                    Self::canonicalize_forum_url(pref).into_owned()
                } else {
                    Self::verification_page(self.inner.lock().unwrap().last_challenge_url.as_deref())
                }
            }
        };
        if !needs_user
            && crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                effective_force_refresh,
                had_unresolved_write,
                route_directly_to_challenge
                    || crate::domains::verify_routing::is_challenge_route_url(&target),
            )
        {
            *tier2_required_out = true;
        }
        let mut tier2_reentry_from_root_attempted = false;
        let mut leaving = self.next_nav_nonce();
        let window_id = self.nav_nonce_seq.load(Ordering::Acquire);
        self.stamp_leaving_nonce(&leaving).await;
        let _rescue_guard = SiteWindowRescueGuard { app };
        let opened_offset_ms = AtomicU64::new(started.elapsed().as_millis() as u64);
        let opened_instant = || started + Duration::from_millis(opened_offset_ms.load(Ordering::Acquire));
        let mut transport = VerificationTransport::default();
        let mut seen_reload_seq = self.site_window_force_direct_reload.load(Ordering::Acquire);
        let mut rescue_emitted = false;
        let mut widget_blocked_handled = false;
        let mut loop_rescue_emitted = false;
        let mut dual_stack_co_route_reloaded = false;
        let mut tried_rescue_modes: Vec<String> = {
            let initial_mode = crate::ech_desktop::current_snapshot().mode;
            if initial_mode.trim().is_empty() {
                Vec::new()
            } else {
                vec![initial_mode]
            }
        };
        let mut last_live_challenge_cookie_poll: Option<Instant> = None;
        let mut fresh_cf_observed_since: Option<(String, Instant)> = None;
        let mut probed_failed_clearances: std::collections::HashSet<String> =
            std::collections::HashSet::new();
        let mut probed_clearance_attempts: std::collections::HashMap<String, u8> =
            std::collections::HashMap::new();
        if !needs_user {
            if let Some(cf) = pre_verify_cf_for_sm.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
                initial_jar_clearances.insert(cf.to_string());
            }
            if let Ok(val) = native_call("cookies", json!({ "checkClearance": true }), 4).await {
                if let Some(arr) = val.get("cookies").and_then(|c| c.as_array()) {
                    for item in arr {
                        if item.get("name").and_then(|n| n.as_str()) == Some("cf_clearance")
                            && Self::is_forum_clearance(item)
                        {
                            if let Some(v) = item.get("value").and_then(|v| v.as_str()).map(str::trim) {
                                if !v.is_empty() {
                                    initial_jar_clearances.insert(v.to_string());
                                }
                            }
                        }
                    }
                }
            }
        }
        let show = || native_call("show", json!({ "dark": is_dark, "login": needs_user, "forumConnection": !needs_user }), 8);
        let (_, initial_typing_guard) = self.ui_typing_guard_state(now_epoch_ms());
        let reveal_before_navigate =
            crate::domains::verify_routing::should_reveal_verify_window_before_navigate(
                effective_window_mode,
                needs_user,
                route_directly_to_challenge,
                effective_force_refresh,
            );
        let mut shown = reveal_before_navigate
            || crate::domains::verify_routing::should_reveal_verify_window(
                effective_window_mode,
                needs_user,
                false,
                false,
                effective_force_refresh,
                initial_typing_guard,
                0,
            );
        if shown {
            show().await?;
            if let Some(out) = panel_shown_out {
                out.store(true, Ordering::Release);
            }
            if !needs_user && reveal_before_navigate {
                emit_diag(
                    app,
                    "INFO",
                    "AUTH",
                    "SiteWindow",
                    "已展开站点确认窗口",
                    Some("elapsedMs=0 challenge=true preNav=true"),
                );
            }
        }
        let pre_verify_loop_active = {
            let now = now_epoch_ms();
            let mut det = self.challenge_loop_detector.lock().unwrap();
            det.is_loop_detected(now) || det.last_pass_age_secs(now).is_some_and(|age| age <= 45)
        };
        crate::ech_desktop::ensure_co_route_ready_before_verify_with_loop_hint(
            app,
            pre_verify_loop_active,
        )
        .await;
        native_call("navigate", json!({ "url": target }), 10).await?;
        let is_otp_window = matches!(window, SiteWindow::Otp(_));
        let original_user_target = target.clone();
        let mut login_pivoted_to_challenge = false;
        let mut login_returning_from_challenge_masked = false;
        let make_login_check = |nonce: &str| -> String {
            let probe = if needs_user {
                let login_probe = include_str!("../../assets/visible-login-session.js");
                format!("JSON.parse(({})({}, {FORUM_DOCUMENT}))", login_probe.trim(), json!(nonce))
            } else {
                let inspect_identity = if self.state.lock().unwrap().current_user.is_some() { FORUM_DOCUMENT } else { "null" };
                format!("({DESKTOP_VERIFY_PAGE_PROBE_JS})(document, {inspect_identity})")
            };
            format!("window.__lindoLeavingNonce === {} ? null : ({probe})", json!(nonce))
        };
        let mut check = make_login_check(&leaving);
        let mut identity_ready_since = None;
        let mut reported_cookie_wait = false;
        let mut guest_checked = false;
        let mut verify_sm = crate::domains::verify_routing::VerifySessionStateMachine::new(
            &target,
            needs_user,
            route_directly_to_challenge && matches!(window, SiteWindow::Verification),
            pre_verify_cf_for_sm,
        );
        let mut login_fallback_to_login_attempted = false;
        let mut lookup_challenge_reloads: u8 = 0;
        let mut consecutive_eval_errors: u8 = 0;
        let mut next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
        let kind = match window {
            SiteWindow::Login => "login",
            SiteWindow::Otp(_) => "browser_callback",
            SiteWindow::ImportedAccount(_) => "account",
            SiteWindow::Verification => "verification",
        };
        let initial_route = AtomicU64::new(self.bootstrap_route_generation.load(Ordering::Acquire));
        let mut last_observation = None;
        let challenge_stall_start_ms = AtomicU64::new(0);
        let stall_warned = std::sync::atomic::AtomicBool::new(false);
        #[cfg(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos"))))]
        let mut process_terminated_recoveries: u8 = 0;
        #[cfg(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos"))))]
        let mut otp_url_departed = false;
        #[cfg(not(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos")))))]
        let mut render_error_grace: Option<(bool, Instant, Instant)> = None;
        let mut report_observation = |reason: &'static str, status: &Value, probe: &Value| {
            let route = self.bootstrap_route_generation.load(Ordering::Acquire);
            let opened_at = opened_instant();
            let tunnel = lindo_ech::proxy::challenge_tunnel_since(opened_at);
            let observation = (reason, status["mainFrameStatus"].as_u64(), route, tunnel,
                status["subframeBlocked"].as_u64().unwrap_or(0) > 0,
                status["subframeAllowed"].as_u64().unwrap_or(0) > 0);
            let in_challenge_stall = matches!(reason, "interstitial" | "widget" | "login_challenge" | "main_frame_blocked");
            let now_ms = started.elapsed().as_millis().max(1) as u64;
            if in_challenge_stall {
                let _ = challenge_stall_start_ms.compare_exchange(
                    0,
                    now_ms,
                    Ordering::AcqRel,
                    Ordering::Acquire,
                );
            } else if matches!(reason, "forum" | "ready" | "login" | "forum_with_idle_widget") {
                challenge_stall_start_ms.store(0, Ordering::Release);
            }
            let changed_route = route != initial_route.load(Ordering::Acquire);
            let stall_anchor = challenge_stall_start_ms.load(Ordering::Acquire);
            let stalled = !stall_warned.load(Ordering::Acquire) && status["cancelled"] != true
                && in_challenge_stall
                && stall_anchor > 0
                && now_ms.saturating_sub(stall_anchor) >= 18_000;
            if last_observation != Some(observation) || stalled {
                last_observation = Some(observation);
                let challenge_stage = tunnel.map(|(_, stage)| stage);
                let ech_snap = crate::ech_desktop::current_snapshot();
                let mut evidence = site_window_evidence(status, probe);
                evidence["window"] = json!(window_id);
                evidence["mode"] = json!(kind);
                evidence["state"] = json!(reason);
                evidence["sinceOpenMs"] = json!(opened_at.elapsed().as_millis());
                evidence["routeChanged"] = json!(changed_route);
                evidence["challengeTunnel"] = json!(challenge_stage);
                evidence["tunnelStartMs"] = json!(tunnel.map(|(t, _)| t.as_millis()));
                evidence["tunnelAgeMs"] = json!(tunnel.map(|(t, _)| opened_at.elapsed().saturating_sub(t).as_millis()));
                evidence["echActive"] = json!(ech_snap.active);
                evidence["coRoute"] = json!(lindo_ech::is_challenge_co_route_via_forum());
                evidence["tun"] = json!(ech_snap.tun_active);
                evidence["proxyOrVpn"] = json!(ech_snap.proxy_or_vpn_active);
                if stalled {
                    stall_warned.store(true, Ordering::Release);
                }
                emit_diag(app, if stalled { "WARN" } else { "INFO" }, "AUTH", "SiteWindow",
                    if stalled { "站点确认停留超过 18 秒" } else { "安全确认窗口页面状态" },
                    Some(&evidence.to_string()));
            }
        };
        emit_diag(app, "INFO", "AUTH", "SiteWindow", "已开始加载站点页面",
            Some(&format!("mode={kind} window={window_id} openMs={}", opened_instant().duration_since(started).as_millis())));
        let mut mode_switch_reload_grace: Option<(Instant, bool)> = None;
        let mut force_reveal_pending = false;
        let mut deadline = Instant::now() + Duration::from_secs(300);
        while Instant::now() < deadline {
            if let Some(esc) = escalate_notify {
                tokio::select! {
                    _ = self.verify_event_notify.notified() => {}
                    _ = esc.notified() => {}
                    _ = tokio::time::sleep(next_poll_delay) => {}
                }
            } else {
                tokio::select! {
                    _ = self.verify_event_notify.notified() => {}
                    _ = tokio::time::sleep(next_poll_delay) => {}
                }
            }
            if self.site_window_force_reveal.swap(false, Ordering::AcqRel) {
                effective_window_mode =
                    crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive;
                force_reveal_pending = true;
                deadline = started + Duration::from_secs(300);
            }
            if let Some(pres_atom) = live_presentation {
                let live_pres = VerifyPresentation::from_u8(pres_atom.load(Ordering::Acquire));
                if effective_window_mode
                    != crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive
                    && live_pres == VerifyPresentation::Manual
                {
                    effective_window_mode =
                        crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive;
                    force_reveal_pending = true;
                    deadline = started + Duration::from_secs(300);
                }
            }
            if !needs_user {
                had_unresolved_write |= self
                    .verify_coord
                    .lock()
                    .unwrap()
                    .has_unresolved_write_challenge()
                    || self
                        .bg_challenge_tracker
                        .lock()
                        .unwrap()
                        .has_unresolved_write_challenges();
                if crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                    effective_force_refresh,
                    had_unresolved_write,
                    verify_sm.challenge_route_attempted
                        || crate::domains::verify_routing::is_challenge_route_url(&verify_sm.target_url),
                ) {
                    *tier2_required_out = true;
                }
            }
            if !needs_user
                && escalate_to_challenge
                    .is_some_and(|flag| flag.swap(false, Ordering::AcqRel))
            {
                effective_force_refresh = true;
                *tier2_required_out = true;
                effective_window_mode =
                    crate::domains::verify_routing::AutoVerifyWindowMode::ManualOrInteractive;
                force_reveal_pending = true;
                deadline = started + Duration::from_secs(300);
                if !crate::domains::verify_routing::is_challenge_route_url(&target)
                    && !crate::domains::verify_routing::is_challenge_route_url(&verify_sm.target_url)
                {
                    verify_sm.on_escalate_to_challenge_route(false);
                    transport.challenge_responses = 0;
                    transport.first_challenge_at = None;
                    fresh_cf_observed_since = None;
                    target = "https://linux.do/challenge".to_string();
                    let (has_healthy_incumbent, sticky_unconfirmed) = {
                        let auth = self.cf_authority.lock().unwrap();
                        (
                            auth.has_healthy_incumbent(),
                            auth.is_sticky_ip_rotation_unconfirmed(),
                        )
                    };
                    let recent_pass = self
                        .challenge_loop_detector
                        .lock()
                        .unwrap()
                        .last_pass_age_secs(now_epoch_ms())
                        .is_some_and(|age| (0..=25).contains(&age));
                    if crate::domains::verify_routing::should_pre_purge_clearance_before_challenge(
                        effective_force_refresh,
                        had_unresolved_write,
                        has_healthy_incumbent,
                        recent_pass,
                        sticky_unconfirmed,
                    ) {
                        self.purge_challenged_clearance_before_challenge_nav(initial_jar_clearances)
                            .await;
                    } else {
                        deferred_stage2_purge_on_origin404 = true;
                    }
                    leaving = self.next_nav_nonce();
                    self.stamp_leaving_nonce(&leaving).await;
                    check = make_login_check(&leaving);
                    if !shown {
                        show().await?;
                        shown = true;
                        force_reveal_pending = false;
                        if let Some(out) = panel_shown_out {
                            out.store(true, Ordering::Release);
                        }
                    }
                    emit_diag(
                        app,
                        "INFO",
                        "AUTH",
                        "SiteWindow",
                        "手动强制验证接入在途验证航班，已立即升级导航至 /challenge",
                        None,
                    );
                    native_call("navigate", json!({ "url": target }), 10).await?;
                    next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                    continue;
                }
            }
            let cur_reload_seq = self.site_window_force_direct_reload.load(Ordering::Acquire);
            if cur_reload_seq != seen_reload_seq {
                seen_reload_seq = cur_reload_seq;
                self.reset_network_route_state(true);
                mode_switch_reload_grace =
                    Some((Instant::now() + Duration::from_millis(3_500), false));
                initial_route.store(self.bootstrap_route_generation.load(Ordering::Acquire), Ordering::Release);
                opened_offset_ms.store(started.elapsed().as_millis() as u64, Ordering::Release);
                challenge_stall_start_ms.store(0, Ordering::Release);
                stall_warned.store(false, Ordering::Release);
                transport = VerificationTransport::default();
                rescue_emitted = false;
                widget_blocked_handled = false;
                loop_rescue_emitted = false;
                verify_sm.on_force_direct_reload();
                challenged_path_reprobed = false;
                let _ = app.emit("lindo://site-window-rescue", json!({ "visible": false }));
                let _ = native_call(
                    "setRescueButton",
                    json!({ "visible": false, "login": needs_user }),
                    2,
                )
                .await;
                leaving = self.next_nav_nonce();
                self.stamp_leaving_nonce(&leaving).await;
                check = make_login_check(&leaving);
                let active_mode = crate::ech_desktop::current_snapshot().mode;
                if !active_mode.trim().is_empty()
                    && !tried_rescue_modes.iter().any(|m| m.eq_ignore_ascii_case(&active_mode))
                {
                    tried_rescue_modes.push(active_mode.clone());
                }
                last_live_challenge_cookie_poll = None;
                fresh_cf_observed_since = None;
                probed_failed_clearances.clear();
                probed_clearance_attempts.clear();
                if !needs_user {
                    // Switching exit route (e.g. proxy <-> ECH direct) changes exit IP/ASN;
                    // purge any old-IP `cf_clearance` from the WebView jar before reloading so
                    // Cloudflare does not loop rejecting an IP-mismatched cookie.
                    self.purge_challenged_clearance_before_challenge_nav(initial_jar_clearances)
                        .await;
                    if crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                        effective_force_refresh,
                        had_unresolved_write,
                        verify_sm.challenge_route_attempted,
                    ) {
                        *tier2_required_out = true;
                        target = "https://linux.do/challenge".to_string();
                        verify_sm.target_url = target.clone();
                        verify_sm.challenge_route_attempted = true;
                        verify_sm.fallback_to_root_attempted = false;
                    }
                } else {
                    login_pivoted_to_challenge = false;
                    target = original_user_target.clone();
                }
                emit_diag(
                    app,
                    "INFO",
                    "AUTH",
                    "SiteWindow",
                    "已切换网络模式并原地重载站点页面",
                    Some(&format!("mode={kind} targetEchMode={active_mode}")),
                );
                native_call("navigate", json!({ "url": target }), 10).await?;
                next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                continue;
            }
            let status = native_call("status", json!({}), 5).await?;
            let closed = status["cancelled"] == true;
            let loading = status["loading"] == true;
            let origin_committed = status["originCommitted"] == true;
            #[cfg(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos"))))]
            if is_otp_window {
                if let Some(u) = status["url"].as_str().map(str::trim) {
                    if u.starts_with("https://linux.do")
                        && !u.starts_with("https://linux.do/session/otp/")
                        && !crate::domains::verify_routing::is_challenge_route_url(u)
                    {
                        otp_url_departed = true;
                    }
                }
            }
            if closed && needs_user {
                report_observation("closed", &status, &Value::Null);
                return Ok(SiteWindowResult::Closed);
            }
            // D6 (M15, Round 14): On Desktop Windows/Linux ONLY (Apple, Android, and HarmonyOS
            // native hosts already own single-source in-place renderer crash recovery), consume
            // `processTerminated` and reload up to 2 times; fail immediately on fatal browser exit.
            #[cfg(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos"))))]
            if status["processTerminated"] == true && !closed {
                let browser_exited = status["browserProcessExited"] == true;
                if browser_exited || process_terminated_recoveries >= 2 {
                    let _ = native_call("hide", json!({}), 5).await;
                    emit_diag(
                        app,
                        "ERROR",
                        "AUTH",
                        "SiteWindow",
                        "内置验证网页进程终止且无法继续恢复，已关闭验证窗",
                        Some(&format!(
                            "mode={kind} browserExited={browser_exited} attempts={process_terminated_recoveries}"
                        )),
                    );
                    return Err("站点验证网页组件异常终止，请重试".into());
                }
                process_terminated_recoveries = process_terminated_recoveries.saturating_add(1);
                let live_otp_url = status["url"]
                    .as_str()
                    .map(str::trim)
                    .filter(|u| !otp_url_departed && u.starts_with("https://linux.do/session/otp/"));
                let recover_url = if let Some(otp_u) = live_otp_url {
                    otp_u.to_string()
                } else if is_otp_window && otp_url_departed {
                    if login_fallback_to_login_attempted {
                        "https://linux.do/login".to_string()
                    } else {
                        "https://linux.do/".to_string()
                    }
                } else {
                    target.clone()
                };
                emit_diag(
                    app,
                    "WARN",
                    "AUTH",
                    "SiteWindow",
                    "内置验证网页渲染进程已退出，正在原地重新加载",
                    Some(&format!(
                        "mode={kind} attempt={process_terminated_recoveries}"
                    )),
                );
                leaving = self.next_nav_nonce();
                self.stamp_leaving_nonce(&leaving).await;
                check = make_login_check(&leaving);
                if let Err(nav_err) = native_call("navigate", json!({ "url": recover_url }), 10).await {
                    if process_terminated_recoveries >= 2 {
                        let _ = native_call("hide", json!({}), 5).await;
                        return Err(nav_err);
                    }
                }
                next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                continue;
            }
            #[cfg(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos"))))]
            if !loading
                && status["processTerminated"] != true
                && !status["error"].as_str().is_some_and(|error| !error.is_empty())
                && origin_committed
            {
                process_terminated_recoveries = 0;
            }
            #[cfg(not(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos")))))]
            {
                let err_str = status["error"].as_str().unwrap_or("");
                let is_render_crash = status["processTerminated"] == true
                    || err_str == "render_exited"
                    || err_str == "render_process_gone";
                let recovered_on_tick = !loading && err_str.is_empty() && origin_committed;
                if !is_render_crash || recovered_on_tick {
                    // Reset grace anchor whenever the host recovers cleanly so any later
                    // independent crash receives a fresh grace window and success isn't masked.
                    render_error_grace = None;
                } else if !closed {
                    // Reset phase anchor when `loading` transitions (e.g., 29s slow-network load
                    // finishing -> idle) so transitioning into idle isn't instantly killed by the
                    // 8s idle cap, while an overall 35s total cap prevents oscillating loops.
                    let now = Instant::now();
                    let (_, phase_since, total_since) = match render_error_grace {
                        Some((prev_loading, phase_since, total_since)) if prev_loading == loading => {
                            (prev_loading, phase_since, total_since)
                        }
                        Some((_, _, total_since)) => {
                            render_error_grace = Some((loading, now, total_since));
                            (loading, now, total_since)
                        }
                        None => {
                            render_error_grace = Some((loading, now, now));
                            (loading, now, now)
                        }
                    };
                    let phase_cap = if loading {
                        Duration::from_secs(30)
                    } else {
                        Duration::from_secs(8)
                    };
                    if phase_since.elapsed() < phase_cap
                        && total_since.elapsed() < Duration::from_secs(35)
                    {
                        next_poll_delay = Duration::from_millis(250);
                        continue;
                    }
                    let _ = native_call("hide", json!({}), 5).await;
                    return Err("站点验证网页组件异常终止，请重试".into());
                }
            }
            if !loading && status["error"].as_str().is_some_and(|error| !error.is_empty()) {
                if closed { return Ok(SiteWindowResult::Closed); }
                // Switching ECH <-> proxy route live closes the previous 127.0.0.1 gateway socket,
                // which can deliver a transient `net::ERR_CONNECTION_CLOSED` on the aborted load
                // within ~350ms of `switch_site_window_network_mode`. Reload `target` once in-place
                // instead of aborting `SiteWindow` with `outcome=error`.
                if let Some((grace_until, false)) = mode_switch_reload_grace {
                    if Instant::now() < grace_until {
                        mode_switch_reload_grace = Some((grace_until, true));
                        tokio::time::sleep(Duration::from_millis(250)).await;
                        leaving = self.next_nav_nonce();
                        self.stamp_leaving_nonce(&leaving).await;
                        check = make_login_check(&leaving);
                        emit_diag(
                            app,
                            "INFO",
                            "AUTH",
                            "SiteWindow",
                            "模式切换引发旧连接关闭，已自动重新发起新通道验证加载",
                            Some(&format!("mode={kind} err={}", status["error"].as_str().unwrap_or(""))),
                        );
                        native_call("navigate", json!({ "url": target }), 10).await?;
                        next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                        continue;
                    }
                }
                #[cfg(windows)]
                if let Some(code @ (0 | 9)) = status["navigationErrorCode"].as_i64() {
                    return Err(windows_navigation_notice(code as i32, lindo_ech::proxy::recent_forum_proxy_stage()));
                }
                return Err("站点页面未能加载，请检查连接后重试".into());
            }
            let observed_url = status["url"]
                .as_str()
                .map(str::trim)
                .filter(|u| u.starts_with("https://linux.do"));
            verify_sm.target_url = observed_url
                .map(str::to_string)
                .unwrap_or_else(|| target.clone());
            if !needs_user
                && crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                    effective_force_refresh,
                    had_unresolved_write,
                    verify_sm.challenge_route_attempted
                        || crate::domains::verify_routing::is_challenge_route_url(&verify_sm.target_url),
                )
            {
                *tier2_required_out = true;
            }
            if needs_user && !closed {
                let raw_main_status = status["mainFrameStatus"].as_u64().unwrap_or(0) as u16;
                let main_challenged = status["mainFrameChallenge"] == true;
                let eff_status = if raw_main_status == 0 && status["origin404"] == true && !main_challenged {
                    404
                } else {
                    raw_main_status
                };
                if login_returning_from_challenge_masked
                    && !crate::domains::verify_routing::is_challenge_route_url(&verify_sm.target_url)
                    && (origin_committed || main_challenged || !loading)
                {
                    login_returning_from_challenge_masked = false;
                    let _ = native_call(
                        "setVerifyMask",
                        json!({ "visible": false, "dark": is_dark }),
                        2,
                    )
                    .await;
                }
                match crate::domains::verify_routing::decide_login_challenge_pivot(
                    &target,
                    &verify_sm.target_url,
                    true,
                    eff_status,
                    main_challenged,
                    login_pivoted_to_challenge,
                ) {
                    crate::domains::verify_routing::LoginChallengePivotAction::PivotToTier2Challenge => {
                        login_pivoted_to_challenge = true;
                        transport.challenge_responses = 0;
                        transport.first_challenge_at = None;
                        self.purge_challenged_clearance_before_challenge_nav(
                            initial_jar_clearances,
                        )
                        .await;
                        target = "https://linux.do/challenge".to_string();
                        verify_sm.target_url = target.clone();
                        leaving = self.next_nav_nonce();
                        self.stamp_leaving_nonce(&leaving).await;
                        check = make_login_check(&leaving);
                        emit_diag(
                            app,
                            "INFO",
                            "AUTH",
                            "SiteWindow",
                            "登录/授权页触发站点验证，已切换至 /challenge 签发完整会话票据",
                            Some(&format!("otp={is_otp_window}")),
                        );
                        native_call("navigate", json!({ "url": target }), 10).await?;
                        next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                        continue;
                    }
                    crate::domains::verify_routing::LoginChallengePivotAction::ReturnFromTier2ChallengeToLogin => {
                        login_returning_from_challenge_masked = true;
                        let _ = native_call(
                            "setVerifyMask",
                            json!({
                                "visible": true,
                                "dark": is_dark,
                                "originReached": true,
                                "message": "正在确认验证结果…"
                            }),
                            2,
                        )
                        .await;
                        let _ = self.sync_cookies_from_webkit(false).await;
                        target = original_user_target.clone();
                        verify_sm.target_url = target.clone();
                        verify_sm.saw_challenge = false;
                        verify_sm.challenge_active = false;
                        transport.challenge_responses = 0;
                        transport.first_challenge_at = None;
                        leaving = self.next_nav_nonce();
                        self.stamp_leaving_nonce(&leaving).await;
                        check = make_login_check(&leaving);
                        emit_diag(
                            app,
                            "INFO",
                            "AUTH",
                            "SiteWindow",
                            "/challenge 验证完成，正在返回登录/授权确认页",
                            Some(&format!("otp={is_otp_window}")),
                        );
                        native_call("navigate", json!({ "url": target }), 10).await?;
                        next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                        continue;
                    }
                    crate::domains::verify_routing::LoginChallengePivotAction::None => {}
                }
            }
            match verify_sm.step_main_frame_status(
                status["mainFrameStatus"].as_u64(),
                status["mainFrameChallenge"] == true,
                status["observedMainFrameChallenge"] == true,
                status["origin404"] == true,
                loading,
            ) {
                crate::domains::verify_routing::VerifyMainFrameAction::ArmBlockedPathCooldownAndRateLimit => {
                    if let Some(blocked_url) = challenged_reprobe_url.as_deref() {
                        let ms = self.arm_challenged_path_cooldown(app, blocked_url, None).await;
                        return Ok(SiteWindowResult::RateLimited(ms));
                    }
                    return Ok(SiteWindowResult::OriginReachedWithoutChallenge);
                }
                crate::domains::verify_routing::VerifyMainFrameAction::OriginReachedWithoutChallenge => {
                    if deferred_stage2_purge_on_origin404 && !closed {
                        deferred_stage2_purge_on_origin404 = false;
                        self.purge_challenged_clearance_before_challenge_nav(
                            initial_jar_clearances,
                        )
                        .await;
                        leaving = self.next_nav_nonce();
                        self.stamp_leaving_nonce(&leaving).await;
                        check = make_login_check(&leaving);
                        native_call("navigate", json!({ "url": "https://linux.do/challenge" }), 10)
                            .await?;
                        next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                        continue;
                    }
                    return Ok(SiteWindowResult::OriginReachedWithoutChallenge);
                }
                crate::domains::verify_routing::VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace => {
                    match self
                        .settle_post_challenge_origin_404_in_place(
                            app,
                            shown,
                            is_dark,
                            opened_instant(),
                            challenged_reprobe_url.as_deref(),
                            verify_sm.pre_verify_cf.as_deref(),
                            initial_jar_clearances,
                            had_unresolved_write,
                        )
                        .await?
                    {
                        InPlaceSettleOutcome::Completed(settled) => return Ok(settled),
                        InPlaceSettleOutcome::ResumePolling => {
                            #[cfg(not(any(target_os = "macos", target_os = "ios")))]
                            {
                                shown = false;
                            }
                            next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                            continue;
                        }
                        InPlaceSettleOutcome::TimedOutUnverified => {
                            // NEVER perform a secondary `navigate("https://linux.do/")` from `/challenge` 404:
                            // hide immediately while the mask is still welded and hand off to caller-side
                            // silent `/about` recovery + late-clearance salvage.
                            let _ = native_call("hide", json!({}), 5).await;
                            emit_diag(
                                app,
                                "WARN",
                                "AUTH",
                                "SiteWindow",
                                "/challenge 原地验票超时未见新票据，已直接收起验证窗交由后台恢复与抢救",
                                None,
                            );
                            return Ok(SiteWindowResult::Closed);
                        }
                    }
                }
                crate::domains::verify_routing::VerifyMainFrameAction::RedirectDeletedSubpathToRoot => {
                    if closed { return Ok(SiteWindowResult::Closed); }
                    if deferred_stage2_purge_on_origin404
                        && !verify_sm.saw_challenge
                        && crate::domains::verify_routing::is_challenge_route_url(&target)
                    {
                        // Windows WebView2 & Linux WebKitGTK report `mainFrameStatus = 404` on
                        // `/challenge` before DOM `origin404` is evaluated: run Stage-2 clearance
                        // purge and reload `/challenge` instead of bouncing to `/` unrotated.
                        deferred_stage2_purge_on_origin404 = false;
                        verify_sm.fallback_to_root_attempted = false;
                        verify_sm.target_url = "https://linux.do/challenge".to_string();
                        target = verify_sm.target_url.clone();
                        self.purge_challenged_clearance_before_challenge_nav(
                            initial_jar_clearances,
                        )
                        .await;
                        leaving = self.next_nav_nonce();
                        self.stamp_leaving_nonce(&leaving).await;
                        check = make_login_check(&leaving);
                        native_call("navigate", json!({ "url": target }), 10).await?;
                        next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                        continue;
                    }
                    target = verify_sm.target_url.clone();
                    self.inner.lock().unwrap().last_challenge_url = None;
                    leaving = self.next_nav_nonce();
                    self.stamp_leaving_nonce(&leaving).await;
                    check = make_login_check(&leaving);
                    emit_diag(app, "INFO", "AUTH", "SiteWindow", "验证子路径返回非挑战错误，自动回落论坛首页确认", None);
                    native_call("navigate", json!({ "url": target }), 10).await?;
                    next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                    continue;
                }
                crate::domains::verify_routing::VerifyMainFrameAction::ContinuePolling => {}
            }
            let cur_route_gen = self.bootstrap_route_generation.load(Ordering::Acquire);
            if cur_route_gen != initial_route.load(Ordering::Acquire) {
                // Re-anchor timing and rescue state when an OS/VPN route change happens mid-window
                // instead of locking `route_stable == false` for the rest of the 300s window.
                initial_route.store(cur_route_gen, Ordering::Release);
                opened_offset_ms.store(started.elapsed().as_millis() as u64, Ordering::Release);
                challenge_stall_start_ms.store(0, Ordering::Release);
                stall_warned.store(false, Ordering::Release);
                transport = VerificationTransport::default();
                rescue_emitted = false;
                widget_blocked_handled = false;
                loop_rescue_emitted = false;
            }
            let opened_at = opened_instant();
            let cur_tunnel = lindo_ech::proxy::challenge_tunnel_since(opened_at);
            let route_stable = initial_route.load(Ordering::Acquire) == self.bootstrap_route_generation.load(Ordering::Acquire);
            let ech_snap_for_rescue = crate::ech_desktop::current_snapshot();
            let is_force_direct_mode = ech_snap_for_rescue.mode.eq_ignore_ascii_case("ech_force_direct")
                || ech_snap_for_rescue.mode.eq_ignore_ascii_case("FORCE_DIRECT");
            let (_, typing_guard_now) = self.ui_typing_guard_state(now_epoch_ms());
            let last_pass_age_secs = if !ech_snap_for_rescue.active {
                self.challenge_loop_detector
                    .lock()
                    .unwrap()
                    .last_pass_age_secs(now_epoch_ms())
            } else {
                None
            };
            let rescue_trigger = if !closed
                && !rescue_emitted
                && !widget_blocked_handled
                && route_stable
                && (transport.broken_tunnel_fast(&status, cur_tunnel, opened_at.elapsed(), verify_sm.saw_challenge)
                    || transport.slow_direct_under_vpn_stall(
                        &status,
                        cur_tunnel,
                        opened_at.elapsed(),
                        verify_sm.saw_challenge,
                        is_force_direct_mode,
                        ech_snap_for_rescue.proxy_or_vpn_active,
                        ech_snap_for_rescue.active,
                        ech_snap_for_rescue.vpn_yielded,
                    ))
            {
                Some(crate::domains::verify_routing::RescueReason::WidgetBlocked)
            } else if !closed
                && !rescue_emitted
                && !loop_rescue_emitted
                && route_stable
                && (transport.challenge_looping(&status, opened_at.elapsed())
                    || crate::domains::verify_routing::should_offer_immediate_proxy_exit_lock_rescue(
                        ech_snap_for_rescue.supported,
                        ech_snap_for_rescue.active,
                        ech_snap_for_rescue.vpn_yielded,
                        ech_snap_for_rescue.proxy_or_vpn_active,
                        verify_sm.saw_challenge || status["mainFrameChallenge"] == true,
                        last_pass_age_secs,
                    ))
            {
                Some(crate::domains::verify_routing::RescueReason::ChallengeLoop)
            } else {
                None
            };
            if let Some(reason_enum) = rescue_trigger {
                let mut loop_egress = crate::ech_desktop::VerifyLoopEgressReport::default();
                if reason_enum == crate::domains::verify_routing::RescueReason::ChallengeLoop
                    && !ech_snap_for_rescue.active
                    && !is_force_direct_mode
                    && (ech_snap_for_rescue.proxy_or_vpn_active
                        || ech_snap_for_rescue.upstream_fake_ip)
                {
                    loop_egress =
                        crate::ech_desktop::escalate_or_inspect_verify_loop_egress().await;
                    if loop_egress.newly_healed_co_route && !dual_stack_co_route_reloaded {
                        dual_stack_co_route_reloaded = true;
                        emit_diag(
                            app,
                            "INFO",
                            "NET",
                            "CoRoute",
                            "检测到同节点双栈验证循环，已将验证码通道对齐至论坛同一代理出口并重新加载",
                            Some(&format!(
                                "mode={kind} responses={}",
                                transport.challenge_responses
                            )),
                        );
                        self.site_window_force_direct_reload
                            .fetch_add(1, Ordering::AcqRel);
                        self.verify_event_notify.notify_one();
                        continue;
                    }
                }
                let ech_snap = crate::ech_desktop::current_snapshot();
                let reason_str = match reason_enum {
                    crate::domains::verify_routing::RescueReason::WidgetBlocked => "widget_blocked",
                    crate::domains::verify_routing::RescueReason::ChallengeLoop => "challenge_loop",
                };
                match crate::domains::verify_routing::decide_rescue_banner_with_tried_modes(
                    reason_enum,
                    ech_snap.supported,
                    ech_snap.active,
                    &ech_snap.mode,
                    ech_snap.vpn_yielded,
                    ech_snap.proxy_or_vpn_active,
                    &tried_rescue_modes,
                ) {
                    crate::domains::verify_routing::RescueBannerDecision::SuppressEmptyBanner => {
                        if reason_enum == crate::domains::verify_routing::RescueReason::ChallengeLoop {
                            loop_rescue_emitted = true;
                        } else {
                            widget_blocked_handled = true;
                        }
                        emit_diag(
                            app,
                            "WARN",
                            "AUTH",
                            "SiteWindow",
                            "检测到验证码受阻（无可切换通道，已记录诊断）",
                            Some(&format!(
                                "mode={kind} reason={reason_str} echMode={} echActive={} stage={:?}",
                                ech_snap.mode,
                                ech_snap.active,
                                cur_tunnel.map(|(_, s)| s)
                            )),
                        );
                    }
                    crate::domains::verify_routing::RescueBannerDecision::Emit {
                        can_force_direct,
                        recommended_mode,
                        show_native_button,
                        ..
                    } => {
                        if !shown && !typing_guard_now {
                            show().await?;
                            shown = true;
                            force_reveal_pending = false;
                            if let Some(out) = panel_shown_out {
                                out.store(true, Ordering::Release);
                            }
                        }
                        if reason_enum == crate::domains::verify_routing::RescueReason::WidgetBlocked {
                            rescue_emitted = true;
                        } else {
                            loop_rescue_emitted = true;
                        }
                        let action_label = match recommended_mode {
                            Some("smart_auto") => "切换代理优先重试",
                            Some("system_default") => "跟随系统网络重试",
                            _ => "",
                        };
                        let egress_hint = if reason_enum
                            == crate::domains::verify_routing::RescueReason::ChallengeLoop
                            && recommended_mode.is_none()
                            && !ech_snap.vpn_yielded
                        {
                            crate::domains::verify_routing::describe_verify_loop_egress_issue(
                                loop_egress.dual_stack_split,
                                loop_egress.cross_route_split,
                            )
                        } else {
                            None
                        };
                        let _ = app.emit(
                            "lindo://site-window-rescue",
                            json!({
                                "visible": true,
                                "mode": kind,
                                "reason": reason_str,
                                "canForceDirect": can_force_direct,
                                "recommendedMode": recommended_mode,
                                "vpnYielded": ech_snap.vpn_yielded,
                                "proxyOrVpnActive": ech_snap.proxy_or_vpn_active,
                                "tunActive": ech_snap.tun_active,
                                "dualStackSplit": loop_egress.dual_stack_split,
                                "crossRouteSplit": loop_egress.cross_route_split,
                                "egressHint": egress_hint,
                            }),
                        );
                        let _ = native_call(
                            "setRescueButton",
                            json!({
                                "visible": show_native_button,
                                "login": needs_user,
                                "reason": reason_str,
                                "targetMode": recommended_mode,
                                "label": action_label,
                            }),
                            2,
                        )
                        .await;
                        let summary = match (reason_enum, recommended_mode) {
                            (crate::domains::verify_routing::RescueReason::WidgetBlocked, Some("ech_force_direct")) => {
                                "检测到验证码组件连接被阻断，已展示一键切换内置直连救援"
                            }
                            (crate::domains::verify_routing::RescueReason::WidgetBlocked, Some("smart_auto")) => {
                                "直连模式下验证码组件受阻，已展示一键切换代理优先救援"
                            }
                            (crate::domains::verify_routing::RescueReason::WidgetBlocked, Some("system_default")) => {
                                "直连模式下验证码组件受阻，已展示一键切换跟随系统网络救援"
                            }
                            (crate::domains::verify_routing::RescueReason::ChallengeLoop, Some("ech_force_direct")) => {
                                "检测到验证反复跳转循环，已提示切换内置直连重试"
                            }
                            (crate::domains::verify_routing::RescueReason::ChallengeLoop, Some("smart_auto")) => {
                                "检测到验证反复跳转循环，已提示切换代理优先重试"
                            }
                            (crate::domains::verify_routing::RescueReason::ChallengeLoop, Some("system_default")) => {
                                "检测到验证反复跳转循环，已提示切换跟随系统网络重试"
                            }
                            (crate::domains::verify_routing::RescueReason::ChallengeLoop, None) => {
                                "检测到验证反复循环或限流，已提示固定代理单节点并稍候重试"
                            }
                            (crate::domains::verify_routing::RescueReason::WidgetBlocked, None) => {
                                "检测到验证码加载较慢，已提示检查代理节点后刷新重试"
                            }
                            _ => "检测到验证受阻或反复跳转，已展示救援指引",
                        };
                        emit_diag(
                            app,
                            "WARN",
                            "AUTH",
                            "SiteWindow",
                            summary,
                            Some(&format!(
                                "mode={kind} reason={reason_str} echMode={} recommendedMode={:?} canForceDirect={can_force_direct} stage={:?} responses={}",
                                ech_snap.mode,
                                recommended_mode,
                                cur_tunnel.map(|(_, s)| s),
                                transport.challenge_responses
                            )),
                        );
                    }
                }
            }
            if rescue_emitted
                && !loop_rescue_emitted
                && (status["interactiveRequired"] == true || transport.interaction)
            {
                // Auto-dismiss an earlier slow-widget rescue banner once the real interactive
                // Turnstile checkbox renders on screen so it never sits above a working widget.
                rescue_emitted = false;
                widget_blocked_handled = true;
                let _ = app.emit(
                    "lindo://site-window-rescue",
                    json!({ "visible": false, "mode": kind }),
                );
                let _ = native_call("setRescueButton", json!({ "visible": false }), 2).await;
            }
            if !needs_user && route_stable
                && transport.stalled(&status, cur_tunnel, opened_at.elapsed())
            {
                report_observation("transport_stalled", &status, &Value::Null);
                return Ok(SiteWindowResult::TransportStalled);
            }
            if !closed
                && !shown
                && (force_reveal_pending
                    || crate::domains::verify_routing::should_reveal_verify_window(
                        effective_window_mode,
                        false,
                        status["interactiveRequired"] == true,
                        status["mainFrameChallenge"] == true || verify_sm.challenge_active,
                        effective_force_refresh,
                        typing_guard_now,
                        opened_at.elapsed().as_millis() as u64,
                    ))
            {
                show().await?;
                shown = true;
                force_reveal_pending = false;
                if let Some(out) = panel_shown_out {
                    out.store(true, Ordering::Release);
                }
                emit_diag(app, "INFO", "AUTH", "SiteWindow", "已展开站点确认窗口",
                    Some(&format!("elapsedMs={} challenge={} interactive={}",
                        opened_at.elapsed().as_millis(), verify_sm.saw_challenge, status["interactiveRequired"] == true)));
            }
            // Live fresh-clearance break-out for Turnstile loops ("Stuck looping?"):
            // Never interrupt a loading/pending document or the first Turnstile pass before
            // Turnstile finishes its natural post-clearance reload to Discourse origin (HTTP 200
            // or `/challenge` origin 404). Track when a fresh `cf_clearance` first appears while
            // settled and only break out once Cloudflare genuinely loops (`challenge_responses >= 2`)
            // or stalls idle past `LIVE_CLEARANCE_FIRST_PASS_GRACE_MS`.
            let on_challenge_route =
                crate::domains::verify_routing::is_challenge_route_url(&verify_sm.target_url);
            if !needs_user
                && crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                    effective_force_refresh,
                    had_unresolved_write,
                    verify_sm.challenge_route_attempted,
                )
            {
                *tier2_required_out = true;
            }
            let document_pending = status["documentPending"] == true;
            let main_frame_challenge_now = status["mainFrameChallenge"] == true;
            let can_poll_live_clearance = !loading
                && !document_pending
                && (on_challenge_route
                    || main_frame_challenge_now
                    || verify_sm.challenge_active
                    || transport.challenge_responses >= 2);
            if loading || document_pending {
                fresh_cf_observed_since = None;
            }
            if !needs_user
                && !closed
                && verify_sm.saw_challenge
                && can_poll_live_clearance
                && last_live_challenge_cookie_poll
                    .is_none_or(|t| t.elapsed() >= Duration::from_millis(750))
            {
                last_live_challenge_cookie_poll = Some(Instant::now());
                let clearances: Vec<String> =
                    native_call("cookies", json!({ "checkClearance": true }), 3)
                        .await
                        .ok()
                        .and_then(|val| {
                            val.get("cookies")?.as_array().map(|arr| {
                                arr.iter()
                                    .filter(|item| {
                                        item.get("name").and_then(|n| n.as_str())
                                            == Some("cf_clearance")
                                            && Self::is_forum_clearance(item)
                                    })
                                    .filter_map(|item| {
                                        item.get("value")?.as_str().map(str::to_string)
                                    })
                                    .collect()
                            })
                        })
                        .unwrap_or_default();
                if let crate::domains::verify_routing::LiveChallengeClearanceDecision::ProbeFreshClearance(
                    fresh_cf,
                ) = verify_sm.evaluate_live_challenge_clearance(
                    &clearances,
                    initial_jar_clearances,
                    &probed_failed_clearances,
                    |cf| self.cf_authority.lock().unwrap().is_challenged(cf),
                ) {
                    let observed_ms = match fresh_cf_observed_since.as_ref() {
                        Some((seen_cf, since)) if seen_cf == &fresh_cf => {
                            since.elapsed().as_millis() as u64
                        }
                        _ => {
                            fresh_cf_observed_since = Some((fresh_cf.clone(), Instant::now()));
                            0
                        }
                    };
                    if crate::domains::verify_routing::should_allow_live_clearance_breakout(
                        on_challenge_route,
                        loading,
                        document_pending,
                        main_frame_challenge_now,
                        verify_sm.challenge_active,
                        transport.challenge_responses,
                        Some(observed_ms),
                    ) {
                        let requires_tier2_live_probe =
                            crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                                effective_force_refresh,
                                had_unresolved_write,
                                verify_sm.challenge_route_attempted || on_challenge_route,
                            );
                        let csrf_owner = self.current_csrf_owner();
                        let live_probe_js = Self::build_clearance_origin_probe_js(
                            &csrf_owner,
                            requires_tier2_live_probe,
                            3_200,
                        );
                        if let Ok(probe_val) = native_call("evaluate", json!({ "script": live_probe_js }), 5).await {
                            let (on_origin, probe_ok, probe_status, probe_challenged) =
                                Self::interpret_clearance_origin_probe(
                                    &probe_val,
                                    requires_tier2_live_probe,
                                );
                            if on_origin && probe_ok {
                                // On non-`/challenge` routes where `/challenge` was NOT yet attempted,
                                // re-probe the originally blocked URL BEFORE hiding so a still-challenged
                                // endpoint escalates to `/challenge` instead of mis-triggering 30-60s cooldown.
                                if !verify_sm.challenge_route_attempted {
                                    if let Some(blocked_url) = challenged_reprobe_url
                                        .as_deref()
                                        .filter(|_| !challenged_path_reprobed)
                                    {
                                        match self
                                            .reprobe_challenged_path(app, blocked_url, false)
                                            .await
                                        {
                                            ReprobeChallengedPathOutcome::Complete => {
                                                challenged_path_reprobed = true;
                                            }
                                            ReprobeChallengedPathOutcome::AuthDenied { .. } => {
                                                challenged_path_reprobed = true;
                                                reprobe_auth_denied = true;
                                            }
                                            ReprobeChallengedPathOutcome::RateLimited(ms) => {
                                                return Ok(SiteWindowResult::RateLimited(ms));
                                            }
                                            ReprobeChallengedPathOutcome::EscalateToChallengeRoute {
                                                status: blocked_status,
                                            } => {
                                                verify_sm.on_escalate_to_challenge_route(true);
                                                *tier2_required_out = true;
                                                transport.challenge_responses = 0;
                                                transport.first_challenge_at = None;
                                                fresh_cf_observed_since = None;
                                                self.purge_challenged_clearance_before_challenge_nav(
                                                    initial_jar_clearances,
                                                )
                                                .await;
                                                target = verify_sm.target_url.clone();
                                                leaving = self.next_nav_nonce();
                                                self.stamp_leaving_nonce(&leaving).await;
                                                check = make_login_check(&leaving);
                                                emit_diag(
                                                    app,
                                                    "INFO",
                                                    "AUTH",
                                                    "SiteWindow",
                                                    "活体新票放行会话但原受阻接口仍受挑战，升级至 /challenge 触发验证",
                                                    Some(&format!("blockedStatus={blocked_status}")),
                                                );
                                                native_call("navigate", json!({ "url": target }), 10).await?;
                                                next_poll_delay =
                                                    Self::verify_poll_interval(true, false, needs_user);
                                                continue;
                                            }
                                        }
                                    }
                                }
                                emit_diag(
                                    app,
                                    "INFO",
                                    "AUTH",
                                    "SiteWindow",
                                    "验证窗口检测到新签发 cf_clearance 且 /session/csrf.json 已放行，触发兜底结束验证",
                                    Some(&format!(
                                        "panelShown={shown} elapsedMs={} status={probe_status} chlResponses={} freshObservedMs={observed_ms}",
                                        opened_instant().elapsed().as_millis(),
                                        transport.challenge_responses
                                    )),
                                );
                                let remaining_reprobe = challenged_reprobe_url
                                    .as_deref()
                                    .filter(|_| !challenged_path_reprobed);
                                if let InPlaceSettleOutcome::Completed(settled) = self
                                    .settle_post_challenge_origin_404_in_place_with_preconfirmed(
                                        app,
                                        shown,
                                        is_dark,
                                        opened_instant(),
                                        remaining_reprobe,
                                        verify_sm.pre_verify_cf.as_deref(),
                                        initial_jar_clearances,
                                        Some(fresh_cf.clone()),
                                        reprobe_auth_denied,
                                        had_unresolved_write,
                                    )
                                    .await?
                                {
                                    return Ok(settled);
                                }
                                probed_failed_clearances.insert(fresh_cf);
                                fresh_cf_observed_since = None;
                            } else {
                                match crate::domains::verify_routing::classify_live_clearance_probe_failure(
                                    true,
                                    on_origin,
                                    probe_status,
                                    probe_challenged,
                                    loading,
                                ) {
                                    crate::domains::verify_routing::LiveClearanceProbeFailureDisposition::BlacklistImmediately => {
                                        self.cf_authority
                                            .lock()
                                            .unwrap()
                                            .note_challenged(Some(&fresh_cf));
                                        probed_failed_clearances.insert(fresh_cf);
                                        fresh_cf_observed_since = None;
                                    }
                                    crate::domains::verify_routing::LiveClearanceProbeFailureDisposition::CountFailureAttempt => {
                                        let attempts = probed_clearance_attempts
                                            .entry(fresh_cf.clone())
                                            .or_insert(0);
                                        *attempts = attempts.saturating_add(1);
                                        if *attempts >= 2 {
                                            probed_failed_clearances.insert(fresh_cf);
                                            fresh_cf_observed_since = None;
                                        }
                                    }
                                    crate::domains::verify_routing::LiveClearanceProbeFailureDisposition::TransientNavigationIgnore => {}
                                }
                            }
                        }
                    }
                } else {
                    fresh_cf_observed_since = None;
                }
            }
            // Until the new document commits, WebKit can still return the previous
            // forum's DOM. Do not treat it as a completed login or verification.
            if Self::should_skip_verify_evaluate(&status, needs_user) {
                let pending = status["documentPending"] == true;
                report_observation(if pending { "awaiting_document" } else { "main_frame_blocked" }, &status, &Value::Null);
                verify_sm.challenge_active = !pending;
                next_poll_delay = Self::verify_poll_interval_for_state(loading || pending, origin_committed, needs_user, !pending);
                if !shown && !needs_user {
                    next_poll_delay = next_poll_delay.min(Duration::from_millis(150));
                }
                if closed { return Ok(SiteWindowResult::Closed); }
                continue;
            }
            next_poll_delay = Self::verify_poll_interval_for_state(loading, origin_committed, needs_user, verify_sm.challenge_active);
            if !shown && !needs_user {
                next_poll_delay = next_poll_delay.min(Duration::from_millis(150));
            }
            let page = match native_call("evaluate", json!({ "isolated": true, "script": check }), 5).await {
                Ok(page) => {
                    consecutive_eval_errors = 0;
                    page
                }
                Err(_) if closed => return Ok(SiteWindowResult::Closed),
                Err(_) if loading => continue,
                Err(error) => {
                    let recheck = native_call("status", json!({}), 3).await.ok();
                    if recheck.as_ref().is_some_and(|s| s["cancelled"] == true) {
                        return Ok(SiteWindowResult::Closed);
                    }
                    if recheck.as_ref().is_some_and(|s| s["loading"] == true) {
                        next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                        continue;
                    }
                    // Tolerate brief WebView2/WebKit navigation transitions where evaluate races a redirect.
                    consecutive_eval_errors = consecutive_eval_errors.saturating_add(1);
                    if consecutive_eval_errors < 5 {
                        next_poll_delay = Duration::from_millis(220);
                        continue;
                    }
                    return Err(error);
                }
            };
            let mut login_cookie_store: Option<Value> = None;
            if needs_user {
                report_observation(login_observation(&page), &status, &page);
                verify_sm.challenge_active = status["mainFrameChallenge"] == true
                    || matches!(page["state"].as_str(), Some("challenge"))
                    || page["challengePage"] == true;
                next_poll_delay = Self::verify_poll_interval_for_state(loading, origin_committed, true, verify_sm.challenge_active);
                if page["state"] != "ready" { identity_ready_since = None; }
                match page["state"].as_str() {
                    Some("ready") => {
                        let Some(profile) = Self::user_from_json(&page["user"]) else { continue; };
                        let unread = Self::login_unread(&page["user"]);
                        let Some(store) = self.commit_browser_login(app, profile, unread).await? else {
                            if identity_ready_since.get_or_insert_with(Instant::now).elapsed() >= Duration::from_secs(3) && !reported_cookie_wait {
                                reported_cookie_wait = true;
                                let _ = app.emit("lindo://auth-notice", "站点已识别账号，正在等待浏览器保存登录会话。");
                            }
                            continue;
                        };
                        login_cookie_store = Some(store);
                        self.inner
                            .lock()
                            .unwrap()
                            .session_auth
                            .note_login_committed(self.monotonic_ms());
                    }
                    other_state => match Self::decide_login_probe_recovery(
                        other_state,
                        is_otp_window,
                        page.get("rateLimitAttempt").is_some(),
                        login_fallback_to_login_attempted,
                        lookup_challenge_reloads,
                    ) {
                        LoginProbeRecoveryAction::Continue => continue,
                        LoginProbeRecoveryAction::NavigateToLoginInPlace { notice } => {
                            login_fallback_to_login_attempted = true;
                            target = "https://linux.do/login".to_string();
                            leaving = self.next_nav_nonce();
                            self.stamp_leaving_nonce(&leaving).await;
                            check = make_login_check(&leaving);
                            let _ = app.emit("lindo://auth-notice", notice);
                            emit_diag(
                                app,
                                "WARN",
                                "AUTH",
                                "SiteWindow",
                                "登录窗落地为游客态，保留已通过验证窗口并同窗跳转 /login",
                                Some(&format!("otp={is_otp_window}")),
                            );
                            native_call("navigate", json!({ "url": target }), 10).await?;
                            next_poll_delay = Self::verify_poll_interval(true, false, true);
                            continue;
                        }
                        LoginProbeRecoveryAction::ReloadInPlace { notice } => {
                            lookup_challenge_reloads = lookup_challenge_reloads.saturating_add(1);
                            let reload_target = if is_otp_window && !login_fallback_to_login_attempted {
                                "https://linux.do/"
                            } else {
                                "https://linux.do/login"
                            };
                            leaving = self.next_nav_nonce();
                            self.stamp_leaving_nonce(&leaving).await;
                            check = make_login_check(&leaving);
                            let _ = app.emit("lindo://auth-notice", notice);
                            emit_diag(
                                app,
                                "WARN",
                                "AUTH",
                                "SiteWindow",
                                "登录状态查询再次触发站点验证，保留窗口同窗重载继续确认",
                                Some(&format!("attempt={lookup_challenge_reloads}")),
                            );
                            native_call("navigate", json!({ "url": reload_target }), 10).await?;
                            next_poll_delay = Self::verify_poll_interval(true, false, true);
                            continue;
                        }
                        LoginProbeRecoveryAction::Fail(msg) => return Err(msg.into()),
                    },
                }
                let _ = native_call("hide", json!({ "keepActive": true }), 5).await;
            } else {
                let poll_step = Self::evaluate_verify_poll_step(&page, &status, closed, verify_sm.saw_challenge);
                let mut connection_result = poll_step.connection_result;
                verify_sm.saw_challenge = poll_step.saw_challenge;
                if !verify_sm.saw_challenge && (connection_result == Some(true) || page["origin404"] == true) {
                    if deferred_stage2_purge_on_origin404
                        && !closed
                        && crate::domains::verify_routing::is_challenge_route_url(&target)
                    {
                        // Windows WebView2 can expose DOM `origin404` during `ContentLoading` before
                        // `NavigationCompleted` populates `mainFrameStatus == 404`: enforce Stage-2
                        // clearance purge + `/challenge` reload instead of false-passing via GET csrf!
                        deferred_stage2_purge_on_origin404 = false;
                        self.purge_challenged_clearance_before_challenge_nav(
                            initial_jar_clearances,
                        )
                        .await;
                        leaving = self.next_nav_nonce();
                        self.stamp_leaving_nonce(&leaving).await;
                        check = make_login_check(&leaving);
                        native_call("navigate", json!({ "url": "https://linux.do/challenge" }), 10)
                            .await?;
                        next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                        continue;
                    }
                    // JSON API may have hit HTTP 429/403 `cf-mitigated: challenge` while the HTML page loaded
                    // HTTP 200 without Turnstile. Probe same-origin `/session/csrf.json` before giving up:
                    // - If JSON API is already healthy (200 JSON with csrf), complete cleanly so blocked feeds recover!
                    // - If JSON API is still challenged and `/challenge` was not yet visited, escalate once to `/challenge`.
                    let csrf_owner = self.current_csrf_owner();
                    let api_probe_js = format!(
                        r#"(async () => {{
                            const ctrl = new AbortController();
                            const t = setTimeout(() => ctrl.abort(), 3200);
                            try {{
                                const r = await fetch('https://linux.do/session/csrf.json', {{
                                    method: 'GET',
                                    credentials: 'include',
                                    cache: 'no-store',
                                    headers: {{ 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' }},
                                    signal: ctrl.signal
                                }});
                                const cf = (r.headers.get('cf-mitigated') || '').toLowerCase();
                                const ct = (r.headers.get('content-type') || '').toLowerCase();
                                const txt = await r.text();
                                let csrf = '';
                                if (txt && txt.trim().startsWith('{{')) {{
                                    try {{ csrf = String((JSON.parse(txt) || {{}}).csrf || ''); }} catch (_) {{}}
                                }}
                                const bodyChl = /cf-turnstile|challenges\.cloudflare\.com|_cf_chl_opt|Just a moment/i.test(txt);
                                const challenged = cf.includes('challenge') || ((r.status === 403 || r.status === 429 || r.status === 503) && (bodyChl || (r.status !== 429 && ct.includes('text/html'))));
                                if (!challenged && r.status >= 200 && r.status < 300 && csrf.length > 0) {{
                                    window.__lindoCsrfOwner = {owner};
                                    window.__lindoCsrf = csrf;
                                    window.__lindoIgnoreDomCsrf = false;
                                    window.__lindoCsrfCooldownUntil = 0;
                                }}
                                return {{ status: r.status, challenged, hasCsrf: csrf.length > 0,
                                    retryAfter: r.headers.get('retry-after'),
                                    rateLimitReset: r.headers.get('x-ratelimit-reset') || r.headers.get('ratelimit-reset') || r.headers.get('x-rate-limit-reset'),
                                    body: r.status === 429 && txt.trim().startsWith('{{') ? txt.slice(0, 4096) : '' }};
                            }} catch (_) {{
                                return {{ status: 0, challenged: false, hasCsrf: false }};
                            }} finally {{
                                clearTimeout(t);
                            }}
                        }})()"#,
                        owner = json!(csrf_owner)
                    );
                    let probe_res = native_call("evaluate", json!({ "script": api_probe_js }), 5)
                        .await
                        .unwrap_or(Value::Null);
                    let probe_status = probe_res["status"].as_u64().unwrap_or(0) as u16;
                    let probe_challenged = probe_res["challenged"] == true;
                    let probe_has_csrf = probe_res["hasCsrf"] == true;
                    let probe_wait = server_wait_hint(&probe_res, (now_epoch_ms() / 1000) as i64);
                    emit_diag(app, "INFO", "NETWORK", "SiteWindow", "验证窗口会话探测",
                        Some(&format!("status={probe_status} challenged={probe_challenged} hasCsrf={probe_has_csrf} wait={probe_wait:?}")));
                    if probe_status == 429 && (!probe_challenged || probe_wait.is_some()) {
                        let ms = probe_wait.map_or(4_000, |(ms, _)| ms);
                        self.inner.lock().unwrap().record_wait(Instant::now(), ms, false, false);
                        return Ok(SiteWindowResult::RateLimited(ms));
                    }
                    match decide_unchallenged_verify_origin_action(
                        probe_status,
                        probe_challenged,
                        probe_has_csrf,
                        verify_sm.challenge_route_attempted,
                    ) {
                        UnchallengedVerifyOriginDecision::CompleteAsHealthyApi
                            if (had_unresolved_write || effective_force_refresh)
                                && !verify_sm.challenge_route_attempted =>
                        {
                            verify_sm.on_escalate_to_challenge_route(false);
                            *tier2_required_out = true;
                            transport.challenge_responses = 0;
                            transport.first_challenge_at = None;
                            fresh_cf_observed_since = None;
                            self.purge_challenged_clearance_before_challenge_nav(
                                initial_jar_clearances,
                            )
                            .await;
                            target = verify_sm.target_url.clone();
                            leaving = self.next_nav_nonce();
                            self.stamp_leaving_nonce(&leaving).await;
                            check = make_login_check(&leaving);
                            emit_diag(
                                app,
                                "INFO",
                                "AUTH",
                                "SiteWindow",
                                "GET 会话探针免盾但存在未解决写挑战，升级至 /challenge 签发可写票据",
                                Some(&format!("probeStatus={probe_status}")),
                            );
                            native_call("navigate", json!({ "url": target }), 10).await?;
                            next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                            continue;
                        }
                        UnchallengedVerifyOriginDecision::CompleteAsHealthyApi => {
                            // P1-3: `/session/csrf.json` passing does not prove the read that was actually
                            // blocked passes. Re-probe it once:
                            // - 429 or still challenged after `/challenge` -> cool down instead of looping.
                            // - Non-429 hard challenge (403/503) before `/challenge` -> escalate once to `/challenge`.
                            if let Some(blocked_url) = challenged_reprobe_url.as_deref().filter(|_| !challenged_path_reprobed) {
                                match self
                                    .reprobe_challenged_path(app, blocked_url, verify_sm.challenge_route_attempted)
                                    .await
                                {
                                    ReprobeChallengedPathOutcome::Complete => {
                                        challenged_path_reprobed = true;
                                    }
                                    ReprobeChallengedPathOutcome::AuthDenied { .. } => {
                                        challenged_path_reprobed = true;
                                        reprobe_auth_denied = true;
                                    }
                                    ReprobeChallengedPathOutcome::RateLimited(ms) => {
                                        return Ok(SiteWindowResult::RateLimited(ms));
                                    }
                                    ReprobeChallengedPathOutcome::EscalateToChallengeRoute { status: blocked_status } => {
                                        verify_sm.on_escalate_to_challenge_route(true);
                                        *tier2_required_out = true;
                                        transport.challenge_responses = 0;
                                        transport.first_challenge_at = None;
                                        fresh_cf_observed_since = None;
                                        self.purge_challenged_clearance_before_challenge_nav(
                                            initial_jar_clearances,
                                        )
                                        .await;
                                        target = verify_sm.target_url.clone();
                                        leaving = self.next_nav_nonce();
                                        self.stamp_leaving_nonce(&leaving).await;
                                        check = make_login_check(&leaving);
                                        emit_diag(
                                            app,
                                            "INFO",
                                            "AUTH",
                                            "SiteWindow",
                                            "站点首页与会话探针免盾但原受阻接口仍受挑战，升级至 /challenge 触发验证",
                                            Some(&format!("blockedStatus={blocked_status}")),
                                        );
                                        native_call("navigate", json!({ "url": target }), 10).await?;
                                        next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                                        continue;
                                    }
                                }
                            }
                            self.reset_challenge_429_state();
                            connection_result = Some(true);
                            emit_diag(
                                app,
                                "INFO",
                                "AUTH",
                                "SiteWindow",
                                "站点 HTML 免盾直达且 JSON 会话探针已恢复放行",
                                Some(&format!("probeStatus={probe_status}")),
                            );
                        }
                        UnchallengedVerifyOriginDecision::EscalateToChallengeRoute => {
                            verify_sm.on_escalate_to_challenge_route(false);
                            *tier2_required_out = true;
                            transport.challenge_responses = 0;
                            transport.first_challenge_at = None;
                            fresh_cf_observed_since = None;
                            self.purge_challenged_clearance_before_challenge_nav(
                                initial_jar_clearances,
                            )
                            .await;
                            target = verify_sm.target_url.clone();
                            leaving = self.next_nav_nonce();
                            self.stamp_leaving_nonce(&leaving).await;
                            check = make_login_check(&leaving);
                            emit_diag(
                                app,
                                "INFO",
                                "AUTH",
                                "SiteWindow",
                                "HTML 页面免盾但 JSON 接口仍受挑战，升级至 /challenge 触发验证",
                                Some(&format!("probeStatus={probe_status}")),
                            );
                            native_call("navigate", json!({ "url": target }), 10).await?;
                            next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                            continue;
                        }
                        UnchallengedVerifyOriginDecision::ReportOriginWithoutChallenge => {
                            return Ok(SiteWindowResult::OriginReachedWithoutChallenge);
                        }
                    }
                }
                let observation = if connection_result == Some(true) && poll_step.observation == "awaiting_forum" {
                    "forum"
                } else {
                    poll_step.observation
                };
                report_observation(observation, &status, &Value::Null);
                transport.interaction |= observation == "widget";
                if !closed
                    && !shown
                    && observation == "widget"
                    && (force_reveal_pending
                        || crate::domains::verify_routing::should_reveal_verify_window(
                            effective_window_mode,
                            false,
                            true,
                            true,
                            effective_force_refresh,
                            typing_guard_now,
                            opened_instant().elapsed().as_millis() as u64,
                        ))
                {
                    show().await?;
                    shown = true;
                    force_reveal_pending = false;
                    if let Some(out) = panel_shown_out {
                        out.store(true, Ordering::Release);
                    }
                    emit_diag(app, "INFO", "AUTH", "SiteWindow", "已展开站点确认窗口",
                        Some(&format!("elapsedMs={} challenge={} widget=true", opened_instant().elapsed().as_millis(), verify_sm.saw_challenge)));
                }
                if connection_result == Some(true)
                    && !closed
                    && !crate::domains::verify_routing::is_challenge_route_url(&verify_sm.target_url)
                    && crate::domains::verify_routing::requires_tier2_clearance_confirmation(
                        effective_force_refresh,
                        had_unresolved_write,
                        verify_sm.challenge_route_attempted,
                    )
                {
                    // Guard against `/challenge` -> `/` root-fallback or mid-flight write challenges
                    // completing on a Tier-1 `/` HTML + `/session/csrf.json` cookie while Tier-2
                    // `/challenge` and `POST /posts.json` are still blocked at HTTP 403.
                    let csrf_owner = self.current_csrf_owner();
                    let tier2_check_js =
                        Self::build_clearance_origin_probe_js(&csrf_owner, true, 3_200);
                    let probe_val = native_call("evaluate", json!({ "script": tier2_check_js }), 5)
                        .await
                        .unwrap_or(Value::Null);
                    let (on_origin, tier2_ok, tier2_status, tier2_challenged) =
                        Self::interpret_clearance_origin_probe(&probe_val, true);
                    if !(on_origin && tier2_ok) {
                        if tier2_status == 429 {
                            return Ok(SiteWindowResult::RateLimited(
                                CHALLENGED_PATH_MIN_COOLDOWN_MS,
                            ));
                        }
                        if !verify_sm.challenge_route_attempted || !tier2_reentry_from_root_attempted
                        {
                            tier2_reentry_from_root_attempted = true;
                            verify_sm.on_escalate_to_challenge_route(false);
                            verify_sm.fallback_to_root_attempted = true;
                            *tier2_required_out = true;
                            transport.challenge_responses = 0;
                            transport.first_challenge_at = None;
                            fresh_cf_observed_since = None;
                            self.purge_challenged_clearance_before_challenge_nav(
                                initial_jar_clearances,
                            )
                            .await;
                            target = verify_sm.target_url.clone();
                            leaving = self.next_nav_nonce();
                            self.stamp_leaving_nonce(&leaving).await;
                            check = make_login_check(&leaving);
                            emit_diag(
                                app,
                                "INFO",
                                "AUTH",
                                "SiteWindow",
                                "论坛首页已放行但二阶写验证仍受阻，重新切回 /challenge 完成验证",
                                Some(&format!(
                                    "status={tier2_status} challenged={tier2_challenged}"
                                )),
                            );
                            native_call("navigate", json!({ "url": target }), 10).await?;
                            next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                            continue;
                        }
                        return Ok(SiteWindowResult::OriginReachedWithoutChallenge);
                    }
                }
                if connection_result == Some(true) {
                    // The manual interaction is finished. A separate account check can take seconds.
                    native_call("hide", json!({}), 5).await?;
                    emit_diag(app, "INFO", "AUTH", "SiteWindow", "站点已返回论坛页面",
                        Some(&format!("panelShown={shown} elapsedMs={}", opened_instant().elapsed().as_millis())));
                }
                // Only probe guest-session expiry AFTER verification reached a real forum document
                // (never block the verification loop up to 40s while a Turnstile widget is still active,
                // and skip for pure User-Api-Key sessions where the browser legitimately has no `_t`).
                if !guest_checked
                    && connection_result == Some(true)
                    && (page["guest"] == true || reprobe_auth_denied)
                    && !self.is_pure_host_user_api_key_session()
                {
                    guest_checked = true;
                    // Never expire on a Turnstile-redirect guest document before ensuring `_t` is actually seeded
                    // and propagated in WKHTTPCookieStore (fixes false logout on cold-start / build switches).
                    // Only wait 800ms if `setCookies` actually wrote a missing `_t` during this probe.
                    if self.state.lock().unwrap().current_user.is_some()
                        && self.seed_session_verified_for_session_probe().await.unwrap_or(false)
                    {
                        tokio::time::sleep(Duration::from_millis(800)).await;
                    }
                    let generation = self.session_generation.load(Ordering::Acquire);
                    let navigation = self.nav_nonce_seq.load(Ordering::Acquire);
                    let mut obs = self
                        .observe_guest_session_detailed(app, generation, navigation, true, false)
                        .await;
                    // Only retry once after 1.2s when `observe_guest_session_detailed` was genuinely
                    // `Inconclusive` (e.g. transient 429) — NEVER retry or emit `needed: true` when
                    // `/session/current.json` confirmed `Authenticated`!
                    if matches!(obs, GuestSessionObservation::Inconclusive)
                        && reprobe_auth_denied
                        && self.passive_identity(generation, navigation).is_some()
                    {
                        tokio::time::sleep(Duration::from_millis(1200)).await;
                        if self.passive_identity(generation, navigation).is_some() {
                            obs = self
                                .observe_guest_session_detailed(app, generation, navigation, true, false)
                                .await;
                        }
                    }
                    match obs {
                        GuestSessionObservation::ConfirmedGuest(guest) => {
                            return Ok(SiteWindowResult::SessionExpired(guest));
                        }
                        GuestSessionObservation::Authenticated => {}
                        GuestSessionObservation::Inconclusive => {
                            if reprobe_auth_denied {
                                if let Some((username, _)) = self.passive_identity(generation, navigation) {
                                    let _ = app.emit(
                                        "lindo://session-login-hint",
                                        json!({ "username": username, "needed": true }),
                                    );
                                }
                            }
                        }
                    }
                }
                verify_sm.challenge_active = poll_step.challenge_active;
                if verify_sm.challenge_active && !loading {
                    verify_sm.settled_subpath_non_forum_ticks = 0;
                    next_poll_delay = Self::verify_poll_interval_for_state(false, origin_committed, false, true);
                } else {
                    let observed_dom_url = status["url"]
                        .as_str()
                        .map(str::trim)
                        .filter(|u| u.starts_with("https://linux.do"));
                    verify_sm.target_url = observed_dom_url
                        .map(str::to_string)
                        .unwrap_or_else(|| target.clone());
                    match verify_sm.step_settled_non_forum_dom(
                        status["mainFrameStatus"]
                            .as_u64()
                            .and_then(|s| u16::try_from(s).ok()),
                        loading,
                        closed,
                        page.is_object(),
                        page["forum"] == true,
                        page["challenge"] == true,
                        page["origin404"] == true,
                    ) {
                        crate::domains::verify_routing::VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace => {
                            match self
                                .settle_post_challenge_origin_404_in_place(
                                    app,
                                    shown,
                                    is_dark,
                                    opened_instant(),
                                    challenged_reprobe_url.as_deref(),
                                    verify_sm.pre_verify_cf.as_deref(),
                                    initial_jar_clearances,
                                    had_unresolved_write,
                                )
                                .await?
                            {
                                InPlaceSettleOutcome::Completed(settled) => return Ok(settled),
                                InPlaceSettleOutcome::ResumePolling => {
                                    #[cfg(not(any(target_os = "macos", target_os = "ios")))]
                                    {
                                        shown = false;
                                    }
                                    next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                                    continue;
                                }
                                InPlaceSettleOutcome::TimedOutUnverified => {
                                    let _ = native_call("hide", json!({}), 5).await;
                                    emit_diag(
                                        app,
                                        "WARN",
                                        "AUTH",
                                        "SiteWindow",
                                        "/challenge 原地验票超时未见新票据，已直接收起验证窗交由后台恢复与抢救",
                                        None,
                                    );
                                    return Ok(SiteWindowResult::Closed);
                                }
                            }
                        }
                        crate::domains::verify_routing::VerifyMainFrameAction::RedirectDeletedSubpathToRoot => {
                            if deferred_stage2_purge_on_origin404
                                && !closed
                                && !verify_sm.saw_challenge
                                && crate::domains::verify_routing::is_challenge_route_url(&target)
                            {
                                deferred_stage2_purge_on_origin404 = false;
                                verify_sm.fallback_to_root_attempted = false;
                                verify_sm.target_url = "https://linux.do/challenge".to_string();
                                target = verify_sm.target_url.clone();
                                self.purge_challenged_clearance_before_challenge_nav(
                                    initial_jar_clearances,
                                )
                                .await;
                                leaving = self.next_nav_nonce();
                                self.stamp_leaving_nonce(&leaving).await;
                                check = make_login_check(&leaving);
                                native_call("navigate", json!({ "url": target }), 10).await?;
                                next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                                continue;
                            }
                            target = verify_sm.target_url.clone();
                            self.inner.lock().unwrap().last_challenge_url = None;
                            leaving = self.next_nav_nonce();
                            self.stamp_leaving_nonce(&leaving).await;
                            check = make_login_check(&leaving);
                            emit_diag(app, "INFO", "AUTH", "SiteWindow", "验证子路径未进入常规论坛文档，回落首页确认", None);
                            native_call("navigate", json!({ "url": target }), 10).await?;
                            next_poll_delay = Self::verify_poll_interval(true, false, needs_user);
                            continue;
                        }
                        _ => {}
                    }
                }
                // Even after a close, inspect the current document once. A forum page may
                // already be ready on the first poll, without an intermediate challenge.
                match connection_result {
                    Some(true) => (),
                    Some(false) => return Ok(SiteWindowResult::Closed),
                    None => continue,
                }
            }
            let mut post_login_page_finished = !loading;
            if needs_user && loading {
                // Login dialog is already visually hidden (`keepActive: true`); give Discourse's
                // `<script defer>` bootstrap a bounded pre-handoff window to finish loading before
                // releasing `nav_lock` and emitting `state-updated` (prevents startup XHR bursts
                // from racing initial bundle execution while keeping modal close instant).
                let pre_handoff_deadline = Instant::now() + Duration::from_millis(2_000);
                while Instant::now() < pre_handoff_deadline {
                    tokio::time::sleep(Duration::from_millis(120)).await;
                    match native_call("status", json!({}), 2).await {
                        Ok(st) if st["loading"] != true && st["documentPending"] != true => {
                            post_login_page_finished = true;
                            break;
                        }
                        Ok(st) if st["cancelled"] == true => break,
                        _ => {}
                    }
                }
            }
            let window_id = uuid::Uuid::new_v4().to_string();
            let csrf_owner = self.current_csrf_owner();
            // For login (`needs_user == true`), NEVER execute `NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS`
            // (`window.stop()` + `<script>` removal) or drop WebView2 to low-memory immediately:
            // keep the hidden authenticated document alive for `SessionAuthStateMachine::evaluate_post_login_settle_tick`
            // so `initializers/fingerprint` and `_rt` rotation complete without server session revocation.
            let finalize_js = Self::build_post_verify_finalize_script(&window_id, &csrf_owner, !needs_user);
            if let Ok(fin) = native_call("evaluate", json!({ "script": finalize_js }), 4).await {
                if let Some(mb_cfg) = fin.get("mbConfig").filter(|v| !v.is_null()) {
                    self.apply_dom_message_bus_config(mb_cfg);
                }
            }
            if !needs_user {
                Self::park_hidden_bridge_frame().await;
            }
            let cookies_val = if let Some(store) = login_cookie_store {
                store
            } else {
                let (_, snapshot) = self
                    .sync_cookies_from_webkit_verified_with_snapshot(false, verify_sm.saw_challenge)
                    .await?;
                snapshot
            };
            let baseline_rt = if needs_user {
                Self::extract_forum_cookie_value(&cookies_val, "_rt")
            } else {
                String::new()
            };
            let cookies = reply_cookie_digests(&cookies_val);
            let current_gen = self.session_generation.load(Ordering::Acquire);
            self.apply_verified_site_window_cooldown_reset(needs_user, verify_sm.saw_challenge);
            self.clear_reading_sync_challenge_state(Some(app));
            {
                let mut rt = self.inner.lock().unwrap();
                rt.origin_ready = true;
                rt.bootstrap_challenged = false;
                rt.cf_attention_notified = false;
                rt.bg_challenge_until = None;
                rt.last_challenge_url = None;
                rt.message_bus.on_verify_passed();
                rt.last_user_window = Some(ReplySessionSnapshot {
                    window: window_id,
                    generation: current_gen,
                    cookies,
                });
                if needs_user {
                    rt.pending_post_login_settle =
                        Some((current_gen, baseline_rt, post_login_page_finished));
                }
            }
            let _ = app.emit("lindo://cf-attention-needed", false);
            emit_diag(app, "INFO", "AUTH", "SiteWindow", "站点页面已就绪，将继续使用当前 WebView", None);
            return Ok(SiteWindowResult::Completed);
        }
        emit_diag(app, "WARN", "AUTH", "SiteWindow", "站点窗口等待超时",
            Some(&format!("mode={kind} elapsedMs={}", opened_instant().elapsed().as_millis())));
        if identity_ready_since.is_some() {
            return Err("站点已识别账号，但浏览器尚未保存登录会话，请重新打开登录".into());
        }
        Ok(SiteWindowResult::Closed)
    }

    /// Settles a post-Turnstile `/challenge` non-challenge 404 in-place (aligned with Android
    /// `handleChallengeRoute404`): keeps `challengeOriginReached == YES` mask welded shut without
    /// any secondary `navigate("https://linux.do/")`, polls the native CookieStore until fresh
    /// unchallenged `cf_clearance` lands (typically 100–300 ms), hides the window immediately,
    /// persists cookies, and silently restores the hidden bridge frame to `/about` in the background.
    #[allow(clippy::too_many_arguments)]
    pub(super) async fn settle_post_challenge_origin_404_in_place(
        &self,
        app: &CoreHostHandle,
        shown: bool,
        is_dark: bool,
        opened_at: Instant,
        challenged_reprobe_url: Option<&str>,
        pre_verify_cf: Option<&str>,
        initial_jar_clearances: &std::collections::HashSet<String>,
        had_unresolved_write: bool,
    ) -> Result<InPlaceSettleOutcome, String> {
        self.settle_post_challenge_origin_404_in_place_with_preconfirmed(
            app,
            shown,
            is_dark,
            opened_at,
            challenged_reprobe_url,
            pre_verify_cf,
            initial_jar_clearances,
            None,
            false,
            had_unresolved_write,
        )
        .await
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) async fn settle_post_challenge_origin_404_in_place_with_preconfirmed(
        &self,
        app: &CoreHostHandle,
        shown: bool,
        is_dark: bool,
        opened_at: Instant,
        challenged_reprobe_url: Option<&str>,
        pre_verify_cf: Option<&str>,
        initial_jar_clearances: &std::collections::HashSet<String>,
        preconfirmed_fresh_cf: Option<String>,
        preconfirmed_reprobe_auth_denied: bool,
        had_unresolved_write: bool,
    ) -> Result<InPlaceSettleOutcome, String> {
        let bypass_challenge_rechallenge_guard = preconfirmed_fresh_cf.is_some();
        let sm = crate::domains::verify_routing::VerifySessionStateMachine::new(
            "https://linux.do/challenge",
            false,
            true,
            pre_verify_cf.map(str::to_string),
        );
        if shown {
            // Keeps Apple native mask welded and lets Windows/Linux bridges conceal the 404 document
            // natively without injecting DOM or resetting in-flight challenge state.
            let _ = native_call(
                "setVerifyMask",
                json!({
                    "visible": true,
                    "dark": is_dark,
                    "originReached": true,
                    "message": "正在确认验证结果…"
                }),
                2,
            )
            .await;
        }
        let entry_snap = self.capture_session_sync_snapshot();
        let poll_started = Instant::now();
        let mut verified = preconfirmed_fresh_cf.is_some();
        let mut verified_without_rotation = false;
        let mut latest_csrf_probe_healthy = preconfirmed_fresh_cf.is_some();
        let mut matched_fresh_cf: Option<String> = preconfirmed_fresh_cf;
        // B8: NEVER seed `last_observed_browser_cf` from `pre_verify_cf` — a force-refresh
        // verification already purged the old ticket and must never resurrect it if absent from jar.
        let mut last_observed_browser_cf: Option<String> = None;
        let mut csrf_fallback_attempts: u8 = 0;
        let mut last_csrf_probe_at_ms: u64 = 0;
        while !verified && poll_started.elapsed() < Duration::from_millis(3_200) {
            match native_call("status", json!({}), 3).await {
                Ok(st) => {
                    if st["cancelled"] == true {
                        return Ok(InPlaceSettleOutcome::Completed(SiteWindowResult::Closed));
                    }
                    if st["mainFrameChallenge"] == true
                        || st["interactiveRequired"] == true
                        || matches!(st["mainFrameStatus"].as_u64(), Some(403 | 429 | 503))
                    {
                        if shown {
                            let _ = native_call(
                                "setVerifyMask",
                                json!({ "visible": false, "dark": is_dark }),
                                2,
                            )
                            .await;
                        }
                        return Ok(InPlaceSettleOutcome::ResumePolling);
                    }
                }
                Err(_) => {
                    // Fail-closed: do not advance settle while native status is unreachable.
                    tokio::time::sleep(Duration::from_millis(100)).await;
                    continue;
                }
            }
            let clearances: Vec<String> = native_call("cookies", json!({ "checkClearance": true }), 4)
                .await
                .ok()
                .and_then(|val| {
                    val.get("cookies")?.as_array().map(|arr| {
                        arr.iter()
                            .filter(|item| {
                                item.get("name").and_then(|n| n.as_str()) == Some("cf_clearance")
                                    && Self::is_forum_clearance(item)
                            })
                            .filter_map(|item| item.get("value")?.as_str().map(str::to_string))
                            .collect()
                    })
                })
                .unwrap_or_default();
            if let Some(last_cf) = clearances
                .iter()
                .rev()
                .map(|s| s.trim())
                .find(|s| !s.is_empty())
            {
                last_observed_browser_cf = Some(last_cf.to_string());
            }
            let elapsed_ms = poll_started.elapsed().as_millis() as u64;
            let decision = sm.evaluate_in_place_clearance_poll(
                &clearances,
                |cf| initial_jar_clearances.contains(cf) || self.cf_authority.lock().unwrap().is_challenged(cf),
                None,
                elapsed_ms,
                1_200,
            );
            match decision {
                crate::domains::verify_routing::InPlaceClearanceDecision::VerifiedFreshClearance(fresh_cf) => {
                    verified = true;
                    matched_fresh_cf = Some(fresh_cf);
                    break;
                }
                crate::domains::verify_routing::InPlaceClearanceDecision::NeedOriginCsrfFallbackProbe
                    if csrf_fallback_attempts < 2
                        && (csrf_fallback_attempts == 0
                            || elapsed_ms.saturating_sub(last_csrf_probe_at_ms) >= 1_100) =>
                {
                    csrf_fallback_attempts += 1;
                    last_csrf_probe_at_ms = elapsed_ms;
                    let probe_js = r#"(async () => {
                        if (location.origin !== 'https://linux.do') return false;
                        const ctrl = new AbortController();
                        const t = setTimeout(() => ctrl.abort(), 2200);
                        try {
                            const r = await fetch('https://linux.do/session/csrf.json', {
                                method: 'GET',
                                credentials: 'include',
                                cache: 'no-store',
                                headers: { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' },
                                signal: ctrl.signal
                            });
                            const cf = (r.headers.get('cf-mitigated') || '').toLowerCase();
                            const txt = await r.text();
                            let csrf = '';
                            if (txt && txt.trim().startsWith('{')) {
                                try { csrf = String((JSON.parse(txt) || {}).csrf || ''); } catch (_) {}
                            }
                            return !cf.includes('challenge') && r.status >= 200 && r.status < 300 && csrf.length > 0;
                        } catch (_) {
                            return false;
                        } finally {
                            clearTimeout(t);
                        }
                    })()"#;
                    // Keep the full 3.2s cookie-store polling budget so slow (1.2s–3.2s) `cf_clearance`
                    // rotation is still captured, while recording whether the origin `/session/csrf.json`
                    // probe confirmed a clean non-challenged 200 (Cloudflare `__cf_bm`/IP pass without
                    // rotating `cf_clearance`).
                    let probe_ok = native_call("evaluate", json!({ "script": probe_js }), 4)
                        .await
                        .ok()
                        .and_then(|v| v.as_bool())
                        .unwrap_or(false);
                    latest_csrf_probe_healthy = probe_ok;
                }
                _ => {}
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        if !verified {
            // D2/M1: Inherit `entry_snap` and suppress duplicate persist emit on salvage sync too.
            let Ok((_, _snap)) = self
                .sync_cookies_from_webkit_with_emit_and_snap(
                    false,
                    false,
                    None,
                    false,
                    false,
                    Some(entry_snap.clone()),
                )
                .await
            else {
                if shown {
                    let _ = native_call("setVerifyMask", json!({ "visible": false, "dark": is_dark }), 2).await;
                }
                return Ok(InPlaceSettleOutcome::TimedOutUnverified);
            };
            let synced_cf = {
                let raw = self.state.lock().unwrap().raw_cookies.clone();
                Self::parse_cookie_map(&raw).remove("cf_clearance")
            };
            let post_challenged = synced_cf.as_deref().is_some_and(|cf| {
                initial_jar_clearances.contains(cf)
                    || self.cf_authority.lock().unwrap().is_challenged(cf)
            });
            if Self::should_salvage_closed_verification_clearance(
                true,
                true,
                sm.pre_verify_cf.as_deref(),
                synced_cf.as_deref(),
                post_challenged,
            ) {
                matched_fresh_cf = synced_cf;
            } else if latest_csrf_probe_healthy
                && matches!(
                    sm.evaluate_in_place_clearance_poll(&[], |_| true, Some(true), 3_200, 1_200),
                    crate::domains::verify_routing::InPlaceClearanceDecision::VerifiedHealthyOriginWithoutRotation
                )
            {
                verified_without_rotation = true;
            } else {
                if shown {
                    let _ = native_call("setVerifyMask", json!({ "visible": false, "dark": is_dark }), 2).await;
                }
                return Ok(InPlaceSettleOutcome::TimedOutUnverified);
            }
        }

        // 1. Sync freshly minted cookies WITHOUT clearing `challenged_values` and WITHOUT emitting a
        //    duplicate persist event so Step 3 emits exactly one authoritative verified persist payload.
        let cookies_val = match self
            .sync_cookies_from_webkit_with_emit_and_snap(
                false,
                true,
                matched_fresh_cf.as_deref(),
                false,
                false,
                Some(entry_snap.clone()),
            )
            .await
        {
            Ok((_, val)) => val,
            Err(err) => {
                if shown {
                    let _ = native_call("setVerifyMask", json!({ "visible": false, "dark": is_dark }), 2).await;
                }
                return Err(err);
            }
        };
        let live_jar_cfs: std::collections::HashSet<String> = cookies_val
            .get("cookies")
            .and_then(|c| c.as_array())
            .map(|arr| {
                arr.iter()
                    .filter(|item| {
                        item.get("name").and_then(|n| n.as_str()) == Some("cf_clearance")
                            && Self::is_forum_clearance(item)
                    })
                    .filter_map(|item| item.get("value")?.as_str())
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
                    .collect()
            })
            .unwrap_or_default();
        let persisted_cf = {
            let raw = self.state.lock().unwrap().raw_cookies.clone();
            Self::parse_cookie_map(&raw).remove("cf_clearance")
        };
        let validated_cf = persisted_cf.filter(|cf| {
            let is_fresh = matched_fresh_cf.as_deref() == Some(cf.as_str())
                || !initial_jar_clearances.contains(cf.as_str());
            is_fresh && !self.cf_authority.lock().unwrap().is_challenged(cf.as_str())
        });
        if validated_cf.is_none() && !verified_without_rotation {
            if shown {
                let _ = native_call("setVerifyMask", json!({ "visible": false, "dark": is_dark }), 2).await;
            }
            return Ok(InPlaceSettleOutcome::TimedOutUnverified);
        }

        // 2. Final post-sync, pre-hide status check (closes sync-window TOCTOU & fail-closed on Err)
        //    so a second Turnstile challenge arriving during cookie sync is NEVER truncated by hide.
        //    When `bypass_challenge_rechallenge_guard` is true, `/session/csrf.json` ALREADY confirmed
        //    live 200 JSON API access with the newly minted `cf_clearance` while `/challenge` itself
        //    was stuck looping 403, so we intentionally break out of `/challenge` here.
        if !bypass_challenge_rechallenge_guard {
            match native_call("status", json!({}), 2).await {
                Ok(st) => {
                    if st["cancelled"] == true {
                        return Ok(InPlaceSettleOutcome::Completed(SiteWindowResult::Closed));
                    }
                    if st["mainFrameChallenge"] == true
                        || st["interactiveRequired"] == true
                        || matches!(st["mainFrameStatus"].as_u64(), Some(403 | 429 | 503))
                    {
                        if shown {
                            let _ = native_call("setVerifyMask", json!({ "visible": false, "dark": is_dark }), 2).await;
                        }
                        return Ok(InPlaceSettleOutcome::ResumePolling);
                    }
                }
                Err(_) => {
                    if shown {
                        let _ = native_call("setVerifyMask", json!({ "visible": false, "dark": is_dark }), 2).await;
                    }
                    return Ok(InPlaceSettleOutcome::ResumePolling);
                }
            }
        }

        // 3. Commit the validated fresh clearance (gating `cf_authority` mutation INSIDE the
        //    atomic `state.lock()` snapshot check, preserving original issue timestamps and
        //    unrelated poisoned tickets), and persist asynchronously (ONE authoritative emit).
        let now_ms = now_epoch_ms();
        let mut persist_state_snap: Option<PersistedState> = None;
        let mut persist_cookie_event: Option<Value> = None;
        if let Some(confirmed_fresh_cf) = validated_cf {
            let mut st = self.state.lock().unwrap();
            if self.matches_session_sync_snapshot(&st, &entry_snap) {
                let effective_ts = {
                    let mut auth = self.cf_authority.lock().unwrap();
                    auth.commit_verified_clearance(&confirmed_fresh_cf, now_ms);
                    auth.updated_at_ms
                };
                st.cf_clearance_updated_at_ms = if effective_ts > 0 { effective_ts } else { now_ms };
                if crate::legacy::is_host_managed_encrypted_storage() {
                    let cmap = Self::parse_cookie_map(&st.raw_cookies);
                    persist_cookie_event = Some(json!({
                        "rawCookies": st.raw_cookies,
                        "hasT": cmap.get("_t").is_some_and(|v| !v.trim().is_empty()) && st.current_user.is_some(),
                        "hasCfClearance": cmap.get("cf_clearance").is_some_and(|v| !v.trim().is_empty()),
                        "verifiedClearance": true,
                        "verifiedWithoutRotation": false,
                        "cfClearanceUpdatedAtMs": st.cf_clearance_updated_at_ms,
                        "sessionGeneration": entry_snap.host_gen.unwrap_or(entry_snap.rust_gen),
                        "rustSessionGeneration": entry_snap.rust_gen,
                        "username": st.current_user.as_ref().map(|u| u.username.clone()),
                        "isLoggedIn": st.current_user.is_some(),
                    }));
                } else {
                    persist_state_snap = Some(st.clone());
                }
            }
        } else if verified_without_rotation {
            // When `had_unresolved_write` was true at verify start, `GET /session/csrf.json` 200
            // on an unrotated old `cf_clearance` does NOT prove Cloudflare's POST WAF accepts it —
            // NEVER whitewash an unrotated old cookie via `rehabilitate_verified_without_rotation`!
            if had_unresolved_write
                && (!live_jar_cfs.is_empty() || last_observed_browser_cf.is_some())
            {
                if shown {
                    let _ = native_call(
                        "setVerifyMask",
                        json!({ "visible": false, "dark": is_dark }),
                        2,
                    )
                    .await;
                }
                return Ok(InPlaceSettleOutcome::TimedOutUnverified);
            }
            // B8: Never resurrect a purged cf_clearance — only rehabilitate a ticket verified
            // to still exist in the live browser CookieStore jar (`live_jar_cfs`), and never
            // when `had_unresolved_write` was true.
            let mut st = self.state.lock().unwrap();
            if self.matches_session_sync_snapshot(&st, &entry_snap) {
                let existing_cf = if had_unresolved_write {
                    None
                } else {
                    Self::parse_cookie_map(&st.raw_cookies)
                        .remove("cf_clearance")
                        .map(|v| v.trim().to_string())
                        .filter(|v| !v.is_empty() && live_jar_cfs.contains(v))
                        .or_else(|| last_observed_browser_cf.filter(|v| live_jar_cfs.contains(v)))
                };
                if let Some(existing_cf) = existing_cf {
                    let effective_ts = {
                        let mut auth = self.cf_authority.lock().unwrap();
                        auth.rehabilitate_verified_without_rotation(&existing_cf, now_ms);
                        auth.updated_at_ms
                    };
                    // Restore `cf_clearance` into `st.raw_cookies` if Step 1 omitted it while blacklisted.
                    let mut rebuilt_pairs: Vec<String> = st
                        .raw_cookies
                        .split(';')
                        .map(str::trim)
                        .filter(|seg| {
                            !seg.is_empty()
                                && !seg
                                    .split_once('=')
                                    .is_some_and(|(k, _)| k.trim() == "cf_clearance")
                        })
                        .map(str::to_string)
                        .collect();
                    rebuilt_pairs.push(format!("cf_clearance={existing_cf}"));
                    st.raw_cookies = rebuilt_pairs.join("; ");
                    st.cf_clearance_updated_at_ms = if effective_ts > 0 { effective_ts } else { now_ms };
                    if crate::legacy::is_host_managed_encrypted_storage() {
                        let cmap = Self::parse_cookie_map(&st.raw_cookies);
                        persist_cookie_event = Some(json!({
                            "rawCookies": st.raw_cookies,
                            "hasT": cmap.get("_t").is_some_and(|v| !v.trim().is_empty()) && st.current_user.is_some(),
                            "hasCfClearance": true,
                            "verifiedClearance": true,
                            "verifiedWithoutRotation": true,
                            "cfClearanceUpdatedAtMs": st.cf_clearance_updated_at_ms,
                            "sessionGeneration": entry_snap.host_gen.unwrap_or(entry_snap.rust_gen),
                            "rustSessionGeneration": entry_snap.rust_gen,
                            "username": st.current_user.as_ref().map(|u| u.username.clone()),
                            "isLoggedIn": st.current_user.is_some(),
                        }));
                    } else {
                        persist_state_snap = Some(st.clone());
                    }
                } else {
                    self.cf_authority.lock().unwrap().mark_rotation_open();
                }
            }
        }
        if let Some(snapshot_state) = persist_state_snap {
            spawn_async(async move {
                let _ = tokio::task::spawn_blocking(move || save_state(&snapshot_state)).await;
            });
        }
        if let Some(payload) = persist_cookie_event {
            let still_matches = {
                let st = self.state.lock().unwrap();
                self.matches_session_sync_snapshot(&st, &entry_snap)
            };
            if still_matches {
                let _ = app.emit("lindo://persist-session-cookies", payload);
            }
        }
        let window_id = uuid::Uuid::new_v4().to_string();
        let cookies = reply_cookie_digests(&cookies_val);
        self.clear_reading_sync_challenge_state(Some(app));
        {
            let mut rt = self.inner.lock().unwrap();
            rt.bootstrap_challenged = false;
            rt.cf_attention_notified = false;
            rt.bg_challenge_until = None;
            rt.last_challenge_url = None;
            rt.last_user_window = Some(ReplySessionSnapshot {
                window: window_id.clone(),
                generation: self.session_generation.load(Ordering::Acquire),
                cookies,
            });
        }
        let _ = app.emit("lindo://cf-attention-needed", false);

        // 4. Hide modal immediately while challengeOriginReached == YES keeps the 404 completely masked!
        //    Keep `rt.verifying = true` until `reprobe_challenged_path` finishes so `confirm_passive_expiry`
        //    cannot race concurrently if reprobe returns `AuthDenied` and enters guest-session confirmation.
        let _ = native_call("hide", json!({}), 5).await;
        let (settle_summary, settle_mode) = if bypass_challenge_rechallenge_guard {
            (
                "验证循环兜底确认新 cf_clearance 后关闭验证窗",
                "live_breakout",
            )
        } else {
            (
                "/challenge 过盾到达源站 404，原地确认新 cf_clearance 后秒关验证窗",
                "origin_404",
            )
        };
        emit_diag(
            app,
            "INFO",
            "AUTH",
            "SiteWindow",
            settle_summary,
            Some(&format!(
                "mode={settle_mode} panelShown={shown} settleMs={} totalMs={}",
                poll_started.elapsed().as_millis(),
                opened_at.elapsed().as_millis()
            )),
        );

        // 5. Optional path-scoped rate-limit & auth-denial guard AFTER hiding and persisting fresh clearance.
        //    Delay `apply_verified_site_window_cooldown_reset` until reprobe confirms the original
        //    business path is NOT still challenged so the 30s -> 60s escalation ladder is preserved.
        let mut reprobe_rate_limited_ms: Option<u64> = None;
        let mut reprobe_auth_denied = preconfirmed_reprobe_auth_denied;
        if let Some(blocked_url) = challenged_reprobe_url {
            if let Ok(on_origin) = native_call(
                "evaluate",
                json!({ "isolated": true, "script": "(() => location.origin === 'https://linux.do')()" }),
                2,
            )
            .await
            {
                if on_origin == Value::Bool(true) {
                    match self.reprobe_challenged_path(app, blocked_url, true).await {
                        ReprobeChallengedPathOutcome::RateLimited(ms) => {
                            reprobe_rate_limited_ms = Some(ms);
                        }
                        ReprobeChallengedPathOutcome::AuthDenied { .. } => {
                            reprobe_auth_denied = true;
                        }
                        ReprobeChallengedPathOutcome::Complete
                        | ReprobeChallengedPathOutcome::EscalateToChallengeRoute { .. } => {}
                    }
                }
            }
        }
        if reprobe_rate_limited_ms.is_none() {
            // Arm `post_verify_bg_quiet_until` and clear local fg challenge cooldown BEFORE
            // flipping `rt.verifying = false` so no background poll can slip through the gap.
            self.apply_verified_site_window_cooldown_reset(false, true);
        }
        if !reprobe_auth_denied {
            // Only release `rt.verifying` early before `/about` restore on the healthy path;
            // on `reprobe_auth_denied`, keep `rt.verifying = true` (reset by outer `VerifyingFlagGuard`
            // after `expire_confirmed_session` completes) to preserve mutual exclusion.
            let mut rt = self.inner.lock().unwrap();
            rt.verifying = false;
        }

        // 4. Silently restore hidden bridge WebView to `/about` in the background (window is already hidden!).
        let _ = self.restore_about_origin_context_after_verify(true).await;
        let _ = native_call(
            "evaluate",
            json!({
                "script": format!(
                    "(() => {{ try {{ sessionStorage.setItem('__lindoUserWindow', {}); }} catch (_) {{}} return true; }})()",
                    json!(window_id)
                )
            }),
            3,
        )
        .await;
        // If reprobe saw non-challenge 401/403 `not_logged_in`, confirm guest session immediately
        // instead of emitting a false `Completed` that sends the user back to a broken UI.
        let mut expired_guest: Option<ConfirmedGuestSession> = None;
        if reprobe_auth_denied
            && !self.is_pure_host_user_api_key_session()
            && self.state.lock().unwrap().current_user.is_some()
        {
            if self.seed_session_verified_for_session_probe().await.unwrap_or(false) {
                tokio::time::sleep(Duration::from_millis(800)).await;
            }
            let generation = self.session_generation.load(Ordering::Acquire);
            let navigation = self.nav_nonce_seq.load(Ordering::Acquire);
            let mut obs = self
                .observe_guest_session_detailed(app, generation, navigation, true, false)
                .await;
            if matches!(obs, GuestSessionObservation::Inconclusive)
                && self.passive_identity(generation, navigation).is_some()
            {
                tokio::time::sleep(Duration::from_millis(1200)).await;
                if self.passive_identity(generation, navigation).is_some() {
                    obs = self
                        .observe_guest_session_detailed(app, generation, navigation, true, false)
                        .await;
                }
            }
            match obs {
                GuestSessionObservation::ConfirmedGuest(guest) => {
                    expired_guest = Some(guest);
                }
                GuestSessionObservation::Authenticated => {}
                GuestSessionObservation::Inconclusive => {
                    if let Some((username, _)) = self.passive_identity(generation, navigation) {
                        let _ = app.emit(
                            "lindo://session-login-hint",
                            json!({ "username": username, "needed": true }),
                        );
                    }
                }
            }
        }
        Self::park_hidden_bridge_frame().await;
        if let Some(guest) = expired_guest {
            return Ok(InPlaceSettleOutcome::Completed(SiteWindowResult::SessionExpired(guest)));
        }
        if let Some(ms) = reprobe_rate_limited_ms {
            return Ok(InPlaceSettleOutcome::Completed(SiteWindowResult::RateLimited(ms)));
        }
        Ok(InPlaceSettleOutcome::Completed(SiteWindowResult::Completed))
    }

}
