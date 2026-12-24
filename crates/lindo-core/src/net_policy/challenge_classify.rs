// @contract
// Owned state:    Cf429AdaptiveClassifier, DiscourseRtBootstrapState
// Inputs/Events:  VerifyPresentation, classify_*, note_challenge_429
// Forbidden:      classifying 200 JSON/markdown quotes of Turnstile as active challenge
// Log tag:        [net.challenge_classify]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test verify_bdd

use super::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
#[repr(u8)]
pub enum VerifyPresentation {
    /// Background / hidden-window prewarm: never displays any UI; aborting never counts as failure.
    Silent = 0,
    /// Non-intrusive delayed corner progress pill (shown after 2s if hidden check still running; click opens panel).
    Pill = 1,
    /// Background check while the app is visible. A pending challenge is surfaced in the main window.
    Proactive = 2,
    /// Foreground user-waiting request: starts hidden on `/challenge`; if invisible JS passes -> 0 UI;
    /// >2s -> gentle corner Pill; if Turnstile triggers `interactiveBegin` -> promotes straight to panel on the SAME page!
    Blocking = 3,
    /// User explicitly clicked 「安全验证」: bypasses all cooldowns and displays the native sheet immediately.
    Manual = 4,
}

impl VerifyPresentation {
    pub fn from_u8(v: u8) -> Self {
        match v {
            0 => Self::Silent,
            1 => Self::Pill,
            2 => Self::Proactive,
            3 => Self::Blocking,
            _ => Self::Manual,
        }
    }

    pub fn allows_pill_ui(self) -> bool {
        matches!(self, Self::Pill | Self::Blocking)
    }

    pub fn allows_panel_ui(self) -> bool {
        self >= Self::Blocking
    }
}

// ============================================================================
// 1b. Adaptive Two-Stage CF 429 Challenge Classifier (delegates to canonical `net::Cf429AdaptiveClassifierState`)
// ============================================================================

#[derive(Debug)]
pub struct Cf429AdaptiveClassifier {
    clock: MonotonicMsClock,
    inner: Arc<StdMutex<crate::net::challenge_classify::Cf429AdaptiveClassifierState>>,
}

impl Default for Cf429AdaptiveClassifier {
    fn default() -> Self {
        Self {
            clock: MonotonicMsClock::default(),
            inner: Arc::new(StdMutex::new(
                crate::net::challenge_classify::Cf429AdaptiveClassifierState::default(),
            )),
        }
    }
}

impl Cf429AdaptiveClassifier {
    pub(crate) fn from_shared(
        inner: Arc<StdMutex<crate::net::challenge_classify::Cf429AdaptiveClassifierState>>,
    ) -> Self {
        Self {
            clock: MonotonicMsClock::anchored_to_epoch(),
            inner,
        }
    }

    #[cfg(test)]
    pub fn backoff_until(&mut self, now: Instant) -> Instant {
        self.for_operation(now, Some(0), true)
    }

    pub fn for_operation(&mut self, now: Instant, operation: Option<u64>, manual: bool) -> Instant {
        let now_ms = self.clock.to_ms(now);
        let op_key = operation.map(|op| op.to_string());
        let remain_ms = self
            .inner
            .lock()
            .unwrap()
            .challenge_backoff(now_ms, op_key.as_deref(), manual);
        now + Duration::from_millis(remain_ms.max(0) as u64)
    }

    pub fn confirm(&mut self, operation: Option<u64>, now: Instant) -> bool {
        self.confirm_read(operation, now, false)
    }

    pub fn confirm_read(&mut self, operation: Option<u64>, now: Instant, explicit_retry: bool) -> bool {
        let now_ms = self.clock.to_ms(now);
        let op_key = operation.map(|op| op.to_string());
        self.inner
            .lock()
            .unwrap()
            .confirm(op_key.as_deref(), now_ms, explicit_retry)
    }

    #[cfg(test)]
    pub fn note_healthy_2xx(&mut self) {
        self.reset();
    }

    pub fn consecutive_hits(&self) -> u32 {
        self.inner.lock().unwrap().consecutive_hits.max(0) as u32
    }

    pub fn session_hits(&self) -> u32 {
        self.inner.lock().unwrap().session_hits.max(0) as u32
    }

    pub fn reset(&mut self) {
        self.clock.reset();
        self.inner.lock().unwrap().reset();
    }
}

/// Returns `(should_continue_waiting, should_clear_expected_nonce)` for in-window navigation
/// transitions (`navigate("https://linux.do/challenge")` or `navigate("https://linux.do/")`).
/// Crucially, this MUST NOT be bypassed when `native_origin_404` is true, because on Windows
/// WebView2 and Linux WebKitGTK `status.origin404` is read from the still-mounted old `/challenge`
/// 404 DOM until the new navigation commits.
pub fn evaluate_leaving_nonce_guard(
    expected_nonce: &str,
    observed_leaving_nonce: Option<&str>,
    probe_present: bool,
    elapsed_ms: u64,
    max_hold_ms: u64,
) -> (bool, bool) {
    if expected_nonce.is_empty() || elapsed_ms >= max_hold_ms {
        return (false, true);
    }
    let cur = observed_leaving_nonce.unwrap_or("");
    if !cur.is_empty() && cur == expected_nonce {
        (true, false)
    } else if probe_present {
        (false, true)
    } else {
        (false, false)
    }
}

