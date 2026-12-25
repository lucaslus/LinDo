// @contract
// Owned state:    UnifiedNetEngineState, ScopeEngines, Registry (bounded LRU handle map)
// Inputs/Events:  global_registry, consume_reading_sync_force_verify_canonical_scopes, reset_reading_sync_for_session_change
// Forbidden:      unbounded per-request handle allocation
// Log tag:        [net.engine_registry]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

use crate::unified_net_guard::*;
use super::*;
use crate::stores::*;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use crate::sync::SafeMutex as Mutex;
use std::sync::{Arc, OnceLock};

#[derive(Debug, Default)]
pub struct UnifiedNetEngineState {
    pub(super) server_rate_limit_until_ms: i64,
    pub(super) background_read_wait_until_ms: i64,
    pub(super) media_cooldown_until_ms: i64,
    pub(super) rate_limit_epoch: i64,
    pub(super) fg_challenge_429_cooldown_until_ms: i64,
    pub(super) cf_block_until_ms: i64,
    pub(super) verify_attention_needed: bool,
    pub(super) csrf_cooldown_until_ms: i64,
    pub(super) network_change_epoch: i64,
    pub(super) user_dismissed_until_ms: i64,
    pub(super) user_dismissed_net_sig: String,
    pub(super) last_user_typing_at_ms: i64,
    pub(super) ime_composing_active: bool,
    pub(super) active_composer_opened_at_ms: i64,
    pub(super) pending_interactive_verify_from_background: bool,
    pub(super) foreground_write_challenge_pending: bool,
    pub(crate) screentrack: Arc<Mutex<crate::domains::screentrack::ScreenTrackStateMachine>>,
}

impl UnifiedNetEngineState {
    pub(super) fn with_screentrack(
        screentrack: Arc<Mutex<crate::domains::screentrack::ScreenTrackStateMachine>>,
    ) -> Self {
        Self {
            screentrack,
            ..Self::default()
        }
    }

    pub fn reading_sync_status(&self) -> Value {
        let st = self.screentrack.lock().unwrap();
        json!({
            "streak": st.consecutive_timings_hard_challenges,
            "consecutiveChallenges": st.consecutive_timings_hard_challenges,
            "readingSyncVerifyNeeded": st.reading_sync_verify_needed,
            "verifyNeeded": st.reading_sync_verify_needed,
            "dismissedCfKey": st.dismissed_reading_sync_cf_key,
            "forceRefreshClearanceOnNextManualVerify": st.force_refresh_clearance_on_next_manual_verify,
            "forceRefreshArmed": st.force_refresh_clearance_on_next_manual_verify,
            "hasUnresolved": st.has_unresolved_timings_challenge,
            "hasUnresolvedTimingsChallenge": st.has_unresolved_timings_challenge,
            "verifyArmedInFlight": st.reading_sync_verify_armed_in_flight,
            "snoozedUntilMs": st.reading_sync_snoozed_until_ms,
            "snoozedNetSig": st.reading_sync_snoozed_net_sig
        })
    }

    pub fn note_timings_hard_challenge(
        &mut self,
        carried_cf: Option<&str>,
        net_sig: &str,
        now_ms: i64,
    ) -> bool {
        self.screentrack
            .lock()
            .unwrap()
            .note_timings_hard_challenge(carried_cf, net_sig, now_ms)
    }

    pub fn note_timings_healthy(&mut self) {
        self.screentrack.lock().unwrap().note_timings_healthy();
    }

    pub fn dismiss_reading_sync_verify_hint(
        &mut self,
        carried_cf: Option<&str>,
        net_sig: &str,
        now_ms: i64,
    ) {
        self.screentrack
            .lock()
            .unwrap()
            .dismiss_verify_hint(carried_cf, net_sig, now_ms);
    }

    pub fn arm_reading_sync_force_verify(&mut self) {
        self.screentrack.lock().unwrap().arm_force_verify();
    }

    pub fn on_verification_finished_without_pass(&mut self, net_sig: &str, now_ms: i64) {
        self.screentrack
            .lock()
            .unwrap()
            .on_verification_finished_without_pass(net_sig, now_ms);
    }

    pub fn consume_force_refresh_clearance_on_next_manual_verify(&mut self) -> bool {
        self.screentrack
            .lock()
            .unwrap()
            .consume_force_refresh_on_next_manual_verify()
    }

