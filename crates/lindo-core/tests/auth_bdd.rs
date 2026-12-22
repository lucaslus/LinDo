use lindo_core::domains::session_auth::{
    ServerSessionExpiryDecision, SessionAuthStateMachine, SessionTokenSyncDecision,
};
use lindo_core::unified_net_guard::dispatch_sync_command;
use serde_json::json;

#[test]
fn bdd_missing_browser_t_cookie_never_triggers_false_logout_while_same_session_rotation_persists() {
    // Invariant 1: Browser CookieStore transiently missing `_t` while logged in MUST preserve persisted `_t`
    assert_eq!(
        SessionAuthStateMachine::evaluate_cookie_jar_t_sync(
            Some("tok_persisted_v1"),
            &[],
            true,
            false,
            false,
        ),
        SessionTokenSyncDecision::PreservePersistedToken
    );

    // Invariant 2: Duplicate `_t` or legacy `.linux.do` domain `_t` triggers deduplication sweep first
    assert_eq!(
        SessionAuthStateMachine::evaluate_cookie_jar_t_sync(
            Some("tok_persisted_v1"),
            &[("tok_persisted_v1".to_string(), false)],
            true,
            false,
            false,
        ),
        SessionTokenSyncDecision::SweepDuplicatesAndReRead
    );

    // Invariant 3: Clean single `host_only` rotated `_t` updates persisted token in same session without logout
    let ffi_rot = dispatch_sync_command(
        "ug_session_auth_eval_cookie_jar_t",
        &json!({
            "persistedT": "tok_persisted_v1",
            "entries": [{ "value": "tok_rotated_v2", "hostOnly": true }],
            "hasCurrentUser": true,
            "expectAuth": false,
            "accountChangePending": false
        }),
    )
    .unwrap();
    assert_eq!(ffi_rot, json!({ "RotateTokenInSameSession": "tok_rotated_v2" }));
}

