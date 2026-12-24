// DO NOT ADD LOGIC: pure re-export facade for net_policy/* submodules.
use std::collections::{HashMap, VecDeque};
use std::sync::atomic::{AtomicU64, AtomicU8, Ordering};
use crate::sync::SafeMutex as StdMutex;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::{oneshot, watch, Notify};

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
