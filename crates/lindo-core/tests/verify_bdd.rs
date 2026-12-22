use lindo_core::domains::verify_routing::{
    is_challenge_route_url, is_status_aware_cf_challenge, BlockedPathReprobeDecision,
    InPlaceClearanceDecision, VerifyMainFrameAction, VerifySessionStateMachine,
    CF_MITIGATED_CHALLENGE_PREFIX,
};
use lindo_core::unified_net_guard::dispatch_sync_command;
use serde_json::json;

#[test]
fn bdd_post_turnstile_challenge_404_settles_clearance_in_place_without_secondary_root_navigation() {
    // Given: user opened `/challenge` for verification with an old challenged `cf_old`
    let mut sm = VerifySessionStateMachine::new(
        "https://linux.do/challenge",
        false,
        true,
        Some("cf_old".to_string()),
    );

    // When: Cloudflare serves a 403 challenge interstitial first
    assert_eq!(
        sm.step_main_frame_status(Some(403), true, true, false, true),
        VerifyMainFrameAction::ContinuePolling
    );
    assert!(sm.saw_challenge);

    // And When: Turnstile passes and `/challenge` hits Discourse origin 404 while 404 subresources are still loading
    let action = sm.step_main_frame_status(Some(404), false, true, true, true);

    // Then: state machine welds mask shut & settles clearance in-place — NEVER redirects to `https://linux.do/`
    assert_eq!(action, VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace);
    assert_eq!(sm.target_url, "https://linux.do/challenge");
    assert!(!sm.fallback_to_root_attempted);

    // And When: native CookieStore first still holds only `cf_old`, then flushes `cf_fresh_minted` at 180ms
    assert_eq!(
        sm.evaluate_in_place_clearance_poll(
            &["cf_old".to_string()],
            |cf| cf == "cf_old",
            None,
            80,
            1_800,
        ),
        InPlaceClearanceDecision::KeepPollingCookieStore
    );
    assert_eq!(
        sm.evaluate_in_place_clearance_poll(
            &["cf_old".to_string(), "cf_fresh_minted".to_string()],
            |cf| cf == "cf_old",
            None,
            180,
            1_800,
        ),
        InPlaceClearanceDecision::VerifiedFreshClearance("cf_fresh_minted".to_string())
    );

    // Cross-language FFI guard op returns the exact same behavioral decision for Android/Harmony/iOS adapters
    let ffi_res = dispatch_sync_command(
        "ug_verify_session_step_main_frame",
        &json!({
            "targetUrl": "https://linux.do/challenge",
            "needsUser": false,
            "challengeRouteAttempted": true,
            "sawChallenge": true,
            "mainFrameStatus": 404,
            "mainFrameChallenge": false,
            "observedMainFrameChallenge": true,
            "origin404": true,
            "loading": true
        }),
    )
    .expect("ug_verify_session_step_main_frame must exist");
    assert_eq!(ffi_res["action"], "HoldMaskAndSettleClearanceInPlace");
    assert_eq!(ffi_res["targetUrl"], "https://linux.do/challenge");
}

#[test]
fn bdd_deleted_topic_subpath_redirects_once_to_root_while_challenge_route_never_does() {
    // Given: verification opened a deleted/private topic URL `/t/3304843`
    let mut topic_sm = VerifySessionStateMachine::new(
        "https://linux.do/t/3304843",
        false,
        false,
        None,
    );
    assert!(!is_challenge_route_url(&topic_sm.target_url));

    // When: Turnstile passes and Discourse origin returns non-challenge 404 (or 410)
    let act = topic_sm.step_main_frame_status(Some(404), false, true, false, true);

    // Then: redirects once to `https://linux.do/`, and never loops if root itself errors
    assert_eq!(act, VerifyMainFrameAction::RedirectDeletedSubpathToRoot);
    assert_eq!(topic_sm.target_url, "https://linux.do/");
    assert!(topic_sm.fallback_to_root_attempted);
    assert_eq!(
        topic_sm.step_main_frame_status(Some(404), false, true, false, false),
        VerifyMainFrameAction::ContinuePolling
    );
}