    pub fn reset_reading_sync_challenge_state(&mut self, clear_dismiss: bool) {
        self.screentrack.lock().unwrap().reset(clear_dismiss);
    }
    pub fn record_server_rate_limit(&mut self, wait_ms: Option<i64>, now_ms: i64) {
        let safe = wait_ms.unwrap_or(2_000).clamp(1_000, MAX_RETRY_AFTER_MS);
        let next = now_ms + safe;
        if next > self.server_rate_limit_until_ms {
            self.server_rate_limit_until_ms = next;
            self.rate_limit_epoch += 1;
        }
    }

    pub fn record_background_rate_limit(&mut self, wait_ms: Option<i64>, now_ms: i64) {
        let safe = wait_ms.unwrap_or(10_000).clamp(2_000, MAX_RETRY_AFTER_MS);
        let next = now_ms + safe;
        if next > self.background_read_wait_until_ms {
            self.background_read_wait_until_ms = next;
        }
    }

    pub fn get_server_rate_limit_until_ms(&mut self, now_ms: i64) -> i64 {
        if self.server_rate_limit_until_ms > 0 && now_ms >= self.server_rate_limit_until_ms {
            self.server_rate_limit_until_ms = 0;
        }
        self.server_rate_limit_until_ms
    }

    pub fn get_server_rate_limit_remaining_ms(&mut self, now_ms: i64) -> i64 {
        let until = self.get_server_rate_limit_until_ms(now_ms);
        if until > now_ms {
            until - now_ms
        } else {
            0
        }
    }

    pub fn get_background_read_wait_until_ms(&mut self, now_ms: i64) -> i64 {
        if self.background_read_wait_until_ms > 0 && now_ms >= self.background_read_wait_until_ms {
            self.background_read_wait_until_ms = 0;
        }
        self.background_read_wait_until_ms
    }

    pub fn note_cf_challenge(&mut self, now_ms: i64, duration_ms: i64) {
        let next = now_ms + duration_ms.max(5_000);
        if next > self.cf_block_until_ms {
            self.cf_block_until_ms = next;
        }
    }

    pub fn get_cf_block_until_ms(&mut self, now_ms: i64) -> i64 {
        if self.cf_block_until_ms > 0 && now_ms >= self.cf_block_until_ms {
            self.cf_block_until_ms = 0;
        }
        self.cf_block_until_ms
    }

    pub fn note_media_rate_limit(
        &mut self,
        bucket: &mut AdaptiveTokenBucketState,
        is_challenge: bool,
        retry_after: Option<&str>,
        now_ms: i64,
    ) -> i64 {
        bucket.on_true_429(now_ms);
        let default_ms = if is_challenge { 8_000 } else { 4_000 };
        let hinted = server_retry_after_ms(retry_after, None, None, now_ms)
            .map(|m| m.clamp(4_000, 60_000));
        let wait_ms = default_ms.max(hinted.unwrap_or(default_ms));
        let until = now_ms + wait_ms;
        if until > self.media_cooldown_until_ms {
            self.media_cooldown_until_ms = until;
        }
        wait_ms
    }

    pub fn note_fg_challenge_429_cross_op_cooldown(&mut self, cooldown_ms: i64, now_ms: i64) {
        let clamped = cooldown_ms.max(0);
        if clamped <= 0 {
            self.fg_challenge_429_cooldown_until_ms = 0;
            return;
        }
        let next = now_ms + clamped;
        if next > self.fg_challenge_429_cooldown_until_ms {
            self.fg_challenge_429_cooldown_until_ms = next;
        }
    }

    pub fn get_fg_challenge_429_cross_op_remaining_ms(&mut self, now_ms: i64) -> i64 {
        if self.fg_challenge_429_cooldown_until_ms > 0
            && now_ms >= self.fg_challenge_429_cooldown_until_ms
        {
            self.fg_challenge_429_cooldown_until_ms = 0;
        }
        if self.fg_challenge_429_cooldown_until_ms > now_ms {
            self.fg_challenge_429_cooldown_until_ms - now_ms
        } else {
            0
        }
    }

    pub fn record_user_dismissed_verify(&mut self, net_sig: &str, now_ms: i64) {
        self.user_dismissed_net_sig = normalize_effective_network_signature_or_default(net_sig);
        self.user_dismissed_until_ms = now_ms + SILENT_USER_DISMISS_SNOOZE_MS;
        self.verify_attention_needed = true;
    }

