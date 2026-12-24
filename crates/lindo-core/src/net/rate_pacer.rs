// @contract
// Owned state:    AdaptiveTokenBucketState, SlidingWindowPacerState, EchDirectMicroPacerState, BackgroundRequestPacerState
// Inputs/Events:  reserve_delay_ms, on_true_429, on_success
// Forbidden:      blocking sleeps while holding pacer lock
// Log tag:        [net.rate_pacer]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

use std::collections::VecDeque;

#[derive(Debug, Clone)]
pub struct AdaptiveTokenBucketState {
    pub(super) initial_rate: f64,
    pub(super) min_rate: f64,
    pub(super) max_rate: f64,
    pub(super) max_burst: f64,
    pub(super) max_wait_ms: i64,
    pub(super) scale_burst: bool,
    pub(super) rate: f64,
    pub(super) tokens: f64,
    pub(super) last_refill_ms: i64,
    pub(super) total_429_count: i32,
}

impl AdaptiveTokenBucketState {
    pub fn new(initial_rate: f64, min_rate: f64, max_rate: f64, max_burst: f64, now_ms: i64) -> Self {
        Self::with_options(initial_rate, min_rate, max_rate, max_burst, now_ms, 4_000, true)
    }

    pub fn with_options(
        initial_rate: f64,
        min_rate: f64,
        max_rate: f64,
        max_burst: f64,
        now_ms: i64,
        max_wait_ms: i64,
        scale_burst: bool,
    ) -> Self {
        let lo = min_rate.min(max_rate);
        let hi = max_rate.max(min_rate);
        Self {
            initial_rate,
            min_rate: lo,
            max_rate: hi,
            max_burst,
            max_wait_ms: max_wait_ms.max(0),
            scale_burst,
            rate: initial_rate.clamp(lo, hi),
            tokens: max_burst,
            last_refill_ms: now_ms,
            total_429_count: 0,
        }
    }

    pub fn current_rate(&self) -> f64 {
        self.rate
    }

    pub fn total_429s(&self) -> i32 {
        self.total_429_count
    }

    pub fn effective_burst(&self) -> f64 {
        if !self.scale_burst || self.total_429_count == 0 || self.rate >= self.initial_rate {
            return self.max_burst;
        }
        let scaled = self.max_burst * (self.rate / self.initial_rate.max(0.1));
        scaled.min(self.max_burst).max(2.0)
    }

    pub fn refill_to_ms(&mut self, now_ms: i64) {
        let elapsed_sec = (now_ms - self.last_refill_ms).max(0) as f64 / 1000.0;
        if elapsed_sec > 0.0 {
            self.tokens = self.effective_burst().min(self.tokens + elapsed_sec * self.rate);
            self.last_refill_ms = now_ms;
        }
    }

    pub fn reserve_delay_ms(&mut self, now_ms: i64, cost: f64) -> i64 {
        self.reserve_delay_with_floor_ms(now_ms, cost, 0.0)
    }

    pub fn reserve_delay_with_floor_ms(&mut self, now_ms: i64, cost: f64, min_floor: f64) -> i64 {
        self.refill_to_ms(now_ms);
        let needed_level = cost + min_floor;
        let wait_ms = if self.tokens >= needed_level {
            0
        } else {
            let wait_sec = (needed_level - self.tokens) / self.rate.max(0.2);
            ((wait_sec * 1000.0) as i64).clamp(0, self.max_wait_ms)
        };
        self.tokens -= cost;
        wait_ms
    }

    pub fn on_true_429(&mut self, now_ms: i64) {
        self.refill_to_ms(now_ms);
        self.total_429_count += 1;
        self.rate = (self.rate * 0.55).max(self.min_rate);
        self.tokens = self.tokens.min(0.0);
        self.last_refill_ms = now_ms;
    }

    pub fn on_success_2xx(&mut self) {
        self.rate = (self.rate + 0.12).min(self.max_rate);
    }

    pub fn on_success_2xx_at(&mut self, now_ms: i64) {
        self.refill_to_ms(now_ms);
        self.on_success_2xx();
    }

    pub fn reset(&mut self, now_ms: i64) {
        self.rate = self.initial_rate.clamp(self.min_rate, self.max_rate);
        self.tokens = self.max_burst;
        self.last_refill_ms = now_ms;
        self.total_429_count = 0;
    }
}

#[derive(Debug, Clone)]
pub struct SlidingWindowPacerState {
    pub(super) max_per_window: usize,
    pub(super) window_ms: i64,
    pub(super) scheduled_departures_ms: VecDeque<i64>,
    pub(super) next_queued_slot_ms: Option<i64>,
}

impl SlidingWindowPacerState {
    pub fn new(max_per_window: usize, window_ms: i64) -> Self {
        Self {
            max_per_window: max_per_window.max(1),
            window_ms: window_ms.max(1),
            scheduled_departures_ms: VecDeque::new(),
            next_queued_slot_ms: None,
        }
    }

