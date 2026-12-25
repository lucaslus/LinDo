use lindo_core::domains::verify_routing::{
    decide_rescue_banner, decide_rescue_banner_with_proxy, resolve_vpn_bypass_route_state,
    RescueBannerDecision, RescueReason, VpnBypassRouteState,
};
use lindo_core::unified_net_guard::dispatch_sync_command;
use serde_json::json;

#[test]
fn bdd_bidirectional_rescue_banner_eliminates_dead_ends_in_all_routing_modes() {
    // Given: user is on `ech_force_direct` without proxy/VPN and Turnstile widget is blocked
    // When: rescue arbiter evaluates
    // Then: offers reverse switch to `system_default` (zero silent dead-end!)
    assert_eq!(
        decide_rescue_banner_with_proxy(
            RescueReason::WidgetBlocked,
            true,
            true,
            "ech_force_direct",
            false,
            false
        ),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: false,
            recommended_mode: Some("system_default"),
            show_native_button: true,
            vpn_yielded: false,
        }
    );

    // Given: user is on `ech_force_direct` WITH an active proxy/VPN and direct path is blocked
    // Then: offers reverse switch to `smart_auto` (proxy priority)
    assert_eq!(
        decide_rescue_banner_with_proxy(
            RescueReason::WidgetBlocked,
            true,
            true,
            "ech_force_direct",
            false,
            true
        ),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: false,
            recommended_mode: Some("smart_auto"),
            show_native_button: true,
            vpn_yielded: false,
        }
    );
    let ffi_reverse = dispatch_sync_command(
        "ug_decide_rescue_banner",
        &json!({
            "reason": "widget_blocked",
            "echSupported": true,
            "echActive": true,
            "echMode": "ech_force_direct",
            "vpnYielded": false,
            "proxyOrVpnActive": true
        }),
    )
    .unwrap();
    assert_eq!(ffi_reverse["emit"], true);
    assert_eq!(ffi_reverse["recommendedMode"], "smart_auto");
    assert_eq!(ffi_reverse["showNativeButton"], true);

    // Given: user is on `smart_auto` through a split-tunnel proxy (`ech_active == false`)
    // Then: actionable "切换内置直连" rescue banner IS emitted
    assert_eq!(
        decide_rescue_banner(RescueReason::WidgetBlocked, true, false, "smart_auto", false),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: true,
            recommended_mode: Some("ech_force_direct"),
            show_native_button: true,
            vpn_yielded: false,
        }
    );

    // Given: OS VPN lockdown blocked physical NIC binding (`vpn_yielded == true`)
    // Then: emits proxy guidance + `smart_auto` switch option
    assert_eq!(
        decide_rescue_banner(RescueReason::WidgetBlocked, true, false, "ech_force_direct", true),
        RescueBannerDecision::Emit {
            reason: RescueReason::WidgetBlocked,
            can_force_direct: false,
            recommended_mode: Some("smart_auto"),
            show_native_button: true,
            vpn_yielded: true,
        }
    );

    // Given: challenge loop detected in direct mode -> offers reverse switch too
    assert_eq!(
        decide_rescue_banner_with_proxy(
            RescueReason::ChallengeLoop,
            true,
            true,
            "ech_force_direct",
            false,
            true
        ),
        RescueBannerDecision::Emit {
            reason: RescueReason::ChallengeLoop,
            can_force_direct: false,
            recommended_mode: Some("smart_auto"),
            show_native_button: true,
            vpn_yielded: false,
        }
    );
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
            recommended_mode: None,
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

