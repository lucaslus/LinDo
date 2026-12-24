// Bridge root module: core runtime structs, constructor, and submodule re-exports for bridge/*.
// @contract
// Owned state:    BridgeEngine, BridgeRuntime (single canonical core runtime)
// Inputs/Events:  BridgeEngine::new, bind_core_host, re-exported submodule items
// Forbidden:      adding new domain policy directly in mod.rs (place new logic in bridge/<domain>.rs)
// Log tag:        [bridge.core]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib bridge::tests

use crate::legacy::{
    apply_logout_state, apply_switch_saved_account_state, clear_pending_rsa, lindo_home_dir,
    load_pending_rsa, normalize_pinned_topics, save_pending_rsa, save_state,
    snapshot_active_account_state, PendingRsaDiskRecord, PersistedState, SavedAccountEntry,
    UserProfile,
};
use crate::net_policy::{
    compute_bridge_timeouts, is_logout_exempt_from_session_recovery, is_transient_retryable_status,
    transient_backoff_ms, AdaptiveTokenBucket, AttemptBudget, BackgroundChallengeTracker,
    BridgeTimeoutSpec, CallDeadline, Cf429AdaptiveClassifier, CfClearanceAuthority,
    BackgroundRequestPacer, ChallengeLoopDetector, EchDirectMicroPacer, PriorityGate,
    RequestPriority, SlidingWindowPacer,
    VerificationTimeline, VerifyCoordinator, VerifyPresentation, VERIFY_TYPING_QUIET_GUARD_MS,
};
use crate::forum_recovery::{ForumReadTarget, ReadResult};
use crate::host::{global_core_host, register_global_core_host, spawn_async, CoreHostHandle};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{HashMap, VecDeque};
#[cfg(any(target_os = "macos", target_os = "ios"))]
use std::ffi::{CStr, CString};
#[cfg(any(target_os = "macos", target_os = "ios"))]
use std::os::raw::c_char;
#[cfg(any(target_os = "macos", target_os = "ios"))]
use std::sync::atomic::AtomicI64;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use crate::sync::SafeMutex as StdMutex;
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
#[cfg(any(target_os = "macos", target_os = "ios"))]
use tokio::sync::oneshot;
use tokio::sync::{Mutex, Notify, OnceCell, RwLock, Semaphore};


mod cookie_jar;
mod diagnostics;
mod js_transport;
mod media_clipboard;
mod qr_login;
mod route_recycle;
mod session;
mod site_transport;
mod verify_window;
#[cfg(test)]
mod tests;

pub use self::diagnostics::{DiagRuntimeSnapshot, SiteHttpDiag, NATIVE_DIAG_RING_TEST_LOCK, clear_native_diag_ring, emit_diag, lock_native_diag_ring_for_test, record_native_diag_ring, redact_native_diag_fragment, snapshot_native_diag_ring, try_record_native_diag_ring};
pub(crate) use self::js_transport::{build_http_bridge_script, build_http_bridge_script_with_req_key, DESKTOP_VERIFY_PAGE_PROBE_JS, NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS};
pub use self::js_transport::now_epoch_ms;
pub use self::media_clipboard::{ClipboardMediaItem, ClipboardMediaResult, ForumMediaPayload};
pub use self::qr_login::{encode_qr_login_uri, is_qr_login_uri, parse_qr_login_uri, percent_encode_component, PendingRsaGrant, QrLoginGrantDto, QrLoginPayload, QR_LOGIN_APPLICATION_NAME, QR_LOGIN_CURRENT_VERSION, QR_LOGIN_DEFAULT_TTL_MS};
pub use self::route_recycle::{set_main_window_active, ChallengeLoopHintPayload, LOOP_HINT_ENV_DIRECT, LOOP_HINT_ENV_FAKE_IP, LOOP_HINT_ENV_SYSTEM_PROXY, LOOP_HINT_ENV_TUN};
#[cfg(any(windows, test))]
pub use self::route_recycle::{windows_navigation_notice, NO_NAVIGATION_ERROR};
pub(crate) use self::route_recycle::{notify_system_dns_changed, should_defer_passive_poll_for_lazy_or_evicted_bridge};
pub use self::session::{ExpectedSession, HostSessionAuthSync};
pub use self::site_transport::{enable_high_refresh, native_call, SiteHttpResponse};
#[cfg(test)]
pub(crate) use self::site_transport::TEST_NATIVE_CALL_HOOK;
pub use self::verify_window::{AttachmentSessionSnapshot, UiActivityEventPayload, WebViewAttachmentFetchResult};
pub(crate) use self::verify_window::{is_reprobeable_challenge_url, resolve_proactive_cf_presentation, should_allow_proactive_prewarm};

