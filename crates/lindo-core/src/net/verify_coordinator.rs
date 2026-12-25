// @contract
// Owned state:    ChallengeLoopDetectorState, TimeoutBlackholeDetectorState, UnifiedCfClearanceAuthority, VerifyCoordinatorState
// Inputs/Events:  delegated cf_clearance checks, challenge-loop detection, verify coordinator actions
// Forbidden:      duplicating CfClearanceAuthority logic instead of delegating to net_policy
// Log tag:        [net.verify_coordinator]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

use crate::unified_net_guard::*;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet, VecDeque};
use std::net::Ipv4Addr;

#[derive(Debug, Clone)]
pub struct ChallengeLoopDetectorState {
    pub(super) pass_window_ms: i64,
    pub(super) post_pass_429_window_ms: i64,
    pub(super) recent_429_count_window_ms: i64,
    pub(super) dismiss_ttl_ms: i64,
    pub(super) pass_times_ms: VecDeque<i64>,
    pub(super) challenge_429_times_ms: VecDeque<i64>,
    pub(super) last_pass_at_ms: i64,
    pub(super) last_loop_hit_ms: Option<i64>,
    pub(super) last_sticky_rotate_at_ms: i64,
    pub(super) dismissed_until_by_net: HashMap<String, i64>,
}

impl ChallengeLoopDetectorState {
    const SHORT_POST_PASS_ROTATE_WINDOW_MS: i64 = 5 * 60_000;
    const STICKY_ROTATE_COOLDOWN_MS: i64 = 60_000;

    pub fn new(
        pass_window_ms: i64,
        post_pass_429_window_ms: i64,
        recent_429_count_window_ms: i64,
        dismiss_ttl_ms: i64,
    ) -> Self {
        Self {
            pass_window_ms,
            post_pass_429_window_ms,
            recent_429_count_window_ms,
            dismiss_ttl_ms,
            pass_times_ms: VecDeque::new(),
            challenge_429_times_ms: VecDeque::new(),
            last_pass_at_ms: 0,
            last_loop_hit_ms: None,
            last_sticky_rotate_at_ms: 0,
            dismissed_until_by_net: HashMap::new(),
        }
    }

    fn prune(&mut self, now_ms: i64) {
        let pass_cutoff = now_ms - self.pass_window_ms;
        while let Some(&front) = self.pass_times_ms.front() {
            if front < pass_cutoff {
                self.pass_times_ms.pop_front();
            } else {
                break;
            }
        }
        let hit_cutoff = now_ms - self.recent_429_count_window_ms;
        while let Some(&front) = self.challenge_429_times_ms.front() {
            if front < hit_cutoff {
                self.challenge_429_times_ms.pop_front();
            } else {
                break;
            }
        }
        self.dismissed_until_by_net.retain(|_, &mut until| until > now_ms);
    }

    pub fn note_verify_passed(&mut self, now_ms: i64) {
        self.prune(now_ms);
        self.pass_times_ms.push_back(now_ms);
        self.last_pass_at_ms = now_ms;
    }

    pub fn note_challenge_429(&mut self, now_ms: i64, background: bool) -> bool {
        self.prune(now_ms);
        self.challenge_429_times_ms.push_back(now_ms);
        if !background
            && self.pass_times_ms.len() >= 2
            && self.last_pass_at_ms > 0
            && (now_ms >= self.last_pass_at_ms)
            && (now_ms - self.last_pass_at_ms) <= self.post_pass_429_window_ms
        {
            self.last_loop_hit_ms = Some(now_ms);
        }
        self.is_loop_detected(now_ms)
    }

    pub fn is_loop_detected(&mut self, now_ms: i64) -> bool {
        self.prune(now_ms);
        let Some(hit) = self.last_loop_hit_ms else {
            return false;
        };
        if self.pass_times_ms.len() < 2 || (now_ms - hit) > self.recent_429_count_window_ms {
            self.last_loop_hit_ms = None;
            return false;
        }
        true
    }

    pub fn should_show_hint(&mut self, network_signature: &str, now_ms: i64) -> bool {
        if !self.is_loop_detected(now_ms) {
            return false;
        }
        let norm = normalize_effective_network_signature_or_default(network_signature);
        !self
            .dismissed_until_by_net
            .get(&norm)
            .is_some_and(|&until| until > now_ms)
    }

    pub fn dismiss_hint(&mut self, network_signature: &str, now_ms: i64) {
        self.prune(now_ms);
        let norm = normalize_effective_network_signature_or_default(network_signature);
        self.dismissed_until_by_net
            .insert(norm, now_ms.saturating_add(self.dismiss_ttl_ms));
    }

    pub fn recent_challenge_429_count(&mut self, now_ms: i64) -> usize {
        self.prune(now_ms);
        self.challenge_429_times_ms.len()
    }

    pub fn last_pass_age_secs(&self, now_ms: i64) -> Option<i64> {
        if self.last_pass_at_ms <= 0 {
            None
        } else {
            Some((now_ms - self.last_pass_at_ms).max(0) / 1_000)
        }
    }

    pub fn should_rotate_ech_sticky_ip_on_challenge_429(
        &mut self,
        ech_active: bool,
        verifying: bool,
        now_ms: i64,
    ) -> bool {
        if !ech_active || verifying {
            return false;
        }
        self.prune(now_ms);
        if self.last_sticky_rotate_at_ms > 0
            && now_ms >= self.last_sticky_rotate_at_ms
            && (now_ms - self.last_sticky_rotate_at_ms) < Self::STICKY_ROTATE_COOLDOWN_MS
        {
            return false;
        }
        let short_post_pass = self.last_pass_at_ms > 0
            && now_ms >= self.last_pass_at_ms
            && (now_ms - self.last_pass_at_ms) <= Self::SHORT_POST_PASS_ROTATE_WINDOW_MS;
        let repeated = self.challenge_429_times_ms.len() >= 2;
        if !short_post_pass && !repeated && !self.is_loop_detected(now_ms) {
            return false;
        }
        self.last_sticky_rotate_at_ms = now_ms;
        true
    }

