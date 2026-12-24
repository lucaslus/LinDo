// @contract
// Owned state:    CfClearanceAuthority (single authoritative cf_clearance state machine)
// Inputs/Events:  confirm_healthy, note_challenged*, rehabilitate_soft_429_if_confirmed, select_winner*
// Forbidden:      whitewashing hard-challenged tickets or overwriting newer healthy incumbent
// Log tag:        [net.cf_clearance]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib net_policy

use super::*;

// ============================================================================
// 1. CfClearanceAuthority v2 — Pure Incumbent Stickiness (No False Blacklist)
// ============================================================================

/// Authoritative session-level state machine for `cf_clearance`.
///
/// Core invariants:
/// - NEVER maintain a permanent blacklist of previously challenged values — a valid clearance can
///   momentarily hit a rate-limit burst; permanently blacklisting it causes false rejections on
///   restore/startup.
/// - Track ONLY the single live `incumbent` and the single `last_challenged` incumbent value:
///   1. `verified == true` (right after `/challenge` passes) -> adopt fresh `.linux.do` winner immediately.
///   2. Healthy sticky `incumbent` (not matching `last_challenged`, within rotation age, still in store) -> keep it.
///   3. Rotation open (`incumbent` empty, challenged, or approaching expiry) -> adopt canonical `.linux.do` value.
///   4. Transient empty browser cookie read -> preserve healthy fresh incumbent.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VerifyTicketOutcome {
    /// A brand-new unchallenged `cf_clearance` was minted during `/challenge`.
    Rotated,
    /// Existing `cf_clearance` was NOT previously challenged and origin reached cleanly.
    ExistingValid,
    /// Previous `cf_clearance` WAS challenged, `/challenge` hit unchallenged origin 404/200,
    /// and NO fresh `cf_clearance` was minted -> stale ticket MUST NOT be washed clean!
    StaleUnchallenged404,
    /// No `cf_clearance` exists in browser cookie store.
    Absent,
}

/// Invariant 1: `force_refresh` is strictly manual-only and non-sticky.
/// Non-Manual presentations (`Silent`, `Proactive`, `Pill`, `Blocking`) MUST ALWAYS clamp to `false`.
pub fn effective_force_refresh(requested: VerifyPresentation, force_refresh: bool) -> bool {
    requested == VerifyPresentation::Manual && force_refresh
}

/// Strip ONLY stale `cf_clearance` while strictly preserving Discourse login session cookies
/// (`_t`, `_forum_session`) as well as Cloudflare bot-management cookies (`__cf_bm`, `_cfuvid`, `cf_chl_rc_*`).
pub fn strip_cf_cookies_preserving_session(raw_cookies: &str) -> String {
    raw_cookies
        .split(';')
        .map(|s| s.trim())
        .filter(|s| !s.is_empty() && !s.starts_with("cf_clearance="))
        .collect::<Vec<_>>()
        .join("; ")
}

#[derive(Debug, Clone, Default)]
pub struct CfClearanceAuthority {
    pub incumbent: Option<String>,
    pub last_challenged: Option<String>,
    pub(super) challenged_values: VecDeque<String>,
    pub(super) hard_challenged_values: VecDeque<String>,
    pub updated_at_ms: u64,
    pub total_rotations: u32,
    pub verify_pass_epoch: u64,
    pub(super) last_verify_rotated_value: Option<String>,
    pub(super) last_verify_rotated_at_ms: u64,
    // Tracks the evicted incumbent's own issue timestamp so `rehabilitate_verified_without_rotation`
    // and `rehabilitate_soft_429_if_confirmed` restore ONLY that ticket's exact age.
    pub(super) challenged_issue_timestamps: VecDeque<(String, u64)>,
}

impl CfClearanceAuthority {
    pub fn from_persisted(raw_cookies: &str, saved_updated_at_ms: u64, now_ms: u64) -> Self {
        let mut auth = Self::default();
        for seg in raw_cookies.split(';') {
            let trimmed = seg.trim();
            if let Some((k, v)) = trimmed.split_once('=') {
                if k.trim() == "cf_clearance" {
                    let cf = v.trim();
                    if !cf.is_empty()
                        && saved_updated_at_ms > 0
                        && now_ms.saturating_sub(saved_updated_at_ms) <= CF_COLD_SEED_MAX_AGE_MS
                    {
                        auth.incumbent = Some(cf.to_string());
                        auth.updated_at_ms = saved_updated_at_ms;
                    }
                    break;
                }
            }
        }
        auth
    }