use self::js_transport::*;
use self::media_clipboard::*;
use self::route_recycle::*;
use self::session::*;
use self::site_transport::*;
use self::verify_window::*;

pub(super) const CF_CHALLENGE_PREFIX: &str = "<!--lindo-cf-challenge-->";
pub(super) const FORUM_CONNECTION_PENDING: &str = "论坛连接尚未恢复";

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClearLocalCachesResult {
    pub freed_bytes: u64,
    pub cleared_entries: usize,
}


pub struct BridgeEngine {
    pub state: StdMutex<PersistedState>,
    started_at: Instant,
    bootstrap_lock: Mutex<()>,
    bootstrap_flights: BootstrapFlights,
    bootstrap_route_generation: AtomicU64,
    session_recovery: Mutex<Option<SessionRecoveryResult>>,
    cookie_lock: Mutex<()>,
    startup_clearance: OnceCell<()>,
    verify_lock: Mutex<()>,
    pub(crate) account_lock: RwLock<()>,
    nav_lock: RwLock<()>,
    priority_gate: PriorityGate,
    total_media_sem: Semaphore,
    avatar_sem: Semaphore,
    emoji_sem: Semaphore,
    media_sem: Semaphore,
    sliding_pacer: StdMutex<SlidingWindowPacer>,
    ech_micro_pacer: StdMutex<EchDirectMicroPacer>,
    bg_pacer: StdMutex<BackgroundRequestPacer>,
    api_pacer: StdMutex<AdaptiveTokenBucket>,
    media_pacer: StdMutex<AdaptiveTokenBucket>,
    active_fg_requests: AtomicUsize,
    active_bridge_ops: AtomicUsize,
    last_active_bridge_use_ms: AtomicU64,
    session_generation: AtomicU64,
    nav_nonce_seq: AtomicU64,
    warmup_spawned: AtomicBool,
    #[doc(hidden)]
    pub inner: StdMutex<BridgeRuntime>,
    verify_coord: Arc<StdMutex<VerifyCoordinator>>,
    cf_authority: Arc<StdMutex<CfClearanceAuthority>>,
    cf_429_classifier: StdMutex<Cf429AdaptiveClassifier>,
    bg_challenge_tracker: StdMutex<BackgroundChallengeTracker>,
    challenge_loop_detector: StdMutex<ChallengeLoopDetector>,
    last_loop_hint_visible: AtomicBool,
    media_cache: StdMutex<MediaCacheState>,
    media_inflight: StdMutex<HashMap<String, Arc<tokio::sync::watch::Sender<Option<Result<ForumMediaPayload, String>>>>>>,
    pub(crate) draft_seq_watermarks: StdMutex<HashMap<(u64, String, String), i64>>,
    verify_event_notify: Notify,
    site_window_force_direct_reload: AtomicU64,
}