#[test]
fn bdd_status_aware_challenge_classifier_never_poisons_200_markdown_quoting_turnstile() {
    let markdown_quoting_turnstile = r#"
        Here is how Cloudflare Turnstile works:
        <script src="https://challenges.cloudflare.com/turnstile/v0/api.js"></script>
        <div class="cf-turnstile" data-sitekey="0x4AAA"></div>
    "#;

    // Given: a 200 OK topic/raw response quoting Turnstile HTML without `cf-mitigated: challenge`
    assert!(!is_status_aware_cf_challenge(200, markdown_quoting_turnstile, ""));
    assert_eq!(
        dispatch_sync_command(
            "ug_looks_like_cf_challenge_response",
            &json!({ "status": 200, "rawBody": markdown_quoting_turnstile })
        ),
        Some(json!(false))
    );

    // When: the same HTML arrives on HTTP 403/429/503 or carries `cf-mitigated: challenge` / synthetic prefix
    for status in [403, 429, 503] {
        assert!(is_status_aware_cf_challenge(status, markdown_quoting_turnstile, ""));
    }
    assert!(is_status_aware_cf_challenge(
        200,
        "{\"errors\":[\"blocked\"]}",
        "challenge"
    ));
    assert!(is_status_aware_cf_challenge(
        200,
        &format!("{CF_MITIGATED_CHALLENGE_PREFIX}paused"),
        ""
    ));
}

#[test]
fn bdd_blocked_path_reprobe_and_manual_close_salvage_prevent_verify_loops() {
    // Given: `/session/csrf.json` passed on unchallenged HTML, but the originally blocked API still hits 403 challenge
    assert_eq!(
        VerifySessionStateMachine::decide_challenged_path_reprobe(403, true, false),
        BlockedPathReprobeDecision::EscalateToChallengeRoute
    );
    // When: `/challenge` was already attempted or the blocked API returns 429 rate-rule limit
    assert_eq!(
        VerifySessionStateMachine::decide_challenged_path_reprobe(403, true, true),
        BlockedPathReprobeDecision::PathScopedRateLimit
    );
    assert_eq!(
        VerifySessionStateMachine::decide_challenged_path_reprobe(429, true, false),
        BlockedPathReprobeDecision::PathScopedRateLimit
    );

    // Given: user manually closed the verification modal right after Turnstile rotated `cf_old` -> `cf_new`
    assert_eq!(
        dispatch_sync_command(
            "ug_verify_session_should_salvage_close",
            &json!({
                "outcomeWasClosed": true,
                "originRecoveredReady": true,
                "preVerifyCf": "cf_old",
                "postVerifyCf": "cf_new",
                "postCfChallenged": false
            })
        ),
        Some(json!(true))
    );
    // Stale or challenged clearance must never be salvaged
    assert_eq!(
        dispatch_sync_command(
            "ug_verify_session_should_salvage_close",
            &json!({
                "outcomeWasClosed": true,
                "originRecoveredReady": true,
                "preVerifyCf": "cf_same",
                "postVerifyCf": "cf_same",
                "postCfChallenged": false
            })
        ),
        Some(json!(false))
    );
}

#[test]
fn bdd_challenge_route_settled_non_forum_dom_stays_bounded_and_falls_back_once() {
    // Given: verification hit `/challenge`, saw a challenge, and the settled DOM is not a forum page
    let mut sm = VerifySessionStateMachine::new(
        "https://linux.do/challenge",
        false,
        true,
        Some("cf_old".to_string()),
    );
    assert_eq!(
        sm.step_main_frame_status(Some(403), true, true, false, true),
        VerifyMainFrameAction::ContinuePolling
    );

    // When: settled non-forum DOM ticks arrive (e.g. a silent /challenge 404 where status wasn't delivered)
    for _ in 0..2 {
        assert_eq!(
            sm.step_settled_non_forum_dom(None, false, false, true, false, false, false),
            VerifyMainFrameAction::ContinuePolling
        );
    }
    // Then: on the 3rd settled tick it enters in-place clearance settle rather than hanging forever
    assert_eq!(
        sm.step_settled_non_forum_dom(None, false, false, true, false, false, false),
        VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace
    );
}

