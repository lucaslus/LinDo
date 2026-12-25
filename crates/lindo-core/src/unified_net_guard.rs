// DO NOT ADD LOGIC: pure re-export / forwarding facade during refactor transition.

pub const CF_MITIGATED_CHALLENGE_PREFIX: &str = "<!--lindo-cf-challenge-->";
pub const MAX_RETRY_AFTER_MS: i64 = 604_800_000;
pub const MAX_RETRY_AFTER_SECS: i64 = 604_800;
pub const FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS: i64 = 6_000;

pub const CF_COLD_SEED_MAX_AGE_MS: i64 = 12 * 3_600 * 1_000;
pub const CF_NATURAL_ROTATION_AGE_MS: i64 = 11 * 3_600 * 1_000;
pub const CF_NEAR_EXPIRY_SILENT_REFRESH_SECS: i64 = 10 * 3_600 + 1_800;

pub const VERIFY_MAX_FAILURES_BEFORE_COOLDOWN: i32 = 3;
pub const VERIFY_FAILURE_COOLDOWN_MS: i64 = 30_000;
pub const VERIFY_INEFFECTIVE_COOLDOWN_MS: i64 = 60_000;
pub const VERIFY_SILENT_BACKOFF_MS: i64 = 45_000;
pub const VERIFY_RECENT_PASS_COALESCE_MS: i64 = 8_000;
pub const VERIFY_REPLY_PROMPT_QUIET_MS: i64 = 5 * 60_000;
pub const VERIFY_PILL_DELAY_MS: i64 = 2_000;

pub const SILENT_USER_DISMISS_SNOOZE_MS: i64 = 180_000;
pub const SILENT_ACTIVE_TYPING_GUARD_MS: i64 = 2_500;

pub const LONG_PAUSE_RECYCLE_THRESHOLD_MS: i64 = 300_000;
pub const SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS: i64 = 5_000;

pub const NETWORK_HISTORY_TTL_MS: i64 = 86_400_000;
pub const NETWORK_HISTORY_MAX_ENTRIES: usize = 16;
pub const NETWORK_HISTORY_WRITE_DEBOUNCE_MS: i64 = 60_000;
pub const NETWORK_HISTORY_MAX_RAW_CHARS: usize = 16_384;

pub const TIMINGS_HARD_CHALLENGE_THRESHOLD: i32 = 3;
pub const POST_LOGIN_POLL_INTERVAL_MS: i64 = 750;
pub const POST_LOGIN_MIN_POST_FINISH_SETTLE_MS: i64 = 3_000;
pub const POST_LOGIN_UNROTATED_POST_FINISH_SETTLE_MS: i64 = 6_500;
pub const POST_LOGIN_HARD_MAX_PARK_MS: i64 = 18_000;
pub const CHALLENGE_LOOP_MIN_RESPONSES: i32 = 3;
pub const CHALLENGE_LOOP_IMMEDIATE_RESPONSES: i32 = 4;
pub const CHALLENGE_LOOP_MIN_ELAPSED_MS: i64 = 8_000;

pub const FLOOR_STORE_MAX_ENTRIES: usize = 500;
pub const PINNED_TOPICS_MAX_ITEMS: usize = 20;


