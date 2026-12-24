// @contract
// Owned state:    PriorityGate, AdaptiveTokenBucket, SlidingWindowPacer, EchDirectMicroPacer, BackgroundRequestPacer
// Inputs/Events:  RequestPriority, PriorityPermit, AttemptBudget, ChallengeLoopDetector
// Forbidden:      dropping permits without waking waiting tasks
// Log tag:        [net.priority_gate]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib net_policy

use super::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
#[repr(u8)]
pub enum RequestPriority {
    Low = 0,    // Background polls, timings telemetry
    Normal = 1, // Foreground GET reads
    High = 2,   // Interactive user writes (POST / PUT / DELETE / Upload)
}

pub(super) const AGING_BOOST_AFTER: Duration = Duration::from_secs(4);

pub(super) struct PriorityWaiter {
    pub(super) seq: u64,
    pub(super) priority: RequestPriority,
    pub(super) enqueued_at: Instant,
    pub(super) tx: oneshot::Sender<PriorityPermit>,
}

pub(super) struct PriorityGateState {
    pub(super) inflight: usize,
    pub(super) low_inflight: usize,
    pub(super) max_inflight: usize,
    pub(super) max_low_inflight: usize,
    pub(super) waiters: Vec<PriorityWaiter>,
}

/// Strict 3-tier priority concurrency gate:
/// - `High` (interactive writes) > `Normal` (foreground GET) > `Low` (background polls), FIFO within tier.
/// - Anti-starvation aging: any task waiting >= 4s gains +1 effective priority tier.
/// - Background cap (`max_low_inflight`): background polls can never occupy all concurrency slots.
/// - O(1) async cancellation: dropped futures automatically drop their `oneshot::Receiver` and are pruned
///   without leaking permits.
pub struct PriorityGate {
    pub(super) inner: Arc<StdMutex<PriorityGateState>>,
    pub(super) next_seq: AtomicU64,
}

pub struct PriorityPermit {
    pub(super) gate: Arc<StdMutex<PriorityGateState>>,
    pub(super) is_low: bool,
}

impl PriorityGate {
    pub fn new(max_inflight: usize, max_low_inflight: usize) -> Self {
        Self {
            inner: Arc::new(StdMutex::new(PriorityGateState {
                inflight: 0,
                low_inflight: 0,
                max_inflight: max_inflight.max(1),
                max_low_inflight: max_low_inflight.max(1).min(max_inflight.max(1)),
                waiters: Vec::new(),
            })),
            next_seq: AtomicU64::new(1),
        }
    }

    pub async fn acquire(&self, priority: RequestPriority) -> PriorityPermit {
        let rx = {
            let mut st = self.inner.lock().unwrap();
            let is_low = priority == RequestPriority::Low;
            let has_slot = st.inflight < st.max_inflight
                && (!is_low || st.low_inflight < st.max_low_inflight);
            // Fast path: grant immediately if slot available and no strictly higher-priority waiter exists.
            let higher_waiting = st.waiters.iter().any(|w| !w.tx.is_closed() && w.priority > priority);
            if has_slot && !higher_waiting {
                st.inflight += 1;
                if is_low {
                    st.low_inflight += 1;
                }
                return PriorityPermit {
                    gate: Arc::clone(&self.inner),
                    is_low,
                };
            }
            let (tx, rx) = oneshot::channel();
            let seq = self.next_seq.fetch_add(1, Ordering::Relaxed);
            st.waiters.push(PriorityWaiter {
                seq,
                priority,
                enqueued_at: Instant::now(),
                tx,
            });
            rx
        };

        match rx.await {
            Ok(permit) => permit,
            // Should never happen while gate lives, fallback safely.
            Err(_) => PriorityPermit {
                gate: Arc::clone(&self.inner),
                is_low: priority == RequestPriority::Low,
            },
        }
    }

    pub fn stats(&self) -> (usize, usize) {
        let st = self.inner.lock().unwrap();
        let live_waiters = st.waiters.iter().filter(|w| !w.tx.is_closed()).count();
        (st.inflight, live_waiters)
    }
}

