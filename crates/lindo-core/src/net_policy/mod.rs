// DO NOT ADD LOGIC: pure re-export facade for net_policy/* submodules.
use std::collections::VecDeque;
use std::sync::atomic::{AtomicI64, AtomicU64, AtomicU8, Ordering};
use crate::sync::SafeMutex as StdMutex;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::{oneshot, watch, Notify};

/// Monotonic `Instant` -> positive `i64` millisecond adapter shared by `net_policy` wrappers
/// that delegate to canonical `i64`-millisecond state machines in `crate::net`.
///
/// - `Default::default()` anchors at a fixed positive base (`1_000_000_000` ms) for deterministic tests.
/// - `anchored_to_epoch()` ratchets `max(mono_ms, now_epoch_ms())` via `AtomicI64::fetch_max` so
///   `BridgeEngine::new_for_app` and canonical `unified_net_guard` FFI scopes stay in the exact
///   same Unix epoch-ms domain even across OS sleep/Doze (when `Instant` pauses) while remaining
///   strictly monotonic against backward NTP wall-clock steps.
#[derive(Debug)]
pub(crate) struct MonotonicMsClock {
    origin: std::sync::OnceLock<Instant>,
    base_ms: i64,
    is_epoch_anchored: bool,
    last_ms: AtomicI64,
}

impl Clone for MonotonicMsClock {
    fn clone(&self) -> Self {
        Self {
            origin: self.origin.clone(),
            base_ms: self.base_ms,
            is_epoch_anchored: self.is_epoch_anchored,
            last_ms: AtomicI64::new(self.last_ms.load(Ordering::Relaxed)),
        }
    }
}

impl Default for MonotonicMsClock {
    fn default() -> Self {
        Self {
            origin: std::sync::OnceLock::new(),
            base_ms: Self::BASE_MS,
            is_epoch_anchored: false,
            last_ms: AtomicI64::new(Self::BASE_MS),
        }
    }
}

impl MonotonicMsClock {
    const BASE_MS: i64 = 1_000_000_000;

    pub(crate) fn anchored_to_epoch() -> Self {
        let origin = std::sync::OnceLock::new();
        let _ = origin.set(Instant::now());
        let base_ms = (crate::bridge::now_epoch_ms() as i64).max(Self::BASE_MS);
        Self {
            origin,
            base_ms,
            is_epoch_anchored: true,
            last_ms: AtomicI64::new(base_ms),
        }
    }

    pub(crate) fn to_ms(&self, now: Instant) -> i64 {
        let origin = *self.origin.get_or_init(|| now);
        let mono_ms = if now < origin {
            let delta = origin
                .saturating_duration_since(now)
                .as_millis()
                .min((self.base_ms - 1).max(0) as u128) as i64;
            self.base_ms - delta
        } else {
            let delta = now
                .saturating_duration_since(origin)
                .as_millis()
                .min((i64::MAX - self.base_ms).max(0) as u128) as i64;
            self.base_ms + delta
        };
        if !self.is_epoch_anchored {
            return mono_ms;
        }
        let wall_ms = (crate::bridge::now_epoch_ms() as i64).max(Self::BASE_MS);
        let candidate = mono_ms.max(wall_ms);
        self.last_ms.fetch_max(candidate, Ordering::Relaxed).max(candidate)
    }

    pub(crate) fn reset(&mut self) {
        if !self.is_epoch_anchored {
            self.origin = std::sync::OnceLock::new();
            self.last_ms.store(self.base_ms, Ordering::Relaxed);
        }
    }
}

pub const CF_COLD_SEED_MAX_AGE_MS: u64 = 12 * 3600 * 1000;
/// Natural seamless rotation threshold: once incumbent clearance is >= 11h old, allow fresh `.linux.do` value to take over.
pub const CF_NATURAL_ROTATION_AGE_MS: u64 = 11 * 3600 * 1000;

pub const VERIFY_MAX_FAILURES_BEFORE_COOLDOWN: u32 = 3;
pub const VERIFY_FAILURE_COOLDOWN_SECS: u64 = 30;
pub const VERIFY_INEFFECTIVE_COOLDOWN_SECS: u64 = 60;
pub const VERIFY_SILENT_BACKOFF_SECS: u64 = 45;
pub const VERIFY_RECENT_PASS_COALESCE_SECS: u64 = 8;
pub const VERIFY_USER_DISMISS_SNOOZE_SECS: u64 = 180;
pub const VERIFY_PROACTIVE_WIDGET_PROMOTE_MS: u64 = 3_500;
pub const VERIFY_TYPING_QUIET_GUARD_MS: u64 = 2_500;


mod cf_clearance;
mod challenge_classify;
mod priority_gate;
mod timeouts;
mod verify_coordinator;
#[cfg(test)]
mod tests;

pub use self::cf_clearance::*;
pub use self::challenge_classify::*;
pub use self::priority_gate::*;
pub use self::timeouts::*;
pub use self::verify_coordinator::*;
