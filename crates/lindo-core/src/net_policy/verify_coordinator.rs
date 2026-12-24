// @contract
// Owned state:    VerifyCoordinator (thin async Tokio flight wrapper over canonical VerifyCoordinatorState)
// Inputs/Events:  VerifyCoordinator, VerifyFlightGuard, VerifyJoin, VerifyOutcome
// Forbidden:      duplicating VerifyCoordinatorState rules or nested locking across BridgeEngine and VerifyCoordinator
// Log tag:        [net.verify_coordinator]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test verify_bdd

use super::*;
use crate::net::verify_coordinator::{VerifyCoordinatorState, VerifyJoinDecision};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VerifyOutcome {
    pub passed: bool,
    pub round: u64,
    pub ineffective_blocked: bool,
    pub cooldown_remain_ms: u64,
}

#[derive(Debug, Clone, Default)]
pub struct VerifyHealthSnapshot {
    pub active: bool,
    pub round: u64,
    pub pending_connection_round: Option<u64>,
    pub consecutive_failures: u32,
    pub ineffective_strikes: u32,
    pub cooldown_remain_ms: u64,
    pub cooldown_is_ineffective: bool,
    pub silent_backoff_remain_ms: u64,
    pub user_dismissed_remain_ms: u64,
    pub unresolved_write_challenge: bool,
    pub last_passed_age_secs: Option<u64>,
}

pub(super) struct ActiveVerifyFlight {
    pub(super) round: u64,
    pub(super) presentation: Arc<AtomicU8>,
    pub(super) escalate_notify: Arc<Notify>,
    pub(super) tx: watch::Sender<Option<VerifyOutcome>>,
}

#[derive(Clone, Copy, Debug, Default, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct VerificationTimeline {
    pub round: u64,
    pub panel_shown: bool,
    pub web_passed_at_ms: Option<u64>,
    pub panel_closed_at_ms: Option<u64>,
    pub connection_ready_at_ms: Option<u64>,
}

#[derive(Clone, Debug)]
pub struct PendingForumConnection {
    pub timeline: VerificationTimeline,
    pub target: crate::forum_recovery::ForumReadTarget,
}

pub enum VerifyJoin {
    AwaitingConnection {
        round: u64,
    },
    Leader {
        reconnect: Option<PendingForumConnection>,
        round: u64,
        presentation: Arc<AtomicU8>,
        escalate_notify: Arc<Notify>,
    },
    Follower {
        round: u64,
        rx: watch::Receiver<Option<VerifyOutcome>>,
    },
    RecentPass {
        round: u64,
    },
    BlockedByCooldown {
        remain_ms: u64,
        ineffective: bool,
    },
}

/// Thin async Tokio flight wrapper delegating 100% of verification cooldown, strike,
/// dismiss-snooze, and write-challenge state machine transitions to the single canonical
/// [`VerifyCoordinatorState`] in `crate::net::verify_coordinator`.
pub struct VerifyCoordinator {
    clock: MonotonicMsClock,
    core: Arc<StdMutex<VerifyCoordinatorState>>,
    pub(super) pending_connection: Option<PendingForumConnection>,
    pub(super) active: Option<ActiveVerifyFlight>,
}

impl Default for VerifyCoordinator {
    fn default() -> Self {
        Self {
            clock: MonotonicMsClock::default(),
            core: Arc::new(StdMutex::new(VerifyCoordinatorState::default())),
            pending_connection: None,
            active: None,
        }
    }
}

impl VerifyCoordinator {
    pub(crate) fn from_shared(core: Arc<StdMutex<VerifyCoordinatorState>>) -> Self {
        Self {
            clock: MonotonicMsClock::anchored_to_epoch(),
            core,
            pending_connection: None,
            active: None,
        }
    }

    pub fn is_active(&self) -> bool {
        self.active.is_some()
    }

    pub fn pending_connection(&self) -> Option<VerificationTimeline> {
        self.pending_connection.as_ref().map(|p| p.timeline)
    }

    pub fn pending_forum_read(&self) -> Option<PendingForumConnection> {
        self.pending_connection.clone()
    }

