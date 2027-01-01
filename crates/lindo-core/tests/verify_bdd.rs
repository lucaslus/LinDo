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
    assert!(VerifySessionStateMachine::should_salvage_closed_clearance(
        true,
        true,
        Some("cf_old"),
        Some("cf_new"),
        false,
    ));
    // Stale or challenged clearance must never be salvaged
    assert!(!VerifySessionStateMachine::should_salvage_closed_clearance(
        true,
        true,
        Some("cf_same"),
        Some("cf_same"),
        false,
    ));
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
    assert_eq!(unified_auth.updated_at_epoch_ms(), t0 as i64);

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

    // Given: `commit_verified_clearance` commits a fresh ticket after `/challenge` 404 settle
    // Then: unrelated poisoned `cf_stale` stays blacklisted, only `cf_brand_new` is healthy,
    //       and `is_freshly_rotated_within` recognizes it for 30s
    let mut committed = CfClearanceAuthority::default();
    committed.note_challenged(Some("cf_stale"));
    committed.commit_verified_clearance("cf_brand_new", t12h);
    assert!(committed.is_challenged("cf_stale"));
    assert!(!committed.is_challenged("cf_brand_new"));
    assert_eq!(committed.incumbent.as_deref(), Some("cf_brand_new"));
    assert_eq!(committed.updated_at_ms, t12h);
    assert!(committed.is_freshly_rotated_within("cf_brand_new", 30_000, t12h + 15_000));
    assert!(!committed.is_freshly_rotated_within("cf_brand_new", 30_000, t12h + 35_000));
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
    assert!(
        auth.is_challenged("cf_bad"),
        "unrelated poisoned ticket must stay blacklisted after committing a different winner"
    );
    assert!(!auth.is_challenged("cf_fresh"));

    // Round 8: `www.linux.do` attachment URLs canonicalize to `linux.do` and recognize verification origin;
    // empty topic lists never paginate infinitely even when `more_topics_url` is present.
    let validated = lindo_core::validate_site_attachment_url(
        "https://www.linux.do/uploads/short-url/abc123.zip",
    )
    .expect("www.linux.do attachment URL must canonicalize cleanly");
    assert_eq!(validated.host_str(), Some("linux.do"));
    assert!(lindo_core::platform_bridge::is_verification_origin(
        &url::Url::parse("https://www.linux.do/uploads/short-url/abc123.zip").unwrap()
    ));
    let empty_with_more = json!({
        "topic_list": { "more_topics_url": "/latest?page=1", "topics": [] }
    });
    assert!(!lindo_core::discourse::feed::has_next_topic_list_page(
        &empty_with_more,
        0
    ));
    assert!(lindo_core::discourse::feed::has_next_topic_list_page(
        &empty_with_more,
        1
    ));

    // Round 10/11 (M1, M5, B8): `rehabilitate_verified_without_rotation` MUST unblacklist ONLY the
    // verified ticket (preserving unrelated poisoned tickets), keep its own issue timestamp when
    // known, and bump `verify_pass_epoch` so in-flight uploads cannot re-poison it.
    let mut desktop_cf = lindo_core::net_policy::CfClearanceAuthority::default();
    let t_orig = 1_700_000_000_000u64;
    let t_verify = t_orig + 3_600_000;
    desktop_cf.confirm_healthy("cf_reused", t_orig);
    desktop_cf.note_challenged(Some("cf_other_poisoned"));
    desktop_cf.note_challenged(Some("cf_reused"));
    assert!(desktop_cf.is_challenged("cf_reused"));
    assert!(desktop_cf.is_challenged("cf_other_poisoned"));
    let epoch_before = desktop_cf.verify_pass_epoch;
    desktop_cf.rehabilitate_verified_without_rotation("cf_reused", t_verify);
    assert!(!desktop_cf.is_challenged("cf_reused"));
    assert!(desktop_cf.is_challenged("cf_other_poisoned"));
    assert_eq!(desktop_cf.incumbent.as_deref(), Some("cf_reused"));
    assert_eq!(desktop_cf.updated_at_ms, t_orig);
    assert_eq!(desktop_cf.verify_pass_epoch, epoch_before + 1);
    assert!(desktop_cf.is_freshly_rotated_within("cf_reused", 30_000, t_verify + 5_000));

    let mut unified_cf = lindo_core::unified_net_guard::UnifiedCfClearanceAuthority::default();
    unified_cf.note_challenged(Some("cf_reused"), &[], false);
    assert!(unified_cf.is_challenged("cf_reused"));
    unified_cf.note_verify_rotated("cf_reused", t_verify as i64, Some(t_orig as i64));
    assert!(!unified_cf.is_challenged("cf_reused"));
    assert!(!unified_cf.is_hard_challenged("cf_reused"));
    assert_eq!(unified_cf.incumbent(), Some("cf_reused"));
    assert_eq!(unified_cf.updated_at_epoch_ms(), t_orig as i64);
    assert!(unified_cf.is_freshly_rotated_within("cf_reused", 30_000, (t_verify + 5_000) as i64));
    // Round 12 (M1): subsequent `select_winner(verified = true)` on the unchanged incumbent
    // MUST preserve `t_orig` instead of stomping it to `t_verify + 5_000`.
    let won = unified_cf.select_winner(&["cf_reused".to_string()], true, (t_verify + 5_000) as i64);
    assert_eq!(won.as_deref(), Some("cf_reused"));
    assert_eq!(unified_cf.updated_at_epoch_ms(), t_orig as i64);

    // Round 13 (M1): `select_winner(verified = true)` on a NON-incumbent ticket MUST keep
    // unrelated poisoned tickets blacklisted AND restore known historical issue timestamps.
    let mut non_inc_cf = lindo_core::unified_net_guard::UnifiedCfClearanceAuthority::default();
    non_inc_cf.confirm_healthy("evicted_good", t_orig as i64);
    non_inc_cf.note_challenged(Some("poison_other"), &[], false);
    non_inc_cf.note_challenged(Some("evicted_good"), &[], true);
    assert!(non_inc_cf.incumbent().is_none());
    assert!(non_inc_cf.is_challenged("poison_other"));
    assert!(non_inc_cf.is_challenged("evicted_good"));
    // (a) Non-incumbent fresh rotation via `select_winner(verified = true)` must NOT wipe `poison_other`.
    let rotated = non_inc_cf.select_winner(
        &["poison_other".to_string(), "cf_new_rotated".to_string()],
        true,
        t_verify as i64,
    );
    assert_eq!(rotated.as_deref(), Some("cf_new_rotated"));
    assert!(non_inc_cf.is_challenged("poison_other"));
    assert_eq!(non_inc_cf.updated_at_epoch_ms(), t_verify as i64);
    // (b) `note_verify_rotated` with no explicit `issue_updated_at_ms` on previously-evicted
    // `evicted_good` unblacklists ONLY `evicted_good`, keeps `poison_other` blacklisted, and restores `t_orig`.
    non_inc_cf.note_verify_rotated("evicted_good", (t_verify + 1_000) as i64, None);
    assert!(non_inc_cf.is_challenged("poison_other"));
    assert!(!non_inc_cf.is_challenged("evicted_good"));
    assert_eq!(non_inc_cf.updated_at_epoch_ms(), t_orig as i64);
    // (c) Soft-429 rehabilitate requires an explicit confirmed ticket (empty value refuses to wipe queue)
    // and restores `t_orig` across subsequent `select_winner(verified = true)`.
    let mut soft_cf = lindo_core::unified_net_guard::UnifiedCfClearanceAuthority::default();
    soft_cf.confirm_healthy("evicted_soft", t_orig as i64);
    soft_cf.note_challenged(Some("evicted_soft"), &[], true);
    assert!(soft_cf.incumbent().is_none());
    assert!(!soft_cf.rehabilitate_soft_429_if_confirmed(None, t_verify as i64));
    assert!(soft_cf.is_challenged("evicted_soft"));
    assert!(soft_cf.rehabilitate_soft_429_if_confirmed(Some("evicted_soft"), t_verify as i64));
    assert_eq!(soft_cf.incumbent(), Some("evicted_soft"));
    assert_eq!(soft_cf.updated_at_epoch_ms(), t_orig as i64);
    let restored = soft_cf.select_winner(&["evicted_soft".to_string()], true, t_verify as i64);
    assert_eq!(restored.as_deref(), Some("evicted_soft"));
    assert_eq!(soft_cf.updated_at_epoch_ms(), t_orig as i64);
}