#[doc(hidden)]
pub struct BridgeRuntime {
    fetch_recovery: FetchRecovery,
    timing_backoff_clock: crate::net_policy::MonotonicMsClock,
    last_user_window: Option<ReplySessionSnapshot>,
    initialized: bool,
    origin_ready: bool,
    bridge_evicted_idle: bool,
    bootstrap_challenged: bool,
    // Last time the parked hidden WebView was re-probed while `bootstrap_challenged` was set
    // (also stamped when the challenge is declared), so bursts of requests share one probe.
    bootstrap_recheck_at: Option<Instant>,
    pending_interactive_challenge: bool,
    ui_composer_open: bool,
    ui_ime_composing: bool,
    ui_last_typing_at_ms: u64,
    ui_document_visible: bool,
    bridge_ua: String,
    last_seeded_token: String,
    // Generation-scoped fallback `_t` preserved when an existing browser cookie differs from persisted state
    // (e.g. switching between regular/preview/christmas builds on macOS), tested once before ever expiring.
    fallback_t_token: Option<(u64, String)>,
    last_challenge_url: Option<String>,
    last_cookie_sync: Option<Instant>,
    last_near_expiry_refresh_at: Option<Instant>,
    last_login_at: Option<Instant>,
    browser_login_proof: Option<([u8; 32], Instant)>,
    last_expiry_check: Option<([u8; 32], Instant)>,
    rate_limit_until: Option<Instant>,
    background_read_wait_until: Option<Instant>,
    last_passive_poll: Option<Instant>,
    upload_wait_until: Option<Instant>,
    rate_limit_epoch: u64,
    fg_challenge_until: Option<Instant>,
    fg_challenge_operation: Option<u64>,
    early_retry_until: Option<Instant>,
    uncertain_session: Option<([u8; 32], Instant)>,
    bg_challenge_until: Option<Instant>,
    post_verify_bg_quiet_until: Option<Instant>,
    media_cooldown_until: Option<Instant>,
    challenge_429_streak: u32,
    screentrack: Arc<StdMutex<crate::domains::screentrack::ScreenTrackStateMachine>>,
    session_auth: crate::domains::session_auth::SessionAuthStateMachine,
    cf_attention_notified: bool,
    pub verifying: bool,
    login_window_open: bool,
    has_browser_rt_cookie: bool,
    pending_verified_csrf: Option<(String, String)>,
    pub pending_rsa: Option<PendingRsaGrant>,
    consumed_nonces: Vec<String>,
    foreground_paused_at_ms: Option<u64>,
    last_route_rebuild_at_ms: u64,
    last_built_route_signature: String,
    last_observed_watch_signature: String,
    last_observed_native_path_signature: String,
    recycle_in_flight: bool,
    route_reset_count: u64,
    host_user_api_key: Option<(String, String)>,
    defer_browser_t_sweep: bool,
    pending_qr_deeplink: Option<Value>,
    pending_qr_deeplink_error: Option<String>,
}


impl BridgeRuntime {
    // Only optional refreshes share this interval. Autocomplete, explicit
    // reads and writes (including chat receipts) keep their usual priority.
    pub(super) fn is_passive_poll(background: bool, method: &str, url: &str) -> bool {
        background
            && url.starts_with("https://linux.do/")
            && crate::net::challenge_classify::is_passive_background_poll_url(method, url)
    }

    pub(super) fn refresh_on_route_change(&mut self, now: Instant) -> bool {
        if self.verifying || self.login_window_open { return false; }
        if !self.initialized || self.bridge_evicted_idle || self.request_backoff_for(now, None).is_some() {
            // The next eligible call can bootstrap. A route notification does not
            // grant permission to issue /about while a server wait is active.
            self.origin_ready = false;
            self.bootstrap_challenged = false;
            return false;
        }
        true
    }

    pub(super) fn passive_poll_wait(&self, now: Instant) -> Duration {
        self.last_passive_poll.map_or(Duration::ZERO, |last| {
            (last + Duration::from_millis(500)).saturating_duration_since(now)
        })
    }

    pub(super) fn record_wait(&mut self, now: Instant, ms: u64, background: bool, upload: bool) {
        let wait = Duration::from_millis(ms);
        let slot = if background { &mut self.background_read_wait_until }
            else if upload { &mut self.upload_wait_until }
            else { return self.extend_rate_limit(now, wait); };
        let until = now + wait;
        *slot = Some(slot.map_or(until, |old| old.max(until)));
    }

    pub(super) fn note_probe_fault(&mut self, evidence: &Value, now: Instant) -> bool {
        let fault = &evidence["fault"];
        let status = fault["status"].as_u64().unwrap_or_default();
        let challenge = fault["challenge"].as_str().is_some_and(|v| v.eq_ignore_ascii_case("challenge"))
            || fault["htmlChallenge"] == true;
        if status != 429 && !challenge { return false; }
        let wait = server_wait_hint(fault, (now_epoch_ms() / 1000) as i64);
        if let Some((ms, _)) = wait { self.record_wait(now, ms, true, false); }
        if challenge {
            self.pause_background(now + Duration::from_secs(30));
        } else if wait.is_none() {
            self.record_wait(now, 30_000, true, false);
        }
        true
    }

    pub(super) fn pause_background(&mut self, until: Instant) {
        self.bg_challenge_until = Some(self.bg_challenge_until.map_or(until, |old| old.max(until)));
    }

    pub(super) fn writes_paused(&self, key: Option<[u8; 32]>, now: Instant) -> bool {
        self.uncertain_session.is_some_and(|(owner, until)| key == Some(owner) && now < until)
    }

