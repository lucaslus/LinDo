use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

pub const TIMINGS_HARD_CHALLENGE_THRESHOLD: i32 = 3;
pub const READING_SYNC_DISMISS_SNOOZE_MS: i64 = 30 * 60 * 1_000;
pub const READING_SYNC_UNRESOLVED_VERIFY_SNOOZE_MS: i64 = 15 * 60 * 1_000;

/// Per-session `POST /topics/timings` backoff (`120s -> 240s -> 300s`, 10 min idle reset, `<4s` dedupe)
/// so background reading sync yields cleanly without stalling foreground reads or chat.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReadingTimingBackoffDomain {
    owner: i64,
    until_ms: i64,
    duration_ms: i64,
    last_hit_at_ms: i64,
}

impl Default for ReadingTimingBackoffDomain {
    fn default() -> Self {
        Self {
            owner: -1,
            until_ms: 0,
            duration_ms: 0,
            last_hit_at_ms: 0,
        }
    }
}

impl ReadingTimingBackoffDomain {
    const MIN_BACKOFF_MS: i64 = 120_000;
    const MAX_BACKOFF_MS: i64 = 300_000;
    const IDLE_RESET_MS: i64 = 600_000;
    const DEDUPE_MS: i64 = 4_000;

    pub fn record(&mut self, account: i64, now_ms: i64) -> i64 {
        let elapsed = now_ms - self.last_hit_at_ms;
        if self.duration_ms == 0
            || self.owner != account
            || !(0..=Self::IDLE_RESET_MS).contains(&elapsed)
        {
            self.duration_ms = 0;
        } else if elapsed < Self::DEDUPE_MS {
            return self.remaining(account, now_ms);
        }
        self.owner = account;
        self.last_hit_at_ms = now_ms;
        self.duration_ms =
            (self.duration_ms.saturating_mul(2)).clamp(Self::MIN_BACKOFF_MS, Self::MAX_BACKOFF_MS);
        self.until_ms = now_ms.saturating_add(self.duration_ms);
        self.duration_ms
    }

    pub fn remaining(&self, account: i64, now_ms: i64) -> i64 {
        if self.owner == account && self.until_ms > 0 && now_ms >= self.last_hit_at_ms {
            (self.until_ms - now_ms).clamp(0, Self::MAX_BACKOFF_MS)
        } else {
            0
        }
    }

    pub fn reset(&mut self) {
        *self = Self::default();
    }
}

/// Queue flush retry delay for consecutive ScreenTrack verification blocks (`90s -> 180s -> 360s -> 600s`).
pub fn verification_block_delay_ms_for_streak(streak: i32) -> i64 {
    let shift = (streak - 3).max(0).min(3) as u32;
    (90_000i64.saturating_mul(1i64 << shift)).min(600_000)
}

/// Pure Light-DDD state machine for `POST /topics/timings` challenge isolation, network-signature
/// snoozing (`v1.1.76` `f400c19`), non-intrusive verify hint lifecycle, and timing backoff.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScreenTrackStateMachine {
    pub reading_sync_verify_needed: bool,
    pub consecutive_timings_hard_challenges: i32,
    pub dismissed_reading_sync_cf_key: Option<String>,
    pub last_non_empty_timings_cf_key: Option<String>,
    pub force_refresh_clearance_on_next_manual_verify: bool,
    pub has_unresolved_timings_challenge: bool,
    pub reading_sync_verify_armed_in_flight: bool,
    pub reading_sync_snoozed_until_ms: i64,
    pub reading_sync_snoozed_net_sig: String,
    #[serde(default)]
    pub unresolved_verify_snooze_active: bool,
    pub timing_backoff: ReadingTimingBackoffDomain,
}

impl Default for ScreenTrackStateMachine {
    fn default() -> Self {
        Self {
            reading_sync_verify_needed: false,
            consecutive_timings_hard_challenges: 0,
            dismissed_reading_sync_cf_key: None,
            last_non_empty_timings_cf_key: None,
            force_refresh_clearance_on_next_manual_verify: false,
            has_unresolved_timings_challenge: false,
            reading_sync_verify_armed_in_flight: false,
            reading_sync_snoozed_until_ms: 0,
            reading_sync_snoozed_net_sig: String::new(),
            unresolved_verify_snooze_active: false,
            timing_backoff: ReadingTimingBackoffDomain::default(),
        }
    }
}

impl ScreenTrackStateMachine {
    fn normalize_cf_key(carried_cf: Option<&str>) -> String {
        carried_cf
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("__none__")
            .to_string()
    }