    pub fn defer_connection(&mut self, pending: PendingForumConnection) {
        if self
            .active
            .as_ref()
            .is_some_and(|flight| flight.round == pending.timeline.round)
        {
            self.pending_connection = Some(pending);
            self.core.lock().unwrap().invalidate_last_passed();
        }
    }

    pub fn finish_pending_connection(&mut self, round: u64, now: Instant) -> bool {
        if self.active.is_some() || self.pending_connection().map(|t| t.round) != Some(round) {
            return false;
        }
        self.pending_connection = None;
        let now_ms = self.clock.to_ms(now);
        self.core
            .lock()
            .unwrap()
            .record_pass_round(round as i64, now_ms);
        true
    }

    pub fn current_round(&self) -> u64 {
        self.core.lock().unwrap().current_round().max(0) as u64
    }

    pub fn last_passed_round(&self) -> u64 {
        self.core.lock().unwrap().last_passed_round().max(0) as u64
    }

    pub fn note_write_challenge(&mut self) {
        self.core.lock().unwrap().note_write_challenge();
    }

    pub fn has_unresolved_write_challenge(&self) -> bool {
        self.core.lock().unwrap().has_unresolved_write_challenge()
    }

    pub fn record_user_dismiss(&mut self, net_sig: &str, now: Instant) -> u64 {
        let now_ms = self.clock.to_ms(now);
        self.core
            .lock()
            .unwrap()
            .record_user_dismiss(net_sig, now_ms)
            .max(0) as u64
    }

    pub fn clear_user_dismiss(&mut self) {
        self.core.lock().unwrap().clear_user_dismiss();
    }

    pub fn is_user_dismiss_snoozed(&mut self, current_net_sig: &str, now: Instant) -> Option<u64> {
        let now_ms = self.clock.to_ms(now);
        self.core
            .lock()
            .unwrap()
            .is_user_dismiss_snoozed(current_net_sig, now_ms)
            .map(|ms| ms.max(0) as u64)
    }

    pub fn join_or_start(
        &mut self,
        requested: VerifyPresentation,
        now: Instant,
        is_post_pass_replay: bool,
    ) -> VerifyJoin {
        self.join_or_start_with_context(requested, now, is_post_pass_replay, false, "")
    }