    pub fn try_acquire_background_sticky_rotate(
        &mut self,
        ech_active: bool,
        verifying: bool,
        now_ms: i64,
    ) -> bool {
        if !ech_active || verifying {
            return false;
        }
        if self.last_sticky_rotate_at_ms > 0
            && now_ms >= self.last_sticky_rotate_at_ms
            && (now_ms - self.last_sticky_rotate_at_ms) < Self::STICKY_ROTATE_COOLDOWN_MS
        {
            return false;
        }
        self.last_sticky_rotate_at_ms = now_ms;
        true
    }

    pub fn reset(&mut self, clear_dismiss: bool) {
        self.pass_times_ms.clear();
        self.challenge_429_times_ms.clear();
        self.last_pass_at_ms = 0;
        self.last_loop_hit_ms = None;
        self.last_sticky_rotate_at_ms = 0;
        if clear_dismiss {
            self.dismissed_until_by_net.clear();
        }
    }
}

#[derive(Debug, Clone)]
pub struct TimeoutBlackholeDetectorState {
    pub(super) wave_window_ms: i64,
    pub(super) required_waves: i32,
    pub(super) rotate_cooldown_ms: i64,
    pub(super) max_gap_ms: i64,
    pub(super) waves: i32,
    pub(super) last_wave_at_ms: i64,
    pub(super) last_rotated_at_ms: i64,
}

impl TimeoutBlackholeDetectorState {
    pub fn new(wave_window_ms: i64, required_waves: i32, rotate_cooldown_ms: i64) -> Self {
        Self::with_max_gap(wave_window_ms, required_waves, rotate_cooldown_ms, 60_000)
    }

    pub fn with_max_gap(
        wave_window_ms: i64,
        required_waves: i32,
        rotate_cooldown_ms: i64,
        max_gap_ms: i64,
    ) -> Self {
        Self {
            wave_window_ms,
            required_waves,
            rotate_cooldown_ms,
            max_gap_ms: max_gap_ms.max(wave_window_ms),
            waves: 0,
            last_wave_at_ms: 0,
            last_rotated_at_ms: 0,
        }
    }

    pub fn wave_count(&self) -> i32 {
        self.waves
    }

    pub fn note_healthy_response(&mut self) {
        self.waves = 0;
        self.last_wave_at_ms = 0;
    }

    pub fn mark_profile_rotated(&mut self, now_ms: i64) {
        self.waves = 0;
        self.last_wave_at_ms = 0;
        self.last_rotated_at_ms = now_ms;
    }

    pub fn should_rotate_profile(&self, now_ms: i64) -> bool {
        let gap = now_ms - self.last_wave_at_ms;
        if self.waves < self.required_waves || !(0..=self.max_gap_ms).contains(&gap) {
            return false;
        }
        self.last_rotated_at_ms <= 0 || (now_ms - self.last_rotated_at_ms) >= self.rotate_cooldown_ms
    }

    pub fn record_connect_timeout(&mut self, phase: Option<&str>, now_ms: i64) -> bool {
        let clean_phase = phase.unwrap_or("").trim().to_ascii_lowercase();
        if clean_phase.ends_with("_body") {
            return false;
        }
        let gap = now_ms - self.last_wave_at_ms;
        if !(0..=self.max_gap_ms).contains(&gap) {
            self.note_healthy_response();
        }
        if self.waves == 0 || (now_ms - self.last_wave_at_ms) >= self.wave_window_ms {
            self.waves += 1;
            self.last_wave_at_ms = now_ms;
        }
        self.should_rotate_profile(now_ms)
    }

    pub fn reset(&mut self) {
        self.waves = 0;
        self.last_wave_at_ms = 0;
        self.last_rotated_at_ms = 0;
    }
}

// ============================================================================
// CfClearanceAuthority Thin Adapter (Delegates 100% to canonical net_policy::CfClearanceAuthority)
// ============================================================================

/// Thin i64/FFI adapter delegating all `cf_clearance` invariants directly to the single
/// canonical [`crate::net_policy::CfClearanceAuthority`] state machine (zero dual-track duplication).
#[derive(Debug, Default, Clone)]
pub struct UnifiedCfClearanceAuthority {
    pub(super) inner: crate::net_policy::CfClearanceAuthority,
}

/// Zero-copy borrowed read view over a shared canonical `CfClearanceAuthority` for FFI scopes.
pub struct CfClearanceFfiRef<'a>(pub &'a crate::net_policy::CfClearanceAuthority);

/// Zero-copy borrowed mutable view over a shared canonical `CfClearanceAuthority` for FFI scopes.
pub struct CfClearanceFfiMut<'a>(pub &'a mut crate::net_policy::CfClearanceAuthority);

impl<'a> CfClearanceFfiRef<'a> {
    #[inline]
    fn to_u64(ms: i64) -> u64 {
        ms.max(0) as u64
    }

    pub fn incumbent(&self) -> Option<&str> {
        self.0.incumbent.as_deref()
    }

    pub fn challenged_values(&self) -> &VecDeque<String> {
        self.0.challenged_values()
    }

    pub fn hard_challenged_values(&self) -> &VecDeque<String> {
        self.0.hard_challenged_values()
    }

    pub fn updated_at_epoch_ms(&self) -> i64 {
        i64::try_from(self.0.updated_at_ms).unwrap_or(i64::MAX)
    }

    pub fn total_rotations(&self) -> i32 {
        i32::try_from(self.0.total_rotations).unwrap_or(i32::MAX)
    }

    pub fn is_challenged(&self, value: &str) -> bool {
        self.0.is_challenged(value)
    }

    pub fn is_hard_challenged(&self, value: &str) -> bool {
        self.0.is_hard_challenged(value)
    }