    pub fn is_proactive_verify_snoozed(&mut self, net_sig: &str, now_ms: i64) -> bool {
        let norm = normalize_effective_network_signature_or_default(net_sig);
        if self.user_dismissed_until_ms <= 0 {
            return false;
        }
        if now_ms >= self.user_dismissed_until_ms || norm != self.user_dismissed_net_sig {
            self.user_dismissed_until_ms = 0;
            self.user_dismissed_net_sig.clear();
            return false;
        }
        true
    }

    pub fn proactive_verify_snooze_remain_ms(&self, net_sig: &str, now_ms: i64) -> i64 {
        let norm = normalize_effective_network_signature_or_default(net_sig);
        if self.user_dismissed_until_ms <= 0
            || now_ms >= self.user_dismissed_until_ms
            || norm != self.user_dismissed_net_sig
        {
            0
        } else {
            (self.user_dismissed_until_ms - now_ms).max(0)
        }
    }

    pub fn is_user_actively_typing(&self, now_ms: i64, latest_draft_updated_at_ms: i64) -> bool {
        if self.last_user_typing_at_ms > 0
            && (now_ms - self.last_user_typing_at_ms).max(0) < SILENT_ACTIVE_TYPING_GUARD_MS
        {
            return true;
        }
        if self.ime_composing_active
            && self.last_user_typing_at_ms > 0
            && (now_ms - self.last_user_typing_at_ms).max(0) < 8_000
        {
            return true;
        }
        if self.active_composer_opened_at_ms > 0
            && latest_draft_updated_at_ms > self.active_composer_opened_at_ms + 250
            && (now_ms - latest_draft_updated_at_ms).max(0) < SILENT_ACTIVE_TYPING_GUARD_MS
        {
            return true;
        }
        false
    }
}

pub(crate) struct ScopeEngines {
    pub(super) cf_auth: Arc<Mutex<crate::net_policy::CfClearanceAuthority>>,
    pub(super) verify_coord: Arc<Mutex<VerifyCoordinatorState>>,
    pub(super) classifier: Arc<Mutex<Cf429AdaptiveClassifierState>>,
    pub(super) loop_detector: Arc<Mutex<ChallengeLoopDetectorState>>,
    pub(super) bg_tracker: Arc<Mutex<BackgroundChallengeTrackerState>>,
    pub(super) blackhole: Mutex<TimeoutBlackholeDetectorState>,
    pub(super) pacer: Mutex<SlidingWindowPacerState>,
    pub(super) ech_pacer: Mutex<EchDirectMicroPacerState>,
    pub(super) bg_pacer: Mutex<BackgroundRequestPacerState>,
    pub(super) api_bucket: Mutex<AdaptiveTokenBucketState>,
    pub(super) media_bucket: Mutex<AdaptiveTokenBucketState>,
    pub(crate) forum_unread: Mutex<ForumUnreadState>,
    pub(super) session_auth: Mutex<crate::domains::session_auth::SessionAuthStateMachine>,
    pub(super) net: Mutex<UnifiedNetEngineState>,
}

impl ScopeEngines {
    fn new(scope: &str) -> Self {
        let is_harmony = scope == "harmony";
        let canonical = is_canonical_app_scope(scope);
        let now_ms = crate::bridge::now_epoch_ms() as i64;
        Self {
            cf_auth: if canonical {
                canonical_cf_authority()
            } else {
                Arc::new(Mutex::new(crate::net_policy::CfClearanceAuthority::default()))
            },
            verify_coord: if canonical {
                canonical_verify_coordinator()
            } else {
                Arc::new(Mutex::new(VerifyCoordinatorState::default()))
            },
            classifier: if canonical {
                canonical_cf429_classifier()
            } else {
                Arc::new(Mutex::new(Cf429AdaptiveClassifierState::default()))
            },
            loop_detector: if canonical {
                canonical_challenge_loop_detector()
            } else {
                Arc::new(Mutex::new(ChallengeLoopDetectorState::new(
                    15 * 60_000,
                    10 * 60_000,
                    10 * 60_000,
                    24 * 3_600_000,
                )))
            },
            bg_tracker: if canonical && !is_harmony {
                canonical_bg_challenge_tracker()
            } else if is_harmony {
                Arc::new(Mutex::new(BackgroundChallengeTrackerState::new(
                    180_000, 25_000, false,
                )))
            } else {
                Arc::new(Mutex::new(BackgroundChallengeTrackerState::new(
                    30 * 60_000,
                    5_000,
                    false,
                )))
            },
            blackhole: Mutex::new(TimeoutBlackholeDetectorState::new(4_000, 2, 300_000)),
            pacer: Mutex::new(SlidingWindowPacerState::new(6, 3_000)),
            ech_pacer: Mutex::new(EchDirectMicroPacerState::new(3, 6_000, 280, 1_400)),
            bg_pacer: Mutex::new(BackgroundRequestPacerState::default()),
            api_bucket: Mutex::new(AdaptiveTokenBucketState::new(2.0, 0.5, 2.0, 6.0, now_ms)),
            media_bucket: Mutex::new(AdaptiveTokenBucketState::new(2.0, 0.8, 2.5, 3.0, now_ms)),
            forum_unread: Mutex::new(ForumUnreadState::default()),
            session_auth: Mutex::new(crate::domains::session_auth::SessionAuthStateMachine::default()),
            net: Mutex::new(if canonical {
                UnifiedNetEngineState::with_screentrack(canonical_screentrack())
            } else {
                UnifiedNetEngineState::default()
            }),
        }
    }
}