pub(super) fn collect_next_waiters_locked(
    gate: &Arc<StdMutex<PriorityGateState>>,
    st: &mut PriorityGateState,
) -> Vec<(oneshot::Sender<PriorityPermit>, PriorityPermit)> {
    let mut to_send: Vec<(oneshot::Sender<PriorityPermit>, PriorityPermit)> = Vec::new();
    let now = Instant::now();
    // Prune cancelled futures first.
    st.waiters.retain(|w| !w.tx.is_closed());

    while st.inflight < st.max_inflight && !st.waiters.is_empty() {
        let best_idx = st
            .waiters
            .iter()
            .enumerate()
            .filter(|(_, w)| {
                w.priority != RequestPriority::Low || st.low_inflight < st.max_low_inflight
            })
            .max_by(|(_, a), (_, b)| {
                let eff_a = (a.priority as u8)
                    .saturating_add(u8::from(now.saturating_duration_since(a.enqueued_at) >= AGING_BOOST_AFTER))
                    .min(RequestPriority::High as u8);
                let eff_b = (b.priority as u8)
                    .saturating_add(u8::from(now.saturating_duration_since(b.enqueued_at) >= AGING_BOOST_AFTER))
                    .min(RequestPriority::High as u8);
                eff_a.cmp(&eff_b).then_with(|| b.seq.cmp(&a.seq))
            })
            .map(|(idx, _)| idx);

        let Some(idx) = best_idx else {
            break;
        };
        let waiter = st.waiters.swap_remove(idx);
        let is_low = waiter.priority == RequestPriority::Low;
        st.inflight += 1;
        if is_low {
            st.low_inflight += 1;
        }
        to_send.push((
            waiter.tx,
            PriorityPermit {
                gate: Arc::clone(gate),
                is_low,
            },
        ));
    }
    to_send
}

impl Drop for PriorityPermit {
    fn drop(&mut self) {
        let to_send = {
            let mut st = self.gate.lock().unwrap();
            st.inflight = st.inflight.saturating_sub(1);
            if self.is_low {
                st.low_inflight = st.low_inflight.saturating_sub(1);
            }
            collect_next_waiters_locked(&self.gate, &mut st)
        };
        // Send outside mutex! If receiver dropped in the tiny race window, `Err(permit)` drops `permit`,
        // which automatically releases the slot and re-dispatches to the next waiter.
        for (tx, permit) in to_send {
            let _ = tx.send(permit);
        }
    }
}

// ============================================================================
// 4. AdaptiveTokenBucket — AIMD Congestion-Controlled Smooth Pacer
// ============================================================================

pub struct AdaptiveTokenBucket {
    pub(super) tokens: f64,
    pub(super) capacity: f64,
    pub(super) refill_per_sec: f64,
    pub(super) min_refill_per_sec: f64,
    pub(super) max_refill_per_sec: f64,
    pub(super) last_refill: Instant,
}

impl AdaptiveTokenBucket {
    pub fn new(capacity: f64, nominal_rate: f64, min_rate: f64, max_rate: f64) -> Self {
        Self {
            tokens: capacity,
            capacity,
            refill_per_sec: nominal_rate.clamp(min_rate, max_rate),
            min_refill_per_sec: min_rate,
            max_refill_per_sec: max_rate,
            last_refill: Instant::now(),
        }
    }

    fn refill_to(&mut self, now: Instant) {
        let elapsed = now.saturating_duration_since(self.last_refill).as_secs_f64();
        if elapsed > 0.0 {
            self.tokens = (self.tokens + elapsed * self.refill_per_sec).min(self.capacity);
            self.last_refill = now;
        }
    }

    /// Reserves 1 request slot using virtual-time debt so concurrent bursts glide smoothly
    /// without thundering herds or holding a mutex across `.await`.
    pub fn reserve(&mut self, now: Instant, min_floor: f64) -> Duration {
        self.refill_to(now);
        let needed_level = 1.0 + min_floor;
        let wait_secs = if self.tokens >= needed_level {
            0.0
        } else {
            ((needed_level - self.tokens) / self.refill_per_sec).min(6.5)
        };
        self.tokens -= 1.0;
        Duration::from_secs_f64(wait_secs)
    }