    pub fn challenged_last(&self) -> Option<&str> {
        self.0.challenged_last()
    }

    pub fn has_healthy_incumbent(&self) -> bool {
        self.0.has_healthy_incumbent()
    }

    pub fn age_secs(&self, now_ms: i64) -> Option<i64> {
        self.0
            .age_secs(Self::to_u64(now_ms))
            .map(|s| i64::try_from(s).unwrap_or(i64::MAX))
    }

    pub fn is_freshly_rotated_within(&self, value: &str, max_age_ms: i64, now_ms: i64) -> bool {
        self.0
            .is_freshly_rotated_within(value, Self::to_u64(max_age_ms), Self::to_u64(now_ms))
    }

    pub fn fresh_verify_rotated_age_secs(&self, now_ms: i64) -> Option<i64> {
        self.0
            .fresh_verify_rotated_age_secs(Self::to_u64(now_ms))
            .map(|s| i64::try_from(s).unwrap_or(i64::MAX))
    }

    pub fn select_rotated_verify_candidate(
        &self,
        observed: &[String],
        initial_clearances: &[String],
        purged_stale: &[String],
        probed_failed: &[String],
    ) -> Option<String> {
        let mut excluded: HashSet<String> = initial_clearances
            .iter()
            .chain(purged_stale.iter())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .collect();
        let failed: HashSet<String> = probed_failed
            .iter()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .collect();
        excluded.retain(|s| !s.is_empty());
        self.0
            .select_rotated_verify_candidate(observed, &excluded, &failed)
            .map(str::to_string)
    }
}

impl<'a> CfClearanceFfiMut<'a> {
    #[inline]
    fn to_u64(ms: i64) -> u64 {
        ms.max(0) as u64
    }

    pub fn as_ref(&self) -> CfClearanceFfiRef<'_> {
        CfClearanceFfiRef(self.0)
    }

    pub fn confirm_healthy(&mut self, value: &str, now_ms: i64) {
        self.0.confirm_healthy(value, Self::to_u64(now_ms));
    }

    pub fn note_verify_rotated(
        &mut self,
        value: &str,
        now_ms: i64,
        issue_updated_at_ms: Option<i64>,
    ) {
        self.0.note_verify_rotated_with_issue_ts(
            value,
            Self::to_u64(now_ms),
            issue_updated_at_ms.filter(|&t| t > 0).map(Self::to_u64),
        );
    }

    pub fn note_challenged(
        &mut self,
        carried_value: Option<&str>,
        extra_values: &[String],
        soft_429: bool,
    ) {
        let carried = carried_value.map(str::trim).filter(|s| !s.is_empty());
        if let Some(val) = carried {
            if soft_429 {
                self.0.note_challenged_soft_429(Some(val));
            } else {
                self.0.note_challenged(Some(val));
            }
        } else if extra_values.is_empty() {
            if soft_429 {
                self.0.note_challenged_soft_429(None);
            } else {
                self.0.note_challenged(None);
            }
        }
        for v in extra_values {
            let clean = v.trim();
            if clean.is_empty() {
                continue;
            }
            if soft_429 {
                self.0.note_challenged_soft_429(Some(clean));
            } else {
                self.0.note_challenged(Some(clean));
            }
        }
    }

    pub fn rehabilitate_soft_429_if_confirmed(
        &mut self,
        healthy_value: Option<&str>,
        now_ms: i64,
    ) -> bool {
        self.0
            .rehabilitate_soft_429_if_confirmed(healthy_value, Self::to_u64(now_ms))
    }

    pub fn select_winner(
        &mut self,
        observed: &[String],
        verified: bool,
        now_ms: i64,
    ) -> Option<String> {
        let candidates: Vec<(String, bool)> = observed
            .iter()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .map(|s| (s.to_string(), false))
            .collect();
        self.0
            .select_winner(&candidates, verified, Self::to_u64(now_ms))
    }

    pub fn clear_incumbent(&mut self) {
        self.0.clear_incumbent();
    }

    pub fn reset(&mut self) {
        self.0.reset();
    }
}