/// Process-wide canonical `ScreenTrackStateMachine` shared by `BridgeEngine::new_for_app`
/// and canonical `unified_net_guard` app scopes (`default`, `desktop`, `android`, `harmony`, `ios`).
/// Isolated unit tests (`BridgeEngine::new` and custom test scopes) use independent instances.
pub(crate) fn canonical_screentrack(
) -> Arc<Mutex<crate::domains::screentrack::ScreenTrackStateMachine>> {
    static CANONICAL: OnceLock<Arc<Mutex<crate::domains::screentrack::ScreenTrackStateMachine>>> =
        OnceLock::new();
    Arc::clone(CANONICAL.get_or_init(|| {
        Arc::new(Mutex::new(
            crate::domains::screentrack::ScreenTrackStateMachine::default(),
        ))
    }))
}

pub(crate) fn canonical_cf_authority() -> Arc<Mutex<crate::net_policy::CfClearanceAuthority>> {
    static CANONICAL: OnceLock<Arc<Mutex<crate::net_policy::CfClearanceAuthority>>> =
        OnceLock::new();
    Arc::clone(CANONICAL.get_or_init(|| {
        Arc::new(Mutex::new(crate::net_policy::CfClearanceAuthority::default()))
    }))
}

pub(crate) fn canonical_verify_coordinator() -> Arc<Mutex<VerifyCoordinatorState>> {
    static CANONICAL: OnceLock<Arc<Mutex<VerifyCoordinatorState>>> = OnceLock::new();
    Arc::clone(CANONICAL.get_or_init(|| Arc::new(Mutex::new(VerifyCoordinatorState::default()))))
}

pub(crate) fn canonical_cf429_classifier() -> Arc<Mutex<Cf429AdaptiveClassifierState>> {
    static CANONICAL: OnceLock<Arc<Mutex<Cf429AdaptiveClassifierState>>> = OnceLock::new();
    Arc::clone(
        CANONICAL.get_or_init(|| Arc::new(Mutex::new(Cf429AdaptiveClassifierState::default()))),
    )
}

pub(crate) fn canonical_challenge_loop_detector() -> Arc<Mutex<ChallengeLoopDetectorState>> {
    static CANONICAL: OnceLock<Arc<Mutex<ChallengeLoopDetectorState>>> = OnceLock::new();
    Arc::clone(CANONICAL.get_or_init(|| {
        Arc::new(Mutex::new(ChallengeLoopDetectorState::new(
            15 * 60_000,
            10 * 60_000,
            10 * 60_000,
            24 * 3_600_000,
        )))
    }))
}

pub(crate) fn canonical_bg_challenge_tracker() -> Arc<Mutex<BackgroundChallengeTrackerState>> {
    static CANONICAL: OnceLock<Arc<Mutex<BackgroundChallengeTrackerState>>> = OnceLock::new();
    Arc::clone(CANONICAL.get_or_init(|| {
        Arc::new(Mutex::new(BackgroundChallengeTrackerState::new(
            30 * 60_000,
            5_000,
            false,
        )))
    }))
}

pub(super) const MAX_DYNAMIC_HANDLES: usize = 256;

pub(super) struct BoundedLruHandleMap<T> {
    pub(super) entries: HashMap<u64, (u64, T)>,
    pub(super) tick: u64,
}