    pub fn join_or_start_with_context(
        &mut self,
        requested: VerifyPresentation,
        now: Instant,
        is_post_pass_replay: bool,
        bypass_user_dismiss: bool,
        current_net_sig: &str,
    ) -> VerifyJoin {
        let now_ms = self.clock.to_ms(now);
        let is_manual = requested == VerifyPresentation::Manual;
        let is_silent_tier = matches!(
            requested,
            VerifyPresentation::Silent | VerifyPresentation::Proactive
        );

        // If an async flight is already running on this coordinator, preserve exact dismiss &
        // presentation escalation semantics cleanly via canonical core.
        if let Some(ref flight) = self.active {
            let mut core = self.core.lock().unwrap();
            if is_manual {
                core.clear_user_dismiss();
            } else if !bypass_user_dismiss {
                if let Some(remain_ms) = core.is_user_dismiss_snoozed(current_net_sig, now_ms) {
                    return VerifyJoin::BlockedByCooldown {
                        remain_ms: remain_ms.max(0) as u64,
                        ineffective: false,
                    };
                }
            }
            let _ = core.upgrade_active(Some(requested as i32));
            let prev = flight
                .presentation
                .fetch_max(requested as u8, Ordering::SeqCst);
            if (requested as u8) > prev {
                flight.escalate_notify.notify_waiters();
            }
            return VerifyJoin::Follower {
                round: flight.round,
                rx: flight.tx.subscribe(),
            };
        }

        if let Some(timeline) = self.pending_connection() {
            if !is_manual {
                let mut core = self.core.lock().unwrap();
                if !bypass_user_dismiss {
                    if let Some(remain_ms) = core.is_user_dismiss_snoozed(current_net_sig, now_ms) {
                        return VerifyJoin::BlockedByCooldown {
                            remain_ms: remain_ms.max(0) as u64,
                            ineffective: false,
                        };
                    }
                }
                return VerifyJoin::AwaitingConnection {
                    round: timeline.round,
                };
            }
        }

        let decision = self.core.lock().unwrap().join_or_start_profile(
            requested as i32,
            is_manual,
            is_silent_tier,
            now_ms,
            is_post_pass_replay,
            bypass_user_dismiss,
            current_net_sig,
            self.pending_connection.is_some(),
        );

        match decision {
            VerifyJoinDecision::BlockedByCooldown {
                remain_ms,
                ineffective,
            } => VerifyJoin::BlockedByCooldown {
                remain_ms: remain_ms.max(0) as u64,
                ineffective,
            },
            VerifyJoinDecision::RecentPass { round } => VerifyJoin::RecentPass {
                round: round.max(0) as u64,
            },
            VerifyJoinDecision::Follower { round, .. } => {
                // External scope already holds an active verification round; map cleanly to cooldown
                // if no local tokio watch channel exists.
                if let Some(ref flight) = self.active {
                    VerifyJoin::Follower {
                        round: flight.round,
                        rx: flight.tx.subscribe(),
                    }
                } else {
                    VerifyJoin::AwaitingConnection {
                        round: round.max(0) as u64,
                    }
                }
            }
            VerifyJoinDecision::Leader { round, .. } => {
                let round_u64 = round.max(0) as u64;
                let presentation = Arc::new(AtomicU8::new(requested as u8));
                let escalate_notify = Arc::new(Notify::new());
                let (tx, _rx) = watch::channel(None);

                self.active = Some(ActiveVerifyFlight {
                    round: round_u64,
                    presentation: Arc::clone(&presentation),
                    escalate_notify: Arc::clone(&escalate_notify),
                    tx,
                });

                VerifyJoin::Leader {
                    reconnect: self.pending_connection.clone(),
                    round: round_u64,
                    presentation,
                    escalate_notify,
                }
            }
        }
    }

    pub fn finish_flight(
        &mut self,
        round: u64,
        passed: bool,
        abandoned: bool,
        final_presentation: VerifyPresentation,
        now: Instant,
    ) -> VerifyOutcome {
        let flight = match self.active.as_ref() {
            Some(f) if f.round == round => self.active.take(),
            _ => {
                return VerifyOutcome {
                    passed: false,
                    round,
                    ineffective_blocked: false,
                    cooldown_remain_ms: 0,
                }
            }
        };

        if passed {
            self.pending_connection = None;
        }
        let now_ms = self.clock.to_ms(now);
        let is_silent_tier = matches!(
            final_presentation,
            VerifyPresentation::Silent | VerifyPresentation::Proactive
        );
        let dec = self.core.lock().unwrap().finish_flight_profile(
            round as i64,
            passed,
            is_silent_tier,
            now_ms,
            abandoned,
        );

        let outcome = VerifyOutcome {
            passed: dec.passed,
            round,
            ineffective_blocked: dec.ineffective_blocked,
            cooldown_remain_ms: dec.cooldown_remain_ms.max(0) as u64,
        };

        if let Some(f) = flight {
            let _ = f.tx.send(Some(outcome));
        }
        outcome
    }

    /// Round-deduplicated failure accounting: N concurrent callers failing round K only count once.
    pub fn record_round_failure(&mut self, round: Option<u64>, now: Instant) -> u64 {
        let now_ms = self.clock.to_ms(now);
        self.core
            .lock()
            .unwrap()
            .record_round_failure(round.map(|r| r as i64), now_ms)
            .max(0) as u64
    }

    /// Immediate circuit breaker helper: enters 60s ineffective-clearance cooldown immediately.
    pub fn record_ineffective_clearance(&mut self, round: u64, now: Instant) -> u64 {
        let now_ms = self.clock.to_ms(now);
        self.core
            .lock()
            .unwrap()
            .record_ineffective_clearance(round as i64, now_ms)
            .max(0) as u64
    }

