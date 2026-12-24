use lindo_core::domains::verify_routing::{
    decide_rescue_banner, resolve_vpn_bypass_route_state, RescueBannerDecision, RescueReason,
    VpnBypassRouteState,
};
use lindo_core::unified_net_guard::dispatch_sync_command;
use serde_json::json;

#[test]
fn bdd_force_direct_mode_suppresses_empty_widget_blocked_banner_while_preserving_actionable_rescues() {
    // Given: user is already in `ech_force_direct` (or active direct gateway) without VPN lockdown yield
    // When: Turnstile widget stall check fires
    // Then: empty "验证码加载受阻" banner with no action button is suppressed
    assert_eq!(
        decide_rescue_banner(RescueReason::WidgetBlocked, true, true, "ech_force_direct", false),
        RescueBannerDecision::SuppressEmptyBanner
    );
    assert_eq!(
        decide_rescue_banner(RescueReason::WidgetBlocked, true, false, "ech_force_direct", false),
        RescueBannerDecision::SuppressEmptyBanner
    );
    let ffi_suppressed = dispatch_sync_command(
        "ug_decide_rescue_banner",
        &json!({
            "reason": "widget_blocked",
            "echSupported": true,
            "echActive": true,
            "echMode": "ech_force_direct",
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(ffi_suppressed["emit"], false);
    assert_eq!(ffi_suppressed["suppressed"], true);

    // Given: user is on `smart_auto` through a split-tunnel proxy (`ech_active == false`)
    // Then: actionable "切换内置直连" rescue banner IS emitted
    assert_eq!(
        decide_rescue_banner(RescueReason::WidgetBlocked, true, false, "smart_auto", false),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: true,
            show_native_button: true,
            vpn_yielded: false,
        }
    );

    // Given: OS VPN lockdown blocked physical NIC binding (`vpn_yielded == true`)
    // Then: proxy global-mode guidance banner IS emitted (`can_force_direct = false, vpn_yielded = true`)
    assert_eq!(
        decide_rescue_banner(RescueReason::WidgetBlocked, true, false, "ech_force_direct", true),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: false,
            show_native_button: false,
            vpn_yielded: true,
        }
    );

    // Given: challenge loop detected even in direct mode -> loop notice remains visible
    assert!(matches!(
        decide_rescue_banner(RescueReason::ChallengeLoop, true, true, "ech_force_direct", false),
        RescueBannerDecision::Emit {
            reason: RescueReason::ChallengeLoop,
            can_force_direct: false,
            ..
        }
    ));
}

#[test]
fn bdd_vpn_bypass_route_state_resolves_consistently_across_all_platforms() {
    assert_eq!(
        resolve_vpn_bypass_route_state(true, false, true, true, true),
        VpnBypassRouteState::Bypassed
    );
    assert_eq!(
        resolve_vpn_bypass_route_state(true, true, true, false, true),
        VpnBypassRouteState::Blocked
    );
    assert_eq!(
        resolve_vpn_bypass_route_state(true, false, true, false, true),
        VpnBypassRouteState::Blocked
    );
    assert_eq!(
        resolve_vpn_bypass_route_state(true, false, false, false, true),
        VpnBypassRouteState::ProxyMode
    );
    assert_eq!(
        resolve_vpn_bypass_route_state(false, false, true, true, true),
        VpnBypassRouteState::NoVpn
    );

    assert_eq!(
        dispatch_sync_command(
            "ug_vpn_bypass_resolve_route_state",
            &json!({
                "vpnActive": true,
                "vpnLockdownYielded": false,
                "modeIsForceDirect": true,
                "echActive": true,
                "echSupported": true
            })
        ),
        Some(json!("BYPASSED"))
    );
}

#[test]
fn bdd_unsupported_ech_platform_keeps_widget_blocked_banner_and_separates_android_vs_chromium_err_minus_3() {
    // Given: macOS < 14 (`ech_supported == false`) with `ech_force_direct` stored mode
    // When: Turnstile widget is blocked
    // Then: banner MUST NOT be suppressed because ECH direct is unavailable on that OS
    assert_eq!(
        decide_rescue_banner(RescueReason::WidgetBlocked, false, false, "ech_force_direct", false),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: false,
            show_native_button: false,
            vpn_yielded: false,
        }
    );

    // Given: legacy Chrome < 100 or pre-release version strings
    assert_eq!(
        dispatch_sync_command("ug_parse_chromium_major_version", &json!({ "versionName": "70.0.0.0" })),
        Some(json!(70))
    );
    assert_eq!(
        dispatch_sync_command("ug_parse_chromium_major_version", &json!({ "versionName": "116-beta.0.1" })),
        Some(json!(116))
    );

    // Given: errorCode -3 on challenges.cloudflare.com
    // When: Android WebView reports ERROR_UNSUPPORTED_AUTH_SCHEME (-3, isChromiumNetError=false) -> critical!
    assert_eq!(
        dispatch_sync_command(
            "ug_is_critical_challenge_widget_failure",
            &json!({
                "host": "challenges.cloudflare.com",
                "description": "ERROR_UNSUPPORTED_AUTH_SCHEME",
                "path": "/turnstile/v0/api.js",
                "errorCode": -3,
                "isChromiumNetError": false
            })
        ),
        Some(json!(true))
    );
    // When: Chromium/ArkWeb reports ERR_ABORTED (-3, isChromiumNetError=true) -> non-critical abort
    assert_eq!(
        dispatch_sync_command(
            "ug_is_critical_challenge_widget_failure",
            &json!({
                "host": "challenges.cloudflare.com",
                "description": "",
                "path": "/turnstile/v0/api.js",
                "errorCode": -3,
                "isChromiumNetError": true
            })
        ),
        Some(json!(false))
    );
}