#[test]
fn bdd_network_mode_advisor_covers_overseas_egress_split_tls_reset_and_windows_restart() {
    // 1. Overseas native direct -> recommends system_default
    let overseas = dispatch_sync_command(
        "ug_recommend_network_mode",
        &json!({
            "currentMode": "ech_force_direct",
            "hasProxyOrVpn": false,
            "directEch": { "forumOk": true, "challengeOk": true, "egressIpMatch": true, "forumRttMs": 110 },
            "systemRoute": { "forumOk": true, "challengeOk": true, "egressIpMatch": true, "forumLoc": "US", "forumRttMs": 45 }
        }),
    )
    .unwrap();
    assert_eq!(overseas["recommendedMode"], "system_default");
    assert_eq!(overseas["reasonCode"], "overseas_native_direct");

    // 2. Proxy egress IP split while direct ECH is clean & bindable -> recommends ech_force_direct
    let proxy_split = dispatch_sync_command(
        "ug_recommend_network_mode",
        &json!({
            "currentMode": "smart_auto",
            "hasProxyOrVpn": true,
            "tunActive": true,
            "canBindPhys": true,
            "directEch": { "forumOk": true, "challengeOk": true, "egressIpMatch": true },
            "systemRoute": { "forumOk": true, "challengeOk": true, "egressIpMatch": false }
        }),
    )
    .unwrap();
    assert_eq!(proxy_split["recommendedMode"], "ech_force_direct");
    assert_eq!(proxy_split["egressSplitDetected"], true);

    // 3. Proxy egress IP split on unbindable Linux/VPN lockdown -> smart_auto + global proxy rule guidance
    let split_locked = dispatch_sync_command(
        "ug_recommend_network_mode",
        &json!({
            "currentMode": "ech_force_direct",
            "hasProxyOrVpn": true,
            "tunActive": true,
            "canBindPhys": false,
            "directEch": { "forumOk": false, "challengeOk": false },
            "systemRoute": { "forumOk": true, "challengeOk": true, "egressIpMatch": false }
        }),
    )
    .unwrap();
    assert_eq!(split_locked["recommendedMode"], "smart_auto");
    assert_eq!(split_locked["needsProxyGlobalRule"], true);

    // 4. Direct path hits TLS Reset (os error 104) while system proxy is clean -> recommends smart_auto
    let tls_reset = dispatch_sync_command(
        "ug_recommend_network_mode",
        &json!({
            "currentMode": "ech_force_direct",
            "hasProxyOrVpn": true,
            "directEch": { "forumOk": false, "challengeOk": false, "forumTlsReset": true },
            "systemRoute": { "forumOk": true, "challengeOk": true, "egressIpMatch": true }
        }),
    )
    .unwrap();
    assert_eq!(tls_reset["recommendedMode"], "smart_auto");
    assert_eq!(tls_reset["tlsResetDetected"], true);
    assert_eq!(tls_reset["reasonCode"], "direct_tls_reset_use_proxy");

    // 5. Domestic direct with Windows WebView2 launched without gateway (pinned_port == 0) -> flags restartRequired
    let win_restart = dispatch_sync_command(
        "ug_recommend_network_mode",
        &json!({
            "currentMode": "system_default",
            "hasProxyOrVpn": false,
            "isWindows": true,
            "windowsPinnedPort": 0,
            "directEch": { "forumOk": true, "challengeOk": true, "egressIpMatch": true },
            "systemRoute": { "forumOk": false, "challengeOk": false, "forumTlsReset": true }
        }),
    )
    .unwrap();
    assert_eq!(win_restart["recommendedMode"], "ech_force_direct");
    assert_eq!(win_restart["restartRequired"], true);
}