    // Called exactly once per logical request. A second click in the same
    // challenge window cannot acquire a second early dispatch.
    pub(super) fn claim_retry(&mut self, now: Instant, operation: Option<u64>, requested: bool) -> bool {
        if !requested || self.rate_limit_response(now).is_some() { return false; }
        if self.fg_challenge_until.is_none_or(|until| now >= until) { return true; }
        if operation.is_none() || operation != self.fg_challenge_operation ||
            self.early_retry_until == self.fg_challenge_until { return false; }
        self.early_retry_until = self.fg_challenge_until;
        true
    }

    pub(super) fn begin_expiry_check(&mut self, key: [u8; 32], now: Instant) -> bool {
        if self.verifying || self.last_expiry_check.is_some_and(|(previous, at)| {
            previous == key && now.saturating_duration_since(at) < Duration::from_secs(25)
        }) {
            return false;
        }
        self.last_expiry_check = Some((key, now));
        true
    }

    // A queued poll can outlive the request that started a background-only pause.
    // Keep this separate from the origin-wide server deadline and retry ownership.
    pub(super) fn background_backoff(&self, now: Instant) -> Option<SiteHttpResponse> {
        if self.bg_challenge_until.is_some_and(|until| now < until) {
            return Some(SiteHttpResponse {
                status: 403,
                body: format!("{CF_CHALLENGE_PREFIX}cooldown"),
                is_challenge: true,
                is_unauthenticated: false,
                rate_limited_ms: None,
                diag: Some(SiteHttpDiag { local_cooldown: true, ..Default::default() }),
            });
        }
        let wait = self.background_read_wait_until?.checked_duration_since(now)?;
        (!wait.is_zero()).then(|| SiteHttpResponse::cooldown(wait.as_millis().max(1) as u64))
    }

    pub(super) fn passive_poll_post_verify_backoff(&self, now: Instant) -> Option<SiteHttpResponse> {
        let wait = self.post_verify_bg_quiet_until?.checked_duration_since(now)?;
        (!wait.is_zero()).then(|| SiteHttpResponse::cooldown(wait.as_millis().max(1) as u64))
    }

    pub(super) fn upload_backoff(&self, now: Instant) -> Option<SiteHttpResponse> {
        self.request_backoff_for(now, None).or_else(|| {
            let wait = self.upload_wait_until?.checked_duration_since(now)?;
            (!wait.is_zero()).then(|| SiteHttpResponse::cooldown(wait.as_millis().max(1) as u64))
        })
    }

    pub(super) fn request_backoff_for(&self, now: Instant, operation: Option<u64>) -> Option<SiteHttpResponse> {
        self.request_backoff_for_dispatch(now, operation, false)
    }

    pub(super) fn request_backoff_for_dispatch(
        &self, now: Instant, operation: Option<u64>, explicit_retry: bool,
    ) -> Option<SiteHttpResponse> {
        self.rate_limit_response(now).or_else(|| {
            // A deliberate retry can test the original read, without waking background work.
            if explicit_retry && operation.is_some() && operation == self.fg_challenge_operation {
                return None;
            }
            let remaining = self.fg_challenge_until?.checked_duration_since(now)?;
            if remaining.is_zero() { return None; }
            // A global pause blocks every request. Only the original read owns the verify action.
            Some(if operation.is_some() && operation == self.fg_challenge_operation {
                SiteHttpResponse::challenge_backoff()
            } else {
                SiteHttpResponse::cooldown(remaining.as_millis().max(1) as u64)
            })
        })
    }

    pub(super) fn rate_limit_response(&self, now: Instant) -> Option<SiteHttpResponse> {
        let remaining = self.rate_limit_until?.checked_duration_since(now)?;
        if remaining.is_zero() { return None; }
        Some(SiteHttpResponse::cooldown(remaining.as_millis().max(1) as u64))
    }

    pub(super) fn extend_rate_limit(&mut self, now: Instant, duration: Duration) {
        let until = now + duration;
        self.rate_limit_epoch = self.rate_limit_epoch.wrapping_add(1);
        self.rate_limit_until = Some(self.rate_limit_until.map_or(until, |old| old.max(until)));
    }

    pub(super) fn clear_rate_limit_if_epoch(&mut self, dispatched_epoch: u64) {
        if self.rate_limit_epoch == dispatched_epoch && self.rate_limit_until.is_some() {
            self.rate_limit_epoch = self.rate_limit_epoch.wrapping_add(1);
            self.rate_limit_until = None;
        }
    }
}