#[test]
fn bdd_non_ascii_deep_links_iso_retry_after_and_windows_cross_crate_exports() {
    // P0: external crate (tests/) compiles directly against Windows desktop-tauri cross-crate exports
    assert!(lindo_core::ech_desktop::attachment_route_via_gateway(18443, Some(18443)));
    assert!(!lindo_core::ech_desktop::attachment_route_via_gateway(18443, Some(0)));
    assert!(lindo_core::platform_bridge::should_block_hidden_bridge_subresource(
        true,
        "script",
        "https://linux.do/assets/chunk.abc.js"
    ));
    assert!(!lindo_core::platform_bridge::should_block_hidden_bridge_subresource(
        false,
        "script",
        "https://linux.do/assets/chunk.abc.js"
    ));

    // P1: non-ASCII decoded paths must never panic on UTF-8 byte boundaries
    for rejected in [
        "https://linux.do/中文",
        "https://linux.do/%E4%B8%AD%E6%96%87",
        "https://linux.do/é",
        "https://linux.do/%C3%A9",
    ] {
        assert_eq!(
            lindo_core::domain_coordinators::extract_in_app_route_url(Some(rejected)),
            None,
            "unexpected accept for {rejected}"
        );
    }
    for allowed in [
        "https://linux.do/u/张三",
        "https://linux.do/u/%E5%BC%A0%E4%B8%89",
        "https://linux.do/tag/中文",
        "https://linux.do/tag/%E4%B8%AD%E6%96%87",
    ] {
        assert_eq!(
            lindo_core::domain_coordinators::extract_in_app_route_url(Some(allowed)),
            Some(allowed.to_string()),
            "expected valid non-ASCII content link for {allowed}"
        );
    }
    assert_eq!(
        lindo_core::domain_coordinators::extract_first_shared_in_app_route_url(Some(
            "看看这个页面 https://linux.do/中文 以及 https://linux.do/u/张三！"
        )),
        Some("https://linux.do/u/张三".to_string())
    );

    // P2: minute-precision ISO-8601 Retry-After without seconds
    // 2026-12-22T10:30Z = 1797935400s; nowMs = 1797935340_000 -> 60_000ms
    assert_eq!(
        dispatch_sync_command(
            "ug_server_retry_after_ms",
            &json!({
                "retryAfterHeader": "2026-12-22T10:30Z",
                "rateLimitResetHeader": "",
                "bodyText": "",
                "nowMs": 1_797_935_340_000_i64
            })
        ),
        Some(json!(60_000))
    );

    // P2: CN wait text picks earliest match across reverse & prefix patterns
    assert_eq!(
        dispatch_sync_command(
            "ug_server_retry_after_ms",
            &json!({
                "retryAfterHeader": "",
                "rateLimitResetHeader": "",
                "bodyText": "请15秒后重试，或等待 2 分钟",
                "nowMs": 1_000_i64
            })
        ),
        Some(json!(15_000))
    );

    // P2: Timezone-less ISO Retry-After must return None and fall through to X-RateLimit-Reset
    assert_eq!(
        dispatch_sync_command(
            "ug_server_retry_after_ms",
            &json!({
                "retryAfterHeader": "2026-12-22T10:30",
                "rateLimitResetHeader": "12",
                "bodyText": "",
                "nowMs": 1_797_935_340_000_i64
            })
        ),
        Some(json!(12_000))
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_server_retry_after_ms",
            &json!({
                "retryAfterHeader": "2026-12-22 10:30:00",
                "rateLimitResetHeader": "9",
                "bodyText": "",
                "nowMs": 1_797_935_340_000_i64
            })
        ),
        Some(json!(9_000))
    );

    // P2: `ug_verify_abort_active` clears only active_round while preserving round counter & cooldowns
    let vh = dispatch_sync_command("ug_verify_create", &json!({})).unwrap().as_u64().unwrap();
    let r1 = dispatch_sync_command(
        "ug_verify_join_or_start",
        &json!({ "handle": vh, "requestedLevel": 1, "nowMs": 10_000, "isPostPassReplay": false })
    ).unwrap()["round"].as_i64().unwrap();
    assert_eq!(r1, 1);
    dispatch_sync_command(
        "ug_verify_finish_flight",
        &json!({ "handle": vh, "round": r1, "passed": false, "finalLevel": 1, "nowMs": 11_000, "abandoned": false })
    );
    let r2 = dispatch_sync_command(
        "ug_verify_join_or_start",
        &json!({ "handle": vh, "requestedLevel": 1, "nowMs": 12_000, "isPostPassReplay": false })
    ).unwrap()["round"].as_i64().unwrap();
    assert_eq!(r2, 2);
    dispatch_sync_command("ug_verify_abort_active", &json!({ "handle": vh, "round": r2 }));
    let snap = dispatch_sync_command("ug_verify_snapshot", &json!({ "handle": vh, "nowMs": 13_000 })).unwrap();
    assert_eq!(snap["active"], false);
    assert_eq!(snap["round"], 2);
    assert_eq!(snap["consecutiveFailures"], 1);
    assert_eq!(
        dispatch_sync_command("ug_verify_destroy", &json!({ "handle": vh })),
        Some(json!(true))
    );
    assert_eq!(
        dispatch_sync_command("ug_verify_destroy", &json!({ "handle": vh })),
        Some(json!(false))
    );

    // P2: PinnedTopicsStore Unicode case-insensitive author comparison preserves avatar & op_verified
    let mut pins = lindo_core::unified_net_guard::PinnedTopicsStoreState::default();
    pins.pin(101, "T", "Cat", 1_000, "", false, &[], "ÜberOp", "/a.png", true);
    let (changed, _) = pins.update_metadata_if_pinned(101, "T2", "", "", false, &[], "überop", "", false);
    assert!(changed);
    assert_eq!(pins.entries[0].author_avatar_template, "/a.png");
    assert!(pins.entries[0].op_verified);

    // Round 4: RFC-850 Retry-After HTTP-date, millisecond X-RateLimit-Reset, and zero-ms cross-op guard
    // Wednesday, 21-Oct-26 07:28:00 GMT == 1_792_567_680s; now = 1_792_567_650s -> 30_000ms
    assert_eq!(
        dispatch_sync_command(
            "ug_server_retry_after_ms",
            &json!({
                "retryAfterHeader": "Wednesday, 21-Oct-26 07:28:00 GMT",
                "rateLimitResetHeader": "",
                "bodyText": "",
                "nowMs": 1_792_567_650_000_i64
            })
        ),
        Some(json!(30_000))
    );
    // Millisecond Unix epoch X-RateLimit-Reset (45s ahead)
    assert_eq!(
        dispatch_sync_command(
            "ug_server_retry_after_ms",
            &json!({
                "retryAfterHeader": "",
                "rateLimitResetHeader": "1792567695000",
                "bodyText": "",
                "nowMs": 1_792_567_650_000_i64
            })
        ),
        Some(json!(45_000))
    );
    // `ug_net_note_fg_429_cross_op` with cooldownMs <= 0 must not overwrite/clear an active cooldown
    let scope = "bdd_round4_cross_op_scope";
    dispatch_sync_command("ug_net_reset_for_testing", &json!({ "scope": scope, "nowMs": 1_000 }));
    dispatch_sync_command(
        "ug_net_note_fg_429_cross_op",
        &json!({ "scope": scope, "cooldownMs": 6_000, "nowMs": 1_000 })
    );
    dispatch_sync_command(
        "ug_net_note_fg_429_cross_op",
        &json!({ "scope": scope, "cooldownMs": 0, "nowMs": 2_000 })
    );
    let st = dispatch_sync_command("ug_net_query_status", &json!({ "scope": scope, "nowMs": 2_000 })).unwrap();
    assert_eq!(st["fgChallenge429CrossOpRemainingMs"], 5_000);
}

