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
