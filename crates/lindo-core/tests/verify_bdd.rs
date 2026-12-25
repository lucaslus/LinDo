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