#[test]
fn bdd_canonical_verify_and_timeout_contracts_unify_desktop_and_mobile() {
    use lindo_core::net_policy::{VerifyCoordinator, VerifyJoin, VerifyPresentation};
    use std::time::{Duration, Instant};

    // Given: Desktop 5-level VerifyCoordinator backed by canonical VerifyCoordinatorState
    let mut desktop = VerifyCoordinator::default();
    let t0 = Instant::now();
    // User dismiss snoozes automatic verify on same network signature, clears on network change
    assert_eq!(desktop.record_user_dismiss("wifi:a", t0), 180_000);
    assert!(matches!(
        desktop.join_or_start_with_context(VerifyPresentation::Blocking, t0 + Duration::from_secs(5), false, false, "wifi:a"),
        VerifyJoin::BlockedByCooldown { ineffective: false, .. }
    ));
    let VerifyJoin::Leader { round, .. } = desktop.join_or_start_with_context(
        VerifyPresentation::Blocking,
        t0 + Duration::from_secs(6),
        false,
        false,
        "wifi:b",
    ) else {
        panic!("Network signature change must lift user-dismiss snooze");
    };
    assert_eq!(round, 1);
    let outcome = desktop.finish_flight(round, true, false, VerifyPresentation::Blocking, t0 + Duration::from_secs(7));
    assert!(outcome.passed);

    // When: write challenge is unresolved, GET 200 healthy response must NOT clear ineffective breaker
    desktop.note_write_challenge();
    assert!(desktop.record_ineffective_clearance(round, t0 + Duration::from_secs(8)) > 0);
    desktop.note_healthy_response(false, false);
    assert!(desktop.has_unresolved_write_challenge());
    assert!(desktop.snapshot(t0 + Duration::from_secs(9)).cooldown_is_ineffective);
    desktop.note_healthy_response(true, false);
    assert!(!desktop.has_unresolved_write_challenge());
    assert_eq!(desktop.snapshot(t0 + Duration::from_secs(10)).cooldown_remain_ms, 0);

    // Canonical timeout matrix invariants across all lanes via FFI projection
    for (is_read, is_bg) in [(true, true), (false, true), (true, false), (false, false)] {
        let spec = dispatch_sync_command(
            "ug_bridge_compute_timeouts",
            &json!({ "isRead": is_read, "isBackground": is_bg }),
        )
        .unwrap();
        let js_cap = spec["jsHardCapMs"].as_u64().unwrap();
        let native_ms = spec["nativeTimeoutMs"].as_u64().unwrap();
        let fetch_ms = spec["fetchTimeoutMs"].as_u64().unwrap();
        let csrf_ms = spec["csrfTimeoutMs"].as_u64().unwrap();
        let csrf_h = spec["csrfHeaderTimeoutMs"].as_u64().unwrap();
        let csrf_b = spec["csrfBodyTimeoutMs"].as_u64().unwrap();
        let header_ms = spec["headerTimeoutMs"].as_u64().unwrap();
        let body_ms = spec["bodyTimeoutMs"].as_u64().unwrap();
        assert!(js_cap >= fetch_ms + csrf_ms, "jsHardCapMs invariant failed for ({is_read},{is_bg})");
        assert!(
            js_cap >= csrf_h + csrf_b + header_ms + body_ms,
            "mobile stage sum ({}) must not exceed jsHardCapMs ({js_cap}) for ({is_read},{is_bg})",
            csrf_h + csrf_b + header_ms + body_ms
        );
        assert!(native_ms >= js_cap + 5_000, "nativeTimeoutMs invariant failed for ({is_read},{is_bg})");
    }
}

#[test]
fn bdd_clock_skew_never_triggers_false_recent_pass_or_hour_long_cooldown_lockout() {
    use lindo_core::net::challenge_classify::Cf429AdaptiveClassifierState;
    use lindo_core::net::verify_coordinator::{VerifyCoordinatorState, VerifyJoinDecision};

    // Given: a verification round passed at wall-clock t0 (e.g., recorded by FFI)
    let mut coord = VerifyCoordinatorState::default();
    let t0 = 1_800_000_000_000i64;
    let VerifyJoinDecision::Leader { round, .. } =
        coord.join_or_start_profile(2, false, false, t0, false, true, "", false)
    else {
        panic!("expected leader");
    };
    assert!(coord.finish_flight_profile(round, true, false, t0 + 1_000, false).passed);

    // When: another caller joins with a 1-hour backward clock skew (`now_ms < last_passed_at_ms`)
    // Then: negative delta MUST NOT falsely coalesce into `RecentPass`; it must start a fresh leader round
    let skewed_past = t0 - 3_600_000;
    assert!(matches!(
        coord.join_or_start_profile(2, false, false, skewed_past, false, true, "", false),
        VerifyJoinDecision::Leader { round: 2, .. }
    ));
    assert!(coord.recent_pass_round_for_reply(skewed_past).is_none());

    // Given: a 60s ineffective-clearance circuit breaker armed after round 2 passes at t0 + 1_500
    assert!(coord.finish_flight_profile(2, true, false, t0 + 1_500, false).passed);
    let _ = coord.record_ineffective_clearance(2, t0 + 2_000);
    // When: clock steps backward by 1 hour
    // Then: remaining cooldown is self-healed/clamped to <= 60s, never 1h + 60s
    let blocked = coord.join_or_start_profile(2, false, false, skewed_past, false, true, "", false);
    assert!(matches!(
        blocked,
        VerifyJoinDecision::BlockedByCooldown { remain_ms, ineffective: true } if remain_ms <= 60_000
    ));

    // Same self-healing bound holds for Cf429AdaptiveClassifierState backoff remaining
    let mut cls = Cf429AdaptiveClassifierState::default();
    let _ = cls.challenge_backoff(t0, Some("feed"), false);
    assert!(cls.backoff_remaining_ms(skewed_past) <= 60_000);
}

