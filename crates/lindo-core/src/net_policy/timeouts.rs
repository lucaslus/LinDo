// @contract
// Owned state:    BackgroundChallengeTracker, CallDeadline, CsrfFailureCooldown
// Inputs/Events:  compute_bridge_timeouts, is_transient_retryable_status, transient_backoff_ms
// Forbidden:      blocking I/O or global mutable state
// Log tag:        [net.timeouts]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib net_policy

use super::*;

pub use crate::net::network_history::{
    compute_bridge_timeouts_spec as compute_bridge_timeouts, BridgeTimeoutSpec,
    AI_SUMMARY_TIMEOUTS, POST_CREATION_TIMEOUTS,
};

pub const BG_READ_WAVE_DEDUP_WINDOW: Duration = Duration::from_secs(5);
pub const BG_WRITE_ESCALATE_THRESHOLD: u32 = 2;
pub const BG_READ_WAVE_ESCALATE_THRESHOLD: u32 = 3;

/// Tracks background Cloudflare challenge hits separately for reads vs writes (aligned with Android `BackgroundChallengeTracker`):
/// - Concurrent background GETs within a 5s window count as a single `read_wave` (`>= 3` waves escalate).
/// - Background mutations (`PUT /notifications/mark-read.json`, `POST /drafts.json`)
///   increment `consecutive_write_hits` (`>= 2` hits escalate).
/// - Critically, a foreground `GET 2xx` ONLY resets `read_waves`; it MUST NOT reset `consecutive_write_hits`,
///   preventing an infinite oscillation loop when Cloudflare allows GETs while rejecting stale IP-bound `cf_clearance` on writes!
/// Stale reset window for `BackgroundChallengeTracker` (30 minutes, matching mobile/unified core).
pub const BG_CHALLENGE_STALE_RESET_WINDOW: Duration = Duration::from_secs(30 * 60);

#[derive(Debug, Clone)]
pub struct BackgroundChallengeTracker {
    clock: MonotonicMsClock,
    inner: Arc<StdMutex<crate::net::challenge_classify::BackgroundChallengeTrackerState>>,
}

impl Default for BackgroundChallengeTracker {
    fn default() -> Self {
        Self {
            clock: MonotonicMsClock::default(),
            inner: Arc::new(StdMutex::new(
                crate::net::challenge_classify::BackgroundChallengeTrackerState::new(
                    BG_CHALLENGE_STALE_RESET_WINDOW.as_millis() as i64,
                    BG_READ_WAVE_DEDUP_WINDOW.as_millis() as i64,
                    false,
                ),
            )),
        }
    }
}

impl BackgroundChallengeTracker {
    pub(crate) fn from_shared(
        inner: Arc<StdMutex<crate::net::challenge_classify::BackgroundChallengeTrackerState>>,
    ) -> Self {
        Self {
            clock: MonotonicMsClock::anchored_to_epoch(),
            inner,
        }
    }

    /// Records a background CF challenge and returns `true` when silent/proactive verification should trigger.
    pub fn note_background_challenge(&mut self, is_write: bool, now: Instant) -> bool {
        self.note_background_challenge_classified(is_write, true, false, now)
    }

    /// Context-aware variant: when no healthy `cf_clearance` incumbent exists (`has_healthy_incumbent == false`),
    /// the very 1st background write challenge (`POST /drafts.json`) escalates immediately
    /// instead of waiting for a 2nd hit.
    pub fn note_background_challenge_with_health(
        &mut self,
        is_write: bool,
        has_healthy_incumbent: bool,
        now: Instant,
    ) -> bool {
        self.note_background_challenge_classified(is_write, has_healthy_incumbent, false, now)
    }

    /// Delegates to canonical `net::challenge_classify::BackgroundChallengeTrackerState`.
    /// Telemetry polls (`/message-bus/`, `/topics/timings`) are isolated from write/read escalation.
    pub fn note_background_challenge_classified(
        &mut self,
        is_write: bool,
        has_healthy_incumbent: bool,
        is_telemetry_poll: bool,
        now: Instant,
    ) -> bool {
        let now_ms = self.clock.to_ms(now);
        let mut inner = self.inner.lock().unwrap();
        if is_telemetry_poll {
            let _ = inner.on_background_challenge(
                is_write,
                has_healthy_incumbent,
                now_ms,
                true,
            );
            return false;
        }
        let decision = inner.on_background_challenge(
            is_write,
            has_healthy_incumbent,
            now_ms,
            false,
        );
        decision.invalidate_clearance || decision.request_prewarm
    }

    pub fn note_healthy_response(&mut self, is_write: bool) {
        self.inner.lock().unwrap().note_healthy_response(is_write);
    }

    pub fn has_unresolved_write_challenges(&self) -> bool {
        self.inner.lock().unwrap().consecutive_write_hits > 0
    }

    pub fn consecutive_write_hits(&self) -> u32 {
        self.inner.lock().unwrap().consecutive_write_hits.max(0) as u32
    }

    pub fn read_waves(&self) -> u32 {
        self.inner.lock().unwrap().read_waves.max(0) as u32
    }

    pub fn reset(&mut self) {
        self.clock.reset();
        self.inner.lock().unwrap().reset();
    }
}

