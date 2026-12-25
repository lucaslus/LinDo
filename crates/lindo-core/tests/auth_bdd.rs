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
    assert_eq!(
        SessionAuthStateMachine::evaluate_cookie_jar_t_sync(
            Some("tok_persisted_v1"),
            &[("tok_rotated_v2".to_string(), true)],
            true,
            false,
            false,
        ),
        SessionTokenSyncDecision::RotateTokenInSameSession("tok_rotated_v2".to_string())
    );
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

    // Authenticated evidence resets post-login guest strike count back to zero
    let mut sm_reset = SessionAuthStateMachine::default();
    sm_reset.note_login_committed(10_000);
    assert_eq!(
        sm_reset.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 18_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
    sm_reset.note_authenticated_evidence();
    // After authenticated evidence reset, the next spaced guest hit is again strike #1 (ignored)
    assert_eq!(
        sm_reset.evaluate_server_expiry_evidence(true, false, true, 200, false, true, 20_000),
        ServerSessionExpiryDecision::IgnoreNonAuthoritative
    );
}

#[test]
fn bdd_sync_host_session_auth_keeps_rust_session_generation_strictly_monotonic() {
    use lindo_core::bridge::{BridgeEngine, HostSessionAuthSync};
    use lindo_core::legacy::PersistedState;

    let engine = BridgeEngine::new(PersistedState::default());
    let g1 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some("bdd_monotonic_gen".into()),
        username: Some("alice".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_a1".into()),
        session_generation: Some(5),
        ..Default::default()
    });
    // Switching account bumps Rust generation even if host passes a lower/re-registered generation (0)
    // AND accepts the host's new epoch (0) so future persist events are not stuck at stale max (5).
    let g2 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some("bdd_monotonic_gen".into()),
        username: Some("bob".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_b1".into()),
        session_generation: Some(0),
        ..Default::default()
    });
    assert!(g2 > g1, "Rust session_generation must never roll backwards (g1={g1}, g2={g2})");
    assert_eq!(engine.state.lock().unwrap().host_session_generation, Some(0));
    // Host advancing from 0 -> 1 after bridge recreation also advances Rust generation monotonically
    let g3 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some("bdd_monotonic_gen".into()),
        username: Some("bob".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_b2".into()),
        session_generation: Some(1),
        ..Default::default()
    });
    assert!(g3 > g2, "Host generation advance after reset must advance Rust generation (g2={g2}, g3={g3})");
    assert_eq!(engine.state.lock().unwrap().host_session_generation, Some(1));
    // Same-user bridge recreate back to 0 also self-heals `host_session_generation` while bumping Rust gen
    let g4 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some("bdd_monotonic_gen".into()),
        username: Some("bob".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_b2".into()),
        session_generation: Some(0),
        ..Default::default()
    });
    assert!(g4 > g3, "Host reset to 0 must bump Rust generation to prevent ABA (g3={g3}, g4={g4})");
    assert_eq!(engine.state.lock().unwrap().host_session_generation, Some(0));
    // Advance host gen to 4, then send a stale same-user non-zero sync (2) -> ignored (not rolled back)
    let g5 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some("bdd_monotonic_gen".into()),
        username: Some("bob".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_b3".into()),
        session_generation: Some(4),
        ..Default::default()
    });
    assert!(g5 > g4);
    let g6 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some("bdd_monotonic_gen".into()),
        username: Some("bob".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_b3".into()),
        session_generation: Some(2),
        ..Default::default()
    });
    assert_eq!(g6, g5, "Stale same-user non-zero sync must not roll back or spuriously bump");
    assert_eq!(engine.state.lock().unwrap().host_session_generation, Some(4));
}

#[test]
fn bdd_confirmed_expiry_commits_when_404_clears_browser_t_and_blocks_revoked_reseed() {
    let mut sm = SessionAuthStateMachine::default();
    let dead_token = "dead_server_revoked_token_abc";
    let dead_digest = SessionAuthStateMachine::token_digest(dead_token).unwrap();
    let fresh_digest = SessionAuthStateMachine::token_digest("fresh_relogin_token_xyz").unwrap();

    // Given: Discourse /session/current.json -> 404 sent `Set-Cookie: _t; Max-Age=0` clearing browser `_t`
    // When: expire_confirmed_session verifies live browser `_t` (`None`) against the confirmed guest token
    // Then: expiry MUST proceed instead of silently returning into a zombie 403 loop
    assert!(SessionAuthStateMachine::should_commit_confirmed_expiry(None, &dead_digest));
    assert!(SessionAuthStateMachine::should_commit_confirmed_expiry(Some(&[]), &dead_digest));
    assert!(SessionAuthStateMachine::should_commit_confirmed_expiry(
        Some(&dead_digest),
        &dead_digest
    ));

    // When: a concurrent fresh login replaced browser `_t` with a distinct non-empty token
    // Then: expiry MUST abort to preserve the new session
    assert!(!SessionAuthStateMachine::should_commit_confirmed_expiry(
        Some(&fresh_digest),
        &dead_digest
    ));

    // Given: once the dead token is marked revoked in SessionAuthStateMachine
    // Then: routine reseed / cookie-jar sync MUST refuse to resurrect it, while an unrevoked token stays eligible
    assert!(!sm.is_token_revoked(dead_token));
    sm.note_token_revoked_digest(&dead_digest);
    assert!(sm.is_token_revoked(dead_token));
    assert!(!sm.is_token_revoked("fresh_relogin_token_xyz"));
}