impl BridgeEngine {
    pub fn new(initial: PersistedState) -> Arc<Self> {
        Self::new_with_shared(
            initial,
            Arc::new(StdMutex::new(
                crate::domains::screentrack::ScreenTrackStateMachine::default(),
            )),
            crate::net_policy::MonotonicMsClock::default(),
            Arc::new(StdMutex::new(VerifyCoordinator::default())),
            Arc::new(StdMutex::new(CfClearanceAuthority::default())),
            Cf429AdaptiveClassifier::default(),
            BackgroundChallengeTracker::default(),
            ChallengeLoopDetector::default(),
        )
    }

    /// Production constructor sharing the canonical process-wide domain engines
    /// (`ScreenTrackStateMachine`, `CfClearanceAuthority`, `VerifyCoordinatorState`,
    /// `Cf429AdaptiveClassifierState`, `BackgroundChallengeTrackerState`, `ChallengeLoopDetectorState`)
    /// with canonical `unified_net_guard` app scopes so Desktop, Android, HarmonyOS, and iOS
    /// never split-brain or double-account state across layers.
    pub fn new_for_app(initial: PersistedState) -> Arc<Self> {
        use crate::net::engine_registry as reg;
        Self::new_with_shared(
            initial,
            reg::canonical_screentrack(),
            crate::net_policy::MonotonicMsClock::anchored_to_epoch(),
            Arc::new(StdMutex::new(VerifyCoordinator::from_shared(
                reg::canonical_verify_coordinator(),
            ))),
            reg::canonical_cf_authority(),
            Cf429AdaptiveClassifier::from_shared(reg::canonical_cf429_classifier()),
            BackgroundChallengeTracker::from_shared(reg::canonical_bg_challenge_tracker()),
            ChallengeLoopDetector::from_shared(reg::canonical_challenge_loop_detector()),
        )
    }