#[test]
fn bdd_server_session_expiry_ignores_challenges_5xx_unseeded_jar_and_post_login_settle_window() {
    let mut auth = SessionAuthStateMachine::default();
    auth.note_login_committed(10_000);

    // 403 / 429 / 502 or CF challenge or unseeded `_t` never expire session
    assert_eq!(
        auth.evaluate_server_expiry_evidence(true, false, false, 200, false, true, 50_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
    assert_eq!(
        auth.evaluate_server_expiry_evidence(true, false, true, 429, false, true, 50_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
    assert_eq!(
        auth.evaluate_server_expiry_evidence(true, false, true, 200, true, true, 50_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );

    // Within 750ms post-login hard immunity and 3000ms single-hit settle tolerance -> never expire
    assert_eq!(
        auth.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 10_500),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );

    // After settle window (t = 30_000ms), authoritative 200 guest payload with verified-seeded `_t` confirms expiry
    assert_eq!(
        auth.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 30_000),
        ServerSessionExpiryDecision::ConfirmServerExpired
    );

    // FFI single-track wiring for post-login settle & server expiry
    let settle_done = dispatch_sync_command(
        "ug_post_login_settle_evaluate",
        &json!({
            "parkedElapsedMs": 4_000,
            "pageFinishedElapsedMs": 3_000,
            "rtRotatedWhileParked": true,
            "sessionStillMatches": true
        }),
    )
    .unwrap();
    assert_eq!(settle_done["decision"], "complete");
    assert_eq!(settle_done["reason"], "rt_rotated_and_settled");

    let scope = "bdd_auth_ffi_scope";
    dispatch_sync_command("ug_session_auth_note_login", &json!({ "scope": scope, "nowMs": 10_000 }));
    assert_eq!(
        dispatch_sync_command(
            "ug_session_auth_eval_server_expiry",
            &json!({
                "scope": scope,
                "hasCurrentUser": true,
                "accountChangePending": false,
                "tokenVerifiedSeeded": true,
                "httpStatus": 200,
                "isCfChallenge": false,
                "confirmedGuestPayload": true,
                "nowMs": 10_500
            })
        ),
        Some(json!("IgnoreNonAuthoritative"))
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_session_auth_eval_server_expiry",
            &json!({
                "scope": scope,
                "hasCurrentUser": true,
                "accountChangePending": false,
                "tokenVerifiedSeeded": true,
                "httpStatus": 200,
                "isCfChallenge": false,
                "confirmedGuestPayload": true,
                "nowMs": 30_000
            })
        ),
        Some(json!("ConfirmServerExpired"))
    );
}

#[test]
fn bdd_qr_login_uri_enforces_explicit_exp_and_strict_percent_encoding() {
    let missing_exp: serde_json::Value = serde_json::from_str(&lindo_core::ffi::call_sync_str(
        "parse_qr_login_uri",
        r#"{"uri":"lindo://qr-login?v=2&k=ak_1&o=otp_1&u=alice","nowMs":1000}"#,
    ))
    .unwrap();
    assert_eq!(missing_exp["ok"], false);

    let bad_pct: serde_json::Value = serde_json::from_str(&lindo_core::ffi::call_sync_str(
        "parse_qr_login_uri",
        r#"{"uri":"lindo://qr-login?v=2&k=ak_%ZZ&o=otp_1&u=alice&exp=0","nowMs":1000}"#,
    ))
    .unwrap();
    assert_eq!(bad_pct["ok"], false);

    let valid: serde_json::Value = serde_json::from_str(&lindo_core::ffi::call_sync_str(
        "parse_qr_login_uri",
        r#"{"uri":"lindo://qr-login?v=2&k=ak_1&o=otp_1&u=alice&exp=0","nowMs":1000}"#,
    ))
    .unwrap();
    assert_eq!(valid["ok"], true);
    assert_eq!(valid["value"]["username"], "alice");

    // Explicit empty `exp=` preserves v1.1.76 non-expiring (`0`) semantics while missing `exp` stays rejected
    let empty_exp: serde_json::Value = serde_json::from_str(&lindo_core::ffi::call_sync_str(
        "parse_qr_login_uri",
        r#"{"uri":"lindo://qr-login?v=2&k=ak_1&o=otp_1&u=alice&exp=","nowMs":1000}"#,
    ))
    .unwrap();
    assert_eq!(empty_exp["ok"], true);
    assert_eq!(empty_exp["value"]["expiresAtEpochMs"], 0);

    // Unicode username normalization matches Kotlin lowercase(): same user in different
    // Unicode case must NOT be treated as an account switch or clear read state.
    let mut notif = lindo_core::domain_coordinators::NotificationReadCoordinatorState::default();
    assert!(!notif.ensure_owner(Some("ÜberUser")));
    assert_eq!(notif.acknowledge_single_read(77, true), (true, true));
    assert!(!notif.ensure_owner(Some("überuser")));
    assert!(notif.is_locally_read(77));
    assert!(notif.ensure_owner(Some("alice")));
    assert!(!notif.is_locally_read(77));

    // Clock rollback safety: if `now_ms` steps backwards before `login_confirmed_at_ms`,
    // `SessionAuthStateMachine` re-anchors instead of permanently ignoring server expiry.
    let mut sm = SessionAuthStateMachine::default();
    sm.note_login_committed(100_000);
    assert_eq!(
        sm.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 50_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
    assert_eq!(
        sm.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 70_000),
        ServerSessionExpiryDecision::ConfirmServerExpired
    );
}

#[test]
fn bdd_post_login_hard_immunity_does_not_pre_exhaust_transient_budget_and_auth_evidence_resets() {
    let mut sm = SessionAuthStateMachine::default();
    sm.note_login_committed(10_000);

    // Multiple guest probes during the <750ms hard-immunity window MUST NOT increment the hit counter.
    for t in [10_100, 10_300, 10_600] {
        assert_eq!(
            sm.evaluate_server_expiry_evidence(true, false, true, 200, false, true, t),
            ServerSessionExpiryDecision::IgnoreNonAuthoritative
        );
    }
    assert_eq!(sm.consecutive_post_login_unauth_hits, 0);

    // At t = 11_000 (1000ms after login, inside 3000ms tolerance window), first transient hit is still ignored
    assert_eq!(
        sm.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 11_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
    assert_eq!(sm.consecutive_post_login_unauth_hits, 1);

    // When an authenticated `/session/current.json` response arrives, hit counter resets to 0
    sm.note_authenticated_evidence();
    assert_eq!(sm.consecutive_post_login_unauth_hits, 0);

    // Subsequent single transient hit inside 3000ms tolerance window is again tolerated (not expired!)
    assert_eq!(
        sm.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 12_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
    assert_eq!(sm.consecutive_post_login_unauth_hits, 1);
}

#[test]
fn bdd_post_login_burst_guest_hits_within_3s_never_expire_while_spaced_sustained_revocation_confirms() {
    let mut sm = SessionAuthStateMachine::default();
    sm.note_login_committed(10_000);

    // 3 rapid concurrent guest responses within 1.1s after login MUST NOT drop the session
    for t in [10_800, 10_900, 11_100, 12_600] {
        assert_eq!(
            sm.evaluate_server_expiry_evidence(true, false, true, 200, false, true, t),
            ServerSessionExpiryDecision::IgnoreNonAuthoritative,
            "burst hit at {t} must be ignored inside 3s time floor"
        );
    }

    // Fresh state: a single stray guest hit during 6.5s..18s settle window MUST be ignored
    let mut sm_late = SessionAuthStateMachine::default();
    sm_late.note_login_committed(10_000);
    assert_eq!(
        sm_late.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 18_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
    // Burst duplicate within <1.5s spacing still counts as the same single strike
    assert_eq!(
        sm_late.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 18_500),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
    // Second independently spaced authoritative guest hit (>= 1.5s later) confirms genuine revocation
    assert_eq!(
        sm_late.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 20_000),
        ServerSessionExpiryDecision::ConfirmServerExpired
    );

    // Round 6: `ug_session_auth_note_authenticated` sync command resets post-login guest strikes
    let scope = "bdd_auth_note_authenticated_scope";
    assert_eq!(
        dispatch_sync_command("ug_session_auth_note_login", &json!({ "scope": scope, "nowMs": 10_000 })),
        Some(json!(true))
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_session_auth_eval_server_expiry",
            &json!({
                "scope": scope,
                "hasCurrentUser": true,
                "accountChangePending": false,
                "tokenVerifiedSeeded": true,
                "httpStatus": 200,
                "isCfChallenge": false,
                "confirmedGuestPayload": true,
                "nowMs": 18_000
            })
        ),
        Some(json!("IgnoreNonAuthoritative"))
    );
    assert_eq!(
        dispatch_sync_command("ug_session_auth_note_authenticated", &json!({ "scope": scope })),
        Some(json!(true))
    );
    // After authenticated evidence reset, the next spaced guest hit is again strike #1 (ignored)
    assert_eq!(
        dispatch_sync_command(
            "ug_session_auth_eval_server_expiry",
            &json!({
                "scope": scope,
                "hasCurrentUser": true,
                "accountChangePending": false,
                "tokenVerifiedSeeded": true,
                "httpStatus": 200,
                "isCfChallenge": false,
                "confirmedGuestPayload": true,
                "nowMs": 20_000
            })
        ),
        Some(json!("IgnoreNonAuthoritative"))
    );
}