    pub fn note_timings_hard_challenge(
        &mut self,
        carried_cf: Option<&str>,
        cur_net_sig: &str,
        now_ms: i64,
    ) -> bool {
        self.has_unresolved_timings_challenge = true;
        let cf_key = Self::normalize_cf_key(carried_cf);
        if self.reading_sync_snoozed_until_ms > 0
            && (now_ms >= self.reading_sync_snoozed_until_ms
                || self.reading_sync_snoozed_net_sig != cur_net_sig)
        {
            self.reading_sync_snoozed_until_ms = 0;
            self.reading_sync_snoozed_net_sig.clear();
            self.dismissed_reading_sync_cf_key = None;
            self.unresolved_verify_snooze_active = false;
            self.consecutive_timings_hard_challenges = 0;
        }
        if cf_key != "__none__" && self.last_non_empty_timings_cf_key.as_deref() != Some(cf_key.as_str())
        {
            if self.last_non_empty_timings_cf_key.is_some() {
                self.consecutive_timings_hard_challenges = 0;
            }
            self.last_non_empty_timings_cf_key = Some(cf_key.clone());
        }
        self.consecutive_timings_hard_challenges =
            self.consecutive_timings_hard_challenges.saturating_add(1);
        if self.consecutive_timings_hard_challenges < TIMINGS_HARD_CHALLENGE_THRESHOLD {
            return false;
        }
        if !self.unresolved_verify_snooze_active
            && self.dismissed_reading_sync_cf_key.as_deref() == Some(cf_key.as_str())
        {
            return false;
        }
        // Only a genuinely rotated non-empty ticket after a manual non-empty dismiss may break snooze.
        // Neither an unresolved-verify 15m snooze nor a "__none__" dismiss may be bypassed by a cookie
        // on the same network signature.
        let brand_new_non_empty_ticket = !self.unresolved_verify_snooze_active
            && cf_key != "__none__"
            && self
                .dismissed_reading_sync_cf_key
                .as_deref()
                .is_some_and(|k| k != "__none__" && k != cf_key.as_str());
        if !brand_new_non_empty_ticket
            && self.reading_sync_snoozed_until_ms > now_ms
            && self.reading_sync_snoozed_net_sig == cur_net_sig
        {
            return false;
        }
        self.reading_sync_verify_needed = true;
        true
    }

    pub fn note_timings_healthy(&mut self) {
        self.consecutive_timings_hard_challenges = 0;
        self.dismissed_reading_sync_cf_key = None;
        self.last_non_empty_timings_cf_key = None;
        self.has_unresolved_timings_challenge = false;
        self.reading_sync_verify_armed_in_flight = false;
        self.reading_sync_snoozed_until_ms = 0;
        self.reading_sync_snoozed_net_sig.clear();
        self.unresolved_verify_snooze_active = false;
        self.reading_sync_verify_needed = false;
    }

    pub fn dismiss_verify_hint(
        &mut self,
        carried_cf: Option<&str>,
        cur_net_sig: &str,
        now_ms: i64,
    ) {
        self.dismissed_reading_sync_cf_key = Some(Self::normalize_cf_key(carried_cf));
        self.reading_sync_snoozed_until_ms = now_ms.saturating_add(READING_SYNC_DISMISS_SNOOZE_MS);
        self.reading_sync_snoozed_net_sig = cur_net_sig.to_string();
        self.unresolved_verify_snooze_active = false;
        self.reading_sync_verify_needed = false;
    }

    pub fn arm_force_verify(&mut self) {
        self.consecutive_timings_hard_challenges = 0;
        self.dismissed_reading_sync_cf_key = None;
        self.reading_sync_snoozed_until_ms = 0;
        self.reading_sync_snoozed_net_sig.clear();
        self.unresolved_verify_snooze_active = false;
        self.force_refresh_clearance_on_next_manual_verify = true;
        self.reading_sync_verify_armed_in_flight = true;
        self.reading_sync_verify_needed = false;
    }

    pub fn on_verification_finished_without_pass(&mut self, cur_net_sig: &str, now_ms: i64) {
        if self.reading_sync_verify_armed_in_flight || self.has_unresolved_timings_challenge {
            self.reading_sync_verify_armed_in_flight = false;
            self.consecutive_timings_hard_challenges = 0;
            self.dismissed_reading_sync_cf_key = self
                .last_non_empty_timings_cf_key
                .clone()
                .or_else(|| Some("__none__".to_string()));
            self.reading_sync_snoozed_until_ms = self
                .reading_sync_snoozed_until_ms
                .max(now_ms.saturating_add(READING_SYNC_UNRESOLVED_VERIFY_SNOOZE_MS));
            self.reading_sync_snoozed_net_sig = cur_net_sig.to_string();
            self.unresolved_verify_snooze_active = true;
            self.reading_sync_verify_needed = false;
        }
    }

    pub fn consume_force_refresh_on_next_manual_verify(&mut self) -> bool {
        let value = self.force_refresh_clearance_on_next_manual_verify;
        self.force_refresh_clearance_on_next_manual_verify = false;
        value
    }

    pub fn reset(&mut self, clear_dismiss: bool) {
        self.consecutive_timings_hard_challenges = 0;
        self.force_refresh_clearance_on_next_manual_verify = false;
        self.has_unresolved_timings_challenge = false;
        self.reading_sync_verify_armed_in_flight = false;
        if clear_dismiss {
            self.dismissed_reading_sync_cf_key = None;
            self.last_non_empty_timings_cf_key = None;
            self.reading_sync_snoozed_until_ms = 0;
            self.reading_sync_snoozed_net_sig.clear();
            self.unresolved_verify_snooze_active = false;
        }
        self.reading_sync_verify_needed = false;
    }

    pub fn status_json(&self) -> Value {
        json!({
            "verifyNeeded": self.reading_sync_verify_needed,
            "consecutiveChallenges": self.consecutive_timings_hard_challenges,
            "forceRefreshArmed": self.force_refresh_clearance_on_next_manual_verify,
            "hasUnresolved": self.has_unresolved_timings_challenge,
            "verifyArmedInFlight": self.reading_sync_verify_armed_in_flight,
            "snoozedUntilMs": self.reading_sync_snoozed_until_ms,
            "snoozedNetSig": self.reading_sync_snoozed_net_sig,
        })
    }
}