    fn new_with_shared(
        mut initial: PersistedState,
        screentrack: Arc<StdMutex<crate::domains::screentrack::ScreenTrackStateMachine>>,
        timing_backoff_clock: crate::net_policy::MonotonicMsClock,
        verify_coord: Arc<StdMutex<VerifyCoordinator>>,
        cf_authority: Arc<StdMutex<CfClearanceAuthority>>,
        cf_429_classifier: Cf429AdaptiveClassifier,
        bg_challenge_tracker: BackgroundChallengeTracker,
        challenge_loop_detector: ChallengeLoopDetector,
    ) -> Arc<Self> {
        initial.retain_account_cookies();

        let saved_ua = initial.last_bridge_ua.clone();
        Arc::new(Self {
            state: StdMutex::new(initial),
            started_at: Instant::now(),
            bootstrap_lock: Mutex::new(()),
            bootstrap_flights: BootstrapFlights::default(),
            bootstrap_route_generation: AtomicU64::new(0),
            session_recovery: Mutex::new(None),
            cookie_lock: Mutex::new(()),
            startup_clearance: OnceCell::new(),
            verify_lock: Mutex::new(()),
            account_lock: RwLock::new(()),
            nav_lock: RwLock::new(()),
            priority_gate: PriorityGate::new(3, 1),
            // Conservative 3-lane media concurrency (max 3 total in-flight) + AIMD media pacer so same-origin `/uploads/` never 429 JSON APIs
            total_media_sem: Semaphore::new(3),
            avatar_sem: Semaphore::new(1),
            emoji_sem: Semaphore::new(2),
            media_sem: Semaphore::new(2),
            sliding_pacer: StdMutex::new(SlidingWindowPacer::new(6, Duration::from_secs(3))),
            ech_micro_pacer: StdMutex::new(EchDirectMicroPacer::default()),
            bg_pacer: StdMutex::new(BackgroundRequestPacer::default()),
            api_pacer: StdMutex::new(AdaptiveTokenBucket::new(6.0, 2.0, 0.8, 2.0)),
            media_pacer: StdMutex::new(AdaptiveTokenBucket::new(3.0, 2.0, 0.8, 2.5)),
            active_fg_requests: AtomicUsize::new(0),
            active_bridge_ops: AtomicUsize::new(0),
            last_active_bridge_use_ms: AtomicU64::new(now_epoch_ms()),
            session_generation: AtomicU64::new(1),
            nav_nonce_seq: AtomicU64::new(1),
            warmup_spawned: AtomicBool::new(false),
            inner: StdMutex::new(BridgeRuntime {
                last_user_window: None,
                initialized: false,
                origin_ready: false,
                bridge_evicted_idle: false,
                bootstrap_challenged: false,
                bootstrap_recheck_at: None,
                pending_interactive_challenge: false,
                ui_composer_open: false,
                ui_ime_composing: false,
                ui_last_typing_at_ms: 0,
                ui_document_visible: true,
                bridge_ua: saved_ua,
                last_seeded_token: "__unseeded__".to_string(),
                fallback_t_token: None,
                last_challenge_url: None,
                last_cookie_sync: None,
                last_near_expiry_refresh_at: None,
                last_login_at: None,
                browser_login_proof: None,
                last_expiry_check: None,
                fetch_recovery: FetchRecovery::default(),
                timing_backoff_clock,
                rate_limit_until: None,
                background_read_wait_until: None,
                last_passive_poll: None,
                upload_wait_until: None,
                rate_limit_epoch: 0,
                fg_challenge_until: None,
                fg_challenge_operation: None,
                early_retry_until: None,
                uncertain_session: None,
                bg_challenge_until: None,
                post_verify_bg_quiet_until: None,
                media_cooldown_until: None,
                challenge_429_streak: 0,
                screentrack,
                session_auth: crate::domains::session_auth::SessionAuthStateMachine::default(),
                cf_attention_notified: false,
                verifying: false,
                login_window_open: false,
                has_browser_rt_cookie: false,
                pending_verified_csrf: None,
                pending_rsa: None,
                consumed_nonces: Vec::new(),
                foreground_paused_at_ms: None,
                last_route_rebuild_at_ms: 0,
                last_built_route_signature: String::new(),
                last_observed_watch_signature: String::new(),
                last_observed_native_path_signature: String::new(),
                recycle_in_flight: false,
                route_reset_count: 0,
                host_user_api_key: None,
                defer_browser_t_sweep: false,
                pending_qr_deeplink: None,
                pending_qr_deeplink_error: None,
            }),
            verify_coord,
            cf_authority,
            cf_429_classifier: StdMutex::new(cf_429_classifier),
            bg_challenge_tracker: StdMutex::new(bg_challenge_tracker),
            challenge_loop_detector: StdMutex::new(challenge_loop_detector),
            last_loop_hint_visible: AtomicBool::new(false),
            media_cache: StdMutex::new(MediaCacheState::default()),
            media_inflight: StdMutex::new(HashMap::new()),
            draft_seq_watermarks: StdMutex::new(HashMap::new()),
            verify_event_notify: Notify::new(),
            site_window_force_direct_reload: AtomicU64::new(0),
        })
    }


    pub fn bind_core_host(host: CoreHostHandle) {
        let _ = register_global_core_host(host);
        #[cfg(any(target_os = "macos", target_os = "ios"))]
        unsafe {
            lindo_bridge_set_event_callback(on_native_bridge_reply);
        }
    }

    pub(crate) fn monotonic_ms(&self) -> i64 {
        self.started_at
            .elapsed()
            .as_millis()
            .min(i64::MAX as u128) as i64
    }

    pub fn next_dock_badge_epoch() -> u64 {
        DOCK_BADGE_EPOCH
            .fetch_add(1, Ordering::SeqCst)
            .wrapping_add(1)
    }

    pub async fn set_dock_badge(&self, count: i32) {
        let epoch = Self::next_dock_badge_epoch();
        Self::apply_dock_badge_with_epoch(count, epoch).await;
    }

    pub async fn set_dock_badge_with_epoch(&self, count: i32, epoch: u64) {
        Self::apply_dock_badge_with_epoch(count, epoch).await;
    }

    pub(super) async fn apply_dock_badge_with_epoch(count: i32, epoch: u64) {
        let _guard = DOCK_BADGE_LOCK.lock().await;
        if DOCK_BADGE_EPOCH.load(Ordering::SeqCst) != epoch {
            return;
        }
        let label = if count <= 0 {
            String::new()
        } else if count > 99 {
            "99+".to_string()
        } else {
            count.to_string()
        };
        let _ = native_call("setDockBadge", json!({ "label": label }), 5).await;
    }

}