impl<T> BoundedLruHandleMap<T> {
    fn new() -> Self {
        Self {
            entries: HashMap::new(),
            tick: 0,
        }
    }

    pub(super) fn next_tick(&mut self) -> u64 {
        self.tick = self.tick.wrapping_add(1);
        self.tick
    }

    pub(super) fn insert(&mut self, id: u64, val: T) {
        while self.entries.len() >= MAX_DYNAMIC_HANDLES && !self.entries.contains_key(&id) {
            let Some(&lru_key) = self
                .entries
                .iter()
                .min_by_key(|(_, (last_used, _))| *last_used)
                .map(|(k, _)| k)
            else {
                break;
            };
            self.entries.remove(&lru_key);
        }
        let t = self.next_tick();
        self.entries.insert(id, (t, val));
    }

    pub(super) fn get(&mut self, id: &u64) -> Option<&T> {
        let t = self.next_tick();
        if let Some((last_used, val)) = self.entries.get_mut(id) {
            *last_used = t;
            Some(val)
        } else {
            None
        }
    }

    pub(super) fn get_mut(&mut self, id: &u64) -> Option<&mut T> {
        let t = self.next_tick();
        if let Some((last_used, val)) = self.entries.get_mut(id) {
            *last_used = t;
            Some(val)
        } else {
            None
        }
    }

    pub(super) fn remove(&mut self, id: &u64) -> Option<T> {
        self.entries.remove(id).map(|(_, val)| val)
    }
}

pub(super) fn insert_bounded<T>(map: &mut BoundedLruHandleMap<T>, id: u64, val: T) {
    map.insert(id, val);
}

pub(crate) struct Registry {
    pub(super) next_id: AtomicU64,
    pub(crate) scopes: Mutex<HashMap<String, Arc<ScopeEngines>>>,
    pub(super) buckets: Mutex<BoundedLruHandleMap<AdaptiveTokenBucketState>>,
    pub(super) pacers: Mutex<BoundedLruHandleMap<SlidingWindowPacerState>>,
    pub(super) ech_pacers: Mutex<BoundedLruHandleMap<EchDirectMicroPacerState>>,
    pub(super) bg_pacers: Mutex<BoundedLruHandleMap<BackgroundRequestPacerState>>,
    pub(super) classifiers: Mutex<BoundedLruHandleMap<Cf429AdaptiveClassifierState>>,
    pub(super) bg_trackers: Mutex<BoundedLruHandleMap<BackgroundChallengeTrackerState>>,
    pub(super) loop_detectors: Mutex<BoundedLruHandleMap<ChallengeLoopDetectorState>>,
    pub(super) blackholes: Mutex<BoundedLruHandleMap<TimeoutBlackholeDetectorState>>,
    pub(super) verify_coords: Mutex<BoundedLruHandleMap<VerifyCoordinatorState>>,
    pub(super) fake_ip_histories: Mutex<BoundedLruHandleMap<FakeIpProbeHistoryState>>,
    pub(super) net_histories: Mutex<BoundedLruHandleMap<NetworkHistoryState>>,
    pub(super) forum_unreads: Mutex<BoundedLruHandleMap<ForumUnreadState>>,
    pub(super) timing_backoffs:
        Mutex<BoundedLruHandleMap<crate::domains::screentrack::ReadingTimingBackoffDomain>>,
    pub(super) floor_store: Mutex<TopicLastViewedFloorStoreState>,
    pub(super) pinned_store: Mutex<PinnedTopicsStoreState>,
}

impl Registry {
    fn new() -> Self {
        Self {
            next_id: AtomicU64::new(100),
            scopes: Mutex::new(HashMap::new()),
            buckets: Mutex::new(BoundedLruHandleMap::new()),
            pacers: Mutex::new(BoundedLruHandleMap::new()),
            ech_pacers: Mutex::new(BoundedLruHandleMap::new()),
            bg_pacers: Mutex::new(BoundedLruHandleMap::new()),
            classifiers: Mutex::new(BoundedLruHandleMap::new()),
            bg_trackers: Mutex::new(BoundedLruHandleMap::new()),
            loop_detectors: Mutex::new(BoundedLruHandleMap::new()),
            blackholes: Mutex::new(BoundedLruHandleMap::new()),
            verify_coords: Mutex::new(BoundedLruHandleMap::new()),
            fake_ip_histories: Mutex::new(BoundedLruHandleMap::new()),
            net_histories: Mutex::new(BoundedLruHandleMap::new()),
            forum_unreads: Mutex::new(BoundedLruHandleMap::new()),
            timing_backoffs: Mutex::new(BoundedLruHandleMap::new()),
            floor_store: Mutex::new(TopicLastViewedFloorStoreState::default()),
            pinned_store: Mutex::new(PinnedTopicsStoreState::default()),
        }
    }