#[test]
fn bdd_fakeip_blocks_surge_and_singbox_ipv6_offline_doh_502_never_rotates_and_bind_errno_64_yields() {
    // 1. M3: Surge/Loon TEST-NET-2 (`198.51.100.2`) and sing-box IPv6 FakeIP (`fdfe:dcba:9876::2`)
    // MUST classify as FAKE_IP across all platforms via canonical `ug_classify_system_dns`.
    assert_eq!(
        dispatch_sync_command(
            "ug_classify_system_dns",
            &json!({ "addresses": ["198.51.100.2"] })
        )
        .unwrap(),
        json!("FAKE_IP")
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_classify_system_dns",
            &json!({ "addresses": ["fdfe:dcba:9876::2"] })
        )
        .unwrap(),
        json!("FAKE_IP")
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_is_fake_or_tun_ipv4",
            &json!({ "ip": "198.51.100.2" })
        )
        .unwrap(),
        json!(true)
    );

    // 2. H2 / M6: Offline DoH+OS DNS 502 MUST NOT trigger external sticky-IP rotation (would burn
    // healthy `/16` CF edges while device is offline), whereas real upstream H2/H1 resets DO.
    assert_eq!(
        dispatch_sync_command(
            "ug_requires_external_sticky_rotate_502",
            &json!({
                "status": 502,
                "rawBody": "DoH unavailable and OS DNS failed for linux.do: Name does not resolve"
            })
        )
        .unwrap(),
        json!(false)
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_requires_external_sticky_rotate_502",
            &json!({
                "status": 502,
                "rawBody": "DoH unavailable under bypass_vpn for linux.do: timeout"
            })
        )
        .unwrap(),
        json!(false)
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_requires_external_sticky_rotate_502",
            &json!({ "status": 502, "rawBody": "h2 send: connection reset by peer (os error 104)" })
        )
        .unwrap(),
        json!(true)
    );
    assert_eq!(
        dispatch_sync_command(
            "ug_requires_external_sticky_rotate_502",
            &json!({ "status": 502, "rawBody": "http1 send: broken pipe" })
        )
        .unwrap(),
        json!(true)
    );

    // 3. M5: Runtime `bindErrno=64` (ENONET) snapshot propagates cleanly through host ECH sync,
    // and when physical bind fails/yields (`canBindPhys=false`), `decide_ech_gateway_route_full`
    // yields bypass_vpn cleanly to SystemTlsBridge.
    let snap = lindo_core::ech_desktop::parse_host_managed_ech_snapshot(&json!({
        "supported": true,
        "active": false,
        "mode": "ech_force_direct",
        "vpnActive": true,
        "vpnYielded": true,
        "lastBindErrno": 64
    }))
    .unwrap();
    assert_eq!(snap.last_bind_errno, 64);
    assert!(snap.vpn_yielded);

    let yielded_route = dispatch_sync_command(
        "ug_decide_ech_gateway_route",
        &json!({
            "mode": "ech_force_direct",
            "vpnNow": true,
            "hasSysProxy": false,
            "sysProxySupportedForBridge": true,
            "upstreamFakeIpDetected": false,
            "hasIpv4Route": true,
            "canBindPhys": false
        }),
    )
    .unwrap();
    assert_eq!(yielded_route["yielded"], true);
    assert_eq!(yielded_route["wantEchDirect"], false);
    assert_eq!(yielded_route["wantTlsBridge"], true);

    // 4. H1: Offline / IPv6-only (`hasIpv4Route=false`) cleanly stops EchDirect instead of churning os error 101
    let offline_route = dispatch_sync_command(
        "ug_decide_ech_gateway_route",
        &json!({
            "mode": "ech_force_direct",
            "vpnNow": false,
            "hasSysProxy": false,
            "sysProxySupportedForBridge": true,
            "upstreamFakeIpDetected": false,
            "hasIpv4Route": false,
            "canBindPhys": false
        }),
    )
    .unwrap();
    assert_eq!(offline_route["wantEchDirect"], false);
    assert_eq!(offline_route["wantTlsBridge"], false);
}