impl UnifiedCfClearanceAuthority {
    fn as_ffi(&self) -> CfClearanceFfiRef<'_> {
        CfClearanceFfiRef(&self.inner)
    }

    fn as_ffi_mut(&mut self) -> CfClearanceFfiMut<'_> {
        CfClearanceFfiMut(&mut self.inner)
    }

    pub fn incumbent(&self) -> Option<&str> {
        self.inner.incumbent.as_deref()
    }

    pub fn challenged_values(&self) -> &VecDeque<String> {
        self.inner.challenged_values()
    }

    pub fn hard_challenged_values(&self) -> &VecDeque<String> {
        self.inner.hard_challenged_values()
    }

    pub fn updated_at_epoch_ms(&self) -> i64 {
        self.as_ffi().updated_at_epoch_ms()
    }

    pub fn total_rotations(&self) -> i32 {
        self.as_ffi().total_rotations()
    }

    pub fn is_challenged(&self, value: &str) -> bool {
        self.as_ffi().is_challenged(value)
    }

    pub fn is_hard_challenged(&self, value: &str) -> bool {
        self.as_ffi().is_hard_challenged(value)
    }

    pub fn challenged_last(&self) -> Option<&str> {
        self.inner.challenged_last()
    }

    pub fn has_healthy_incumbent(&self) -> bool {
        self.as_ffi().has_healthy_incumbent()
    }

    pub fn age_secs(&self, now_ms: i64) -> Option<i64> {
        self.as_ffi().age_secs(now_ms)
    }

    pub fn confirm_healthy(&mut self, value: &str, now_ms: i64) {
        self.as_ffi_mut().confirm_healthy(value, now_ms);
    }

    pub fn note_verify_rotated(
        &mut self,
        value: &str,
        now_ms: i64,
        issue_updated_at_ms: Option<i64>,
    ) {
        self.as_ffi_mut()
            .note_verify_rotated(value, now_ms, issue_updated_at_ms);
    }

    pub fn is_freshly_rotated_within(&self, value: &str, max_age_ms: i64, now_ms: i64) -> bool {
        self.as_ffi()
            .is_freshly_rotated_within(value, max_age_ms, now_ms)
    }

    pub fn fresh_verify_rotated_age_secs(&self, now_ms: i64) -> Option<i64> {
        self.as_ffi().fresh_verify_rotated_age_secs(now_ms)
    }

    pub fn note_challenged(
        &mut self,
        carried_value: Option<&str>,
        extra_values: &[String],
        soft_429: bool,
    ) {
        self.as_ffi_mut()
            .note_challenged(carried_value, extra_values, soft_429);
    }

    pub fn rehabilitate_soft_429_if_confirmed(
        &mut self,
        healthy_value: Option<&str>,
        now_ms: i64,
    ) -> bool {
        self.as_ffi_mut()
            .rehabilitate_soft_429_if_confirmed(healthy_value, now_ms)
    }

    pub fn evaluate_verify_outcome(
        fresh_clearance: Option<&str>,
        previous_clearance: Option<&str>,
        previous_was_challenged: bool,
    ) -> &'static str {
        let clean_fresh = fresh_clearance.unwrap_or("").trim();
        if clean_fresh.is_empty() {
            return "ABSENT";
        }
        let clean_prev = previous_clearance.unwrap_or("").trim();
        if clean_prev.is_empty() || clean_fresh != clean_prev {
            return "ROTATED";
        }
        if previous_was_challenged {
            "STALE_UNCHALLENGED_404"
        } else {
            "EXISTING_VALID"
        }
    }

    pub fn select_rotated_verify_candidate(
        &self,
        observed: &[String],
        initial_clearances: &[String],
        purged_stale: &[String],
        probed_failed: &[String],
    ) -> Option<String> {
        self.as_ffi().select_rotated_verify_candidate(
            observed,
            initial_clearances,
            purged_stale,
            probed_failed,
        )
    }

    pub fn select_winner(
        &mut self,
        observed: &[String],
        verified: bool,
        now_ms: i64,
    ) -> Option<String> {
        self.as_ffi_mut().select_winner(observed, verified, now_ms)
    }

    pub fn clear_incumbent(&mut self) {
        self.as_ffi_mut().clear_incumbent();
    }

    pub fn reset(&mut self) {
        self.as_ffi_mut().reset();
    }
}