#[test]
fn bdd_null_operation_cf429_and_harmony_loop_isolation_and_malformed_ffi_json() {
    let scope = "bdd_verify_cf429_scope";
    dispatch_sync_command("ug_net_reset_for_testing", &json!({ "scope": scope, "nowMs": 1_000 }));

    // Given: an anonymous foreground 429 (`operation: null`) with `recordLoopDetector: false` (HarmonyOS)
    let hit = dispatch_sync_command(
        "ug_net_fg_handle_challenge_429",
        &json!({
            "scope": scope,
            "status": 429,
            "rawBody": "<html><title>Just a moment...</title></html>",
            "retryAfterHeader": "",
            "rateLimitResetHeader": "",
            "nowMs": 10_000,
            "operation": null,
            "manualRetry": false,
            "requireChallengeHtml": false,
            "recordLoopDetector": false
        }),
    )
    .unwrap();
    assert_eq!(hit["kind"], "short_cooldown");
    assert_eq!(hit["cooldownMs"], 30_000);

    // Then: null operation never locks out confirm() with a literal "null" target, and loop detector stays clean
    let st = dispatch_sync_command("ug_cf429_status", &json!({ "scope": scope, "nowMs": 11_000 })).unwrap();
    assert_eq!(st["hasPendingRead"], false);
    assert_eq!(
        dispatch_sync_command(
            "ug_cf429_confirm",
            &json!({ "scope": scope, "target": "GET /latest.json", "nowMs": 45_000, "manualRetry": false })
        ),
        Some(json!(true))
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_loop_should_rotate_sticky_ip",
            &json!({ "scope": scope, "echActive": true, "verifying": false, "nowMs": 12_000 })
        ),
        Some(json!(false))
    );

    // And When: malformed non-empty JSON is passed across the C-ABI sync dispatcher
    let raw = lindo_core::ffi::call_sync_str("ug_cf429_status", "{not-valid-json");
    let parsed: serde_json::Value = serde_json::from_str(&raw).expect("FFI error envelope must be valid JSON");
    assert_eq!(parsed["ok"], false);
}

#[test]
fn bdd_challenge_route_non_challenge_403_404_410_without_saw_challenge_falls_back_once_to_root() {
    // P1-A (Windows/Linux WebView): `mainFrameStatus=404`, `origin404=false`, `saw_challenge=false`
    // must NOT spin for 300s — it redirects once to `https://linux.do/`.
    let mut sm404 = VerifySessionStateMachine::new("https://linux.do/challenge", false, false, None);
    assert_eq!(
        sm404.step_main_frame_status(Some(404), false, false, false, false),
        VerifyMainFrameAction::RedirectDeletedSubpathToRoot
    );
    assert_eq!(sm404.target_url, "https://linux.do/");
    // Second error on root never loops infinitely
    assert_eq!(
        sm404.step_main_frame_status(Some(404), false, false, false, false),
        VerifyMainFrameAction::ContinuePolling
    );

    // Non-challenge 410 on `/challenge` without `saw_challenge` redirects once immediately
    let mut sm410 = VerifySessionStateMachine::new("https://linux.do/challenge", false, false, None);
    assert_eq!(
        sm410.step_main_frame_status(Some(410), false, false, false, true),
        VerifyMainFrameAction::RedirectDeletedSubpathToRoot
    );

    // Non-challenge 403 on `/challenge` without `saw_challenge` waits while loading, then redirects once
    let mut sm403 = VerifySessionStateMachine::new("https://linux.do/challenge", false, false, None);
    assert_eq!(
        sm403.step_main_frame_status(Some(403), false, false, false, true),
        VerifyMainFrameAction::ContinuePolling
    );
    assert_eq!(
        sm403.step_main_frame_status(Some(403), false, false, false, false),
        VerifyMainFrameAction::RedirectDeletedSubpathToRoot
    );

    // Contrast: once a real challenge WAS seen (`saw_challenge=true`), `/challenge` 404 STILL settles
    // in place without jumping to root even when `origin404=false` (Windows/Linux status-driven 404).
    let mut sm_post_cf =
        VerifySessionStateMachine::new("https://linux.do/challenge", false, false, Some("cf_old".into()));
    assert_eq!(
        sm_post_cf.step_main_frame_status(Some(403), true, true, false, true),
        VerifyMainFrameAction::ContinuePolling
    );
    assert_eq!(
        sm_post_cf.step_main_frame_status(Some(404), false, true, false, false),
        VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace
    );
}