#[test]
fn bdd_direct_ip_classifier_and_telemetry_url_challenge_policy_single_track() {
    // 1. Canonical direct-IP / FakeIP classification via `ug_classify_direct_ip`
    for (ip, expect_fake, expect_poisoned) in [
        ("198.18.0.12", true, true),
        ("198.51.100.2", true, true),
        ("fdfe:dcba:9876::2", true, true),
        ("192.0.2.1", false, true),
        ("203.0.113.9", false, true),
        ("2001:db8::1", false, true),
        ("fd12:3456:789a::1", false, true),
        ("127.0.0.1", false, true),
        ("0.0.0.0", false, true),
        ("104.21.32.10", false, false),
        ("2606:4700:4700::1111", false, false),
    ] {
        let out = dispatch_sync_command("ug_classify_direct_ip", &json!({ "ip": ip })).unwrap();
        assert_eq!(out["isFakeIp"], expect_fake, "isFakeIp mismatch for {ip}");
        assert_eq!(out["isPoisonedDirect"], expect_poisoned, "isPoisonedDirect mismatch for {ip}");
    }

    // 2. Canonical telemetry URL + background challenge decision via `ug_bg_tracker_on_challenge`
    let handle = dispatch_sync_command(
        "ug_bg_tracker_create",
        &json!({ "staleResetWindowMs": 1_800_000, "readWaveWindowMs": 5_000, "writeBypassesHealthyClearance": false }),
    )
    .unwrap();
    let now = 1_798_200_000_000i64;

    // Repeated /message-bus/ & /topics/timings hits NEVER rotate sticky IP and NEVER arm global cooldown
    for i in 0..3 {
        let url = if i % 2 == 0 {
            "https://linux.do/message-bus/abc123/poll"
        } else {
            "https://linux.do/topics/timings"
        };
        let d = dispatch_sync_command(
            "ug_bg_tracker_on_challenge",
            &json!({
                "handle": handle,
                "isWrite": true,
                "hasHealthyClearance": true,
                "nowMs": now + i * 1_000,
                "url": url
            }),
        )
        .unwrap();
        assert_eq!(d["isTelemetryPoll"], true);
        assert_eq!(d["rotateEchStickyIp"], false);
        assert_eq!(d["cooldownMs"], 0);
        assert_eq!(d["invalidateClearance"], false);
    }

    // Query string containing `/message-bus/` MUST NOT misclassify a real search/read as telemetry
    let search_q = dispatch_sync_command(
        "ug_bg_tracker_on_challenge",
        &json!({
            "handle": handle,
            "isWrite": false,
            "hasHealthyClearance": true,
            "nowMs": now + 10_000,
            "url": "https://linux.do/search.json?q=/message-bus/"
        }),
    )
    .unwrap();
    assert_eq!(search_q["isTelemetryPoll"], false);
    assert_eq!(search_q["cooldownMs"], 30_000);

    // Real background write streak 1 -> 10s cooldown; streak 2 -> escalates & authorizes sticky rotate
    let w1 = dispatch_sync_command(
        "ug_bg_tracker_on_challenge",
        &json!({
            "handle": handle,
            "isWrite": true,
            "hasHealthyClearance": true,
            "nowMs": now + 12_000,
            "url": "https://linux.do/posts.json"
        }),
    )
    .unwrap();
    assert_eq!(w1["isTelemetryPoll"], false);
    assert_eq!(w1["cooldownMs"], 10_000);
    assert_eq!(w1["rotateEchStickyIp"], false);

    let w2 = dispatch_sync_command(
        "ug_bg_tracker_on_challenge",
        &json!({
            "handle": handle,
            "isWrite": true,
            "hasHealthyClearance": true,
            "nowMs": now + 15_000,
            "url": "https://linux.do/posts.json"
        }),
    )
    .unwrap();
    assert_eq!(w2["isTelemetryPoll"], false);
    assert_eq!(w2["cooldownMs"], 30_000);
    assert_eq!(w2["rotateEchStickyIp"], true);
}