    /// AIMD multiplicative decrease on genuine 429 rate-limit: cuts send rate cleanly and drains burst debt.
    pub fn on_rate_limit(&mut self, now: Instant) {
        self.refill_to(now);
        self.refill_per_sec = (self.refill_per_sec * 0.55).max(self.min_refill_per_sec);
        if self.tokens > 0.0 {
            self.tokens = 0.0;
        }
    }

    /// AIMD additive increase on healthy 2xx response: gently restores send rate back to nominal ceiling.
    pub fn on_success(&mut self, now: Instant) {
        self.refill_to(now);
        if self.refill_per_sec < self.max_refill_per_sec {
            self.refill_per_sec = (self.refill_per_sec + 0.12).min(self.max_refill_per_sec);
        }
    }

    pub fn current_rate(&self) -> f64 {
        self.refill_per_sec
    }
}

/// Keep the initial burst responsive. Separate delayed reservations even when
/// several old slots expire at the exact same instant.
pub struct SlidingWindowPacer {
    pub(super) max_per_window: usize,
    pub(super) window: Duration,
    pub(super) scheduled: std::collections::VecDeque<Instant>,
    pub(super) next_queued_slot: Option<Instant>,
}

impl SlidingWindowPacer {
    pub fn new(max_per_window: usize, window: Duration) -> Self {
        Self {
            max_per_window: max_per_window.max(1),
            window,
            scheduled: std::collections::VecDeque::with_capacity(max_per_window.max(1) + 2),
            next_queued_slot: None,
        }
    }

    pub fn reserve(&mut self, now: Instant) -> Duration {
        while let Some(&front) = self.scheduled.front() {
            if now.saturating_duration_since(front) >= self.window {
                self.scheduled.pop_front();
            } else {
                break;
            }
        }
        let available = if self.scheduled.len() >= self.max_per_window {
            self.scheduled.pop_front().unwrap_or(now) + self.window
        } else {
            now
        };
        let departure = now.max(available).max(self.next_queued_slot.unwrap_or(now));
        self.next_queued_slot = (departure > now).then(|| departure + Duration::from_millis(100));
        self.scheduled.push_back(departure);
        departure.saturating_duration_since(now)
    }

    pub fn reset(&mut self) {
        self.scheduled.clear();
        self.next_queued_slot = None;
    }
}

/// Gentle micro-pacer active strictly under unproxied `Native ECH` direct routing (`ech_active == true`):
/// - Lets the first 3 requests in any 6s sliding window pass at `0ms` so startup & normal browsing stay instant;
/// - Gently spaces the 4th+ rapid request within 6s by `280ms` (capped at `1400ms`), smoothing burst spikes
///   against the single pinned Cloudflare Anycast edge IP;
/// - Zero-cost no-op (`0ms`) whenever a local proxy, TUN/VPN, Fake-IP gateway, or `system_default` is active.
pub struct EchDirectMicroPacer {
    pub(super) free_burst: usize,
    pub(super) window: Duration,
    pub(super) step_spacing: Duration,
    pub(super) max_wait: Duration,
    pub(super) scheduled: std::collections::VecDeque<Instant>,
}

impl Default for EchDirectMicroPacer {
    fn default() -> Self {
        Self::new(
            3,
            Duration::from_secs(6),
            Duration::from_millis(280),
            Duration::from_millis(1_400),
        )
    }
}

impl EchDirectMicroPacer {
    pub fn new(
        free_burst: usize,
        window: Duration,
        step_spacing: Duration,
        max_wait: Duration,
    ) -> Self {
        Self {
            free_burst: free_burst.max(1),
            window,
            step_spacing,
            max_wait,
            scheduled: std::collections::VecDeque::with_capacity(free_burst.max(1) + 4),
        }
    }

