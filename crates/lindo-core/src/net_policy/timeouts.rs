// @contract
// Owned state:    BackgroundChallengeTracker, CallDeadline, CsrfFailureCooldown
// Inputs/Events:  compute_bridge_timeouts, is_transient_retryable_status, transient_backoff_ms
// Forbidden:      blocking I/O or global mutable state
// Log tag:        [net.timeouts]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib net_policy

use super::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BridgeTimeoutSpec {
    pub fetch_timeout_ms: u64,
    pub csrf_timeout_ms: u64,
    pub retry_fetch_timeout_ms: u64,
    pub js_hard_cap_ms: u64,
    pub rust_ipc_timeout_secs: u64,
}

// Creating a post is user initiated and cannot be replayed on a lost response.
pub const POST_CREATION_TIMEOUTS: BridgeTimeoutSpec = BridgeTimeoutSpec {
    fetch_timeout_ms: 25_000,
    csrf_timeout_ms: 8_000,
    retry_fetch_timeout_ms: 0,
    js_hard_cap_ms: 34_000,
    rust_ipc_timeout_secs: 40,
};

// First-time Discourse AI summarization can take up to 35s to stream/generate server-side.
// Invariants: js_hard_cap_ms (45s) > csrf_timeout_ms (8s) + fetch_timeout_ms (35s) = 43s,
// and rust_ipc_timeout_secs (52s) >= js_hard_cap_ms (45s) + 5s.
pub const AI_SUMMARY_TIMEOUTS: BridgeTimeoutSpec = BridgeTimeoutSpec {
    fetch_timeout_ms: 35_000,
    csrf_timeout_ms: 8_000,
    retry_fetch_timeout_ms: 0,
    js_hard_cap_ms: 45_000,
    rust_ipc_timeout_secs: 52,
};

/// Authoritative timeout budget matrix across JS `fetch()` / `AbortSignal`, JS outer hard-cap,
/// and Rust `native_call("evaluate", ..., timeout_secs)`.
/// Invariant: `rust_ipc_timeout_secs * 1000 >= js_hard_cap_ms + 5_000` across ALL lanes!
pub fn compute_bridge_timeouts(
    is_read: bool,
    is_background: bool,
    is_timings: bool,
) -> BridgeTimeoutSpec {
    if is_timings {
        return BridgeTimeoutSpec {
            fetch_timeout_ms: 6_000,
            csrf_timeout_ms: 5_000,
            retry_fetch_timeout_ms: 5_000,
            js_hard_cap_ms: 12_000,
            rust_ipc_timeout_secs: 18,
        };
    }
    match (is_read, is_background) {
        (true, true) => BridgeTimeoutSpec {
            fetch_timeout_ms: 9_000,
            csrf_timeout_ms: 0,
            retry_fetch_timeout_ms: 7_000,
            js_hard_cap_ms: 11_000,
            rust_ipc_timeout_secs: 17,
        },
        (false, true) => BridgeTimeoutSpec {
            fetch_timeout_ms: 10_000,
            csrf_timeout_ms: 6_000,
            retry_fetch_timeout_ms: 8_000,
            js_hard_cap_ms: 17_000,
            rust_ipc_timeout_secs: 23,
        },
        (true, false) => BridgeTimeoutSpec {
            fetch_timeout_ms: 12_000,
            csrf_timeout_ms: 0,
            retry_fetch_timeout_ms: 10_000,
            js_hard_cap_ms: 22_000,
            rust_ipc_timeout_secs: 28,
        },
        (false, false) => BridgeTimeoutSpec {
            fetch_timeout_ms: 15_000,
            csrf_timeout_ms: 8_000,
            retry_fetch_timeout_ms: 12_000,
            js_hard_cap_ms: 30_000,
            rust_ipc_timeout_secs: 36,
        },
    }
}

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

#[derive(Debug, Clone, Default)]
pub struct BackgroundChallengeTracker {
    pub(super) read_waves: u32,
    pub(super) last_read_wave_at: Option<Instant>,
    pub(super) consecutive_write_hits: u32,
    pub(super) last_hit_at: Option<Instant>,
}

impl BackgroundChallengeTracker {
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