    pub fn challenged_values(&self) -> &VecDeque<String> {
        &self.challenged_values
    }

    pub fn hard_challenged_values(&self) -> &VecDeque<String> {
        &self.hard_challenged_values
    }

    pub fn challenged_last(&self) -> Option<&str> {
        self.challenged_values.back().map(String::as_str).or(self.last_challenged.as_deref())
    }

    pub fn clear_incumbent(&mut self) {
        self.incumbent = None;
        self.updated_at_ms = 0;
    }

    pub fn is_challenged(&self, value: &str) -> bool {
        let trimmed = value.trim();
        !trimmed.is_empty()
            && (self.challenged_values.iter().any(|v| v == trimmed)
                || self.hard_challenged_values.iter().any(|v| v == trimmed)
                || self.last_challenged.as_deref() == Some(trimmed))
    }

    pub fn is_hard_challenged(&self, value: &str) -> bool {
        let trimmed = value.trim();
        !trimmed.is_empty() && self.hard_challenged_values.iter().any(|v| v == trimmed)
    }

    pub fn has_healthy_incumbent(&self) -> bool {
        self.incumbent
            .as_deref()
            .map(|v| !v.is_empty() && !self.is_challenged(v))
            .unwrap_or(false)
    }

    pub fn age_secs(&self, now_ms: u64) -> Option<u64> {
        if self.incumbent.is_some() && self.updated_at_ms > 0 {
            Some(now_ms.saturating_sub(self.updated_at_ms) / 1000)
        } else {
            None
        }
    }

    pub fn confirm_healthy(&mut self, value: &str, now_ms: u64) {
        let trimmed = value.trim();
        if trimmed.is_empty() || self.is_challenged(trimmed) {
            return;
        }
        if self.incumbent.as_deref() != Some(trimmed) {
            self.incumbent = Some(trimmed.to_string());
            self.updated_at_ms = now_ms;
        } else if self.updated_at_ms == 0 {
            self.updated_at_ms = now_ms;
        }
    }

    /// Hydrates a persisted `cf_clearance` value and its original issue timestamp (synced from
    /// mobile encrypted storage across app restarts) without falsely resetting its age to `now_ms`.
    pub fn hydrate_persisted(&mut self, value: &str, saved_updated_at_ms: u64, now_ms: u64) {
        let trimmed = value.trim();
        if trimmed.is_empty() || saved_updated_at_ms == 0 || self.is_challenged(trimmed) {
            return;
        }
        if now_ms.saturating_sub(saved_updated_at_ms) > CF_COLD_SEED_MAX_AGE_MS {
            return;
        }
        if self.incumbent.as_deref() != Some(trimmed) || self.updated_at_ms == 0 {
            self.incumbent = Some(trimmed.to_string());
            self.updated_at_ms = saved_updated_at_ms;
        } else if saved_updated_at_ms < self.updated_at_ms {
            // Preserve the earlier persisted issue timestamp rather than masking real ticket age.
            self.updated_at_ms = saved_updated_at_ms;
        }
    }

    /// Records a `cf_clearance` that was genuinely rotated during an active verification session
    /// (distinguished from cold-boot cookie seeding) so reactive "去验证" taps within 30s of
    /// rotation can test `/challenge` + `/session/csrf.json` without preemptively deleting the
    /// brand-new ticket and forcing a duplicate Turnstile solve.
    pub fn note_verify_rotated(&mut self, value: &str, now_ms: u64) {
        let trimmed = value.trim();
        if trimmed.is_empty() || self.is_challenged(trimmed) {
            return;
        }
        self.last_verify_rotated_value = Some(trimmed.to_string());
        self.last_verify_rotated_at_ms = now_ms;
        self.confirm_healthy(trimmed, now_ms);
    }