#[test]
fn bdd_clearance_authority_preserves_age_past_11h_and_bounds_four_challenged_tickets() {
    use lindo_core::net_policy::{CfClearanceAuthority, CF_NATURAL_ROTATION_AGE_MS};
    use lindo_core::unified_net_guard::UnifiedCfClearanceAuthority;

    // Given: incumbent clearance issued at t0 reaches past the 11h natural rotation window
    // When: select_winner sees only the same incumbent (no newer ticket yet)
    // Then: updated_at_ms / updated_at_epoch_ms MUST NOT reset to `now`, keeping rotation window open
    let t0 = 1_700_000_000_000u64;
    let t12h = t0 + CF_NATURAL_ROTATION_AGE_MS + 3_600_000;
    let mut desktop_auth = CfClearanceAuthority::default();
    desktop_auth.confirm_healthy("cf_incumbent", t0);
    assert_eq!(
        desktop_auth.select_winner(&[("cf_incumbent".to_string(), false)], false, t12h),
        Some("cf_incumbent".to_string())
    );
    assert_eq!(desktop_auth.updated_at_ms, t0);
    // And once a genuinely newer `.linux.do` ticket arrives, it rotates seamlessly
    assert_eq!(
        desktop_auth.select_winner(
            &[
                ("cf_incumbent".to_string(), false),
                ("cf_rotated".to_string(), false),
            ],
            false,
            t12h + 1_000
        ),
        Some("cf_rotated".to_string())
    );
    assert_eq!(desktop_auth.updated_at_ms, t12h + 1_000);

    let mut unified_auth = UnifiedCfClearanceAuthority::default();
    unified_auth.confirm_healthy("cf_incumbent", t0 as i64);
    assert_eq!(
        unified_auth.select_winner(&["cf_incumbent".to_string()], false, t12h as i64),
        Some("cf_incumbent".to_string())
    );
    assert_eq!(unified_auth.updated_at_epoch_ms, t0 as i64);

    // Given: desktop CfClearanceAuthority marks 4 distinct challenged tickets sequentially
    // Then: none of the earlier 3 resurrect when a subsequent ticket is also challenged,
    //       and the 5th evicts only the oldest (bounded 4-slot deque)
    let mut ring = CfClearanceAuthority::default();
    ring.note_challenged(Some("cf_1"));
    ring.note_challenged(Some("cf_2"));
    ring.note_challenged(Some("cf_3"));
    ring.note_challenged(Some("cf_4"));
    assert!(ring.is_challenged("cf_1"));
    assert!(ring.is_challenged("cf_2"));
    assert!(ring.is_challenged("cf_3"));
    assert!(ring.is_challenged("cf_4"));
    ring.note_challenged(Some("cf_5"));
    assert!(!ring.is_challenged("cf_1"));
    assert!(ring.is_challenged("cf_2"));
    assert!(ring.is_challenged("cf_5"));
}

#[test]
fn bdd_ffi_invoke_rejects_zero_call_id_and_malformed_args_without_invoking_callback() {
    use std::ffi::{c_char, c_void, CString};
    use std::sync::atomic::{AtomicUsize, Ordering};

    static CALLBACK_HITS: AtomicUsize = AtomicUsize::new(0);
    extern "C" fn counting_cb(
        _user_ctx: *mut c_void,
        _call_id: u64,
        _event_or_error: *const c_char,
        _payload_json: *const c_char,
    ) {
        CALLBACK_HITS.fetch_add(1, Ordering::SeqCst);
    }

    let tmp_dir = std::env::temp_dir().join(format!("lindo-bdd-ffi-{}", std::process::id()));
    let _ = std::fs::create_dir_all(&tmp_dir);
    let dir_c = CString::new(tmp_dir.to_string_lossy().as_ref()).unwrap();
    let ver_c = CString::new("1.1.77-test").unwrap();
    assert_eq!(
        lindo_core::ffi::lindo_core_start(
            dir_c.as_ptr(),
            ver_c.as_ptr(),
            std::ptr::null_mut(),
            Some(counting_cb),
            None,
        ),
        0
    );

    CALLBACK_HITS.store(0, Ordering::SeqCst);
    let cmd_c = CString::new("get_diag_runtime_snapshot").unwrap();
    let ok_args = CString::new("{}").unwrap();
    let bad_args = CString::new("{not-valid-json").unwrap();
    let invalid_utf8: [c_char; 3] = [0xffu8 as c_char, 0xfeu8 as c_char, 0];

    // call_id == 0 -> -4, never invokes callback
    assert_eq!(
        lindo_core::ffi::lindo_core_invoke(0, cmd_c.as_ptr(), ok_args.as_ptr()),
        -4
    );
    // NULL cmd -> -2, never invokes callback
    assert_eq!(
        lindo_core::ffi::lindo_core_invoke(1, std::ptr::null(), ok_args.as_ptr()),
        -2
    );
    // Malformed args JSON -> -3, NEVER invokes callback synchronously
    assert_eq!(
        lindo_core::ffi::lindo_core_invoke(2, cmd_c.as_ptr(), bad_args.as_ptr()),
        -3
    );
    // Invalid UTF-8 args -> -3, NEVER treated as empty JSON `{}`
    assert_eq!(
        lindo_core::ffi::lindo_core_invoke(3, cmd_c.as_ptr(), invalid_utf8.as_ptr()),
        -3
    );
    assert_eq!(CALLBACK_HITS.load(Ordering::SeqCst), 0);
    let _ = std::fs::remove_dir_all(&tmp_dir);
}