#[test]
fn bdd_round5_preferred_fresh_clearance_172_19_fakeip_subsecond_reset_and_start_path_validation() {
    use lindo_core::net_policy::CfClearanceAuthority;
    use std::ffi::{c_char, c_void, CString};

    // 1. `select_winner_with_preferred` picks the exact fresh ticket even when an older
    //    unchallenged `.linux.do` entry coexists with a fresh `host_only` cookie.
    let mut auth = CfClearanceAuthority::default();
    let candidates = vec![
        ("cf_old_dot".to_string(), false),
        ("cf_fresh_host".to_string(), true),
    ];
    assert_eq!(
        auth.select_winner_with_preferred(&candidates, true, 1_700_000_000_000, Some("cf_fresh_host")),
        Some("cf_fresh_host".to_string())
    );

    // 2. Preserve v1.1.76 RFC 2544 vs TUN distinction: system DNS classifies strictly
    //    `198.18.0.0/15` as FAKE_IP (`172.19.0.0/16` stays UNKNOWN to avoid corporate/Docker
    //    false positives), while TUN interface helper `ug_is_fake_or_tun_ipv4` detects `172.19/16`.
    assert_eq!(
        dispatch_sync_command(
            "ug_classify_system_dns",
            &json!({ "addresses": ["172.19.0.1", "1.1.1.1"] })
        ),
        Some(json!("UNKNOWN"))
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_classify_system_dns",
            &json!({ "addresses": ["198.18.0.1", "1.1.1.1"] })
        ),
        Some(json!("FAKE_IP"))
    );
    assert_eq!(
        dispatch_sync_command("ug_is_fake_or_tun_ipv4", &json!({ "ip": "172.19.0.1" })),
        Some(json!(true))
    );

    // 3. Sub-second future millisecond `X-RateLimit-Reset` rounds UP to 1_000ms instead of truncating to None
    assert_eq!(
        dispatch_sync_command(
            "ug_server_retry_after_ms",
            &json!({
                "retryAfterHeader": "",
                "rateLimitResetHeader": "1792567650400",
                "bodyText": "",
                "nowMs": 1_792_567_650_000_i64
            })
        ),
        Some(json!(1_000))
    );

    // 4. `lindo_core_start` rejects NULL, empty, and invalid UTF-8 `app_data_dir_utf8` before OnceLock init
    extern "C" fn noop_cb(_: *mut c_void, _: u64, _: *const c_char, _: *const c_char) {}
    let empty_c = CString::new("   ").unwrap();
    let ver_c = CString::new("1.1.77-test").unwrap();
    let invalid_utf8: [c_char; 3] = [0xffu8 as c_char, 0xfeu8 as c_char, 0];
    assert_eq!(
        lindo_core::ffi::lindo_core_start(std::ptr::null(), ver_c.as_ptr(), std::ptr::null_mut(), Some(noop_cb), None),
        -2
    );
    assert_eq!(
        lindo_core::ffi::lindo_core_start(empty_c.as_ptr(), ver_c.as_ptr(), std::ptr::null_mut(), Some(noop_cb), None),
        -2
    );
    assert_eq!(
        lindo_core::ffi::lindo_core_start(invalid_utf8.as_ptr(), ver_c.as_ptr(), std::ptr::null_mut(), Some(noop_cb), None),
        -3
    );
}