    pub fn reserve(&mut self, ech_active: bool, now: Instant) -> Duration {
        if !ech_active {
            return Duration::ZERO;
        }
        while let Some(&front) = self.scheduled.front() {
            if now.saturating_duration_since(front) >= self.window {
                self.scheduled.pop_front();
            } else {
                break;
            }
        }
        if self.scheduled.len() < self.free_burst {
            self.scheduled.push_back(now);
            return Duration::ZERO;
        }
        let last = self.scheduled.back().copied().unwrap_or(now);
        let departure = now.max(last + self.step_spacing).min(now + self.max_wait);
        self.scheduled.push_back(departure);
        departure.saturating_duration_since(now)
    }

    pub fn reset(&mut self) {
        self.scheduled.clear();
    }
}

/// Dedicated background-lane pacer (`Discourse-Background: true`) that caps passive background
/// burst density (e.g. timings + notifications + profile summary + top prefetch) and briefly yields
/// right after a foreground navigation so shared proxy IPs reserve burst headroom for user clicks.
pub struct BackgroundRequestPacer {
    pub(super) min_spacing: Duration,
    pub(super) post_fg_hold: Duration,
    pub(super) max_wait: Duration,
    pub(super) last_bg_slot: Option<Instant>,
    pub(super) fg_quiet_until: Option<Instant>,
}

impl Default for BackgroundRequestPacer {
    fn default() -> Self {
        Self::new(
            Duration::from_millis(1_500),
            Duration::from_millis(2_000),
            Duration::from_millis(4_500),
        )
    }
}

impl BackgroundRequestPacer {
    pub fn new(min_spacing: Duration, post_fg_hold: Duration, max_wait: Duration) -> Self {
        Self {
            min_spacing,
            post_fg_hold,
            max_wait,
            last_bg_slot: None,
            fg_quiet_until: None,
        }
    }

    pub fn note_foreground(&mut self, now: Instant) {
        let next_until = now + self.post_fg_hold;
        self.fg_quiet_until = Some(match self.fg_quiet_until {
            Some(prev) => prev.max(next_until),
            None => next_until,
        });
    }

    pub fn reserve(&mut self, now: Instant, is_exempt_interactive_bg: bool) -> Duration {
        if is_exempt_interactive_bg {
            return Duration::ZERO;
        }
        let mut next_allowed = now;
        if let Some(fg_until) = self.fg_quiet_until {
            if fg_until > next_allowed {
                next_allowed = fg_until;
            }
        }
        if let Some(last) = self.last_bg_slot {
            let spaced = last + self.min_spacing;
            if spaced > next_allowed {
                next_allowed = spaced;
            }
        }
        let capped = next_allowed.min(now + self.max_wait);
        self.last_bg_slot = Some(capped);
        capped.saturating_duration_since(now)
    }

    pub fn reset(&mut self) {
        self.last_bg_slot = None;
        self.fg_quiet_until = None;
    }
}

// ============================================================================
// 5. Complete RFC 7231 + X-RateLimit-Reset + Discourse Retry-After Parser
// ============================================================================

/// Extracts exact wait seconds from a 429/503 response using the single canonical parser
/// in `unified_net_guard::server_retry_after_ms` across Desktop, Android, HarmonyOS, and iOS.
pub fn parse_retry_after_secs(
    retry_after_header: Option<&str>,
    ratelimit_reset_header: Option<&str>,
    body: &str,
    now_epoch_secs: i64,
) -> Option<u64> {
    let body_opt = (!body.trim().is_empty()).then_some(body);
    crate::unified_net_guard::server_retry_after_ms(
        retry_after_header,
        ratelimit_reset_header,
        body_opt,
        now_epoch_secs.saturating_mul(1_000),
    )
    .and_then(|ms| (ms > 0).then_some((ms as u64) / 1_000))
}

// ============================================================================
// 6. Structural AttemptBudget & Jittered Idempotent 5xx Backoff
// ============================================================================