#[test]
fn bdd_forced_logout_preserves_active_drafts_in_saved_accounts_and_restores_on_relogin() {
    use lindo_core::legacy::{
        apply_logout_state, apply_switch_saved_account_state, LocalDraftRecord, PersistedState,
        SavedAccountEntry, UserProfile,
    };

    // Given: an authenticated user composing an unsent reply draft
    let alice = UserProfile {
        user_id: 101,
        username: "alice".to_string(),
        display_name: "Alice".to_string(),
        avatar_template: String::new(),
        animated_avatar: None,
        trust_level: 3,
        user_title: None,
        can_use_templates: None,
        admin: false,
        moderator: false,
    };
    let mut state = PersistedState::default();
    state.current_user = Some(alice.clone());
    state.raw_cookies = "_t=dead_tok_1; cf_clearance=cf_live".to_string();
    state.saved_accounts.push(SavedAccountEntry {
        profile: alice,
        cookies: "_t=dead_tok_1".to_string(),
        needs_login: false,
        unread_notifications: 0,
        read_floors: Default::default(),
        drafts: Default::default(),
        pinned_topics: Vec::new(),
    });
    state.drafts.insert(
        "topic_9001".to_string(),
        LocalDraftRecord {
            key: "topic_9001".to_string(),
            action: "REPLY".to_string(),
            topic_id: Some(9001),
            post_id: None,
            reply_to_post_number: Some(3),
            category_id: None,
            title: String::new(),
            raw: "important unsent reply draft".to_string(),
            tags: Vec::new(),
            sequence: 2,
            updated_at: 1_750_000_000_000,
        },
    );

    // When: server-confirmed expiry runs `apply_logout_state(&mut state, false)`
    apply_logout_state(&mut state, false);

    // Then: guest view does not leak Alice's private draft, while Alice's saved_account preserves it intact
    assert!(state.current_user.is_none());
    assert!(state.drafts.is_empty(), "guest view must not expose Alice's private draft");
    let saved_alice = state
        .saved_accounts
        .iter()
        .find(|a| a.profile.username == "alice")
        .expect("saved account must remain on forced expiry");
    assert_eq!(
        saved_alice.drafts.get("topic_9001").map(|d| d.raw.as_str()),
        Some("important unsent reply draft"),
        "forced logout MUST snapshot unsent drafts into saved_accounts"
    );

    // When: user switches/re-authenticates back into Alice's account
    assert!(apply_switch_saved_account_state(&mut state, "alice").is_some());
    assert_eq!(
        state.drafts.get("topic_9001").map(|d| d.raw.as_str()),
        Some("important unsent reply draft"),
        "re-entering Alice's account MUST restore the preserved draft verbatim"
    );
}

