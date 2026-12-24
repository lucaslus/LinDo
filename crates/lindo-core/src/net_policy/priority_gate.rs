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
// 4. AdaptiveTokenBucket & Pacers (delegate to canonical `crate::net::rate_pacer`)
// ============================================================================

pub struct AdaptiveTokenBucket {
    clock: MonotonicMsClock,
    inner: crate::net::rate_pacer::AdaptiveTokenBucketState,
}

impl AdaptiveTokenBucket {
    pub fn new(capacity: f64, nominal_rate: f64, min_rate: f64, max_rate: f64) -> Self {
        let clock = MonotonicMsClock::default();
        let now_ms = clock.to_ms(Instant::now());
        Self {
            clock,
            inner: crate::net::rate_pacer::AdaptiveTokenBucketState::with_options(
                nominal_rate,
                min_rate,
                max_rate,
                capacity,
                now_ms,
                6_500,
                false,
            ),
        }
    }

    /// Reserves 1 request slot using virtual-time debt so concurrent bursts glide smoothly
    /// without thundering herds or holding a mutex across `.await`.
    pub fn reserve(&mut self, now: Instant, min_floor: f64) -> Duration {
        let now_ms = self.clock.to_ms(now);
        let wait_ms = self.inner.reserve_delay_with_floor_ms(now_ms, 1.0, min_floor);
        Duration::from_millis(wait_ms.max(0) as u64)
    }

    /// AIMD multiplicative decrease on genuine 429 rate-limit: cuts send rate cleanly and drains burst debt.
    pub fn on_rate_limit(&mut self, now: Instant) {
        let now_ms = self.clock.to_ms(now);
        self.inner.on_true_429(now_ms);
    }

    /// AIMD additive increase on healthy 2xx response: gently restores send rate back to nominal ceiling.
    pub fn on_success(&mut self, now: Instant) {
        let now_ms = self.clock.to_ms(now);
        self.inner.on_success_2xx_at(now_ms);
    }

    pub fn current_rate(&self) -> f64 {
        self.inner.current_rate()
    }
}

/// Keep the initial burst responsive. Separate delayed reservations even when
/// several old slots expire at the exact same instant.
pub struct SlidingWindowPacer {
    clock: MonotonicMsClock,
    inner: crate::net::rate_pacer::SlidingWindowPacerState,
}

impl SlidingWindowPacer {
    pub fn new(max_per_window: usize, window: Duration) -> Self {
        Self {
            clock: MonotonicMsClock::default(),
            inner: crate::net::rate_pacer::SlidingWindowPacerState::new(
                max_per_window,
                window.as_millis().min(i64::MAX as u128) as i64,
            ),
        }
    }

    pub fn reserve(&mut self, now: Instant) -> Duration {
        let now_ms = self.clock.to_ms(now);
        let wait_ms = self.inner.reserve_delay_ms(now_ms);
        Duration::from_millis(wait_ms.max(0) as u64)
    }

    pub fn reset(&mut self) {
        self.clock.reset();
        self.inner.reset();
    }
}

/// Gentle micro-pacer active strictly under unproxied `Native ECH` direct routing (`ech_active == true`).
pub struct EchDirectMicroPacer {
    clock: MonotonicMsClock,
    inner: crate::net::rate_pacer::EchDirectMicroPacerState,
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
            clock: MonotonicMsClock::default(),
            inner: crate::net::rate_pacer::EchDirectMicroPacerState::new(
                free_burst.max(1),
                window.as_millis().min(i64::MAX as u128) as i64,
                step_spacing.as_millis().min(i64::MAX as u128) as i64,
                max_wait.as_millis().min(i64::MAX as u128) as i64,
            ),
        }
    }

    pub fn reserve(&mut self, ech_active: bool, now: Instant) -> Duration {
        let now_ms = self.clock.to_ms(now);
        let wait_ms = self.inner.reserve_delay_ms(ech_active, now_ms);
        Duration::from_millis(wait_ms.max(0) as u64)
    }

    pub fn reset(&mut self) {
        self.clock.reset();
        self.inner.reset();
    }
}