#[test]
fn bdd_background_or_non_clearing_healthy_2xx_preserves_verify_attention_and_cf_block() {
    let scope = "bdd_bg_2xx_preserve";
    let t0 = 1_800_000_100_000i64;
    let _ = dispatch_sync_command("ug_net_reset_for_testing", &json!({ "scope": scope })).unwrap();

    // Given: foreground challenge armed `cfBlockUntilMs`, `fgChallenge429CooldownRemainingMs`,
    // and `verifyAttentionNeeded = true`
    let _ = dispatch_sync_command(
        "ug_net_note_cf_challenge",
        &json!({ "scope": scope, "nowMs": t0, "durationMs": 90_000 }),
    )
    .unwrap();
    let _ = dispatch_sync_command(
        "ug_net_note_fg_429_cross_op",
        &json!({ "scope": scope, "nowMs": t0, "cooldownMs": 15_000 }),
    )
    .unwrap();
    let _ = dispatch_sync_command(
        "ug_net_set_verify_attention",
        &json!({ "scope": scope, "needed": true }),
    )
    .unwrap();

    // When: a background `/message-bus/` or `/topics/timings` 200 OK arrives (`allowClearChallengeGates = false`)
    let bg_res = dispatch_sync_command(
        "ug_net_on_healthy_2xx",
        &json!({
            "scope": scope,
            "confirmedReadKey": null,
            "wasManualRetry": false,
            "dispatchedRateLimitEpoch": -1,
            "nowMs": t0 + 1_000,
            "allowClearChallengeGates": false
        }),
    )
    .unwrap();
    assert_eq!(bg_res["confirmedChallenge"], json!(false));

    // Then: `verifyAttentionNeeded`, `cfBlockUntilMs`, and `fgChallenge429CrossOpRemainingMs` MUST stay intact
    let status = dispatch_sync_command(
        "ug_net_query_status",
        &json!({ "scope": scope, "nowMs": t0 + 1_000 }),
    )
    .unwrap();
    assert_eq!(status["verifyAttentionNeeded"], json!(true));
    assert!(status["cfBlockUntilMs"].as_i64().unwrap_or(0) > t0 + 1_000);
    assert!(status["fgChallenge429CrossOpRemainingMs"].as_i64().unwrap_or(0) > 0);

    // When: a genuine foreground healthy JSON 200 arrives (`allowClearChallengeGates = true`)
    let fg_res = dispatch_sync_command(
        "ug_net_on_healthy_2xx",
        &json!({
            "scope": scope,
            "confirmedReadKey": null,
            "wasManualRetry": false,
            "dispatchedRateLimitEpoch": -1,
            "nowMs": t0 + 2_000,
            "allowClearChallengeGates": true
        }),
    )
    .unwrap();
    assert_eq!(fg_res["confirmedChallenge"], json!(true));
    let cleared = dispatch_sync_command(
        "ug_net_query_status",
        &json!({ "scope": scope, "nowMs": t0 + 2_000 }),
    )
    .unwrap();
    assert_eq!(cleared["verifyAttentionNeeded"], json!(false));
    assert_eq!(cleared["cfBlockUntilMs"], json!(0));
    assert_eq!(cleared["fgChallenge429CrossOpRemainingMs"], json!(0));
}

