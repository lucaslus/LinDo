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
}