#[test]
fn bdd_cold_start_session_rescue_rescues_empty_browser_t_with_fallback_and_blocks_signing_in_or_gen_drift() {
    use lindo_core::unified_net_guard::dispatch_sync_command;
    use serde_json::json;

    // Given: cold-start public GET wiped stale SQLite `_t`, leaving `initialToken == ""`,
    // while independent persisted fallback storage holds a fresh candidate for `jedilus`.
    let rescue = dispatch_sync_command(
        "ug_evaluate_cold_start_session_rescue",
        &json!({
            "authRequired": true,
            "signingIn": false,
            "generationMatches": true,
            "initialToken": "",
            "lastPersistedRuntimeToken": "stale_sqlite_tok",
            "activeOwner": "guest",
            "lastUsername": "jedilus",
            "hasFallbackCandidate": true
        }),
    )
    .unwrap();
    assert_eq!(rescue["shouldAttempt"], true);
    assert_eq!(rescue["preferredOwner"], "jedilus");
    assert_eq!(rescue["failedTokenForRescue"], "stale_sqlite_tok");
    assert_eq!(rescue["reason"], "empty_browser_t_with_fallback_candidate");

    // When: signing-in or session generation drifted or no fallback candidate exists -> never rescue
    for (label, args) in [
        (
            "signing_in",
            json!({
                "authRequired": true, "signingIn": true, "generationMatches": true,
                "initialToken": "tok", "lastPersistedRuntimeToken": "", "activeOwner": "jedilus",
                "lastUsername": "jedilus", "hasFallbackCandidate": true
            }),
        ),
        (
            "generation_drift",
            json!({
                "authRequired": true, "signingIn": false, "generationMatches": false,
                "initialToken": "tok", "lastPersistedRuntimeToken": "", "activeOwner": "jedilus",
                "lastUsername": "jedilus", "hasFallbackCandidate": true
            }),
        ),
        (
            "empty_without_fallback",
            json!({
                "authRequired": true, "signingIn": false, "generationMatches": true,
                "initialToken": "", "lastPersistedRuntimeToken": "", "activeOwner": "guest",
                "lastUsername": "jedilus", "hasFallbackCandidate": false
            }),
        ),
    ] {
        let out = dispatch_sync_command("ug_evaluate_cold_start_session_rescue", &args).unwrap();
        assert_eq!(out["shouldAttempt"], false, "case {label} must not attempt rescue");
    }
}

#[test]
fn bdd_ld187_and_ld201_session_expiry_attribution_and_scoped_post_login_immunity_gate() {
    use lindo_core::unified_net_guard::dispatch_sync_command;
    use serde_json::json;

    // LD-187: Force-direct with active proxy/VPN attributes dual-egress conflict & recommends smart_auto
    let dual = dispatch_sync_command(
        "ug_classify_session_expiry_attribution",
        &json!({
            "echMode": "ech_force_direct",
            "proxyOrVpnActive": true,
            "vpnYielded": false,
            "recent429Count": 1,
            "recentConnectFailures": 0,
            "recentPopHops": 0
        }),
    )
    .unwrap();
    assert_eq!(dual["attribution"], "dual_egress_force_direct_under_vpn");
    assert_eq!(dual["recommendedMode"], "smart_auto");

    // LD-187: Multi-PoP churn without VPN mismatch attributes pop_drift_or_egress_churn
    let pop = dispatch_sync_command(
        "ug_classify_session_expiry_attribution",
        &json!({
            "echMode": "ech_force_direct",
            "proxyOrVpnActive": false,
            "vpnYielded": false,
            "recent429Count": 0,
            "recentConnectFailures": 0,
            "recentPopHops": 3
        }),
    )
    .unwrap();
    assert_eq!(pop["attribution"], "pop_drift_or_egress_churn");

    // LD-201: Scoped Core session_auth state machine protects newly logged-in mobile sessions
    // during post-login settle immunity window so transient guest/404 bursts cannot trigger logout.
    let scope = "test_ld201_harmony_scope";
    let t0: i64 = 1_750_000_000_000;
    dispatch_sync_command("ug_session_auth_note_login", &json!({ "scope": scope, "nowMs": t0 }))
        .unwrap();

    // 500ms after login (inside 750ms hard immunity) -> MUST NOT confirm expired
    let hit1 = dispatch_sync_command(
        "ug_session_auth_evaluate_expiry",
        &json!({
            "scope": scope,
            "hasCurrentUser": true,
            "accountChangePending": false,
            "tokenVerifiedSeeded": true,
            "httpStatus": 200,
            "isCfChallenge": false,
            "confirmedGuestPayload": true,
            "nowMs": t0 + 500
        }),
    )
    .unwrap();
    assert_eq!(hit1["confirmExpired"], false);

    // 2s after login (inside 3s transient tolerance floor) -> MUST NOT confirm expired
    let hit2 = dispatch_sync_command(
        "ug_session_auth_evaluate_expiry",
        &json!({
            "scope": scope,
            "hasCurrentUser": true,
            "accountChangePending": false,
            "tokenVerifiedSeeded": true,
            "httpStatus": 200,
            "isCfChallenge": false,
            "confirmedGuestPayload": true,
            "nowMs": t0 + 2_000
        }),
    )
    .unwrap();
    assert_eq!(hit2["confirmExpired"], false);

    // After settle window expires (20s later) with clean 200 confirmed guest payload -> confirms expired
    let hit_after = dispatch_sync_command(
        "ug_session_auth_evaluate_expiry",
        &json!({
            "scope": scope,
            "hasCurrentUser": true,
            "accountChangePending": false,
            "tokenVerifiedSeeded": true,
            "httpStatus": 200,
            "isCfChallenge": false,
            "confirmedGuestPayload": true,
            "nowMs": t0 + 20_000
        }),
    )
    .unwrap();
    assert_eq!(hit_after["confirmExpired"], true);
}
