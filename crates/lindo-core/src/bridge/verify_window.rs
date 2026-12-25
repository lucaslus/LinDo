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

    /// Detects slow Turnstile stalls (>= 8s without tunnel data exchange or interactive widget)
    /// when running `ech_force_direct` while an active proxy/VPN is present (e.g. corporate
    /// multi-WAN NAT causing slow cross-continent Turnstile handshakes), allowing Core's single-track
    /// bidirectional rescue arbiter to offer a one-click switch to `smart_auto`.
    pub(super) fn slow_direct_under_vpn_stall(
        &mut self,
        status: &Value,
        tunnel: Option<(Duration, &str)>,
        age: Duration,
        saw_challenge: bool,
        is_force_direct: bool,
        proxy_or_vpn_active: bool,
    ) -> bool {
        self.interaction |= status["interactiveRequired"] == true;
        if !is_force_direct
            || !proxy_or_vpn_active
            || self.interaction
            || status["cancelled"] == true
            || status["userReloading"] == true
        {
            return false;
        }
        if tunnel.is_some_and(|(_, stage)| stage == "exchanged") {
            return false;
        }
        // When `stage == "established"`, the TCP+TLS tunnel to `challenges.cloudflare.com`
        // SUCCEEDED and Turnstile is actively loading/verifying; give it 14s before warning
        // so normal 8-12s cellular Turnstile handshakes don't false-alarm a mode switch.
        let min_age = if tunnel.is_some_and(|(_, stage)| stage == "established") {
            Duration::from_secs(14)
        } else {
            Duration::from_secs(8)
        };
        age >= min_age
            && (status["mainFrameChallenge"] == true || saw_challenge)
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
    if !method.eq_ignore_ascii_case("GET") { return false; }
    let Some(rest) = url.strip_prefix("https://linux.do/") else { return false };
    let path = rest.split(['?', '#']).next().unwrap_or_default();
    path.ends_with(".json") && !path.starts_with("session/") && !path.starts_with("user-api-key/")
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
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum ReprobeChallengedPathOutcome {
    Complete,
    EscalateToChallengeRoute { status: u16 },
    RateLimited(u64),
}

pub(crate) fn decide_challenged_path_reprobe(
    probe_status: u16,
    probe_challenged: bool,
    challenge_route_attempted: bool,
) -> ChallengedPathReprobeDecision {
    if probe_status == 429 {
        ChallengedPathReprobeDecision::PathScopedRateLimit
    } else if probe_challenged {
        if !challenge_route_attempted {
            ChallengedPathReprobeDecision::EscalateToChallengeRoute
        } else {
            ChallengedPathReprobeDecision::PathScopedRateLimit
        }
    } else {
        ChallengedPathReprobeDecision::Complete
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
pub(crate) fn should_allow_proactive_prewarm(has_authenticated_user: bool) -> bool {
    has_authenticated_user
}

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
        #[cfg(any(target_os = "macos", target_os = "ios", target_env = "ohos"))]
        {
            let _ = native_call("parkHiddenFrame", json!({}), 3).await;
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
        let result = self.complete_site_window(app, window, is_dark, effective_force_refresh, preferred_url).await;
        if !matches!(window, SiteWindow::Verification) && matches!(result, Ok(true)) {
            // The home screen can issue requests as soon as it receives this event.
            self.emit_state_updated(app, false);
        }
        result
    }

    pub(super) async fn complete_site_window(
        &self,
        app: &CoreHostHandle,
        window: SiteWindow<'_>,
        is_dark: bool,
        effective_force_refresh: bool,
        preferred_url: Option<&str>,
    ) -> Result<bool, String> {
        let Ok(_guard) = self.verify_lock.try_lock() else {
            return Ok(false);
        };
        let _active_verify_op = self.enter_active_bridge_op();
        let changes_account = !matches!(window, SiteWindow::Verification);
        let _flag = VerifyingFlagGuard::enter(&self.inner, changes_account);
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
        let started = Instant::now();
        let outcome = self
            .run_verify_loop(
                app,
                window,
                is_dark,
                effective_force_refresh,
                preferred_url,
                &mut initial_jar_clearances,
            )
            .await;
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
                let _ = app.emit("lindo://auth-notice", format!("站点限制了请求频率，请在 {} 秒后重试。", ms.div_ceil(1000)));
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
                let _ = app.emit("lindo://cf-origin-without-challenge", ());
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
                // had ALREADY minted a fresh `cf_clearance`, confirm via a 100-byte same-origin
                // `/session/csrf.json` probe (<300ms) before falling back to a 6s full `/about` SPA load.
                let mut fast_salvage_origin_ready = false;
                let mut salvaged_live_fresh_cf: Option<String> = None;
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
                        let salvage_probe_js = format!(
                            r#"(async () => {{
                                if (location.origin !== 'https://linux.do') return false;
                                const ctrl = new AbortController();
                                const t = setTimeout(() => ctrl.abort(), 2500);
                                try {{
                                    const r = await fetch('https://linux.do/session/csrf.json', {{
                                        method: 'GET',
                                        credentials: 'include',
                                        cache: 'no-store',
                                        headers: {{ 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' }},
                                        signal: ctrl.signal
                                    }});
                                    const cf = (r.headers.get('cf-mitigated') || '').toLowerCase();
                                    const txt = await r.text();
                                    let csrf = '';
                                    if (txt && txt.trim().startsWith('{{')) {{
                                        try {{ csrf = String((JSON.parse(txt) || {{}}).csrf || ''); }} catch (_) {{}}
                                    }}
                                    const ok = !cf.includes('challenge') && r.status >= 200 && r.status < 300 && csrf.length > 0;
                                    if (ok) {{
                                        window.__lindoCsrfOwner = {owner};
                                        window.__lindoCsrf = csrf;
                                        window.__lindoIgnoreDomCsrf = false;
                                        window.__lindoCsrfCooldownUntil = 0;
                                    }}
                                    return ok;
                                }} catch (_) {{
                                    return false;
                                }} finally {{
                                    clearTimeout(t);
                                }}
                            }})()"#,
                            owner = json!(csrf_owner)
                        );
                        if native_call("evaluate", json!({ "script": salvage_probe_js }), 4)
                            .await
                            .ok()
                            .and_then(|v| v.as_bool())
                            .unwrap_or(false)
                        {
                            fast_salvage_origin_ready = true;
                            salvaged_live_fresh_cf = Some(fresh_cf);
                            let _ = self.restore_about_origin_context_after_verify(true).await;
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
                if !matches!(result, Ok(true)) {
                    self.note_reading_sync_verify_finished_without_pass(Some(app));
                }
            }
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

    // Only used for a page the user has already asked to open. Login, OTP and
    // interactive controls are immediate. Never navigate a second time to show it.
    pub(super) fn present_site_window(needs_user: bool, interactive: bool, challenge: bool, age: Duration) -> bool {
        needs_user || interactive || age >= Duration::from_millis(if challenge { 1200 } else { 6000 })
    }

    /// Shows an explicit `force_refresh` (`/challenge`) verification sheet immediately once the
    /// main-frame Cloudflare challenge arrives (0ms extra wait instead of 1.2s–1.55s dead wait),
    /// while preserving the 1.2s silent-pass grace window for reactive/passive checks so clean
    /// forum checks never flash a modal.
    pub(super) fn present_site_window_with_force(
        needs_user: bool,
        interactive: bool,
        challenge: bool,
        force_refresh: bool,
        age: Duration,
    ) -> bool {
        (force_refresh && challenge) || Self::present_site_window(needs_user, interactive, challenge, age)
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
                return true;
            }})()"#,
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
                    return {{ status: r.status, challenged,
                        retryAfter: r.headers.get('retry-after'),
                        rateLimitReset: r.headers.get('x-ratelimit-reset') || r.headers.get('ratelimit-reset') || r.headers.get('x-rate-limit-reset'),
                        body: r.status === 429 && txt.trim().startsWith('{{') ? txt.slice(0, 4096) : '' }};
                }} catch (_) {{
                    return {{ status: 0, challenged: false }};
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
        let decision = decide_challenged_path_reprobe(status, challenged, challenge_route_attempted);
        emit_diag(app, "INFO", "NETWORK", "SiteWindow", "验证窗口复测原受阻接口",
            Some(&format!("status={status} challenged={challenged} challengeAttempted={challenge_route_attempted} decision={decision:?}")));
        match decision {
            ChallengedPathReprobeDecision::Complete => ReprobeChallengedPathOutcome::Complete,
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

    pub(super) async fn run_verify_loop(
        &self,
        app: &CoreHostHandle,
        window: SiteWindow<'_>,
        is_dark: bool,
        effective_force_refresh: bool,
        preferred_url: Option<&str>,
        initial_jar_clearances: &mut std::collections::HashSet<String>,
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
        let pre_verify_cf_for_sm = {
            let raw = self.state.lock().unwrap().raw_cookies.clone();
            Self::parse_cookie_map(&raw).remove("cf_clearance")
        };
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
                if effective_force_refresh {
                    // Hide the UI pill while `/challenge` is open, but KEEP unresolved/in-flight
                    // reading-sync state intact so closing/stalling without passing still arms the
                    // 15-minute `READING_SYNC_UNRESOLVED_VERIFY_SNOOZE_MS` cooldown.
                    self.hide_reading_sync_pill_for_verify_in_flight(Some(app));
                    self.purge_challenged_clearance_before_challenge_nav(initial_jar_clearances)
                        .await;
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
        let mut tried_rescue_modes: Vec<String> = {
            let initial_mode = crate::ech_desktop::current_snapshot().mode;
            if initial_mode.trim().is_empty() {
                Vec::new()
            } else {
                vec![initial_mode]
            }
        };
        let mut last_live_challenge_cookie_poll: Option<Instant> = None;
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
        native_call("navigate", json!({ "url": target }), 10).await?;
        let show = || native_call("show", json!({ "dark": is_dark, "login": needs_user, "forumConnection": !needs_user }), 8);
        let mut shown = Self::present_site_window(needs_user, false, false, Duration::ZERO);
        if shown { show().await?; }
        let is_otp_window = matches!(window, SiteWindow::Otp(_));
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
            effective_force_refresh && matches!(window, SiteWindow::Verification),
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
        let deadline = Instant::now() + Duration::from_secs(300);
        while Instant::now() < deadline {
            tokio::select! {
                _ = self.verify_event_notify.notified() => {}
                _ = tokio::time::sleep(next_poll_delay) => {}
            }
            let cur_reload_seq = self.site_window_force_direct_reload.load(Ordering::Acquire);
            if cur_reload_seq != seen_reload_seq {
                seen_reload_seq = cur_reload_seq;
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
                probed_failed_clearances.clear();
                probed_clearance_attempts.clear();
                if !needs_user {
                    // Switching exit route (e.g. proxy <-> ECH direct) changes exit IP/ASN;
                    // purge any old-IP `cf_clearance` from the WebView jar before reloading so
                    // Cloudflare does not loop rejecting an IP-mismatched cookie.
                    self.purge_challenged_clearance_before_challenge_nav(initial_jar_clearances)
                        .await;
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
                    ))
            {
                Some(crate::domains::verify_routing::RescueReason::WidgetBlocked)
            } else if !closed
                && !rescue_emitted
                && !loop_rescue_emitted
                && route_stable
                && transport.challenge_looping(&status, opened_at.elapsed())
            {
                Some(crate::domains::verify_routing::RescueReason::ChallengeLoop)
            } else {
                None
            };
            if let Some(reason_enum) = rescue_trigger {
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
                        if !shown {
                            show().await?;
                            shown = true;
                        }
                        if reason_enum == crate::domains::verify_routing::RescueReason::WidgetBlocked {
                            rescue_emitted = true;
                        } else {
                            loop_rescue_emitted = true;
                        }
                        let action_label = match recommended_mode {
                            Some("ech_force_direct") => "切换内置直连重试",
                            Some("smart_auto") => "切换代理优先重试",
                            Some("system_default") => "跟随系统网络重试",
                            _ => "",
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
            if !needs_user && route_stable
                && transport.stalled(&status, cur_tunnel, opened_at.elapsed())
            {
                report_observation("transport_stalled", &status, &Value::Null);
                return Ok(SiteWindowResult::TransportStalled);
            }
            if !closed && !shown && Self::present_site_window_with_force(
                false,
                status["interactiveRequired"] == true,
                status["mainFrameChallenge"] == true || verify_sm.challenge_active,
                effective_force_refresh,
                opened_at.elapsed(),
            ) {
                show().await?;
                shown = true;
                emit_diag(app, "INFO", "AUTH", "SiteWindow", "已展开站点确认窗口",
                    Some(&format!("elapsedMs={} challenge={} interactive={}",
                        opened_at.elapsed().as_millis(), verify_sm.saw_challenge, status["interactiveRequired"] == true)));
            }
            // Live fresh-clearance break-out for Turnstile loops ("Stuck looping?"):
            // On `/challenge`, poll CookieStore every ~750ms after seeing a challenge.
            // On normal forum pages (`/`, `/t/...`), only engage when the challenge page is
            // settled/looping (`!loading && !documentPending && (mainFrameChallenge || challenge_active || challenge_responses >= 2)`)
            // so we never race a healthy 200 forum load or bypass guest-session expiry checks.
            let on_challenge_route =
                crate::domains::verify_routing::is_challenge_route_url(&verify_sm.target_url);
            let allow_live_clearance_breakout = on_challenge_route
                || (!loading
                    && status["documentPending"] != true
                    && (status["mainFrameChallenge"] == true
                        || verify_sm.challenge_active
                        || transport.challenge_responses >= 2));
            if !needs_user
                && !closed
                && verify_sm.saw_challenge
                && allow_live_clearance_breakout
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
                    let csrf_owner = self.current_csrf_owner();
                    let live_probe_js = format!(
                        r#"(async () => {{
                            if (location.origin !== 'https://linux.do') return {{ onOrigin: false, ok: false, status: 0, challenged: false }};
                            const ctrl = new AbortController();
                            const t = setTimeout(() => ctrl.abort(), 2500);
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
                                const ok = !challenged && r.status >= 200 && r.status < 300 && csrf.length > 0;
                                if (ok) {{
                                    window.__lindoCsrfOwner = {owner};
                                    window.__lindoCsrf = csrf;
                                    window.__lindoIgnoreDomCsrf = false;
                                    window.__lindoCsrfCooldownUntil = 0;
                                }}
                                return {{ onOrigin: true, ok, status: r.status, challenged }};
                            }} catch (_) {{
                                return {{ onOrigin: true, ok: false, status: 0, challenged: false }};
                            }} finally {{
                                clearTimeout(t);
                            }}
                        }})()"#,
                        owner = json!(csrf_owner)
                    );
                    if let Ok(probe_val) = native_call("evaluate", json!({ "script": live_probe_js }), 4).await {
                        let on_origin = probe_val["onOrigin"] == true;
                        let probe_ok = probe_val["ok"] == true;
                        let probe_status = probe_val["status"].as_u64().unwrap_or(0);
                        let probe_challenged = probe_val["challenged"] == true;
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
                                        ReprobeChallengedPathOutcome::RateLimited(ms) => {
                                            return Ok(SiteWindowResult::RateLimited(ms));
                                        }
                                        ReprobeChallengedPathOutcome::EscalateToChallengeRoute {
                                            status: blocked_status,
                                        } => {
                                            verify_sm.on_escalate_to_challenge_route(true);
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
                                "验证窗口检测到新签发 cf_clearance 且 /session/csrf.json 已放行，直接结束验证",
                                Some(&format!(
                                    "panelShown={shown} elapsedMs={} status={probe_status}",
                                    opened_instant().elapsed().as_millis()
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
                                )
                                .await?
                            {
                                return Ok(settled);
                            }
                            probed_failed_clearances.insert(fresh_cf);
                        } else if on_origin
                            && (probe_challenged || matches!(probe_status, 403 | 429 | 503))
                        {
                            probed_failed_clearances.insert(fresh_cf);
                        } else if on_origin {
                            let attempts = probed_clearance_attempts
                                .entry(fresh_cf.clone())
                                .or_insert(0);
                            *attempts = attempts.saturating_add(1);
                            if *attempts >= 2 {
                                probed_failed_clearances.insert(fresh_cf);
                            }
                        }
                    } else {
                        let attempts = probed_clearance_attempts
                            .entry(fresh_cf.clone())
                            .or_insert(0);
                        *attempts = attempts.saturating_add(1);
                        if *attempts >= 2 {
                            probed_failed_clearances.insert(fresh_cf);
                        }
                    }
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
                let _ = native_call("hide", json!({}), 5).await;
            } else {
                let poll_step = Self::evaluate_verify_poll_step(&page, &status, closed, verify_sm.saw_challenge);
                let mut connection_result = poll_step.connection_result;
                verify_sm.saw_challenge = poll_step.saw_challenge;
                if !verify_sm.saw_challenge && (connection_result == Some(true) || page["origin404"] == true) {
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
                                    ReprobeChallengedPathOutcome::RateLimited(ms) => {
                                        return Ok(SiteWindowResult::RateLimited(ms));
                                    }
                                    ReprobeChallengedPathOutcome::EscalateToChallengeRoute { status: blocked_status } => {
                                        verify_sm.on_escalate_to_challenge_route(true);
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
                if !closed && !shown && observation == "widget" {
                    show().await?;
                    shown = true;
                    emit_diag(app, "INFO", "AUTH", "SiteWindow", "已展开站点确认窗口",
                        Some(&format!("elapsedMs={} challenge={} widget=true", opened_instant().elapsed().as_millis(), verify_sm.saw_challenge)));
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
                    && page["guest"] == true
                    && !self.is_pure_host_user_api_key_session()
                {
                    guest_checked = true;
                    // Never expire on a Turnstile-redirect guest document before ensuring `_t` is actually seeded
                    // and propagated in WKHTTPCookieStore (fixes false logout on cold-start / build switches).
                    if self.state.lock().unwrap().current_user.is_some() {
                        let _ = self.seed_session_verified(true).await;
                        tokio::time::sleep(Duration::from_millis(800)).await;
                    }
                    let generation = self.session_generation.load(Ordering::Acquire);
                    let navigation = self.nav_nonce_seq.load(Ordering::Acquire);
                    if let Some(guest) = self.observe_guest_session(app, generation, navigation, true).await {
                        return Ok(SiteWindowResult::SessionExpired(guest));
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
            let window_id = uuid::Uuid::new_v4().to_string();
            let csrf_owner = self.current_csrf_owner();
            let finalize_js = Self::build_post_verify_finalize_script(&window_id, &csrf_owner, true);
            let _ = native_call("evaluate", json!({ "script": finalize_js }), 4).await;
            Self::park_hidden_bridge_frame().await;
            let cookies_val = if let Some(store) = login_cookie_store {
                store
            } else {
                let (_, snapshot) = self
                    .sync_cookies_from_webkit_verified_with_snapshot(false, verify_sm.saw_challenge)
                    .await?;
                snapshot
            };
            let cookies = reply_cookie_digests(&cookies_val);
            self.apply_verified_site_window_cooldown_reset(needs_user, verify_sm.saw_challenge);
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
    pub(super) async fn settle_post_challenge_origin_404_in_place(
        &self,
        app: &CoreHostHandle,
        shown: bool,
        is_dark: bool,
        opened_at: Instant,
        challenged_reprobe_url: Option<&str>,
        pre_verify_cf: Option<&str>,
        initial_jar_clearances: &std::collections::HashSet<String>,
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
            // B8: Never resurrect a purged cf_clearance — only rehabilitate a ticket verified
            // to still exist in the live browser CookieStore jar (`live_jar_cfs`).
            let mut st = self.state.lock().unwrap();
            if self.matches_session_sync_snapshot(&st, &entry_snap) {
                let existing_cf = Self::parse_cookie_map(&st.raw_cookies)
                    .remove("cf_clearance")
                    .map(|v| v.trim().to_string())
                    .filter(|v| !v.is_empty() && live_jar_cfs.contains(v))
                    .or_else(|| last_observed_browser_cf.filter(|v| live_jar_cfs.contains(v)));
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
        //    Clear `rt.verifying` right after hiding while `verify_lock` + `nav_lock` remain held so
        //    foreground clicks during the subsequent reprobe/`/about` restore wait cleanly on `nav_lock`
        //    instead of failing immediately with "请先完成已打开的站点验证".
        let _ = native_call("hide", json!({}), 5).await;
        {
            let mut rt = self.inner.lock().unwrap();
            rt.verifying = false;
        }
        emit_diag(
            app,
            "INFO",
            "AUTH",
            "SiteWindow",
            "/challenge 过盾到达源站 404，原地确认新 cf_clearance 后秒关验证窗",
            Some(&format!(
                "panelShown={shown} settleMs={} totalMs={}",
                poll_started.elapsed().as_millis(),
                opened_at.elapsed().as_millis()
            )),
        );

        // 5. Optional path-scoped rate-limit guard AFTER hiding and persisting fresh clearance.
        //    Delay `apply_verified_site_window_cooldown_reset` until reprobe confirms the original
        //    business path is NOT still challenged so the 30s -> 60s escalation ladder is preserved.
        let mut reprobe_rate_limited_ms: Option<u64> = None;
        if let Some(blocked_url) = challenged_reprobe_url {
            if let Ok(on_origin) = native_call(
                "evaluate",
                json!({ "isolated": true, "script": "(() => location.origin === 'https://linux.do')()" }),
                2,
            )
            .await
            {
                if on_origin == Value::Bool(true) {
                    if let ReprobeChallengedPathOutcome::RateLimited(ms) =
                        self.reprobe_challenged_path(app, blocked_url, true).await
                    {
                        reprobe_rate_limited_ms = Some(ms);
                    }
                }
            }
        }
        if reprobe_rate_limited_ms.is_none() {
            self.apply_verified_site_window_cooldown_reset(false, true);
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
        Self::park_hidden_bridge_frame().await;
        if let Some(ms) = reprobe_rate_limited_ms {
            return Ok(InPlaceSettleOutcome::Completed(SiteWindowResult::RateLimited(ms)));
        }
        Ok(InPlaceSettleOutcome::Completed(SiteWindowResult::Completed))
    }

}
