use lindo_core::domains::screentrack::verification_block_delay_ms_for_streak;
use lindo_core::unified_net_guard::dispatch_sync_command;
use serde_json::json;

#[test]
fn bdd_screentrack_isolates_timings_challenges_and_enforces_network_scoped_snoozes() {
    let scope = "bdd_screentrack_scope";
    dispatch_sync_command(
        "ug_net_reset_for_testing",
        &json!({ "scope": scope, "nowMs": 1_000 }),
    );

    // Given: `POST /topics/timings` hits 3 consecutive hard challenges on `wifi_home`
    for expected_trigger in [false, false, true] {
        let res = dispatch_sync_command(
            "ug_net_note_reading_sync_challenge",
            &json!({
                "scope": scope,
                "carriedCf": "cf_stale_1",
                "netSig": "wifi_home",
                "nowMs": 1_000
            }),
        )
        .unwrap();
        assert_eq!(res["triggered"], expected_trigger);
    }

    // Then: only non-intrusive `readingSyncVerifyNeeded` lights up; foreground `verifyAttentionNeeded` stays false
    let net_status = dispatch_sync_command(
        "ug_net_query_status",
        &json!({ "scope": scope, "nowMs": 1_000 }),
    )
    .unwrap();
    assert_eq!(net_status["readingSyncVerifyNeeded"], true);
    assert_eq!(net_status["hasUnresolvedTimingsChallenge"], true);
    assert_eq!(net_status["verifyAttentionNeeded"], false);
    assert_eq!(net_status["shouldBlockBackgroundForRateLimit"], false);

    // When: user dismisses hint on `wifi_home`, even if `cf_clearance` is cleared to null, 30m snooze suppresses repeats
    dispatch_sync_command(
        "ug_net_dismiss_reading_sync_hint",
        &json!({
            "scope": scope,
            "carriedCf": "cf_stale_1",
            "netSig": "wifi_home",
            "nowMs": 2_000
        }),
    );
    for _ in 0..3 {
        let res = dispatch_sync_command(
            "ug_net_note_reading_sync_challenge",
            &json!({
                "scope": scope,
                "carriedCf": null,
                "netSig": "wifi_home",
                "nowMs": 60_000
            }),
        )
        .unwrap();
        assert_eq!(res["triggered"], false);
    }

    // When: user switches network (`wifi_home` -> `cell_5g`), snooze invalidates and 3 hits re-notify
    for expected_trigger in [false, false, true] {
        let res = dispatch_sync_command(
            "ug_net_note_reading_sync_challenge",
            &json!({
                "scope": scope,
                "carriedCf": null,
                "netSig": "cell_5g",
                "nowMs": 65_000
            }),
        )
        .unwrap();
        assert_eq!(res["triggered"], expected_trigger);
    }

    // When: user taps verify (`arm`) and closes modal without passing, 15m unresolved snooze prevents nagging loop
    dispatch_sync_command(
        "ug_net_arm_reading_sync_force_verify",
        &json!({ "scope": scope }),
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_net_consume_reading_sync_force_verify",
            &json!({ "scope": scope })
        ),
        Some(json!(true))
    );
    dispatch_sync_command(
        "ug_net_on_verify_finished_without_pass",
        &json!({ "scope": scope, "netSig": "cell_5g", "nowMs": 70_000 }),
    );
    for _ in 0..3 {
        let res = dispatch_sync_command(
            "ug_net_note_reading_sync_challenge",
            &json!({
                "scope": scope,
                "carriedCf": null,
                "netSig": "cell_5g",
                "nowMs": 100_000
            }),
        )
        .unwrap();
        assert_eq!(res["triggered"], false);
    }

    // Timing backoff & queue retry streak delays stay deterministic
    assert_eq!(verification_block_delay_ms_for_streak(1), 90_000);
    assert_eq!(verification_block_delay_ms_for_streak(3), 90_000);
    assert_eq!(verification_block_delay_ms_for_streak(4), 180_000);
    assert_eq!(verification_block_delay_ms_for_streak(6), 600_000);

    // Invariant (P1-3): an active `ReadingTimingBackoff` survives `note_timings_healthy` and
    // `reset_reading_sync_challenge_state` until explicitly reset or expired.
    let defer_ms = dispatch_sync_command(
        "ug_net_defer_reading_timings",
        &json!({ "scope": scope, "sessionGen": 42, "nowMs": 200_000 }),
    )
    .unwrap();
    assert_eq!(defer_ms, json!(120_000));

    dispatch_sync_command("ug_net_note_reading_sync_healthy", &json!({ "scope": scope }));
    dispatch_sync_command(
        "ug_net_reset_reading_sync_challenge",
        &json!({ "scope": scope, "clearDismiss": true }),
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_net_reading_timings_remaining_ms",
            &json!({ "scope": scope, "sessionGen": 42, "nowMs": 205_000 })
        ),
        Some(json!(115_000))
    );
}