#[test]
fn bdd_stale_origin404_never_swallows_second_round_challenge_and_missing_handles_fail_safe() {
    // Given: verification already saw a challenge on `/challenge` and a stale native `origin404=true` flag lingers
    // When: a second-round 403/503 response arrives (even without `cf-mitigated` header so main_frame_challenge=false)
    // Then: state machine MUST NOT return `HoldMaskAndSettleClearanceInPlace`
    let mut sm = VerifySessionStateMachine::new("https://linux.do/challenge", false, false, Some("cf_old".into()));
    assert_eq!(
        sm.step_main_frame_status(Some(403), true, true, false, true),
        VerifyMainFrameAction::ContinuePolling
    );
    assert_eq!(
        sm.step_main_frame_status(Some(403), false, true, true, false),
        VerifyMainFrameAction::ContinuePolling
    );
    assert_eq!(
        sm.step_main_frame_status(Some(503), false, true, true, false),
        VerifyMainFrameAction::ContinuePolling
    );
    // Contrast: when status is absent (DOM-only WebView2) or explicitly 404, origin404 still settles in place
    assert_eq!(
        sm.step_main_frame_status(None, false, true, true, false),
        VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace
    );
    assert_eq!(
        sm.step_main_frame_status(Some(404), false, true, true, false),
        VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace
    );

    // Unknown or LRU-evicted handle in `ug_settle_evaluate` MUST return `done: true` (never infinite loop)
    let evicted_settle = dispatch_sync_command(
        "ug_settle_evaluate",
        &json!({ "handle": 999_999, "observedClearances": [], "nowMs": 1_000 }),
    )
    .unwrap();
    assert_eq!(evicted_settle["done"], true);
    assert!(evicted_settle["settledClearance"].is_null());

    // Unknown or closed handle in `ug_rejection_on_challenged` MUST return a valid JSON object (never Null crash)
    let evicted_rej = dispatch_sync_command(
        "ug_rejection_on_challenged",
        &json!({ "handle": 999_999, "observedClearanceTag": "cf#abc", "inAutoResetCooldown": false }),
    )
    .unwrap();
    assert_eq!(evicted_rej["action"], "none");
    assert_eq!(evicted_rej["rejectedFreshTicket"], false);

    // Round 6: DOM bypass `step_settled_non_forum_dom` MUST also reject 403/429/503 even if
    // `saw_challenge && dom_origin404` or 3 settled ticks occur without `is_challenge` detected.
    let mut sm_dom = VerifySessionStateMachine::new("https://linux.do/challenge", false, false, Some("cf_old".into()));
    sm_dom.step_main_frame_status(Some(403), true, true, false, true);
    for status in [Some(403u16), Some(429), Some(503)] {
        assert_eq!(
            sm_dom.step_settled_non_forum_dom(status, false, false, true, false, false, true),
            VerifyMainFrameAction::ContinuePolling
        );
        for _ in 0..3 {
            assert_eq!(
                sm_dom.step_settled_non_forum_dom(status, false, false, true, false, false, false),
                VerifyMainFrameAction::ContinuePolling
            );
        }
    }

    // Round 6: `select_winner_preserving_challenged(..., clear_challenged_on_win = false)` keeps
    // challenged blacklist intact until `commit_verified_clearance` is called after ticket validation.
    let mut auth = lindo_core::net_policy::CfClearanceAuthority::default();
    auth.note_challenged(Some("cf_bad"));
    let picked = auth.select_winner_preserving_challenged(
        &[("cf_bad".to_string(), false), ("cf_fresh".to_string(), true)],
        true,
        1_700_000_000_000,
        Some("cf_fresh"),
        false,
    );
    assert_eq!(picked.as_deref(), Some("cf_fresh"));
    assert!(
        auth.is_challenged("cf_bad"),
        "challenged blacklist must remain intact before commit_verified_clearance"
    );
    auth.commit_verified_clearance("cf_fresh", 1_700_000_000_000);
    assert!(!auth.is_challenged("cf_bad"));
}