    pub(super) fn alloc_id(&self) -> u64 {
        self.next_id.fetch_add(1, Ordering::Relaxed)
    }

    pub(super) fn scope(&self, args: &Value) -> Arc<ScopeEngines> {
        const MAX_SCOPES: usize = 32;
        let name = args
            .get("scope")
            .and_then(Value::as_str)
            .unwrap_or("default")
            .trim();
        let mut map = self.scopes.lock().unwrap();
        if let Some(existing) = map.get(name) {
            return Arc::clone(existing);
        }
        if map.len() >= MAX_SCOPES {
            let evict_key = map
                .keys()
                .find(|k| !matches!(k.as_str(), "default" | "desktop" | "android" | "harmony" | "ios"))
                .cloned();
            if let Some(k) = evict_key {
                map.remove(&k);
            }
        }
        let created = Arc::new(ScopeEngines::new(name));
        map.insert(name.to_string(), Arc::clone(&created));
        created
    }
}

pub(crate) fn registry() -> &'static Registry {
    static REG: OnceLock<Registry> = OnceLock::new();
    REG.get_or_init(Registry::new)
}

pub(super) fn is_canonical_app_scope(name: &str) -> bool {
    matches!(name, "default" | "desktop" | "android" | "harmony" | "ios")
}

/// Drains `force_refresh_clearance_on_next_manual_verify` from the single canonical
/// `ScreenTrackStateMachine` shared across app scopes and `BridgeEngine`.
pub fn consume_reading_sync_force_verify_canonical_scopes() -> bool {
    canonical_screentrack()
        .lock()
        .unwrap()
        .consume_force_refresh_on_next_manual_verify()
}

/// Resets `screentrack` challenge state + timing backoff across canonical app scopes
/// (or a single custom test scope when specified).
pub fn reset_reading_sync_for_session_change(scope_hint: Option<&str>, clear_dismiss: bool) {
    if let Some(name) = scope_hint
        .map(str::trim)
        .filter(|s| !s.is_empty() && !is_canonical_app_scope(s))
    {
        if let Some(scope) = registry().scopes.lock().unwrap().get(name).cloned() {
            let st_arc = Arc::clone(&scope.net.lock().unwrap().screentrack);
            let mut st = st_arc.lock().unwrap();
            st.reset(clear_dismiss);
            st.timing_backoff.reset();
        }
        return;
    }
    let st_arc = canonical_screentrack();
    let mut st = st_arc.lock().unwrap();
    st.reset(clear_dismiss);
    st.timing_backoff.reset();
}

pub(super) fn arg_str<'a>(args: &'a Value, key: &str) -> Option<&'a str> {
    args.get(key).and_then(Value::as_str)
}

pub(super) fn arg_i64(args: &Value, key: &str, default: i64) -> i64 {
    args.get(key).and_then(Value::as_i64).unwrap_or(default)
}

pub(super) fn arg_i32(args: &Value, key: &str, default: i32) -> i32 {
    arg_i64(args, key, default as i64).clamp(i32::MIN as i64, i32::MAX as i64) as i32
}

pub(super) fn arg_f64(args: &Value, key: &str, default: f64) -> f64 {
    args.get(key).and_then(Value::as_f64).unwrap_or(default)
}

pub(super) fn arg_bool(args: &Value, key: &str, default: bool) -> bool {
    args.get(key).and_then(Value::as_bool).unwrap_or(default)
}

pub(super) fn arg_handle(args: &Value) -> Option<u64> {
    args.get("handle")
        .and_then(Value::as_u64)
        .filter(|&h| h > 0)
}

pub(super) fn arg_str_vec(args: &Value, key: &str) -> Vec<String> {
    args.get(key)
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(Value::as_str)
                .map(str::to_string)
                .collect()
        })
        .unwrap_or_default()
}

pub(super) fn now_arg(args: &Value) -> i64 {
    args.get("nowMs")
        .and_then(Value::as_i64)
        .unwrap_or_else(|| crate::bridge::now_epoch_ms() as i64)
}

// ============================================================================
// Sync Command Dispatcher (invoked by ffi::call_sync_str)
// ============================================================================