    /// Authoritative active-verify rotation commit (used by host-verified clearance events):
    /// rehabilitates ONLY `value` from any prior challenged blacklist and preserves its original
    /// issue timestamp (`issue_updated_at_ms` / incumbent / challenged-history) so 11h natural
    /// rotation age stays accurate while arming the 30s fresh-rotation window at `now_ms`.
    pub fn note_verify_rotated_with_issue_ts(
        &mut self,
        value: &str,
        now_ms: u64,
        issue_updated_at_ms: Option<u64>,
    ) {
        let clean = value.trim();
        if clean.is_empty() {
            return;
        }
        self.challenged_values.retain(|v| v != clean);
        self.hard_challenged_values.retain(|v| v != clean);
        if self.last_challenged.as_deref() == Some(clean) {
            self.last_challenged = self.challenged_values.back().cloned();
        }
        let known_challenged_ts = self
            .challenged_issue_timestamps
            .iter()
            .find(|(v, _)| v == clean)
            .map(|(_, ts)| *ts)
            .unwrap_or(0);
        self.challenged_issue_timestamps.retain(|(v, _)| v != clean);
        let prev_same_incumbent = self.incumbent.as_deref() == Some(clean);
        self.last_verify_rotated_value = Some(clean.to_string());
        self.last_verify_rotated_at_ms = now_ms;
        self.incumbent = Some(clean.to_string());
        if let Some(ts) = issue_updated_at_ms.filter(|&t| t > 0) {
            self.updated_at_ms = ts;
        } else if prev_same_incumbent && self.updated_at_ms > 0 {
            // Preserve existing incumbent's original issue timestamp.
        } else if known_challenged_ts > 0 {
            self.updated_at_ms = known_challenged_ts;
        } else {
            self.updated_at_ms = now_ms;
        }
    }

    pub fn is_freshly_rotated_within(&self, value: &str, max_age_ms: u64, now_ms: u64) -> bool {
        let trimmed = value.trim();
        if trimmed.is_empty() || self.is_challenged(trimmed) {
            return false;
        }
        let Some(ref rotated) = self.last_verify_rotated_value else {
            return false;
        };
        if trimmed != rotated || self.last_verify_rotated_at_ms == 0 {
            return false;
        }
        now_ms.saturating_sub(self.last_verify_rotated_at_ms) <= max_age_ms
    }

    pub fn fresh_verify_rotated_age_secs(&self, now_ms: u64) -> Option<u64> {
        let rotated = self.last_verify_rotated_value.as_deref()?.trim();
        if rotated.is_empty() || self.last_verify_rotated_at_ms == 0 || self.is_challenged(rotated) {
            return None;
        }
        Some(now_ms.saturating_sub(self.last_verify_rotated_at_ms) / 1000)
    }