/// End-to-end logical call deadline across queue wait, retries, and body read.
/// Supports `pause()` / `resume()` while user interacts with Cloudflare Turnstile
/// so manual verification never causes the waiting request to expire prematurely.
#[derive(Debug, Clone)]
pub struct CallDeadline {
    pub(super) budget: Duration,
    pub(super) started_at: Instant,
    pub(super) paused_at: Option<Instant>,
    pub(super) paused_total: Duration,
}

impl CallDeadline {
    pub fn new(budget: Duration, now: Instant) -> Self {
        Self {
            budget,
            started_at: now,
            paused_at: None,
            paused_total: Duration::ZERO,
        }
    }

    pub fn for_request(idempotent: bool, is_background: bool, now: Instant) -> Self {
        let secs = match (idempotent, is_background) {
            (true, true) => 20,
            (false, true) => 26,
            (true, false) => 34,
            (false, false) => 42,
        };
        Self::new(Duration::from_secs(secs), now)
    }

    pub fn pause(&mut self, now: Instant) {
        if self.paused_at.is_none() {
            self.paused_at = Some(now);
        }
    }

    pub fn resume(&mut self, now: Instant) {
        if let Some(p) = self.paused_at.take() {
            self.paused_total = self.paused_total.saturating_add(now.saturating_duration_since(p));
        }
    }

    pub fn elapsed_active(&self, now: Instant) -> Duration {
        let wall = now.saturating_duration_since(self.started_at);
        let current_pause = self
            .paused_at
            .map(|p| now.saturating_duration_since(p))
            .unwrap_or(Duration::ZERO);
        wall.saturating_sub(self.paused_total.saturating_add(current_pause))
    }

    pub fn remaining_ms(&self, now: Instant) -> u64 {
        self.budget
            .saturating_sub(self.elapsed_active(now))
            .as_millis() as u64
    }

    pub fn is_expired(&self, now: Instant) -> bool {
        self.elapsed_active(now) >= self.budget
    }
}

/// 30s cooldown on `/session/csrf.json` failures to prevent CSRF storming during 403/429 windows.
#[derive(Debug, Clone, Default)]
pub struct CsrfFailureCooldown {
    pub(super) until: Option<Instant>,
}

impl CsrfFailureCooldown {
    pub fn record_failure(&mut self, now: Instant) {
        self.until = Some(now + Duration::from_secs(CSRF_FAILURE_COOLDOWN_SECS));
    }

    pub fn is_in_cooldown(&self, now: Instant) -> bool {
        self.until.map(|u| now < u).unwrap_or(false)
    }

    pub fn clear(&mut self) {
        self.until = None;
    }
}

/// Logout (`DELETE /session/...`) and ephemeral key self-revocation (`POST /user-api-key/revoke`)
/// must NEVER trigger 401/403 session self-heal loops on the current user session.
pub fn is_logout_exempt_from_session_recovery(method: &str, url: &str) -> bool {
    crate::net::network_history::is_logout_exempt_from_session_recovery(method, url)
}

/// Zero-resident idle near-expiry silent refresh:
/// Triggers only when incumbent clearance age >= 10.5h, no foreground requests are active, and not verifying.
pub fn should_trigger_near_expiry_silent_refresh(
    incumbent_age_secs: Option<u64>,
    active_fg_requests: usize,
    is_verifying: bool,
) -> bool {
    crate::net::network_history::should_trigger_near_expiry_silent_refresh(
        incumbent_age_secs.map(|s| s.min(i64::MAX as u64) as i64),
        active_fg_requests.min(i32::MAX as usize) as i32,
        is_verifying,
    )
}

// ============================================================================
// Mobile persistent `apiWebView` transport recycle coalescing (delegates to canonical `net::network_history`)
// ============================================================================

pub const LONG_PAUSE_RECYCLE_THRESHOLD_MS: u64 =
    crate::unified_net_guard::LONG_PAUSE_RECYCLE_THRESHOLD_MS as u64;
pub const SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS: u64 =
    crate::unified_net_guard::SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS as u64;

pub fn build_api_webview_route_signature(
    ech_active: bool,
    ech_listen_port: u16,
    ech_bridge_port: u16,
    network_signature: &str,
) -> String {
    crate::net::network_history::build_api_webview_route_signature(
        ech_active,
        ech_listen_port as i32,
        ech_bridge_port as i32,
        network_signature,
    )
}

pub fn should_arm_long_resume_recycle(
    paused_at_ms: u64,
    paused_ms: u64,
    last_rebuild_at_ms: u64,
    now_ms: u64,
) -> bool {
    crate::net::network_history::should_arm_long_resume_recycle(
        paused_at_ms.min(i64::MAX as u64) as i64,
        paused_ms.min(i64::MAX as u64) as i64,
        last_rebuild_at_ms.min(i64::MAX as u64) as i64,
        now_ms.min(i64::MAX as u64) as i64,
    )
}

pub fn should_skip_redundant_network_recycle(
    reason: &str,
    has_ready_healthy_webview: bool,
    current_route_signature: &str,
    last_built_route_signature: &str,
    last_rebuild_at_ms: u64,
    now_ms: u64,
) -> bool {
    crate::net::network_history::should_skip_redundant_network_recycle(
        reason,
        has_ready_healthy_webview,
        current_route_signature,
        last_built_route_signature,
        last_rebuild_at_ms.min(i64::MAX as u64) as i64,
        now_ms.min(i64::MAX as u64) as i64,
    )
}