    /// Guards against WAF read/write asymmetry: while ANY write challenge (foreground or background)
    /// remains unresolved, an ordinary `GET 200` MUST NOT wipe `ineffective_strikes` or the 60s circuit breaker!
    pub fn note_healthy_response(&mut self, is_write: bool, has_unresolved_bg_writes: bool) {
        self.core
            .lock()
            .unwrap()
            .note_healthy_response(is_write, has_unresolved_bg_writes);
    }

    pub fn reset_on_healthy_response(&mut self) {
        self.core.lock().unwrap().reset_on_healthy_response();
    }

    pub fn reset_on_network_change(&mut self) {
        self.core.lock().unwrap().reset_on_network_change();
    }

    pub fn reset_on_session_change(&mut self) {
        self.pending_connection = None;
        self.core.lock().unwrap().reset_on_session_change(None);
    }

    pub fn snapshot(&self, now: Instant) -> VerifyHealthSnapshot {
        let now_ms = self.clock.to_ms(now);
        let core = self.core.lock().unwrap();
        let cooldown_remain_ms = (core.cooldown_until_ms - now_ms).max(0) as u64;
        VerifyHealthSnapshot {
            active: self.active.is_some() || core.active_round.is_some(),
            round: core.round.max(0) as u64,
            pending_connection_round: self.pending_connection().map(|t| t.round),
            consecutive_failures: core.consecutive_failures.max(0) as u32,
            ineffective_strikes: core.ineffective_strikes,
            cooldown_remain_ms,
            cooldown_is_ineffective: core.cooldown_is_ineffective && cooldown_remain_ms > 0,
            silent_backoff_remain_ms: (core.silent_backoff_until_ms - now_ms).max(0) as u64,
            user_dismissed_remain_ms: (core.user_dismissed_until_ms - now_ms).max(0) as u64,
            unresolved_write_challenge: core.unresolved_write_challenge,
            last_passed_age_secs: if core.last_passed_at_ms > 0 {
                Some(((now_ms - core.last_passed_at_ms).max(0) / 1_000) as u64)
            } else {
                None
            },
        }
    }
}

/// RAII safety guard guaranteeing that even if a verification leader task is cancelled/dropped mid-flight,
/// `active` is cleaned up and all waiting followers are unblocked immediately.
pub struct VerifyFlightGuard {
    pub(super) coord: Arc<StdMutex<VerifyCoordinator>>,
    pub(super) round: u64,
    pub(super) presentation: Arc<AtomicU8>,
    pub(super) finished: bool,
}

impl VerifyFlightGuard {
    pub fn new(
        coord: Arc<StdMutex<VerifyCoordinator>>,
        round: u64,
        presentation: Arc<AtomicU8>,
    ) -> Self {
        Self {
            coord,
            round,
            presentation,
            finished: false,
        }
    }

    pub fn complete(mut self, passed: bool, now: Instant) -> VerifyOutcome {
        self.finished = true;
        let final_pres = VerifyPresentation::from_u8(self.presentation.load(Ordering::SeqCst));
        match self.coord.lock() {
            Ok(mut c) => c.finish_flight(self.round, passed, false, final_pres, now),
            Err(_) => VerifyOutcome {
                passed,
                round: self.round,
                ineffective_blocked: false,
                cooldown_remain_ms: 0,
            },
        }
    }

    pub fn abandon(mut self, now: Instant) -> VerifyOutcome {
        self.finished = true;
        let final_pres = VerifyPresentation::from_u8(self.presentation.load(Ordering::SeqCst));
        match self.coord.lock() {
            Ok(mut c) => c.finish_flight(self.round, false, true, final_pres, now),
            Err(_) => VerifyOutcome {
                passed: false,
                round: self.round,
                ineffective_blocked: false,
                cooldown_remain_ms: 0,
            },
        }
    }
}

impl Drop for VerifyFlightGuard {
    fn drop(&mut self) {
        if !self.finished {
            let final_pres = VerifyPresentation::from_u8(self.presentation.load(Ordering::SeqCst));
            let mut c = self.coord.lock().unwrap();
            let _ = c.finish_flight(self.round, false, true, final_pres, Instant::now());
        }
    }
}