    /// Full classified variant aligned with `BackgroundChallengeTrackerState`:
    /// - resets stale counters after `BG_CHALLENGE_STALE_RESET_WINDOW` (30m)
    /// - isolates telemetry polls (`/message-bus/`, `/topics/timings`) so they NEVER escalate,
    ///   NEVER increment `consecutive_write_hits` / `read_waves`, and NEVER poison `cf_clearance`.
    pub fn note_background_challenge_classified(
        &mut self,
        is_write: bool,
        has_healthy_incumbent: bool,
        is_telemetry_poll: bool,
        now: Instant,
    ) -> bool {
        if self
            .last_hit_at
            .is_some_and(|prev| now.saturating_duration_since(prev) > BG_CHALLENGE_STALE_RESET_WINDOW)
        {
            self.reset();
        }
        if is_telemetry_poll {
            return false;
        }
        self.last_hit_at = Some(now);
        if is_write {
            self.consecutive_write_hits = self.consecutive_write_hits.saturating_add(1);
        } else {
            let is_new_wave = self
                .last_read_wave_at
                .map(|prev| now.saturating_duration_since(prev) >= BG_READ_WAVE_DEDUP_WINDOW)
                .unwrap_or(true);
            if is_new_wave {
                self.last_read_wave_at = Some(now);
                self.read_waves = self.read_waves.saturating_add(1);
            }
        }
        let write_threshold = if has_healthy_incumbent {
            BG_WRITE_ESCALATE_THRESHOLD
        } else {
            1
        };
        let read_threshold = if has_healthy_incumbent {
            BG_READ_WAVE_ESCALATE_THRESHOLD
        } else {
            2
        };
        self.consecutive_write_hits >= write_threshold || self.read_waves >= read_threshold
    }

    pub fn note_healthy_response(&mut self, is_write: bool) {
        if is_write {
            self.consecutive_write_hits = 0;
            if self.read_waves == 0 {
                self.last_hit_at = None;
            }
        } else {
            self.read_waves = 0;
            self.last_read_wave_at = None;
            if self.consecutive_write_hits == 0 {
                self.last_hit_at = None;
            }
        }
    }

    pub fn has_unresolved_write_challenges(&self) -> bool {
        self.consecutive_write_hits > 0
    }

    pub fn consecutive_write_hits(&self) -> u32 {
        self.consecutive_write_hits
    }

    pub fn read_waves(&self) -> u32 {
        self.read_waves
    }

    pub fn reset(&mut self) {
        self.read_waves = 0;
        self.last_read_wave_at = None;
        self.consecutive_write_hits = 0;
        self.last_hit_at = None;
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
    let lower_url = url.to_ascii_lowercase();
    (method.eq_ignore_ascii_case("DELETE") && lower_url.contains("/session/"))
        || (method.eq_ignore_ascii_case("POST") && lower_url.contains("/user-api-key/revoke"))
}

/// Zero-resident idle near-expiry silent refresh:
/// Triggers only when incumbent clearance age >= 10.5h, no foreground requests are active, and not verifying.
pub fn should_trigger_near_expiry_silent_refresh(
    incumbent_age_secs: Option<u64>,
    active_fg_requests: usize,
    is_verifying: bool,
) -> bool {
    if active_fg_requests > 0 || is_verifying {
        return false;
    }
    incumbent_age_secs
        .map(|age| age >= CF_NEAR_EXPIRY_SILENT_REFRESH_SECS)
        .unwrap_or(false)
}

// ============================================================================
// Mobile persistent `apiWebView` transport recycle coalescing (1:1 Android `ApiWebViewRecyclePolicy`)
// ============================================================================

pub const LONG_PAUSE_RECYCLE_THRESHOLD_MS: u64 = 300_000;
pub const SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS: u64 = 5_000;

pub fn build_api_webview_route_signature(
    ech_active: bool,
    ech_listen_port: u16,
    ech_bridge_port: u16,
    network_signature: &str,
) -> String {
    format!(
        "ech={ech_active}:port={ech_listen_port}:bridge={ech_bridge_port}:net={}",
        network_signature.trim()
    )
}

pub fn should_arm_long_resume_recycle(
    paused_at_ms: u64,
    paused_ms: u64,
    last_rebuild_at_ms: u64,
    now_ms: u64,
) -> bool {
    if paused_ms < LONG_PAUSE_RECYCLE_THRESHOLD_MS {
        return false;
    }
    if last_rebuild_at_ms > 0 {
        if paused_at_ms > 0 && last_rebuild_at_ms >= paused_at_ms {
            return false;
        }
        if now_ms.saturating_sub(last_rebuild_at_ms) < SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS {
            return false;
        }
    }
    true
}

pub fn should_skip_redundant_network_recycle(
    reason: &str,
    has_ready_healthy_webview: bool,
    current_route_signature: &str,
    last_built_route_signature: &str,
    last_rebuild_at_ms: u64,
    now_ms: u64,
) -> bool {
    if reason != "network_changed_recycle" && reason != "long_resume_recycle" {
        return false;
    }
    if !has_ready_healthy_webview {
        return false;
    }
    if current_route_signature.trim().is_empty()
        || current_route_signature != last_built_route_signature
    {
        return false;
    }
    last_rebuild_at_ms > 0
        && now_ms.saturating_sub(last_rebuild_at_ms) < SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS
}