// ============================================================================
// VerifyCoordinator State Core + SilentVerifyPolicy + ManualForceRefreshPolicy
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VerifyJoinDecision {
    Leader {
        round: i64,
        presentation: i32,
    },
    Follower {
        round: i64,
        presentation: i32,
        upgraded: bool,
    },
    RecentPass {
        round: i64,
    },
    BlockedByCooldown {
        remain_ms: i64,
        ineffective: bool,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VerifyFinishDecision {
    pub matched: bool,
    pub passed: bool,
    pub round: i64,
    pub ineffective_blocked: bool,
    pub cooldown_remain_ms: i64,
}

#[derive(Debug, Default, Clone)]
pub struct VerifyCoordinatorState {
    pub(crate) round: i64,
    pub(crate) active_round: Option<i64>,
    pub(crate) active_presentation: i32,
    pub(crate) consecutive_failures: i32,
    pub(crate) failure_counted_round: Option<i64>,
    pub(crate) ineffective_strikes: u32,
    pub(crate) unresolved_write_challenge: bool,
    pub(crate) cooldown_until_ms: i64,
    pub(crate) cooldown_is_ineffective: bool,
    pub(crate) silent_backoff_until_ms: i64,
    pub(crate) user_dismissed_until_ms: i64,
    pub(crate) user_dismissed_net_sig: String,
    pub(crate) last_passed_round: i64,
    pub(crate) last_passed_at_ms: i64,
    pub(crate) reply_prompt_quiet_until_ms: i64,
    pub(crate) unresolved_ineffective_clearance: bool,
}

impl VerifyCoordinatorState {
    fn expire_cooldowns(&mut self, now_ms: i64) {
        if self.cooldown_until_ms > 0 {
            let max_cool = if self.cooldown_is_ineffective {
                VERIFY_INEFFECTIVE_COOLDOWN_MS
            } else {
                VERIFY_FAILURE_COOLDOWN_MS
            };
            if self.cooldown_until_ms.saturating_sub(now_ms) > max_cool {
                self.cooldown_until_ms = now_ms.saturating_add(max_cool);
            }
            if now_ms >= self.cooldown_until_ms {
                self.cooldown_until_ms = 0;
                self.cooldown_is_ineffective = false;
                self.unresolved_ineffective_clearance = false;
                self.consecutive_failures = 0;
                self.failure_counted_round = None;
                self.ineffective_strikes = 0;
            }
        }
        if self.silent_backoff_until_ms > 0 {
            if self.silent_backoff_until_ms.saturating_sub(now_ms) > VERIFY_SILENT_BACKOFF_MS {
                self.silent_backoff_until_ms = now_ms.saturating_add(VERIFY_SILENT_BACKOFF_MS);
            }
            if now_ms >= self.silent_backoff_until_ms {
                self.silent_backoff_until_ms = 0;
            }
        }
    }

    pub fn is_active(&self) -> bool {
        self.active_round.is_some()
    }

    pub fn current_round(&self) -> i64 {
        self.round
    }

    pub fn last_passed_round(&self) -> i64 {
        self.last_passed_round
    }

    pub fn note_write_challenge(&mut self) {
        self.unresolved_write_challenge = true;
    }

    pub fn has_unresolved_write_challenge(&self) -> bool {
        self.unresolved_write_challenge
    }

    pub fn invalidate_last_passed(&mut self) {
        self.last_passed_at_ms = 0;
    }

    pub fn record_pass_round(&mut self, round: i64, now_ms: i64) {
        self.clear_user_dismiss();
        self.consecutive_failures = 0;
        self.failure_counted_round = None;
        self.cooldown_until_ms = 0;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until_ms = 0;
        self.unresolved_ineffective_clearance = false;
        self.last_passed_round = round;
        self.last_passed_at_ms = now_ms;
        self.reply_prompt_quiet_until_ms = now_ms + VERIFY_REPLY_PROMPT_QUIET_MS;
    }

    pub fn record_user_dismiss(&mut self, net_sig: &str, now_ms: i64) -> i64 {
        self.user_dismissed_until_ms = now_ms + SILENT_USER_DISMISS_SNOOZE_MS;
        self.user_dismissed_net_sig = net_sig.to_string();
        SILENT_USER_DISMISS_SNOOZE_MS
    }

    pub fn clear_user_dismiss(&mut self) {
        self.user_dismissed_until_ms = 0;
        self.user_dismissed_net_sig.clear();
    }

    pub fn is_user_dismiss_snoozed(&mut self, current_net_sig: &str, now_ms: i64) -> Option<i64> {
        if self.user_dismissed_until_ms <= 0 {
            return None;
        }
        let sig_changed = !self.user_dismissed_net_sig.is_empty()
            && !current_net_sig.is_empty()
            && self.user_dismissed_net_sig != current_net_sig;
        if now_ms >= self.user_dismissed_until_ms || sig_changed {
            self.clear_user_dismiss();
            return None;
        }
        if self.user_dismissed_until_ms.saturating_sub(now_ms) > SILENT_USER_DISMISS_SNOOZE_MS {
            self.user_dismissed_until_ms = now_ms.saturating_add(SILENT_USER_DISMISS_SNOOZE_MS);
        }
        let remain_ms = self.user_dismissed_until_ms - now_ms;
        if remain_ms > 0 {
            Some(remain_ms)
        } else {
            self.clear_user_dismiss();
            None
        }
    }

    pub fn recent_pass_round_for_reply(&self, now_ms: i64) -> Option<i64> {
        let remain_ms = self.reply_prompt_quiet_until_ms.saturating_sub(now_ms);
        if self.last_passed_round > 0 && remain_ms > 0 && remain_ms <= VERIFY_REPLY_PROMPT_QUIET_MS {
            Some(self.last_passed_round)
        } else {
            None
        }
    }

    pub fn has_unresolved_ineffective_clearance(&mut self, now_ms: i64) -> bool {
        self.expire_cooldowns(now_ms);
        self.unresolved_ineffective_clearance
            || (self.cooldown_is_ineffective && self.cooldown_until_ms > now_ms)
    }

    pub fn is_in_cooldown(&mut self, now_ms: i64) -> bool {
        self.expire_cooldowns(now_ms);
        self.cooldown_until_ms > now_ms
    }

    pub fn clear_cooldown_for_manual_verify(&mut self) {
        self.consecutive_failures = 0;
        self.failure_counted_round = None;
        self.ineffective_strikes = 0;
        self.cooldown_until_ms = 0;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until_ms = 0;
        self.unresolved_ineffective_clearance = false;
        self.last_passed_at_ms = 0;
    }

    pub fn record_manual_verify_completed(&mut self, now_ms: i64) -> i64 {
        self.consecutive_failures = 0;
        self.failure_counted_round = None;
        self.ineffective_strikes = 0;
        self.cooldown_until_ms = 0;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until_ms = 0;
        self.unresolved_ineffective_clearance = false;
        if self.active_round.is_none() {
            self.round += 1;
            self.last_passed_round = self.round;
            self.last_passed_at_ms = now_ms;
            self.reply_prompt_quiet_until_ms = now_ms + VERIFY_REPLY_PROMPT_QUIET_MS;
        }
        self.last_passed_round
    }

    pub fn upgrade_active(&mut self, upgrade_to: Option<i32>) -> Value {
        let Some(active_r) = self.active_round else {
            return json!({ "active": false });
        };
        let mut upgraded = false;
        if let Some(lvl) = upgrade_to {
            if lvl > self.active_presentation {
                self.active_presentation = lvl;
                upgraded = true;
            }
        }
        json!({
            "active": true,
            "round": active_r,
            "presentation": self.active_presentation,
            "upgraded": upgraded
        })
    }

    /// Canonical single-flight verification decision supporting both Desktop (5-level)
    /// and Mobile (4-level) presentation profiles without duplicating state machine logic.
    #[allow(clippy::too_many_arguments)]
    pub fn join_or_start_profile(
        &mut self,
        requested_level: i32,
        is_manual: bool,
        is_silent_tier: bool,
        now_ms: i64,
        is_post_pass_replay: bool,
        bypass_user_dismiss: bool,
        current_net_sig: &str,
        reuse_round: bool,
    ) -> VerifyJoinDecision {
        if is_manual {
            self.clear_user_dismiss();
        } else if !bypass_user_dismiss {
            if let Some(remain_ms) = self.is_user_dismiss_snoozed(current_net_sig, now_ms) {
                return VerifyJoinDecision::BlockedByCooldown {
                    remain_ms,
                    ineffective: false,
                };
            }
        }

        if let Some(active_r) = self.active_round {
            let mut upgraded = false;
            if requested_level > self.active_presentation {
                self.active_presentation = requested_level;
                upgraded = true;
            }
            return VerifyJoinDecision::Follower {
                round: active_r,
                presentation: self.active_presentation,
                upgraded,
            };
        }

        self.expire_cooldowns(now_ms);
        if !is_manual {
            if self.cooldown_until_ms > now_ms {
                return VerifyJoinDecision::BlockedByCooldown {
                    remain_ms: self.cooldown_until_ms - now_ms,
                    ineffective: self.cooldown_is_ineffective,
                };
            }
            if is_silent_tier && self.silent_backoff_until_ms > now_ms {
                return VerifyJoinDecision::BlockedByCooldown {
                    remain_ms: self.silent_backoff_until_ms - now_ms,
                    ineffective: false,
                };
            }
            let recent_delta_ms = now_ms.saturating_sub(self.last_passed_at_ms);
            if !is_post_pass_replay
                && self.last_passed_at_ms > 0
                && (0..=VERIFY_RECENT_PASS_COALESCE_MS).contains(&recent_delta_ms)
            {
                return VerifyJoinDecision::RecentPass {
                    round: self.last_passed_round,
                };
            }
        }

        if !reuse_round {
            self.round = self.round.saturating_add(1);
        }
        self.active_round = Some(self.round);
        self.active_presentation = requested_level;
        VerifyJoinDecision::Leader {
            round: self.round,
            presentation: requested_level,
        }
    }

    pub fn join_or_start(
        &mut self,
        requested_level: i32,
        now_ms: i64,
        is_post_pass_replay: bool,
    ) -> Value {
        // Mobile 4-level profile: SILENT == 0, MANUAL == 3.
        match self.join_or_start_profile(
            requested_level,
            requested_level == 3,
            requested_level == 0,
            now_ms,
            is_post_pass_replay,
            true,
            "",
            false,
        ) {
            VerifyJoinDecision::Leader {
                round,
                presentation,
            } => json!({
                "kind": "leader",
                "round": round,
                "presentation": presentation
            }),
            VerifyJoinDecision::Follower {
                round,
                presentation,
                upgraded,
            } => json!({
                "kind": "follower",
                "round": round,
                "presentation": presentation,
                "upgraded": upgraded
            }),
            VerifyJoinDecision::RecentPass { round } => json!({
                "kind": "recent_pass",
                "round": round
            }),
            VerifyJoinDecision::BlockedByCooldown {
                remain_ms,
                ineffective,
            } => json!({
                "kind": "blocked",
                "remainMs": remain_ms,
                "ineffective": ineffective
            }),
        }
    }

    pub fn finish_flight_profile(
        &mut self,
        round: i64,
        passed: bool,
        is_silent_tier: bool,
        now_ms: i64,
        abandoned: bool,
    ) -> VerifyFinishDecision {
        if self.active_round != Some(round) {
            return VerifyFinishDecision {
                matched: false,
                passed: false,
                round,
                ineffective_blocked: false,
                cooldown_remain_ms: 0,
            };
        }
        self.active_round = None;
        self.active_presentation = 0;

        if !passed && abandoned {
            // Passive abort never counts as a failure or backoff.
        } else if passed {
            self.record_pass_round(round, now_ms);
        } else if is_silent_tier {
            self.silent_backoff_until_ms = now_ms + VERIFY_SILENT_BACKOFF_MS;
        } else {
            self.record_round_failure_locked(Some(round), now_ms);
        }

        let remain = (self.cooldown_until_ms - now_ms).max(0);
        VerifyFinishDecision {
            matched: true,
            passed,
            round,
            ineffective_blocked: self.cooldown_is_ineffective && remain > 0,
            cooldown_remain_ms: remain,
        }
    }

    pub fn finish_flight(
        &mut self,
        round: i64,
        passed: bool,
        final_level: i32,
        now_ms: i64,
        abandoned: bool,
    ) -> Value {
        let dec = self.finish_flight_profile(round, passed, final_level == 0, now_ms, abandoned);
        json!({
            "matched": dec.matched,
            "passed": dec.passed,
            "round": dec.round,
            "ineffectiveBlocked": dec.ineffective_blocked,
            "cooldownRemainMs": dec.cooldown_remain_ms
        })
    }

    fn record_round_failure_locked(&mut self, round: Option<i64>, now_ms: i64) {
        if let Some(r) = round {
            if self.failure_counted_round == Some(r) {
                return;
            }
            self.failure_counted_round = Some(r);
        }
        self.consecutive_failures += 1;
        if self.consecutive_failures >= VERIFY_MAX_FAILURES_BEFORE_COOLDOWN {
            self.cooldown_until_ms = now_ms + VERIFY_FAILURE_COOLDOWN_MS;
            self.cooldown_is_ineffective = false;
        }
    }

    pub fn record_round_failure(&mut self, round: Option<i64>, now_ms: i64) -> i64 {
        self.record_round_failure_locked(round, now_ms);
        (self.cooldown_until_ms - now_ms).max(0)
    }

    pub fn record_ineffective_clearance(&mut self, round: i64, now_ms: i64) -> i64 {
        if round == self.round && round == self.last_passed_round && self.last_passed_at_ms > 0 {
            self.unresolved_ineffective_clearance = true;
            self.failure_counted_round = Some(round);
            self.consecutive_failures = VERIFY_MAX_FAILURES_BEFORE_COOLDOWN;
            self.ineffective_strikes = self.ineffective_strikes.saturating_add(1);
            self.cooldown_until_ms = now_ms + VERIFY_INEFFECTIVE_COOLDOWN_MS;
            self.cooldown_is_ineffective = true;
            self.last_passed_at_ms = 0;
        }
        (self.cooldown_until_ms - now_ms).max(0)
    }

    /// Guards against WAF read/write asymmetry: while ANY write challenge remains unresolved,
    /// an ordinary `GET 200` MUST NOT wipe `ineffective_strikes` or the 60s circuit breaker.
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
        self.cooldown_until_ms = 0;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until_ms = 0;
        self.unresolved_ineffective_clearance = false;
    }

    pub fn reset_on_network_change(&mut self) {
        self.unresolved_write_challenge = false;
        self.reset_on_healthy_response();
    }

    pub fn reset_on_session_change(&mut self, otp_start_passed_round: Option<i64>) {
        self.unresolved_write_challenge = false;
        self.clear_user_dismiss();
        self.reset_on_healthy_response();
        self.last_passed_at_ms = 0;
        if otp_start_passed_round.is_none_or(|start| self.last_passed_round <= start) {
            self.reply_prompt_quiet_until_ms = 0;
        }
    }

    pub fn abort_active_round(&mut self, round: Option<i64>) {
        if round.is_none() || self.active_round == round {
            self.active_round = None;
            self.active_presentation = 0;
        }
    }

    pub fn reset_for_testing(&mut self) {
        self.active_round = None;
        self.active_presentation = 0;
        self.round = 0;
        self.last_passed_round = 0;
        self.reset_on_session_change(None);
    }

    pub fn snapshot(&self, now_ms: i64) -> Value {
        let last_passed_age_secs = if self.last_passed_at_ms > 0 {
            Some((now_ms - self.last_passed_at_ms).max(0) / 1_000)
        } else {
            None
        };
        json!({
            "active": self.active_round.is_some(),
            "round": self.round,
            "consecutiveFailures": self.consecutive_failures,
            "ineffectiveStrikes": self.ineffective_strikes,
            "cooldownRemainMs": (self.cooldown_until_ms - now_ms).max(0),
            "cooldownIsIneffective": self.cooldown_is_ineffective && self.cooldown_until_ms > now_ms,
            "silentBackoffRemainMs": (self.silent_backoff_until_ms - now_ms).max(0),
            "userDismissedRemainMs": (self.user_dismissed_until_ms - now_ms).max(0),
            "unresolvedWriteChallenge": self.unresolved_write_challenge,
            "lastPassedAgeSecs": last_passed_age_secs,
            "lastPassedRound": self.last_passed_round
        })
    }
}

pub fn strip_rejected_stale_clearance(raw_cookies: &str, purged_stale: &[String]) -> String {
    if raw_cookies.trim().is_empty() || purged_stale.is_empty() {
        return raw_cookies.to_string();
    }
    let stale_set: HashSet<&str> = purged_stale.iter().map(|s| s.trim()).collect();
    let kept: Vec<&str> = raw_cookies
        .split(';')
        .filter_map(|part| {
            let trimmed = part.trim();
            if trimmed.is_empty() {
                return None;
            }
            if let Some((name, val)) = trimmed.split_once('=') {
                if name.trim().eq_ignore_ascii_case("cf_clearance")
                    && stale_set.contains(val.trim())
                {
                    return None;
                }
            }
            Some(trimmed)
        })
        .collect();
    kept.join("; ")
}

pub fn build_expired_set_cookie_spec(cookie_name: &str, raw_attrs: &str) -> String {
    let clean_name = cookie_name.trim();
    let preserved: Vec<&str> = raw_attrs
        .split(';')
        .map(str::trim)
        .filter(|seg| {
            if seg.is_empty() {
                return false;
            }
            let attr = seg.split('=').next().unwrap_or("").trim();
            !attr.eq_ignore_ascii_case("expires") && !attr.eq_ignore_ascii_case("max-age")
        })
        .collect();
    let has_path = preserved.iter().any(|s| {
        s.split('=')
            .next()
            .unwrap_or("")
            .trim()
            .eq_ignore_ascii_case("path")
    });
    let has_secure = preserved.iter().any(|s| s.eq_ignore_ascii_case("secure"));
    let mut parts: Vec<String> = preserved.into_iter().map(str::to_string).collect();
    if !has_path {
        parts.push("Path=/".to_string());
    }
    if !has_secure {
        parts.push("Secure".to_string());
    }
    parts.push("Max-Age=0".to_string());
    parts.push("Expires=Thu, 01 Jan 1970 00:00:00 GMT".to_string());
    format!("{clean_name}=; {}", parts.join("; "))
}

// ============================================================================
// Routing, NetworkSignature, NetworkHistory, WebView Recycle, Session Cookies
// ============================================================================

pub fn normalize_dns_server_list_signature(raw_dns_csv: &str) -> String {
    let mut saw_link_local = false;
    let mut kept: Vec<String> = Vec::new();
    for raw_entry in raw_dns_csv.split(',') {
        let trimmed = raw_entry.trim();
        if trimmed.is_empty() {
            continue;
        }
        let no_zone = trimmed.split('%').next().unwrap_or("").trim();
        if no_zone.is_empty() {
            continue;
        }
        let lower = no_zone.to_ascii_lowercase();
        let bytes = lower.as_bytes();
        let is_ipv6_link_local = bytes.len() >= 5
            && bytes[0] == b'f'
            && bytes[1] == b'e'
            && matches!(bytes[2], b'8' | b'9' | b'a' | b'b')
            && bytes[3].is_ascii_hexdigit()
            && bytes[4] == b':';
        if is_ipv6_link_local {
            saw_link_local = true;
        } else {
            kept.push(no_zone.to_string());
        }
    }
    if kept.is_empty() {
        return if saw_link_local {
            "linklocal".to_string()
        } else {
            String::new()
        };
    }
    kept.sort();
    kept.dedup();
    kept.join(",")
}

pub fn normalize_effective_network_signature(raw_sig: &str) -> String {
    let clean = raw_sig.trim();
    if clean.is_empty() {
        return String::new();
    }
    let parts: Vec<&str> = clean.split('|').collect();
    if parts.len() == 3 {
        let transports: Vec<&str> = parts[0]
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect();
        let iface = parts[1].trim();
        let normalized_dns = normalize_dns_server_list_signature(parts[2]);
        if transports.contains(&"vpn") && !iface.is_empty() && !normalized_dns.is_empty() {
            return format!("vpn|{iface}|{normalized_dns}");
        }
        return format!("{}|{iface}|{normalized_dns}", transports.join(","));
    }
    clean.to_string()
}

pub(super) fn normalize_effective_network_signature_or_default(raw_sig: &str) -> String {
    let norm = normalize_effective_network_signature(raw_sig);
    if norm.is_empty() {
        "default".to_string()
    } else {
        norm
    }
}

pub fn extract_physical_transport_set(raw_sig: &str) -> String {
    let clean = raw_sig.trim();
    if clean.is_empty() {
        return String::new();
    }
    let first = clean.split('|').next().unwrap_or("");
    let mut items: Vec<String> = first
        .split(',')
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| matches!(s.as_str(), "wifi" | "cell" | "eth"))
        .collect();
    items.sort();
    items.dedup();
    items.join(",")
}

