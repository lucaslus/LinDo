// @contract
// Owned state:    VerifyCoordinator (single-flight verification flight state)
// Inputs/Events:  VerifyCoordinator, VerifyFlightGuard, VerifyJoin, VerifyOutcome
// Forbidden:      nested locking across BridgeEngine and VerifyCoordinator
// Log tag:        [net.verify_coordinator]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test verify_bdd

use super::*;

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
    AwaitingConnection { round: u64 },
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

#[derive(Default)]
pub struct VerifyCoordinator {
    pub(super) pending_connection: Option<PendingForumConnection>,
    pub(super) round: u64,
    pub(super) active: Option<ActiveVerifyFlight>,
    pub(super) consecutive_failures: u32,
    pub(super) failure_counted_round: Option<u64>,
    pub(super) ineffective_strikes: u32,
    pub(super) unresolved_write_challenge: bool,
    pub(super) cooldown_until: Option<Instant>,
    pub(super) cooldown_is_ineffective: bool,
    pub(super) silent_backoff_until: Option<Instant>,
    pub(super) user_dismissed_until: Option<Instant>,
    pub(super) user_dismissed_net_sig: String,
    pub(super) last_passed_round: u64,
    pub(super) last_passed_at: Option<Instant>,
}

impl VerifyCoordinator {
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
        if self.active.as_ref().is_some_and(|flight| flight.round == pending.timeline.round) {
            self.pending_connection = Some(pending);
            self.last_passed_at = None;
        }
    }

    pub fn finish_pending_connection(&mut self, round: u64, now: Instant) -> bool {
        if self.active.is_some() || self.pending_connection().map(|t| t.round) != Some(round) {
            return false;
        }
        self.record_pass(round, now);
        true
    }

    fn record_pass(&mut self, round: u64, now: Instant) {
        self.pending_connection = None;
        self.clear_user_dismiss();
        self.consecutive_failures = 0;
        self.failure_counted_round = None;
        self.cooldown_until = None;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until = None;
        self.last_passed_round = round;
        self.last_passed_at = Some(now);
    }

    pub fn current_round(&self) -> u64 {
        self.round
    }

    pub fn last_passed_round(&self) -> u64 {
        self.last_passed_round
    }

    pub fn note_write_challenge(&mut self) {
        self.unresolved_write_challenge = true;
    }

    pub fn has_unresolved_write_challenge(&self) -> bool {
        self.unresolved_write_challenge
    }

    pub fn record_user_dismiss(&mut self, net_sig: &str, now: Instant) -> u64 {
        let until = now + Duration::from_secs(VERIFY_USER_DISMISS_SNOOZE_SECS);
        self.user_dismissed_until = Some(until);
        self.user_dismissed_net_sig = net_sig.to_string();
        VERIFY_USER_DISMISS_SNOOZE_SECS * 1000
    }

    pub fn clear_user_dismiss(&mut self) {
        self.user_dismissed_until = None;
        self.user_dismissed_net_sig.clear();
    }

    pub fn is_user_dismiss_snoozed(&mut self, current_net_sig: &str, now: Instant) -> Option<u64> {
        let until = self.user_dismissed_until?;
        let sig_changed = !self.user_dismissed_net_sig.is_empty()
            && !current_net_sig.is_empty()
            && self.user_dismissed_net_sig != current_net_sig;
        if now >= until || sig_changed {
            self.clear_user_dismiss();
            return None;
        }
        let remain_ms = until.saturating_duration_since(now).as_millis() as u64;
        if remain_ms > 0 {
            Some(remain_ms)
        } else {
            self.clear_user_dismiss();
            None
        }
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
        if requested == VerifyPresentation::Manual {
            self.clear_user_dismiss();
        } else if !bypass_user_dismiss {
            if let Some(remain_ms) = self.is_user_dismiss_snoozed(current_net_sig, now) {
                return VerifyJoin::BlockedByCooldown {
                    remain_ms,
                    ineffective: false,
                };
            }
        }

        // 1. If a verification round is already running, coalesce into it & escalate presentation monotonically!
        if let Some(ref flight) = self.active {
            let prev = flight.presentation.fetch_max(requested as u8, Ordering::SeqCst);
            if (requested as u8) > prev {
                flight.escalate_notify.notify_waiters();
            }
            return VerifyJoin::Follower {
                round: flight.round,
                rx: flight.tx.subscribe(),
            };
        }

        if let Some(timeline) = self.pending_connection() {
            if requested != VerifyPresentation::Manual {
                return VerifyJoin::AwaitingConnection { round: timeline.round };
            }
        }

        // Expire stale cooldowns cleanly.
        if let Some(until) = self.cooldown_until {
            if now >= until {
                self.cooldown_until = None;
                self.cooldown_is_ineffective = false;
                self.consecutive_failures = 0;
                self.failure_counted_round = None;
                self.ineffective_strikes = 0;
            }
        }
        if let Some(until) = self.silent_backoff_until {
            if now >= until {
                self.silent_backoff_until = None;
            }
        }

        // 2. Manual user click ALWAYS bypasses auto-cooldowns and recent-pass coalescing.
        if requested != VerifyPresentation::Manual {
            if let Some(until) = self.cooldown_until {
                let remain_ms = until.saturating_duration_since(now).as_millis() as u64;
                if remain_ms > 0 {
                    return VerifyJoin::BlockedByCooldown {
                        remain_ms,
                        ineffective: self.cooldown_is_ineffective,
                    };
                }
            }
            if matches!(requested, VerifyPresentation::Silent | VerifyPresentation::Proactive) {
                if let Some(until) = self.silent_backoff_until {
                    let remain_ms = until.saturating_duration_since(now).as_millis() as u64;
                    if remain_ms > 0 {
                        return VerifyJoin::BlockedByCooldown {
                            remain_ms,
                            ineffective: false,
                        };
                    }
                }
            }
            if !is_post_pass_replay {
                if let Some(passed_at) = self.last_passed_at {
                    if now.saturating_duration_since(passed_at)
                        <= Duration::from_secs(VERIFY_RECENT_PASS_COALESCE_SECS)
                    {
                        return VerifyJoin::RecentPass {
                            round: self.last_passed_round,
                        };
                    }
                }
            }
        }

        // 3. Start a new authoritative round as the single leader.
        if self.pending_connection.is_none() {
            self.round = self.round.saturating_add(1);
        }
        let round = self.round;
        let presentation = Arc::new(AtomicU8::new(requested as u8));
        let escalate_notify = Arc::new(Notify::new());
        let (tx, _rx) = watch::channel(None);

        self.active = Some(ActiveVerifyFlight {
            round,
            presentation: Arc::clone(&presentation),
            escalate_notify: Arc::clone(&escalate_notify),
            tx,
        });

        VerifyJoin::Leader {
            reconnect: self.pending_connection.clone(),
            round,
            presentation,
            escalate_notify,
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
            _ => return VerifyOutcome { passed: false, round, ineffective_blocked: false, cooldown_remain_ms: 0 },
        };

        if passed {
            self.record_pass(round, now);
        } else if !abandoned {
            if matches!(
                final_presentation,
                VerifyPresentation::Silent | VerifyPresentation::Proactive
            ) {
                // Silent/Proactive background probe hit interactive challenge: do NOT count as a user failure,
                // only apply a gentle silent backoff so background polls never spin `/challenge`.
                self.silent_backoff_until = Some(now + Duration::from_secs(VERIFY_SILENT_BACKOFF_SECS));
            } else {
                self.record_round_failure_locked(Some(round), now);
            }
        }

        let cooldown_remain_ms = self
            .cooldown_until
            .and_then(|u| u.checked_duration_since(now))
            .map(|d| d.as_millis() as u64)
            .unwrap_or(0);

        let outcome = VerifyOutcome {
            passed,
            round,
            ineffective_blocked: self.cooldown_is_ineffective && cooldown_remain_ms > 0,
            cooldown_remain_ms,
        };

        if let Some(f) = flight {
            let _ = f.tx.send(Some(outcome));
        }
        outcome
    }

    /// Round-deduplicated failure accounting: N concurrent callers failing round K only count once.
    pub fn record_round_failure(&mut self, round: Option<u64>, now: Instant) -> u64 {
        self.record_round_failure_locked(round, now);
        self.cooldown_until
            .and_then(|u| u.checked_duration_since(now))
            .map(|d| d.as_millis() as u64)
            .unwrap_or(0)
    }

    fn record_round_failure_locked(&mut self, round: Option<u64>, now: Instant) {
        if let Some(r) = round {
            if self.failure_counted_round == Some(r) {
                return;
            }
            self.failure_counted_round = Some(r);
        }
        self.consecutive_failures = self.consecutive_failures.saturating_add(1);
        if self.consecutive_failures >= VERIFY_MAX_FAILURES_BEFORE_COOLDOWN {
            self.cooldown_until = Some(now + Duration::from_secs(VERIFY_FAILURE_COOLDOWN_SECS));
            self.cooldown_is_ineffective = false;
        }
    }

    /// Immediate circuit breaker helper: enters 60s ineffective-clearance cooldown immediately.
    pub fn record_ineffective_clearance(&mut self, round: u64, now: Instant) -> u64 {
        if round == self.round && round == self.last_passed_round && self.last_passed_at.is_some() {
            self.failure_counted_round = Some(round);
            self.consecutive_failures = VERIFY_MAX_FAILURES_BEFORE_COOLDOWN;
            self.ineffective_strikes += 1;
            self.cooldown_until = Some(now + Duration::from_secs(VERIFY_INEFFECTIVE_COOLDOWN_SECS));
            self.cooldown_is_ineffective = true;
            // Invalidate recent-pass coalescing so subsequent requests immediately observe the breaker.
            self.last_passed_at = None;
        }
        self.cooldown_until
            .and_then(|u| u.checked_duration_since(now))
            .map(|d| d.as_millis() as u64)
            .unwrap_or(0)
    }

    /// Guards against WAF read/write asymmetry: while ANY write challenge (foreground or background)
    /// remains unresolved, an ordinary `GET 200` MUST NOT wipe `ineffective_strikes` or the 60s circuit breaker!
    pub fn note_healthy_response(&mut self, is_write: bool, has_unresolved_bg_writes: bool) {
        if !is_write && (self.unresolved_write_challenge || has_unresolved_bg_writes) {
            return;
        }
        if is_write {
            self.unresolved_write_challenge = false;
        }
        if !has_unresolved_bg_writes {
            self.reset_on_healthy_response();
        }
    }

    pub fn reset_on_healthy_response(&mut self) {
        self.consecutive_failures = 0;
        self.failure_counted_round = None;
        self.ineffective_strikes = 0;
        self.cooldown_until = None;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until = None;
    }

    pub fn reset_on_network_change(&mut self) {
        self.unresolved_write_challenge = false;
        self.reset_on_healthy_response();
    }

    pub fn reset_on_session_change(&mut self) {
        self.pending_connection = None;
        self.unresolved_write_challenge = false;
        self.clear_user_dismiss();
        self.reset_on_healthy_response();
        self.last_passed_at = None;
    }

    pub fn snapshot(&self, now: Instant) -> VerifyHealthSnapshot {
        VerifyHealthSnapshot {
            active: self.active.is_some(),
            round: self.round,
            pending_connection_round: self.pending_connection().map(|t| t.round),
            consecutive_failures: self.consecutive_failures,
            ineffective_strikes: self.ineffective_strikes,
            cooldown_remain_ms: self
                .cooldown_until
                .and_then(|u| u.checked_duration_since(now))
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0),
            cooldown_is_ineffective: self.cooldown_is_ineffective,
            silent_backoff_remain_ms: self
                .silent_backoff_until
                .and_then(|u| u.checked_duration_since(now))
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0),
            user_dismissed_remain_ms: self
                .user_dismissed_until
                .and_then(|u| u.checked_duration_since(now))
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0),
            unresolved_write_challenge: self.unresolved_write_challenge,
            last_passed_age_secs: self
                .last_passed_at
                .map(|t| now.saturating_duration_since(t).as_secs()),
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

// ============================================================================
// 3. PriorityGate — 3-Tier Fair Scheduler with Anti-Starvation & Drop Cancel
// ============================================================================