#[test]
fn bdd_bridge_engine_screentrack_dismiss_unresolved_and_force_refresh_contracts() {
    use lindo_core::bridge::BridgeEngine;
    use lindo_core::legacy::PersistedState;

    // Given: BridgeEngine starts with a persisted cf_clearance and arms reading-sync force verify
    let engine = BridgeEngine::new(PersistedState {
        raw_cookies: "_t=tok; cf_clearance=cf_poisoned_1".into(),
        ..Default::default()
    });

    // When: arm_reading_sync_force_verify -> consumed once on next manual verify
    engine.arm_reading_sync_force_verify();
    assert!(engine.consume_reading_sync_force_verify());
    assert!(!engine.consume_reading_sync_force_verify());

    // When: dismiss_reading_sync_verify_hint is invoked with carriedCf (matching Android/Harmony FFI)
    engine.dismiss_reading_sync_verify_hint(None, Some("cf_poisoned_1"));
    let st = engine.reading_sync_status_json();
    assert_eq!(st["readingSyncVerifyNeeded"], false);
    assert!(st["snoozedUntilMs"].as_i64().unwrap_or(0) > 0);

    // When: manual verification finishes without passing after arming force verify
    engine.reset_reading_sync_challenge(None, true);
    engine.arm_reading_sync_force_verify();
    engine.note_reading_sync_verify_finished_without_pass(None);
    let st_after = engine.reading_sync_status_json();
    assert_eq!(st_after["readingSyncVerifyNeeded"], false);
    assert!(st_after["snoozedUntilMs"].as_i64().unwrap_or(0) > 0);

    // When: session switches to a different user, residual screentrack & snooze state is cleared symmetrically
    engine.arm_reading_sync_force_verify();
    engine.sync_host_session_auth(lindo_core::bridge::HostSessionAuthSync {
        scope: Some("bdd_engine_switch_scope".into()),
        username: Some("alice".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_alice".into()),
        ..Default::default()
    });
    let st_switched = engine.reading_sync_status_json();
    assert_eq!(st_switched["readingSyncVerifyNeeded"], false);
    assert_eq!(st_switched["forceRefreshArmed"], false);
    assert_eq!(st_switched["hasUnresolved"], false);
    assert_eq!(st_switched["snoozedUntilMs"], 0);
}

#[test]
fn bdd_screentrack_snooze_not_bypassed_by_cookie_after_unresolved_or_none_dismiss() {
    use lindo_core::domains::screentrack::ScreenTrackStateMachine;

    let mut sm = ScreenTrackStateMachine::default();
    // Given: 3 hard challenges with no cf_clearance trigger hint on wifi_a
    assert!(!sm.note_timings_hard_challenge(None, "wifi_a", 1_000));
    assert!(!sm.note_timings_hard_challenge(None, "wifi_a", 2_000));
    assert!(sm.note_timings_hard_challenge(None, "wifi_a", 3_000));

    // When: user dismisses hint with no cookie; later requests on SAME network carry cf_a
    sm.dismiss_verify_hint(None, "wifi_a", 4_000);
    for t in [10_000, 11_000, 12_000] {
        assert!(!sm.note_timings_hard_challenge(Some("cf_a"), "wifi_a", t));
    }

    // When: user explicitly arms & exits verification without passing on wifi_b
    sm.arm_force_verify();
    sm.on_verification_finished_without_pass("wifi_b", 20_000);
    // Then: even a non-empty cf_clearance on SAME network stays snoozed for 15 minutes
    for t in [30_000, 31_000, 32_000] {
        assert!(!sm.note_timings_hard_challenge(Some("cf_new_on_same_net"), "wifi_b", t));
    }
    // Switching networks invalidates snooze and allows re-trigger after 3 hits
    assert!(!sm.note_timings_hard_challenge(Some("cf_new_on_same_net"), "cell_5g", 33_000));
    assert!(!sm.note_timings_hard_challenge(Some("cf_new_on_same_net"), "cell_5g", 34_000));
    assert!(sm.note_timings_hard_challenge(Some("cf_new_on_same_net"), "cell_5g", 35_000));
}
