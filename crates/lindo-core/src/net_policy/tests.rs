    use super::*;

    #[test]
    fn cf_authority_v2_uses_pure_incumbent_stickiness_without_permanent_blacklist() {
        let now = 1_700_000_000_000u64;
        let mut auth = CfClearanceAuthority::default();
        auth.confirm_healthy("cf_a", now);
        assert!(auth.has_healthy_incumbent());

        // 1. Sticky healthy incumbent survives stray host-only variants and transient empty reads
        let candidates = vec![("cf_a".to_string(), false), ("stray".to_string(), true)];
        assert_eq!(auth.select_winner(&candidates, false, now + 5_000).as_deref(), Some("cf_a"));
        assert_eq!(auth.select_winner(&[], false, now + 10_000).as_deref(), Some("cf_a"));

        // 2. Challenge marks ONLY incumbent `cf_a` as challenged -> rotation opens to `cf_b`
        auth.note_challenged(Some("cf_a"));
        assert!(!auth.has_healthy_incumbent());
        assert!(auth.is_challenged("cf_a"));

        let post_verify = vec![("cf_a".to_string(), true), ("cf_b".to_string(), false)];
        assert_eq!(auth.select_winner(&post_verify, true, now + 20_000).as_deref(), Some("cf_b"));
        assert_eq!(auth.incumbent.as_deref(), Some("cf_b"));
        assert!(!auth.is_challenged("cf_b"));
        assert!(auth.is_challenged("cf_a")); // Unrelated poisoned ticket stays blacklisted (bounded 4-slot deque)

        // 3. Natural rotation window (> 11h) seamlessly adopts newer `.linux.do` clearance without challenge
        let later = now + CF_NATURAL_ROTATION_AGE_MS + 60_000;
        let rotated = vec![("cf_b".to_string(), false), ("cf_c".to_string(), false)];
        assert_eq!(auth.select_winner(&rotated, false, later).as_deref(), Some("cf_c"));
    }

    #[test]
    fn web_pass_with_unavailable_forum_retries_only_the_connection_and_only_by_request() {
        use VerifyPresentation::*;
        let start = Instant::now();
        let mut coordinator = VerifyCoordinator::default();
        assert!(matches!(
            coordinator.join_or_start(Manual, start, false),
            VerifyJoin::Leader {
                round: 1,
                reconnect: None,
                ..
            }
        ));
        let timeline = VerificationTimeline {
            round: 1,
            panel_shown: true,
            web_passed_at_ms: Some(9300),
            panel_closed_at_ms: Some(9570),
            connection_ready_at_ms: None,
        };
        coordinator.defer_connection(PendingForumConnection {
            timeline,
            target: crate::forum_recovery::ForumReadTarget::latest(),
        });
        coordinator.finish_flight(1, false, true, Manual, start + Duration::from_secs(16));

        for seconds in [19, 30, 40] {
            let now = start + Duration::from_secs(seconds);
            for presentation in [Silent, Proactive, Blocking] {
                assert!(matches!(
                    coordinator.join_or_start_with_context(presentation, now, false, true, ""),
                    VerifyJoin::AwaitingConnection { round: 1 }
                ));
            }
            let VerifyJoin::Leader {
                reconnect: Some(resumed),
                round: 1,
                ..
            } = coordinator.join_or_start(Manual, now, false)
            else {
                panic!("retry should resume round 1")
            };
            assert_eq!(resumed.timeline.web_passed_at_ms, Some(9300));
            assert_eq!(resumed.timeline.panel_closed_at_ms, Some(9570));
            assert!(resumed.timeline.connection_ready_at_ms.is_none());
            assert_eq!(resumed.target.label(), "feed");
            let VerifyJoin::Follower { round: 1, rx } =
                coordinator.join_or_start(Manual, now, false)
            else {
                panic!("expected one open window")
            };
            assert!(!coordinator.finish_pending_connection(1, now));
            let passed = seconds == 40;
            let outcome = coordinator.finish_flight(1, passed, !passed, Manual, now);
            assert_eq!(outcome.passed, passed);
            assert_eq!(rx.borrow().unwrap().passed, passed);
            let health = coordinator.snapshot(now);
            assert_eq!(health.consecutive_failures, 0);
            assert_eq!(health.cooldown_remain_ms, 0);
        }
        let now = start + Duration::from_secs(41);
        assert!(coordinator.pending_connection().is_none());
        assert!(matches!(
            coordinator.join_or_start(Blocking, now, false),
            VerifyJoin::RecentPass { round: 1 }
        ));
        assert!(matches!(
            coordinator.join_or_start(Manual, now, false),
            VerifyJoin::Leader {
                round: 2,
                reconnect: None,
                ..
            }
        ));
    }

    #[test]
    fn pending_forum_connection_completes_once_or_is_discarded_on_account_change() {
        let now = Instant::now();
        let mut coordinator = VerifyCoordinator::default();
        for round in 1..=2 {
            let _ = coordinator.join_or_start(VerifyPresentation::Manual, now, false);
            coordinator.defer_connection(PendingForumConnection {
                timeline: VerificationTimeline {
                    round,
                    ..Default::default()
                },
                target: crate::forum_recovery::ForumReadTarget::latest(),
            });
            coordinator.finish_flight(round, false, true, VerifyPresentation::Manual, now);
            coordinator.note_healthy_response(false, false);
            assert_eq!(coordinator.pending_connection().unwrap().round, round);
            if round == 1 {
                assert!(!coordinator.finish_pending_connection(2, now));
                assert!(coordinator.finish_pending_connection(1, now));
                assert_eq!(coordinator.last_passed_round(), 1);
            } else {
                coordinator.reset_on_session_change();
            }
            assert!(!coordinator.finish_pending_connection(round, now));
            assert!(coordinator.pending_connection().is_none());
        }
    }

    #[test]
    fn verify_coordinator_coalesces_escalates_and_deduplicates_round_failures() {
        let t0 = Instant::now();
        let mut coord = VerifyCoordinator::default();

        // 1. Background starts Silent round #1
        let (r1, pres1, _notify1) = match coord.join_or_start(VerifyPresentation::Silent, t0, false) {
            VerifyJoin::Leader {
                round,
                presentation,
                escalate_notify,
                ..
            } => (round, presentation, escalate_notify),
            _ => panic!("expected leader"),
        };
        assert_eq!(r1, 1);
        assert_eq!(VerifyPresentation::from_u8(pres1.load(Ordering::SeqCst)), VerifyPresentation::Silent);

        // 2. Concurrent foreground request joins round #1 and monotonically escalates Silent -> Blocking!
        let mut follower_rx = match coord.join_or_start(VerifyPresentation::Blocking, t0 + Duration::from_millis(50), false) {
            VerifyJoin::Follower { round, rx } => {
                assert_eq!(round, 1);
                rx
            }
            _ => panic!("expected follower"),
        };
        assert_eq!(VerifyPresentation::from_u8(pres1.load(Ordering::SeqCst)), VerifyPresentation::Blocking);

        // 3. Round #1 cancelled/failed: BOTH leader and follower receive identical outcome, failure counted ONCE!
        let outcome = coord.finish_flight(r1, false, false, VerifyPresentation::Blocking, t0 + Duration::from_secs(2));
        assert!(!outcome.passed);
        assert_eq!(outcome.round, 1);
        assert_eq!(follower_rx.borrow_and_update().unwrap(), outcome);
        assert_eq!(coord.snapshot(t0 + Duration::from_secs(2)).consecutive_failures, 1);

        // Extra duplicate failure reports for round #1 are ignored (round deduplication!)
        coord.record_round_failure(Some(1), t0 + Duration::from_secs(2));
        coord.record_round_failure(Some(1), t0 + Duration::from_secs(2));
        assert_eq!(coord.snapshot(t0 + Duration::from_secs(2)).consecutive_failures, 1);

        // 4. Two more distinct failed rounds (#2, #3) trigger 30s auto-verify cooldown
        for expected_round in 2..=3u64 {
            let t = t0 + Duration::from_secs(expected_round * 3);
            assert!(matches!(
                coord.join_or_start(VerifyPresentation::Blocking, t, false),
                VerifyJoin::Leader { round, .. } if round == expected_round
            ));
            coord.finish_flight(expected_round, false, false, VerifyPresentation::Blocking, t + Duration::from_secs(1));
        }

        let t_cool = t0 + Duration::from_secs(12);
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Blocking, t_cool, false),
            VerifyJoin::BlockedByCooldown { remain_ms, ineffective: false } if remain_ms > 20_000
        ));

        // 5. Explicit Manual click bypasses cooldown!
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Manual, t_cool, false),
            VerifyJoin::Leader { round: 4, .. }
        ));
        coord.finish_flight(4, true, false, VerifyPresentation::Manual, t_cool + Duration::from_secs(2));
        assert_eq!(coord.snapshot(t_cool + Duration::from_secs(2)).consecutive_failures, 0);

        // 6. Recent-pass coalescing within 5s for fresh callers
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Blocking, t_cool + Duration::from_secs(4), false),
            VerifyJoin::RecentPass { round: 4 }
        ));

        // 7. Ineffective clearance circuit breaker (60s) when replay after passed round STILL hits CF
        let breaker_ms = coord.record_ineffective_clearance(4, t_cool + Duration::from_secs(4));
        assert!(breaker_ms >= 59_000);
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Blocking, t_cool + Duration::from_secs(5), false),
            VerifyJoin::BlockedByCooldown { remain_ms, ineffective: true } if remain_ms >= 58_000
        ));
    }

    #[test]
    fn silent_abort_never_counts_as_user_failure() {
        let t0 = Instant::now();
        let mut coord = VerifyCoordinator::default();
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Silent, t0, false),
            VerifyJoin::Leader { round: 1, .. }
        ));
        coord.finish_flight(1, false, false, VerifyPresentation::Silent, t0 + Duration::from_secs(2));
        let snap = coord.snapshot(t0 + Duration::from_secs(2));
        assert_eq!(snap.consecutive_failures, 0);
        assert_eq!(snap.cooldown_remain_ms, 0);
        assert!(snap.silent_backoff_remain_ms >= 44_000);
        // Foreground Blocking request is NOT blocked by silent backoff!
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Blocking, t0 + Duration::from_secs(3), false),
            VerifyJoin::Leader { round: 2, .. }
        ));
    }

    #[test]
    fn retry_after_parser_handles_rfc7231_dates_ratelimit_reset_json_and_cn_en_text() {
        let now = 1_792_567_650i64; // 2026-10-21 07:27:30 GMT

        // 1. Numeric Retry-After
        assert_eq!(parse_retry_after_secs(Some("17"), None, "", now), Some(17));

        // 2. RFC 7231 HTTP-Date Retry-After (30s in the future)
        assert_eq!(
            parse_retry_after_secs(Some("Wed, 21 Oct 2026 07:28:00 GMT"), None, "", now),
            Some(30)
        );

        // 3. X-RateLimit-Reset (Unix epoch & relative)
        assert_eq!(
            parse_retry_after_secs(None, Some("1792567695"), "", now),
            Some(45)
        );
        assert_eq!(parse_retry_after_secs(None, Some("12"), "", now), Some(12));

        // 4. Discourse JSON extras.wait_seconds & extras.time_left
        assert_eq!(
            parse_retry_after_secs(None, None, r#"{"extras":{"wait_seconds":29}}"#, now),
            Some(29)
        );
        assert_eq!(
            parse_retry_after_secs(None, None, r#"{"extras":{"time_left":"18"}}"#, now),
            Some(18)
        );

        for (value, expected) in [("8.8", 9), ("5.07", 6), ("0.01", 1), (r#""6.67""#, 7)] {
            let body = format!(r#"{{"extras":{{"wait_seconds":{value}}}}}"#);
            assert_eq!(parse_retry_after_secs(None, None, &body, now), Some(expected));
        }

        // 5. Discourse Chinese & English error text
        assert_eq!(
            parse_retry_after_secs(None, None, r#"{"errors":["操作过快，请等待 2 分钟后再试"]}"#, now),
            Some(120)
        );
        assert_eq!(
            parse_retry_after_secs(None, None, r#"{"errors":["Please wait 45 seconds before trying again."]}"#, now),
            Some(45)
        );
    }

    #[test]
    fn adaptive_token_bucket_aimd_decreases_on_429_and_recovers_on_200() {
        let t0 = Instant::now();
        let mut pacer = AdaptiveTokenBucket::new(5.0, 3.4, 1.1, 3.8);
        assert!((pacer.current_rate() - 3.4).abs() < 1e-6);

        pacer.on_rate_limit(t0);
        assert!((pacer.current_rate() - 1.87).abs() < 0.05);
        // Burst drained on 429
        assert!(pacer.reserve(t0, 0.0) > Duration::from_millis(450));

        // Repeated 2xx smoothly recovers up to max ceiling
        for i in 1..=25 {
            pacer.on_success(t0 + Duration::from_secs(i));
        }
        assert!((pacer.current_rate() - 3.8).abs() < 1e-6);
    }

    #[tokio::test]
    async fn priority_gate_orders_writes_ahead_of_reads_and_handles_drop_cancellation() {
        let gate = Arc::new(PriorityGate::new(1, 1));
        let hold = gate.acquire(RequestPriority::Normal).await;

        let order = Arc::new(StdMutex::new(Vec::new()));

        let g_low = Arc::clone(&gate);
        let o_low = Arc::clone(&order);
        let t_low = tokio::spawn(async move {
            let _p = g_low.acquire(RequestPriority::Low).await;
            o_low.lock().unwrap().push("low");
        });

        let g_norm = Arc::clone(&gate);
        let o_norm = Arc::clone(&order);
        let t_norm = tokio::spawn(async move {
            let _p = g_norm.acquire(RequestPriority::Normal).await;
            o_norm.lock().unwrap().push("normal");
        });

        let g_high = Arc::clone(&gate);
        let o_high = Arc::clone(&order);
        let t_high = tokio::spawn(async move {
            let _p = g_high.acquire(RequestPriority::High).await;
            o_high.lock().unwrap().push("high");
        });

        // Also spawn a waiter and cancel it immediately to verify zero permit leak
        let g_cancel = Arc::clone(&gate);
        let t_cancel = tokio::spawn(async move {
            let _p = g_cancel.acquire(RequestPriority::High).await;
        });
        tokio::time::sleep(Duration::from_millis(25)).await;
        t_cancel.abort();
        let _ = t_cancel.await;

        drop(hold);
        let _ = tokio::join!(t_high, t_norm, t_low);

        assert_eq!(*order.lock().unwrap(), vec!["high", "normal", "low"]);
        assert_eq!(gate.stats(), (0, 0));
    }

    #[test]
    fn attempt_budget_restricts_transient_retries_to_idempotent_methods() {
        let mut get_budget = AttemptBudget::for_request(true);
        assert_eq!(get_budget.try_consume_transient(), Some(0));
        assert_eq!(get_budget.try_consume_transient(), Some(1));
        assert_eq!(get_budget.try_consume_transient(), None);
        assert!(get_budget.try_consume_cf());
        assert!(!get_budget.try_consume_cf());

        let mut post_budget = AttemptBudget::for_request(false);
        assert_eq!(post_budget.try_consume_transient(), None);
        assert!(post_budget.try_consume_cf());
        assert!(!post_budget.try_consume_cf());

        assert!(is_transient_retryable_status(502, false));
        assert!(is_transient_retryable_status(503, false));
        assert!(!is_transient_retryable_status(503, true));
        assert!(!is_transient_retryable_status(500, false));
        assert!(transient_backoff_ms(0, 0.5) >= 500 && transient_backoff_ms(0, 0.5) <= 600);
    }

    #[test]
    fn verify_presentation_4_tier_monotonic_silent_pill_blocking_manual() {
        let t0 = Instant::now();
        let mut coord = VerifyCoordinator::default();
        assert!(VerifyPresentation::Silent < VerifyPresentation::Pill);
        assert!(VerifyPresentation::Pill < VerifyPresentation::Blocking);
        assert!(VerifyPresentation::Blocking < VerifyPresentation::Manual);
        assert!(!VerifyPresentation::Silent.allows_panel_ui());
        assert!(!VerifyPresentation::Pill.allows_panel_ui());
        assert!(VerifyPresentation::Pill.allows_pill_ui());
        assert!(VerifyPresentation::Blocking.allows_panel_ui());
        assert!(VerifyPresentation::Manual.allows_panel_ui());

        let (r1, pres1, _) = match coord.join_or_start(VerifyPresentation::Silent, t0, false) {
            VerifyJoin::Leader { round, presentation, escalate_notify, .. } => (round, presentation, escalate_notify),
            _ => panic!("expected leader"),
        };
        let _ = coord.join_or_start(VerifyPresentation::Pill, t0 + Duration::from_millis(20), false);
        assert_eq!(VerifyPresentation::from_u8(pres1.load(Ordering::SeqCst)), VerifyPresentation::Pill);
        // Joining with Silent must NEVER downgrade Pill
        let _ = coord.join_or_start(VerifyPresentation::Silent, t0 + Duration::from_millis(30), false);
        assert_eq!(VerifyPresentation::from_u8(pres1.load(Ordering::SeqCst)), VerifyPresentation::Pill);
        let _ = coord.join_or_start(VerifyPresentation::Blocking, t0 + Duration::from_millis(40), false);
        assert_eq!(VerifyPresentation::from_u8(pres1.load(Ordering::SeqCst)), VerifyPresentation::Blocking);
        coord.finish_flight(r1, true, false, VerifyPresentation::Blocking, t0 + Duration::from_secs(1));
    }

    #[test]
    fn api_challenge_429_backoff_coalesces_hits_and_resets_after_healthy_response() {
        let mut classifier = Cf429AdaptiveClassifier::default();
        let now = Instant::now();
        let first_deadline = now + Duration::from_secs(30);
        assert_eq!(classifier.backoff_until(now), first_deadline);
        assert_eq!(classifier.backoff_until(now + Duration::from_secs(29)), first_deadline);
        assert_eq!(classifier.consecutive_hits(), 1);
        assert_eq!(classifier.backoff_until(first_deadline), first_deadline + Duration::from_secs(60));
        assert_eq!(classifier.consecutive_hits(), 2);
        classifier.note_healthy_2xx();
        assert_eq!(classifier.backoff_until(first_deadline), first_deadline + Duration::from_secs(30));
    }

    #[test]
    fn p1_call_deadline_pauses_during_cf_interaction_and_enforces_budget() {
        let t0 = Instant::now();
        let mut dl = CallDeadline::new(Duration::from_secs(28), t0);
        assert!(!dl.is_expired(t0 + Duration::from_secs(10)));
        assert_eq!(dl.remaining_ms(t0 + Duration::from_secs(10)), 18_000);

        // User enters Cloudflare Turnstile checkbox for 25 seconds -> clock pauses!
        dl.pause(t0 + Duration::from_secs(10));
        assert!(!dl.is_expired(t0 + Duration::from_secs(35)));
        dl.resume(t0 + Duration::from_secs(35));

        // After resuming, the original 18s budget is still intact!
        assert_eq!(dl.remaining_ms(t0 + Duration::from_secs(35)), 18_000);
        assert!(!dl.is_expired(t0 + Duration::from_secs(50)));
        assert!(dl.is_expired(t0 + Duration::from_secs(54)));
    }

    #[test]
    fn p1_csrf_cooldown_logout_exemption_and_idle_near_expiry_refresh() {
        let t0 = Instant::now();
        let mut csrf = CsrfFailureCooldown::default();
        assert!(!csrf.is_in_cooldown(t0));
        csrf.record_failure(t0);
        assert!(csrf.is_in_cooldown(t0 + Duration::from_secs(10)));
        assert!(!csrf.is_in_cooldown(t0 + Duration::from_secs(31)));
        csrf.record_failure(t0 + Duration::from_secs(40));
        csrf.clear();
        assert!(!csrf.is_in_cooldown(t0 + Duration::from_secs(41)));

        // Logout DELETE /session/:u and temporary QR key self-revoke must be exempt from 401/403 session self-heal!
        assert!(is_logout_exempt_from_session_recovery("DELETE", "https://linux.do/session/jedilus"));
        assert!(is_logout_exempt_from_session_recovery("delete", "https://linux.do/session/alice.json"));
        assert!(is_logout_exempt_from_session_recovery("POST", "https://linux.do/user-api-key/revoke.json"));
        assert!(!is_logout_exempt_from_session_recovery("POST", "https://linux.do/user-api-key.json"));
        assert!(!is_logout_exempt_from_session_recovery("GET", "https://linux.do/session/current.json"));
        assert!(!is_logout_exempt_from_session_recovery("POST", "https://linux.do/posts.json"));

        // Zero-resident idle near-expiry silent refresh (>= 10.5h, idle fg == 0, not verifying)
        assert!(!should_trigger_near_expiry_silent_refresh(Some(36_000), 0, false));
        assert!(!should_trigger_near_expiry_silent_refresh(Some(38_500), 1, false));
        assert!(!should_trigger_near_expiry_silent_refresh(Some(38_500), 0, true));
        assert!(should_trigger_near_expiry_silent_refresh(Some(38_500), 0, false));
    }

    #[test]
    fn foreground_post_creation_has_room_for_a_slow_receipt_within_the_write_deadline() {
        let spec = POST_CREATION_TIMEOUTS;
        let now = Instant::now();
        assert!(spec.fetch_timeout_ms > compute_bridge_timeouts(false, false, false).fetch_timeout_ms);
        assert!(spec.js_hard_cap_ms >= spec.csrf_timeout_ms + spec.fetch_timeout_ms);
        assert!(spec.rust_ipc_timeout_secs * 1000 >= spec.js_hard_cap_ms + 5_000);
        assert!(CallDeadline::for_request(false, false, now).remaining_ms(now) > spec.rust_ipc_timeout_secs * 1000);
    }

    #[test]
    fn bridge_timeouts_and_call_deadlines_never_invert_across_all_lanes() {
        let now = Instant::now();
        let cases = [
            (true, true, false),   // background read
            (false, true, false),  // background write (mark-read, drafts)
            (false, true, true),   // timings telemetry
            (true, false, false),  // foreground read
            (false, false, false), // foreground write
        ];
        for (is_read, is_bg, is_timings) in cases {
            let spec = compute_bridge_timeouts(is_read, is_bg, is_timings);
            assert!(
                spec.js_hard_cap_ms >= spec.fetch_timeout_ms + spec.csrf_timeout_ms,
                "JS hard cap must cover CSRF + primary fetch for ({is_read}, {is_bg}, {is_timings}): {spec:?}"
            );
            assert!(
                spec.rust_ipc_timeout_secs * 1000 >= spec.js_hard_cap_ms + 5_000,
                "Rust IPC timeout must exceed JS hard cap by >= 5s for ({is_read}, {is_bg}, {is_timings}): {spec:?}"
            );
            let dl = CallDeadline::for_request(is_read, is_bg, now);
            assert!(
                dl.remaining_ms(now) > spec.rust_ipc_timeout_secs * 1000,
                "CallDeadline ({}) must exceed Rust IPC timeout ({}ms) for ({is_read}, {is_bg}, {is_timings})",
                dl.remaining_ms(now),
                spec.rust_ipc_timeout_secs * 1000
            );
        }
    }

    #[test]
    fn evaluate_verify_outcome_blocks_stale_unchallenged_404_whitewashing() {
        let mut auth = CfClearanceAuthority::default();
        auth.confirm_healthy("cf_stale", 1_700_000_000_000);
        auth.note_challenged(Some("cf_stale"));

        let mut baseline = std::collections::HashSet::new();
        baseline.insert("cf_stale".to_string());

        // 1. `/challenge` hits Discourse 404 without rotating `cf_stale` -> MUST be StaleUnchallenged404!
        assert_eq!(
            auth.evaluate_verify_outcome(&baseline, &["cf_stale".to_string()], true, true),
            VerifyTicketOutcome::StaleUnchallenged404
        );
        // `cf_stale` remains marked challenged (never washed clean!)
        assert!(auth.is_challenged("cf_stale"));

        // 2. `/challenge` mints fresh `cf_fresh` -> Rotated!
        assert_eq!(
            auth.evaluate_verify_outcome(
                &baseline,
                &["cf_stale".to_string(), "cf_fresh".to_string()],
                true,
                true
            ),
            VerifyTicketOutcome::Rotated
        );

        // 3. Unchallenged prewarm with healthy existing `cf_valid` -> ExistingValid!
        let mut healthy_auth = CfClearanceAuthority::default();
        healthy_auth.confirm_healthy("cf_valid", 1_700_000_000_000);
        let mut healthy_base = std::collections::HashSet::new();
        healthy_base.insert("cf_valid".to_string());
        assert_eq!(
            healthy_auth.evaluate_verify_outcome(&healthy_base, &["cf_valid".to_string()], false, true),
            VerifyTicketOutcome::ExistingValid
        );

        // 4. Empty cookie store -> Absent!
        assert_eq!(
            healthy_auth.evaluate_verify_outcome(&healthy_base, &[], false, true),
            VerifyTicketOutcome::Absent
        );
    }

    #[test]
    fn background_challenge_tracker_isolates_write_streaks_from_get_200() {
        let t0 = Instant::now();
        let mut tr = BackgroundChallengeTracker::default();

        // 1. Concurrent background GET challenges within 5s deduplicate into 1 wave
        assert!(!tr.note_background_challenge(false, t0));
        assert!(!tr.note_background_challenge(false, t0 + Duration::from_secs(2)));
        assert_eq!(tr.read_waves(), 1);
        assert!(!tr.note_background_challenge(false, t0 + Duration::from_secs(6)));
        assert_eq!(tr.read_waves(), 2);
        assert!(tr.note_background_challenge(false, t0 + Duration::from_secs(12)));
        assert_eq!(tr.read_waves(), 3);

        // Foreground GET 200 clears read waves
        tr.note_healthy_response(false);
        assert_eq!(tr.read_waves(), 0);

        // 2. Background write challenges (`POST /drafts.json`, `PUT /notifications/mark-read.json`):
        //    1st hit stays quiet; 2nd hit escalates; interleaved `GET 200` MUST NOT clear `consecutive_write_hits`!
        assert!(!tr.note_background_challenge(true, t0 + Duration::from_secs(15)));
        assert_eq!(tr.consecutive_write_hits(), 1);
        tr.note_healthy_response(false); // Foreground GET /t/123.json -> 200 OK
        assert!(tr.has_unresolved_write_challenges());
        assert_eq!(tr.consecutive_write_hits(), 1);

        // Next background write 403 immediately escalates (`consecutive_write_hits == 2`)!
        assert!(tr.note_background_challenge(true, t0 + Duration::from_secs(18)));
        assert_eq!(tr.consecutive_write_hits(), 2);

        // Only a healthy write 2xx (or explicit verification reset) clears `consecutive_write_hits`!
        tr.note_healthy_response(true);
        assert!(!tr.has_unresolved_write_challenges());
        assert_eq!(tr.consecutive_write_hits(), 0);
    }

    #[test]
    fn abandoned_flight_and_guard_drop_never_arm_backoff_or_penalize_failures() {
        let t0 = Instant::now();
        let coord = Arc::new(StdMutex::new(VerifyCoordinator::default()));

        // 1. Silent prewarm abandoned (e.g. unchallenged 404 with zero cf_clearance) -> 0 silent backoff!
        let (r1, p1) = match coord.lock().unwrap().join_or_start(VerifyPresentation::Silent, t0, false) {
            VerifyJoin::Leader { round, presentation, .. } => (round, presentation),
            _ => panic!("expected leader"),
        };
        let guard1 = VerifyFlightGuard::new(Arc::clone(&coord), r1, p1);
        let out1 = guard1.abandon(t0 + Duration::from_secs(1));
        assert!(!out1.passed);
        let snap1 = coord.lock().unwrap().snapshot(t0 + Duration::from_secs(1));
        assert!(!snap1.active);
        assert_eq!(snap1.consecutive_failures, 0);
        assert_eq!(snap1.silent_backoff_remain_ms, 0);

        // 2. Blocking leader dropped mid-flight -> followers wake up cleanly and `consecutive_failures` stays 0!
        let (r2, p2) = match coord.lock().unwrap().join_or_start(VerifyPresentation::Blocking, t0 + Duration::from_secs(2), false) {
            VerifyJoin::Leader { round, presentation, .. } => (round, presentation),
            _ => panic!("expected leader"),
        };
        let mut follower_rx = match coord.lock().unwrap().join_or_start(VerifyPresentation::Blocking, t0 + Duration::from_secs(2), false) {
            VerifyJoin::Follower { rx, .. } => rx,
            _ => panic!("expected follower"),
        };
        {
            let _guard2 = VerifyFlightGuard::new(Arc::clone(&coord), r2, p2);
            // `_guard2` dropped here without `.complete(...)`
        }
        let follower_out = follower_rx.borrow_and_update().expect("follower must receive outcome on drop");
        assert!(!follower_out.passed);
        let snap2 = coord.lock().unwrap().snapshot(t0 + Duration::from_secs(3));
        assert!(!snap2.active);
        assert_eq!(snap2.consecutive_failures, 0);
        assert_eq!(snap2.cooldown_remain_ms, 0);
    }

    #[test]
    fn rejected_replay_stops_once_and_read_success_preserves_a_blocked_write() {
        let t0 = Instant::now();
        let coord = Arc::new(StdMutex::new(VerifyCoordinator::default()));

        // Round 1 passes initial verification
        let (r1, p1) = match coord.lock().unwrap().join_or_start_with_context(
            VerifyPresentation::Blocking,
            t0,
            false,
            true,
            "net_sig_v1",
        ) {
            VerifyJoin::Leader {
                round,
                presentation,
                ..
            } => (round, presentation),
            _ => panic!("expected round 1 leader"),
        };
        let out1 = VerifyFlightGuard::new(Arc::clone(&coord), r1, p1)
            .complete(true, t0 + Duration::from_secs(1));
        assert!(out1.passed);

        {
            let mut c = coord.lock().unwrap();
            c.note_write_challenge();
            assert_eq!(c.record_ineffective_clearance(r1, t0 + Duration::from_secs(2)), 60_000);
            assert_eq!(c.record_ineffective_clearance(r1, t0 + Duration::from_secs(6)), 56_000);
            assert!(!c.finish_flight(r1, true, false, VerifyPresentation::Blocking, t0 + Duration::from_secs(7)).passed);
            c.note_healthy_response(false, false);
            let snapshot = c.snapshot(t0 + Duration::from_secs(10));
            assert_eq!(snapshot.cooldown_remain_ms, 52_000);
            assert!(snapshot.unresolved_write_challenge);
        }

        // A genuine healthy write 2xx clears the unresolved write challenge and breaker cleanly
        coord.lock().unwrap().note_healthy_response(true, false);
        let snap_healed = coord.lock().unwrap().snapshot(t0 + Duration::from_secs(11));
        assert!(!snap_healed.unresolved_write_challenge);
        assert_eq!(snap_healed.ineffective_strikes, 0);
        assert_eq!(snap_healed.cooldown_remain_ms, 0);
    }

    #[test]
    fn explicit_confirmation_during_backoff_only_resolves_the_same_read() {
        let mut c = Cf429AdaptiveClassifier::default();
        let now = Instant::now();
        c.for_operation(now, Some(1), false);
        let early = now + Duration::from_secs(1);
        assert!(!c.confirm(Some(1), early));
        assert!(!c.confirm_read(Some(2), early, true));
        assert!(c.confirm_read(Some(1), early, true));
        assert_eq!(c.consecutive_hits(), 0);
    }

    #[test]
    fn only_the_same_manually_retried_read_escalates() {
        let mut c = Cf429AdaptiveClassifier::default();
        let now = Instant::now();
        let first = c.for_operation(now, Some(1), false);
        assert_eq!(c.session_hits(), 1);
        assert!(!c.confirm(Some(2), first));
        let second = c.for_operation(first, Some(1), true);
        assert_eq!(c.session_hits(), 2);
        assert_eq!(second - first, Duration::from_secs(60));
        assert_eq!(c.for_operation(second, Some(2), true) - second, Duration::from_secs(30));
        assert_eq!(c.session_hits(), 3);
        let third = second + Duration::from_secs(30);
        assert_eq!(c.for_operation(third, Some(2), false) - third, Duration::from_secs(30));
        assert_eq!(c.session_hits(), 4);
        assert!(c.confirm_read(Some(2), third + Duration::from_secs(30), false));
        assert_eq!(c.session_hits(), 0);
    }

    #[test]
    fn cf429_session_hits_counts_within_backoff_window() {
        let mut c = Cf429AdaptiveClassifier::default();
        let now = Instant::now();
        let first = c.for_operation(now, Some(10), false);
        assert_eq!(c.session_hits(), 1);
        let second = c.for_operation(now + Duration::from_secs(2), Some(20), false);
        assert_eq!(second, first);
        assert_eq!(c.consecutive_hits(), 1);
        assert_eq!(c.session_hits(), 2);
    }

    #[test]
    fn user_dismiss_snoozes_ordinary_requests_until_network_switch_or_explicit_retry() {
        let t0 = Instant::now();
        let coord = Arc::new(StdMutex::new(VerifyCoordinator::default()));

        coord.lock().unwrap().record_user_dismiss("wifi_office", t0);
        assert!(
            coord
                .lock()
                .unwrap()
                .is_user_dismiss_snoozed("wifi_office", t0 + Duration::from_secs(30))
                .unwrap_or(0)
                >= 149_000
        );

        // Background escalation and ordinary foreground requests stay snoozed.
        assert!(matches!(
            coord.lock().unwrap().join_or_start_with_context(
                VerifyPresentation::Proactive,
                t0 + Duration::from_secs(30),
                false,
                false,
                "wifi_office",
            ),
            VerifyJoin::BlockedByCooldown {
                ineffective: false,
                ..
            }
        ));
        assert!(matches!(
            coord.lock().unwrap().join_or_start_with_context(
                VerifyPresentation::Blocking,
                t0 + Duration::from_secs(31),
                false,
                false,
                "wifi_office",
            ),
            VerifyJoin::BlockedByCooldown {
                ineffective: false,
                ..
            }
        ));

        // An explicit foreground retry may open the window again.
        let (rw, pw) = match coord.lock().unwrap().join_or_start_with_context(
            VerifyPresentation::Blocking,
            t0 + Duration::from_secs(32),
            false,
            true,
            "wifi_office",
        ) {
            VerifyJoin::Leader {
                round,
                presentation,
                ..
            } => (round, presentation),
            _ => panic!("explicit retry must bypass user-dismiss snooze"),
        };
        let _ = VerifyFlightGuard::new(Arc::clone(&coord), rw, pw)
            .abandon(t0 + Duration::from_secs(33));

        // Manual verify click (`VerifyPresentation::Manual`) also bypasses snooze anytime
        let (rm, pm) = match coord.lock().unwrap().join_or_start_with_context(
            VerifyPresentation::Manual,
            t0 + Duration::from_secs(34),
            false,
            false,
            "wifi_office",
        ) {
            VerifyJoin::Leader {
                round,
                presentation,
                ..
            } => (round, presentation),
            _ => panic!("manual verify click must bypass user-dismiss snooze"),
        };
        let _ = VerifyFlightGuard::new(Arc::clone(&coord), rm, pm)
            .abandon(t0 + Duration::from_secs(35));

        // Switching network route (`"hotspot_5g" != "wifi_office"`) automatically clears the 180s snooze!
        assert!(coord
            .lock()
            .unwrap()
            .is_user_dismiss_snoozed("hotspot_5g", t0 + Duration::from_secs(40))
            .is_none());
        let (rp, pp) = match coord.lock().unwrap().join_or_start_with_context(
            VerifyPresentation::Proactive,
            t0 + Duration::from_secs(40),
            false,
            false,
            "hotspot_5g",
        ) {
            VerifyJoin::Leader {
                round,
                presentation,
                ..
            } => (round, presentation),
            _ => panic!("proactive check must run immediately after network switch"),
        };
        let _ = VerifyFlightGuard::new(Arc::clone(&coord), rp, pp)
            .abandon(t0 + Duration::from_secs(41));
    }

    #[test]
    fn proactive_presentation_and_cold_background_write_immediate_escalation() {
        assert!(VerifyPresentation::Silent < VerifyPresentation::Pill);
        assert!(VerifyPresentation::Pill < VerifyPresentation::Proactive);
        assert!(VerifyPresentation::Proactive < VerifyPresentation::Blocking);
        assert!(VerifyPresentation::Blocking < VerifyPresentation::Manual);
        assert!(!VerifyPresentation::Proactive.allows_pill_ui());
        assert!(!VerifyPresentation::Proactive.allows_panel_ui());

        let t0 = Instant::now();
        let mut cold_tr = BackgroundChallengeTracker::default();
        // When no healthy incumbent clearance exists, 1st background write challenge escalates immediately
        assert!(cold_tr.note_background_challenge_with_health(true, false, t0));

        let mut warm_tr = BackgroundChallengeTracker::default();
        // When a healthy incumbent exists, 1st transient background write stays quiet, 2nd escalates
        assert!(!warm_tr.note_background_challenge_with_health(true, true, t0));
        assert!(warm_tr.note_background_challenge_with_health(
            true,
            true,
            t0 + Duration::from_secs(3)
        ));
    }

    #[test]
    fn background_challenge_tracker_isolates_telemetry_and_resets_after_stale_window() {
        let t0 = Instant::now();
        let mut tr = BackgroundChallengeTracker::default();
        // Repeated `/message-bus/` POST telemetry challenges NEVER escalate or set unresolved writes
        for i in 0..5u64 {
            assert!(!tr.note_background_challenge_classified(
                true,
                true,
                true,
                t0 + Duration::from_secs(i * 10)
            ));
        }
        assert_eq!(tr.consecutive_write_hits(), 0);
        assert!(!tr.has_unresolved_write_challenges());

        // 1st real background write stays quiet; intervening telemetry polls MUST NOT refresh the
        // stale anchor (`last_hit_at`), so a 2nd write after >30m still resets to 1 (stays quiet).
        assert!(!tr.note_background_challenge_classified(true, true, false, t0));
        assert_eq!(tr.consecutive_write_hits(), 1);
        assert!(!tr.note_background_challenge_classified(
            true,
            true,
            true,
            t0 + Duration::from_secs(20 * 60)
        ));
        assert!(!tr.note_background_challenge_classified(
            true,
            true,
            false,
            t0 + BG_CHALLENGE_STALE_RESET_WINDOW + Duration::from_secs(1)
        ));
        assert_eq!(tr.consecutive_write_hits(), 1);
    }

    #[test]
    fn cf_authority_soft_429_rehabilitates_on_2xx_while_hard_challenge_never_does() {
        let mut auth = CfClearanceAuthority::default();
        let issued_ms = 1_700_000_000_000u64;
        auth.confirm_healthy("cf_ticket_1", issued_ms);

        // Soft 429 marks ticket challenged (so manual verify can purge it) but NOT hard-challenged
        auth.note_challenged_soft_429(Some("cf_ticket_1"));
        assert!(auth.is_challenged("cf_ticket_1"));
        assert!(!auth.is_hard_challenged("cf_ticket_1"));
        assert!(!auth.has_healthy_incumbent());

        // Subsequent healthy foreground 2xx rehabilitates it and preserves original issue timestamp
        assert!(auth.rehabilitate_soft_429_if_confirmed(
            Some("cf_ticket_1"),
            issued_ms + 60_000
        ));
        assert!(!auth.is_challenged("cf_ticket_1"));
        assert!(auth.has_healthy_incumbent());
        assert_eq!(auth.updated_at_ms, issued_ms);

        // Hard challenge (403/503) MUST NEVER rehabilitate on 2xx; empty healthy value also refuses
        assert!(!auth.rehabilitate_soft_429_if_confirmed(None, issued_ms + 90_000));
        auth.note_challenged(Some("cf_ticket_1"));
        assert!(auth.is_hard_challenged("cf_ticket_1"));
        assert!(!auth.rehabilitate_soft_429_if_confirmed(
            Some("cf_ticket_1"),
            issued_ms + 120_000
        ));
        assert!(auth.is_challenged("cf_ticket_1"));
        assert!(!auth.has_healthy_incumbent());

        // Four subsequent soft-429 tickets MUST NOT evict the earlier hard-challenge marker,
        // while an unrelated soft-429 ticket (`cf_soft_5`) CAN still rehabilitate on its own 2xx
        // without un-marking `cf_ticket_1`.
        for idx in 2..=5 {
            auth.note_challenged_soft_429(Some(&format!("cf_soft_{idx}")));
        }
        assert!(auth.is_hard_challenged("cf_ticket_1"));
        assert!(auth.is_challenged("cf_ticket_1"));
        assert!(!auth.rehabilitate_soft_429_if_confirmed(
            Some("cf_ticket_1"),
            issued_ms + 180_000
        ));
        assert!(auth.rehabilitate_soft_429_if_confirmed(
            Some("cf_soft_5"),
            issued_ms + 180_000
        ));
        assert!(auth.is_hard_challenged("cf_ticket_1"));
        assert!(auth.is_challenged("cf_ticket_1"));
        assert!(!auth.is_challenged("cf_soft_5"));

        // Rehabilitating an older soft-429 ticket MUST NOT roll back a newer healthy incumbent
        // or its timestamp.
        auth.confirm_healthy("cf_newer_healthy", issued_ms + 240_000);
        assert!(auth.rehabilitate_soft_429_if_confirmed(
            Some("cf_soft_4"),
            issued_ms + 250_000
        ));
        assert!(!auth.is_challenged("cf_soft_4"));
        assert_eq!(auth.incumbent.as_deref(), Some("cf_newer_healthy"));
        assert_eq!(auth.updated_at_ms, issued_ms + 240_000);
    }

    #[test]
    fn force_refresh_clamps_non_manual_and_preserves_session_cookies() {
        // Invariant 1: strictly Manual-only & non-sticky
        assert!(!effective_force_refresh(VerifyPresentation::Silent, true));
        assert!(!effective_force_refresh(VerifyPresentation::Pill, true));
        assert!(!effective_force_refresh(VerifyPresentation::Proactive, true));
        assert!(!effective_force_refresh(VerifyPresentation::Blocking, true));
        assert!(!effective_force_refresh(VerifyPresentation::Manual, false));
        assert!(effective_force_refresh(VerifyPresentation::Manual, true));

        // `_t`, `_forum_session`, and Cloudflare bot-management cookies (`__cf_bm`, `_cfuvid`, `cf_chl_rc_*`)
        // MUST NEVER be touched when purging stale `cf_clearance`
        let raw = "_t=secret_login_token; cf_clearance=old_cf_123; __cf_bm=bm_abc; _cfuvid=uv_1; cf_chl_rc_m=1; _forum_session=sess_xyz";
        let stripped = strip_cf_cookies_preserving_session(raw);
        assert_eq!(
            stripped,
            "_t=secret_login_token; __cf_bm=bm_abc; _cfuvid=uv_1; cf_chl_rc_m=1; _forum_session=sess_xyz"
        );
        assert!(stripped.contains("_t=secret_login_token"));
        assert!(stripped.contains("_forum_session=sess_xyz"));
        assert!(stripped.contains("__cf_bm=bm_abc"));
        assert!(!stripped.contains("cf_clearance="));
    }

    #[test]
    fn user_dismiss_during_manual_force_refresh_arms_snooze_and_blocks_auto_reopen() {
        let t0 = Instant::now();
        let coord = Arc::new(StdMutex::new(VerifyCoordinator::default()));

        // User starts manual force-refresh verify
        let (round, pres) = match coord.lock().unwrap().join_or_start_with_context(
            VerifyPresentation::Manual,
            t0,
            false,
            false,
            "net_sig_home",
        ) {
            VerifyJoin::Leader {
                round,
                presentation,
                ..
            } => (round, presentation),
            _ => panic!("manual force refresh must start as leader"),
        };
        assert!(effective_force_refresh(VerifyPresentation::Manual, true));

        // User closes `×` -> UserDismissed records 180s snooze and abandons flight cleanly
        let snooze_ms = coord
            .lock()
            .unwrap()
            .record_user_dismiss("net_sig_home", t0 + Duration::from_secs(2));
        assert_eq!(snooze_ms, VERIFY_USER_DISMISS_SNOOZE_SECS * 1000);
        let out = VerifyFlightGuard::new(Arc::clone(&coord), round, pres)
            .abandon(t0 + Duration::from_secs(2));
        assert!(!out.passed);

        // Subsequent Proactive / Blocking auto-triggers MUST NOT auto-reopen during snooze!
        let auto_join = coord.lock().unwrap().join_or_start_with_context(
            VerifyPresentation::Blocking,
            t0 + Duration::from_secs(10),
            false,
            false,
            "net_sig_home",
        );
        assert!(matches!(auto_join, VerifyJoin::BlockedByCooldown { .. }));

        // Only explicit Manual user click clears snooze and can start a new round
        let manual_again = coord.lock().unwrap().join_or_start_with_context(
            VerifyPresentation::Manual,
            t0 + Duration::from_secs(15),
            false,
            false,
            "net_sig_home",
        );
        assert!(matches!(manual_again, VerifyJoin::Leader { .. }));
    }

    #[test]
    fn simultaneous_reservations_stagger_only_the_queued_tail() {
        let now = Instant::now();
        let mut pacer = SlidingWindowPacer::new(6, Duration::from_secs(3));
        let delays: Vec<_> = (0..15).map(|_| pacer.reserve(now).as_millis()).collect();
        assert_eq!(&delays[..6], &[0; 6]);
        assert_eq!(&delays[6..9], &[3000, 3100, 3200]);
        assert!(delays[6..].windows(2).all(|w| w[1] - w[0] >= 100));
        assert!(delays.windows(7).all(|w| w[6] - w[0] >= 3000));
        pacer.reset();
        for _ in 0..6 {
            assert_eq!(pacer.reserve(now), Duration::ZERO);
        }
        assert_eq!(pacer.reserve(now), Duration::from_secs(3));
        assert_eq!(
            pacer.reserve(now + Duration::from_secs(3)),
            Duration::from_millis(100)
        );
        assert_eq!(pacer.reserve(now + Duration::from_secs(7)), Duration::ZERO);
    }

    #[test]
    fn sliding_window_pacer_enforces_6_per_3s_ceiling_with_zero_initial_lag() {
        let t0 = Instant::now();
        let mut pacer = SlidingWindowPacer::new(6, Duration::from_secs(3));
        for i in 0..6 {
            assert_eq!(
                pacer.reserve(t0 + Duration::from_millis(i * 100)),
                Duration::ZERO,
                "First 6 requests within 3s must pass with zero lag"
            );
        }
        assert_eq!(
            pacer.reserve(t0 + Duration::from_millis(600)),
            Duration::from_millis(2_400),
            "7th request at +600ms must wait until +3000ms"
        );
        assert_eq!(
            pacer.reserve(t0 + Duration::from_millis(600)),
            Duration::from_millis(2_500),
            "8th concurrent request at +600ms must stagger to +3100ms"
        );
        assert_eq!(
            pacer.reserve(t0 + Duration::from_millis(7_000)),
            Duration::ZERO
        );
    }

    #[test]
    fn non_force_absent_ticket_requires_csrf_200_and_freshly_rotated_30s_guard_matches_mobile() {
        let mut auth = CfClearanceAuthority::default();
        // Cold-boot / select_winner must NOT mark a cookie as freshly rotated in active verify
        auth.select_winner(&[("cf_cold_seed".to_string(), false)], true, 10_000);
        assert!(
            !auth.is_freshly_rotated_within("cf_cold_seed", 30_000, 12_000),
            "Cold-boot seeding must not trigger 30s active-verify rotation guard"
        );

        auth.note_verify_rotated("cf_live_rot", 20_000);
        assert!(auth.is_freshly_rotated_within("cf_live_rot", 30_000, 22_500));
        assert!(!auth.is_freshly_rotated_within("cf_live_rot", 30_000, 55_000));

        // Challenging the ticket immediately revokes 30s rotation protection
        auth.note_challenged(Some("cf_live_rot"));
        assert!(!auth.is_freshly_rotated_within("cf_live_rot", 30_000, 23_000));
    }

    #[test]
    fn rt_bootstrap_policy_skips_when_cookie_present_and_enforces_exponential_backoff() {
        let mut rt = DiscourseRtBootstrapState::default();
        assert!(!rt.should_run(10_000, false, Some("tok_a"), false, false));
        // When `_rt` is already present in WebView store on cold boot, seed baseline with 0 network scrapes
        assert!(!rt.should_run(10_000, true, Some("tok_a"), true, false));
        assert!(!rt.should_run(60_000, true, Some("tok_a"), true, false));

        // Missing `_rt` triggers bootstrap
        assert!(rt.should_run(70_000, true, Some("tok_a"), false, false));
        rt.record_outcome(false, Some(403), Some("discover"), None, Some("tok_a"), 70_000);
        assert_eq!(rt.effective_failure_cooldown_ms(), 45_000);
        // Suppressed during 45s failure cooldown unless forced
        assert!(!rt.should_run(90_000, true, Some("tok_a"), false, false));
        assert!(rt.should_run(90_000, true, Some("tok_a"), false, true));
        // Success resets streak and caches digested plugin URL
        rt.record_outcome(
            true,
            Some(200),
            Some("post"),
            Some("https://linux.do/assets/plugins/fp.digested.js"),
            Some("tok_a"),
            90_500,
        );
        assert_eq!(rt.failure_streak, 0);
        assert_eq!(
            rt.last_matched_plugin_url.as_deref(),
            Some("https://linux.do/assets/plugins/fp.digested.js")
        );
    }

    #[test]
    fn leaving_nonce_guard_holds_across_old_404_dom_and_passive_manual_penetrates_ineffective_cooldown() {
        // 1. Even when old `/challenge` 404 DOM is still mounted on Windows/Linux (`origin404=true`),
        // matching `leavingNonce` holds the loop until the new navigation commits or 10s safety cap expires.
        assert_eq!(
            evaluate_leaving_nonce_guard("nav_1", Some("nav_1"), true, 220, 10_000),
            (true, false)
        );
        assert_eq!(
            evaluate_leaving_nonce_guard("nav_1", Some(""), true, 440, 10_000),
            (false, true)
        );
        assert_eq!(
            evaluate_leaving_nonce_guard("nav_1", None, false, 220, 10_000),
            (false, false)
        );
        assert_eq!(
            evaluate_leaving_nonce_guard("nav_1", Some("nav_1"), true, 10_000, 10_000),
            (false, true)
        );

        // 2. Gap 3c + 30..60s passive recovery window:
        // Suppose round 1 rotated `cf_rot_1` (not blacklisted in `CfClearanceAuthority`), then single-endpoint
        // replay entered 60s `ineffective_clearance` cooldown.
        let t0 = Instant::now();
        let mut coord = VerifyCoordinator::default();
        let join1 = coord.join_or_start(VerifyPresentation::Blocking, t0, false);
        let round1 = match join1 {
            VerifyJoin::Leader { round, .. } => round,
            _ => panic!("expected Leader"),
        };
        coord.finish_flight(round1, true, false, VerifyPresentation::Blocking, t0 + Duration::from_secs(1));
        let cool_ms = coord.record_ineffective_clearance(round1, t0 + Duration::from_secs(2));
        assert_eq!(cool_ms, 60_000);
        assert!(coord.snapshot(t0 + Duration::from_secs(35)).cooldown_is_ineffective);

        // Auto foreground Blocking verify is suppressed during 60s cooldown:
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Blocking, t0 + Duration::from_secs(35), false),
            VerifyJoin::BlockedByCooldown { ineffective: true, .. }
        ));
        // Passive manual recovery click (`SideRail` shield / pill -> `VerifyPresentation::Manual`, `force_refresh = false`)
        // penetrates the 60s cooldown immediately:
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Manual, t0 + Duration::from_secs(35), false),
            VerifyJoin::Leader { .. }
        ));

        // At t=+35s (after 30s rotation guard expired, `last_challenged == None` but `cooldown_is_ineffective == true`),
        // `had_challenged_before_verify` is true -> `ExistingValid` MUST NOT blindly pass without fresh rotation or CSRF 200!
        let mut auth = CfClearanceAuthority::default();
        auth.note_verify_rotated("cf_rot_1", 1_000);
        assert!(!auth.is_challenged("cf_rot_1"));
        assert!(!auth.is_freshly_rotated_within("cf_rot_1", 30_000, 36_000));
        let stale: std::collections::HashSet<String> = ["cf_rot_1".to_string()].into_iter().collect();
        let outcome_35s = auth.evaluate_verify_outcome(&stale, &["cf_rot_1".to_string()], true, true);
        assert_eq!(outcome_35s, VerifyTicketOutcome::StaleUnchallenged404);
    }

    #[test]
    fn mobile_api_webview_recycle_policy_coalesces_long_resume_and_same_route_switches() {
        let sig1 = build_api_webview_route_signature(true, 18443, 0, " wifi_en0 ");
        assert_eq!(sig1, "ech=true:port=18443:bridge=0:net=wifi_en0");

        // Short background pause (< 300s) never arms a full WebView recycle
        assert!(!should_arm_long_resume_recycle(100_000, 120_000, 0, 220_000));
        // >= 300s pause arms recycle when no recent rebuild already occurred
        assert!(should_arm_long_resume_recycle(100_000, 305_000, 50_000, 405_000));
        // Skip duplicate recycle if route listener already rebuilt WebView after pause began
        assert!(!should_arm_long_resume_recycle(100_000, 305_000, 404_800, 405_000));
        // Skip duplicate trailing network or long-resume recycle within 5s when route signature is unchanged
        assert!(should_skip_redundant_network_recycle(
            "network_changed_recycle",
            true,
            &sig1,
            &sig1,
            402_500,
            405_000,
        ));
        assert!(should_skip_redundant_network_recycle(
            "long_resume_recycle",
            true,
            &sig1,
            &sig1,
            402_500,
            405_000,
        ));
        assert!(!should_skip_redundant_network_recycle(
            "network_changed_recycle",
            true,
            "ech=false:port=0:bridge=0:net=utun4",
            &sig1,
            402_500,
            405_000,
        ));
        // R3-13: Same route signature beyond the 5s coalescing window (e.g. 20s or 1 hour later when
        // physical carrier flips beneath an unchanged VPN tunnel) MUST NOT be ignored by the policy!
        assert!(!should_skip_redundant_network_recycle(
            "network_changed_recycle",
            true,
            &sig1,
            &sig1,
            2_000,
            21_000,
        ));
        assert!(!should_skip_redundant_network_recycle(
            "network_changed_recycle",
            true,
            &sig1,
            &sig1,
            2_000,
            3_602_000,
        ));
        assert!(!should_skip_redundant_network_recycle(
            "long_resume_recycle",
            true,
            &sig1,
            &sig1,
            2_000,
            21_000,
        ));
    }

    #[test]
    fn verify_recent_pass_coalesce_window_aligns_with_android_8s_baseline() {
        let t0 = Instant::now();
        let mut coord = VerifyCoordinator::default();
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Blocking, t0, false),
            VerifyJoin::Leader { round: 1, .. }
        ));
        coord.finish_flight(1, true, false, VerifyPresentation::Blocking, t0 + Duration::from_secs(1));

        // 6s..=8s after pass: coalesces to RecentPass (aligned with Android 8,000 ms)
        for delta_secs in [6u64, 7, 8] {
            assert!(
                matches!(
                    coord.join_or_start(
                        VerifyPresentation::Blocking,
                        t0 + Duration::from_secs(1 + delta_secs),
                        false,
                    ),
                    VerifyJoin::RecentPass { round: 1 }
                ),
                "expected RecentPass at +{delta_secs}s"
            );
        }
        // Post-pass replay and Manual always bypass the 8s window
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Manual, t0 + Duration::from_secs(7), false),
            VerifyJoin::Leader { round: 2, .. }
        ));
        coord.finish_flight(2, true, false, VerifyPresentation::Manual, t0 + Duration::from_secs(8));
        assert!(matches!(
            coord.join_or_start(VerifyPresentation::Blocking, t0 + Duration::from_secs(17), false),
            VerifyJoin::Leader { round: 3, .. }
        ));
    }

    #[test]
    fn challenge_loop_background_hits_are_counted_without_starting_or_extending_guidance() {
        let mut det = ChallengeLoopDetector::default();
        det.note_verify_passed(1_000);
        det.note_verify_passed(2_000);
        det.note_background_challenge_429(3_000);
        assert_eq!(det.recent_challenge_429_count(3_000), 1);
        assert!(!det.should_show_hint("wifi", 3_000));
        assert!(det.note_challenge_429(4_000));
        det.note_background_challenge_429(600_000);
        assert!(!det.should_show_hint("wifi", 605_000));
        assert_eq!(det.recent_challenge_429_count(605_000), 1);
    }

    #[test]
    fn challenge_loop_detector_replays_proxy_timeline_and_per_network_dismiss() {
        let mut det = ChallengeLoopDetector::default();
        let t0 = 1_765_300_000_000u64;
        // Pass #1 at 23:58:54
        det.note_verify_passed(t0);
        // 44s later challenge-429 -> only 1 pass so far
        assert!(!det.note_challenge_429(t0 + 44_000));
        // Pass #2 at 00:00:03 (+69s)
        det.note_verify_passed(t0 + 69_000);
        assert!(!det.is_loop_detected(t0 + 70_000));
        // 00:08:17 (+563s) challenge-429 within 10min of pass #2 -> loop detected!
        assert!(det.note_challenge_429(t0 + 563_000));
        assert!(det.should_show_hint("netA", t0 + 564_000));
        assert_eq!(det.recent_challenge_429_count(t0 + 564_000), 2);
        assert_eq!(det.last_pass_age_secs(t0 + 564_000), Some(495));

        // Dismiss suppresses hint on netA for 24h, not on netB
        det.dismiss_hint("netA", t0 + 565_000);
        assert!(!det.should_show_hint("netA", t0 + 566_000));
        assert!(det.should_show_hint("netB", t0 + 566_000));
        // After 24h expires, hint can appear again if loop persists
        det.note_verify_passed(t0 + ChallengeLoopDetector::DISMISS_TTL_MS + 1_000_000);
        det.note_verify_passed(t0 + ChallengeLoopDetector::DISMISS_TTL_MS + 1_010_000);
        assert!(det.note_challenge_429(t0 + ChallengeLoopDetector::DISMISS_TTL_MS + 1_020_000));
        assert!(det.should_show_hint("netA", t0 + ChallengeLoopDetector::DISMISS_TTL_MS + 1_021_000));
    }

    #[test]
    fn ech_sticky_ip_rotates_with_60s_debounce_on_short_post_verify_challenge_429() {
        let mut det = ChallengeLoopDetector::default();
        let t0 = 1_765_400_000_000u64;
        // Without a recent verify pass or loop, single cold challenge-429 does not rotate
        det.note_challenge_429(t0);
        assert!(!det.should_rotate_ech_sticky_ip_on_challenge_429(true, false, t0));

        // Pass verify, then hit challenge-429 13s later -> rotate once!
        det.note_verify_passed(t0 + 10_000);
        det.note_challenge_429(t0 + 23_000);
        assert!(!det.should_rotate_ech_sticky_ip_on_challenge_429(false, false, t0 + 23_000));
        assert!(!det.should_rotate_ech_sticky_ip_on_challenge_429(true, true, t0 + 23_000));
        assert!(det.should_rotate_ech_sticky_ip_on_challenge_429(true, false, t0 + 23_000));
        // Debounced within 60s
        assert!(!det.should_rotate_ech_sticky_ip_on_challenge_429(true, false, t0 + 25_000));
        // After 60s cooldown, still within 5-minute post-pass window (e.g. 173s later) -> rotates!
        assert!(det.should_rotate_ech_sticky_ip_on_challenge_429(true, false, t0 + 183_000));

        // Two cold challenge-429 hits within 10 minutes also rotate sticky IP once
        det.reset_all();
        det.note_challenge_429(t0);
        assert!(!det.should_rotate_ech_sticky_ip_on_challenge_429(true, false, t0));
        det.note_challenge_429(t0 + 65_000);
        assert!(det.should_rotate_ech_sticky_ip_on_challenge_429(true, false, t0 + 65_000));
    }

    #[test]
    fn ech_direct_micro_pacer_preserves_3_free_burst_and_bypasses_when_ech_inactive() {
        let mut pacer = EchDirectMicroPacer::default();
        let t0 = Instant::now();
        for _ in 0..6 {
            assert_eq!(pacer.reserve(false, t0), Duration::ZERO);
        }
        for _ in 0..3 {
            assert_eq!(pacer.reserve(true, t0), Duration::ZERO);
        }
        assert_eq!(pacer.reserve(true, t0), Duration::from_millis(280));
        assert_eq!(pacer.reserve(true, t0), Duration::from_millis(560));
        assert_eq!(
            pacer.reserve(true, t0 + Duration::from_millis(6_600)),
            Duration::ZERO
        );
    }

    #[test]
    fn background_request_pacer_spaces_bursts_and_yields_after_foreground() {
        let mut pacer = BackgroundRequestPacer::default();
        let t0 = Instant::now();
        // First background call on an idle lane goes immediately; consecutive ones space by 1500ms, capped at 4500ms.
        assert_eq!(pacer.reserve(t0, false), Duration::ZERO);
        assert_eq!(pacer.reserve(t0, false), Duration::from_millis(1_500));
        assert_eq!(pacer.reserve(t0, false), Duration::from_millis(3_000));
        assert_eq!(pacer.reserve(t0, false), Duration::from_millis(4_500));
        assert_eq!(pacer.reserve(t0, false), Duration::from_millis(4_500));
        // Interactive direct topic link preview stays exempt (0ms).
        assert_eq!(pacer.reserve(t0, true), Duration::ZERO);
        // Foreground navigation introduces a 2000ms hold before passive background work runs.
        pacer.reset();
        pacer.note_foreground(t0);
        assert_eq!(pacer.reserve(t0, false), Duration::from_millis(2_000));
        assert_eq!(
            pacer.reserve(t0 + Duration::from_millis(2_100), false),
            Duration::from_millis(1_400)
        );
    }