/// Dedicated background-lane pacer (`Discourse-Background: true`).
pub struct BackgroundRequestPacer {
    clock: MonotonicMsClock,
    inner: crate::net::rate_pacer::BackgroundRequestPacerState,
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
            clock: MonotonicMsClock::default(),
            inner: crate::net::rate_pacer::BackgroundRequestPacerState::new(
                min_spacing.as_millis().min(i64::MAX as u128) as i64,
                post_fg_hold.as_millis().min(i64::MAX as u128) as i64,
                max_wait.as_millis().min(i64::MAX as u128) as i64,
            ),
        }
    }

    pub fn note_foreground(&mut self, now: Instant) {
        let now_ms = self.clock.to_ms(now);
        self.inner.note_foreground_navigation(now_ms);
    }

    pub fn reserve(&mut self, now: Instant, is_exempt_interactive_bg: bool) -> Duration {
        let now_ms = self.clock.to_ms(now);
        let wait_ms = self.inner.reserve_delay_ms(now_ms, is_exempt_interactive_bg);
        Duration::from_millis(wait_ms.max(0) as u64)
    }

    pub fn reset(&mut self) {
        self.clock.reset();
        self.inner.reset();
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

/// Detects Cloudflare `HTTP 429 [cf-mitigated: challenge]` verification loops
/// (delegates 100% to canonical `crate::net::verify_coordinator::ChallengeLoopDetectorState`).
#[derive(Debug)]
pub struct ChallengeLoopDetector {
    inner: Arc<StdMutex<crate::net::verify_coordinator::ChallengeLoopDetectorState>>,
}

impl Default for ChallengeLoopDetector {
    fn default() -> Self {
        Self {
            inner: Arc::new(StdMutex::new(
                crate::net::verify_coordinator::ChallengeLoopDetectorState::new(
                    Self::PASS_WINDOW_MS as i64,
                    Self::POST_PASS_CHALLENGE_WINDOW_MS as i64,
                    Self::RECENT_429_WINDOW_MS as i64,
                    Self::DISMISS_TTL_MS as i64,
                ),
            )),
        }
    }
}

impl ChallengeLoopDetector {
    pub(crate) fn from_shared(
        inner: Arc<StdMutex<crate::net::verify_coordinator::ChallengeLoopDetectorState>>,
    ) -> Self {
        Self { inner }
    }

    pub const PASS_WINDOW_MS: u64 = 15 * 60 * 1_000;
    pub const POST_PASS_CHALLENGE_WINDOW_MS: u64 = 10 * 60 * 1_000;
    pub const RECENT_429_WINDOW_MS: u64 = 10 * 60 * 1_000;
    pub const DISMISS_TTL_MS: u64 = 24 * 60 * 60 * 1_000;
    pub const SHORT_POST_PASS_ROTATE_WINDOW_MS: u64 = 5 * 60 * 1_000;
    pub const STICKY_ROTATE_COOLDOWN_MS: u64 = 60_000;

    pub fn note_verify_passed(&mut self, now_ms: u64) {
        self.inner
            .lock()
            .unwrap()
            .note_verify_passed(now_ms.min(i64::MAX as u64) as i64);
    }

    pub fn note_background_challenge_429(&mut self, now_ms: u64) {
        let _ = self
            .inner
            .lock()
            .unwrap()
            .note_challenge_429(now_ms.min(i64::MAX as u64) as i64, true);
    }

    pub fn note_challenge_429(&mut self, now_ms: u64) -> bool {
        self.inner
            .lock()
            .unwrap()
            .note_challenge_429(now_ms.min(i64::MAX as u64) as i64, false)
    }

    pub fn is_loop_detected(&mut self, now_ms: u64) -> bool {
        self.inner
            .lock()
            .unwrap()
            .is_loop_detected(now_ms.min(i64::MAX as u64) as i64)
    }

    pub fn should_show_hint(&mut self, net_sig: &str, now_ms: u64) -> bool {
        self.inner
            .lock()
            .unwrap()
            .should_show_hint(net_sig, now_ms.min(i64::MAX as u64) as i64)
    }

    pub fn dismiss_hint(&mut self, net_sig: &str, now_ms: u64) {
        self.inner
            .lock()
            .unwrap()
            .dismiss_hint(net_sig, now_ms.min(i64::MAX as u64) as i64);
    }

    pub fn recent_challenge_429_count(&mut self, now_ms: u64) -> usize {
        self.inner
            .lock()
            .unwrap()
            .recent_challenge_429_count(now_ms.min(i64::MAX as u64) as i64)
    }

    pub fn last_pass_age_secs(&self, now_ms: u64) -> Option<u64> {
        self.inner
            .lock()
            .unwrap()
            .last_pass_age_secs(now_ms.min(i64::MAX as u64) as i64)
            .map(|s| s.max(0) as u64)
    }

    pub fn should_rotate_ech_sticky_ip_on_challenge_429(
        &mut self,
        ech_active: bool,
        verifying: bool,
        now_ms: u64,
    ) -> bool {
        self.inner
            .lock()
            .unwrap()
            .should_rotate_ech_sticky_ip_on_challenge_429(
                ech_active,
                verifying,
                now_ms.min(i64::MAX as u64) as i64,
            )
    }

    pub fn reset_on_network_change(&mut self) {
        self.inner.lock().unwrap().reset(false);
    }

    pub fn reset_all(&mut self) {
        self.inner.lock().unwrap().reset(true);
    }
}

// ============================================================================
// Unit Tests
// ============================================================================
