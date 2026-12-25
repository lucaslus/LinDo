    #[cfg(target_os = "windows")]
    #[tokio::test]
    #[ignore = "Run only in the disposable Windows proxy lab"]
    async fn windows_loopback_webview_retry_rechecks_a_removed_proxy_before_navigation() {
        use crate::ech_desktop::{build_system_route_for_env, detect_net_env};
        let mut initial = PersistedState::default();
        initial.preferences.ech_routing_mode = "system_default".to_string();
        let engine = BridgeEngine::new(initial);
        {
            // Failed bootstrap, then the user disabled the proxy before the watcher tick.
            let mut rt = engine.inner.lock().unwrap();
            rt.initialized = true;
            rt.last_seeded_token.clear();
        }
        let current = detect_net_env();
        let mut stale = current.clone();
        stale.sys_proxy = true;
        stale.http_proxy = Some("127.0.0.1:10808".parse().unwrap());
        stale.upstream_proxy = None;
        stale.pac_url = None;
        let (cert, key) = lindo_ech::ca::generate_root_ca_pem().unwrap();
        let old = build_system_route_for_env(&stale);
        let expected = build_system_route_for_env(&current);
        assert_ne!(old, expected);
        lindo_ech::start_gateway_with_mode(&cert, &key, 0, false, old).unwrap();
        // No AppHandle here. Exercise the real production path up to the WebView boundary.
        let err = engine.ensure_ready(false).await.unwrap_err();
        assert!(err.contains("AppHandle"), "{err}");
        let selected = lindo_ech::current_gateway_route_mode();
        lindo_ech::stop_gateway();
        assert_eq!(selected, Some(expected), "manual retry retained the previous proxy");
    }

    #[test]
    fn diagnostic_chat_sender_guard_rejects_logout_switch_and_stale_generation() {
        let bound = ExpectedSession { username: "alice".into(), generation: 15, host_generation: None };
        let mut state = PersistedState::default();
        assert!(bound.check(&state, 15).is_err());
        state.current_user = Some(serde_json::from_value(json!({
            "userId": 8, "username": "alice", "displayName": "Alice", "avatarTemplate": ""
        })).unwrap());
        assert!(bound.check(&state, 15).is_ok());
        assert!(bound.check(&state, 16).is_err());
        state.account_change_pending = true;
        assert!(bound.check(&state, 15).is_err());
        state.account_change_pending = false;
        state.current_user.as_mut().unwrap().username = "other".into();
        assert!(bound.check(&state, 15).is_err());
    }

    #[test]
    fn expected_session_supports_username_only_and_host_unresolved_owner_window() {
        // B1: Desktop `{ username: owner }` omits generation (defaults to 0) and host_generation.
        let username_only: ExpectedSession =
            serde_json::from_value(json!({ "username": "alice" })).unwrap();
        assert_eq!(username_only.generation, 0);
        assert_eq!(username_only.host_generation, None);

        let mut state = PersistedState::default();
        assert!(username_only.check(&state, 1).is_err(), "logged-out state must reject");

        state.current_user = Some(serde_json::from_value(json!({
            "userId": 8, "username": "Alice", "displayName": "Alice", "avatarTemplate": ""
        })).unwrap());
        assert!(username_only.check(&state, 1).is_ok(), "generation=0 sentinel must match username on gen 1");
        assert!(username_only.check(&state, 42).is_ok(), "generation=0 sentinel must match username on later gens");

        state.account_change_pending = true;
        assert!(username_only.check(&state, 42).is_err());
        state.account_change_pending = false;

        state.current_user.as_mut().unwrap().username = "bob".into();
        assert!(username_only.check(&state, 42).is_err());

        // Harmony host-managed unresolved-owner window (placeholder empty username + matching hostGeneration).
        let host_with_owner: ExpectedSession = serde_json::from_value(json!({
            "username": "alice", "generation": 0, "hostGeneration": 7
        })).unwrap();
        let host_unresolved_owner: ExpectedSession = serde_json::from_value(json!({
            "username": "", "generation": 0, "hostGeneration": 7
        })).unwrap();

        let mut host_state = PersistedState::default();
        host_state.host_session_generation = Some(7);
        host_state.raw_cookies = "_t=live_tok".into();
        host_state.current_user = Some(serde_json::from_value(json!({
            "userId": 0, "username": "", "displayName": "", "avatarTemplate": ""
        })).unwrap());
        assert!(host_with_owner.check(&host_state, 3).is_ok());
        assert!(host_unresolved_owner.check(&host_state, 3).is_ok());

        // Bumping host_session_generation rejects both immediately.
        host_state.host_session_generation = Some(8);
        assert!(host_with_owner.check(&host_state, 3).is_err());
        assert!(host_unresolved_owner.check(&host_state, 3).is_err());

        // Unsynced core (host_session_generation == None) MUST fail-closed even when `_t` exists.
        let mut unsynced_with_cookie = PersistedState::default();
        assert!(host_with_owner.check(&unsynced_with_cookie, 3).is_err());
        assert!(host_unresolved_owner.check(&unsynced_with_cookie, 3).is_err());
        unsynced_with_cookie.raw_cookies = "_t=live_tok".into();
        assert!(host_with_owner.check(&unsynced_with_cookie, 3).is_err());
        assert!(host_unresolved_owner.check(&unsynced_with_cookie, 3).is_err());

        // Logged-out host session (no current_user, no _t, synced host_session_generation) rejects.
        host_state.host_session_generation = Some(7);
        host_state.current_user = None;
        host_state.raw_cookies.clear();
        assert!(host_with_owner.check(&host_state, 3).is_err());
        assert!(host_unresolved_owner.check(&host_state, 3).is_err());
    }

    #[test]
    fn proxy_retry_keeps_server_and_challenge_limits_and_does_not_open_verification() {
        let engine = BridgeEngine::new(PersistedState::default());
        let now = Instant::now();
        let mut rt = engine.inner.lock().unwrap();
        rt.extend_rate_limit(now, Duration::from_secs(60));
        rt.fg_challenge_until = Some(now + Duration::from_secs(90));
        rt.fg_challenge_operation = Some(8);
        drop(rt);
        engine.reset_network_route_state(true);
        let mut rt = engine.inner.lock().unwrap();
        rt.initialized = true;
        rt.origin_ready = true;
        assert!(!rt.refresh_on_route_change(now));
        assert!(!rt.origin_ready);
        assert!(rt.request_backoff_for_dispatch(now, Some(8), true).is_some());
        assert!(rt.refresh_on_route_change(now + Duration::from_secs(91)));
        let after_server_wait = now + Duration::from_secs(61);
        assert!(rt.request_backoff_for_dispatch(after_server_wait, None, false).is_some());
        assert!(rt.request_backoff_for_dispatch(after_server_wait, Some(9), false).is_some());
        assert!(!rt.verifying && !rt.cf_attention_notified);
    }

    #[tokio::test]
    async fn startup_failure_is_available_to_late_automatic_callers_and_manual_retry_starts_a_new_flight() {
        let flights = super::BootstrapFlights::default();
        let key = (4, 9);
        let now = Instant::now();
        let cold = flights.join(key, false, now);
        cold.result.get_or_init(|| async { super::BootstrapResult {
            finished_at: now,
            result: Err("HTTP 503".into()),
        }}).await;
        let automatic = flights.join(key, false, now + Duration::from_secs(1));
        assert!(Arc::ptr_eq(&cold, &automatic));
        let manual = flights.join(key, true, now + Duration::from_secs(1));
        assert!(!Arc::ptr_eq(&cold, &manual));
        assert!(manual.result.get().is_none());
    }

    #[tokio::test]
    async fn bootstrap_failure_is_shared_only_with_callers_of_that_flight() {
        let flights = super::BootstrapFlights::default();
        let key = (2, 7);
        let now = Instant::now();
        let leader = flights.join(key, false, now);
        let waiter = flights.join(key, false, now);
        let other_network = flights.join((2, 8), false, now);
        assert!(super::Arc::ptr_eq(&leader, &waiter));
        assert!(!super::Arc::ptr_eq(&leader, &other_network));
        leader.result.get_or_init(|| async { super::BootstrapResult {
            finished_at: now,
            result: Err("TLS failure".into()),
        }}).await;
        assert_eq!(waiter.result.get().and_then(|round| round.result.as_ref().err()).map(String::as_str), Some("TLS failure"));

        let next = super::BootstrapFlights::default();
        let round = next.join(key, false, now);
        round.result.get_or_init(|| async { super::BootstrapResult {
            finished_at: now,
            result: Err("first round".into()),
        }}).await;
        drop(round);
        assert!(next.join(key, false, now + super::BOOTSTRAP_FAILURE_COALESCE).result.get().is_none());

        // Background polls coalesce failed bootstrap navigations for 45s on the same route key
        // (preventing offline VPN/TUN windows from firing main-frame WKWebView navigations every 30s),
        // while a foreground read after 4s or a route-key change starts a fresh attempt immediately.
        let bg_flights = super::BootstrapFlights::default();
        let bg_round = bg_flights.join_with_lane(key, false, true, true, now);
        bg_round.result.get_or_init(|| async { super::BootstrapResult {
            finished_at: now,
            result: Err("offline -1009".into()),
        }}).await;
        assert!(super::Arc::ptr_eq(
            &bg_round,
            &bg_flights.join_with_lane(key, false, true, true, now + Duration::from_secs(30))
        ));
        assert!(bg_flights.join_with_lane(key, false, false, true, now + Duration::from_secs(5)).result.get().is_none());
        assert!(bg_flights.join_with_lane((2, 9), false, true, true, now + Duration::from_secs(1)).result.get().is_none());
        // Real-network bootstrap (`allow_synthetic = false`) must never coalesce onto a synthetic flight.
        let syn_flights = super::BootstrapFlights::default();
        let syn_round = syn_flights.join_with_lane(key, false, false, true, now);
        assert!(!super::Arc::ptr_eq(
            &syn_round,
            &syn_flights.join_with_lane(key, false, false, false, now)
        ));
    }

    #[test]
    fn windows_unknown_failure_is_distinct_from_idle_and_from_a_real_response() {
        assert!(super::windows_navigation_notice(-1, None).is_empty());
        for code in [0, 9] {
            let message = super::windows_navigation_notice(code, Some("closed_before_reply"));
            assert!(message.contains("系统代理"));
            assert!(super::bootstrap_navigation_error(&json!({
                "mainFrameStatus":0, "error":message,
            })).is_some());
        }
        let idle = super::windows_navigation_notice(-1, Some("established"));
        for code in [200, 403, 429] {
            assert!(super::bootstrap_navigation_error(&json!({
                "mainFrameStatus":code, "error":idle,
            })).is_none());
        }
    }

    #[test]
    fn windows_abort_is_not_a_challenge_or_an_authorization_response() {
        assert!(super::windows_navigation_notice(9, Some("closed_before_reply")).contains("系统代理"));
        assert!(!super::windows_navigation_notice(9, None).contains("系统代理"));
        assert_eq!(super::windows_navigation_notice(7, Some("established")), "WebView2 导航失败 (7)");
        for code in [403, 429] {
            assert!(super::bootstrap_navigation_error(&json!({
                "mainFrameStatus":code, "mainFrameChallenge":true, "error":""
            })).is_none());
        }
    }

    #[test]
    fn bootstrap_reports_current_navigation_failure_but_does_not_mistake_an_http_status_for_tls_failure() {
        assert_eq!(super::bootstrap_navigation_error(&json!({"error":"TLS rejected"})), Some("TLS rejected"));
        assert_eq!(super::bootstrap_navigation_error(&json!({"mainFrameStatus":503,"error":""})), None);
        assert_eq!(super::bootstrap_navigation_error(&json!({"mainFrameStatus":403,"interactiveRequired":true})), None);
    }

    #[test]
    fn only_the_fallback_main_document_404_can_end_an_unchallenged_verification() {
        use crate::domains::verify_routing::{VerifyMainFrameAction, VerifySessionStateMachine};
        let mut sm_unchallenged =
            VerifySessionStateMachine::new("https://linux.do/challenge", false, true, None);
        assert_eq!(
            sm_unchallenged.step_main_frame_status(Some(404), false, false, true, false),
            VerifyMainFrameAction::OriginReachedWithoutChallenge
        );
        let mut sm_post_challenge =
            VerifySessionStateMachine::new("https://linux.do/challenge", false, true, None);
        assert_eq!(
            sm_post_challenge.step_main_frame_status(Some(404), false, true, true, false),
            VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace
        );
        let mut sm_still_challenged =
            VerifySessionStateMachine::new("https://linux.do/challenge", false, true, None);
        assert_eq!(
            sm_still_challenged.step_main_frame_status(Some(404), true, false, true, false),
            VerifyMainFrameAction::ContinuePolling
        );
    }

    #[test]
    fn completed_forum_document_can_be_the_first_or_final_window_observation() {
        for closed in [false, true] {
            assert_eq!(BridgeEngine::verification_result(&json!({"forum": true}), closed), Some(true));
        }
        for page in [Value::Null, json!({}), json!({"challenge": true}), json!({"forum":false})] {
            assert_eq!(BridgeEngine::verification_result(&page, false), None);
            assert_eq!(BridgeEngine::verification_result(&page, true), Some(false));
        }
    }

    #[test]
    fn restoring_a_saved_account_leaves_runtime_and_live_forum_cookies_in_the_browser() {
        let saved = BridgeEngine::parse_cookie_map("_t=account; _forum_session=old; _rt=stale");
        let token = json!({ "name": "_t", "value": "account" });
        let forum = json!({ "name": "_forum_session", "value": "old" });
        assert_eq!(BridgeEngine::account_cookies_to_restore(&saved, true), vec![token.clone()]);
        assert_eq!(BridgeEngine::account_cookies_to_restore(&saved, false), vec![token, forum]);
        let runtime_only = BridgeEngine::parse_cookie_map("_rt=stale");
        assert!(BridgeEngine::account_cookies_to_restore(&runtime_only, false).is_empty());
    }

    #[tokio::test]
    async fn app_upgrade_and_first_migration_preserve_live_clearance_and_login() {
        for (version, ua) in [("", ""), ("", "ua"), ("1.1.64", "ua"), ("1.1.65|preview", "ua")] {
            let engine = BridgeEngine::new(PersistedState {
                last_clearance_version: version.into(),
                last_bridge_ua: ua.into(),
                raw_cookies: "_t=account; _forum_session=keep; cf_clearance=old_snapshot".into(),
                ..Default::default()
            });
            engine.cf_authority.lock().unwrap().confirm_healthy("browser", now_epoch_ms());
            engine.refresh_clearance_once(async { "ua".into() },
                || async { panic!("an app build alone must not delete browser cookies") },
                |state| {
                    assert_eq!(state.raw_cookies, "_t=account; _forum_session=keep");
                    assert_eq!(state.last_clearance_version, crate::network_memory::build_id());
                }).await;
            assert_eq!(engine.cf_authority.lock().unwrap().incumbent.as_deref(), Some("browser"));
            assert_eq!(engine.state.lock().unwrap().last_bridge_ua, "ua");
        }
    }

    #[tokio::test]
    async fn ua_change_waits_for_one_clearance_sweep_and_keeps_new_tickets_on_restart() {
        let engine = BridgeEngine::new(PersistedState {
            last_bridge_ua: "old ua".into(), ..Default::default()
        });
        let calls = AtomicUsize::new(0);
        let run = || engine.refresh_clearance_once(async { "ua".into() }, || async {
            calls.fetch_add(1, Ordering::SeqCst);
            tokio::task::yield_now().await;
            Ok(json!({"cookies": [
                {"name": "_t", "domain": "linux.do"},
                {"name": "__cf_bm", "domain": ".linux.do"},
                {"name": "cf_clearance", "domain": "connect.linux.do"}
            ]}))
        }, |state| assert_eq!(state.last_clearance_version, crate::network_memory::build_id()));
        tokio::join!(run(), run());
        assert_eq!(calls.load(Ordering::SeqCst), 1);
        let restarted = BridgeEngine::new(engine.state.lock().unwrap().clone());
        restarted.refresh_clearance_once(async { "ua".into() }, || async { panic!("same version must keep live clearance") },
            |_| panic!("no update expected")).await;
    }

    #[tokio::test]
    async fn changed_ua_resets_incumbent_and_retries_before_committing_both_markers() {
        let engine = BridgeEngine::new(PersistedState {
            last_clearance_version: crate::network_memory::build_id(),
            last_bridge_ua: "old".into(), ..Default::default()
        });
        engine.cf_authority.lock().unwrap().confirm_healthy("old_ticket", now_epoch_ms());
        engine.state.lock().unwrap().raw_cookies = "_t=keep; cf_clearance=old_ticket; _forum_session=keep".into();
        let calls = AtomicUsize::new(0);
        engine.refresh_clearance_once(async { "new".into() }, || async {
            assert!(!engine.cf_authority.lock().unwrap().has_healthy_incumbent());
            assert_eq!(engine.state.lock().unwrap().last_bridge_ua, "old");
            if calls.fetch_add(1, Ordering::SeqCst) == 0 {
                return Err("WebView starting".into());
            }
            Ok(json!({"cookies": []}))
        }, |state| {
            assert_eq!(state.raw_cookies, "_t=keep; _forum_session=keep");
            assert_eq!(state.last_bridge_ua, "new");
        }).await;
        assert_eq!(calls.load(Ordering::SeqCst), 2);
        assert_eq!(engine.state.lock().unwrap().last_bridge_ua, "new");
    }

    #[tokio::test]
    async fn unknown_ua_does_not_drop_tickets_or_overwrite_a_known_ua() {
        for (previous, observed, expected) in [("old", "", "old"), ("", "new", "new")] {
            let engine = BridgeEngine::new(PersistedState {
                last_clearance_version: crate::network_memory::build_id(),
                last_bridge_ua: previous.into(), ..Default::default()
            });
            engine.refresh_clearance_once(async { observed.into() },
                || async { panic!("no known UA change") }, |_| {}).await;
            assert_eq!(engine.state.lock().unwrap().last_bridge_ua, expected);
        }
    }

    #[tokio::test]
    async fn failed_or_incomplete_clearance_sweep_retries_only_after_restart() {
        for result in [
            Err("unavailable".to_string()),
            Ok(json!({})),
            Ok(json!({"cookies": [{"name":"cf_clearance", "domain":".linux.do"}]})),
            Ok(json!({"cookies": [{"name":"cf_clearance", "domain":"linux.do"}]})),
        ] {
            let engine = BridgeEngine::new(PersistedState {
                last_clearance_version: "previous".into(), last_bridge_ua: "previous ua".into(), ..Default::default()
            });
            engine.refresh_clearance_once(async { "ua".into() }, || async { result.clone() }, |_| panic!("incomplete")).await;
            engine.refresh_clearance_once(async { "ua".into() }, || async { panic!("must not sweep during login") }, |_| {}).await;
            let state = engine.state.lock().unwrap().clone();
            assert_eq!(state.last_clearance_version, "previous");
            assert_eq!(state.last_bridge_ua, "previous ua");
            let restarted = BridgeEngine::new(state);
            restarted.refresh_clearance_once(async { "ua".into() }, || async { Ok(json!({"cookies": []})) }, |_| {}).await;
            assert_eq!(restarted.state.lock().unwrap().last_clearance_version, crate::network_memory::build_id());
        }
    }

    #[test]
    fn server_wait_uses_only_durations_from_a_429_response() {
        let now = 1_700_000_000;
        assert_eq!(server_wait_ms(&json!({"status":429,"retryAfter":"60","challenge":"challenge"}), now), Some(60_000));
        assert_eq!(server_wait_ms(&json!({"status":429,"body":r#"{"extras":{"wait_seconds":13}}"#}), now), Some(13_000));
        assert_eq!(server_wait_ms(&json!({"status":429,"retryAfter":"invalid"}), now), None);
        assert_eq!(server_wait_ms(&json!({"status":429,"body":"<html>Please wait 5 seconds</html>"}), now), None);
        assert_eq!(server_wait_ms(&json!({"status":403,"retryAfter":"60"}), now), None);
    }
    #[test]
    fn otp_preflight_only_opens_a_window_for_an_explicit_site_challenge() {
        use super::login_preflight_needs_verification as needs_window;
        assert_eq!(needs_window(200, false), Ok(false));
        assert_eq!(needs_window(403, true), Ok(true));
        assert!(needs_window(429, true).is_err());
        for status in [0, 403, 429, 503] {
            assert!(needs_window(status, false).is_err());
        }
    }

    #[test]
    fn verification_transport_broken_tunnel_fast_triggers_for_login_and_otp_after_3200ms() {
        let mut transport = VerificationTransport::default();
        let blocked_status = json!({
            "mainFrameChallenge": true,
            "interactiveRequired": false,
            "cancelled": false,
            "userReloading": false
        });
        assert!(!transport.broken_tunnel_fast(
            &blocked_status,
            Some((Duration::from_millis(400), "closed_before_reply")),
            Duration::from_millis(2_500),
            true
        ));
        assert!(transport.broken_tunnel_fast(
            &blocked_status,
            Some((Duration::from_millis(400), "closed_before_reply")),
            Duration::from_millis(3_200),
            true
        ));
        assert!(!transport.broken_tunnel_fast(
            &blocked_status,
            Some((Duration::from_millis(400), "exchanged")),
            Duration::from_millis(5_000),
            true
        ));
        let interactive_status = json!({
            "mainFrameChallenge": true,
            "interactiveRequired": true,
            "cancelled": false,
            "userReloading": false
        });
        assert!(!transport.broken_tunnel_fast(
            &interactive_status,
            Some((Duration::from_millis(400), "closed_before_reply")),
            Duration::from_millis(5_000),
            true
        ));
        assert!(is_exempt_interactive_bg_url("https://linux.do/t/3379845.json"));
        assert!(is_exempt_interactive_bg_url("https://linux.do/t/3379845.json?foo=1"));
        assert!(!is_exempt_interactive_bg_url("https://linux.do/notifications.json"));
        assert!(!is_exempt_interactive_bg_url("https://linux.do/topics/timings"));
    }

    #[test]
    fn verification_transport_challenge_looping_ignores_initial_burst_and_tracks_rounds() {
        let mut transport = VerificationTransport::default();
        // Initial burst of 2 challenge responses within 200ms should not false-positive.
        assert!(!transport.challenge_looping(
            &json!({ "mainFrameChallengeCount": 1, "cancelled": false, "userReloading": false, "loading": false }),
            Duration::from_millis(800),
        ));
        assert!(!transport.challenge_looping(
            &json!({ "mainFrameChallengeCount": 2, "cancelled": false, "userReloading": false, "loading": false }),
            Duration::from_millis(1_000),
        ));
        // 3rd response too soon (< 8s since first) waits.
        assert!(!transport.challenge_looping(
            &json!({ "mainFrameChallengeCount": 3, "cancelled": false, "userReloading": false, "loading": false }),
            Duration::from_millis(5_000),
        ));
        // 3rd response past 8s since first triggers rescue (matches OTP log timing at ~14.5s).
        assert!(transport.challenge_looping(
            &json!({ "mainFrameChallengeCount": 3, "cancelled": false, "userReloading": false, "loading": false }),
            Duration::from_millis(14_600),
        ));
        // Suppressed when cancelled or user is explicitly reloading.
        assert!(!transport.challenge_looping(
            &json!({ "mainFrameChallengeCount": 5, "cancelled": true, "userReloading": false, "loading": false }),
            Duration::from_millis(15_000),
        ));
        assert!(!transport.challenge_looping(
            &json!({ "mainFrameChallengeCount": 5, "cancelled": false, "userReloading": true, "loading": false }),
            Duration::from_millis(15_000),
        ));

        // 4 rapid responses trigger immediately even before 8s.
        let mut rapid = VerificationTransport::default();
        assert!(!rapid.challenge_looping(
            &json!({ "mainFrameChallengeCount": 1, "cancelled": false, "userReloading": false, "loading": false }),
            Duration::from_millis(200),
        ));
        assert!(rapid.challenge_looping(
            &json!({ "mainFrameChallengeCount": 4, "cancelled": false, "userReloading": false, "loading": false }),
            Duration::from_millis(1_500),
        ));

        // DocumentChallenge counts multiple observe() hits in one document as a single round.
        let doc = crate::platform_bridge::DocumentChallenge::new();
        doc.begin_round();
        doc.observe();
        doc.observe();
        assert_eq!(doc.rounds(), 1);
        doc.begin_document();
        doc.observe();
        assert_eq!(doc.rounds(), 2);
        doc.begin_round();
        assert_eq!(doc.rounds(), 0);
    }
    use super::*;

    #[tokio::test]
    async fn cdn_attachment_does_not_bootstrap_or_inherit_the_forum_challenge() {
        let engine = BridgeEngine::new(PersistedState {
            raw_cookies: "_t=fixture".into(),
            last_bridge_ua: "test-browser".into(),
            ..Default::default()
        });
        engine.inner.lock().unwrap().bootstrap_challenged = true;
        let url = url::Url::parse("https://linuxdo-uploads.s3.ldstatic.com/original/4X/report.txt").unwrap();
        let snapshot = engine.attachment_session_snapshot(&url).await.unwrap();
        assert_eq!(snapshot.user_agent, "test-browser");
        assert!(snapshot.cookie_header.is_empty());
        assert!(!snapshot.bootstrap_challenged && !snapshot.origin_ready);
        let rt = engine.inner.lock().unwrap();
        assert!(rt.bootstrap_challenged && !rt.initialized);
    }

    #[test]
    fn attachment_lookup_matches_key_and_only_accepts_trusted_uploads() {
        let key = "upload://abc.zip";
        let response = json!({"uploads": [
            {"short_url": "upload://wrong.zip", "url": "/uploads/default/wrong.zip"},
            {"short_url": key, "url": "//cdn3.ldstatic.com/original/abc.zip?sig=fixture"}
        ]});
        let target = attachment_lookup_target(&response, key).unwrap();
        assert_eq!(
            target.as_str(),
            "https://cdn3.ldstatic.com/original/abc.zip?sig=fixture"
        );
        assert!(attachment_lookup_target(&response, "upload://unrelated.zip").is_none());
        for candidate in [
            "https://example.org/original/abc.zip",
            "http://linux.do/uploads/abc.zip",
            "/uploads/short-url/abc.zip",
            "/session/current.json",
            "//127.0.0.1/original/abc.zip",
        ] {
            assert!(attachment_lookup_target(&json!([{"url": candidate}]), key).is_none());
        }
        assert!(attachment_lookup_target(&json!([{"url": "/uploads/default/abc.zip"}]), key).is_some());
    }

    #[tokio::test]
    async fn web_pass_dismisses_panel_before_connection_recovery() {
        use std::cell::Cell;

        let notified = Cell::new(false);
        let mut times = VerificationTimeline { round: 7, ..Default::default() };
        times.record_page_pass(true, async {
            assert!(notified.get(), "UI must already be in connection recovery");
            Ok(json!({}))
        }, |phase| {
            assert!(phase.web_passed_at_ms.is_some());
            assert!(phase.panel_closed_at_ms.is_none());
            notified.set(true);
        }).await;

        assert_eq!(times.round, 7);
        assert!(times.panel_closed_at_ms.unwrap() >= times.web_passed_at_ms.unwrap());
        assert!(times.connection_ready_at_ms.is_none());
        times.finish_recovery(OriginRecovery::Ready);
        let logged = serde_json::to_value(&times).unwrap();
        assert_eq!(logged["round"], 7);
        let passed = logged["webPassedAtMs"].as_u64().unwrap();
        let closed = logged["panelClosedAtMs"].as_u64().unwrap();
        let ready = logged["connectionReadyAtMs"].as_u64().unwrap();
        assert!(passed <= closed && closed <= ready);
    }

    #[tokio::test]
    async fn hidden_or_failed_panel_is_not_reported_as_successfully_closed() {
        let mut hidden = VerificationTimeline::default();
        hidden.record_page_pass(false, async { panic!("no visible panel") }, |_| {}).await;
        assert!(hidden.web_passed_at_ms.is_some());
        assert!(hidden.panel_closed_at_ms.is_none());

        let mut failed = VerificationTimeline::default();
        failed.record_page_pass(true, async { Err("window unavailable".into()) }, |_| {}).await;
        assert!(failed.web_passed_at_ms.is_some());
        assert!(failed.panel_closed_at_ms.is_none());
        for recovery in [OriginRecovery::Unavailable, OriginRecovery::Challenged] {
            failed.finish_recovery(recovery);
            assert!(failed.connection_ready_at_ms.is_none());
        }
    }

    #[test]
    fn forum_forms_encode_repeated_values_and_keep_named_fields() {
        let fields = HashMap::from([
            ("tags[10]".to_string(), "later".to_string()),
            ("tags[2]".to_string(), "earlier".to_string()),
            ("options[0]".to_string(), "first".to_string()),
            ("short_urls[1]".to_string(), "upload://second.png".to_string()),
            ("short_urls[0]".to_string(), "upload://first.jpeg".to_string()),
            ("target_usernames[1]".to_string(), "bob".to_string()),
            ("target_usernames[0]".to_string(), "alice".to_string()),
            ("upload_ids[0]".to_string(), "99".to_string()),
            ("timings[42]".to_string(), "1000".to_string()),
            ("post[raw]".to_string(), "body".to_string()),
        ]);
        assert_eq!(discourse_form_entries(&fields), [
            ("options[]".into(), "first"),
            ("post[raw]".into(), "body"),
            ("short_urls[]".into(), "upload://first.jpeg"),
            ("short_urls[]".into(), "upload://second.png"),
            ("tags[]".into(), "earlier"),
            ("tags[]".into(), "later"),
            ("target_usernames[]".into(), "alice"),
            ("target_usernames[]".into(), "bob"),
            ("timings[42]".into(), "1000"),
            ("upload_ids[]".into(), "99"),
        ]);

        let json_payload = Some(HashMap::from([(
            "__lindo_json_body__".to_string(),
            r#"{"short_urls":["upload://abc.png"]}"#.to_string(),
        )]));
        let (raw_json, entries) = split_bridge_body_payload(&json_payload);
        assert_eq!(raw_json.as_deref(), Some(r#"{"short_urls":["upload://abc.png"]}"#));
        assert!(entries.is_none(), "JSON body payload must not be URL-encoded as form entries");
    }

    #[test]
    fn cf_authority_cold_seed_respects_browser_presence_and_ttl() {
        let now = 1_700_000_000_000u64;
        let auth = CfClearanceAuthority::from_persisted(
            "_t=tok; cf_clearance=recent_cf",
            now - 3600_000,
            now,
        );
        // Never overwrite live browser cf_clearance
        assert!(!auth.should_seed_cold_start("recent_cf", now - 3600_000, true, now));
        // Seed recent unchallenged cf_clearance when browser has none
        assert!(auth.should_seed_cold_start("recent_cf", now - 3600_000, false, now));
        // Never seed ancient (> 12h) cf_clearance
        assert!(!auth.should_seed_cold_start(
            "recent_cf",
            now - (13 * 3600 * 1000),
            false,
            now
        ));
    }

    #[test]
    fn identity_endpoint_offers_login_only_on_explicit_guest_responses() {
        let hint = |status, mime, body, redirected, challenge| BridgeEngine::session_login_hint(
            &json!({ "status": status, "contentType": mime, "body": body, "redirected": redirected,
                "challenge": challenge }), "reader");
        assert_eq!(hint(404, "text/plain; charset=utf-8", "", false, ""), Some(true));
        assert_eq!(hint(200, "application/json", r#"{"current_user":null}"#, false, ""), Some(true));
        assert_eq!(hint(200, "application/json", r#"{"current_user":{"username":"Reader"}}"#, false, ""), Some(false));
        for (status, mime, body, redirected, challenge) in [
            (404, "text/html", "", false, ""),
            (404, "text/plain", "not found", false, ""),
            (404, "text/plain", "", true, ""),
            (404, "text/plain", "", false, "challenge"),
            (429, "text/html", "Just a moment...", false, "challenge"),
            (429, "application/json", "{}", false, ""),
            (403, "application/json", r#"{"error_type":"invalid_access"}"#, false, ""),
            (200, "application/json", "{}", false, ""),
            (200, "application/json", r#"{"current_user":{"username":"other"}}"#, false, ""),
        ] {
            assert_eq!(hint(status, mime, body, redirected, challenge), None);
        }
    }

    #[test]
    fn issue9_login_carries_its_own_unread_badge_without_another_request() {
        assert_eq!(BridgeEngine::login_unread(&json!({
            "unread_notifications": 2, "unread_high_priority_notifications": 3,
            "all_unread_notifications_count": 4, "unread_private_messages": 1
        })), 5);
        assert_eq!(BridgeEngine::login_unread(&json!({"unread_private_messages": 6})), 6);
        assert_eq!(BridgeEngine::login_unread(&json!({})), 0);
    }

    #[test]
    fn blocked_verification_needs_distinct_failures_and_no_interaction() {
        let mut monitor = VerificationTransport::default();
        let mut status = json!({"loading":false,"mainFrameChallenge":true});
        let failure = |secs| Some((Duration::from_secs(secs), "closed_before_reply"));
        let age = Duration::from_secs(35);
        assert!(!monitor.stalled(&status, failure(1), age));
        assert!(!monitor.stalled(&status, failure(1), age));
        assert!(!monitor.stalled(&status, failure(6), Duration::from_secs(15)));
        assert!(!monitor.stalled(&status, Some((Duration::from_secs(7), "exchanged")), age));
        assert!(!monitor.stalled(&status, failure(8), age));
        assert!(monitor.stalled(&status, failure(25), age));
        status["interactiveRequired"] = json!(true);
        assert!(!monitor.stalled(&status, failure(30), age));
        status["interactiveRequired"] = json!(false);
        assert!(!monitor.stalled(&status, failure(34), age));
    }

    #[test]
    fn only_independent_pre_header_failures_recover_the_same_document() {
        for phase in ["read_body", "csrf_shared", "csrf_body", "guest_fallback"] {
            assert!(FetchRecovery::phase(&json!({"netErr":"timeout", "phase":phase})).is_none());
        }
        assert!(FetchRecovery::phase(&json!({"netErr":"deadline_before_dispatch","phase":"csrf"})).is_none());
        assert_eq!(FetchRecovery::phase(&json!({"netErr":"timeout","phase":"fetch"})), Some("fetch"));
        let mut state = FetchRecovery::default();
        let now = Instant::now();
        let at = |s| now + Duration::from_secs(s);
        assert!(!state.failed((1,1), 2, at(0)));
        assert!(!state.failed((1,1), 2, at(1)));
        assert!(!state.failed((1,2), 2, at(7)));
        assert!(!state.failed((1,2), 3, at(12)));
        assert!(!state.failed((1,2), 3, at(75)));
        assert!(state.failed((1,2), 3, at(80)));
        assert_eq!(state.confirmed((1,2), 3, at(81)), None);
        assert_eq!(state.confirmed((2,2), 4, at(82)), None);
        assert_eq!(state.confirmed((1,2), 4, at(83)), Some(Duration::from_secs(3)));
        assert_eq!(state.confirmed((1,2), 4, at(84)), None);
        assert!(!state.failed((1,2), 3, at(95)));
        assert!(!state.failed((1,2), 3, at(100)));
    }

    #[test]
    fn timing_cooldown_survives_verification_without_pausing_foreground_reads() {
        let engine = BridgeEngine::new(PersistedState::default());
        let now = Instant::now();
        let at = |s| now + Duration::from_secs(s);
        {
            let mut rt = engine.inner.lock().unwrap();
            assert_eq!(rt.record_timing_backoff(1, now), 120);
            assert_eq!(rt.record_timing_backoff(1, at(1)), 119);
        }
        engine.apply_verified_site_window_cooldown_reset(false, true);
        let mut rt = engine.inner.lock().unwrap();
        assert!(rt.request_backoff_for(at(5), None).is_none());
        assert!(rt.pause_timing_backoff(2, at(5)).is_none());
        assert_eq!(rt.pause_timing_backoff(1, at(90)).unwrap().rate_limited_ms, Some(30_000));
        assert_eq!(rt.record_timing_backoff(1, at(90)), 240);
        assert!(rt.pause_timing_backoff(1, at(330)).is_none());
    }

    #[test]
    fn canonical_bridge_record_timing_backoff_shares_epoch_ms_domain_with_ffi() {
        let _ = crate::net::command_dispatch::dispatch_sync_command(
            "ug_net_reset_reading_timings",
            &serde_json::json!({ "scope": "android" }),
        );
        let engine = BridgeEngine::new_for_app(PersistedState::default());
        let now_instant = Instant::now();
        let now_epoch = super::now_epoch_ms() as i64;
        {
            let mut rt = engine.inner.lock().unwrap();
            assert_eq!(rt.record_timing_backoff(77, now_instant), 120);
        }
        let rem_ffi = crate::net::command_dispatch::dispatch_sync_command(
            "ug_net_reading_timings_remaining_ms",
            &serde_json::json!({ "scope": "android", "account": 77, "nowMs": now_epoch + 5_000 }),
        )
        .unwrap()
        .as_i64()
        .unwrap();
        assert!(
            (110_000..=120_000).contains(&rem_ffi),
            "expected BridgeEngine::new_for_app record to be visible to FFI in epoch-ms domain (~115s), got {rem_ffi}ms"
        );
        engine.reset_reading_timings_backoff();
    }

    #[test]
    fn issue9_quick_navigation_does_not_flash_a_panel() {
        use std::time::Duration;
        assert!(BridgeEngine::present_site_window(true, false, false, Duration::ZERO));
        assert!(BridgeEngine::present_site_window(false, true, false, Duration::ZERO));
        assert!(!BridgeEngine::present_site_window(false, false, false, Duration::from_millis(5500)));
        assert!(BridgeEngine::present_site_window(false, false, false, Duration::from_secs(6)));
        assert!(BridgeEngine::present_site_window(false, false, true, Duration::from_millis(1200)));

        // Explicit `/challenge` (`force_refresh=true`) opens immediately once the main-frame challenge arrives,
        // without flashing a blank window before challenge status is observed, while reactive checks keep 1.2s grace.
        assert!(BridgeEngine::present_site_window_with_force(false, false, true, true, Duration::ZERO));
        assert!(!BridgeEngine::present_site_window_with_force(false, false, false, true, Duration::ZERO));
        assert!(!BridgeEngine::present_site_window_with_force(false, false, true, false, Duration::from_millis(500)));
        assert!(BridgeEngine::present_site_window_with_force(false, false, true, false, Duration::from_millis(1200)));
    }

    #[test]
    fn slow_direct_under_vpn_stall_triggers_only_after_8s_on_unexchanged_force_direct_with_vpn() {
        let mut transport = VerificationTransport::default();
        let challenged_status = json!({
            "mainFrameChallenge": true,
            "interactiveRequired": false,
            "cancelled": false,
            "userReloading": false
        });
        // Under 8s: never triggers
        assert!(!transport.slow_direct_under_vpn_stall(
            &challenged_status,
            Some((Duration::from_secs(1), "connecting")),
            Duration::from_secs(7),
            true,
            true,
            true,
        ));
        // Wrong mode or no VPN/proxy: never triggers
        assert!(!transport.slow_direct_under_vpn_stall(
            &challenged_status,
            None,
            Duration::from_secs(10),
            true,
            false,
            true,
        ));
        assert!(!transport.slow_direct_under_vpn_stall(
            &challenged_status,
            None,
            Duration::from_secs(10),
            true,
            true,
            false,
        ));
        // Tunnel already exchanged bytes (Turnstile widget is loading normally): never triggers
        assert!(!transport.slow_direct_under_vpn_stall(
            &challenged_status,
            Some((Duration::from_secs(2), "exchanged")),
            Duration::from_secs(10),
            true,
            true,
            true,
        ));
        // User clicked reload or closed modal: never triggers
        assert!(!transport.slow_direct_under_vpn_stall(
            &json!({ "mainFrameChallenge": true, "userReloading": true }),
            None,
            Duration::from_secs(10),
            true,
            true,
            true,
        ));
        assert!(!transport.slow_direct_under_vpn_stall(
            &json!({ "mainFrameChallenge": true, "cancelled": true }),
            None,
            Duration::from_secs(10),
            true,
            true,
            true,
        ));
        // >=8s on force_direct + active proxy/VPN while tunnel is still connecting/absent -> triggers bidirectional rescue
        assert!(transport.slow_direct_under_vpn_stall(
            &challenged_status,
            Some((Duration::from_secs(2), "connecting")),
            Duration::from_secs(8),
            true,
            true,
            true,
        ));
        // Healthy established TLS tunnel gets 14s grace so normal 8-12s Turnstile loads don't false-alarm
        assert!(!transport.slow_direct_under_vpn_stall(
            &challenged_status,
            Some((Duration::from_secs(2), "established")),
            Duration::from_secs(8),
            true,
            true,
            true,
        ));
        assert!(transport.slow_direct_under_vpn_stall(
            &challenged_status,
            Some((Duration::from_secs(2), "established")),
            Duration::from_secs(14),
            true,
            true,
            true,
        ));
        // Once interactive Turnstile checkbox is visible, latches interaction and never interrupts
        assert!(!transport.slow_direct_under_vpn_stall(
            &json!({ "mainFrameChallenge": true, "interactiveRequired": true }),
            None,
            Duration::from_secs(12),
            true,
            true,
            true,
        ));
        assert!(!transport.slow_direct_under_vpn_stall(
            &challenged_status,
            None,
            Duration::from_secs(15),
            true,
            true,
            true,
        ));
    }

    #[test]
    fn issue9_home_proof_does_not_survive_restoration_rotation_or_expiry() {
        let mut state = PersistedState::default();
        state.current_user = BridgeEngine::user_from_json(&json!({"id":1,"username":"fixture"}));
        state.raw_cookies = "_t=first".into();
        let engine = BridgeEngine::new(state);
        let now = std::time::Instant::now();
        assert_eq!(engine.recent_browser_login_ms(now), 0);
        engine.note_browser_login(now);
        assert_eq!(engine.recent_browser_login_ms(now), 8000);
        assert_eq!(engine.recent_browser_login_ms(now + std::time::Duration::from_secs(9)), 0);
        engine.state.lock().unwrap().raw_cookies = "_t=second".into();
        assert_eq!(engine.recent_browser_login_ms(now), 0);
        engine.note_browser_login(now);
        engine.session_generation.fetch_add(1, Ordering::SeqCst);
        assert_eq!(engine.recent_browser_login_ms(now), 0);
    }

    #[tokio::test]
    async fn issue9_background_auth_burst_shares_checks_but_not_rotated_credentials() {
        let mut state = PersistedState::default();
        state.current_user = BridgeEngine::user_from_json(&json!({"id":1,"username":"fixture"}));
        state.raw_cookies = "_t=first".into();
        let engine = BridgeEngine::new(state);
        let calls = AtomicUsize::new(0);
        let check = || async {
            calls.fetch_add(1, Ordering::SeqCst);
            tokio::task::yield_now().await;
            false
        };
        let (a,b) = tokio::join!(
            engine.shared_session_recovery(1, 1, true, check()),
            engine.shared_session_recovery(1, 1, true, check()),
        );
        assert!(!a && !b);
        assert!(!engine.shared_session_recovery(1, 1, true, check()).await);
        assert_eq!(calls.load(Ordering::SeqCst), 1);
        engine.state.lock().unwrap().raw_cookies = "_t=second".into();
        assert!(!engine.shared_session_recovery(1, 1, true, check()).await);
        assert_eq!(calls.load(Ordering::SeqCst), 2);
        assert!(!engine.shared_session_recovery(1, 1, false, check()).await);
        assert_eq!(calls.load(Ordering::SeqCst), 3, "fresh foreground signals must still be checked");
        engine.next_nav_nonce();
        assert!(!engine.shared_session_recovery(1, 1, true, check()).await);
        assert!(!engine.shared_session_recovery(1, 2, true, check()).await);
        engine.session_generation.fetch_add(1, Ordering::SeqCst);
        assert!(!engine.shared_session_recovery(1, 2, true, check()).await);
        assert!(!engine.shared_session_recovery(2, 2, true, check()).await);
        assert_eq!(calls.load(Ordering::SeqCst), 5);
        assert!(!engine.shared_session_recovery(2, 2, false, async {
            engine.state.lock().unwrap().raw_cookies = "_t=third".into();
            true
        }).await, "do not replay on evidence from the previous credential");
    }

    #[test]
    fn issue9_passive_confirmation_throttle_is_scoped_to_the_credential() {
        let engine = BridgeEngine::new(PersistedState::default());
        let mut rt = engine.inner.lock().unwrap();
        let now = Instant::now();
        assert!(rt.begin_expiry_check([1; 32], now));
        assert!(!rt.begin_expiry_check([1; 32], now + Duration::from_secs(2)));
        assert!(rt.begin_expiry_check([2; 32], now + Duration::from_secs(2)));
        assert!(rt.begin_expiry_check([2; 32], now + Duration::from_secs(27)));
        rt.verifying = true;
        assert!(!rt.begin_expiry_check([3; 32], now + Duration::from_secs(28)));
    }

    #[test]
    fn issue9_visit_tracking_does_not_change_the_challenge_owner() {
        let key = |generation, url| BridgeEngine::challenge_read_key(generation, "GET", url);
        let original = key(1, "https://linux.do/t/42.json");
        assert_eq!(original, key(1, "https://linux.do/t/42.json?track_visit=true"));
        assert_ne!(original, key(2, "https://linux.do/t/42.json"));
        assert_ne!(original, key(1, "https://linux.do/t/42.json?filter=summary"));
    }

    #[test]
    fn session_probe_429s_pause_drafts_without_claiming_verification_or_shortening_wait() {
        let engine = BridgeEngine::new(PersistedState::default());
        let now = Instant::now();
        let mut rt = engine.inner.lock().unwrap();
        assert!(BridgeRuntime::is_passive_poll(true, "POST", "https://linux.do/drafts.json"));
        assert!(!rt.note_probe_fault(&json!({"status":404,"sessionGuest":true}), now));
        assert!(rt.note_probe_fault(&json!({"fault":{"status":429,"stage":"home","challenge":"challenge"}}), now));
        assert!(rt.background_backoff(now).unwrap().is_challenge);
        assert!(!rt.cf_attention_notified);
        assert!(rt.request_backoff_for(now, None).is_none());
        rt.pause_background(now + Duration::from_secs(10));
        assert!(rt.background_backoff(now + Duration::from_secs(20)).is_some());
        assert!(rt.note_probe_fault(&json!({"fault":{"status":429,"retryAfter":"0","rateLimitReset":"75"}}), now));
        assert!(rt.background_backoff(now + Duration::from_secs(35)).is_some());
        assert!(rt.background_backoff(now + Duration::from_secs(76)).is_none());
        rt.uncertain_session = Some(([1; 32], now + Duration::from_secs(30)));
        assert!(rt.writes_paused(Some([1; 32]), now));
        assert!(!rt.writes_paused(Some([2; 32]), now));
        assert!(!rt.writes_paused(Some([1; 32]), now + Duration::from_secs(31)));
    }

    #[test]
    fn first_matching_explicit_retry_only_per_challenge() {
        let engine = BridgeEngine::new(PersistedState::default());
        let now = Instant::now();
        engine.record_operation_challenge(true, None, false, now, Some(17), false);
        let mut rt = engine.inner.lock().unwrap();
        assert!(!rt.claim_retry(now, Some(17), false));
        assert!(!rt.claim_retry(now, Some(18), true));
        assert!(rt.claim_retry(now, Some(17), true));
        assert!(!rt.claim_retry(now, Some(17), true));
        assert!(rt.claim_retry(now + Duration::from_secs(31), Some(17), true));
    }

    #[test]
    fn issue9_local_retry_preserves_only_the_original_challenged_read() {
        let engine = BridgeEngine::new(PersistedState::default());
        let now = Instant::now();
        engine.record_operation_challenge(true, None, false, now, Some(17), false);
        let mut rt = engine.inner.lock().unwrap();
        let local = rt.request_backoff_for(now, Some(17)).unwrap();
        assert!(rt.request_backoff_for_dispatch(now, Some(17), true).is_none());
        assert!(rt.request_backoff_for_dispatch(now, Some(18), true).is_some());
        assert!(rt.request_backoff_for_dispatch(now, None, true).is_some());
        assert!(local.is_challenge && local.diag.unwrap().is_challenge_429);
        assert!(!rt.request_backoff_for(now, Some(18)).unwrap().is_challenge);
        assert!(!rt.request_backoff_for(now, None).unwrap().is_challenge);
        assert!(rt.request_backoff_for(now + Duration::from_secs(30), Some(17)).is_none());
        rt.extend_rate_limit(now, Duration::from_secs(75));
        assert!(rt.request_backoff_for_dispatch(now, Some(17), true).is_some());
        assert!(!rt.request_backoff_for(now, Some(17)).unwrap().is_challenge);
    }

    #[test]
    fn passive_expiry_discards_observations_after_rotation_switch_or_site_window() {
        let mut state = PersistedState::default();
        state.current_user = BridgeEngine::user_from_json(&json!({"id":1,"username":"fixture"}));
        state.raw_cookies = "_t=first".into();
        let engine = BridgeEngine::new(state);
        let identity = engine.passive_identity(1, 1).unwrap();
        engine.state.lock().unwrap().raw_cookies = "_t=second".into();
        assert_ne!(engine.passive_identity(1, 1), Some(identity));
        engine.next_nav_nonce();
        assert!(engine.passive_identity(1, 1).is_none());
        engine.session_generation.fetch_add(1, Ordering::SeqCst);
        assert!(engine.passive_identity(1, 2).is_none());
        engine.state.lock().unwrap().account_change_pending = true;
        assert!(engine.passive_identity(2, 2).is_none());
    }

    #[test]
    fn explicit_verification_opens_the_topic_or_forum_home() {
        assert_eq!(BridgeEngine::verification_page(Some("https://linux.do/t/1895432.json?track_visit=true")), "https://linux.do/t/1895432");
        assert_eq!(BridgeEngine::verification_page(Some("https://linux.do/posts.json")), "https://linux.do/");
        assert_eq!(BridgeEngine::verification_page(None), "https://linux.do/");
    }

    #[test]
    fn later_rate_limit_survives_shorter_response_and_verification() {
        let eng = BridgeEngine::new(PersistedState::default());
        let t = Instant::now();
        eng.inner.lock().unwrap().extend_rate_limit(t, Duration::from_secs(75));
        {
            let _guard = VerifyingFlagGuard::enter(&eng.inner, false);
            eng.inner.lock().unwrap().extend_rate_limit(t + Duration::from_secs(1), Duration::from_secs(3));
        }
        let rt = eng.inner.lock().unwrap();
        let response = rt.rate_limit_response(t + Duration::from_secs(5)).unwrap();
        assert_eq!(response.status, 429);
        assert_eq!(response.rate_limited_ms, Some(70_000));
        assert!(!response.is_challenge);
        assert!(rt.rate_limit_response(t + Duration::from_secs(75)).is_none());
    }

    #[test]
    fn healthy_foreground_read_after_429_clears_stale_rate_limit_without_racing_newer_429() {
        let eng = BridgeEngine::new(PersistedState::default());
        let t = Instant::now();
        let epoch_before_429 = eng.inner.lock().unwrap().rate_limit_epoch;
        eng.inner
            .lock()
            .unwrap()
            .extend_rate_limit(t, Duration::from_secs(1822));
        let epoch_after_429 = eng.inner.lock().unwrap().rate_limit_epoch;

        // An in-flight read dispatched BEFORE the 429 must NOT clear the newer 429.
        eng.inner
            .lock()
            .unwrap()
            .clear_rate_limit_if_epoch(epoch_before_429);
        assert!(eng
            .inner
            .lock()
            .unwrap()
            .rate_limit_response(t + Duration::from_secs(5))
            .is_some());

        // A foreground read dispatched AFTER the 429 succeeding with 200 OK clears stale wait immediately.
        eng.inner
            .lock()
            .unwrap()
            .clear_rate_limit_if_epoch(epoch_after_429);
        assert!(eng
            .inner
            .lock()
            .unwrap()
            .rate_limit_response(t + Duration::from_secs(5))
            .is_none());
    }

    #[test]
    fn verifying_flag_guard_and_discourse_url_encoded_rsa_callback_roundtrip() {
        let eng = BridgeEngine::new(PersistedState::default());
        assert!(!eng.inner.lock().unwrap().verifying);
        {
            let _g = VerifyingFlagGuard::enter(&eng.inner, false);
            assert!(eng.inner.lock().unwrap().verifying);
        }
        assert!(!eng.inner.lock().unwrap().verifying);

        // Verify diagnostic runtime snapshot reports healthy initial policy state
        let snap = eng.diag_runtime_snapshot();
        assert_eq!(snap.session_generation, 1);
        assert_eq!(snap.verify_round, 0);
        assert_eq!(snap.verify_consecutive_failures, 0);
        assert!(!snap.verify_ineffective_breaker);
        assert!((snap.pacer_rate_per_sec - 2.0).abs() < 0.01);

        // Simulate Ruby Discourse CGI.escape(Base64.encode64(...)) with 60-col `%0A` line wraps and `+`/`/`/`=`
        use base64::engine::general_purpose::STANDARD as B64;
        use base64::Engine;
        use rand::rngs::OsRng;
        use rsa::pkcs8::DecodePublicKey;
        use rsa::{Pkcs1v15Encrypt, RsaPublicKey};

        let (pub_pem, priv_b64) = crate::crypto_rsa::generate_rsa_keypair().unwrap();
        let pub_key = RsaPublicKey::from_public_key_pem(&pub_pem).unwrap();
        let raw_json = r#"{"nonce":"nonce_7788","one_time_password":"otp_token_991122"}"#;
        let cipher = pub_key
            .encrypt(&mut OsRng, Pkcs1v15Encrypt, raw_json.as_bytes())
            .unwrap();
        let wrapped_b64 = B64
            .encode(&cipher)
            .as_bytes()
            .chunks(60)
            .map(|c| std::str::from_utf8(c).unwrap())
            .collect::<Vec<_>>()
            .join("\n")
            + "\n";
        let cgi_escaped = wrapped_b64
            .replace('+', "%2B")
            .replace('/', "%2F")
            .replace('=', "%3D")
            .replace('\n', "%0A");
        let decoded = BridgeEngine::url_decode(&cgi_escaped);
        let plain = crate::crypto_rsa::decrypt_rsa_pkcs1v15(&priv_b64, &decoded).unwrap();
        assert_eq!(plain, raw_json);
    }

    #[test]
    fn cf_challenge_classifier_separates_cf_429_from_discourse_json_429() {
        // 1. CF managed challenge on 429 MUST be classified as CF challenge (never blind rate-limit loop)
        assert!(BridgeEngine::is_cf_challenge_response(
            429,
            "challenge",
            "text/html; charset=UTF-8",
            "<html><title>Just a moment...</title></html>"
        ));
        assert!(BridgeEngine::is_cf_challenge_response(
            429,
            "",
            "text/html; charset=UTF-8",
            "<!DOCTYPE html><html><head><title>Just a moment...</title></head><script>window._cf_chl_opt={};</script></html>"
        ));
        // 2. Genuine Discourse JSON 429 (e.g., reaction toggle / reply cooldown) MUST NOT be classified as CF challenge
        assert!(!BridgeEngine::is_cf_challenge_response(
            429,
            "",
            "application/json; charset=utf-8",
            r#"{"errors":["您执行此操作的次数过多。请等待 29 秒后再试。"],"error_type":"rate_limit","extras":{"wait_seconds":29}}"#
        ));
        // 3. Genuine Discourse JSON 403 MUST NOT be classified as CF challenge, while CF 403 IS
        assert!(!BridgeEngine::is_cf_challenge_response(
            403,
            "",
            "application/json; charset=utf-8",
            r#"{"errors":["You need to be logged in"]}"#
        ));
        assert!(BridgeEngine::is_cf_challenge_response(
            403,
            "challenge",
            "text/html; charset=UTF-8",
            "<html><title>Just a moment...</title></html>"
        ));
    }

    #[test]
    fn auth_sensitive_404_and_unauth_classifiers_cover_pm_and_mark_read() {
        assert!(BridgeEngine::is_auth_sensitive_404_path(
            "https://linux.do/t/3209343.json?track_visit=true"
        ));
        assert!(BridgeEngine::is_auth_sensitive_404_path(
            "https://linux.do/session/current.json"
        ));
        assert!(BridgeEngine::is_auth_sensitive_404_path(
            "https://linux.do/topics/private-messages/jedilus.json"
        ));
        assert!(!BridgeEngine::is_auth_sensitive_404_path(
            "https://linux.do/latest.json?no_definitions=true"
        ));
        assert!(BridgeEngine::is_unauthenticated_response(
            403,
            r#"{"errors":["You need to be logged in to do that."],"error_type":"not_logged_in"}"#
        ));
        assert!(!BridgeEngine::is_unauthenticated_response(
            404,
            r#"{"errors":["The requested URL or resource could not be found."],"error_type":"not_found"}"#
        ));
    }

    #[test]
    fn qr_login_uri_codec_matches_mobile_v2_contract() {
        let now = 1_795_436_436_560u64;
        let uri = encode_qr_login_uri("api_key_abc123", "otp_xyz_789", "测试佬友_01", 0);
        assert!(is_qr_login_uri(&uri));
        let parsed = parse_qr_login_uri(&uri, now).expect("valid lindo qr-login URI");
        assert_eq!(parsed.version, 2);
        assert_eq!(parsed.api_key, "api_key_abc123");
        assert_eq!(parsed.otp, "otp_xyz_789");
        assert_eq!(parsed.username, "测试佬友_01");
        assert_eq!(parsed.expires_at_epoch_ms, 0);

        let future_uri = "lindo://qr-login?v=2&k=lk_001&o=lo_002&u=lindo_user&exp=1895436436560";
        assert!(is_qr_login_uri(future_uri));
        let future_parsed = parse_qr_login_uri(future_uri, now).expect("valid lindo URI");
        assert_eq!(future_parsed.api_key, "lk_001");
        assert_eq!(future_parsed.otp, "lo_002");
        assert_eq!(future_parsed.username, "lindo_user");
        assert_eq!(future_parsed.expires_at_epoch_ms, 1_895_436_436_560);

        let triple_slash = "lindo:///qr-login?v=2&k=k3&o=o3&u=alice&exp=0";
        assert!(is_qr_login_uri(triple_slash));
        assert_eq!(parse_qr_login_uri(triple_slash, now).unwrap().username, "alice");

        // Reject expired, unsupported version, missing fields, and unrelated URLs
        let expired = "lindo://qr-login?v=2&k=k1&o=o1&u=bob&exp=1700000000000";
        assert_eq!(
            parse_qr_login_uri(expired, now).unwrap_err(),
            "登录二维码已过期，请重新生成"
        );
        let bad_ver = "lindo://qr-login?v=3&k=k1&o=o1&u=bob&exp=0";
        assert_eq!(
            parse_qr_login_uri(bad_ver, now).unwrap_err(),
            "二维码版本不受支持，请升级客户端"
        );
        let missing_otp = "lindo://qr-login?v=2&k=k1&u=bob&exp=0";
        assert_eq!(
            parse_qr_login_uri(missing_otp, now).unwrap_err(),
            "无效的登录二维码"
        );
        assert!(!is_qr_login_uri("https://linux.do/latest"));
        assert_eq!(
            parse_qr_login_uri("https://linux.do/latest", now).unwrap_err(),
            "不是 Lindo 登录二维码"
        );

        let def_prefs = crate::legacy::UserPreferences::default();
        assert_eq!(def_prefs.theme_option, "WARM_ORANGE");
        assert!(def_prefs.compact_feed);
    }

    #[test]
    fn media_cache_clear_resets_entries_and_reports_freed_bytes() {
        let mut cache = MediaCacheState::default();
        cache.insert(
            "https://linux.do/uploads/a.png".to_string(),
            ForumMediaPayload {
                status: 200,
                content_type: "image/png".to_string(),
                data_base64: "AAAA".repeat(64),
            },
        );
        cache.insert(
            "https://linux.do/uploads/b.png".to_string(),
            ForumMediaPayload {
                status: 200,
                content_type: "image/png".to_string(),
                data_base64: "BBBB".repeat(32),
            },
        );
        assert_eq!(cache.entries.len(), 2);
        assert_eq!(cache.total_bytes, 256 + 128);

        let (entries, bytes) = cache.clear();
        assert_eq!(entries, 2);
        assert_eq!(bytes, 384);
        assert_eq!(cache.entries.len(), 0);
        assert!(cache.order.is_empty());
        assert_eq!(cache.total_bytes, 0);
    }

    #[test]
    fn guest_welcome_prewarm_guard_blocks_proactive_escalation_for_cold_start_and_near_expiry() {
        assert!(!should_allow_proactive_prewarm(false));
        assert!(should_allow_proactive_prewarm(true));

        // Unauthenticated Welcome screen: cold_start & near_expiry MUST stay Silent
        assert_eq!(
            resolve_proactive_cf_presentation("cold_start", false, true, false),
            VerifyPresentation::Silent
        );
        assert_eq!(
            resolve_proactive_cf_presentation("near_expiry", false, true, false),
            VerifyPresentation::Silent
        );

        // Authenticated user with visible window & closed composer: Proactive allowed
        assert_eq!(
            resolve_proactive_cf_presentation("cold_start", true, true, false),
            VerifyPresentation::Proactive
        );
        assert_eq!(
            resolve_proactive_cf_presentation("near_expiry", true, true, false),
            VerifyPresentation::Proactive
        );

        // Composer open or hidden window stays Silent even when authenticated
        assert_eq!(
            resolve_proactive_cf_presentation("cold_start", true, true, true),
            VerifyPresentation::Silent
        );
        assert_eq!(
            resolve_proactive_cf_presentation("cold_start", true, false, false),
            VerifyPresentation::Silent
        );

        // Non-prewarm explicit/foreground triggers still escalate normally
        assert_eq!(
            resolve_proactive_cf_presentation("route_changed", false, true, false),
            VerifyPresentation::Proactive
        );
    }

    #[test]
    fn committing_a_login_keeps_cookies_progress_and_drafts_with_their_owner() {
        let profile = |name: &str| BridgeEngine::user_from_json(&json!({"username":name,"id":7})).unwrap();
        let mut state = PersistedState::default();
        BridgeEngine::apply_authenticated_session(&mut state, profile("alice"), "_t=first".into());
        state.read_floors.insert("10".into(), 6);
        state.drafts.insert("reply".into(), serde_json::from_value(json!({
            "key":"reply", "action":"REPLY", "raw":"alice's draft"
        })).unwrap());

        state.account_change_pending = true;
        let interrupted: PersistedState = serde_json::from_value(serde_json::to_value(&state).unwrap()).unwrap();
        assert!(interrupted.account_change_pending);
        assert_eq!(interrupted.raw_cookies, "_t=first");
        BridgeEngine::apply_authenticated_session(&mut state, profile("bob"), "_t=second".into());
        assert!(!state.account_change_pending);
        assert_eq!(state.raw_cookies, "_t=second");
        assert!(state.drafts.is_empty() && state.read_floors.is_empty());
        state.read_floors.insert("20".into(), 9);
        BridgeEngine::apply_authenticated_session(&mut state, profile("BOB"), "_t=rotated".into());
        assert_eq!(state.read_floors["20"], 9);
        apply_switch_saved_account_state(&mut state, "alice").unwrap();
        assert_eq!(state.raw_cookies, "_t=first");
        assert_eq!(state.drafts["reply"].raw, "alice's draft");
        assert_eq!(state.read_floors["10"], 6);
        apply_switch_saved_account_state(&mut state, "bob").unwrap();
        assert_eq!(state.raw_cookies, "_t=rotated");
        assert_eq!(state.read_floors["20"], 9);
    }

    #[test]
    fn login_requires_a_root_forum_session_cookie() {
        let cookie = |domain, path, name, value, host| json!({
            "domain":domain, "path":path, "name":name, "value":value, "hostOnly":host
        });
        let mut cookies = vec![
            cookie("connect.linux.do", "/", "_t", "other", true),
            cookie("linux.do", "/path", "_t", "scoped", true),
            cookie("linux.do", "/", "_forum_session", "forum", true),
        ];
        assert_eq!(BridgeEngine::forum_account_cookies(&json!({"cookies":cookies})), None);
        cookies.push(cookie("linux.do", "/", "_t", "active", true));
        cookies.push(cookie(".linux.do", "/", "_t", "domain", false));
        assert_eq!(BridgeEngine::forum_account_cookies(&json!({"cookies":cookies})).as_deref(),
            Some("_t=active; _forum_session=forum"));
    }

    #[test]
    fn extract_current_user_populates_admin_and_moderator_staff_flags() {
        let staff_json = r#"{
            "current_user": {
                "id": 7,
                "username": "mod_alice",
                "name": "Alice",
                "avatar_template": "/a.png",
                "trust_level": 4,
                "admin": true,
                "moderator": true
            }
        }"#;
        let staff = BridgeEngine::extract_current_user(staff_json).expect("staff profile");
        assert_eq!(staff.username, "mod_alice");
        assert!(staff.admin);
        assert!(staff.moderator);

        let regular_json = r#"{
            "current_user": {
                "id": 8,
                "username": "regular_bob",
                "name": "Bob",
                "avatar_template": "/b.png",
                "trust_level": 2
            }
        }"#;
        let regular = BridgeEngine::extract_current_user(regular_json).expect("regular profile");
        assert_eq!(regular.username, "regular_bob");
        assert!(!regular.admin);
        assert!(!regular.moderator);
    }

    #[test]
    fn fast_close_status_defense_in_depth_allows_early_200_and_blocks_cf_or_http_errors() {
        let forum_page = json!({ "forum": true });

        // Early forum pass succeeds during loading=true on Win/Linux (no mainFrameStatus) and macOS (0 or 2xx/3xx).
        for ok_status in [
            json!({ "loading": true }),
            json!({ "loading": true, "mainFrameStatus": 0, "mainFrameChallenge": false }),
            json!({ "loading": true, "mainFrameStatus": 200, "mainFrameChallenge": false, "originCommitted": true }),
            json!({ "loading": false, "mainFrameStatus": 304, "mainFrameChallenge": false }),
        ] {
            assert_eq!(
                BridgeEngine::verification_result_with_status(&forum_page, &ok_status, false),
                Some(true),
                "expected pass for status {ok_status}"
            );
        }

        // Defense-in-depth blocks false positives whenever main frame was challenged or returned HTTP >= 400.
        for blocked_status in [
            json!({ "loading": false, "mainFrameStatus": 403, "mainFrameChallenge": true }),
            json!({ "loading": false, "mainFrameStatus": 200, "mainFrameChallenge": true }),
            json!({ "loading": false, "mainFrameStatus": 404, "mainFrameChallenge": false }),
            json!({ "loading": false, "mainFrameStatus": 429, "mainFrameChallenge": true }),
            json!({ "loading": false, "mainFrameStatus": 503, "mainFrameChallenge": false }),
        ] {
            assert_eq!(
                BridgeEngine::verification_result_with_status(&forum_page, &blocked_status, false),
                None,
                "open window must not pass on blocked status {blocked_status}"
            );
            assert_eq!(
                BridgeEngine::verification_result_with_status(&forum_page, &blocked_status, true),
                Some(false),
                "closed window must return false on blocked status {blocked_status}"
            );
        }

        // JS probe behavior (forum markers, passive Turnstile widget classification) is tested
        // directly by executing the probe in `scripts/test-web-verification-probe.mjs`.
    }

    #[test]
    fn previous_forum_document_cannot_resolve_a_pending_navigation() {
        let previous = json!({"forum":true,"challenge":false});
        for loading in [true, false] {
            let pending = json!({"documentPending":true,"loading":loading,"mainFrameStatus":0});
            assert!(BridgeEngine::should_skip_verify_evaluate(&pending, false));
            assert!(BridgeEngine::should_skip_verify_evaluate(&pending, true));
            assert_eq!(BridgeEngine::verification_result_with_status(&previous, &pending, false), None);
            assert_eq!(BridgeEngine::verification_result_with_status(&previous, &pending, true), Some(false));
        }
        let committed = json!({"documentPending":false,"loading":true,"mainFrameStatus":200});
        assert!(!BridgeEngine::should_skip_verify_evaluate(&committed, false));
        assert_eq!(BridgeEngine::verification_result_with_status(&previous, &committed, false), Some(true));
    }

    #[test]
    fn adaptive_verify_poll_interval_and_finalize_script_cover_fast_close_path() {
        assert_eq!(
            BridgeEngine::verify_poll_interval(true, false, false),
            Duration::from_millis(100)
        );
        assert_eq!(
            BridgeEngine::verify_poll_interval(false, true, false),
            Duration::from_millis(100)
        );
        assert_eq!(
            BridgeEngine::verify_poll_interval(false, false, false),
            Duration::from_millis(200)
        );
        assert_eq!(
            BridgeEngine::verify_poll_interval(true, true, true),
            Duration::from_millis(200)
        );

        assert_eq!(MAX_MEDIA_BRIDGE_FETCH_BYTES, 12 * 1024 * 1024);
        assert_ne!(
            BridgeEngine::build_post_verify_finalize_script("win-123", "alice", true),
            BridgeEngine::build_post_verify_finalize_script("win-123", "alice", false)
        );

        assert!(BridgeEngine::should_skip_verify_evaluate(
            &json!({ "mainFrameChallenge": true, "mainFrameStatus": 403 }),
            false
        ));
        assert!(BridgeEngine::should_skip_verify_evaluate(
            &json!({ "mainFrameChallenge": false, "mainFrameStatus": 429 }),
            false
        ));
        assert!(!BridgeEngine::should_skip_verify_evaluate(
            &json!({ "mainFrameChallenge": false, "mainFrameStatus": 200 }),
            false
        ));
        assert!(!BridgeEngine::should_skip_verify_evaluate(
            &json!({ "mainFrameChallenge": true, "mainFrameStatus": 403 }),
            true
        ));
        assert_eq!(
            BridgeEngine::verify_poll_interval_for_state(false, true, false, true),
            Duration::from_millis(650)
        );
        assert_eq!(
            BridgeEngine::verify_poll_interval_for_state(false, false, true, true),
            Duration::from_millis(650)
        );
        assert_eq!(
            BridgeEngine::verify_poll_interval_for_state(true, false, false, true),
            Duration::from_millis(100)
        );

        // Sub-path non-challenge 403/404/410 redirects once to forum root via the canonical
        // runtime state machine without weakening root or post-Turnstile `/challenge` gates.
        use crate::domains::verify_routing::{VerifyMainFrameAction, VerifySessionStateMachine};
        let mut sm_404 =
            VerifySessionStateMachine::new("https://linux.do/t/3304843", false, false, None);
        assert_eq!(
            sm_404.step_main_frame_status(Some(404), false, false, false, false),
            VerifyMainFrameAction::RedirectDeletedSubpathToRoot
        );
        assert_eq!(
            sm_404.step_main_frame_status(Some(404), false, false, false, false),
            VerifyMainFrameAction::ContinuePolling
        );
        let mut sm_403 =
            VerifySessionStateMachine::new("https://linux.do/t/3304843", false, false, None);
        assert_eq!(
            sm_403.step_main_frame_status(Some(403), false, false, false, true),
            VerifyMainFrameAction::ContinuePolling
        );
        assert_eq!(
            sm_403.step_main_frame_status(Some(403), false, false, false, false),
            VerifyMainFrameAction::RedirectDeletedSubpathToRoot
        );
        let mut sm_root =
            VerifySessionStateMachine::new("https://linux.do/", false, false, None);
        assert_eq!(
            sm_root.step_main_frame_status(Some(404), false, false, false, false),
            VerifyMainFrameAction::ContinuePolling
        );
        let mut sm_chl =
            VerifySessionStateMachine::new("https://linux.do/t/3304843", false, false, None);
        assert_eq!(
            sm_chl.step_main_frame_status(Some(403), true, false, false, false),
            VerifyMainFrameAction::ContinuePolling
        );
        let mut sm_429 =
            VerifySessionStateMachine::new("https://linux.do/t/3304843", false, false, None);
        assert_eq!(
            sm_429.step_main_frame_status(Some(429), false, false, false, false),
            VerifyMainFrameAction::ContinuePolling
        );
        // Subtraction root-cause contract (aligned with Android `handleChallengeRoute404`):
        // After solving Turnstile (`saw_challenge=true`), `/challenge` returning non-challenge HTTP 404
        // MUST settle `cf_clearance` in-place with mask welded shut (`HoldMaskAndSettleClearanceInPlace`)
        // and MUST NEVER trigger a secondary `navigate("https://linux.do/")` root fallback!
        let mut challenge_sm = VerifySessionStateMachine::new(
            "https://linux.do/challenge",
            false,
            true,
            Some("cf_old".to_string()),
        );
        assert_eq!(
            challenge_sm.step_main_frame_status(Some(404), false, true, true, true),
            VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace
        );
        assert_eq!(challenge_sm.target_url, "https://linux.do/challenge");

        // Deleted/restricted non-`/challenge` topic sub-paths still fall back once to `https://linux.do/`.
        let mut sm_410 =
            VerifySessionStateMachine::new("https://linux.do/t/3304843", false, false, None);
        assert_eq!(
            sm_410.step_main_frame_status(Some(410), false, false, false, true),
            VerifyMainFrameAction::RedirectDeletedSubpathToRoot
        );
        let mut sm_chl_404 =
            VerifySessionStateMachine::new("https://linux.do/challenge", false, true, None);
        assert_eq!(
            sm_chl_404.step_main_frame_status(Some(404), true, false, true, true),
            VerifyMainFrameAction::ContinuePolling
        );

        // Post-challenge manual-close salvage requires Closed + OriginRecovery::Ready + freshly rotated unchallenged cf_clearance.
        assert!(BridgeEngine::should_salvage_closed_verification_clearance(
            true,
            true,
            None,
            Some("cf_new_token"),
            false
        ));
        assert!(BridgeEngine::should_salvage_closed_verification_clearance(
            true,
            true,
            Some("cf_old_token"),
            Some("cf_new_token"),
            false
        ));
        assert!(!BridgeEngine::should_salvage_closed_verification_clearance(
            true,
            true,
            Some("cf_same"),
            Some("cf_same"),
            false
        ));
        assert!(!BridgeEngine::should_salvage_closed_verification_clearance(
            true,
            true,
            None,
            None,
            false
        ));
        assert!(!BridgeEngine::should_salvage_closed_verification_clearance(
            true,
            true,
            None,
            Some("   "),
            false
        ));
        assert!(!BridgeEngine::should_salvage_closed_verification_clearance(
            true,
            true,
            None,
            Some("cf_new_token"),
            true
        ));
        assert!(!BridgeEngine::should_salvage_closed_verification_clearance(
            true,
            false,
            None,
            Some("cf_new_token"),
            false
        ));
        assert!(!BridgeEngine::should_salvage_closed_verification_clearance(
            false,
            true,
            None,
            Some("cf_new_token"),
            false
        ));
    }

    #[tokio::test]
    async fn notify_verify_event_preserves_permit_without_lost_wakeup() {
        let eng = BridgeEngine::new(PersistedState::default());
        // Firing before the loop re-enters `select!` must store a permit so the next wait wakes immediately.
        eng.notify_verify_event();
        tokio::time::timeout(Duration::from_millis(50), eng.verify_event_notify.notified())
            .await
            .expect("notify_verify_event must not lose wakeups arriving mid-IPC");
    }

    #[test]
    fn verified_true_cookie_sync_promotes_rotated_cf_clearance_over_old_incumbent() {
        let t0 = 1_750_000_000_000u64;
        let mut auth = CfClearanceAuthority::from_persisted(
            "_t=tok; cf_clearance=old_ticket",
            t0 - 60_000,
            t0,
        );
        // Simulate old incumbent still sitting in cookie jar alongside freshly rotated `.linux.do` ticket.
        let candidates = vec![
            ("old_ticket".to_string(), false),
            ("new_rotated_ticket".to_string(), false),
        ];

        // With verified=false (old bug), sticky incumbent kept `old_ticket` instead of adopting rotated ticket.
        let non_verified = auth.select_winner(&candidates, false, t0);
        assert_eq!(non_verified.as_deref(), Some("old_ticket"));

        // With verified=true (post-verification sync), the freshly rotated `.linux.do` ticket is promoted immediately.
        let promoted = auth.select_winner(&candidates, true, t0 + 1_000);
        assert_eq!(promoted.as_deref(), Some("new_rotated_ticket"));
        assert_eq!(auth.incumbent.as_deref(), Some("new_rotated_ticket"));
        assert_eq!(auth.total_rotations, 1);

        // Challenged stale ticket is still strictly excluded even when verified=true.
        auth.note_challenged(Some("new_rotated_ticket"));
        let only_challenged = vec![("new_rotated_ticket".to_string(), false)];
        assert_eq!(auth.select_winner(&only_challenged, true, t0 + 2_000), None);
    }

    #[test]
    fn fg_challenge_429_passive_attention_preserves_incumbent_and_coalesces_bursts() {
        let eng = BridgeEngine::new(PersistedState::default());
        eng.cf_authority.lock().unwrap().confirm_healthy("healthy_incumbent_ticket", now_epoch_ms());
        let t0 = Instant::now();
        assert!(eng.record_fg_challenge_429_for_passive_attention(true, None, false, t0));
        assert!(!eng.record_fg_challenge_429_for_passive_attention(true, None, false, t0 + Duration::from_secs(29)));
        {
            let rt = eng.inner.lock().unwrap();
            assert_eq!(rt.challenge_429_streak, 1);
            assert_eq!(rt.fg_challenge_until, Some(t0 + Duration::from_secs(30)));
            assert!(rt.cf_attention_notified);
            assert!(!rt.verifying);
        }
        eng.record_fg_challenge_429_for_passive_attention(true, None, false, t0 + Duration::from_secs(30));
        assert_eq!(eng.inner.lock().unwrap().fg_challenge_until, Some(t0 + Duration::from_secs(90)));
        assert!(eng.cf_authority.lock().unwrap().has_healthy_incumbent());
        eng.reset_challenge_429_state();
        assert_eq!(eng.inner.lock().unwrap().fg_challenge_until, None);
    }

    #[test]
    fn recovery_cannot_be_confirmed_by_login_html_or_malformed_api_body() {
        assert!(!BridgeEngine::healthy_api_payload("<html>login</html>"));
        assert!(!BridgeEngine::healthy_api_payload(" {broken"));
        assert!(!BridgeEngine::healthy_api_payload(""));
        assert!(BridgeEngine::healthy_api_payload(" [{}]"));
        assert!(BridgeEngine::healthy_api_payload(r#"{"topic_list":{}}"#));
    }

    #[test]
    fn reading_time_reports_neither_create_nor_clear_user_write_challenges() {
        let eng = BridgeEngine::new(PersistedState::default());
        let now = Instant::now();
        eng.note_timing_response(now, true, None);
        eng.note_timing_response(now, true, Some(45_000));
        assert!(!eng.verify_coord.lock().unwrap().has_unresolved_write_challenge());
        assert!(!eng.bg_challenge_tracker.lock().unwrap().has_unresolved_write_challenges());
        eng.verify_coord.lock().unwrap().note_write_challenge();
        eng.note_timing_response(now, false, None);
        assert!(eng.verify_coord.lock().unwrap().has_unresolved_write_challenge());
        let rt = eng.inner.lock().unwrap();
        assert!(rt.request_backoff_for(now, None).is_none());
        assert_eq!(rt.background_backoff(now).unwrap().status, 403);
        assert_eq!(rt.background_backoff(now + Duration::from_secs(30)).unwrap().rate_limited_ms, Some(15_000));
        assert!(rt.background_backoff(now + Duration::from_secs(45)).is_none());
    }

    #[test]
    fn timings_hard_challenges_raise_isolated_reading_sync_hint_without_blocking_bg_writes() {
        let eng = BridgeEngine::new(PersistedState::default());
        assert!(!eng.note_timings_hard_challenge());
        assert!(!eng.note_timings_hard_challenge());
        assert!(eng.note_timings_hard_challenge());
        assert!(!eng.note_timings_hard_challenge());
        assert!(!eng.verify_coord.lock().unwrap().has_unresolved_write_challenge());
        assert!(!eng.bg_challenge_tracker.lock().unwrap().has_unresolved_write_challenges());
        {
            let rt = eng.inner.lock().unwrap();
            assert!(!rt.cf_attention_notified);
            let st = rt.screentrack.lock().unwrap();
            assert!(st.reading_sync_verify_needed);
            assert_eq!(st.consecutive_timings_hard_challenges, 4);
        }
        eng.clear_reading_sync_challenge_state(None);
        {
            let rt = eng.inner.lock().unwrap();
            let st = rt.screentrack.lock().unwrap();
            assert!(!st.reading_sync_verify_needed);
            assert_eq!(st.consecutive_timings_hard_challenges, 0);
        }
    }

    #[test]
    fn csrf_cooldown_is_local_only_when_marked_by_the_bridge() {
        let local = local_csrf_cooldown(&json!({"status":429,"localCooldown":true})).unwrap();
        assert_eq!(local.rate_limited_ms, None);
        let diag = local.diag.unwrap();
        assert!(diag.local_cooldown);
        assert_eq!(diag.target_dispatched, Some(false));
        assert!(local_csrf_cooldown(&json!({"status":429,"body":"{\"localCooldown\":true}"})).is_none());
    }

    #[test]
    fn zero_or_elapsed_retry_after_falls_through_to_reset_then_body() {
        let now = 1_900_000_000;
        for retry in ["0", "Wed, 21 Oct 2015 07:28:00 GMT", "2015-10-21T07:28:00Z"] {
            let mut reply = json!({"status":429, "retryAfter":retry});
            assert_eq!(server_wait_hint(&reply, now), None);
            reply["body"] = json!(r#"{"extras":{"wait_seconds":12}}"#);
            assert_eq!(server_wait_hint(&reply, now), Some((12000, "body")));
            for reset in ["8", "1900000008"] {
                reply["rateLimitReset"] = json!(reset);
                assert_eq!(server_wait_hint(&reply, now), Some((8000, "rate-limit-reset")));
            }
            reply["retryAfter"] = json!("2");
            assert_eq!(server_wait_hint(&reply, now), Some((2000, "retry-after")));
        }
    }

    #[test]
    fn reset_header_and_body_hints_preserve_their_provenance() {
        let mut reply = json!({"status":429, "responseSource":"csrf", "targetDispatched":false,
            "body":r#"{"extras":{"wait_seconds":8.17}}"#});
        assert_eq!(server_wait_hint(&reply, 0), Some((9000, "body")));
        reply["retryAfter"] = json!("bad");
        reply["rateLimitReset"] = json!("60");
        let hint = server_wait_hint(&reply, 0);
        assert_eq!(hint, Some((60000, "rate-limit-reset")));
        let diag = SiteHttpDiag::response_context(&reply, None, hint.map(|(_, source)| source));
        let fields = serde_json::to_value(diag).unwrap();
        assert_eq!(fields["responseSource"], "csrf");
        assert_eq!(fields["targetDispatched"], false);
        assert_eq!(fields["sharedCsrf"], false);
        reply["sharedCsrf"] = json!(true);
        assert!(SiteHttpDiag::response_context(&reply, None, None).shared_csrf);
        assert_eq!(fields["waitSource"], "rate-limit-reset");
        assert_eq!(fields["rateLimitReset"], "60");
        reply["retryAfter"] = json!("10");
        assert_eq!(server_wait_hint(&reply, 0), Some((10000, "retry-after")));
    }

    #[test]
    fn resume_poll_spacing_excludes_manual_reads_search_and_user_writes() {
        for url in [
            "https://linux.do/chat/api/me/channels", "https://linux.do/latest.json?no_definitions=true",
            "https://linux.do/t/42/posts.json?post_number=2&asc=true", "https://linux.do/session/current.json",
            "https://linux.do/notifications.json", "https://linux.do/new.json", "https://linux.do/unread.json",
        ] {
            assert!(BridgeRuntime::is_passive_poll(true, "GET", url));
            assert!(!BridgeRuntime::is_passive_poll(false, "GET", url));
        }
        assert!(BridgeRuntime::is_passive_poll(true, "POST", "https://linux.do/topics/timings"));
        for url in ["https://linux.do/search.json?q=x", "https://linux.do/t/42.json"] {
            assert!(!BridgeRuntime::is_passive_poll(true, "GET", url));
        }
        for url in ["https://linux.do/chat/api/channels/1/messages", "https://linux.do/posts.json"] {
            assert!(!BridgeRuntime::is_passive_poll(true, "POST", url));
            assert!(!BridgeRuntime::is_passive_poll(false, "POST", url));
        }
    }

    #[test]
    fn resume_poll_spacing_uses_actual_handoffs_and_preserves_longer_waits() {
        let eng = BridgeEngine::new(PersistedState::default());
        let mut rt = eng.inner.lock().unwrap();
        let t = Instant::now();
        let mut sent = Vec::new();
        for ms in [312, 1011, 1211, 1509, 3011] {
            let now = t + Duration::from_millis(ms);
            let dispatch = now + rt.passive_poll_wait(now);
            rt.last_passive_poll = Some(dispatch);
            sent.push(dispatch.duration_since(t).as_millis());
        }
        assert_eq!(sent, [312, 1011, 1511, 2011, 3011]);
        let at = rt.last_passive_poll.unwrap();
        rt.record_wait(at, 8_000, true, false);
        assert_eq!(rt.passive_poll_wait(at + Duration::from_millis(500)), Duration::ZERO);
        assert_eq!(rt.background_backoff(at + Duration::from_secs(1)).unwrap().rate_limited_ms, Some(7_000));
        assert!(rt.request_backoff_for(at, Some(42)).is_none());
    }

    #[test]
    fn queued_background_work_rechecks_challenge_and_server_wait_without_blocking_the_reader() {
        let eng = BridgeEngine::new(PersistedState::default());
        let t = Instant::now();
        let mut rt = eng.inner.lock().unwrap();
        assert!(rt.background_backoff(t).is_none());
        rt.record_wait(t, 9_000, true, false);
        let queued = t + Duration::from_secs(1);
        let limited = rt.background_backoff(queued).unwrap();
        assert_eq!(limited.status, 429);
        assert_eq!(limited.rate_limited_ms, Some(8_000));
        assert!(!limited.is_challenge);
        assert!(limited.diag.unwrap().local_cooldown);
        assert!(rt.request_backoff_for(queued, None).is_none());
        rt.bg_challenge_until = Some(t + Duration::from_secs(5));
        let challenge = rt.background_backoff(queued).unwrap();
        assert_eq!(challenge.status, 403);
        assert!(challenge.is_challenge && challenge.diag.unwrap().local_cooldown);
        assert!(rt.request_backoff_for(queued, Some(42)).is_none());
        assert_eq!(rt.background_backoff(t + Duration::from_secs(5)).unwrap().rate_limited_ms, Some(4_000));
        assert!(rt.background_backoff(t + Duration::from_secs(9)).is_none());
    }

    #[test]
    fn server_wait_survives_background_challenge_and_upload_retries() {
        let eng = BridgeEngine::new(PersistedState::default());
        let t = Instant::now();
        let mut rt = eng.inner.lock().unwrap();
        rt.record_wait(t, 75000, true, false);
        assert!(rt.background_read_wait_until.unwrap() >= t + Duration::from_secs(75));
        assert!(rt.request_backoff_for(t, None).is_none());
        rt.record_wait(t, 75000, false, true);
        assert!(rt.upload_backoff(t + Duration::from_secs(74)).is_some());
        assert!(rt.request_backoff_for(t, None).is_none());
        assert!(rt.upload_backoff(t + Duration::from_secs(75)).is_none());
    }

    #[test]
    fn passed_challenge_verification_clears_local_fg_challenge_backoff_without_clearing_server_rate_limit() {
        let eng = BridgeEngine::new(PersistedState::default());
        let t0 = Instant::now();
        assert!(eng.record_fg_challenge_429_for_passive_attention(true, None, false, t0));
        eng.inner
            .lock()
            .unwrap()
            .extend_rate_limit(t0, Duration::from_secs(45));

        // Unchallenged fallback (OriginReachedWithoutChallenge / saw_challenge == false) keeps local backoff.
        eng.apply_verified_site_window_cooldown_reset(false, false);
        {
            let rt = eng.inner.lock().unwrap();
            assert_eq!(rt.fg_challenge_until, Some(t0 + Duration::from_secs(30)));
            assert_eq!(rt.rate_limit_until, Some(t0 + Duration::from_secs(45)));
        }

        // Genuine challenge completion (saw_challenge == true) clears local fg_challenge_until
        // so immediate post-verify reload is not self-blocked, while preserving server rate_limit_until.
        eng.apply_verified_site_window_cooldown_reset(false, true);
        {
            let rt = eng.inner.lock().unwrap();
            assert_eq!(rt.fg_challenge_until, None);
            assert_eq!(rt.challenge_429_streak, 0);
            assert_eq!(rt.rate_limit_until, Some(t0 + Duration::from_secs(45)));
        }
    }

    #[test]
    fn discourse_json_429_and_retry_after_429_never_escalate_to_verification() {
        let eng = BridgeEngine::new(PersistedState::default());
        let t0 = Instant::now();

        // Discourse JSON 429 (with or without Retry-After) is never a CF challenge.
        let json_429_challenge = BridgeEngine::is_cf_challenge_response(
            429,
            "",
            "application/json; charset=utf-8",
            r#"{"errors":["操作过于频繁，请稍后再试"],"extras":{"wait_seconds":29}}"#,
        );
        assert!(!json_429_challenge);
        for i in 0..3 {
            assert!(!eng.record_fg_challenge_429_for_passive_attention(
                json_429_challenge,
                Some(29_000),
                false,
                t0 + Duration::from_secs(i),
            ));
            assert!(!eng.record_fg_challenge_429_for_passive_attention(
                json_429_challenge,
                None,
                false,
                t0 + Duration::from_secs(i),
            ));
        }

        // Even an HTML challenge-429 carrying an explicit server Retry-After must NOT escalate to verification.
        let html_429_challenge = BridgeEngine::is_cf_challenge_response(
            429,
            "challenge",
            "text/html; charset=UTF-8",
            "<html><title>Just a moment...</title></html>",
        );
        assert!(html_429_challenge);
        for i in 0..3 {
            assert!(!eng.record_fg_challenge_429_for_passive_attention(
                html_429_challenge,
                Some(60_000),
                false,
                t0 + Duration::from_secs(i),
            ));
        }

        let rt = eng.inner.lock().unwrap();
        assert!(!rt.cf_attention_notified);
        assert!(!rt.verifying);
        assert_eq!(rt.challenge_429_streak, 0);
    }

    #[tokio::test]
    async fn upload_and_fetch_media_guard_verifying_bootstrap_challenged_and_login_window() {
        let eng = BridgeEngine::new(PersistedState::default());

        // Clean state allows upload guard to proceed
        assert!(eng.check_upload_runtime_guard().unwrap().is_none());

        // login_window_open blocks both upload and fetch_media_uncached
        eng.inner.lock().unwrap().login_window_open = true;
        let err = eng.check_upload_runtime_guard().unwrap_err();
        assert!(err.contains("登录"));
        let media_err = eng
            .fetch_media_uncached("https://linux.do/uploads/default/original/1X/test.png")
            .await
            .unwrap_err();
        assert!(media_err.contains("verification"));
        eng.inner.lock().unwrap().login_window_open = false;

        // bootstrap_challenged blocks upload with challenge 403 and blocks fetch_media_uncached
        eng.inner.lock().unwrap().bootstrap_challenged = true;
        let resp = eng
            .check_upload_runtime_guard()
            .unwrap()
            .expect("bootstrap_challenged must guard upload");
        assert_eq!(resp.status, 403);
        assert!(resp.is_challenge);
        let media_err = eng
            .fetch_media_uncached("https://linux.do/uploads/default/original/1X/test.png")
            .await
            .unwrap_err();
        assert!(media_err.contains("verification"));
        eng.inner.lock().unwrap().bootstrap_challenged = false;

        // verifying blocks upload with challenge 403 and blocks fetch_media_uncached
        eng.inner.lock().unwrap().verifying = true;
        let resp = eng
            .check_upload_runtime_guard()
            .unwrap()
            .expect("verifying must guard upload");
        assert_eq!(resp.status, 403);
        assert!(resp.is_challenge);
        let media_err = eng
            .fetch_media_uncached("https://linux.do/uploads/default/original/1X/test.png")
            .await
            .unwrap_err();
        assert!(media_err.contains("verification"));
        eng.inner.lock().unwrap().verifying = false;
    }

    #[test]
    fn native_diag_ring_buffers_early_events_redacts_secrets_and_clears() {
        let _guard = NATIVE_DIAG_RING_TEST_LOCK.lock().unwrap();
        let marker = "Gateway started before frontend mounted [ring-unit-test]";
        clear_native_diag_ring();
        record_native_diag_ring(
            "INFO",
            "SYSTEM",
            "EchBoot",
            marker,
            Some("Cookie: _t=super_secret_t; cf_clearance=cf_secret_val"),
        );
        let snap = snapshot_native_diag_ring();
        let entry = snap
            .iter()
            .find(|line| line.contains(marker))
            .expect("expected recorded early diagnostic entry in ring");
        assert!(entry.contains("[SYSTEM/EchBoot]"));
        assert!(!entry.contains("super_secret_t"));
        assert!(!entry.contains("cf_secret_val"));
        assert!(entry.contains("<REDACTED>"));

        clear_native_diag_ring();
        assert!(snapshot_native_diag_ring().iter().all(|line| !line.contains(marker)));
    }

    #[test]
    fn login_observations_keep_frame_evidence_but_never_log_auth_material() {
        let status = json!({"mainFrameStatus":0, "loading":false, "subframeAllowed":3, "subframeBlocked":1,
            "url":"https://linux.do/session/otp/private"});
        let probe = json!({"state":"login","challengePage":true,"user":{"username":"private"},"csrf":"private",
            "waitSource":"private","waitMs":123});
        assert_eq!(login_observation(&probe), "login_challenge");
        let evidence = site_window_evidence(&status, &probe);
        assert!(!evidence.to_string().contains("private"));
        assert!(evidence["waitSource"].is_null() && evidence["waitMs"].is_null() && evidence["http"].is_null());
        assert_eq!(evidence["subframeBlocked"], 1);
        assert_eq!(evidence["subframeAllowed"], 3);
        let limited = json!({"state":"waiting","rateLimitAttempt":1,"waitSource":"rate-limit-reset","waitMs":8000});
        assert_eq!(login_observation(&limited), "lookup_limited");
        assert_eq!(site_window_evidence(&status, &limited)["waitMs"], 8000);
        assert_eq!(login_observation(&json!({"state":"ready"})), "identity_ready");
    }

    #[test]
    fn login_probe_recovery_preserves_verified_window_for_otp_guest_and_lookup_challenge() {
        // 1. After 3x Cloudflare Turnstile, an expired OTP landing on guest homepage MUST
        //    redirect in-place to /login instead of closing the verified window.
        let otp_guest = BridgeEngine::decide_login_probe_recovery(
            Some("guest"),
            true,
            false,
            false,
            0,
        );
        match otp_guest {
            LoginProbeRecoveryAction::NavigateToLoginInPlace { notice } => {
                assert!(notice.contains("一次性授权链接"));
            }
            other => panic!("expected NavigateToLoginInPlace for OTP guest, got {other:?}"),
        }

        // 2. If guest happens again AFTER we already fell back to /login once, fail cleanly.
        assert!(matches!(
            BridgeEngine::decide_login_probe_recovery(Some("guest"), true, false, true, 0),
            LoginProbeRecoveryAction::Fail(_)
        ));

        // 3. lookupChallenge gets up to 2 in-place reloads before failing.
        assert!(matches!(
            BridgeEngine::decide_login_probe_recovery(Some("lookupChallenge"), true, false, false, 0),
            LoginProbeRecoveryAction::ReloadInPlace { .. }
        ));
        assert!(matches!(
            BridgeEngine::decide_login_probe_recovery(Some("lookupChallenge"), true, false, false, 1),
            LoginProbeRecoveryAction::ReloadInPlace { .. }
        ));
        assert!(matches!(
            BridgeEngine::decide_login_probe_recovery(Some("lookupChallenge"), true, false, false, 2),
            LoginProbeRecoveryAction::Fail(_)
        ));

        // 4. Explicit rate limit or denied still fail immediately.
        assert!(matches!(
            BridgeEngine::decide_login_probe_recovery(Some("error"), false, true, false, 0),
            LoginProbeRecoveryAction::Fail(_)
        ));
        assert!(matches!(
            BridgeEngine::decide_login_probe_recovery(Some("denied"), false, false, false, 0),
            LoginProbeRecoveryAction::Fail(_)
        ));
    }

    #[test]
    fn net_env_poll_interval_backs_off_when_hidden_or_using_native_path_monitor() {
        assert_eq!(net_env_poll_interval(true, false), Duration::from_secs(15));
        assert_eq!(net_env_poll_interval(true, true), Duration::from_secs(20));
        assert_eq!(net_env_poll_interval(false, false), Duration::from_secs(45));
        assert_eq!(net_env_poll_interval(false, true), Duration::from_secs(60));
    }

    #[test]
    fn qr_login_diagnostics_never_retain_credentials_or_account_names() {
        let line = "收到 'LINDO:///qr-login?v=2&k=secret&o=otp&u=用户' lindo://go/apps lindo://qr-login?u=alice";
        let safe = redact_native_diag_fragment(line);
        assert_eq!(safe, "收到 'lindo://qr-login?<REDACTED>' lindo://go/apps lindo://qr-login?<REDACTED>");
        assert_eq!(redact_native_diag_fragment(&safe), safe);
        for route in ["lindo://qr-login/", "lindo:///qr-login/", "LINDO:/qr-login/sub"] {
            let uri = format!("{route}?v=2&k=key&o=otp&u=alice&exp=0");
            assert!(parse_qr_login_uri(&uri, 0).is_ok());
            let safe = "lindo://qr-login?<REDACTED>";
            assert_eq!(redact_native_diag_fragment(&uri), safe);
            assert_eq!(redact_native_diag_fragment(&uri.replace("=key", "=<REDACTED>")), safe);
        }
    }

    #[test]
    fn redact_native_diag_fragment_redacts_all_occurrences_case_insensitively() {
        let jwt_a = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U";
        let jwt_b = "eyJraWQiOiIxIn0.eyJ1c2VyIjoiYWxpY2UifQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c";
        let sample = format!(
            "Cookie: _t=first_t; _rt=first_rt; _forum_session=sess1; CF_CLEARANCE=cf1; __CF_BM=bm1 | \
             retry _T=second_t&_RT=second_rt&cf_clearance=cf2&__cf_bm=bm2 | \
             authorization: bearer secret_tok_1 AUTHORIZATION: Basic dXNlcjpwYXNz bearer standalone_tok | \
             x-csrf-token: csrf_val_1 USER-API-KEY: uak_val_1 | \
             X-CSRF-Token: \"quoted_csrf_1\" Authorization: \"Basic cXVvdGVkOmJhc2lj\" User-Api-Key: 'quoted_key_1' | \
             jwt1={jwt_a} jwt2={jwt_b} | \
             mail alice.smith+1@example.com and Bob@sub.linux.do | \
             mac=/Users/alice/Downloads/a.pdf win=C:\\Users\\Bob\\AppData\\Local\\Temp\\u.exe linux=/home/charlie/.lindo/startup.log 中文保留"
        );
        let redacted = redact_native_diag_fragment(&sample);

        for leaked in [
            "first_t",
            "second_t",
            "first_rt",
            "second_rt",
            "sess1",
            "cf1",
            "cf2",
            "bm1",
            "bm2",
            "secret_tok_1",
            "dXNlcjpwYXNz",
            "standalone_tok",
            "csrf_val_1",
            "uak_val_1",
            "quoted_csrf_1",
            "cXVvdGVkOmJhc2lj",
            "quoted_key_1",
            jwt_a,
            jwt_b,
            "alice.smith+1@example.com",
            "Bob@sub.linux.do",
            "/Users/alice/",
            "C:\\Users\\Bob\\",
            "/home/charlie/",
        ] {
            assert!(
                !redacted.contains(leaked),
                "expected secret/PII `{leaked}` to be redacted in: {redacted}"
            );
        }
        assert!(redacted.contains("X-CSRF-Token: \"<REDACTED>\""));
        assert!(redacted.contains("Authorization: \"<REDACTED>\""));
        assert!(redacted.contains("User-Api-Key: '<REDACTED>'"));
        assert!(redacted.contains("<REDACTED>"));
        assert!(redacted.contains("<REDACTED_JWT>"));
        assert!(redacted.contains("<REDACTED_EMAIL>"));
        assert!(redacted.contains("/Users/<USER>/Downloads/a.pdf"));
        assert!(redacted.contains("C:\\Users\\<USER>\\AppData\\Local\\Temp\\u.exe"));
        assert!(redacted.contains("/home/<USER>/.lindo/startup.log"));
        assert!(redacted.contains("中文保留"));
        // Idempotent on second pass
        assert_eq!(redact_native_diag_fragment(&redacted), redacted);
    }

    #[test]
    fn apply_authenticated_session_restores_and_isolates_pinned_topics() {
        use crate::legacy::PinnedTopicRecord;

        let mk_user = |user_id: i64, username: &str| UserProfile {
            user_id,
            username: username.to_string(),
            display_name: username.to_string(),
            avatar_template: String::new(),
            animated_avatar: None,
            trust_level: 2,
            user_title: None,
            can_use_templates: None,
            admin: false,
            moderator: false,
        };
        let mk_pin = |topic_id: i64, title: &str| PinnedTopicRecord {
            topic_id,
            title: title.to_string(),
            pinned_at: 1000,
            ..Default::default()
        };

        let mut st = PersistedState::default();
        let alice = mk_user(1, "alice");
        let bob = mk_user(2, "bob");

        // 1. Alice signs in and pins two topics.
        BridgeEngine::apply_authenticated_session(&mut st, alice.clone(), "_t=tok_a".into());
        st.pinned_topics = vec![mk_pin(1001, "Alice Pin 1"), mk_pin(1002, "Alice Pin 2")];

        // 2. Alice logs out (keeping saved account) -> active pins cleared, saved entry retains them.
        apply_logout_state(&mut st, false);
        assert!(st.pinned_topics.is_empty());

        // 3. Alice re-logs in via browser/web/QR auth -> exact 2 pinned topics restored!
        BridgeEngine::apply_authenticated_session(&mut st, alice.clone(), "_t=tok_a2".into());
        assert_eq!(st.pinned_topics.len(), 2);
        assert_eq!(st.pinned_topics[0].topic_id, 1001);
        assert_eq!(st.pinned_topics[1].topic_id, 1002);

        // 4. Alice adds a brand-new account Bob -> Alice's pins MUST NOT leak into Bob!
        BridgeEngine::apply_authenticated_session(&mut st, bob.clone(), "_t=tok_b".into());
        assert!(st.pinned_topics.is_empty());

        // 5. Bob pins a topic, then Alice logs in again -> Bob's pin saved, Alice's 2 pins restored.
        st.pinned_topics.push(mk_pin(2001, "Bob Pin 1"));
        BridgeEngine::apply_authenticated_session(&mut st, alice, "_t=tok_a3".into());
        assert_eq!(st.pinned_topics.len(), 2);
        assert_eq!(st.pinned_topics[0].topic_id, 1001);

        BridgeEngine::apply_authenticated_session(&mut st, bob, "_t=tok_b2".into());
        assert_eq!(st.pinned_topics.len(), 1);
        assert_eq!(st.pinned_topics[0].topic_id, 2001);
    }

    #[test]
    fn official_session_expiry_requires_present_browser_t_cookie_and_double_confirmation() {
        let valid_digest = vec![vec![0xAB; 32]];
        // Missing or empty browser `_t` cookie MUST NEVER confirm official session expiry
        // (protects against cold-start WKHTTPCookieStore XPC races or cross-build cookie misses).
        assert!(!BridgeEngine::can_confirm_official_session_expiry(None, true, Some(true)));
        assert!(!BridgeEngine::can_confirm_official_session_expiry(Some(&[]), true, Some(true)));

        // Non-guest or unconfirmed HTML page MUST NEVER confirm official session expiry.
        assert!(!BridgeEngine::can_confirm_official_session_expiry(Some(&valid_digest), false, Some(true)));
        assert!(!BridgeEngine::can_confirm_official_session_expiry(Some(&valid_digest), true, Some(false)));
        assert!(!BridgeEngine::can_confirm_official_session_expiry(Some(&valid_digest), true, None));

        // Only when a real non-empty `_t` was actually in the browser cookie store AND both
        // `/session/current.json` and fresh `GET /` HTML confirmed guest can expiry be accepted.
        assert!(BridgeEngine::can_confirm_official_session_expiry(Some(&valid_digest), true, Some(true)));

        // Fallback `_t` token is strictly scoped to session_generation and consumed at most once.
        let mut st = PersistedState::default();
        st.current_user = BridgeEngine::user_from_json(&json!({"id": 1, "username": "alice"}));
        st.raw_cookies = "_t=persisted_good_token".into();
        let engine = BridgeEngine::new(st);
        let gen = engine.session_generation.load(Ordering::Acquire);
        engine.inner.lock().unwrap().fallback_t_token = Some((gen, "persisted_good_token".into()));
        // Wrong generation is rejected (and cleared).
        assert_eq!(engine.take_fallback_t_for_generation(gen + 1), None);
        // Matching generation returns the token exactly once, never looping.
        engine.inner.lock().unwrap().fallback_t_token = Some((gen, "persisted_good_token".into()));
        assert_eq!(engine.take_fallback_t_for_generation(gen).as_deref(), Some("persisted_good_token"));
        assert_eq!(engine.take_fallback_t_for_generation(gen), None);
    }

    #[test]
    fn fallback_rescue_requires_verified_digest_matching_account_and_sync() {
        let fb_digest = vec![9u8; 32];
        let other_digest = vec![3u8; 32];
        let digests_with_fb = vec![fb_digest.clone()];
        let digests_without_fb = vec![other_digest];

        // 1. Read-back cookie store lacking fallback digest -> Unknown, NEVER recovered or confirmed guest
        let miss = BridgeEngine::classify_session_probe_outcome(
            Some(&digests_without_fb),
            Some(&fb_digest),
            &json!({"status": 200, "authenticated": true, "username": "alice", "userId": 1}),
        );
        assert_eq!(miss, SessionProbeOutcome::Unknown("fallback_token_digest_mismatch"));
        assert_eq!(
            BridgeEngine::evaluate_fallback_rescue("alice", miss, true, true),
            FallbackRescueDecision::PreserveAndBackoff("fallback_token_digest_mismatch")
        );

        // 2. Network timeout (status=null), 429, CF challenge 403, and 5xx -> Unknown, NEVER falsely logged as recovered
        for (ev, expected_reason) in [
            (json!({"status": null, "authenticated": false, "sessionGuest": false, "pageGuest": null}), "probe_network_or_timeout"),
            (json!({"status": 429, "authenticated": false, "sessionGuest": false, "pageGuest": null}), "probe_rate_limited_429"),
            (json!({"status": 403, "authenticated": false, "sessionGuest": false, "pageGuest": null}), "probe_challenge_or_403"),
            (json!({"status": 503, "authenticated": false, "sessionGuest": false, "pageGuest": null}), "probe_server_error_5xx"),
        ] {
            let outcome = BridgeEngine::classify_session_probe_outcome(
                Some(&digests_with_fb),
                Some(&fb_digest),
                &ev,
            );
            assert_eq!(outcome, SessionProbeOutcome::Unknown(expected_reason));
            assert_eq!(
                BridgeEngine::evaluate_fallback_rescue("alice", outcome, true, true),
                FallbackRescueDecision::PreserveAndBackoff(expected_reason)
            );
        }

        // 3. Authenticated as a DIFFERENT user -> PreserveAndBackoff (never cross-account recover!)
        let wrong_user = BridgeEngine::classify_session_probe_outcome(
            Some(&digests_with_fb),
            Some(&fb_digest),
            &json!({"status": 200, "authenticated": true, "username": "bob", "userId": 2}),
        );
        assert_eq!(
            BridgeEngine::evaluate_fallback_rescue("alice", wrong_user, true, true),
            FallbackRescueDecision::PreserveAndBackoff("authenticated_username_mismatch")
        );

        // 4. Matching authenticated user, but generation changed OR persistence sync failed -> PreserveAndBackoff
        let ok_alice = BridgeEngine::classify_session_probe_outcome(
            Some(&digests_with_fb),
            Some(&fb_digest),
            &json!({"status": 200, "authenticated": true, "username": "Alice", "userId": 1}),
        );
        assert_eq!(
            BridgeEngine::evaluate_fallback_rescue("alice", ok_alice.clone(), false, true),
            FallbackRescueDecision::PreserveAndBackoff("session_generation_changed")
        );
        assert_eq!(
            BridgeEngine::evaluate_fallback_rescue("alice", ok_alice.clone(), true, false),
            FallbackRescueDecision::PreserveAndBackoff("cookie_persistence_sync_failed")
        );

        // 5. Only matching authenticated user + verified digest + matching generation + sync_ok -> Recovered
        assert_eq!(
            BridgeEngine::evaluate_fallback_rescue("alice", ok_alice, true, true),
            FallbackRescueDecision::Recovered { username: "Alice".to_string() }
        );

        // 6. Official double-probe confirmed guest with verified fallback digest -> ConfirmedGuest
        let guest = BridgeEngine::classify_session_probe_outcome(
            Some(&digests_with_fb),
            Some(&fb_digest),
            &json!({"status": 404, "authenticated": false, "sessionGuest": true, "pageGuest": true}),
        );
        assert_eq!(guest, SessionProbeOutcome::ConfirmedGuest);
        assert_eq!(
            BridgeEngine::evaluate_fallback_rescue("alice", guest, true, false),
            FallbackRescueDecision::ConfirmedGuest
        );
    }

    #[test]
    fn unchallenged_verify_origin_action_recovers_healthy_api_and_escalates_api_only_challenge() {
        assert_eq!(
            decide_unchallenged_verify_origin_action(200, false, true, false),
            UnchallengedVerifyOriginDecision::CompleteAsHealthyApi
        );
        assert_eq!(
            decide_unchallenged_verify_origin_action(429, true, false, false),
            UnchallengedVerifyOriginDecision::EscalateToChallengeRoute
        );
        assert_eq!(
            decide_unchallenged_verify_origin_action(403, true, false, false),
            UnchallengedVerifyOriginDecision::EscalateToChallengeRoute
        );
        // Never infinite-loop `/challenge` once already attempted
        assert_eq!(
            decide_unchallenged_verify_origin_action(429, true, false, true),
            UnchallengedVerifyOriginDecision::ReportOriginWithoutChallenge
        );
        assert_eq!(
            decide_unchallenged_verify_origin_action(0, false, false, false),
            UnchallengedVerifyOriginDecision::ReportOriginWithoutChallenge
        );
    }

    #[test]
    fn challenged_path_reprobe_only_targets_forum_json_reads() {
        assert!(is_reprobeable_challenge_url("GET", "https://linux.do/latest.json"));
        assert!(is_reprobeable_challenge_url("get", "https://linux.do/latest.json?order=created&page=2"));
        assert!(is_reprobeable_challenge_url("GET", "https://linux.do/t/123/posts.json?post_ids[]=1"));
        assert!(!is_reprobeable_challenge_url("POST", "https://linux.do/posts.json"));
        assert!(!is_reprobeable_challenge_url("GET", "https://linux.do/session/csrf.json"));
        assert!(!is_reprobeable_challenge_url("GET", "https://linux.do/session/current.json"));
        assert!(!is_reprobeable_challenge_url("GET", "https://linux.do/user-api-key/new.json"));
        assert!(!is_reprobeable_challenge_url("GET", "https://linux.do/t/123"));
        assert!(!is_reprobeable_challenge_url("GET", "https://linux.do.evil.example/latest.json"));
        assert!(!is_reprobeable_challenge_url("GET", "https://cdn.ldstatic.com/latest.json"));
    }

    #[test]
    fn challenged_path_reprobe_keeps_path_scoped_rate_limit_out_of_verify_success() {
        // #21: csrf.json passes but `/latest.json` is still 429 cf-mitigated=challenge -> always cool down.
        assert_eq!(decide_challenged_path_reprobe(429, true, false), ChallengedPathReprobeDecision::PathScopedRateLimit);
        assert_eq!(decide_challenged_path_reprobe(429, true, true), ChallengedPathReprobeDecision::PathScopedRateLimit);
        assert_eq!(decide_challenged_path_reprobe(429, false, false), ChallengedPathReprobeDecision::PathScopedRateLimit);
        assert_eq!(decide_challenged_path_reprobe(429, false, true), ChallengedPathReprobeDecision::PathScopedRateLimit);
        // Non-429 hard challenges (403/503) escalate once to `/challenge` when not yet attempted,
        // then cool down if still challenged after `/challenge` was already attempted.
        assert_eq!(decide_challenged_path_reprobe(403, true, false), ChallengedPathReprobeDecision::EscalateToChallengeRoute);
        assert_eq!(decide_challenged_path_reprobe(503, true, false), ChallengedPathReprobeDecision::EscalateToChallengeRoute);
        assert_eq!(decide_challenged_path_reprobe(403, true, true), ChallengedPathReprobeDecision::PathScopedRateLimit);
        assert_eq!(decide_challenged_path_reprobe(503, true, true), ChallengedPathReprobeDecision::PathScopedRateLimit);
        // Normal / unchallenged responses or inconclusive probes complete as before.
        assert_eq!(decide_challenged_path_reprobe(200, false, false), ChallengedPathReprobeDecision::Complete);
        assert_eq!(decide_challenged_path_reprobe(0, false, false), ChallengedPathReprobeDecision::Complete);
        assert_eq!(decide_challenged_path_reprobe(403, false, false), ChallengedPathReprobeDecision::Complete);
        assert_eq!(decide_challenged_path_reprobe(404, false, false), ChallengedPathReprobeDecision::Complete);
    }

    #[test]
    fn bootstrap_challenge_recheck_is_throttled_and_never_races_verification() {
        let now = Instant::now();
        assert!(bootstrap_recheck_due(true, false, false, None, now));
        assert!(!bootstrap_recheck_due(false, false, false, None, now));
        assert!(!bootstrap_recheck_due(true, true, false, None, now));
        assert!(!bootstrap_recheck_due(true, false, true, None, now));
        assert!(!bootstrap_recheck_due(true, false, false, Some(now), now + Duration::from_millis(500)));
        assert!(bootstrap_recheck_due(
            true, false, false, Some(now), now + BOOTSTRAP_CHALLENGE_RECHECK_MIN_INTERVAL,
        ));
        // Background ticks land after the 3 s budget at +5 s and +12 s, i.e. strictly increasing.
        assert!(BOOTSTRAP_CHALLENGE_BACKGROUND_RECHECKS_MS.windows(2).all(|w| w[0] < w[1]));
    }

    #[tokio::test]
    async fn bootstrap_challenge_recheck_skips_without_probe_when_throttled() {
        let engine = BridgeEngine::new(PersistedState::default());
        {
            let mut rt = engine.inner.lock().unwrap();
            rt.initialized = true;
            rt.bootstrap_challenged = true;
            rt.bootstrap_recheck_at = Some(Instant::now());
        }
        // Throttled: returns before any native call and keeps the challenge state untouched.
        assert!(!engine.recheck_bootstrap_challenge().await);
        let rt = engine.inner.lock().unwrap();
        assert!(rt.bootstrap_challenged && !rt.origin_ready);
    }

    #[test]
    fn relogin_hint_guards_against_unseeded_cold_start_and_clears_on_authenticated_probe() {
        let seeded_tokens = vec![vec![0xaa, 0xbb, 0xcc]];
        let empty_tokens: Vec<Vec<u8>> = Vec::new();

        // 1. Cold-start WKHTTPCookieStore XPC propagation race (`browser_tokens` absent/empty):
        // must NEVER prematurely flash `站点未识别 @xxx 的登录状态` before `confirm_passive_expiry` seeds `_t`!
        assert!(!BridgeEngine::should_emit_relogin_hint_for_session_denial(None));
        assert!(!BridgeEngine::should_emit_relogin_hint_for_session_denial(Some(&empty_tokens)));
        assert!(BridgeEngine::should_emit_relogin_hint_for_session_denial(Some(&seeded_tokens)));
        assert_eq!(
            BridgeEngine::login_hint_update_from_probe_evidence(
                "jedilus",
                None,
                &json!({"status": 200, "authenticated": true, "username": "jedilus"}),
            ),
            None
        );

        // 2. Once `_t` is present and background `observe_guest_session` confirms `authenticated: true`,
        // emit `Some(false)` to immediately clear any stale re-login banner!
        assert_eq!(
            BridgeEngine::login_hint_update_from_probe_evidence(
                "jedilus",
                Some(&seeded_tokens),
                &json!({"status": 200, "authenticated": true, "username": "Jedilus", "sessionGuest": false}),
            ),
            Some(false)
        );
        // Mismatched username must not clear the current account's warning
        assert_eq!(
            BridgeEngine::login_hint_update_from_probe_evidence(
                "jedilus",
                Some(&seeded_tokens),
                &json!({"status": 200, "authenticated": true, "username": "someone_else"}),
            ),
            None
        );

        // 3. When `_t` IS in the browser store and `/session/current.json` confirms guest while homepage
        // is blocked/unconfirmed (`pageGuest != true`), surface the non-destructive re-login hint (`Some(true)`).
        assert_eq!(
            BridgeEngine::login_hint_update_from_probe_evidence(
                "jedilus",
                Some(&seeded_tokens),
                &json!({"status": 404, "authenticated": false, "sessionGuest": true, "pageGuest": null}),
            ),
            Some(true)
        );
    }

    #[test]
    fn visible_turnstile_widget_on_200_page_never_force_completes_until_resolved_or_closed() {
        let status_200 = json!({
            "loading": false,
            "documentPending": false,
            "mainFrameStatus": 200,
            "mainFrameChallenge": false,
            "observedMainFrameChallenge": false
        });
        let visible_widget_page = json!({
            "challenge": true,
            "hasPreload": true,
            "reason": "widget"
        });

        // 1. Consecutive polls on the SAME HTTP 200 document with a visible Turnstile widget (`reason: "widget"`)
        // must keep waiting (`connection_result == None`) across polls 1, 2, 3... instead of self-completing on poll 2!
        let mut saw_challenge = false;
        for poll in 1..=5 {
            let step = BridgeEngine::evaluate_verify_poll_step(
                &visible_widget_page,
                &status_200,
                false,
                saw_challenge,
            );
            assert_eq!(
                step.connection_result, None,
                "poll {poll} must keep waiting while visible Turnstile widget is unresolved"
            );
            assert!(step.saw_challenge);
            assert!(step.challenge_active);
            assert_eq!(step.observation, "widget");
            saw_challenge = step.saw_challenge;
        }

        // 2. If user closes the verification window while the visible widget is still active, report `Some(false)`:
        let closed_while_widget = BridgeEngine::evaluate_verify_poll_step(
            &visible_widget_page,
            &status_200,
            true,
            saw_challenge,
        );
        assert_eq!(closed_while_widget.connection_result, Some(false));

        // 3. Once the user completes Turnstile and the widget hides/collapses (`forum_with_idle_widget`)
        // or the document transitions to an unchallenged rendered forum (`forum: true`), complete cleanly (`Some(true)`):
        let idle_widget_forum = json!({
            "forum": true,
            "hasPreload": true,
            "reason": "forum_with_idle_widget"
        });
        let passed_idle = BridgeEngine::evaluate_verify_poll_step(
            &idle_widget_forum,
            &status_200,
            false,
            saw_challenge,
        );
        assert_eq!(passed_idle.connection_result, Some(true));
        assert!(!passed_idle.challenge_active);
        assert_eq!(passed_idle.observation, "forum_with_idle_widget");

        let clean_forum = json!({
            "forum": true,
            "hasPreload": true
        });
        let passed_clean = BridgeEngine::evaluate_verify_poll_step(
            &clean_forum,
            &status_200,
            false,
            saw_challenge,
        );
        assert_eq!(passed_clean.connection_result, Some(true));
        assert!(!passed_clean.challenge_active);
        assert_eq!(passed_clean.observation, "forum");
    }

    #[test]
    fn lazy_boot_and_idle_eviction_predicates_protect_active_sessions_and_defer_passive_polls() {
        // 1. Lazy Boot: cold guest / Welcome screen does NOT eagerly spawn hidden bridge WebView:
        assert!(!should_eagerly_warmup_bridge_at_startup(false));
        assert!(should_eagerly_warmup_bridge_at_startup(true));

        // 2. Idle Eviction requires 3 full minutes (180_000 ms) AND zero active fg/bridge/verify/login ops:
        assert!(!can_evict_idle_bridge(false, false, false, false, false, 0, 0, 240_000));
        assert!(!can_evict_idle_bridge(true, true, false, false, false, 0, 0, 240_000));
        assert!(!can_evict_idle_bridge(true, false, true, false, false, 0, 0, 240_000));
        assert!(!can_evict_idle_bridge(true, false, false, true, false, 0, 0, 240_000));
        assert!(!can_evict_idle_bridge(true, false, false, false, true, 0, 0, 240_000));
        assert!(!can_evict_idle_bridge(true, false, false, false, false, 1, 0, 240_000));
        assert!(!can_evict_idle_bridge(true, false, false, false, false, 0, 1, 240_000));
        assert!(!can_evict_idle_bridge(true, false, false, false, false, 0, 0, BRIDGE_IDLE_EVICT_MS - 1));
        assert!(can_evict_idle_bridge(true, false, false, false, false, 0, 0, BRIDGE_IDLE_EVICT_MS));

        // 3. Passive polls (`Discourse-Background: true`) never wake an idle-evicted or cold-guest bridge,
        // while foreground/explicit requests ALWAYS wake it immediately:
        assert!(BridgeRuntime::is_passive_poll(true, "GET", "https://linux.do/latest.json"));
        assert!(BridgeRuntime::is_passive_poll(true, "GET", "https://linux.do/hot.json"));
        assert!(BridgeRuntime::is_passive_poll(true, "GET", "https://linux.do/read.json"));
        assert!(should_defer_passive_poll_for_lazy_or_evicted_bridge(true, false, true, true, true));
        assert!(should_defer_passive_poll_for_lazy_or_evicted_bridge(true, false, false, false, false));
        assert!(!should_defer_passive_poll_for_lazy_or_evicted_bridge(false, false, true, true, true));
        assert!(!should_defer_passive_poll_for_lazy_or_evicted_bridge(false, false, false, false, false));

        // 4. Idle-evicted passive deferral MUST NEVER impersonate server HTTP 429 ("请求较频繁"):
        let deferred = SiteHttpResponse::idle_bridge_deferred();
        assert_ne!(deferred.status, 429, "idle bridge deferral must never fake HTTP 429");
        assert_eq!(deferred.status, 503);
        assert!(deferred.rate_limited_ms.is_none());
        assert!(!deferred.is_challenge);
        assert!(deferred.diag.as_ref().is_some_and(|d| d.local_cooldown));
        assert!(!deferred.body.contains("请求较频繁"));
        let err = crate::discourse::types::DiscourseError::from_http(
            deferred.status,
            &deferred.body,
            deferred.is_challenge,
            deferred.is_unauthenticated,
            "加载失败",
        );
        assert_ne!(err.code, "rate_limited");
        assert_eq!(err.code, "transient");
    }

    #[cfg(any(target_os = "macos", target_os = "ios"))]
    #[test]
    fn macos_webkit_subframe_policy_allows_turnstile_frames_and_blocks_cleartext_http() {
        extern "C" {
            fn lindo_macos_test_subframe_navigation_policy() -> i32;
        }
        assert_eq!(
            unsafe { lindo_macos_test_subframe_navigation_policy() },
            0,
            "macOS WebKit subframe policy must allow Turnstile about:srcdoc/blob:https:// frames while blocking http://"
        );
    }

    #[test]
    fn foreground_and_route_recycle_coalescing_prevents_double_reset_and_short_pause_teardown() {
        let engine = BridgeEngine::new(PersistedState::default());
        let wifi = "ech=true:port=18443:bridge=0:net=wifi_en0";
        let cellular = "ech=false:port=0:bridge=0:net=pdp_ip0";

        // 1. Initial launch foreground activation stamps baseline route with 0 resets.
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(true, wifi, 10_000),
            None
        );
        {
            let mut rt = engine.inner.lock().unwrap();
            rt.origin_ready = true;
        }
        assert_eq!(engine.route_reset_count(), 0);

        // 2. Short background/foreground (< 300s) on the exact same route performs 0 resets.
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(false, wifi, 20_000),
            None
        );
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(true, wifi, 45_000),
            None
        );
        assert_eq!(engine.route_reset_count(), 0);

        // 3. Long pause (>= 300s) + simultaneous same-route `on_network_changed` within 5s:
        //    Order A: foreground fires first, nw_path_monitor fires 150ms later -> coalesced to 1 reset.
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(false, wifi, 100_000),
            None
        );
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(true, wifi, 405_000),
            Some("long_resume_recycle")
        );
        assert_eq!(engine.route_reset_count(), 1);
        assert!(
            !engine.evaluate_route_recycle_decision("network_changed_recycle", wifi, 405_150),
            "trailing same-route networkChanged within 5s must coalesce"
        );
        assert_eq!(engine.route_reset_count(), 1);
        engine.inner.lock().unwrap().recycle_in_flight = false;

        // 4. Order B: nw_path_monitor fires first while waking, foreground fires 200ms later -> 1 reset.
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(false, wifi, 500_000),
            None
        );
        assert!(engine.evaluate_route_recycle_decision("network_changed_recycle", wifi, 810_000));
        assert_eq!(engine.route_reset_count(), 2);
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(true, wifi, 810_200),
            None,
            "foreground resume after recent route rebuild must not arm a 2nd reset"
        );
        assert_eq!(engine.route_reset_count(), 2);
        engine.inner.lock().unwrap().recycle_in_flight = false;

        // 5. Real route change while backgrounded (Wi-Fi -> Cellular) resets once even after short pause,
        //    and a trailing nw_path_monitor event on the new cellular route coalesces cleanly.
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(false, wifi, 820_000),
            None
        );
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(true, cellular, 825_000),
            Some("network_changed_recycle")
        );
        assert_eq!(engine.route_reset_count(), 3);
        assert!(!engine.evaluate_route_recycle_decision(
            "network_changed_recycle",
            cellular,
            825_120
        ));
        assert_eq!(engine.route_reset_count(), 3);
    }

    #[test]
    fn delayed_20s_route_poll_never_double_resets_same_cellular_route_while_allowing_rapid_distinct_switches() {
        let engine = BridgeEngine::new(PersistedState::default());
        let wifi = "ech=true:port=18443:bridge=0:net=wifi_en0";
        let cellular = "ech=false:port=0:bridge=0:net=pdp_ip0";
        let vpn_tun = "ech=false:port=0:bridge=0:net=utun4";

        // Baseline: active foreground on Wi-Fi
        assert_eq!(
            engine.note_foreground_state_and_decide_recycle(true, wifi, 0),
            None
        );
        {
            let mut rt = engine.inner.lock().unwrap();
            rt.origin_ready = true;
        }
        engine.seed_observed_watch_signature("watch_wifi");

        // 1. Native path monitor reports Cellular at t=2s -> resets once and marks `watch_cell` consumed
        assert!(engine.evaluate_native_network_changed_decision(
            "w0_e0_c1_v0_x1",
            "watch_cell",
            cellular,
            2_000,
        ));
        engine.inner.lock().unwrap().recycle_in_flight = false;
        assert_eq!(engine.route_reset_count(), 1);

        // 2. Duplicate native notification within 5s coalesces cleanly
        assert!(!engine.evaluate_native_network_changed_decision(
            "w0_e0_c1_v0_x1",
            "watch_cell",
            cellular,
            2_150,
        ));
        // 3. Delayed 20s background poller at t=21s sees `watch_cell` already consumed -> NO 2nd reset!
        assert!(
            !engine.evaluate_polled_watch_recycle_decision("watch_cell", cellular, 21_000),
            "20s delayed poll on the already-consumed cellular watch signature must NOT trigger a 2nd reset"
        );
        assert_eq!(engine.route_reset_count(), 1);

        // 4. Distinct route switches within 5s (Cellular -> VPN -> VPN physical flip 1h later)
        assert!(engine.evaluate_native_network_changed_decision(
            "w1_e0_c0_v1_x0",
            "watch_tun",
            vpn_tun,
            22_500,
        ));
        engine.inner.lock().unwrap().recycle_in_flight = false;
        assert_eq!(engine.route_reset_count(), 2);

        // 5. R3-13: 1 hour later, physical carrier flips Wi-Fi -> Cellular underneath the SAME `vpn_tun`
        //    canonical signature (`now_ms = 3_622_500`, well past the 5s window) -> MUST recycle!
        assert!(
            engine.evaluate_native_network_changed_decision(
                "w0_e0_c1_v1_x1",
                "watch_tun",
                vpn_tun,
                3_622_500,
            ),
            "R3-13: real physical carrier change after >5s under unchanged VPN signature must recycle"
        );
        engine.inner.lock().unwrap().recycle_in_flight = false;
        assert_eq!(engine.route_reset_count(), 3);
    }

    #[test]
    fn restore_about_origin_context_allows_synthetic_after_verify_but_requires_real_about_for_salvage() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let engine = BridgeEngine::new(PersistedState::default());

        // Case 1: post-verify quiet restore (`preserve_verified_origin_on_block == true`)
        // MUST pass `backgroundBootstrap: true` and settle immediately when synthetic `/__lindo_bridge__` returns ready.
        let nav_calls_post_verify: Arc<StdMutex<Vec<Value>>> = Arc::new(StdMutex::new(Vec::new()));
        let nav_ref = Arc::clone(&nav_calls_post_verify);
        let hook_post: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "navigate" => {
                    nav_ref.lock().unwrap().push(params.clone());
                    Ok(json!(true))
                }
                "evaluate" => {
                    let isolated = params.get("isolated").and_then(Value::as_bool).unwrap_or(false);
                    if !isolated {
                        Ok(json!(true))
                    } else if nav_ref.lock().unwrap().is_empty() {
                        Ok(json!(false))
                    } else {
                        Ok(json!({ "state": "ready" }))
                    }
                }
                _ => Ok(json!(true)),
            });
        let started = Instant::now();
        let rec_post = rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook_post, async {
            engine.restore_about_origin_context_after_verify(true).await
        }));
        assert_eq!(rec_post, OriginRecovery::Ready);
        assert!(started.elapsed() < Duration::from_secs(2), "synthetic /__lindo_bridge__ restore must finish immediately without 6s hang");
        let calls = nav_calls_post_verify.lock().unwrap();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0]["url"], "https://linux.do/about");
        assert_eq!(calls[0]["backgroundBootstrap"], true);
        assert_eq!(calls[0]["allowSyntheticBootstrap"], true);

        // Case 2: close-time salvage (`preserve_verified_origin_on_block == false`)
        // MUST keep `backgroundBootstrap: true` (Windows HIDDEN_BOOTSTRAP_ONLY) while setting
        // `allowSyntheticBootstrap: false` so Android/HarmonyOS hit real Cloudflare `/about` over network.
        let nav_calls_salvage: Arc<StdMutex<Vec<Value>>> = Arc::new(StdMutex::new(Vec::new()));
        let nav_salvage_ref = Arc::clone(&nav_calls_salvage);
        let hook_salvage: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "navigate" => {
                    nav_salvage_ref.lock().unwrap().push(params.clone());
                    Ok(json!(true))
                }
                "evaluate" => {
                    let isolated = params.get("isolated").and_then(Value::as_bool).unwrap_or(false);
                    if !isolated {
                        Ok(json!(true))
                    } else if nav_salvage_ref.lock().unwrap().is_empty() {
                        Ok(json!(false))
                    } else {
                        Ok(json!({ "state": "ready" }))
                    }
                }
                _ => Ok(json!(true)),
            });
        let rec_salvage = rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook_salvage, async {
            engine.restore_about_origin_context_after_verify(false).await
        }));
        assert_eq!(rec_salvage, OriginRecovery::Ready);
        let s_calls = nav_calls_salvage.lock().unwrap();
        assert_eq!(s_calls.len(), 1);
        assert_eq!(s_calls[0]["url"], "https://linux.do/about");
        assert_eq!(
            s_calls[0]["backgroundBootstrap"], true,
            "hidden /about salvage MUST keep backgroundBootstrap=true so Windows WebView2 HIDDEN_BOOTSTRAP_ONLY stays enabled"
        );
        assert_eq!(
            s_calls[0]["allowSyntheticBootstrap"], false,
            "close-time salvage MUST disable synthetic bootstrap to verify clearance over network"
        );
    }

    #[test]
    fn restore_about_origin_context_reuses_settled_challenge_404_origin_with_zero_navigations() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let engine = BridgeEngine::new(PersistedState::default());

        // Case 1: post-verify (`preserve_verified_origin_on_block == true`) when `/challenge`
        // just settled on real non-challenged `https://linux.do` origin:
        // first isolated eval (`already_clean_origin`) -> false (pathname is `/challenge`),
        // second isolated eval (`settled_non_challenge_origin`) -> true -> neutralizes in-place with ZERO navigations!
        let nav_calls: Arc<StdMutex<Vec<Value>>> = Arc::new(StdMutex::new(Vec::new()));
        let isolated_eval_count = Arc::new(AtomicUsize::new(0));
        let non_isolated_eval_count = Arc::new(AtomicUsize::new(0));
        let nav_ref = Arc::clone(&nav_calls);
        let iso_ref = Arc::clone(&isolated_eval_count);
        let non_iso_ref = Arc::clone(&non_isolated_eval_count);
        let hook_zero_rtt: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "navigate" => {
                    nav_ref.lock().unwrap().push(params.clone());
                    Ok(json!(true))
                }
                "evaluate" => {
                    let isolated = params.get("isolated").and_then(Value::as_bool).unwrap_or(false);
                    if isolated {
                        let idx = iso_ref.fetch_add(1, Ordering::SeqCst);
                        // 0: already_clean_origin -> false (`/challenge` path); 1: settled_non_challenge_origin -> true
                        Ok(json!(idx >= 1))
                    } else {
                        non_iso_ref.fetch_add(1, Ordering::SeqCst);
                        Ok(json!(true))
                    }
                }
                _ => Ok(json!(true)),
            });

        let rec = rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook_zero_rtt, async {
            engine.restore_about_origin_context_after_verify(true).await
        }));
        assert_eq!(rec, OriginRecovery::Ready);
        assert!(
            nav_calls.lock().unwrap().is_empty(),
            "post-verify settled /challenge 404 origin must neutralize in-place without an /about reload"
        );
        assert_eq!(non_isolated_eval_count.load(Ordering::SeqCst), 1);
        {
            let inner = engine.inner.lock().unwrap();
            assert!(inner.origin_ready);
            assert!(!inner.bootstrap_challenged);
        }

        // Case 2: close-time salvage (`preserve_verified_origin_on_block == false`) MUST NEVER take the
        // 0-RTT in-place shortcut; it must still execute a real network `/about` navigation.
        let salvage_nav_calls: Arc<StdMutex<Vec<Value>>> = Arc::new(StdMutex::new(Vec::new()));
        let salvage_nav_ref = Arc::clone(&salvage_nav_calls);
        let hook_salvage: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "navigate" => {
                    salvage_nav_ref.lock().unwrap().push(params.clone());
                    Ok(json!(true))
                }
                "evaluate" => {
                    let isolated = params.get("isolated").and_then(Value::as_bool).unwrap_or(false);
                    if !isolated {
                        Ok(json!(true))
                    } else if salvage_nav_ref.lock().unwrap().is_empty() {
                        Ok(json!(false))
                    } else {
                        Ok(json!({ "state": "ready" }))
                    }
                }
                _ => Ok(json!(true)),
            });
        let rec_salvage = rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook_salvage, async {
            engine.restore_about_origin_context_after_verify(false).await
        }));
        assert_eq!(rec_salvage, OriginRecovery::Ready);
        assert_eq!(
            salvage_nav_calls.lock().unwrap().len(),
            1,
            "close-time salvage must still perform real network /about navigation"
        );
    }

    #[test]
    fn near_expiry_silent_refresh_uses_real_network_and_enforces_cooldown() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        struct NoopTestHost;
        impl crate::host::CoreHostBackend for NoopTestHost {
            fn emit_json(&self, _event: &str, _payload: Value) {}
            fn open_external_url(&self, _url: &str) -> Result<(), String> {
                Ok(())
            }
            fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
                None
            }
        }
        let host = CoreHostHandle::from_arc(Arc::new(NoopTestHost));
        let engine = BridgeEngine::new(PersistedState::default());
        let now_ms = now_epoch_ms();
        engine.sync_host_session_auth(HostSessionAuthSync {
            scope: Some("near_expiry_test".into()),
            username: Some("alice".into()),
            user_id: Some(1),
            is_logged_in: true,
            session_generation: Some(1),
            raw_cookies: Some("_t=tok; cf_clearance=old_cf".into()),
            user_api_key: None,
            user_api_client_id: None,
            cf_clearance_updated_at_ms: Some(now_ms.saturating_sub(11 * 3600 * 1000)),
            defer_browser_t_sweep: false,
        });
        {
            let mut inner = engine.inner.lock().unwrap();
            inner.initialized = true;
            inner.origin_ready = true;
            inner.last_seeded_token = "tok".to_string();
        }
        let nav_calls: Arc<StdMutex<Vec<Value>>> = Arc::new(StdMutex::new(Vec::new()));
        let nav_ref = Arc::clone(&nav_calls);
        let hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "navigate" => {
                    nav_ref.lock().unwrap().push(params.clone());
                    Ok(json!(true))
                }
                "status" => Ok(json!({
                    "url": "https://linux.do/about",
                    "loading": false,
                    "mainFrameStatus": 200
                })),
                "cookies" => Ok(json!({
                    "cookies": [
                        { "name": "_t", "value": "tok", "domain": "linux.do", "hostOnly": true },
                        { "name": "cf_clearance", "value": "old_cf", "domain": ".linux.do", "hostOnly": false }
                    ]
                })),
                "evaluate" => Ok(json!({ "state": "ready", "csrf": "csrf_ok", "guest": false })),
                _ => Ok(json!(true)),
            });
        rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook, async {
            engine.maybe_silent_near_expiry_refresh_on_foreground(&host, now_ms).await;
            // Immediate second foreground focus while ticket age is still >= 10.5h MUST be throttled!
            engine.maybe_silent_near_expiry_refresh_on_foreground(&host, now_ms + 5_000).await;
        }));
        let calls = nav_calls.lock().unwrap();
        assert_eq!(calls.len(), 1, "near-expiry refresh must coalesce via 15m cooldown across repeated foreground switches");
        assert_eq!(calls[0]["url"], "https://linux.do/about");
        assert_eq!(
            calls[0]["backgroundBootstrap"], true,
            "near-expiry silent refresh must keep backgroundBootstrap=true for Windows WebView2 SPA blocking"
        );
        assert_eq!(
            calls[0]["allowSyntheticBootstrap"], false,
            "near-expiry silent refresh must disable synthetic bootstrap to reach real Cloudflare /about"
        );
    }

    #[test]
    fn purge_challenged_clearance_strips_cf_preserves_t_blacklists_jar_and_clears_browser() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let engine = BridgeEngine::new(PersistedState::default());
        engine.state.lock().unwrap().raw_cookies =
            "_t=keep_t_123; cf_clearance=cf_persisted_old; _forum_session=fs_ok".into();
        let clear_called = Arc::new(AtomicUsize::new(0));
        let clear_ref = Arc::clone(&clear_called);
        let hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, _| match method {
                "cookies" => Ok(json!({
                    "cookies": [
                        { "name": "_t", "value": "keep_t_123", "domain": "linux.do", "hostOnly": true },
                        { "name": "cf_clearance", "value": "cf_jar_old", "domain": ".linux.do", "hostOnly": false }
                    ]
                })),
                "clearForumClearance" => {
                    clear_ref.fetch_add(1, Ordering::SeqCst);
                    Ok(json!(true))
                }
                _ => Ok(json!(true)),
            });
        let mut initial_jar = std::collections::HashSet::new();
        rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook, async {
            engine
                .purge_challenged_clearance_before_challenge_nav(&mut initial_jar)
                .await;
        }));

        assert_eq!(clear_called.load(Ordering::SeqCst), 1);
        let raw = engine.state.lock().unwrap().raw_cookies.clone();
        assert!(raw.contains("_t=keep_t_123"), "must preserve _t");
        assert!(raw.contains("_forum_session=fs_ok"), "must preserve _forum_session");
        assert!(!raw.contains("cf_clearance="), "must strip cf_clearance from persisted state");
        assert!(initial_jar.contains("cf_persisted_old"));
        assert!(initial_jar.contains("cf_jar_old"));
        let auth = engine.cf_authority.lock().unwrap();
        assert!(auth.is_challenged("cf_persisted_old"));
        assert!(auth.is_challenged("cf_jar_old"));
        assert!(!auth.is_challenged("cf_brand_new"));
    }

    #[test]
    fn effective_force_refresh_close_without_pass_arms_15m_reading_sync_snooze() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let events: Arc<StdMutex<Vec<(String, Value)>>> = Arc::new(StdMutex::new(Vec::new()));
        struct RecordingHost(Arc<StdMutex<Vec<(String, Value)>>>);
        impl crate::host::CoreHostBackend for RecordingHost {
            fn emit_json(&self, event: &str, payload: Value) {
                self.0.lock().unwrap().push((event.to_string(), payload));
            }
            fn open_external_url(&self, _url: &str) -> Result<(), String> {
                Ok(())
            }
            fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
                None
            }
        }
        let host = CoreHostHandle::from_arc(Arc::new(RecordingHost(Arc::clone(&events))));
        let engine = BridgeEngine::new(PersistedState::default());
        {
            let rt_guard = engine.inner.lock().unwrap();
            let mut st = rt_guard.screentrack.lock().unwrap();
            for _ in 0..3 {
                st.note_timings_hard_challenge(Some("cf_stale"), "sig_a", 10_000);
            }
            assert!(st.reading_sync_verify_needed);
            st.arm_force_verify();
        }
        let hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, _| match method {
                "status" => Ok(json!({
                    "cancelled": true,
                    "loading": false,
                    "url": "https://linux.do/challenge",
                    "mainFrameStatus": 403,
                    "mainFrameChallenge": true,
                    "observedMainFrameChallenge": true
                })),
                "cookies" => Ok(json!({
                    "cookies": [
                        { "name": "cf_clearance", "value": "cf_stale", "domain": ".linux.do", "hostOnly": false }
                    ]
                })),
                "evaluate" => Ok(json!({ "state": "challenge" })),
                _ => Ok(json!(true)),
            });
        let res = rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook, async {
            engine
                .verify_or_login_with_options(&host, false, true, true, true)
                .await
        }));
        assert_eq!(res.unwrap(), false);
        let snap = engine.reading_sync_status_json();
        assert_eq!(snap["verifyNeeded"], json!(false));
        assert!(
            snap["snoozedUntilMs"].as_i64().unwrap_or(0) > 0,
            "closing /challenge without pass MUST arm 15m unresolved reading-sync snooze instead of clearing unresolved state up front"
        );
    }

    #[test]
    fn close_time_salvage_commits_verified_clearance_and_excludes_initial_jar_cookie() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        struct NoopHost;
        impl crate::host::CoreHostBackend for NoopHost {
            fn emit_json(&self, _event: &str, _payload: Value) {}
            fn open_external_url(&self, _url: &str) -> Result<(), String> {
                Ok(())
            }
            fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
                None
            }
        }
        let host = CoreHostHandle::from_arc(Arc::new(NoopHost));

        // Case 1: `st.raw_cookies` has NO cf_clearance (`pre_verify_cf = None`), while browser jar
        // ALREADY contained `cf_preexisting_jar` at open time. User closes without rotating ->
        // MUST NOT falsely salvage `cf_preexisting_jar`!
        let engine_no_rot = BridgeEngine::new(PersistedState::default());
        let hook_no_rot: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, _| match method {
                "status" => Ok(json!({
                    "cancelled": true,
                    "loading": false,
                    "url": "https://linux.do/challenge",
                    "mainFrameStatus": 403,
                    "mainFrameChallenge": true,
                    "observedMainFrameChallenge": true
                })),
                "cookies" => Ok(json!({
                    "cookies": [
                        { "name": "cf_clearance", "value": "cf_preexisting_jar", "domain": ".linux.do", "hostOnly": false }
                    ]
                })),
                "evaluate" => Ok(json!(true)),
                _ => Ok(json!(true)),
            });
        let res_no_rot = rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook_no_rot, async {
            engine_no_rot
                .complete_site_window(&host, SiteWindow::Verification, true, false, None)
                .await
        }));
        assert_eq!(
            res_no_rot.unwrap(),
            false,
            "pre-existing browser jar cf_clearance must not be mis-salvaged when pre_verify_cf is None"
        );

        // Case 2: Cloudflare minted brand-new `cf_minted_before_close` right before user closed ->
        // fast `/session/csrf.json` salvage succeeds, advances `verify_pass_epoch`, and skips `/about` reload!
        let mut init_rot = PersistedState::default();
        init_rot.raw_cookies = "_t=tok_ok; cf_clearance=cf_old_1".into();
        let engine_rot = BridgeEngine::new(init_rot);
        let cookie_calls = Arc::new(AtomicUsize::new(0));
        let cookie_calls_ref = Arc::clone(&cookie_calls);
        let nav_urls: Arc<StdMutex<Vec<String>>> = Arc::new(StdMutex::new(Vec::new()));
        let nav_urls_ref = Arc::clone(&nav_urls);
        let hook_rot: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "navigate" => {
                    if let Some(u) = params.get("url").and_then(Value::as_str) {
                        nav_urls_ref.lock().unwrap().push(u.to_string());
                    }
                    Ok(json!(true))
                }
                "status" => Ok(json!({
                    "cancelled": true,
                    "loading": false,
                    "url": "https://linux.do/challenge",
                    "mainFrameStatus": 403,
                    "mainFrameChallenge": true,
                    "observedMainFrameChallenge": true
                })),
                "cookies" => {
                    let n = cookie_calls_ref.fetch_add(1, Ordering::SeqCst);
                    if n == 0 {
                        // Opening snapshot inside `run_verify_loop`
                        Ok(json!({
                            "cookies": [
                                { "name": "_t", "value": "tok_ok", "domain": "linux.do", "hostOnly": true },
                                { "name": "cf_clearance", "value": "cf_old_1", "domain": ".linux.do", "hostOnly": false }
                            ]
                        }))
                    } else {
                        // Post-close salvage sees freshly minted ticket
                        Ok(json!({
                            "cookies": [
                                { "name": "_t", "value": "tok_ok", "domain": "linux.do", "hostOnly": true },
                                { "name": "cf_clearance", "value": "cf_minted_before_close", "domain": ".linux.do", "hostOnly": false }
                            ]
                        }))
                    }
                }
                "evaluate" => Ok(json!(true)),
                _ => Ok(json!(true)),
            });
        let res_rot = rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook_rot, async {
            engine_rot
                .complete_site_window(&host, SiteWindow::Verification, true, false, None)
                .await
        }));
        assert_eq!(res_rot.unwrap(), true, "freshly minted cf_clearance must be salvaged on close");
        let auth = engine_rot.cf_authority.lock().unwrap();
        assert_eq!(auth.incumbent.as_deref(), Some("cf_minted_before_close"));
        assert!(
            auth.verify_pass_epoch >= 1,
            "close-time salvage MUST advance verify_pass_epoch so in-flight requests cannot re-poison fresh ticket"
        );
        assert!(
            !nav_urls.lock().unwrap().iter().any(|u| u.contains("/about")),
            "fast salvage on clean origin must avoid a redundant 6s /about navigation"
        );
    }

    #[test]
    fn settle_post_challenge_preconfirmed_breaks_403_loop_while_none_resumes_polling() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        struct NoopHost;
        impl crate::host::CoreHostBackend for NoopHost {
            fn emit_json(&self, _event: &str, _payload: Value) {}
            fn open_external_url(&self, _url: &str) -> Result<(), String> {
                Ok(())
            }
            fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
                None
            }
        }
        let host = CoreHostHandle::from_arc(Arc::new(NoopHost));
        let initial_jar: std::collections::HashSet<String> =
            ["cf_old".to_string()].into_iter().collect();

        // 1. `preconfirmed_fresh_cf = None`: when `status` still reports 403 challenge, MUST fail-closed -> ResumePolling
        let engine_none = BridgeEngine::new(PersistedState::default());
        let hook_403: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, _| match method {
                "status" => Ok(json!({
                    "cancelled": false,
                    "loading": false,
                    "url": "https://linux.do/challenge",
                    "mainFrameStatus": 403,
                    "mainFrameChallenge": true
                })),
                "cookies" => Ok(json!({
                    "cookies": [
                        { "name": "cf_clearance", "value": "cf_fresh_live", "domain": ".linux.do", "hostOnly": false }
                    ]
                })),
                "evaluate" => Ok(json!(true)),
                _ => Ok(json!(true)),
            });
        let out_none = rt
            .block_on(TEST_NATIVE_CALL_HOOK.scope(hook_403.clone(), async {
                engine_none
                    .settle_post_challenge_origin_404_in_place_with_preconfirmed(
                        &host,
                        true,
                        true,
                        Instant::now(),
                        None,
                        Some("cf_old"),
                        &initial_jar,
                        None,
                    )
                    .await
            }))
            .unwrap();
        assert!(matches!(out_none, InPlaceSettleOutcome::ResumePolling));

        // 2. `preconfirmed_fresh_cf = Some("cf_fresh_live")`: bypasses 403 loop on `/challenge`,
        //    commits fresh clearance into `cf_authority`, and completes immediately!
        let engine_some = BridgeEngine::new(PersistedState::default());
        let out_some = rt
            .block_on(TEST_NATIVE_CALL_HOOK.scope(hook_403, async {
                engine_some
                    .settle_post_challenge_origin_404_in_place_with_preconfirmed(
                        &host,
                        true,
                        true,
                        Instant::now(),
                        None,
                        Some("cf_old"),
                        &initial_jar,
                        Some("cf_fresh_live".to_string()),
                    )
                    .await
            }))
            .unwrap();
        assert!(matches!(
            out_some,
            InPlaceSettleOutcome::Completed(SiteWindowResult::Completed)
        ));
        assert_eq!(
            engine_some.cf_authority.lock().unwrap().incumbent.as_deref(),
            Some("cf_fresh_live")
        );
    }