pub fn is_fake_or_tun_ipv4(ip: &str) -> bool {
    let Ok(addr) = ip.trim().parse::<Ipv4Addr>() else {
        return false;
    };
    let [o0, o1, o2, _] = addr.octets();
    (o0 == 198 && (o1 == 18 || o1 == 19))
        || (o0 == 198 && o1 == 51 && o2 == 100)
        || (o0 == 172 && o1 == 19)
}

/// Canonical FakeIP pool detector shared across Rust Core and all platform adapters
/// (`SmartDohDns`, `EchRoutingPolicy`, HarmonyOS):
/// - RFC 2544 `198.18.0.0/15` (Clash / Mihomo / sing-box)
/// - RFC 5737 TEST-NET-2 `198.51.100.0/24` (Surge / Loon / Shadowrocket)
/// - sing-box IPv6 FakeIP ULA `fdfe:dcba:9876::/48`
pub fn is_fake_ip_address(ip: &str) -> bool {
    if let Some(v4) = parse_ipv4_str(ip) {
        let [a, b, c, _] = v4.octets();
        return (a == 198 && (b == 18 || b == 19)) || (a == 198 && b == 51 && c == 100);
    }
    if let Some(v6) = parse_ipv6_str(ip) {
        let o = v6.octets();
        return o[0] == 0xfd
            && o[1] == 0xfe
            && o[2] == 0xdc
            && o[3] == 0xba
            && o[4] == 0x98
            && o[5] == 0x76;
    }
    false
}