#[test]
fn bdd_ld186_in_place_network_switch_excludes_background_daily_quota_and_auth_while_guiding_bidirectional_recovery() {
    // 1. Background poll MUST NEVER surface an in-place switcher
    let bg = dispatch_sync_command(
        "ug_decide_in_place_network_switch",
        &json!({
            "isBackground": true,
            "isOffline": false,
            "httpStatus": 502,
            "retryAfterSecs": 0,
            "isCfChallenge": false,
            "errorText": "连接失败",
            "echSupported": true,
            "echMode": "ech_force_direct",
            "proxyOrVpnActive": true,
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(bg["show"], false);
    assert_eq!(bg["suppressReason"], "background");

    // 2. Daily/long community quota 429 (retryAfter > 120s, e.g. LD-206 60998s) MUST NEVER show switcher
    let daily_quota = dispatch_sync_command(
        "ug_decide_in_place_network_switch",
        &json!({
            "isBackground": false,
            "isOffline": false,
            "httpStatus": 429,
            "retryAfterSecs": 60998,
            "isCfChallenge": false,
            "errorText": "请 16 小时后再试",
            "echSupported": true,
            "echMode": "ech_force_direct",
            "proxyOrVpnActive": false,
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(daily_quota["show"], false);
    assert_eq!(daily_quota["suppressReason"], "daily_quota_limit");

    // 3. Auth / permission / 404 error MUST NEVER show switcher
    let auth_err = dispatch_sync_command(
        "ug_decide_in_place_network_switch",
        &json!({
            "isBackground": false,
            "isOffline": false,
            "httpStatus": 403,
            "retryAfterSecs": 0,
            "isCfChallenge": false,
            "errorText": "信任等级不足",
            "echSupported": true,
            "echMode": "ech_force_direct",
            "proxyOrVpnActive": false,
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(auth_err["show"], false);
    assert_eq!(auth_err["suppressReason"], "auth_or_business_error");

    // 4. Foreground transport failure on `ech_force_direct` with active VPN -> recommends `smart_auto`, zero jargon
    let vpn_conflict = dispatch_sync_command(
        "ug_decide_in_place_network_switch",
        &json!({
            "isBackground": false,
            "isOffline": false,
            "httpStatus": 0,
            "retryAfterSecs": 0,
            "isCfChallenge": false,
            "errorText": "站点连接超时，请重试",
            "echSupported": true,
            "echMode": "ech_force_direct",
            "proxyOrVpnActive": true,
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(vpn_conflict["show"], true);
    assert_eq!(vpn_conflict["reason"], "vpn_conflict");
    assert_eq!(vpn_conflict["recommendedMode"], "smart_auto");
    assert_eq!(vpn_conflict["primaryActionLabel"], "切至代理优先并重试");
    for forbidden in ["429", "Cookie", "Token", "ECH"] {
        assert!(!vpn_conflict["title"].as_str().unwrap().contains(forbidden));
        assert!(!vpn_conflict["subtitle"].as_str().unwrap().contains(forbidden));
    }

    // 5. Short burst 429 (retryAfter <= 120s) on `smart_auto` -> recommends `ech_force_direct`, zero jargon
    let burst_429 = dispatch_sync_command(
        "ug_decide_in_place_network_switch",
        &json!({
            "isBackground": false,
            "isOffline": false,
            "httpStatus": 429,
            "retryAfterSecs": 15,
            "isCfChallenge": false,
            "errorText": "请求较频繁，请稍后再试",
            "echSupported": true,
            "echMode": "smart_auto",
            "proxyOrVpnActive": true,
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(burst_429["show"], true);
    assert_eq!(burst_429["reason"], "burst_rate_limit");
    assert_eq!(burst_429["recommendedMode"], "ech_force_direct");
    assert_eq!(burst_429["primaryActionLabel"], "切至内置直连并重试");
    assert!(!burst_429["title"].as_str().unwrap().contains("429"));
    assert!(!burst_429["subtitle"].as_str().unwrap().contains("429"));

    // 6. Offline foreground state -> shows offline copy + reverse mode switch
    let offline = dispatch_sync_command(
        "ug_decide_in_place_network_switch",
        &json!({
            "isBackground": false,
            "isOffline": true,
            "httpStatus": 0,
            "retryAfterSecs": 0,
            "isCfChallenge": false,
            "errorText": "",
            "echSupported": true,
            "echMode": "ech_force_direct",
            "proxyOrVpnActive": false,
            "vpnYielded": false
        }),
    )
    .unwrap();
    assert_eq!(offline["show"], true);
    assert_eq!(offline["reason"], "offline");
    assert_eq!(offline["recommendedMode"], "system_default");
}