pub use crate::net::*;
pub use crate::stores::*;

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};

    #[test]
    fn retry_after_parses_all_four_sources_and_skips_zero() {
        let now_ms = 1_900_000_000_000i64;
        let wait_body = r#"{"extras":{"wait_seconds":12}}"#;
        assert_eq!(
            server_retry_after_ms(Some("0"), Some("8"), Some(wait_body), now_ms),
            Some(8_000)
        );
        assert_eq!(
            server_retry_after_ms(Some("0"), Some("0"), Some(wait_body), now_ms),
            Some(12_000)
        );
        assert_eq!(
            server_retry_after_ms(None, Some("1900000008"), None, now_ms),
            Some(8_000)
        );
        assert_eq!(
            server_retry_after_ms(None, None, Some("请求太频繁，请等待 2 分钟后再试"), now_ms),
            Some(120_000)
        );
        assert_eq!(
            server_retry_after_ms(None, None, Some("Please try again in 15 seconds."), now_ms),
            Some(15_000)
        );
        assert_eq!(
            effective_retry_after(429, "0", "1900000008", now_ms),
            "8"
        );
        assert_eq!(parse_retry_after_millis(None, None, None, now_ms), 2_000);
    }

    #[test]
    fn cf429_classifier_and_soft429_rehabilitation() {
        let mut auth = UnifiedCfClearanceAuthority::default();
        auth.confirm_healthy("cf_inc", 1_000);
        assert!(auth.has_healthy_incumbent());

        auth.note_challenged(Some("cf_inc"), &[], true);
        assert!(auth.is_challenged("cf_inc"));
        assert!(!auth.is_hard_challenged("cf_inc"));
        assert!(auth.rehabilitate_soft_429_if_confirmed(Some("cf_inc"), 2_000));
        assert!(auth.has_healthy_incumbent());

        auth.note_challenged(Some("cf_inc"), &[], false);
        assert!(auth.is_hard_challenged("cf_inc"));
        assert!(!auth.rehabilitate_soft_429_if_confirmed(Some("cf_inc"), 3_000));

        let rk = challenge_read_key(1, "GET", "https://linux.do/t/topic/42?track_visit=1&page=2");
        let rk_clean = challenge_read_key(1, "GET", "https://linux.do/t/topic/42?page=2");
        assert_eq!(rk, rk_clean);

        let mut cls = Cf429AdaptiveClassifierState::default();
        assert_eq!(cls.challenge_backoff(10_000, Some(&rk), false), 30_000);
        assert_eq!(cls.session_hits, 1);
        assert_eq!(
            effective_global_challenge_429_cooldown_ms(30_000, cls.session_hits, false),
            6_000
        );
        cls.mark_manual_retry(11_000);
        assert!(cls.consume_retry(Some(&rk), 11_500));
        assert!(!cls.consume_retry(Some(&rk), 11_600));
        assert_eq!(cls.challenge_backoff(41_000, Some(&rk), true), 60_000);
        assert_eq!(cls.session_hits, 2);
        assert_eq!(
            effective_global_challenge_429_cooldown_ms(60_000, cls.session_hits, false),
            60_000
        );
    }

    #[test]
    fn cloudflare_challenge_and_502_classification() {
        assert!(looks_like_cloudflare_challenge("<!--lindo-cf-challenge-->{\"errors\":[]}"));
        assert!(looks_like_cloudflare_challenge(
            "<html><head><title>Just a moment...</title></head><body><script>window._cf_chl_opt={};</script></body></html>"
        ));
        assert!(!is_bridge_cloudflare_challenge(
            502,
            "<html><body><div class=\"cf-error-details\">Something went wrong</div></body></html>",
            ""
        ));
        assert!(is_local_gateway_transport_failure_502(
            502,
            "pooled h2 send timeout"
        ));
        assert!(requires_external_sticky_rotate_for_local_502(
            502,
            "pooled h2 send timeout"
        ));
        assert!(!requires_external_sticky_rotate_for_local_502(
            502,
            "upstream boringssl connect timed out"
        ));
    }

    #[test]
    fn floor_and_pinned_stores_and_recycle_policy() {
        assert!(!should_arm_long_resume_recycle(100_000, 350_000, 100_500, 101_000));
        assert!(should_arm_long_resume_recycle(100_000, 350_000, 50_000, 450_000));

        let mut floors = TopicLastViewedFloorStoreState::default();
        assert!(floors.record(101, 42, false));
        let exp = floors.export();
        let mut restored = TopicLastViewedFloorStoreState::default();
        restored.restore(Some(&exp));
        assert_eq!(restored.get(101), Some(42));
        // v1.1.76 LinkedHashMap(accessOrder=true) parity: revisiting the same floor promotes the
        // entry to MRU in memory without setting `dirty = true` or triggering a redundant persist.
        let mut lru = TopicLastViewedFloorStoreState::default();
        assert!(lru.record(1, 5, true));
        for id in 2..=FLOOR_STORE_MAX_ENTRIES as i32 {
            assert!(lru.record(id, 1, true));
        }
        assert!(lru.flush_pending_persist().is_some());
        assert!(!lru.record(1, 5, true));
        assert!(lru.flush_pending_persist().is_none());
        assert!(lru.record(FLOOR_STORE_MAX_ENTRIES as i32 + 1, 1, true));
        assert_eq!(lru.get(1), Some(5));
        assert_eq!(lru.get(2), None);
        assert_eq!(
            resolve_topic_open_floor(None, false, false, None, true, Some(42), Some(88), 100),
            (Some(42), true)
        );
        assert_eq!(
            resolve_topic_open_floor(None, false, false, None, true, Some(1), Some(88), 100),
            (None, false)
        );
        // LD-225: passive floor #1 must NOT overwrite an existing >1 floor or write a passive 1
        // that would block server_last_read_floor fallback; explicit back-to-top #1 DOES record 1.
        let mut passive_guard = TopicLastViewedFloorStoreState::default();
        assert!(!passive_guard.record_with_explicit(77, 1, true, false));
        assert_eq!(passive_guard.get(77), None);
        assert_eq!(
            resolve_topic_open_floor(None, false, false, None, true, passive_guard.get(77), Some(88), 100),
            (Some(88), true)
        );
        assert!(passive_guard.record_with_explicit(77, 45, true, false));
        assert!(!passive_guard.record_with_explicit(77, 1, true, false));
        assert_eq!(passive_guard.get(77), Some(45));
        assert!(passive_guard.record_with_explicit(77, 1, true, true));
        assert_eq!(passive_guard.get(77), Some(1));
        assert_eq!(
            resolve_topic_open_floor(None, false, false, None, true, passive_guard.get(77), Some(88), 100),
            (None, false)
        );
        assert!(passive_guard.merge_legacy_encoded(Some("77:9,88:34,99:1")));
        assert_eq!(passive_guard.get(77), Some(1)); // existing Rust entry preserved as newer
        assert_eq!(passive_guard.get(88), Some(34)); // legacy >1 floor migrated
        assert_eq!(passive_guard.get(99), None); // legacy 1 ignored during migration

        let mut pins = PinnedTopicsStoreState::default();
        let (added, _) = pins.toggle(
            101,
            "  第一帖\n标题  ",
            "开发调优",
            1_000,
            "0088CC",
            false,
            &["鸿蒙".into(), "鸿蒙".into(), "ECH".into()],
            "alex",
            "/avatar/alex.png",
            false,
        );
        assert!(added);
        assert_eq!(pins.entries[0].title, "第一帖 标题");
        assert_eq!(pins.entries[0].tags.len(), 2);
        let (updated, _) = pins.update_metadata_if_pinned(
            101,
            "",
            "",
            "",
            false,
            &[],
            "sam",
            "",
            false,
        );
        assert!(updated);
        assert_eq!(pins.entries[0].author_username, "sam");
        assert_eq!(pins.entries[0].author_avatar_template, "");
        assert_eq!(
            PinnedTopicsStoreState::parse_topic_id_from_input("https://linux.do/t/topic/987654/12"),
            Some(987654)
        );
    }

    #[test]
    fn fakeip_history_and_dns_classification() {
        assert_eq!(
            classify_system_dns_addresses(&["198.18.0.2".into(), "1.1.1.1".into()]),
            "FAKE_IP"
        );
        assert_eq!(
            classify_system_dns_addresses(&["1.1.1.1".into(), "2606:4700:4700::1111".into()]),
            "PUBLIC"
        );
        assert!(is_fake_or_tun_ipv4("198.18.0.2"));
        assert!(is_fake_or_tun_ipv4("172.19.0.1"));
        assert!(!is_fake_or_tun_ipv4("172.17.0.1"));

        let mut f = FakeIpProbeHistoryState::new(true);
        f.observe("PUBLIC");
        assert!(!f.detected);
        f.observe("FAKE_IP");
        assert!(f.detected);
        f.observe("PUBLIC");
        assert!(f.detected);
        f.observe("PUBLIC");
        assert!(!f.detected);
    }

    #[test]
    fn session_cookies_and_js_bridge_headers() {
        let restored = session_cookies_for_restore(
            "cf_clearance=live_cf",
            "_t=saved_token; _forum_session=saved_sess; cf_clearance=stale_cf",
        );
        assert!(restored.contains("_t=saved_token"));
        assert!(restored.contains("_forum_session=saved_sess"));
        assert!(restored.contains("cf_clearance=live_cf"));
        assert!(!restored.contains("stale_cf"));

        // v1.1.73: empty or placeholder _t duplicate must not shadow a valid rotated token
        let shadow = session_cookies_for_restore(
            "_t=valid_rotated_t; _t=; _t=demo_session_token; cf_clearance=live_cf",
            "_t=old_saved_t",
        );
        assert!(shadow.contains("_t=valid_rotated_t"));
        assert!(!shadow.contains("old_saved_t"));
        assert!(!shadow.contains("demo_session_token"));
    }

    #[test]
    fn background_request_pacer_enforces_spacing_fg_hold_cap_and_exempt() {
        let mut p = BackgroundRequestPacerState::default();
        assert_eq!(p.reserve_delay_ms(10_000, false), 0);
        assert_eq!(p.reserve_delay_ms(10_000, false), 1_500);
        assert_eq!(p.reserve_delay_ms(10_000, false), 3_000);
        assert_eq!(p.reserve_delay_ms(10_000, false), 4_500);
        // Capped at maxWaitMs = 4500
        assert_eq!(p.reserve_delay_ms(10_000, false), 4_500);
        // Exempt interactive background bypasses spacing and quiet hold
        assert_eq!(p.reserve_delay_ms(10_000, true), 0);

        p.reset();
        p.note_foreground_navigation(20_000);
        assert_eq!(p.reserve_delay_ms(20_500, false), 1_500);
        assert_eq!(p.reserve_delay_ms(20_500, false), 3_000);
        assert_eq!(p.reserve_delay_ms(20_500, true), 0);
    }

    #[test]
    fn ech_routing_force_direct_migration_and_chromium_major() {
        assert_eq!(parse_ech_routing_mode(""), "ech_force_direct");
        assert_eq!(parse_ech_routing_mode("force_direct"), "ech_force_direct");
        assert_eq!(parse_ech_routing_mode("ech_force_direct"), "ech_force_direct");
        assert_eq!(parse_ech_routing_mode("smart_auto"), "smart_auto");
        assert_eq!(parse_ech_routing_mode("ech_priority"), "smart_auto");
        assert_eq!(parse_ech_routing_mode("system_default"), "system_default");

        let mig = migrate_ech_routing_mode_v71(None);
        assert_eq!(mig["mode"], "ech_force_direct");
        assert_eq!(mig["migrated"], true);
        assert_eq!(mig["persist"], true);

        let kept = migrate_ech_routing_mode_v71(Some("smart_auto"));
        assert_eq!(kept["mode"], "smart_auto");
        assert_eq!(kept["migrated"], false);
        assert_eq!(kept["persist"], false);

        // FORCE_DIRECT over proxy/FakeIP without VPN runs direct
        let direct_proxy = decide_ech_gateway_route_full("force_direct", false, true, true, true, true, false);
        assert_eq!(direct_proxy["shouldRun"], true);
        assert_eq!(direct_proxy["bypassVpn"], false);
        assert_eq!(direct_proxy["yielded"], false);

        // FORCE_DIRECT with VPN + canBindPhys=true bypasses VPN
        let vpn_bind = decide_ech_gateway_route_full("ech_force_direct", true, true, true, true, true, true);
        assert_eq!(vpn_bind["shouldRun"], true);
        assert_eq!(vpn_bind["bypassVpn"], true);
        assert_eq!(vpn_bind["yielded"], false);

        // FORCE_DIRECT with VPN + canBindPhys=false yields for VPN lockdown safety
        let vpn_lock = decide_ech_gateway_route_full("ech_force_direct", true, true, true, true, true, false);
        assert_eq!(vpn_lock["shouldRun"], false);
        assert_eq!(vpn_lock["bypassVpn"], false);
        assert_eq!(vpn_lock["yielded"], true);
        assert_eq!(vpn_lock["wantTlsBridge"], true);

        // SMART_AUTO yields on VPN/proxy/FakeIP
        let smart_yield = decide_ech_gateway_route_full("smart_auto", false, true, true, false, true, true);
        assert_eq!(smart_yield["shouldRun"], false);
        assert_eq!(smart_yield["wantTlsBridge"], true);
        assert_eq!(smart_yield["yielded"], false);

        // SYSTEM_DEFAULT always off
        let sys = decide_ech_gateway_route_full("system_default", false, false, true, false, true, true);
        assert_eq!(sys["shouldRun"], false);
        assert_eq!(sys["wantTlsBridge"], false);

        assert_eq!(parse_chromium_major_version("Mozilla/5.0 Chrome/114.0.0.0 Safari/537.36"), 114);
        assert_eq!(parse_chromium_major_version("Mozilla/5.0 CriOS/132.0.6834.100 Mobile"), 132);
        assert_eq!(parse_chromium_major_version("131.0.6778.135"), 131);
        assert_eq!(parse_chromium_major_version("UnknownBrowser/1.0"), 0);
        assert_eq!(parse_chromium_major_version("70.0.0.0"), 70);
        assert_eq!(parse_chromium_major_version("116-beta.0.1"), 116);
        assert_eq!(parse_chromium_major_version("0.1.0"), 0);

        assert!(can_offer_force_direct_recovery("smart_auto", true, false, false, true, ""));
        assert!(!can_offer_force_direct_recovery("force_direct", true, false, false, true, ""));
        assert!(!can_offer_force_direct_recovery("smart_auto", true, false, true, true, ""));
        assert!(!can_offer_force_direct_recovery("smart_auto", true, false, false, true, "native library missing"));
    }

    #[test]
    fn post_login_settle_policy_matches_v72_thresholds() {
        assert_eq!(
            evaluate_post_login_settle(1_000, Some(500), false, false)["decision"],
            "abort_session_changed"
        );
        assert_eq!(
            evaluate_post_login_settle(4_000, Some(2_999), true, true)["decision"],
            "continue"
        );
        let rotated = evaluate_post_login_settle(4_000, Some(3_000), true, true);
        assert_eq!(rotated["decision"], "complete");
        assert_eq!(rotated["reason"], "rt_rotated_and_settled");

        assert_eq!(
            evaluate_post_login_settle(7_000, Some(6_499), false, true)["decision"],
            "continue"
        );
        let unrotated = evaluate_post_login_settle(7_000, Some(6_500), false, true);
        assert_eq!(unrotated["decision"], "complete");
        assert_eq!(unrotated["reason"], "post_finish_settled");

        let hard_cap = evaluate_post_login_settle(18_000, None, false, true);
        assert_eq!(hard_cap["decision"], "complete");
        assert_eq!(hard_cap["reason"], "hard_cap_reached");
    }

    #[test]
    fn reading_sync_challenge_and_timing_backoff_and_v73_guard_updates() {
        let mut net = UnifiedNetEngineState::default();
        assert!(!net.note_timings_hard_challenge(Some("cf_a"), "wifi_a", 1_000));
        assert!(!net.note_timings_hard_challenge(Some("cf_a"), "wifi_a", 1_000));
        assert!(net.note_timings_hard_challenge(Some("cf_a"), "wifi_a", 1_000));
        assert_eq!(net.reading_sync_status()["readingSyncVerifyNeeded"], true);
        assert_eq!(net.reading_sync_status()["hasUnresolved"], true);

        net.dismiss_reading_sync_verify_hint(Some("cf_a"), "wifi_a", 1_000);
        assert_eq!(net.reading_sync_status()["readingSyncVerifyNeeded"], false);
        // Same cf_clearance or cleared null ticket remains suppressed on same network within 30m snooze
        assert!(!net.note_timings_hard_challenge(Some("cf_a"), "wifi_a", 2_000));
        assert!(!net.note_timings_hard_challenge(None, "wifi_a", 2_000));
        assert!(!net.note_timings_hard_challenge(None, "wifi_a", 2_000));
        assert!(!net.note_timings_hard_challenge(None, "wifi_a", 2_000));
        // Brand-new non-empty ticket resets streak and re-alerts on its 3rd hard challenge
        assert!(!net.note_timings_hard_challenge(Some("cf_b"), "wifi_a", 3_000));
        assert!(!net.note_timings_hard_challenge(Some("cf_b"), "wifi_a", 3_000));
        assert!(net.note_timings_hard_challenge(Some("cf_b"), "wifi_a", 3_000));

        net.arm_reading_sync_force_verify();
        assert!(net.consume_force_refresh_clearance_on_next_manual_verify());
        assert!(!net.consume_force_refresh_clearance_on_next_manual_verify());
        net.on_verification_finished_without_pass("wifi_a", 10_000);
        assert!(!net.note_timings_hard_challenge(None, "wifi_a", 20_000));
        assert!(!net.note_timings_hard_challenge(None, "wifi_a", 20_000));
        assert!(!net.note_timings_hard_challenge(None, "wifi_a", 20_000));
        let after_16m = 10_000 + 16 * 60_000;
        assert!(!net.note_timings_hard_challenge(None, "wifi_a", after_16m));
        assert!(!net.note_timings_hard_challenge(None, "wifi_a", after_16m));
        assert!(net.note_timings_hard_challenge(None, "wifi_a", after_16m));

        // ReadingTimingBackoff 120s -> 240s -> 300s + <4s dedupe + idle reset
        assert_eq!(net.screentrack.lock().unwrap().timing_backoff.record(1, 10_000), 120_000);
        assert_eq!(net.screentrack.lock().unwrap().timing_backoff.record(1, 12_000), 118_000);
        assert_eq!(net.screentrack.lock().unwrap().timing_backoff.record(1, 20_000), 240_000);
        assert_eq!(net.screentrack.lock().unwrap().timing_backoff.record(1, 30_000), 300_000);
        net.reset_reading_sync_challenge_state(true);
        // P1-3 invariant: reset_reading_sync_challenge_state NEVER wipes an active timings backoff!
        assert_eq!(net.screentrack.lock().unwrap().timing_backoff.remaining(1, 31_000), 299_000);
        net.screentrack.lock().unwrap().timing_backoff.reset();
        assert_eq!(net.screentrack.lock().unwrap().timing_backoff.remaining(1, 31_000), 0);

        // BackgroundChallengeTracker telemetry never rotates sticky IP
        let mut bg = BackgroundChallengeTrackerState::new(30 * 60_000, 5_000, false);
        for i in 0..5 {
            let d = bg.on_background_challenge(false, true, 1_000 + i * 100, true);
            assert!(!d.rotate_ech_sticky_ip);
            assert!(!d.invalidate_clearance);
        }
        bg.note_healthy_response(false);
        assert_eq!(bg.consecutive_telemetry_hits, 0);

        // TimeoutBlackholeDetector enforces 60s maxGapMs
        let mut bh = TimeoutBlackholeDetectorState::new(4_000, 2, 300_000);
        assert!(!bh.record_connect_timeout(Some("http_fetch"), 1_000));
        assert!(!bh.record_connect_timeout(Some("http_fetch"), 70_000));
        assert_eq!(bh.wave_count(), 1);
        assert!(bh.record_connect_timeout(Some("http_fetch"), 75_000));
        assert!(!bh.should_rotate_profile(200_000));

        // DNS signature strips IPv6 link-local and sorts deterministically
        assert_eq!(
            normalize_dns_server_list_signature("fe80::face:1%wlan0, 8.8.8.8, 1.1.1.1, 1.1.1.1"),
            "1.1.1.1,8.8.8.8"
        );
        assert_eq!(
            normalize_dns_server_list_signature("fe80::1%wlan0"),
            "linklocal"
        );
        assert_eq!(
            normalize_effective_network_signature("wifi,vpn|tun0|fe80::1%tun0, 198.18.0.2"),
            "vpn|tun0|198.18.0.2"
        );
        assert_eq!(
            normalize_effective_network_signature("wifi|wlan0|8.8.8.8, fe80::1%wlan0, 1.1.1.1"),
            "wifi|wlan0|1.1.1.1,8.8.8.8"
        );

        // Passive poll includes site.json
        assert!(is_passive_background_poll_url("GET", "https://linux.do/site.json"));

        // Challenge widget subresource filter v1.1.73
        assert!(!is_critical_challenge_widget_subresource_failure_with_path(
            "challenges.cloudflare.com",
            "net::ERR_FAILED",
            "/cdn-cgi/challenge-platform/h/b/fo/123",
            Some(-1)
        ));
        assert!(!is_critical_challenge_widget_subresource_failure_with_path(
            "challenges.cloudflare.com",
            "net::ERR_FAILED",
            "/cdn-cgi/challenge-platform/other",
            Some(-1)
        ));
        assert!(is_critical_challenge_widget_subresource_failure_with_path(
            "challenges.cloudflare.com",
            "net::ERR_FAILED",
            "/turnstile/v0/api.js",
            Some(-1)
        ));
        assert!(!is_critical_challenge_widget_subresource_failure_with_path(
            "challenges.cloudflare.com",
            "net::ERR_BLOCKED_BY_ORB",
            "/turnstile/v0/api.js",
            Some(-1)
        ));
        assert!(is_verification_challenge_looping(4, 1_000));
        assert!(is_verification_challenge_looping(3, 8_000));
        assert!(!is_verification_challenge_looping(3, 7_999));
    }

    #[test]
    fn forum_unread_dedupes_pm_threads_and_client_hints_match_chromium_grease() {
        let mut fu = ForumUnreadState::default();
        let s1 = fu.on_summary(5, Some(2));
        assert_eq!(s1["notifications"], 3);
        assert_eq!(s1["privateMessages"], 2);
        assert_eq!(s1["total"], 5);

        let s2 = fu.on_notifications(
            &[
                ForumUnreadNotificationInput {
                    id: 1,
                    topic_id: 500,
                    post_number: 2,
                    read: false,
                    is_private_message: true,
                },
                ForumUnreadNotificationInput {
                    id: 2,
                    topic_id: 500,
                    post_number: 3,
                    read: false,
                    is_private_message: true,
                },
                ForumUnreadNotificationInput {
                    id: 3,
                    topic_id: 600,
                    post_number: 1,
                    read: false,
                    is_private_message: false,
                },
            ],
            5,
            60,
        );
        // Topic 500 deduplicates to 1 PM thread; summary_pm stays max(2, 1) = 2
        assert_eq!(s2["notifications"], 1);
        assert_eq!(s2["privateMessages"], 2);
        assert_eq!(s2["total"], 3);

        // Marking notifications read preserves PM thread 500 in inbox
        let s3 = fu.mark_notifications_read();
        assert_eq!(s3["notifications"], 0);
        assert_eq!(s3["privateMessages"], 2);

        // Complete inbox with only topic 500 unread replaces summary_pm
        let s4 = fu.on_inbox(
            &[ForumUnreadInboxRowInput {
                id: 500,
                unseen: false,
                unread_posts: 1,
                highest_post_number: 4,
                posts_count: 4,
            }],
            true,
            0,
        );
        assert_eq!(s4["notifications"], 0);
        assert_eq!(s4["privateMessages"], 1);
        assert_eq!(s4["total"], 1);

        // Reading floor 3 (< 4) keeps topic 500 unread; reading floor 4 clears it
        let s5 = fu.mark_topic_read(500, 3);
        assert_eq!(s5["privateMessages"], 1);
        let s6 = fu.mark_topic_read(500, 4);
        assert_eq!(s6["privateMessages"], 0);
        assert_eq!(s6["total"], 0);

        let s7 = fu.mark_notification_read(2);
        assert_eq!(s7["notifications"], 0);
        let s8 = fu.reset();
        assert_eq!(s8["hasValue"], false);
        assert_eq!(s8["notifications"], Value::Null);

        // ClientHints GREASE parity
        let chrome_android = "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.6778.135 Mobile Safari/537.36";
        let ch = client_hints_from_ua(Some(chrome_android), None);
        assert_eq!(ch["sec-ch-ua-mobile"], "?1");
        assert_eq!(ch["sec-ch-ua-platform"], "\"Android\"");
        // seed 131: c1=131%11=10 "_", c2=0 " ", greaseVer=131%3=2 "24", order=131%6=5 [2,1,0]
        assert_eq!(
            ch["sec-ch-ua"],
            "\"Google Chrome\";v=\"131\", \"Chromium\";v=\"131\", \"Not_A Brand\";v=\"24\""
        );

        let wv_override = client_hints_from_ua(Some(chrome_android), Some("Android WebView"));
        assert!(wv_override["sec-ch-ua"]
            .as_str()
            .unwrap()
            .contains("\"Android WebView\";v=\"131\""));

        let safari = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15";
        assert_eq!(client_hints_from_ua(Some(safari), None), json!({}));
    }

    #[test]
    fn unified_cf_authority_hard_challenge_survives_soft_429_burst_and_allows_unrelated_soft_rehab() {
        let mut auth = UnifiedCfClearanceAuthority::default();
        let t0 = 1_700_000_000_000i64;
        auth.confirm_healthy("cf_hard_old", t0);
        auth.note_challenged(Some("cf_hard_old"), &[], false);
        assert!(auth.is_hard_challenged("cf_hard_old"));
        assert!(auth.is_challenged("cf_hard_old"));

        // Four subsequent soft-429 tickets MUST NOT evict `cf_hard_old` from hard_challenged_values
        for idx in 1..=4 {
            auth.note_challenged(Some(&format!("cf_soft_{idx}")), &[], true);
        }
        assert!(auth.is_hard_challenged("cf_hard_old"));
        assert!(auth.is_challenged("cf_hard_old"));
        assert!(!auth.rehabilitate_soft_429_if_confirmed(Some("cf_hard_old"), t0 + 60_000));

        // Meanwhile an unrelated newer soft-429 ticket CAN rehabilitate on its own healthy 2xx
        // without un-marking `cf_hard_old`
        assert!(auth.rehabilitate_soft_429_if_confirmed(Some("cf_soft_4"), t0 + 90_000));
        assert!(!auth.is_challenged("cf_soft_4"));
        assert!(auth.is_hard_challenged("cf_hard_old"));
        assert!(auth.is_challenged("cf_hard_old"));
    }
}