    pub fn select_rotated_verify_candidate<'a>(
        &self,
        observed_cfs: &'a [String],
        baseline_cfs: &std::collections::HashSet<String>,
        failed_cfs: &std::collections::HashSet<String>,
    ) -> Option<&'a str> {
        observed_cfs
            .iter()
            .map(|s| s.trim())
            .filter(|s| {
                !s.is_empty()
                    && !baseline_cfs.contains(*s)
                    && !failed_cfs.contains(*s)
                    && !self.is_challenged(s)
            })
            .last()
    }

    pub fn note_challenged(&mut self, carried_value: Option<&str>) {
        self.note_challenged_with_soft(carried_value, false);
    }

    /// Soft-marks a `cf_clearance` after repeated no-Retry-After foreground challenge-429 hits:
    /// interactive verification will purge/rotate it cleanly, while a subsequent healthy foreground
    /// 2xx can rehabilitate it via [`Self::rehabilitate_soft_429_if_confirmed`] as long as no hard
    /// (403/503) challenge has been recorded.
    pub fn note_challenged_soft_429(&mut self, carried_value: Option<&str>) {
        self.note_challenged_with_soft(carried_value, true);
    }

    fn note_challenged_with_soft(&mut self, carried_value: Option<&str>, soft_429: bool) {
        let target = carried_value
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .map(|s| s.to_string())
            .or_else(|| self.incumbent.clone());
        if let Some(dead) = target {
            if self.incumbent.as_deref() == Some(dead.as_str()) {
                if self.updated_at_ms > 0 {
                    let ts = self.updated_at_ms;
                    self.challenged_issue_timestamps.retain(|(v, _)| v != &dead);
                    self.challenged_issue_timestamps.push_back((dead.clone(), ts));
                    while self.challenged_issue_timestamps.len() > 4 {
                        self.challenged_issue_timestamps.pop_front();
                    }
                }
                self.incumbent = None;
            }
            if self.last_verify_rotated_value.as_deref() == Some(dead.as_str()) {
                self.last_verify_rotated_value = None;
                self.last_verify_rotated_at_ms = 0;
            }
            self.challenged_values.retain(|v| v != &dead);
            self.challenged_values.push_back(dead.clone());
            while self.challenged_values.len() > 4 {
                self.challenged_values.pop_front();
            }
            if !soft_429 {
                // Keep hard-challenged tickets in an independent bounded queue so 4 subsequent
                // soft-429 tickets can never evict an active hard-challenge marker.
                self.hard_challenged_values.retain(|v| v != &dead);
                self.hard_challenged_values.push_back(dead.clone());
                while self.hard_challenged_values.len() > 4 {
                    self.hard_challenged_values.pop_front();
                }
            }
            self.last_challenged = Some(dead);
        }
    }

    pub fn rehabilitate_soft_429_if_confirmed(
        &mut self,
        healthy_value: Option<&str>,
        now_ms: u64,
    ) -> bool {
        let clean = healthy_value.unwrap_or("").trim();
        // Never blindly clear the soft-challenged queue when no confirmed healthy ticket is supplied.
        if clean.is_empty() {
            return false;
        }
        // Only block rehabilitation when `clean` ITSELF was hard-challenged — an unrelated
        // older hard-challenged ticket in `hard_challenged_values` must never block a newer
        // rotated ticket from recovering after a transient soft-429.
        if self.is_hard_challenged(clean) {
            return false;
        }
        let was_soft = self.challenged_values.iter().any(|v| v == clean)
            || self.last_challenged.as_deref() == Some(clean);
        if !was_soft {
            return false;
        }
        self.challenged_values.retain(|v| v != clean);
        if self.last_challenged.as_deref() == Some(clean) {
            self.last_challenged = self.challenged_values.back().cloned();
        }
        let saved_ts = self
            .challenged_issue_timestamps
            .iter()
            .find(|(v, _)| v == clean)
            .map(|(_, ts)| *ts)
            .unwrap_or(0);
        self.challenged_issue_timestamps.retain(|(v, _)| v != clean);
        // Only restore `clean` as the active incumbent if there isn't already a newer healthy
        // incumbent; otherwise rehabilitating an older soft-429 ticket would roll back a freshly
        // rotated healthy ticket and its issue timestamp.
        let should_restore_incumbent = self.incumbent.is_none()
            || self.incumbent.as_deref() == Some(clean)
            || self
                .incumbent
                .as_deref()
                .is_some_and(|inc| self.is_challenged(inc));
        if should_restore_incumbent {
            self.incumbent = Some(clean.to_string());
            if saved_ts > 0 {
                self.updated_at_ms = saved_ts;
            } else if self.updated_at_ms == 0 {
                self.updated_at_ms = now_ms;
            }
        }
        true
    }

    pub fn reset(&mut self) {
        self.incumbent = None;
        self.last_challenged = None;
        self.challenged_values.clear();
        self.hard_challenged_values.clear();
        self.challenged_issue_timestamps.clear();
        self.updated_at_ms = 0;
        self.last_verify_rotated_value = None;
        self.last_verify_rotated_at_ms = 0;
    }

    pub fn mark_rotation_open(&mut self) {
        self.updated_at_ms = 0;
        self.last_challenged = None;
        self.challenged_values.clear();
        self.hard_challenged_values.clear();
        self.challenged_issue_timestamps.clear();
    }

    /// Evaluates whether `/challenge` actually produced a valid clearance or merely hit an unchallenged
    /// Discourse 404 while still carrying a falsified `cf_clearance` (preventing false clearance whitewashing).
    pub fn evaluate_verify_outcome(
        &self,
        baseline_cfs: &std::collections::HashSet<String>,
        current_cfs: &[String],
        previous_was_challenged: bool,
        saw_origin_pass: bool,
    ) -> VerifyTicketOutcome {
        let clean_current: Vec<&str> = current_cfs
            .iter()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .collect();
        if clean_current.is_empty() {
            return VerifyTicketOutcome::Absent;
        }
        let has_fresh = clean_current
            .iter()
            .any(|c| !baseline_cfs.contains(*c) && !self.is_challenged(c));
        if has_fresh {
            return VerifyTicketOutcome::Rotated;
        }
        let any_unchallenged = clean_current.iter().any(|c| !self.is_challenged(c));
        if previous_was_challenged || !any_unchallenged {
            VerifyTicketOutcome::StaleUnchallenged404
        } else if saw_origin_pass {
            VerifyTicketOutcome::ExistingValid
        } else {
            VerifyTicketOutcome::Absent
        }
    }

    /// `candidates` is `Vec<(value, host_only)>`. Canonical Cloudflare `cf_clearance` has `host_only == false` (`Domain=.linux.do`).
    pub fn select_winner(
        &mut self,
        candidates: &[(String, bool)],
        verified: bool,
        now_ms: u64,
    ) -> Option<String> {
        self.select_winner_with_preferred(candidates, verified, now_ms, None)
    }

    /// Like [`Self::select_winner`], but when `verified == true` and `preferred_fresh` matches an
    /// unchallenged candidate in `candidates`, prioritizes `preferred_fresh` even if an older
    /// unchallenged `.linux.do` entry coexists alongside a fresh `host_only` cookie.
    pub fn select_winner_with_preferred(
        &mut self,
        candidates: &[(String, bool)],
        verified: bool,
        now_ms: u64,
        preferred_fresh: Option<&str>,
    ) -> Option<String> {
        self.select_winner_preserving_challenged(candidates, verified, now_ms, preferred_fresh, true)
    }

    /// Commits a verified fresh `cf_clearance` ticket and clears the challenged blacklist ONLY
    /// after the caller has validated the persisted ticket and confirmed no concurrent 2nd challenge.
    pub fn commit_verified_clearance(&mut self, win: &str, now_ms: u64) {
        self.commit_verified_clearance_inner(win, now_ms, true);
    }

    /// Rehabilitates a pre-existing `cf_clearance` after `/challenge` 404 + `/session/csrf.json` 200
    /// (`verified_without_rotation`), clearing ONLY this ticket from any prior challenged blacklist
    /// while preserving its own original issue timestamp when already known so an aging ticket's 11h
    /// rotation window stays accurate and unrelated poisoned tickets remain blacklisted.
    pub fn rehabilitate_verified_without_rotation(&mut self, value: &str, now_ms: u64) {
        let trimmed = value.trim();
        if trimmed.is_empty() {
            self.mark_rotation_open();
            return;
        }
        let saved_challenged_ts = self
            .challenged_issue_timestamps
            .iter()
            .find(|(v, _)| v == trimmed)
            .map(|(_, ts)| *ts)
            .unwrap_or(0);
        let prev_ts = if self.incumbent.as_deref() == Some(trimmed) && self.updated_at_ms > 0 {
            self.updated_at_ms
        } else {
            saved_challenged_ts
        };
        self.incumbent = Some(trimmed.to_string());
        if self.last_challenged.as_deref() == Some(trimmed) {
            self.last_challenged = None;
        }
        self.challenged_values.retain(|v| v != trimmed);
        self.hard_challenged_values.retain(|v| v != trimmed);
        self.challenged_issue_timestamps.retain(|(v, _)| v != trimmed);
        self.updated_at_ms = if prev_ts > 0 { prev_ts } else { now_ms };
        self.last_verify_rotated_value = Some(trimmed.to_string());
        self.last_verify_rotated_at_ms = now_ms;
        self.verify_pass_epoch = self.verify_pass_epoch.saturating_add(1);
    }

    fn commit_verified_clearance_inner(&mut self, win: &str, now_ms: u64, mark_verify_rotated: bool) {
        let trimmed = win.trim();
        if trimmed.is_empty() {
            return;
        }
        let prev_same_incumbent = self.incumbent.as_deref() == Some(trimmed);
        let known_challenged_ts = self
            .challenged_issue_timestamps
            .iter()
            .find(|(v, _)| v == trimmed)
            .map(|(_, ts)| *ts)
            .unwrap_or(0);
        if !prev_same_incumbent {
            self.total_rotations = self.total_rotations.saturating_add(1);
        }
        self.incumbent = Some(trimmed.to_string());
        if self.last_challenged.as_deref() == Some(trimmed) {
            self.last_challenged = None;
        }
        // Remove ONLY the verified winning ticket so unrelated poisoned tickets stay blacklisted.
        self.challenged_values.retain(|v| v != trimmed);
        self.hard_challenged_values.retain(|v| v != trimmed);
        self.challenged_issue_timestamps.retain(|(v, _)| v != trimmed);
        if prev_same_incumbent && self.updated_at_ms > 0 {
            // Keep existing incumbent's original issue timestamp.
        } else if known_challenged_ts > 0 {
            self.updated_at_ms = known_challenged_ts;
        } else {
            self.updated_at_ms = now_ms;
        }
        if mark_verify_rotated {
            self.verify_pass_epoch = self.verify_pass_epoch.saturating_add(1);
            self.last_verify_rotated_value = Some(trimmed.to_string());
            self.last_verify_rotated_at_ms = now_ms;
        }
    }

    /// Selects a winning `cf_clearance` candidate while optionally keeping `challenged_values`
    /// intact until the caller confirms the persisted ticket via [`Self::commit_verified_clearance`].
    pub fn select_winner_preserving_challenged(
        &mut self,
        candidates: &[(String, bool)],
        verified: bool,
        now_ms: u64,
        preferred_fresh: Option<&str>,
        clear_challenged_on_win: bool,
    ) -> Option<String> {
        let valid: Vec<&(String, bool)> = candidates
            .iter()
            .filter(|(v, _)| {
                let t = v.trim();
                !t.is_empty() && !self.is_challenged(t)
            })
            .collect();

        if verified {
            let preferred_match = preferred_fresh
                .map(str::trim)
                .filter(|s| !s.is_empty() && !self.is_challenged(s))
                .and_then(|pref| valid.iter().rev().find(|(v, _)| v.trim() == pref));
            // Right after user passes `/challenge` / login, prefer a newly rotated `.linux.do` ticket over the old incumbent.
            let rotated_domain = valid.iter().rev().find(|(v, host_only)| {
                !*host_only && self.incumbent.as_deref() != Some(v.as_str())
            });
            let any_domain = valid.iter().rev().find(|(_, host_only)| !*host_only);
            let chosen = preferred_match
                .or(rotated_domain)
                .or(any_domain)
                .or_else(|| valid.last())
                .map(|(v, _)| v.clone());
            if let Some(ref win) = chosen {
                if clear_challenged_on_win {
                    // Preserve cold-boot vs active-verify rotation distinction: generic `select_winner`
                    // commits incumbent/timestamp without arming the 30s active-verify rotation guard.
                    self.commit_verified_clearance_inner(win, now_ms, false);
                }
                return chosen;
            }
        }

        // Sticky incumbent rule: if incumbent is healthy, not approaching natural rotation age,
        // and still present in browser cookies, keep it regardless of WebKit/WebView2 enumeration order.
        if let Some(ref inc) = self.incumbent {
            let within_sticky_ttl = self.updated_at_ms == 0
                || now_ms.saturating_sub(self.updated_at_ms) < CF_NATURAL_ROTATION_AGE_MS;
            if within_sticky_ttl && !self.is_challenged(inc) {
                if valid.iter().any(|(v, _)| v == inc) {
                    if self.updated_at_ms == 0 {
                        self.updated_at_ms = now_ms;
                    }
                    return Some(inc.clone());
                }
            }
        }

        // Rotation window open: adopt canonical `.linux.do` (`host_only == false`) candidate first.
        let natural = valid
            .iter()
            .rev()
            .find(|(_, host_only)| !*host_only)
            .or_else(|| valid.last())
            .map(|(v, _)| v.clone());
        if let Some(ref win) = natural {
            let changed = self.incumbent.as_deref() != Some(win.as_str());
            if changed {
                self.total_rotations = self.total_rotations.saturating_add(1);
                self.incumbent = Some(win.clone());
                self.updated_at_ms = now_ms;
            } else if self.updated_at_ms == 0 {
                self.updated_at_ms = now_ms;
            }
            return natural;
        }

        // Transient empty read protection: if browser returned 0 cf_clearance cookies transiently while incumbent is fresh & healthy.
        if candidates.is_empty() {
            if let Some(ref inc) = self.incumbent {
                if !self.is_challenged(inc)
                    && self.updated_at_ms > 0
                    && now_ms.saturating_sub(self.updated_at_ms) <= CF_COLD_SEED_MAX_AGE_MS
                {
                    return Some(inc.clone());
                }
            }
        }

        None
    }

    pub fn should_seed_cold_start(
        &self,
        saved_cf: &str,
        saved_updated_at_ms: u64,
        browser_has_cf: bool,
        now_ms: u64,
    ) -> bool {
        if browser_has_cf {
            return false;
        }
        let clean = saved_cf.trim();
        if clean.is_empty() || self.is_challenged(clean) {
            return false;
        }
        saved_updated_at_ms > 0
            && now_ms.saturating_sub(saved_updated_at_ms) <= CF_COLD_SEED_MAX_AGE_MS
    }
}

// ============================================================================
// 2. Single-Flight VerifyCoordinator with Monotonic Escalation & Circuit Breaker
// ============================================================================

/// Monotonic UI intrusiveness level for a Cloudflare verification round.
/// `Silent(0) < Pill(1) < Proactive(2) < Blocking(3) < Manual(4)` — concurrent callers joining the same round
/// atomically take `max(current, requested)`, never downgrading, and waking the leader immediately.
pub const VERIFY_PILL_DELAY_MS: u64 = 2_000;

