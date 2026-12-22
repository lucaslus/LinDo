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