#[derive(Debug, Clone, Default)]
pub struct DiscourseRtBootstrapState {
    pub last_attempt_at_ms: u64,
    pub last_success_at_ms: u64,
    pub last_success_token: String,
    pub failure_streak: u32,
    pub force_fresh_plugin: bool,
    pub last_matched_plugin_url: Option<String>,
}

impl DiscourseRtBootstrapState {
    pub const SUCCESS_TTL_MS: u64 = 6 * 3600 * 1000;
    pub const FORCE_RECOVER_MIN_AGE_MS: u64 = 5 * 60 * 1000;
    pub const MIN_ATTEMPT_SPACING_MS: u64 = 3_000;
    pub const BASE_FAILURE_COOLDOWN_MS: u64 = 45_000;
    pub const MAX_FAILURE_COOLDOWN_MS: u64 = 15 * 60 * 1000;

    pub fn effective_failure_cooldown_ms(&self) -> u64 {
        if self.failure_streak == 0 {
            return 0;
        }
        let shift = (self.failure_streak - 1).min(5);
        (Self::BASE_FAILURE_COOLDOWN_MS << shift).min(Self::MAX_FAILURE_COOLDOWN_MS)
    }

    pub fn should_run(
        &mut self,
        now_ms: u64,
        is_authorized: bool,
        current_token: Option<&str>,
        has_rt_cookie: bool,
        force: bool,
    ) -> bool {
        let clean_token = current_token.map(|s| s.trim()).unwrap_or("");
        if !is_authorized || clean_token.is_empty() || clean_token == "demo_session_token" {
            return false;
        }
        let token_changed =
            !self.last_success_token.is_empty() && self.last_success_token != clean_token;
        if token_changed {
            self.last_success_at_ms = 0;
            self.failure_streak = 0;
        }
        if force {
            if !has_rt_cookie
                || token_changed
                || self.failure_streak > 0
                || self.last_success_at_ms == 0
            {
                return true;
            }
            return now_ms.saturating_sub(self.last_success_at_ms) >= Self::FORCE_RECOVER_MIN_AGE_MS;
        }
        if self.last_attempt_at_ms > 0
            && now_ms.saturating_sub(self.last_attempt_at_ms) < Self::MIN_ATTEMPT_SPACING_MS
        {
            return false;
        }
        if self.failure_streak > 0
            && self.last_attempt_at_ms > 0
            && now_ms.saturating_sub(self.last_attempt_at_ms) < self.effective_failure_cooldown_ms()
        {
            return false;
        }
        if !has_rt_cookie {
            return true;
        }
        if self.last_success_at_ms == 0 {
            self.last_success_at_ms = now_ms;
            self.last_success_token = clean_token.to_string();
            return false;
        }
        now_ms.saturating_sub(self.last_success_at_ms) >= Self::SUCCESS_TTL_MS
    }

    pub fn record_outcome(
        &mut self,
        ok: bool,
        status: Option<u16>,
        phase: Option<&str>,
        plugin_url: Option<&str>,
        current_token: Option<&str>,
        now_ms: u64,
    ) {
        self.last_attempt_at_ms = now_ms;
        if ok {
            self.failure_streak = 0;
            self.force_fresh_plugin = false;
            self.last_success_at_ms = now_ms;
            self.last_success_token = current_token.map(|s| s.trim()).unwrap_or("").to_string();
            if let Some(u) = plugin_url.map(|s| s.trim()).filter(|s| !s.is_empty()) {
                self.last_matched_plugin_url = Some(u.to_string());
            }
        } else {
            self.failure_streak = (self.failure_streak + 1).min(10);
            if status == Some(404)
                || matches!(
                    phase,
                    Some("discover" | "html_discover" | "plugin_fetch")
                )
            {
                self.force_fresh_plugin = true;
                self.last_matched_plugin_url = None;
            }
        }
    }

    pub fn reset(&mut self) {
        self.last_attempt_at_ms = 0;
        self.last_success_at_ms = 0;
        self.last_success_token.clear();
        self.failure_streak = 0;
        self.force_fresh_plugin = false;
    }
}

// ============================================================================
// 1c. P1 Primitives: CallDeadline (CF-Pauseable), CsrfFailureCooldown,
//     Logout Exemption & Idle Near-Expiry Silent Refresh Policy
// ============================================================================

pub const CF_NEAR_EXPIRY_SILENT_REFRESH_SECS: u64 = 10 * 3600 + 1800; // 10.5 hours
pub const CSRF_FAILURE_COOLDOWN_SECS: u64 = 30;