#[test]
fn bdd_challenge_route_loop_breaks_out_when_fresh_clearance_is_minted_and_skips_failed_or_stale_tickets() {
    use lindo_core::domains::verify_routing::{
        decide_rescue_banner_with_tried_modes, LiveChallengeClearanceDecision, RescueBannerDecision,
        RescueReason,
    };
    use std::collections::HashSet;

    // Given: user clicked reading-sync verify -> `/challenge` with distinct persisted (`cf_pre`),
    // pre-existing jar (`cf_jar_only`), and challenged-authority (`cf_poisoned_only`) tickets so
    // each exclusion guard is tested independently without masking.
    let mut sm = VerifySessionStateMachine::new(
        "https://linux.do/challenge",
        false,
        true,
        Some("cf_pre".to_string()),
    );
    let initial_jar: HashSet<String> = ["cf_jar_only".to_string()].into_iter().collect();
    let mut failed_probes: HashSet<String> = HashSet::new();

    // Before seeing a challenge, live cookie polling must stay idle
    assert_eq!(
        sm.evaluate_live_challenge_clearance(
            &["cf_minted_1".to_string()],
            &initial_jar,
            &failed_probes,
            |_| false,
        ),
        LiveChallengeClearanceDecision::ContinueWaiting
    );

    // When: `/challenge` serves 403 challenge (`saw_challenge = true`), each of `cf_pre`,
    // `cf_jar_only`, and `cf_poisoned_only` MUST independently be rejected.
    assert_eq!(
        sm.step_main_frame_status(Some(403), true, true, false, true),
        VerifyMainFrameAction::ContinuePolling
    );
    assert_eq!(
        sm.evaluate_live_challenge_clearance(
            &[
                "cf_pre".to_string(),
                "cf_jar_only".to_string(),
                "cf_poisoned_only".to_string(),
            ],
            &initial_jar,
            &failed_probes,
            |cf| cf == "cf_poisoned_only",
        ),
        LiveChallengeClearanceDecision::ContinueWaiting
    );

    // When: Cloudflare mints brand-new `cf_minted_1` while `/challenge` is still looping 403 ("Stuck looping?")
    assert_eq!(
        sm.evaluate_live_challenge_clearance(
            &["cf_jar_only".to_string(), "cf_minted_1".to_string()],
            &initial_jar,
            &failed_probes,
            |cf| cf == "cf_poisoned_only",
        ),
        LiveChallengeClearanceDecision::ProbeFreshClearance("cf_minted_1".to_string())
    );

    // If probing `/session/csrf.json` with `cf_minted_1` still hit a challenge, do NOT re-probe it
    failed_probes.insert("cf_minted_1".to_string());
    assert_eq!(
        sm.evaluate_live_challenge_clearance(
            &["cf_minted_1".to_string()],
            &initial_jar,
            &failed_probes,
            |_| false,
        ),
        LiveChallengeClearanceDecision::ContinueWaiting
    );
    // Until Cloudflare rotates a newer `cf_minted_2`
    assert_eq!(
        sm.evaluate_live_challenge_clearance(
            &["cf_minted_1".to_string(), "cf_minted_2".to_string()],
            &initial_jar,
            &failed_probes,
            |_| false,
        ),
        LiveChallengeClearanceDecision::ProbeFreshClearance("cf_minted_2".to_string())
    );

    // Anti-ping-pong rescue arbiter (forward): started in `ech_force_direct`, switched to `smart_auto` ->
    // MUST NOT ping-pong back to `ech_force_direct`!
    let tried = vec!["ech_force_direct".to_string(), "smart_auto".to_string()];
    assert_eq!(
        decide_rescue_banner_with_tried_modes(
            RescueReason::ChallengeLoop,
            true,
            false,
            "smart_auto",
            false,
            true,
            &tried,
        ),
        RescueBannerDecision::Emit {
            reason: RescueReason::ChallengeLoop,
            can_force_direct: false,
            recommended_mode: Some("system_default"),
            show_native_button: true,
            vpn_yielded: false,
        }
    );
    // Anti-ping-pong rescue arbiter (reverse): started in `smart_auto`, switched to `ech_force_direct`
    // while VPN/proxy is active -> MUST NOT ping-pong back to `smart_auto`, degrades to `system_default`.
    let tried_rev = vec!["smart_auto".to_string(), "ech_force_direct".to_string()];
    assert_eq!(
        decide_rescue_banner_with_tried_modes(
            RescueReason::WidgetBlocked,
            true,
            true,
            "ech_force_direct",
            false,
            true,
            &tried_rev,
        ),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: false,
            recommended_mode: Some("system_default"),
            show_native_button: true,
            vpn_yielded: false,
        }
    );
    // No-op switch guard (`cand != current_norm`): even when `tried_modes` is empty, already in
    // `smart_auto` with `vpn_yielded=true` MUST NOT recommend `smart_auto` again.
    assert_eq!(
        decide_rescue_banner_with_tried_modes(
            RescueReason::WidgetBlocked,
            true,
            false,
            "smart_auto",
            true,
            true,
            &[],
        ),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: false,
            recommended_mode: Some("system_default"),
            show_native_button: true,
            vpn_yielded: true,
        }
    );
    // Once all 3 modes have been tried in this verify window, suppress ping-pong banner when NOT vpn_yielded
    let all_tried = vec![
        "ech_force_direct".to_string(),
        "smart_auto".to_string(),
        "system_default".to_string(),
    ];
    assert_eq!(
        decide_rescue_banner_with_tried_modes(
            RescueReason::ChallengeLoop,
            true,
            false,
            "system_default",
            false,
            true,
            &all_tried,
        ),
        RescueBannerDecision::SuppressEmptyBanner
    );
    // When `vpn_yielded = true` and all 3 modes are exhausted, keep emitting text-only VPN global guidance
    assert_eq!(
        decide_rescue_banner_with_tried_modes(
            RescueReason::WidgetBlocked,
            true,
            false,
            "system_default",
            true,
            true,
            &all_tried,
        ),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: false,
            recommended_mode: None,
            show_native_button: false,
            vpn_yielded: true,
        }
    );

    // Normal verification on `/` and `/t/3430493` (without escalating to `/challenge`) MUST ALSO
    // break out as soon as Cloudflare mints a fresh unchallenged `cf_clearance` during a loop.
    for url in ["https://linux.do/", "https://linux.do/t/3430493"] {
        let mut normal_sm = VerifySessionStateMachine::new(
            url,
            false,
            false,
            Some("cf_pre".to_string()),
        );
        assert_eq!(
            normal_sm.step_main_frame_status(Some(403), true, true, false, true),
            VerifyMainFrameAction::ContinuePolling
        );
        assert_eq!(
            normal_sm.evaluate_live_challenge_clearance(
                &["cf_jar_only".to_string(), "cf_normal_fresh".to_string()],
                &initial_jar,
                &failed_probes,
                |cf| cf == "cf_poisoned_only",
            ),
            LiveChallengeClearanceDecision::ProbeFreshClearance("cf_normal_fresh".to_string())
        );
    }

    // Non-forum hosts (e.g. connect.linux.do OAuth) MUST NOT trigger forum live-clearance breakout.
    let mut non_forum_sm = VerifySessionStateMachine::new(
        "https://connect.linux.do/oauth2/authorize",
        false,
        false,
        None,
    );
    non_forum_sm.saw_challenge = true;
    assert_eq!(
        non_forum_sm.evaluate_live_challenge_clearance(
            &["cf_non_forum_fresh".to_string()],
            &HashSet::new(),
            &HashSet::new(),
            |_| false,
        ),
        LiveChallengeClearanceDecision::ContinueWaiting
    );

    // Login / OTP windows (`needs_user = true`) MUST NEVER auto-complete on `cf_clearance` alone.
    let mut login_sm = VerifySessionStateMachine::new("https://linux.do/login", true, false, None);
    login_sm.saw_challenge = true;
    assert_eq!(
        login_sm.evaluate_live_challenge_clearance(
            &["cf_login_fresh".to_string()],
            &HashSet::new(),
            &HashSet::new(),
            |_| false,
        ),
        LiveChallengeClearanceDecision::ContinueWaiting
    );
}