    pub fn reserve_delay_ms(&mut self, now_ms: i64) -> i64 {
        let cutoff = now_ms - self.window_ms;
        while let Some(&front) = self.scheduled_departures_ms.front() {
            if front <= cutoff {
                self.scheduled_departures_ms.pop_front();
            } else {
                break;
            }
        }
        let available = if self.scheduled_departures_ms.len() >= self.max_per_window {
            self.scheduled_departures_ms.pop_front().unwrap_or(now_ms) + self.window_ms
        } else {
            now_ms
        };
        let departure_at = now_ms
            .max(available)
            .max(self.next_queued_slot_ms.unwrap_or(now_ms));
        self.next_queued_slot_ms = if departure_at > now_ms {
            Some(departure_at + 100)
        } else {
            None
        };
        self.scheduled_departures_ms.push_back(departure_at);
        (departure_at - now_ms).max(0)
    }

    pub fn reset(&mut self) {
        self.scheduled_departures_ms.clear();
        self.next_queued_slot_ms = None;
    }
}

#[derive(Debug, Clone)]
pub struct EchDirectMicroPacerState {
    pub(super) free_burst: usize,
    pub(super) window_ms: i64,
    pub(super) step_spacing_ms: i64,
    pub(super) max_wait_ms: i64,
    pub(super) scheduled_departures_ms: VecDeque<i64>,
}

impl EchDirectMicroPacerState {
    pub fn new(free_burst: usize, window_ms: i64, step_spacing_ms: i64, max_wait_ms: i64) -> Self {
        Self {
            free_burst,
            window_ms: window_ms.max(1),
            step_spacing_ms: step_spacing_ms.max(0),
            max_wait_ms: max_wait_ms.max(0),
            scheduled_departures_ms: VecDeque::new(),
        }
    }

    pub fn reserve_delay_ms(&mut self, ech_active: bool, now_ms: i64) -> i64 {
        if !ech_active {
            return 0;
        }
        let cutoff = now_ms - self.window_ms;
        while let Some(&front) = self.scheduled_departures_ms.front() {
            if front <= cutoff {
                self.scheduled_departures_ms.pop_front();
            } else {
                break;
            }
        }
        if self.scheduled_departures_ms.len() < self.free_burst {
            self.scheduled_departures_ms.push_back(now_ms);
            return 0;
        }
        let last_dep = self.scheduled_departures_ms.back().copied().unwrap_or(now_ms);
        let departure_at = (now_ms + self.max_wait_ms).min(now_ms.max(last_dep + self.step_spacing_ms));
        self.scheduled_departures_ms.push_back(departure_at);
        (departure_at - now_ms).max(0)
    }

    pub fn reset(&mut self) {
        self.scheduled_departures_ms.clear();
    }
}

/// Dedicated background-lane pacer (`Discourse-Background: true`) aligned with `v1.1.73`:
/// - `1,500ms` minimum spacing between passive background requests;
/// - `2,000ms` quiet hold immediately after foreground navigation;
/// - `4,500ms` max wait cap;
/// - `is_exempt_interactive_bg` bypasses with `0ms` delay.
#[derive(Debug, Clone)]
pub struct BackgroundRequestPacerState {
    pub(super) min_spacing_ms: i64,
    pub(super) post_foreground_hold_ms: i64,
    pub(super) max_wait_ms: i64,
    pub(super) last_bg_slot_ms: i64,
    pub(super) foreground_quiet_until_ms: i64,
}

impl Default for BackgroundRequestPacerState {
    fn default() -> Self {
        Self::new(1_500, 2_000, 4_500)
    }
}

impl BackgroundRequestPacerState {
    pub fn new(min_spacing_ms: i64, post_foreground_hold_ms: i64, max_wait_ms: i64) -> Self {
        Self {
            min_spacing_ms: min_spacing_ms.max(0),
            post_foreground_hold_ms: post_foreground_hold_ms.max(0),
            max_wait_ms: max_wait_ms.max(0),
            last_bg_slot_ms: i64::MIN,
            foreground_quiet_until_ms: i64::MIN,
        }
    }

    pub fn note_foreground_navigation(&mut self, now_ms: i64) {
        let next_until = now_ms.saturating_add(self.post_foreground_hold_ms);
        if next_until > self.foreground_quiet_until_ms {
            self.foreground_quiet_until_ms = next_until;
        }
    }

    pub fn reserve_delay_ms(&mut self, now_ms: i64, is_exempt_interactive_bg: bool) -> i64 {
        if is_exempt_interactive_bg {
            return 0;
        }
        let mut next_allowed = now_ms;
        if self.foreground_quiet_until_ms > next_allowed {
            next_allowed = self.foreground_quiet_until_ms;
        }
        if self.last_bg_slot_ms != i64::MIN {
            let spaced = self.last_bg_slot_ms.saturating_add(self.min_spacing_ms);
            if spaced > next_allowed {
                next_allowed = spaced;
            }
        }
        let capped = now_ms.saturating_add(self.max_wait_ms).min(next_allowed);
        self.last_bg_slot_ms = capped;
        (capped - now_ms).max(0)
    }

    pub fn reset(&mut self) {
        self.last_bg_slot_ms = i64::MIN;
        self.foreground_quiet_until_ms = i64::MIN;
    }
}

/// Per-session `POST /topics/timings` backoff (`120s -> 240s -> 300s`, 10 min idle reset, `<4s` dedupe),
/// re-exported directly from canonical `domains::screentrack::ReadingTimingBackoffDomain`.
pub use crate::domains::screentrack::ReadingTimingBackoffDomain as ReadingTimingBackoffState;