/// Canonical poisoned / bogon / FakeIP filter for direct public DNS resolution (e.g. `SmartDohDns`).
pub fn is_poisoned_direct_ip(ip: &str) -> bool {
    if let Some(v4) = parse_ipv4_str(ip) {
        if v4.is_unspecified()
            || v4.is_loopback()
            || v4.is_link_local()
            || v4.is_multicast()
            || v4.is_broadcast()
        {
            return true;
        }
        if is_fake_ip_address(ip) {
            return true;
        }
        let [a, b, c, _] = v4.octets();
        // RFC 5737 TEST-NET-1 / TEST-NET-3 & reserved 0.x / 240+ bogons
        if (a == 192 && b == 0 && c == 2) || (a == 203 && b == 0 && c == 113) {
            return true;
        }
        return a == 0 || a >= 240;
    }
    if let Some(v6) = parse_ipv6_str(ip) {
        if v6.is_unspecified() || v6.is_loopback() || v6.is_multicast() {
            return true;
        }
        let o = v6.octets();
        // Link-local `fe80::/10`
        if o[0] == 0xfe && (o[1] & 0xc0) == 0x80 {
            return true;
        }
        // Unique Local Address `fc00::/7` (includes sing-box `fdfe:dcba:9876::2`)
        if (o[0] & 0xfe) == 0xfc {
            return true;
        }
        // Documentation `2001:db8::/32`
        if o[0] == 0x20 && o[1] == 0x01 && o[2] == 0x0d && o[3] == 0xb8 {
            return true;
        }
        return false;
    }
    true
}