#[test]
fn bdd_decode_html_snippet_preserves_discourse_emoji_img_alt_shortcodes() {
    use lindo_core::discourse::error_codec::decode_html_snippet;

    let fancy = r#"分享工具 <img src="https://cdn3.linux.do/images/emoji/twemoji/tada.png?v=12" title=":tada:" class="emoji" alt=":tada:" width="20" height="20"> <img src="https://cdn3.linux.do/uploads/default/original/3X/a.png" title=":bili_01:" class="emoji emoji-custom" alt=":bili_01:"> &amp; 教程"#;
    assert_eq!(decode_html_snippet(fancy), "分享工具 :tada: :bili_01: & 教程");
    // Non-emoji images are still stripped cleanly
    assert_eq!(
        decode_html_snippet(r#"标题 <img src="https://example.com/a.png" alt="banner"> 结束"#),
        "标题 结束"
    );
}

#[test]
fn bdd_network_matrix_no_false_vpn_nag_under_physical_bypass_and_0ms_multi_exit_proxy_lock_rescue() {
    use lindo_core::domains::verify_routing::{
        decide_in_place_network_switch, should_flag_slow_direct_under_vpn_stall,
        should_offer_immediate_proxy_exit_lock_rescue, should_reveal_verify_window,
        AutoVerifyWindowMode,
    };
    use lindo_core::net::challenge_classify::is_interactive_search_target;

    // 1) Physical NIC bypass active (`ech_force_direct` + `ech_active=true` + `vpn_yielded=false`,
    //    matching 18:16 log `bypassBound=true, iface=rmnet_data0`):
    //    NEVER falsely blame the bypassed VPN or flash yellow `"切至代理优先"` even after 15s!
    assert!(!should_flag_slow_direct_under_vpn_stall(
        true,  // is_force_direct
        true,  // proxy_or_vpn_active
        true,  // ech_active (physical NIC bypass bound!)
        false, // vpn_yielded
        false,
        false,
        Some("connecting"),
        15_000,
        true,
    ));
    // Only when direct yielded to VPN (`vpn_yielded=true`, e.g. `bindErrno=64`) or ECH failed to
    // activate (`ech_active=false`) does >=8s unexchanged direct-under-VPN trigger rescue:
    assert!(should_flag_slow_direct_under_vpn_stall(
        true,
        true,
        true,
        true, // vpn_yielded = true!
        false,
        false,
        Some("connecting"),
        8_000,
        true,
    ));
    assert!(should_flag_slow_direct_under_vpn_stall(
        true,
        true,
        false, // ech_active = false!
        false,
        false,
        false,
        None,
        8_500,
        true,
    ));

    // 2) Multi-exit / QUIC-vs-TCP split proxy (`smart_auto` / `system_default`, `ech_active=false`,
    //    matching 18:03 & 18:08 Clash/Mihomo `tun0` FakeIP `198.18.0.2` where `cf_clearance` was
    //    rejected 1.6s–3.0s after solve):
    //    `0ms` immediate rescue recommends `ech_force_direct` to lock single physical exit IP + TCP!
    assert!(should_offer_immediate_proxy_exit_lock_rescue(
        true,      // ech_supported
        false,     // ech_active
        false,     // vpn_yielded
        true,      // proxy_or_vpn_active
        true,      // saw_challenge
        Some(3),   // solved Turnstile 3s ago and already challenged again!
    ));
    assert!(!should_offer_immediate_proxy_exit_lock_rescue(
        true,
        false,
        false,
        true,
        true,
        Some(120), // >60s old pass is normal expiry/PoP rotation, not immediate split-exit loop
    ));
    assert!(!should_offer_immediate_proxy_exit_lock_rescue(
        true,
        true, // already in ECH direct
        false,
        true,
        true,
        Some(2),
    ));

    for (mode, expected_rec) in [
        ("smart_auto", "system_default"),
        ("system_default", "smart_auto"),
    ] {
        let switch_card = decide_in_place_network_switch(
            false,                   // is_background
            false,                   // is_offline
            403,                     // http_status
            0,                       // retry_after_secs
            true,                    // is_cf_challenge
            "ineffective_clearance", // error_text (multi-exit / ineffective clearance marker)
            true,                    // ech_supported
            mode,                    // ech_mode (`smart_auto` AND `system_default`)
            true,                    // proxy_or_vpn_active
            false,                   // vpn_yielded
        );
        assert!(switch_card.show);
        assert_eq!(
            switch_card.recommended_mode, expected_rec,
            "mode={mode} under proxy_multi_exit must never auto-recommend ech_force_direct"
        );
        assert_eq!(
            switch_card.reason, "proxy_multi_exit",
            "expected proxy_multi_exit reason, got {}",
            switch_card.reason
        );
    }

    // 3) Interactive user-facing search & tag picker classifier (exempted from timings `bg_challenge_until`
    //    and eligible for strictly silent `SilentOnly` recovery without stealing IME focus) —
    //    covering BOTH wire endpoints AND all 6 Domain-8 `discourse/<op>` FFI targets!
    for op_url in [
        "https://linux.do/tags/filter/search.json?q=latex&limit=8&categoryId=4",
        "https://linux.do/search/query.json?term=rust",
        "https://linux.do/u/search/users.json?term=jed",
        "https://linux.do/discourse/fetch_category_allowed_tags",
        "https://linux.do/discourse/search_browse_tags",
        "https://linux.do/discourse/search_community",
        "https://linux.do/discourse/search_topics_for_link_picker",
        "https://linux.do/discourse/search_mention_users",
        "https://linux.do/discourse/search_directory_users",
    ] {
        assert!(
            is_interactive_search_target("GET", op_url),
            "expected interactive search target for {op_url}"
        );
        let ffi_res = lindo_core::net::command_dispatch::dispatch_sync_command(
            "ug_is_interactive_search_target",
            &serde_json::json!({ "method": "GET", "url": op_url }),
        )
        .unwrap();
        assert_eq!(ffi_res, serde_json::json!(true), "FFI mismatch for {op_url}");
    }
    assert!(!is_interactive_search_target(
        "POST",
        "https://linux.do/topics/timings"
    ));
    assert!(!is_interactive_search_target(
        "POST",
        "https://linux.do/message-bus/abc/poll?dlp=t"
    ));

    // 4) IME typing guard in `HeadlessPopOnDemand`: while user is typing LaTeX in Composer,
    //    even an interactive Turnstile challenge MUST NOT pop a modal and steal keyboard focus!
    assert!(!should_reveal_verify_window(
        AutoVerifyWindowMode::HeadlessPopOnDemand,
        false,
        true,
        true,
        false,
        true, // typing_guard_active
        20_000,
    ));
    assert!(should_reveal_verify_window(
        AutoVerifyWindowMode::HeadlessPopOnDemand,
        false,
        true,
        true,
        false,
        false, // not typing -> pops immediately at 0ms when interactive Turnstile is required!
        0,
    ));
}

#[test]
fn bdd_write_challenge_and_post_pass_rechallenge_route_directly_to_challenge_and_reload_aborts_never_blacklist_fresh_clearance() {
    use lindo_core::domains::verify_routing::{
        classify_live_clearance_probe_failure, should_route_verification_directly_to_challenge,
        LiveClearanceProbeFailureDisposition,
    };

    // 1) Ordinary first-time read verification keeps normal forum entry (`/`) and escalates
    //    to `/challenge` only when needed (matches proven v1.2.6-beta.3 clean pass baseline).
    assert!(!should_route_verification_directly_to_challenge(
        false,
        false,
        None
    ));
    assert!(!should_route_verification_directly_to_challenge(
        false,
        false,
        Some(90),
    ));

    // 2) Active `POST /posts.json` / write challenge OR `<45s` post-pass re-challenge MUST route
    //    directly to `https://linux.do/challenge` so Cloudflare mints a POST-capable clearance in 1 hop.
    assert!(should_route_verification_directly_to_challenge(
        false,
        true, // unresolved write challenge!
        None,
    ));
    assert!(should_route_verification_directly_to_challenge(
        false,
        false,
        Some(12), // re-challenged 12s after previous pass!
    ));
    assert!(should_route_verification_directly_to_challenge(
        true,
        false,
        None,
    ));

    // 3) Mid-navigation aborted `fetch('/session/csrf.json')` (`status == 0`, `loading == true`,
    //    or `eval_succeeded == false` while Turnstile reloads the document) MUST NEVER blacklist
    //    a freshly minted `cf_clearance`!
    assert_eq!(
        classify_live_clearance_probe_failure(true, true, 0, false, false),
        LiveClearanceProbeFailureDisposition::TransientNavigationIgnore
    );
    assert_eq!(
        classify_live_clearance_probe_failure(true, true, 500, false, true),
        LiveClearanceProbeFailureDisposition::TransientNavigationIgnore
    );
    assert_eq!(
        classify_live_clearance_probe_failure(false, false, 0, false, false),
        LiveClearanceProbeFailureDisposition::TransientNavigationIgnore
    );
    // Real HTTP challenge rejection blacklists immediately:
    assert_eq!(
        classify_live_clearance_probe_failure(true, true, 403, true, false),
        LiveClearanceProbeFailureDisposition::BlacklistImmediately
    );
    assert_eq!(
        classify_live_clearance_probe_failure(true, true, 429, false, false),
        LiveClearanceProbeFailureDisposition::BlacklistImmediately
    );
    // Settled non-challenge non-OK HTTP response (e.g. 500) counts toward bounded attempts:
    assert_eq!(
        classify_live_clearance_probe_failure(true, true, 500, false, false),
        LiveClearanceProbeFailureDisposition::CountFailureAttempt
    );
}

#[test]
fn bdd_ffi_in_place_switch_loop_detection_fg_write_challenge_and_harmony_canonical_bg_tracker() {
    use lindo_core::domains::verify_routing::is_challenge_route_url;

    // 1) Only `/challenge` is a canonical challenge route (silent sentinel aliases are retired)
    assert!(is_challenge_route_url("https://linux.do/challenge"));
    assert!(!is_challenge_route_url("https://linux.do/__lindo_silent_challenge__"));
    assert!(!is_challenge_route_url("https://linux.do/latest.json"));

    // 2) `ug_decide_in_place_network_switch` reads scope `verify_coord` ineffective-clearance AND `loop_detector` state
    //    so standard `"需要完成站点验证"` recommends `"ech_force_direct"` (`proxy_multi_exit`) when looping!
    let scope = "bdd_ffi_in_place_loop_scope";
    let t0 = 1_810_000_000_000i64;
    let _ = dispatch_sync_command("ug_net_reset_for_testing", &json!({ "scope": scope, "nowMs": t0 }));

    let baseline = dispatch_sync_command(
        "ug_decide_in_place_network_switch",
        &json!({
            "scope": scope,
            "nowMs": t0,
            "isCfChallenge": true,
            "httpStatus": 403,
            "proxyOrVpnActive": true,
            "errorText": "需要完成站点验证",
            "echMode": "smart_auto",
            "echSupported": true,
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(baseline["show"], json!(false));

    // Simulate 2 distinct verify passes (>2s apart) + challenge hit -> loop detected!
    let _ = dispatch_sync_command("ug_loop_note_verify_passed", &json!({ "scope": scope, "nowMs": t0 }));
    let _ = dispatch_sync_command(
        "ug_loop_note_verify_passed",
        &json!({ "scope": scope, "nowMs": t0 + 15_000 }),
    );
    let _ = dispatch_sync_command(
        "ug_loop_note_challenge_429",
        &json!({ "scope": scope, "nowMs": t0 + 25_000 }),
    );
    let looped = dispatch_sync_command(
        "ug_decide_in_place_network_switch",
        &json!({
            "scope": scope,
            "nowMs": t0 + 26_000,
            "isCfChallenge": true,
            "httpStatus": 403,
            "proxyOrVpnActive": true,
            "errorText": "需要完成站点验证",
            "echMode": "smart_auto",
            "echSupported": true,
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(looped["show"], json!(true));
    assert_eq!(looped["reason"], json!("proxy_multi_exit"));
    assert_eq!(looped["recommendedMode"], json!("system_default"));

    // 3) `ug_net_note_fg_write_challenge` / `ug_net_set_fg_write_challenge` also marks `verify_coord.note_write_challenge()`
    let _ = dispatch_sync_command(
        "ug_net_note_fg_write_challenge",
        &json!({ "scope": scope, "pending": true }),
    );
    let v_snap = dispatch_sync_command(
        "ug_verify_snapshot",
        &json!({ "scope": scope, "nowMs": t0 + 27_000 }),
    )
    .unwrap();
    assert_eq!(v_snap["unresolvedWriteChallenge"], json!(true));

    // 4) `"harmony"` shares `canonical_bg_challenge_tracker()` with `"android"` (3-platform parity)
    let _ = dispatch_sync_command("ug_bg_tracker_reset", &json!({ "scope": "harmony" }));
    let _ = dispatch_sync_command(
        "ug_bg_tracker_on_challenge",
        &json!({
            "scope": "harmony",
            "isWrite": true,
            "hasHealthyClearance": false,
            "nowMs": t0
        }),
    );
    let android_has_writes = dispatch_sync_command(
        "ug_bg_tracker_has_unresolved_writes",
        &json!({ "scope": "android" }),
    )
    .unwrap();
    assert_eq!(android_has_writes, json!(true));
    let _ = dispatch_sync_command("ug_bg_tracker_reset", &json!({ "scope": "harmony" }));
}

#[test]
fn bdd_challenge_pre_purge_and_first_pass_live_breakout_grace() {
    use lindo_core::domains::verify_routing::{
        should_allow_live_clearance_breakout, should_pre_purge_clearance_before_challenge,
        LIVE_CLEARANCE_FIRST_PASS_GRACE_MS,
    };

    // Given: ReadingSync pill click (`effective_force_refresh = true`) or unresolved write challenge
    // even when ordinary GETs still treat the incumbent `cf_clearance` as healthy / recently passed.
    // Then: MUST pre-purge before navigating to `/challenge` so Cloudflare mints a fresh ticket.
    assert!(should_pre_purge_clearance_before_challenge(
        true, false, true, true, false
    ));
    assert!(should_pre_purge_clearance_before_challenge(
        false, true, true, true, false
    ));
    // Non-force passive entry still protects a healthy or recent incumbent unless sticky IP rotated.
    assert!(!should_pre_purge_clearance_before_challenge(
        false, false, true, false, false
    ));
    assert!(!should_pre_purge_clearance_before_challenge(
        false, false, false, true, false
    ));
    assert!(should_pre_purge_clearance_before_challenge(
        false, false, true, true, true
    ));
    assert!(should_pre_purge_clearance_before_challenge(
        false, false, false, false, false
    ));

    // Given: First `/challenge` Turnstile pass (`challenge_responses == 1`) where an in-process
    // CookieManager (Android) exposes fresh `cf_clearance` before Turnstile finishes reloading.
    // Then: NEVER interrupt while loading/pending or before `LIVE_CLEARANCE_FIRST_PASS_GRACE_MS`.
    assert!(!should_allow_live_clearance_breakout(
        true,
        true,
        false,
        true,
        true,
        2,
        Some(10_000),
    ));
    assert!(!should_allow_live_clearance_breakout(
        true,
        false,
        true,
        true,
        true,
        2,
        Some(10_000),
    ));
    assert!(!should_allow_live_clearance_breakout(
        true,
        false,
        false,
        true,
        true,
        1,
        Some(0),
    ));
    assert!(!should_allow_live_clearance_breakout(
        true,
        false,
        false,
        true,
        true,
        1,
        Some(LIVE_CLEARANCE_FIRST_PASS_GRACE_MS - 1),
    ));
    // Once settled idle past the grace window without navigating, fallback breakout activates.
    assert!(should_allow_live_clearance_breakout(
        true,
        false,
        false,
        false,
        false,
        1,
        Some(LIVE_CLEARANCE_FIRST_PASS_GRACE_MS),
    ));
    // Once Cloudflare genuinely loops (`challenge_responses >= 2`) and settles, break out immediately.
    assert!(should_allow_live_clearance_breakout(
        true,
        false,
        false,
        true,
        true,
        2,
        Some(0),
    ));
}

#[test]
fn bdd_login_and_otp_challenge_pivot_mints_tier2_without_ping_pong() {
    use lindo_core::domains::verify_routing::{
        decide_login_challenge_pivot, LoginChallengePivotAction,
    };
    use lindo_core::net::dispatch_sync_command;
    use serde_json::json;

    // 1. Fresh install BrowserAuth OTP GET hit 403 challenge -> pivot once to `/challenge`.
    assert_eq!(
        decide_login_challenge_pivot(
            "https://linux.do/session/otp/tok123",
            "https://linux.do/session/otp/tok123",
            true,
            403,
            true,
            false,
        ),
        LoginChallengePivotAction::PivotToTier2Challenge
    );

    // 2. Tier-1 clearance passed GET `/session/otp/tok123` or GET `/login`, then Discourse
    // subresource `POST /srv/pv` or XHR `POST /session` hit 403 challenge -> pivot to `/challenge`;
    // anonymous Chromium compression dictionary (`/optimize-dict/*.dict`) 403 MUST be ignored.
    assert_eq!(
        decide_login_challenge_pivot(
            "https://linux.do/session/otp/tok123",
            "https://linux.do/srv/pv",
            false,
            403,
            true,
            false,
        ),
        LoginChallengePivotAction::PivotToTier2Challenge
    );
    assert_eq!(
        decide_login_challenge_pivot(
            "https://linux.do/login",
            "https://linux.do/session",
            false,
            403,
            true,
            false,
        ),
        LoginChallengePivotAction::PivotToTier2Challenge
    );
    assert_eq!(
        decide_login_challenge_pivot(
            "https://linux.do/session/otp/tok123",
            "https://linux.do/optimize-dict/site-v5-38757dbda8d5d0e0.dict",
            false,
            403,
            true,
            false,
        ),
        LoginChallengePivotAction::None
    );

    // 3. While on `/challenge`, 403 challenge stays on `/challenge` so user can solve Turnstile.
    assert_eq!(
        decide_login_challenge_pivot(
            "https://linux.do/challenge",
            "https://linux.do/challenge",
            true,
            403,
            true,
            true,
        ),
        LoginChallengePivotAction::None
    );

    // 4. Once `/challenge` reaches Discourse origin 404 (non-challenge), return to login/OTP page.
    assert_eq!(
        decide_login_challenge_pivot(
            "https://linux.do/challenge",
            "https://linux.do/challenge",
            true,
            404,
            false,
            true,
        ),
        LoginChallengePivotAction::ReturnFromTier2ChallengeToLogin
    );

    // 5. Anti-ping-pong: if proxy multi-exit still challenges after returning (`already_pivoted = true`),
    // never bounce back to `/challenge` in an infinite loop.
    assert_eq!(
        decide_login_challenge_pivot(
            "https://linux.do/session/otp/tok123",
            "https://linux.do/session/otp/tok123",
            true,
            403,
            true,
            true,
        ),
        LoginChallengePivotAction::None
    );

    // 6. External OAuth hosts (`accounts.google.com`) and sync FFI wire match single-track enum.
    assert_eq!(
        decide_login_challenge_pivot(
            "https://accounts.google.com/signin",
            "https://accounts.google.com/signin",
            true,
            403,
            true,
            false,
        ),
        LoginChallengePivotAction::None
    );
    let ffi = dispatch_sync_command(
        "ug_decide_login_challenge_pivot",
        &json!({
            "currentUrl": "https://linux.do/login",
            "requestUrl": "https://linux.do/login",
            "isMainFrame": true,
            "statusCode": 403,
            "isCfChallenge": true,
            "alreadyPivotedToChallenge": false
        }),
    )
    .unwrap();
    assert_eq!(ffi, json!("pivot_to_tier2_challenge"));
}

#[test]
fn bdd_reveal_verify_window_before_navigate_for_challenge_and_login() {
    use lindo_core::domains::verify_routing::{
        should_reveal_verify_window_before_navigate, AutoVerifyWindowMode,
    };

    // Given manual/interactive direct `/challenge` or force-refresh verification,
    // When opening the site window,
    // Then the visible container MUST reveal BEFORE `navigate` so mobile WebViews never
    // initialize Turnstile inside a hidden 1x1 / alpha=0.01f host and reparent mid-challenge.
    assert!(should_reveal_verify_window_before_navigate(
        AutoVerifyWindowMode::ManualOrInteractive,
        false,
        true,
        false,
    ));
    assert!(should_reveal_verify_window_before_navigate(
        AutoVerifyWindowMode::ManualOrInteractive,
        false,
        false,
        true,
    ));
    assert!(should_reveal_verify_window_before_navigate(
        AutoVerifyWindowMode::ManualOrInteractive,
        true,
        false,
        false,
    ));

    // Given HeadlessPopOnDemand background-first verification or unforced non-`/challenge` read,
    // Then remain hidden before `navigate` so non-challenged or quick auto checks never flash.
    assert!(!should_reveal_verify_window_before_navigate(
        AutoVerifyWindowMode::HeadlessPopOnDemand,
        false,
        true,
        true,
    ));
    assert!(!should_reveal_verify_window_before_navigate(
        AutoVerifyWindowMode::ManualOrInteractive,
        false,
        false,
        false,
    ));
}

#[test]
fn bdd_tier2_clearance_confirmation_blocks_tier1_false_positive_on_write_and_challenge_routes() {
    use lindo_core::domains::verify_routing::{
        is_tier2_challenge_probe_satisfied, requires_tier2_clearance_confirmation,
    };

    // Given ordinary read verification on `/` without force-refresh or write challenge,
    // Then Tier-1 `/session/csrf.json` + blocked GET reprobe suffices without forcing Tier-2 `/challenge`.
    assert!(!requires_tier2_clearance_confirmation(false, false, false));
    assert!(is_tier2_challenge_probe_satisfied(false, true, None, false));
    assert!(!is_tier2_challenge_probe_satisfied(false, false, None, false));

    // Given an unresolved `POST /posts.json` write challenge, manual/ReadingSync force-refresh,
    // or active `/challenge` route,
    // Then Tier-2 `/challenge` confirmation is MANDATORY before declaring a fresh `cf_clearance` valid.
    assert!(requires_tier2_clearance_confirmation(false, true, false));
    assert!(requires_tier2_clearance_confirmation(true, false, false));
    assert!(requires_tier2_clearance_confirmation(false, false, true));

    // When Tier-1 `/session/csrf.json` passed (200) on a half-baked cookie while `/challenge`
    // still returns `HTTP 403 cf-mitigated: challenge` (or aborted with status 0),
    // Then Tier-2 confirmation MUST reject the false-positive pass!
    assert!(!is_tier2_challenge_probe_satisfied(
        true,
        true,
        Some(403),
        true,
    ));
    assert!(!is_tier2_challenge_probe_satisfied(
        true,
        true,
        Some(429),
        false,
    ));
    assert!(!is_tier2_challenge_probe_satisfied(
        true,
        true,
        Some(0),
        false,
    ));
    assert!(!is_tier2_challenge_probe_satisfied(
        true,
        true,
        None,
        false,
    ));

    // When BOTH Tier-1 `/session/csrf.json` (200) AND Tier-2 `/challenge` (non-challenge Discourse 404) pass,
    // Then Tier-2 confirmation succeeds so genuine close-salvage / stalled Turnstile recovers immediately.
    assert!(is_tier2_challenge_probe_satisfied(
        true,
        true,
        Some(404),
        false,
    ));
    assert!(is_tier2_challenge_probe_satisfied(
        true,
        true,
        Some(200),
        false,
    ));
}

#[test]
fn bdd_modal_browse_red_envelope_challenge_protection_and_rfc3986_userinfo_guard() {
    use lindo_core::domains::verify_routing::{
        decide_login_challenge_pivot, is_linux_do_ecosystem_or_challenge_host,
        is_linux_do_ecosystem_or_challenge_url, resolve_modal_post_challenge_return_url,
        should_enable_modal_linux_do_challenge_protection, should_navigate_back_inside_modal,
        LoginChallengePivotAction,
    };
    use lindo_core::net::dispatch_sync_command;

    // 1. Authoritative ecosystem & challenge hosts/URLs vs RFC 3986 userinfo / scheme / port spoofing.
    assert!(is_linux_do_ecosystem_or_challenge_host("credit.linux.do"));
    assert!(is_linux_do_ecosystem_or_challenge_host("www.linux.do"));
    assert!(is_linux_do_ecosystem_or_challenge_host("challenges.cloudflare.com"));
    assert!(!is_linux_do_ecosystem_or_challenge_host("credit.linux.do@evil.example"));
    assert!(!is_linux_do_ecosystem_or_challenge_host("evil-linux.do"));

    assert!(is_linux_do_ecosystem_or_challenge_url("https://credit.linux.do/redenvelope/123456"));
    assert!(is_linux_do_ecosystem_or_challenge_url("https://linux.do/apps/019a2a58"));
    assert!(!is_linux_do_ecosystem_or_challenge_url("http://credit.linux.do/redenvelope/123456"));
    assert!(!is_linux_do_ecosystem_or_challenge_url("https://credit.linux.do:8443/redenvelope/1"));
    assert!(!is_linux_do_ecosystem_or_challenge_url("https://foo.linux.do:bar@evil.example/phish"));
    assert!(!is_linux_do_ecosystem_or_challenge_url("https://linux.do:443@evil.example/challenge"));
    assert_eq!(
        decide_login_challenge_pivot(
            "https://linux.do/login",
            "https://linux.do:443@evil.example/session",
            true,
            403,
            true,
            false,
        ),
        LoginChallengePivotAction::None
    );

    // 2. BROWSE modal challenge protection enables for *.linux.do and rejects spoofed/external URLs.
    assert!(should_enable_modal_linux_do_challenge_protection(
        false,
        "https://credit.linux.do/redenvelope/888",
        "https://linux.do/session/sso_provider?sso=1&sig=2",
    ));
    assert!(!should_enable_modal_linux_do_challenge_protection(
        false,
        "https://foo.linux.do:80@evil.example/phish",
        "https://foo.linux.do:80@evil.example/phish",
    ));
    assert!(!should_enable_modal_linux_do_challenge_protection(
        false,
        "https://github.com/lucaslus/LinDo",
        "https://github.com/lucaslus/LinDo",
    ));

    // 3. Post-challenge return URL resolution preserves non-ephemeral query+fragment verbatim,
    // while restarting OAuth/SSO/challenge/cloudflare/spoofed hops cleanly from start_url.
    assert_eq!(
        resolve_modal_post_challenge_return_url(
            false,
            "https://credit.linux.do/redenvelope/123456",
            "https://linux.do/session/sso_provider?sso=abc&sig=def",
        ),
        "https://credit.linux.do/redenvelope/123456"
    );
    assert_eq!(
        resolve_modal_post_challenge_return_url(
            false,
            "https://credit.linux.do/redenvelope/123456",
            "https://connect.linux.do/oauth2/authorize?client_id=1#cb",
        ),
        "https://credit.linux.do/redenvelope/123456"
    );
    assert_eq!(
        resolve_modal_post_challenge_return_url(
            false,
            "https://linux.do/apps",
            "https://linux.do/apps/019a2a58?next=/login&id=7#session",
        ),
        "https://linux.do/apps/019a2a58?next=/login&id=7#session"
    );
    assert_eq!(
        resolve_modal_post_challenge_return_url(
            true,
            "https://linux.do/login",
            "https://linux.do/apps/019a2a58",
        ),
        "https://linux.do/login"
    );
    assert_eq!(
        resolve_modal_post_challenge_return_url(
            false,
            "https://credit.linux.do/redenvelope/123456",
            "https://challenges.cloudflare.com/cdn-cgi/challenge-platform/h/g",
        ),
        "https://credit.linux.do/redenvelope/123456"
    );
    assert_eq!(
        resolve_modal_post_challenge_return_url(
            false,
            "https://credit.linux.do/redenvelope/123456",
            "https://x.linux.do:80@evil.example/apps/1",
        ),
        "https://credit.linux.do/redenvelope/123456"
    );

    // 4. Back navigation blocks /challenge (with query/hash) in BOTH login and browse modes,
    // while allowing /challenge-topic in browse mode and external OAuth hosts in login mode.
    assert!(!should_navigate_back_inside_modal(
        false,
        true,
        "https://linux.do/challenge?foo=1#bar",
    ));
    assert!(should_navigate_back_inside_modal(
        false,
        true,
        "https://linux.do/challenge-topic",
    ));
    assert!(!should_navigate_back_inside_modal(
        true,
        true,
        "https://connect.linux.do/oauth2/authorize",
    ));
    assert!(should_navigate_back_inside_modal(
        true,
        true,
        "https://accounts.google.com/o/oauth2/v2/auth",
    ));
    assert!(!should_navigate_back_inside_modal(
        true,
        true,
        "https://accounts.google.com:80@linux.do/login",
    ));

    // 5. Sync FFI dispatch round-trips match pure Rust functions 1:1.
    assert_eq!(
        dispatch_sync_command(
            "ug_resolve_modal_post_challenge_return_url",
            &json!({
                "isLogin": false,
                "startUrl": "https://linux.do/apps",
                "prePivotUrl": "https://linux.do/apps/019a?next=/login#gift"
            }),
        )
        .unwrap(),
        json!("https://linux.do/apps/019a?next=/login#gift")
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_should_navigate_back_inside_modal",
            &json!({
                "isLogin": false,
                "canGoBack": true,
                "currentUrl": "https://linux.do/challenge?pivot=1"
            }),
        )
        .unwrap(),
        json!(false)
    );
}