/// Structural anti-loop budget for a single request lifecycle.
#[derive(Debug, Clone, Copy)]
pub struct AttemptBudget {
    pub transient_used: u8,
    pub max_transient: u8,
    pub cf_used: u8,
    pub max_cf: u8,
}

impl AttemptBudget {
    pub fn for_request(idempotent: bool) -> Self {
        Self {
            transient_used: 0,
            max_transient: if idempotent { 2 } else { 0 },
            cf_used: 0,
            max_cf: 1,
        }
    }

    pub fn try_consume_transient(&mut self) -> Option<u8> {
        if self.transient_used < self.max_transient {
            let attempt_idx = self.transient_used;
            self.transient_used += 1;
            Some(attempt_idx)
        } else {
            None
        }
    }

    pub fn try_consume_cf(&mut self) -> bool {
        if self.cf_used < self.max_cf {
            self.cf_used += 1;
            true
        } else {
            false
        }
    }
}

pub fn is_transient_retryable_status(status: u16, is_challenge: bool) -> bool {
    !is_challenge && matches!(status, 502 | 503 | 504)
}

/// Computes decorrelated jittered backoff (ms) for transient 502/503/504 / network errors.
/// `jitter_unit` is in `[0.0, 1.0)`.
pub fn transient_backoff_ms(attempt_idx: u8, jitter_unit: f64) -> u64 {
    let base_ms: f64 = match attempt_idx {
        0 => 550.0,
        1 => 1350.0,
        _ => 2400.0,
    };
    let clamped = jitter_unit.clamp(0.0, 0.999);
    // ±30% jitter prevents synchronized retry storms across concurrent requests
    let factor = 0.70 + clamped * 0.60;
    (base_ms * factor).round() as u64
}

/// Detects Cloudflare `HTTP 429 [cf-mitigated: challenge]` verification loops:
/// - Tracks interactive verification passes within a 15-minute sliding window.
/// - Tracks challenge-429 hits within a 10-minute sliding window (for `chl429` diagnostics).
/// - Triggers loop guidance when >= 2 passes occurred in 15 minutes AND a foreground challenge-429 occurs
///   within 10 minutes of the latest pass.
/// - Supports per-network-signature 24-hour user dismissal.
#[derive(Debug, Default)]
pub struct ChallengeLoopDetector {
    pub(super) verify_passes_ms: VecDeque<u64>,
    pub(super) challenge_429_hits_ms: VecDeque<u64>,
    pub(super) last_pass_at_ms: Option<u64>,
    pub(super) last_loop_hit_ms: Option<u64>,
    pub(super) last_sticky_rotate_at_ms: Option<u64>,
    pub(super) dismissed_until_by_net: HashMap<String, u64>,
}

impl ChallengeLoopDetector {
    pub const PASS_WINDOW_MS: u64 = 15 * 60 * 1_000;
    pub const POST_PASS_CHALLENGE_WINDOW_MS: u64 = 10 * 60 * 1_000;
    pub const RECENT_429_WINDOW_MS: u64 = 10 * 60 * 1_000;
    pub const DISMISS_TTL_MS: u64 = 24 * 60 * 60 * 1_000;
    pub const SHORT_POST_PASS_ROTATE_WINDOW_MS: u64 = 5 * 60 * 1_000;
    pub const STICKY_ROTATE_COOLDOWN_MS: u64 = 60_000;

    fn prune(&mut self, now_ms: u64) {
        while let Some(&front) = self.verify_passes_ms.front() {
            if now_ms.saturating_sub(front) > Self::PASS_WINDOW_MS {
                self.verify_passes_ms.pop_front();
            } else {
                break;
            }
        }
        while let Some(&front) = self.challenge_429_hits_ms.front() {
            if now_ms.saturating_sub(front) > Self::RECENT_429_WINDOW_MS {
                self.challenge_429_hits_ms.pop_front();
            } else {
                break;
            }
        }
        self.dismissed_until_by_net.retain(|_, &mut until| until > now_ms);
        if self.verify_passes_ms.len() < 2
            || self.last_loop_hit_ms.is_some_and(|t| now_ms.saturating_sub(t) > Self::RECENT_429_WINDOW_MS)
        {
            self.last_loop_hit_ms = None;
        }
    }