pub fn classify_direct_ip_json(ip: &str) -> serde_json::Value {
    serde_json::json!({
        "isFakeIp": is_fake_ip_address(ip),
        "isPoisonedDirect": is_poisoned_direct_ip(ip),
    })
}

pub(super) fn parse_ipv4_str(raw: &str) -> Option<Ipv4Addr> {
    raw.trim()
        .trim_start_matches('[')
        .trim_end_matches(']')
        .parse::<Ipv4Addr>()
        .ok()
}

pub(super) fn parse_ipv6_str(raw: &str) -> Option<std::net::Ipv6Addr> {
    let clean = raw
        .trim()
        .trim_start_matches('[')
        .trim_end_matches(']')
        .split('%')
        .next()
        .unwrap_or("");
    clean.parse::<std::net::Ipv6Addr>().ok()
}

pub fn classify_system_dns_addresses(addresses: &[String]) -> &'static str {
    if addresses.is_empty() {
        return "UNKNOWN";
    }
    let mut all_public = true;
    for raw in addresses {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            all_public = false;
            continue;
        }
        if is_fake_ip_address(trimmed) {
            return "FAKE_IP";
        }
        if let Some(v4) = parse_ipv4_str(trimmed) {
            let [a, b, c, _] = v4.octets();
            let public_v4 = (1..=223).contains(&a)
                && a != 10
                && a != 127
                && !(a == 100 && (64..=127).contains(&b))
                && !(a == 169 && b == 254)
                && !(a == 172 && (16..=31).contains(&b))
                && !(a == 192 && (b == 168 || (b == 0 && (c == 0 || c == 2)) || (b == 88 && c == 99)))
                && !(a == 198 && ((b == 18 || b == 19) || (b == 51 && c == 100)))
                && !(a == 203 && b == 0 && c == 113);
            if !public_v4 {
                all_public = false;
            }
            continue;
        }
        if let Some(v6) = parse_ipv6_str(trimmed) {
            let octets = v6.octets();
            let first = octets[0];
            let second = octets[1];
            let third = octets[2];
            let fourth = octets[3];
            let global_unicast = (0x20..=0x3f).contains(&first)
                && !(first == 0x20 && second == 0x01 && third == 0x0d && fourth == 0xb8);
            if !global_unicast {
                all_public = false;
            }
            continue;
        }
        all_public = false;
    }
    if all_public {
        "PUBLIC"
    } else {
        "UNKNOWN"
    }
}