    pub fn note_verify_passed(&mut self, now_ms: u64) {
        self.prune(now_ms);
        self.verify_passes_ms.push_back(now_ms);
        self.last_pass_at_ms = Some(now_ms);
    }

    pub fn note_background_challenge_429(&mut self, now_ms: u64) {
        // Background reads count for diagnostics only, including after a successful verification.
        self.prune(now_ms);
        self.challenge_429_hits_ms.push_back(now_ms);
    }

    pub fn note_challenge_429(&mut self, now_ms: u64) -> bool {
        self.prune(now_ms);
        self.challenge_429_hits_ms.push_back(now_ms);
        let recently_passed = self
            .last_pass_at_ms
            .is_some_and(|t| now_ms >= t && now_ms - t <= Self::POST_PASS_CHALLENGE_WINDOW_MS);
        if self.verify_passes_ms.len() >= 2 && recently_passed {
            self.last_loop_hit_ms = Some(now_ms);
        }
        self.last_loop_hit_ms.is_some()
    }

    pub fn is_loop_detected(&mut self, now_ms: u64) -> bool {
        self.prune(now_ms);
        self.last_loop_hit_ms.is_some()
    }

    pub fn should_show_hint(&mut self, net_sig: &str, now_ms: u64) -> bool {
        self.prune(now_ms);
        if self.last_loop_hit_ms.is_none() {
            return false;
        }
        let key = if net_sig.trim().is_empty() {
            "unknown"
        } else {
            net_sig.trim()
        };
        !self
            .dismissed_until_by_net
            .get(key)
            .is_some_and(|&until| until > now_ms)
    }

    pub fn dismiss_hint(&mut self, net_sig: &str, now_ms: u64) {
        self.prune(now_ms);
        let key = if net_sig.trim().is_empty() {
            "unknown"
        } else {
            net_sig.trim()
        };
        self.dismissed_until_by_net
            .insert(key.to_string(), now_ms.saturating_add(Self::DISMISS_TTL_MS));
    }

    pub fn recent_challenge_429_count(&mut self, now_ms: u64) -> usize {
        self.prune(now_ms);
        self.challenge_429_hits_ms.len()
    }

    pub fn last_pass_age_secs(&self, now_ms: u64) -> Option<u64> {
        self.last_pass_at_ms
            .map(|t| now_ms.saturating_sub(t) / 1_000)
    }

    pub fn should_rotate_ech_sticky_ip_on_challenge_429(
        &mut self,
        ech_active: bool,
        verifying: bool,
        now_ms: u64,
    ) -> bool {
        if !ech_active || verifying {
            return false;
        }
        self.prune(now_ms);
        if self
            .last_sticky_rotate_at_ms
            .is_some_and(|t| now_ms >= t && now_ms - t < Self::STICKY_ROTATE_COOLDOWN_MS)
        {
            return false;
        }
        let short_post_pass_repeat = self
            .last_pass_at_ms
            .is_some_and(|t| now_ms >= t && now_ms - t <= Self::SHORT_POST_PASS_ROTATE_WINDOW_MS);
        let repeated_recent_challenge_429 = self.challenge_429_hits_ms.len() >= 2;
        if !short_post_pass_repeat && !repeated_recent_challenge_429 && self.last_loop_hit_ms.is_none() {
            return false;
        }
        self.last_sticky_rotate_at_ms = Some(now_ms);
        true
    }

    pub fn reset_on_network_change(&mut self) {
        self.verify_passes_ms.clear();
        self.challenge_429_hits_ms.clear();
        self.last_pass_at_ms = None;
        self.last_loop_hit_ms = None;
        self.last_sticky_rotate_at_ms = None;
    }

    pub fn reset_all(&mut self) {
        self.reset_on_network_change();
        self.dismissed_until_by_net.clear();
    }
}

// ============================================================================
// Unit Tests
// ============================================================================
