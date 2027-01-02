// @contract
// Owned state:    none (stateless sync command dispatcher over Registry & stores)
// Inputs/Events:  dispatch_sync_command
// Forbidden:      blocking network I/O on sync JNI/N-API thread
// Log tag:        [net.command_dispatch]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

use crate::unified_net_guard::*;
use super::*;
use crate::stores::*;
use serde_json::{json, Value};

pub fn dispatch_sync_command(cmd: &str, args: &Value) -> Option<Value> {
    let reg = registry();
    let val = match cmd {
        // --- Pure Classifiers & Light-DDD Domain State Machines ---
        "ug_evaluate_announcement" => crate::announcement::evaluate_announcement_command(args),
        "ug_looks_like_cf_challenge" => {
            json!(looks_like_cloudflare_challenge(arg_str(args, "rawBody").unwrap_or("")))
        }
        "ug_looks_like_cf_challenge_response" => json!(
            crate::domains::verify_routing::is_status_aware_cf_challenge(
                arg_i32(args, "status", 0),
                arg_str(args, "rawBody").unwrap_or(""),
                arg_str(args, "cfMitigated").unwrap_or("")
            )
        ),
        "ug_vpn_bypass_resolve_route_state" => json!(
            crate::domains::verify_routing::resolve_vpn_bypass_route_state(
                arg_bool(args, "vpnActive", false),
                arg_bool(args, "vpnLockdownYielded", false),
                arg_bool(args, "modeIsForceDirect", false),
                arg_bool(args, "echActive", false),
                arg_bool(args, "echSupported", true),
            )
        ),
        "ug_classify_runtime_bind_errno" => json!(
            crate::net::ech_routing::classify_runtime_bind_errno(
                arg_i32(args, "errno", 0),
                arg_i64(args, "consecutiveTransientHits", 0).max(0) as u32,
            )
            .as_str()
        ),
        "ug_evaluate_active_ech_direct_keepalive" => {
            let mode = arg_str(args, "mode")
                .or_else(|| arg_str(args, "echMode"))
                .unwrap_or("ech_force_direct");
            let vpn_now = arg_bool(args, "vpnNow", arg_bool(args, "tunActive", false));
            let has_ipv4_route = arg_bool(args, "hasIpv4Route", true);
            let ech_direct_already_active = arg_bool(
                args,
                "echDirectAlreadyActive",
                arg_bool(args, "echDirectActive", false),
            );
            let phys_handle = args
                .get("physHandle")
                .or_else(|| args.get("physNetId"))
                .or_else(|| args.get("physIfIndex"))
                .and_then(|v| {
                    v.as_u64().or_else(|| {
                        v.as_i64().map(|n| {
                            if n == 0 || n == -1 {
                                0u64
                            } else {
                                n as u64
                            }
                        })
                    })
                })
                .unwrap_or(0);
            let can_bind_phys = arg_bool(args, "canBindPhys", false);
            let bind_errno = arg_i32(args, "bindErrno", arg_i32(args, "errno", 0));
            let now_ms = args.get("nowMs").and_then(|v| v.as_i64());
            let scope = reg.scope(args);
            let decision = scope.ech_keepalive.lock().unwrap().evaluate_at(
                mode,
                vpn_now,
                has_ipv4_route,
                ech_direct_already_active,
                phys_handle,
                can_bind_phys,
                bind_errno,
                now_ms,
            );
            decision.to_json()
        }
        "ug_reset_active_ech_direct_keepalive" => {
            reg.scope(args).ech_keepalive.lock().unwrap().reset();
            json!(true)
        }
        "ug_decide_rescue_banner" => {
            let reason = if arg_str(args, "reason") == Some("challenge_loop") {
                crate::domains::verify_routing::RescueReason::ChallengeLoop
            } else {
                crate::domains::verify_routing::RescueReason::WidgetBlocked
            };
            let ech_active = arg_bool(args, "echActive", false);
            let vpn_yielded = arg_bool(args, "vpnYielded", false);
            let proxy_or_vpn = arg_bool(args, "proxyOrVpnActive", !ech_active || vpn_yielded);
            match crate::domains::verify_routing::decide_rescue_banner_with_proxy(
                reason,
                arg_bool(args, "echSupported", true),
                ech_active,
                arg_str(args, "echMode").unwrap_or("smart_auto"),
                vpn_yielded,
                proxy_or_vpn,
            ) {
                crate::domains::verify_routing::RescueBannerDecision::SuppressEmptyBanner => {
                    json!({ "emit": false, "suppressed": true })
                }
                crate::domains::verify_routing::RescueBannerDecision::Emit {
                    can_force_direct,
                    recommended_mode,
                    show_native_button,
                    vpn_yielded,
                    ..
                } => json!({
                    "emit": true,
                    "suppressed": false,
                    "canForceDirect": can_force_direct,
                    "recommendedMode": recommended_mode,
                    "showNativeButton": show_native_button,
                    "vpnYielded": vpn_yielded,
                }),
            }
        }
        "ug_decide_in_place_network_switch" => {
            let now_ms = now_arg(args);
            let scope = reg.scope(args);
            let loop_or_ineffective = arg_bool(args, "hasIneffectiveClearanceOrLoop", false)
                || scope
                    .verify_coord
                    .lock()
                    .unwrap()
                    .has_unresolved_ineffective_clearance(now_ms)
                || scope.loop_detector.lock().unwrap().is_loop_detected(now_ms);
            let decision =
                crate::domains::verify_routing::decide_in_place_network_switch_with_loop_state(
                    arg_bool(args, "isBackground", false),
                    arg_bool(args, "isOffline", false),
                    arg_i32(args, "httpStatus", 0),
                    arg_i64(args, "retryAfterSecs", 0),
                    arg_bool(args, "isCfChallenge", false),
                    arg_str(args, "errorText").unwrap_or(""),
                    arg_bool(args, "echSupported", true),
                    arg_str(args, "echMode").unwrap_or("ech_force_direct"),
                    arg_bool(args, "proxyOrVpnActive", false),
                    arg_bool(args, "vpnYielded", false),
                    loop_or_ineffective,
                );
            serde_json::to_value(decision).unwrap_or(Value::Null)
        }
        "ug_classify_session_expiry_attribution" => {
            let attr = crate::domains::session_auth::SessionAuthStateMachine::classify_session_expiry_attribution(
                arg_str(args, "echMode").unwrap_or("ech_force_direct"),
                arg_bool(args, "proxyOrVpnActive", false),
                arg_bool(args, "vpnYielded", false),
                arg_i64(args, "recent429Count", 0).max(0) as u32,
                arg_i64(args, "recentConnectFailures", 0).max(0) as u32,
                arg_i64(args, "recentPopHops", 0).max(0) as u32,
            );
            serde_json::to_value(attr).unwrap_or(Value::Null)
        }
        "ug_session_auth_note_login" => {
            let scope = reg.scope(args);
            scope.session_auth.lock().unwrap().note_login_committed(now_arg(args));
            json!(true)
        }
        "ug_session_auth_note_authenticated" => {
            let scope = reg.scope(args);
            scope.session_auth.lock().unwrap().note_authenticated_evidence();
            json!(true)
        }
        "ug_session_auth_clear_login_settle" => {
            let scope = reg.scope(args);
            scope.session_auth.lock().unwrap().clear_login_settle();
            json!(true)
        }
        "ug_session_auth_evaluate_expiry" => {
            let scope = reg.scope(args);
            let decision = scope.session_auth.lock().unwrap().evaluate_server_expiry_evidence(
                arg_bool(args, "hasCurrentUser", true),
                arg_bool(args, "accountChangePending", false),
                arg_bool(args, "tokenVerifiedSeeded", true),
                arg_i32(args, "httpStatus", 200).clamp(0, u16::MAX as i32) as u16,
                arg_bool(args, "isCfChallenge", false),
                arg_bool(args, "confirmedGuestPayload", false),
                now_arg(args),
            );
            json!({
                "confirmExpired": decision == crate::domains::session_auth::ServerSessionExpiryDecision::ConfirmServerExpired
            })
        }
        "ug_is_bridge_cf_challenge" => json!(is_bridge_cloudflare_challenge(
            arg_i32(args, "status", 0),
            arg_str(args, "body").unwrap_or(""),
            arg_str(args, "cfMitigated").unwrap_or("")
        )),
        "ug_is_local_gateway_502" => json!(is_local_gateway_transport_failure_502(
            arg_i32(args, "status", 0),
            arg_str(args, "rawBody").unwrap_or("")
        )),
        "ug_requires_external_sticky_rotate_502" => {
            json!(requires_external_sticky_rotate_for_local_502(
                arg_i32(args, "status", 0),
                arg_str(args, "rawBody").unwrap_or("")
            ))
        }
        "ug_is_passive_background_poll_url" => json!(is_passive_background_poll_url(
            arg_str(args, "method").unwrap_or("GET"),
            arg_str(args, "url").unwrap_or("")
        )),
        "ug_is_interactive_search_target" => json!(is_interactive_search_target(
            arg_str(args, "method").unwrap_or("GET"),
            arg_str(args, "url").unwrap_or("")
        )),
        "ug_is_transient_transport_failure" => json!(is_transient_transport_failure(
            arg_i32(args, "status", 0),
            arg_str(args, "body").unwrap_or("")
        )),
        "ug_is_valid_linux_do_doc_url" => json!(is_valid_linux_do_document_url(
            arg_str(args, "url").unwrap_or("")
        )),
        "ug_is_critical_challenge_widget_failure" => {
            let error_code = args
                .get("errorCode")
                .and_then(Value::as_i64)
                .map(|v| v.clamp(i32::MIN as i64, i32::MAX as i64) as i32);
            let is_chromium_net_err = arg_bool(args, "isChromiumNetError", false);
            json!(is_critical_challenge_widget_subresource_failure_for_platform(
                arg_str(args, "host").unwrap_or(""),
                arg_str(args, "description").unwrap_or(""),
                arg_str(args, "path").unwrap_or(""),
                error_code,
                is_chromium_net_err
            ))
        }
        "ug_is_challenge_frame_looping_console" => {
            json!(is_challenge_frame_page_looping_console_message(
                arg_str(args, "message").unwrap_or("")
            ))
        }
        "ug_is_verification_challenge_looping" => json!(is_verification_challenge_looping(
            arg_i32(args, "challengeResponses", 0),
            arg_i64(args, "elapsedSinceFirstChallengeMs", 0)
        )),
        "ug_can_offer_force_direct_recovery" => json!(can_offer_force_direct_recovery(
            arg_str(args, "currentMode").unwrap_or(""),
            arg_bool(args, "echSupported", false),
            arg_bool(args, "echActive", false),
            arg_bool(args, "vpnLockdownYielded", false),
            arg_bool(args, "hasIpv4Route", true),
            arg_str(args, "lastError").unwrap_or("")
        )),
        "ug_can_offer_smart_auto_recovery" => json!(can_offer_smart_auto_recovery(
            arg_str(args, "currentMode").unwrap_or(""),
            arg_bool(args, "echSupported", false),
            arg_bool(args, "echActive", false),
            arg_bool(args, "vpnOrProxyActive", false),
            arg_bool(args, "hasIpv4Route", true),
            arg_str(args, "lastError").unwrap_or("")
        )),
        "ug_decide_login_challenge_pivot" => serde_json::to_value(
            crate::domains::verify_routing::decide_login_challenge_pivot(
                arg_str(args, "currentUrl").unwrap_or(""),
                arg_str(args, "requestUrl").unwrap_or(""),
                arg_bool(args, "isMainFrame", true),
                arg_i32(args, "statusCode", 0).clamp(0, 999) as u16,
                arg_bool(args, "isCfChallenge", false),
                arg_bool(args, "alreadyPivotedToChallenge", false),
            ),
        )
        .unwrap_or(Value::Null),
        "ug_is_linux_do_ecosystem_or_challenge_host" => json!(
            crate::domains::verify_routing::is_linux_do_ecosystem_or_challenge_host(
                arg_str(args, "rawHost").unwrap_or(""),
            )
        ),
        "ug_is_linux_do_ecosystem_or_challenge_url" => json!(
            crate::domains::verify_routing::is_linux_do_ecosystem_or_challenge_url(
                arg_str(args, "rawUrl").unwrap_or(""),
            )
        ),
        "ug_should_enable_modal_linux_do_challenge_protection" => json!(
            crate::domains::verify_routing::should_enable_modal_linux_do_challenge_protection(
                arg_bool(args, "isLoginOrVerify", false),
                arg_str(args, "initialUrl").unwrap_or(""),
                arg_str(args, "currentUrl").unwrap_or(""),
            )
        ),
        "ug_resolve_modal_post_challenge_return_url" => json!(
            crate::domains::verify_routing::resolve_modal_post_challenge_return_url(
                arg_bool(args, "isLogin", false),
                arg_str(args, "startUrl").unwrap_or(""),
                arg_str(args, "prePivotUrl").unwrap_or(""),
            )
        ),
        "ug_should_navigate_back_inside_modal" => json!(
            crate::domains::verify_routing::should_navigate_back_inside_modal(
                arg_bool(args, "isLogin", false),
                arg_bool(args, "canGoBack", false),
                arg_str(args, "currentUrl").unwrap_or(""),
            )
        ),

        // --- Retry-After & Challenge 429 Helpers ---
        "ug_server_retry_after_ms" => json!(server_retry_after_ms(
            arg_str(args, "retryAfterHeader"),
            arg_str(args, "rateLimitResetHeader"),
            arg_str(args, "bodyText"),
            now_arg(args)
        )),
        "ug_parse_retry_after_ms" => json!(parse_retry_after_millis(
            arg_str(args, "retryAfterHeader"),
            arg_str(args, "rateLimitResetHeader"),
            arg_str(args, "bodyText"),
            now_arg(args)
        )),
        "ug_effective_retry_after" => json!(effective_retry_after(
            arg_i32(args, "status", 0),
            arg_str(args, "retryAfter").unwrap_or(""),
            arg_str(args, "rateLimitReset").unwrap_or(""),
            now_arg(args)
        )),
        "ug_challenge_read_key" => json!(challenge_read_key(
            arg_i64(args, "generation", 0),
            arg_str(args, "method").unwrap_or("GET"),
            arg_str(args, "url").unwrap_or("")
        )),
        "ug_is_no_retry_after_challenge_429" => json!(is_no_retry_after_challenge_429(
            arg_i32(args, "status", 0),
            arg_str(args, "rawBody"),
            arg_str(args, "retryAfterHeader"),
            arg_str(args, "rateLimitResetHeader"),
            now_arg(args)
        )),
        "ug_effective_global_challenge_429_cooldown_ms" => {
            json!(effective_global_challenge_429_cooldown_ms(
                arg_i64(args, "classifierRemainingMs", 0),
                arg_i32(args, "sessionHits", 0),
                arg_bool(args, "missingClearanceColdChallenge", false)
            ))
        }

        // --- Routing, DNS, Proxy, History, Recycle, Cookies, Bridge Contract ---
        "ug_normalize_net_sig" => json!(normalize_effective_network_signature(
            arg_str(args, "rawSig").unwrap_or("")
        )),
        "ug_extract_physical_transports" => json!(extract_physical_transport_set(
            arg_str(args, "rawSig").unwrap_or("")
        )),
        "ug_is_fake_or_tun_ipv4" => json!(is_fake_or_tun_ipv4(arg_str(args, "ip").unwrap_or(""))),
        "ug_classify_direct_ip" => classify_direct_ip_json(arg_str(args, "ip").unwrap_or("")),
        "ug_classify_system_dns" => {
            let addrs = arg_str_vec(args, "addresses");
            json!(classify_system_dns_addresses(&addrs))
        }
        "ug_ech_parse_mode" => json!(parse_ech_routing_mode(
            arg_str(args, "rawMode")
                .or_else(|| arg_str(args, "mode"))
                .unwrap_or("")
        )),
        "ug_ech_migrate_v126" => crate::net::ech_routing::migrate_ech_routing_mode_v126(
            arg_str(args, "storedV4Pref").or_else(|| arg_str(args, "storedPref")),
        ),
        "ug_ech_migrate_v71" => migrate_ech_routing_mode_v71(
            arg_str(args, "storedV4Pref").or_else(|| arg_str(args, "storedPref")),
        ),
        "ug_parse_chromium_major_version" => json!(parse_chromium_major_version(
            arg_str(args, "versionName")
                .or_else(|| arg_str(args, "userAgent"))
                .or_else(|| arg_str(args, "raw"))
                .unwrap_or("")
        )),
        "ug_decide_ech_gateway_route" => decide_ech_gateway_route_full(
            arg_str(args, "mode").unwrap_or("smart_auto"),
            arg_bool(args, "vpnNow", false),
            arg_bool(args, "hasSysProxy", false),
            arg_bool(args, "sysProxySupportedForBridge", true),
            arg_bool(args, "upstreamFakeIpDetected", false),
            arg_bool(args, "hasIpv4Route", true),
            arg_bool(args, "canBindPhys", false),
        ),
        "ug_recommend_network_mode" => recommend_network_mode(args),
        "ug_describe_verify_loop_egress_issue" => json!(
            crate::domains::verify_routing::describe_verify_loop_egress_issue(
                arg_bool(args, "dualStackSplit", false),
                arg_bool(args, "crossRouteSplit", false),
            )
        ),
        "ug_post_login_settle_evaluate" => {
            let page_finished = args.get("pageFinishedElapsedMs").and_then(Value::as_i64);
            evaluate_post_login_settle(
                arg_i64(args, "parkedElapsedMs", 0),
                page_finished,
                arg_bool(args, "rtRotatedWhileParked", false),
                arg_bool(args, "sessionStillMatches", true),
            )
        }
        "ug_evaluate_cold_start_session_rescue" => {
            serde_json::to_value(
                crate::domains::session_auth::SessionAuthStateMachine::evaluate_cold_start_session_rescue(
                    arg_bool(args, "authRequired", false),
                    arg_bool(args, "signingIn", false),
                    arg_bool(args, "generationMatches", true),
                    arg_str(args, "initialToken").unwrap_or(""),
                    arg_str(args, "lastPersistedRuntimeToken").unwrap_or(""),
                    arg_str(args, "activeOwner").unwrap_or(""),
                    arg_str(args, "lastUsername").unwrap_or(""),
                    arg_bool(args, "hasFallbackCandidate", false),
                ),
            )
            .unwrap_or(Value::Null)
        }
        "ug_client_hints_from_ua" => client_hints_from_ua(
            arg_str(args, "userAgent"),
            arg_str(args, "productBrandOverride"),
        ),
        "ug_forum_proxy_applies" => {
            let bypass = arg_str_vec(args, "bypassEntries");
            json!(forum_proxy_applies(
                arg_str(args, "host").unwrap_or(""),
                arg_bool(args, "http", false),
                arg_bool(args, "socks", false),
                arg_bool(args, "pac", false),
                &bypass
            ))
        }
        "ug_recycle_build_route_sig" => json!(build_api_webview_route_signature(
            arg_bool(args, "echActive", false),
            arg_i32(args, "echListenPort", 0),
            arg_i32(args, "echBridgePort", 0),
            arg_str(args, "networkSignature").unwrap_or("")
        )),
        "ug_recycle_should_arm_long_resume" => json!(should_arm_long_resume_recycle(
            arg_i64(args, "pausedAtMs", 0),
            arg_i64(args, "pausedMs", 0),
            arg_i64(args, "lastRebuildAtMs", 0),
            now_arg(args)
        )),
        "ug_recycle_should_skip_redundant" => json!(should_skip_redundant_network_recycle(
            arg_str(args, "reason").unwrap_or(""),
            arg_bool(args, "hasReadyHealthyWebView", false),
            arg_str(args, "currentRouteSignature").unwrap_or(""),
            arg_str(args, "lastBuiltRouteSignature").unwrap_or(""),
            arg_i64(args, "lastRebuildAtMs", 0),
            now_arg(args)
        )),
        "ug_account_cookie_snapshot" => {
            json!(account_cookie_snapshot(arg_str(args, "raw").unwrap_or("")))
        }
        "ug_user_agent_changed" => json!(user_agent_changed(
            arg_str(args, "previous"),
            arg_str(args, "current").unwrap_or("")
        )),
        "ug_session_cookies_for_restore" => json!(session_cookies_for_restore(
            arg_str(args, "browserCookies").unwrap_or(""),
            arg_str(args, "savedCookies").unwrap_or("")
        )),
        "ug_is_session_cookie_allowed_migration" => {
            json!(is_session_cookie_allowed_for_profile_migration(
                arg_str(args, "cookieName").unwrap_or("")
            ))
        }
        "ug_is_logout_exempt_recovery" => json!(is_logout_exempt_from_session_recovery(
            arg_str(args, "method").unwrap_or(""),
            arg_str(args, "url").unwrap_or("")
        )),
        "ug_should_near_expiry_silent_refresh" => json!(should_trigger_near_expiry_silent_refresh(
            args.get("ageSecs").and_then(Value::as_i64),
            arg_i32(args, "activeFgRequests", 0),
            arg_bool(args, "isVerifying", false)
        )),
        "ug_bridge_compute_timeouts" => compute_bridge_timeouts(
            arg_bool(args, "isRead", true),
            arg_bool(args, "isBackground", false),
        ),
        "ug_bridge_sanitize_headers" => {
            let empty = serde_json::Map::new();
            let raw_map = args
                .get("headers")
                .and_then(Value::as_object)
                .unwrap_or(&empty);
            Value::Object(sanitize_js_headers(
                raw_map,
                arg_bool(args, "hasSessionCookie", false),
                arg_bool(args, "stripDiscoursePresent", false),
            ))
        }
        "ug_bridge_apply_presence_headers" => {
            let mut map = args
                .get("headers")
                .and_then(Value::as_object)
                .cloned()
                .unwrap_or_default();
            apply_presence_headers(
                &mut map,
                arg_bool(args, "authenticated", false),
                arg_bool(args, "background", false),
                arg_bool(args, "foreground", false),
                arg_i64(args, "lastActivityMs", 0),
                now_arg(args),
            );
            Value::Object(map)
        }

        // --- Manual Force Refresh Cookie Purge Helpers ---
        "ug_strip_rejected_stale_clearance" => json!(strip_rejected_stale_clearance(
            arg_str(args, "rawCookies").unwrap_or(""),
            &arg_str_vec(args, "purgedStaleClearances")
        )),
        "ug_build_expired_set_cookie_spec" => json!(build_expired_set_cookie_spec(
            arg_str(args, "cookieName").unwrap_or("cf_clearance"),
            arg_str(args, "rawAttrs").unwrap_or("")
        )),

        // --- CfClearanceAuthority ---
        "ug_cf_snapshot" => {
            let scope = reg.scope(args);
            let guard = scope.cf_auth.lock().unwrap();
            let auth = CfClearanceFfiRef(&guard);
            let now = now_arg(args);
            json!({
                "incumbent": auth.incumbent(),
                "challenged": auth.challenged_last(),
                "challengedValues": auth.challenged_values(),
                "hardChallengedValues": auth.hard_challenged_values(),
                "updatedAtEpochMs": auth.updated_at_epoch_ms(),
                "totalRotations": auth.total_rotations(),
                "hasHealthyIncumbent": auth.has_healthy_incumbent(),
                "ageSecs": auth.age_secs(now),
                "freshVerifyRotatedAgeSecs": auth.fresh_verify_rotated_age_secs(now)
            })
        }
        "ug_cf_is_challenged" => {
            let scope = reg.scope(args);
            let guard = scope.cf_auth.lock().unwrap();
            json!(CfClearanceFfiRef(&guard).is_challenged(arg_str(args, "value").unwrap_or("")))
        }
        "ug_cf_is_hard_challenged" => {
            let scope = reg.scope(args);
            let guard = scope.cf_auth.lock().unwrap();
            json!(CfClearanceFfiRef(&guard).is_hard_challenged(arg_str(args, "value").unwrap_or("")))
        }
        "ug_cf_confirm_healthy" => {
            let scope = reg.scope(args);
            let mut guard = scope.cf_auth.lock().unwrap();
            CfClearanceFfiMut(&mut guard)
                .confirm_healthy(arg_str(args, "value").unwrap_or(""), now_arg(args));
            json!(true)
        }
        "ug_cf_note_verify_rotated" => {
            let scope = reg.scope(args);
            let mut guard = scope.cf_auth.lock().unwrap();
            let issue_ts = arg_i64(args, "issueUpdatedAtMs", 0);
            CfClearanceFfiMut(&mut guard).note_verify_rotated(
                arg_str(args, "value").unwrap_or(""),
                now_arg(args),
                (issue_ts > 0).then_some(issue_ts),
            );
            json!(true)
        }
        "ug_cf_is_freshly_rotated_within" => {
            let scope = reg.scope(args);
            let guard = scope.cf_auth.lock().unwrap();
            json!(CfClearanceFfiRef(&guard).is_freshly_rotated_within(
                arg_str(args, "value").unwrap_or(""),
                arg_i64(args, "maxAgeMs", 30_000),
                now_arg(args)
            ))
        }
        "ug_cf_note_challenged" => {
            let scope = reg.scope(args);
            let mut guard = scope.cf_auth.lock().unwrap();
            let extra = arg_str_vec(args, "cookieValues");
            CfClearanceFfiMut(&mut guard).note_challenged(
                arg_str(args, "carriedValue"),
                &extra,
                arg_bool(args, "soft429", false),
            );
            json!(true)
        }
        "ug_cf_rehabilitate_soft_429" => {
            let scope = reg.scope(args);
            let mut guard = scope.cf_auth.lock().unwrap();
            json!(CfClearanceFfiMut(&mut guard).rehabilitate_soft_429_if_confirmed(
                arg_str(args, "healthyValue"),
                now_arg(args)
            ))
        }
        "ug_cf_evaluate_verify_outcome" => {
            json!(UnifiedCfClearanceAuthority::evaluate_verify_outcome(
                arg_str(args, "freshClearance"),
                arg_str(args, "previousClearance"),
                arg_bool(args, "previousWasChallenged", false)
            ))
        }
        "ug_cf_select_rotated_candidate" => {
            let scope = reg.scope(args);
            let guard = scope.cf_auth.lock().unwrap();
            json!(CfClearanceFfiRef(&guard).select_rotated_verify_candidate(
                &arg_str_vec(args, "observedClearances"),
                &arg_str_vec(args, "initialClearances"),
                &arg_str_vec(args, "purgedStaleClearances"),
                &arg_str_vec(args, "probedFailedClearances")
            ))
        }
        "ug_cf_select_winner" => {
            let scope = reg.scope(args);
            let mut guard = scope.cf_auth.lock().unwrap();
            let mut auth = CfClearanceFfiMut(&mut guard);
            let winner = auth.select_winner(
                &arg_str_vec(args, "observedValues"),
                arg_bool(args, "verified", false),
                now_arg(args),
            );
            let r = auth.as_ref();
            json!({
                "winner": winner,
                "incumbent": r.incumbent(),
                "totalRotations": r.total_rotations(),
                "updatedAtEpochMs": r.updated_at_epoch_ms()
            })
        }
        "ug_cf_clear_incumbent" => {
            reg.scope(args).cf_auth.lock().unwrap().clear_incumbent();
            json!(true)
        }
        "ug_cf_reset" => {
            reg.scope(args).cf_auth.lock().unwrap().reset();
            json!(true)
        }
        "ug_cf_inspect_values" => {
            let scope = reg.scope(args);
            let guard = scope.cf_auth.lock().unwrap();
            let auth = CfClearanceFfiRef(&guard);
            let values = arg_str_vec(args, "values");
            let first_challenged = values
                .iter()
                .map(|s| s.trim())
                .find(|s| !s.is_empty() && auth.is_challenged(s))
                .unwrap_or("");
            let has_healthy = values
                .iter()
                .map(|s| s.trim())
                .any(|s| !s.is_empty() && !auth.is_challenged(s));
            let all_challenged = !values.is_empty() && !has_healthy;
            json!({
                "firstChallenged": first_challenged,
                "hasHealthy": has_healthy,
                "allChallenged": all_challenged
            })
        }

        // --- VerifyCoordinator State Core (handle=0 => scoped singleton) ---
        "ug_verify_create" => {
            let id = reg.alloc_id();
            insert_bounded(
                &mut reg.verify_coords.lock().unwrap(),
                id,
                VerifyCoordinatorState::default(),
            );
            json!(id)
        }
        "ug_verify_join_or_start" => {
            let lvl = arg_i32(args, "requestedLevel", 2);
            let now = now_arg(args);
            let replay = arg_bool(args, "isPostPassReplay", false);
            if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|v| v.join_or_start(lvl, now, replay))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .join_or_start(lvl, now, replay)
            }
        }
        "ug_verify_upgrade_active" => {
            let lvl = args.get("upgradeTo").and_then(Value::as_i64).map(|x| x as i32);
            if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|v| v.upgrade_active(lvl))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .upgrade_active(lvl)
            }
        }
        "ug_verify_finish_flight" => {
            let round = arg_i64(args, "round", 0);
            let passed = arg_bool(args, "passed", false);
            let final_lvl = arg_i32(args, "finalLevel", 0);
            let now = now_arg(args);
            let abandoned = arg_bool(args, "abandoned", false);
            if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|v| v.finish_flight(round, passed, final_lvl, now, abandoned))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .finish_flight(round, passed, final_lvl, now, abandoned)
            }
        }
        "ug_verify_record_round_failure" => {
            let round = args.get("round").and_then(Value::as_i64);
            let now = now_arg(args);
            let remain = if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|v| v.record_round_failure(round, now))
                    .unwrap_or(0)
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .record_round_failure(round, now)
            };
            json!(remain)
        }
        "ug_verify_record_ineffective" => {
            let round = arg_i64(args, "round", 0);
            let now = now_arg(args);
            let remain = if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|v| v.record_ineffective_clearance(round, now))
                    .unwrap_or(0)
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .record_ineffective_clearance(round, now)
            };
            json!(remain)
        }
        "ug_verify_clear_cooldown_manual" => {
            if let Some(h) = arg_handle(args) {
                if let Some(v) = reg.verify_coords.lock().unwrap().get_mut(&h) {
                    v.clear_cooldown_for_manual_verify();
                }
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .clear_cooldown_for_manual_verify();
            }
            json!(true)
        }
        "ug_verify_record_manual_completed" => {
            let now = now_arg(args);
            let r = if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|v| v.record_manual_verify_completed(now))
                    .unwrap_or(0)
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .record_manual_verify_completed(now)
            };
            json!(r)
        }
        "ug_verify_has_unresolved_ineffective" => {
            let now = now_arg(args);
            let out = if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|v| v.has_unresolved_ineffective_clearance(now))
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .has_unresolved_ineffective_clearance(now)
            };
            json!(out)
        }
        "ug_verify_is_in_cooldown" => {
            let now = now_arg(args);
            let out = if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|v| v.is_in_cooldown(now))
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .is_in_cooldown(now)
            };
            json!(out)
        }
        "ug_verify_recent_pass_round_for_reply" => {
            let now = now_arg(args);
            let out = if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get(&h)
                    .and_then(|v| v.recent_pass_round_for_reply(now))
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .recent_pass_round_for_reply(now)
            };
            json!(out)
        }
        "ug_verify_reset_healthy" => {
            if let Some(h) = arg_handle(args) {
                if let Some(v) = reg.verify_coords.lock().unwrap().get_mut(&h) {
                    v.reset_on_healthy_response();
                }
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .reset_on_healthy_response();
            }
            json!(true)
        }
        "ug_verify_reset_session" => {
            let otp = args.get("otpStartPassedRound").and_then(Value::as_i64);
            if let Some(h) = arg_handle(args) {
                if let Some(v) = reg.verify_coords.lock().unwrap().get_mut(&h) {
                    v.reset_on_session_change(otp);
                }
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .reset_on_session_change(otp);
            }
            json!(true)
        }
        "ug_verify_abort_active" => {
            let round = args.get("round").and_then(Value::as_i64);
            if let Some(h) = arg_handle(args) {
                if let Some(v) = reg.verify_coords.lock().unwrap().get_mut(&h) {
                    v.abort_active_round(round);
                }
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .abort_active_round(round);
            }
            json!(true)
        }
        "ug_verify_reset_testing" => {
            if let Some(h) = arg_handle(args) {
                if let Some(v) = reg.verify_coords.lock().unwrap().get_mut(&h) {
                    v.reset_for_testing();
                }
            } else {
                reg.scope(args)
                    .verify_coord
                    .lock()
                    .unwrap()
                    .reset_for_testing();
            }
            json!(true)
        }
        "ug_verify_snapshot" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                reg.verify_coords
                    .lock()
                    .unwrap()
                    .get(&h)
                    .map(|v| v.snapshot(now))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args).verify_coord.lock().unwrap().snapshot(now)
            }
        }

        // --- Cf429AdaptiveClassifier ---
        "ug_cf429_create" => {
            let id = reg.alloc_id();
            insert_bounded(
                &mut reg.classifiers.lock().unwrap(),
                id,
                Cf429AdaptiveClassifierState::default(),
            );
            json!(id)
        }
        "ug_cf429_mark_manual_retry" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(c) = reg.classifiers.lock().unwrap().get_mut(&h) {
                    c.mark_manual_retry(now);
                }
            } else {
                reg.scope(args).classifier.lock().unwrap().mark_manual_retry(now);
            }
            json!(true)
        }
        "ug_cf429_consume_retry" => {
            let target = arg_str(args, "target");
            let now = now_arg(args);
            let ok = if let Some(h) = arg_handle(args) {
                reg.classifiers
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|c| c.consume_retry(target, now))
            } else {
                reg.scope(args)
                    .classifier
                    .lock()
                    .unwrap()
                    .consume_retry(target, now)
            };
            json!(ok)
        }
        "ug_cf429_challenge_backoff" => {
            let now = now_arg(args);
            let target = arg_str(args, "target");
            let manual = arg_bool(args, "manual", true);
            let wait = if let Some(h) = arg_handle(args) {
                reg.classifiers
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|c| c.challenge_backoff(now, target, manual))
                    .unwrap_or(0)
            } else {
                reg.scope(args)
                    .classifier
                    .lock()
                    .unwrap()
                    .challenge_backoff(now, target, manual)
            };
            json!(wait)
        }
        "ug_cf429_confirm" => {
            let target = arg_str(args, "target");
            let now = now_arg(args);
            let manual = arg_bool(args, "manualRetry", false);
            let ok = if let Some(h) = arg_handle(args) {
                reg.classifiers
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|c| c.confirm(target, now, manual))
            } else {
                reg.scope(args)
                    .classifier
                    .lock()
                    .unwrap()
                    .confirm(target, now, manual)
            };
            json!(ok)
        }
        "ug_cf429_status" => {
            let now = now_arg(args);
            let target = arg_str(args, "target");
            let snapshot_fn = |c: &Cf429AdaptiveClassifierState| {
                json!({
                    "consecutiveHits": c.consecutive_hits,
                    "sessionHits": c.session_hits,
                    "backoffRemainingMs": c.backoff_remaining_ms(now),
                    "isBackingOff": c.is_backing_off(now),
                    "hasPendingRead": c.has_pending_read(),
                    "isPausedRead": target.is_some_and(|t| c.is_paused_read(t, now))
                })
            };
            if let Some(h) = arg_handle(args) {
                reg.classifiers
                    .lock()
                    .unwrap()
                    .get(&h)
                    .map(snapshot_fn)
                    .unwrap_or(Value::Null)
            } else {
                let scope = reg.scope(args);
                let c = scope.classifier.lock().unwrap();
                snapshot_fn(&c)
            }
        }
        "ug_cf429_reset" => {
            if let Some(h) = arg_handle(args) {
                if let Some(c) = reg.classifiers.lock().unwrap().get_mut(&h) {
                    c.reset();
                }
            } else {
                reg.scope(args).classifier.lock().unwrap().reset();
            }
            json!(true)
        }

        // --- AdaptiveTokenBucket (scope bucket "api" | "media", OR handle) ---
        "ug_bucket_create" => {
            let id = reg.alloc_id();
            let b = AdaptiveTokenBucketState::new(
                arg_f64(args, "initialRate", 3.4),
                arg_f64(args, "minRate", 1.0),
                arg_f64(args, "maxRate", 4.2),
                arg_f64(args, "maxBurst", 4.5),
                now_arg(args),
            );
            insert_bounded(&mut reg.buckets.lock().unwrap(), id, b);
            json!(id)
        }
        "ug_bucket_reserve_delay_ms" => {
            let now = now_arg(args);
            let cost = arg_f64(args, "cost", 1.0);
            if let Some(h) = arg_handle(args) {
                let delay = reg
                    .buckets
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|b| b.reserve_delay_ms(now, cost))
                    .unwrap_or(0);
                json!(delay)
            } else {
                let scope = reg.scope(args);
                let delay = if arg_str(args, "bucket") == Some("media") {
                    scope.media_bucket.lock().unwrap().reserve_delay_ms(now, cost)
                } else {
                    scope.api_bucket.lock().unwrap().reserve_delay_ms(now, cost)
                };
                json!(delay)
            }
        }
        "ug_bucket_on_true_429" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(b) = reg.buckets.lock().unwrap().get_mut(&h) {
                    b.on_true_429(now);
                }
            } else {
                let scope = reg.scope(args);
                let mutex = if arg_str(args, "bucket") == Some("media") {
                    &scope.media_bucket
                } else {
                    &scope.api_bucket
                };
                mutex.lock().unwrap().on_true_429(now);
            }
            json!(true)
        }
        "ug_bucket_on_success_2xx" => {
            if let Some(h) = arg_handle(args) {
                if let Some(b) = reg.buckets.lock().unwrap().get_mut(&h) {
                    b.on_success_2xx();
                }
            } else {
                let scope = reg.scope(args);
                let mutex = if arg_str(args, "bucket") == Some("media") {
                    &scope.media_bucket
                } else {
                    &scope.api_bucket
                };
                mutex.lock().unwrap().on_success_2xx();
            }
            json!(true)
        }
        "ug_bucket_reset" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(b) = reg.buckets.lock().unwrap().get_mut(&h) {
                    b.reset(now);
                }
            } else {
                let scope = reg.scope(args);
                let mutex = if arg_str(args, "bucket") == Some("media") {
                    &scope.media_bucket
                } else {
                    &scope.api_bucket
                };
                mutex.lock().unwrap().reset(now);
            }
            json!(true)
        }
        "ug_bucket_status" => {
            let status_fn = |b: &AdaptiveTokenBucketState| {
                json!({
                    "rate": b.current_rate(),
                    "total429s": b.total_429s(),
                    "maxBurst": b.effective_burst()
                })
            };
            if let Some(h) = arg_handle(args) {
                reg.buckets
                    .lock()
                    .unwrap()
                    .get(&h)
                    .map(status_fn)
                    .unwrap_or(Value::Null)
            } else {
                let scope = reg.scope(args);
                let out = if arg_str(args, "bucket") == Some("media") {
                    status_fn(&scope.media_bucket.lock().unwrap())
                } else {
                    status_fn(&scope.api_bucket.lock().unwrap())
                };
                out
            }
        }

        // --- SlidingWindowPacer ---
        "ug_pacer_create" => {
            let id = reg.alloc_id();
            let p = SlidingWindowPacerState::new(
                arg_i64(args, "maxPerWindow", 6).max(1) as usize,
                arg_i64(args, "windowMs", 3_000),
            );
            insert_bounded(&mut reg.pacers.lock().unwrap(), id, p);
            json!(id)
        }
        "ug_pacer_reserve_delay_ms" => {
            let now = now_arg(args);
            let delay = if let Some(h) = arg_handle(args) {
                reg.pacers
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|p| p.reserve_delay_ms(now))
                    .unwrap_or(0)
            } else {
                reg.scope(args).pacer.lock().unwrap().reserve_delay_ms(now)
            };
            json!(delay)
        }
        "ug_pacer_reset" => {
            if let Some(h) = arg_handle(args) {
                if let Some(p) = reg.pacers.lock().unwrap().get_mut(&h) {
                    p.reset();
                }
            } else {
                reg.scope(args).pacer.lock().unwrap().reset();
            }
            json!(true)
        }

        // --- EchDirectMicroPacer ---
        "ug_ech_pacer_create" => {
            let id = reg.alloc_id();
            let p = EchDirectMicroPacerState::new(
                arg_i64(args, "freeBurst", 3).max(0) as usize,
                arg_i64(args, "windowMs", 6_000),
                arg_i64(args, "stepSpacingMs", 280),
                arg_i64(args, "maxWaitMs", 1_400),
            );
            insert_bounded(&mut reg.ech_pacers.lock().unwrap(), id, p);
            json!(id)
        }
        "ug_ech_pacer_reserve_delay_ms" => {
            let ech_active = arg_bool(args, "echActive", false);
            let now = now_arg(args);
            let delay = if let Some(h) = arg_handle(args) {
                reg.ech_pacers
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|p| p.reserve_delay_ms(ech_active, now))
                    .unwrap_or(0)
            } else {
                reg.scope(args)
                    .ech_pacer
                    .lock()
                    .unwrap()
                    .reserve_delay_ms(ech_active, now)
            };
            json!(delay)
        }
        "ug_ech_pacer_reset" => {
            if let Some(h) = arg_handle(args) {
                if let Some(p) = reg.ech_pacers.lock().unwrap().get_mut(&h) {
                    p.reset();
                }
            } else {
                reg.scope(args).ech_pacer.lock().unwrap().reset();
            }
            json!(true)
        }

        // --- BackgroundRequestPacer ---
        "ug_bg_pacer_create" => {
            let id = reg.alloc_id();
            let p = BackgroundRequestPacerState::new(
                arg_i64(args, "minSpacingMs", 1_500),
                arg_i64(args, "postForegroundHoldMs", 2_000),
                arg_i64(args, "maxWaitMs", 4_500),
            );
            insert_bounded(&mut reg.bg_pacers.lock().unwrap(), id, p);
            json!(id)
        }
        "ug_bg_pacer_note_fg" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(p) = reg.bg_pacers.lock().unwrap().get_mut(&h) {
                    p.note_foreground_navigation(now);
                }
            } else {
                reg.scope(args)
                    .bg_pacer
                    .lock()
                    .unwrap()
                    .note_foreground_navigation(now);
            }
            json!(true)
        }
        "ug_bg_pacer_reserve_delay_ms" => {
            let now = now_arg(args);
            let exempt = arg_bool(args, "isExemptInteractiveBg", false);
            let delay = if let Some(h) = arg_handle(args) {
                reg.bg_pacers
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|p| p.reserve_delay_ms(now, exempt))
                    .unwrap_or(0)
            } else {
                reg.scope(args)
                    .bg_pacer
                    .lock()
                    .unwrap()
                    .reserve_delay_ms(now, exempt)
            };
            json!(delay)
        }
        "ug_bg_pacer_reset" => {
            if let Some(h) = arg_handle(args) {
                if let Some(p) = reg.bg_pacers.lock().unwrap().get_mut(&h) {
                    p.reset();
                }
            } else {
                reg.scope(args).bg_pacer.lock().unwrap().reset();
            }
            json!(true)
        }

        // --- ForumUnread ---
        "ug_forum_unread_create" => {
            let id = reg.alloc_id();
            insert_bounded(&mut reg.forum_unreads.lock().unwrap(), id, ForumUnreadState::default());
            json!(id)
        }
        "ug_forum_unread_on_summary" => {
            let total = arg_i32(args, "total", 0);
            let private_messages = args
                .get("privateMessages")
                .and_then(Value::as_i64)
                .map(|v| v as i32);
            if let Some(h) = arg_handle(args) {
                reg.forum_unreads
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|f| f.on_summary(total, private_messages))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .forum_unread
                    .lock()
                    .unwrap()
                    .on_summary(total, private_messages)
            }
        }
        "ug_forum_unread_on_notifications" => {
            let items: Vec<ForumUnreadNotificationInput> = args
                .get("items")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            let previous = arg_i32(args, "previous", 0);
            let page_size_limit = arg_i64(args, "pageSizeLimit", 60).max(1) as usize;
            if let Some(h) = arg_handle(args) {
                reg.forum_unreads
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|f| f.on_notifications(&items, previous, page_size_limit))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .forum_unread
                    .lock()
                    .unwrap()
                    .on_notifications(&items, previous, page_size_limit)
            }
        }
        "ug_forum_unread_on_inbox" => {
            let rows: Vec<ForumUnreadInboxRowInput> = args
                .get("rows")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            let complete = arg_bool(args, "complete", false);
            let fallback = arg_i32(args, "fallback", 0);
            if let Some(h) = arg_handle(args) {
                reg.forum_unreads
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|f| f.on_inbox(&rows, complete, fallback))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .forum_unread
                    .lock()
                    .unwrap()
                    .on_inbox(&rows, complete, fallback)
            }
        }
        "ug_forum_unread_mark_topic_read" => {
            let topic_id = arg_i32(args, "topicId", 0);
            let floor = arg_i32(args, "floor", 0);
            if let Some(h) = arg_handle(args) {
                reg.forum_unreads
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|f| f.mark_topic_read(topic_id, floor))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .forum_unread
                    .lock()
                    .unwrap()
                    .mark_topic_read(topic_id, floor)
            }
        }
        "ug_forum_unread_mark_notification_read" => {
            let fallback = arg_i32(args, "fallback", 0);
            if let Some(h) = arg_handle(args) {
                reg.forum_unreads
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|f| f.mark_notification_read(fallback))
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .forum_unread
                    .lock()
                    .unwrap()
                    .mark_notification_read(fallback)
            }
        }
        "ug_local_notify_evaluate" => {
            let obs: LocalNotificationObservation = match serde_json::from_value(args.clone()) {
                Ok(parsed) => parsed,
                Err(_) => {
                    return Some(
                        serde_json::to_value(
                            crate::stores::local_notify::LocalNotificationDecision::suppressed(
                                "invalid_payload",
                            ),
                        )
                        .unwrap_or(Value::Null),
                    );
                }
            };
            let scope = reg.scope(args);
            let Ok(mut state) = scope.local_notify.lock();
            let decision = state.evaluate(&obs);
            serde_json::to_value(decision).unwrap_or(Value::Null)
        }
        "ug_local_notify_reset" => {
            let scope = reg.scope(args);
            let Ok(mut state) = scope.local_notify.lock();
            state.reset();
            json!({ "ok": true })
        }
        "ug_forum_unread_mark_all_read" => {
            if let Some(h) = arg_handle(args) {
                reg.forum_unreads
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(ForumUnreadState::mark_notifications_read)
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args)
                    .forum_unread
                    .lock()
                    .unwrap()
                    .mark_notifications_read()
            }
        }
        "ug_forum_unread_clear" => {
            if let Some(h) = arg_handle(args) {
                reg.forum_unreads
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(ForumUnreadState::reset)
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args).forum_unread.lock().unwrap().reset()
            }
        }

        // --- BackgroundChallengeTracker ---
        "ug_bg_tracker_create" => {
            let id = reg.alloc_id();
            let t = BackgroundChallengeTrackerState::new(
                arg_i64(args, "staleResetWindowMs", 30 * 60_000),
                arg_i64(args, "readWaveWindowMs", 5_000),
                arg_bool(args, "writeBypassesHealthyClearance", false),
            );
            insert_bounded(&mut reg.bg_trackers.lock().unwrap(), id, t);
            json!(id)
        }
        "ug_bg_tracker_on_challenge" => {
            let is_write = arg_bool(args, "isWrite", false);
            let has_healthy = arg_bool(args, "hasHealthyClearance", false);
            let now = now_arg(args);
            let is_tel = arg_bool(args, "isTelemetryPoll", false)
                || arg_str(args, "url").is_some_and(is_telemetry_poll_url);
            if let Some(h) = arg_handle(args) {
                reg.bg_trackers
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|t| {
                        serde_json::to_value(t.on_background_challenge(
                            is_write,
                            has_healthy,
                            now,
                            is_tel,
                        ))
                        .unwrap()
                    })
                    .unwrap_or(Value::Null)
            } else {
                let d = reg.scope(args).bg_tracker.lock().unwrap().on_background_challenge(
                    is_write,
                    has_healthy,
                    now,
                    is_tel,
                );
                serde_json::to_value(d).unwrap()
            }
        }
        "ug_bg_tracker_note_healthy" => {
            let is_write = arg_bool(args, "isWrite", false);
            if let Some(h) = arg_handle(args) {
                if let Some(t) = reg.bg_trackers.lock().unwrap().get_mut(&h) {
                    t.note_healthy_response(is_write);
                }
            } else {
                reg.scope(args)
                    .bg_tracker
                    .lock()
                    .unwrap()
                    .note_healthy_response(is_write);
            }
            json!(true)
        }
        "ug_bg_tracker_has_unresolved_writes" => {
            let has = if let Some(h) = arg_handle(args) {
                reg.bg_trackers
                    .lock()
                    .unwrap()
                    .get(&h)
                    .is_some_and(|t| t.has_unresolved_write_challenges())
            } else {
                reg.scope(args)
                    .bg_tracker
                    .lock()
                    .unwrap()
                    .has_unresolved_write_challenges()
            };
            json!(has)
        }
        "ug_bg_tracker_reset" => {
            if let Some(h) = arg_handle(args) {
                if let Some(t) = reg.bg_trackers.lock().unwrap().get_mut(&h) {
                    t.reset();
                }
            } else {
                reg.scope(args).bg_tracker.lock().unwrap().reset();
            }
            json!(true)
        }

        // --- ChallengeLoopDetector ---
        "ug_loop_detector_create" => {
            let id = reg.alloc_id();
            let d = ChallengeLoopDetectorState::new(
                arg_i64(args, "passWindowMs", 15 * 60_000),
                arg_i64(args, "postPass429WindowMs", 10 * 60_000),
                arg_i64(args, "recent429CountWindowMs", 10 * 60_000),
                arg_i64(args, "dismissTtlMs", 24 * 3_600_000),
            );
            insert_bounded(&mut reg.loop_detectors.lock().unwrap(), id, d);
            json!(id)
        }
        "ug_loop_note_verify_passed" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(d) = reg.loop_detectors.lock().unwrap().get_mut(&h) {
                    d.note_verify_passed(now);
                }
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .note_verify_passed(now);
            }
            json!(true)
        }
        "ug_loop_note_challenge_429" => {
            let now = now_arg(args);
            let bg = arg_bool(args, "background", false);
            let detected = if let Some(h) = arg_handle(args) {
                reg.loop_detectors
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|d| d.note_challenge_429(now, bg))
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .note_challenge_429(now, bg)
            };
            json!(detected)
        }
        "ug_loop_note_hard_challenge" => {
            let now = now_arg(args);
            let bg = arg_bool(args, "background", false);
            let detected = if let Some(h) = arg_handle(args) {
                reg.loop_detectors
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|d| d.note_hard_challenge(now, bg))
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .note_hard_challenge(now, bg)
            };
            json!(detected)
        }
        "ug_loop_is_detected" => {
            let now = now_arg(args);
            let detected = if let Some(h) = arg_handle(args) {
                reg.loop_detectors
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|d| d.is_loop_detected(now))
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .is_loop_detected(now)
            };
            json!(detected)
        }
        "ug_loop_should_show_hint" => {
            let sig = arg_str(args, "networkSignature").unwrap_or("");
            let now = now_arg(args);
            let show = if let Some(h) = arg_handle(args) {
                reg.loop_detectors
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|d| d.should_show_hint(sig, now))
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .should_show_hint(sig, now)
            };
            json!(show)
        }
        "ug_loop_dismiss_hint" => {
            let sig = arg_str(args, "networkSignature").unwrap_or("");
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(d) = reg.loop_detectors.lock().unwrap().get_mut(&h) {
                    d.dismiss_hint(sig, now);
                }
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .dismiss_hint(sig, now);
            }
            json!(true)
        }
        "ug_loop_status" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                reg.loop_detectors
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|d| {
                        json!({
                            "recentChallenge429Count": d.recent_challenge_429_count(now),
                            "lastPassAgeSecs": d.last_pass_age_secs(now)
                        })
                    })
                    .unwrap_or(Value::Null)
            } else {
                let scope = reg.scope(args);
                let mut d = scope.loop_detector.lock().unwrap();
                json!({
                    "recentChallenge429Count": d.recent_challenge_429_count(now),
                    "lastPassAgeSecs": d.last_pass_age_secs(now)
                })
            }
        }
        "ug_loop_should_rotate_sticky_ip" => {
            let ech_active = arg_bool(args, "echActive", false);
            let verifying = arg_bool(args, "verifying", false);
            let now = now_arg(args);
            let rotate = if let Some(h) = arg_handle(args) {
                reg.loop_detectors
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|d| {
                        d.should_rotate_ech_sticky_ip_on_challenge_429(ech_active, verifying, now)
                    })
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .should_rotate_ech_sticky_ip_on_challenge_429(ech_active, verifying, now)
            };
            json!(rotate)
        }
        "ug_loop_try_acquire_bg_sticky_rotate" => {
            let ech_active = arg_bool(args, "echActive", false);
            let verifying = arg_bool(args, "verifying", false);
            let now = now_arg(args);
            let ok = if let Some(h) = arg_handle(args) {
                reg.loop_detectors
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|d| d.try_acquire_background_sticky_rotate(ech_active, verifying, now))
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .try_acquire_background_sticky_rotate(ech_active, verifying, now)
            };
            json!(ok)
        }
        "ug_loop_reset" => {
            let clear_dismiss = arg_bool(args, "clearDismiss", false);
            if let Some(h) = arg_handle(args) {
                if let Some(d) = reg.loop_detectors.lock().unwrap().get_mut(&h) {
                    d.reset(clear_dismiss);
                }
            } else {
                reg.scope(args)
                    .loop_detector
                    .lock()
                    .unwrap()
                    .reset(clear_dismiss);
            }
            json!(true)
        }

        // --- TimeoutBlackholeDetector ---
        "ug_blackhole_create" => {
            let id = reg.alloc_id();
            let b = TimeoutBlackholeDetectorState::with_max_gap(
                arg_i64(args, "waveWindowMs", 4_000),
                arg_i32(args, "requiredWaves", 2),
                arg_i64(args, "rotateCooldownMs", 300_000),
                arg_i64(args, "maxGapMs", 60_000),
            );
            insert_bounded(&mut reg.blackholes.lock().unwrap(), id, b);
            json!(id)
        }
        "ug_blackhole_wave_count" => {
            let count = if let Some(h) = arg_handle(args) {
                reg.blackholes
                    .lock()
                    .unwrap()
                    .get(&h)
                    .map(|b| b.wave_count())
                    .unwrap_or(0)
            } else {
                reg.scope(args).blackhole.lock().unwrap().wave_count()
            };
            json!(count)
        }
        "ug_blackhole_note_healthy" => {
            if let Some(h) = arg_handle(args) {
                if let Some(b) = reg.blackholes.lock().unwrap().get_mut(&h) {
                    b.note_healthy_response();
                }
            } else {
                reg.scope(args)
                    .blackhole
                    .lock()
                    .unwrap()
                    .note_healthy_response();
            }
            json!(true)
        }
        "ug_blackhole_mark_rotated" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(b) = reg.blackholes.lock().unwrap().get_mut(&h) {
                    b.mark_profile_rotated(now);
                }
            } else {
                reg.scope(args)
                    .blackhole
                    .lock()
                    .unwrap()
                    .mark_profile_rotated(now);
            }
            json!(true)
        }
        "ug_blackhole_should_rotate" => {
            let now = now_arg(args);
            let res = if let Some(h) = arg_handle(args) {
                reg.blackholes
                    .lock()
                    .unwrap()
                    .get(&h)
                    .is_some_and(|b| b.should_rotate_profile(now))
            } else {
                reg.scope(args)
                    .blackhole
                    .lock()
                    .unwrap()
                    .should_rotate_profile(now)
            };
            json!(res)
        }
        "ug_blackhole_record_timeout" => {
            let phase = arg_str(args, "phase");
            let now = now_arg(args);
            let res = if let Some(h) = arg_handle(args) {
                reg.blackholes
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .is_some_and(|b| b.record_connect_timeout(phase, now))
            } else {
                reg.scope(args)
                    .blackhole
                    .lock()
                    .unwrap()
                    .record_connect_timeout(phase, now)
            };
            json!(res)
        }
        "ug_blackhole_reset" => {
            if let Some(h) = arg_handle(args) {
                if let Some(b) = reg.blackholes.lock().unwrap().get_mut(&h) {
                    b.reset();
                }
            } else {
                reg.scope(args).blackhole.lock().unwrap().reset();
            }
            json!(true)
        }

        // --- FakeIpProbeHistory ---
        "ug_fakeip_create" => {
            let id = reg.alloc_id();
            let f = FakeIpProbeHistoryState::new(arg_bool(args, "provisional", false));
            insert_bounded(&mut reg.fake_ip_histories.lock().unwrap(), id, f);
            json!(id)
        }
        "ug_fakeip_discard" => {
            arg_handle(args)
                .and_then(|h| {
                    reg.fake_ip_histories
                        .lock()
                        .unwrap()
                        .get_mut(&h)
                        .map(|f| {
                            f.discard_hint();
                            f.snapshot()
                        })
                })
                .unwrap_or(Value::Null)
        }
        "ug_fakeip_observe" => {
            let res = arg_str(args, "result").unwrap_or("UNKNOWN");
            arg_handle(args)
                .and_then(|h| {
                    reg.fake_ip_histories
                        .lock()
                        .unwrap()
                        .get_mut(&h)
                        .map(|f| {
                            f.observe(res);
                            f.snapshot()
                        })
                })
                .unwrap_or(Value::Null)
        }
        "ug_fakeip_snapshot" => arg_handle(args)
            .and_then(|h| {
                reg.fake_ip_histories
                    .lock()
                    .unwrap()
                    .get(&h)
                    .map(FakeIpProbeHistoryState::snapshot)
            })
            .unwrap_or(Value::Null),

        // --- NetworkHistory ---
        "ug_nethist_create" => {
            let id = reg.alloc_id();
            let nh = NetworkHistoryState::from_raw(
                arg_str(args, "raw"),
                now_arg(args),
                arg_i64(args, "appBuild", 0),
            );
            insert_bounded(&mut reg.net_histories.lock().unwrap(), id, nh);
            json!(id)
        }
        "ug_nethist_identity_android" => json!(NetworkHistoryState::identity_android(
            arg_str(args, "wifi"),
            args.get("boot").and_then(Value::as_i64).map(|x| x as i32),
            arg_i64(args, "handleId", 0),
            arg_str(args, "iface"),
            &arg_str_vec(args, "gateways"),
            &arg_str_vec(args, "dns"),
            arg_bool(args, "privateDns", false),
            arg_str(args, "privateServer"),
        )),
        "ug_nethist_identity_harmony" => json!(NetworkHistoryState::identity_harmony(
            arg_i64(args, "netId", 0),
            arg_str(args, "iface").unwrap_or(""),
            &arg_str_vec(args, "gateways"),
            &arg_str_vec(args, "dnses"),
            arg_str(args, "domains").unwrap_or("")
        )),
        "ug_nethist_key" => json!(arg_handle(args)
            .and_then(|h| {
                reg.net_histories
                    .lock()
                    .unwrap()
                    .get(&h)
                    .map(|nh| nh.key(arg_str(args, "identity").unwrap_or("")))
            })
            .unwrap_or_default()),
        "ug_nethist_hint" => json!(arg_handle(args).is_some_and(|h| {
            reg.net_histories
                .lock()
                .unwrap()
                .get(&h)
                .is_some_and(|nh| nh.hint(arg_str(args, "key").unwrap_or(""), now_arg(args)))
        })),
        "ug_nethist_last_success" => json!(arg_handle(args).and_then(|h| {
            reg.net_histories
                .lock()
                .unwrap()
                .get(&h)
                .and_then(|nh| nh.last_success(arg_str(args, "key").unwrap_or("")))
        })),
        "ug_nethist_record" => {
            let persisted = arg_handle(args).and_then(|h| {
                reg.net_histories.lock().unwrap().get_mut(&h).and_then(|nh| {
                    nh.record(
                        arg_str(args, "key").unwrap_or(""),
                        arg_bool(args, "fake", false),
                        now_arg(args),
                    )
                })
            });
            json!({ "persisted": persisted })
        }
        "ug_nethist_success" => {
            let persisted = arg_handle(args).and_then(|h| {
                reg.net_histories.lock().unwrap().get_mut(&h).and_then(|nh| {
                    nh.success(
                        arg_str(args, "key").unwrap_or(""),
                        arg_bool(args, "ech", false),
                        now_arg(args),
                    )
                })
            });
            json!({ "persisted": persisted })
        }
        "ug_nethist_clear" => {
            let persisted = arg_handle(args).and_then(|h| {
                reg.net_histories
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(NetworkHistoryState::clear)
            });
            json!({ "persisted": persisted.unwrap_or_default() })
        }

        // --- Scoped NetworkPolicyEngine Global State ---
        "ug_net_fg_handle_challenge_429" => {
            let scope = reg.scope(args);
            let status = arg_i32(args, "status", 0);
            let raw_body = arg_str(args, "rawBody");
            let retry_after = arg_str(args, "retryAfterHeader");
            let rl_reset = arg_str(args, "rateLimitResetHeader");
            let now = now_arg(args);
            let target: Option<&str> = match args.get("operation") {
                Some(Value::Null) => None,
                Some(v) => v.as_str(),
                None => Some("default"),
            };
            let manual = arg_bool(args, "manualRetry", true);
            let require_html = arg_bool(args, "requireChallengeHtml", true);
            let record_loop = arg_bool(args, "recordLoopDetector", true);

            let eligible = if require_html {
                is_no_retry_after_challenge_429(status, raw_body, retry_after, rl_reset, now)
            } else {
                status == 429
                    && raw_body.is_some_and(|b| {
                        let t = b.trim();
                        !t.starts_with('{') && !t.starts_with('[')
                    })
                    && server_retry_after_ms(retry_after, rl_reset, None, now)
                        .is_none_or(|w| w <= 0)
            };
            if !eligible {
                json!({
                    "kind": "ignore",
                    "cooldownMs": 0,
                    "consecutiveHits": 0,
                    "sessionHits": 0,
                    "loopDetected": false,
                    "verifyAttentionNeeded": false
                })
            } else {
                let bg = arg_bool(args, "background", false);
                let loop_det = if record_loop {
                    scope
                        .loop_detector
                        .lock()
                        .unwrap()
                        .note_challenge_429(now, bg)
                } else {
                    false
                };
                let mut cls = scope.classifier.lock().unwrap();
                let wait_ms = cls.challenge_backoff(now, target, manual);
                let hits = cls.consecutive_hits;
                let session_hits = cls.session_hits;
                drop(cls);
                let mut net = scope.net.lock().unwrap();
                net.verify_attention_needed = true;
                let kind = if !require_html {
                    if hits <= 1 {
                        let guard = wait_ms.min(FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS);
                        net.note_fg_challenge_429_cross_op_cooldown(guard, now);
                        "short_cooldown"
                    } else {
                        "escalate_passive_attention"
                    }
                } else {
                    "backoff"
                };
                json!({
                    "kind": kind,
                    "cooldownMs": wait_ms,
                    "consecutiveHits": hits,
                    "sessionHits": session_hits,
                    "loopDetected": loop_det,
                    "verifyAttentionNeeded": true
                })
            }
        }
        "ug_net_on_healthy_2xx" => {
            let scope = reg.scope(args);
            let confirmed_key = arg_str(args, "confirmedReadKey");
            let was_manual = arg_bool(args, "wasManualRetry", false);
            let dispatched_epoch = arg_i64(args, "dispatchedRateLimitEpoch", -1);
            let now = now_arg(args);
            let allow_clear_challenge_gates = arg_bool(args, "allowClearChallengeGates", true);

            scope.api_bucket.lock().unwrap().on_success_2xx();
            let confirmed = if allow_clear_challenge_gates {
                let mut cls = scope.classifier.lock().unwrap();
                if let Some(k) = confirmed_key {
                    cls.confirm(Some(k), now, was_manual)
                } else {
                    !cls.has_pending_read()
                }
            } else {
                false
            };
            let mut net = scope.net.lock().unwrap();
            if confirmed {
                net.fg_challenge_429_cooldown_until_ms = 0;
                net.cf_block_until_ms = 0;
                net.verify_attention_needed = false;
            }
            if dispatched_epoch >= 0
                && dispatched_epoch == net.rate_limit_epoch
                && net.server_rate_limit_until_ms > 0
                && now >= net.server_rate_limit_until_ms
            {
                net.server_rate_limit_until_ms = 0;
            }
            json!({ "confirmedChallenge": confirmed })
        }
        "ug_net_record_server_rate_limit" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let wait_ms = args.get("waitMs").and_then(Value::as_i64);
            scope.net.lock().unwrap().record_server_rate_limit(wait_ms, now);
            scope.api_bucket.lock().unwrap().on_true_429(now);
            json!(true)
        }
        "ug_net_record_bg_rate_limit" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let wait_ms = args.get("waitMs").and_then(Value::as_i64);
            scope
                .net
                .lock()
                .unwrap()
                .record_background_rate_limit(wait_ms, now);
            scope.api_bucket.lock().unwrap().on_true_429(now);
            json!(true)
        }
        "ug_net_note_cf_challenge" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let dur = arg_i64(args, "durationMs", 90_000);
            scope.net.lock().unwrap().note_cf_challenge(now, dur);
            json!(true)
        }
        "ug_net_clear_cf_block" => {
            reg.scope(args).net.lock().unwrap().cf_block_until_ms = 0;
            json!(true)
        }
        "ug_net_note_media_rate_limit" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let mut bucket = scope.media_bucket.lock().unwrap();
            let mut net = scope.net.lock().unwrap();
            let wait = net.note_media_rate_limit(
                &mut bucket,
                arg_bool(args, "isChallenge", false),
                arg_str(args, "retryAfterHeader"),
                now,
            );
            json!(wait)
        }
        "ug_net_clear_media_cooldown" => {
            reg.scope(args).net.lock().unwrap().media_cooldown_until_ms = 0;
            json!(true)
        }
        "ug_net_note_fg_429_cross_op" => {
            let cooldown_ms = arg_i64(args, "cooldownMs", 0);
            if cooldown_ms > 0 {
                let now = now_arg(args);
                reg.scope(args)
                    .net
                    .lock()
                    .unwrap()
                    .note_fg_challenge_429_cross_op_cooldown(cooldown_ms, now);
            }
            json!(true)
        }
        "ug_net_clear_429_on_verify_pass" => {
            let scope = reg.scope(args);
            scope.classifier.lock().unwrap().reset();
            let mut net = scope.net.lock().unwrap();
            net.fg_challenge_429_cooldown_until_ms = 0;
            net.cf_block_until_ms = 0;
            net.media_cooldown_until_ms = 0;
            net.verify_attention_needed = false;
            json!(true)
        }
        "ug_net_prepare_manual_recovery" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            if arg_bool(args, "explicitRetry", true) {
                scope.classifier.lock().unwrap().mark_manual_retry(now);
            }
            let mut net = scope.net.lock().unwrap();
            net.media_cooldown_until_ms = 0;
            json!(true)
        }
        "ug_net_note_csrf_failed" => {
            let now = now_arg(args);
            let cool = arg_i64(args, "cooldownMs", 30_000);
            reg.scope(args).net.lock().unwrap().csrf_cooldown_until_ms = now + cool;
            json!(true)
        }
        "ug_net_clear_csrf_cooldown" => {
            reg.scope(args).net.lock().unwrap().csrf_cooldown_until_ms = 0;
            json!(true)
        }
        "ug_net_set_verify_attention" => {
            reg.scope(args).net.lock().unwrap().verify_attention_needed =
                arg_bool(args, "needed", false);
            json!(true)
        }
        "ug_net_set_fg_write_challenge" | "ug_net_note_fg_write_challenge" => {
            let pending = arg_bool(args, "pending", true);
            let scope = reg.scope(args);
            scope
                .net
                .lock()
                .unwrap()
                .foreground_write_challenge_pending = pending;
            if pending {
                scope.verify_coord.lock().unwrap().note_write_challenge();
            }
            json!(true)
        }
        "ug_net_set_pending_interactive_bg" => {
            reg.scope(args)
                .net
                .lock()
                .unwrap()
                .pending_interactive_verify_from_background = arg_bool(args, "pending", false);
            json!(true)
        }
        "ug_net_consume_pending_interactive_bg" => {
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            let had = net.pending_interactive_verify_from_background;
            net.pending_interactive_verify_from_background = false;
            json!(had)
        }
        "ug_net_record_user_dismiss_verify" => {
            let now = now_arg(args);
            let sig = arg_str(args, "networkSignature").unwrap_or("");
            reg.scope(args)
                .net
                .lock()
                .unwrap()
                .record_user_dismissed_verify(sig, now);
            json!(true)
        }
        "ug_net_is_snoozed" => {
            let now = now_arg(args);
            let sig = arg_str(args, "networkSignature").unwrap_or("");
            json!(reg
                .scope(args)
                .net
                .lock()
                .unwrap()
                .is_proactive_verify_snoozed(sig, now))
        }
        "ug_net_snooze_remain_ms" => {
            let now = now_arg(args);
            let sig = arg_str(args, "networkSignature").unwrap_or("");
            json!(reg
                .scope(args)
                .net
                .lock()
                .unwrap()
                .proactive_verify_snooze_remain_ms(sig, now))
        }
        "ug_net_clear_user_dismiss_verify" => {
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            net.user_dismissed_until_ms = 0;
            net.user_dismissed_net_sig.clear();
            json!(true)
        }
        "ug_net_note_user_typing" => {
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            net.last_user_typing_at_ms = now_arg(args);
            net.ime_composing_active = arg_bool(args, "imeComposing", false);
            json!(true)
        }
        "ug_net_set_composer_open" => {
            let open = arg_bool(args, "open", false);
            let now = now_arg(args);
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            if open {
                if net.active_composer_opened_at_ms <= 0 {
                    net.active_composer_opened_at_ms = now;
                }
            } else {
                net.active_composer_opened_at_ms = 0;
                net.ime_composing_active = false;
            }
            json!(true)
        }
        "ug_net_is_user_actively_typing" => {
            let now = now_arg(args);
            let draft_ms = arg_i64(args, "latestDraftUpdatedAtMs", 0);
            json!(reg
                .scope(args)
                .net
                .lock()
                .unwrap()
                .is_user_actively_typing(now, draft_ms))
        }
        "ug_net_note_reading_sync_challenge" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let net_sig = arg_str(args, "netSig").unwrap_or("default");
            let mut net = scope.net.lock().unwrap();
            let triggered =
                net.note_timings_hard_challenge(arg_str(args, "carriedCf"), net_sig, now);
            let mut status = net.reading_sync_status();
            if let Some(obj) = status.as_object_mut() {
                obj.insert("triggered".to_string(), json!(triggered));
            }
            status
        }
        "ug_net_note_reading_sync_healthy" => {
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            net.note_timings_healthy();
            net.reading_sync_status()
        }
        "ug_net_dismiss_reading_sync_hint" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let net_sig = arg_str(args, "netSig").unwrap_or("default");
            let mut net = scope.net.lock().unwrap();
            net.dismiss_reading_sync_verify_hint(arg_str(args, "carriedCf"), net_sig, now);
            net.reading_sync_status()
        }
        "ug_net_arm_reading_sync_force_verify" => {
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            net.arm_reading_sync_force_verify();
            net.reading_sync_status()
        }
        "ug_net_on_verify_finished_without_pass" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let net_sig = arg_str(args, "netSig").unwrap_or("default");
            let mut net = scope.net.lock().unwrap();
            net.on_verification_finished_without_pass(net_sig, now);
            net.reading_sync_status()
        }
        "ug_net_consume_reading_sync_force_verify" => {
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            json!(net.consume_force_refresh_clearance_on_next_manual_verify())
        }
        "ug_net_reset_reading_sync_challenge" => {
            let scope = reg.scope(args);
            let clear_dismiss = arg_bool(args, "clearDismiss", true);
            let mut net = scope.net.lock().unwrap();
            net.reset_reading_sync_challenge_state(clear_dismiss);
            net.reading_sync_status()
        }
        "ug_net_reading_sync_status" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let out = scope.net.lock().unwrap().reading_sync_status_at(now);
            out
        }
        "ug_net_record_timings_outcome" => {
            let scope = reg.scope(args);
            let kind = arg_str(args, "kind").unwrap_or("other");
            let status = arg_i64(args, "status", 0).clamp(0, u16::MAX as i64) as u16;
            let code = arg_str(args, "code").unwrap_or("");
            let now = now_arg(args);
            let mut net = scope.net.lock().unwrap();
            net.record_timings_outcome(kind, status, code, now);
            net.reading_sync_status_at(now)
        }
        "ug_net_defer_reading_timings" => {
            let scope = reg.scope(args);
            let account = args
                .get("account")
                .or_else(|| args.get("sessionGen"))
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let now = now_arg(args);
            let out = scope
                .net
                .lock()
                .unwrap()
                .screentrack
                .lock()
                .unwrap()
                .timing_backoff
                .record(account, now);
            json!(out)
        }
        "ug_net_reading_timings_remaining_ms" => {
            let scope = reg.scope(args);
            let account = args
                .get("account")
                .or_else(|| args.get("sessionGen"))
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let now = now_arg(args);
            let out = scope
                .net
                .lock()
                .unwrap()
                .screentrack
                .lock()
                .unwrap()
                .timing_backoff
                .remaining(account, now);
            json!(out)
        }
        "ug_net_reset_reading_timings" => {
            let scope = reg.scope(args);
            scope
                .net
                .lock()
                .unwrap()
                .screentrack
                .lock()
                .unwrap()
                .timing_backoff
                .reset();
            json!(true)
        }
        "ug_screentrack_verification_block_delay_ms" => {
            let streak = arg_i32(args, "streak", 1);
            json!(crate::domains::screentrack::verification_block_delay_ms_for_streak(streak))
        }
        "ug_timing_backoff_create" => {
            let id = reg.alloc_id();
            insert_bounded(
                &mut reg.timing_backoffs.lock().unwrap(),
                id,
                crate::domains::screentrack::ReadingTimingBackoffDomain::default(),
            );
            json!(id)
        }
        "ug_timing_backoff_record" => {
            let account = args
                .get("account")
                .or_else(|| args.get("sessionGen"))
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let now = now_arg(args);
            let out = arg_handle(args)
                .and_then(|h| {
                    reg.timing_backoffs
                        .lock()
                        .unwrap()
                        .get_mut(&h)
                        .map(|tb| tb.record(account, now))
                })
                .unwrap_or(0);
            json!(out)
        }
        "ug_timing_backoff_remaining" => {
            let account = args
                .get("account")
                .or_else(|| args.get("sessionGen"))
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let now = now_arg(args);
            let out = arg_handle(args)
                .and_then(|h| {
                    reg.timing_backoffs
                        .lock()
                        .unwrap()
                        .get(&h)
                        .map(|tb| tb.remaining(account, now))
                })
                .unwrap_or(0);
            json!(out)
        }
        "ug_timing_backoff_reset" => {
            let ok = arg_handle(args).is_some_and(|h| {
                reg.timing_backoffs
                    .lock()
                    .unwrap()
                    .get_mut(&h)
                    .map(|tb| tb.reset())
                    .is_some()
            });
            json!(ok)
        }
        "ug_net_query_status" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let is_verifying = arg_bool(args, "isVerifying", false);
            let bg_chal_until = arg_i64(args, "bgChallengeCooldownUntilMs", 0);
            let mut net = scope.net.lock().unwrap();
            let srv_until = net.get_server_rate_limit_until_ms(now);
            let srv_rem = if srv_until > now { srv_until - now } else { 0 };
            let bg_until = net.get_background_read_wait_until_ms(now);
            let bg_rem = if bg_until > now { bg_until - now } else { 0 };
            let cf_until = net.get_cf_block_until_ms(now);
            let cf_rem = if cf_until > now { cf_until - now } else { 0 };
            let fg_cross_rem = net.get_fg_challenge_429_cross_op_remaining_ms(now);
            let media_in_cool = now < net.media_cooldown_until_ms;
            let media_rem = if media_in_cool {
                net.media_cooldown_until_ms - now
            } else {
                0
            };
            let cls = scope.classifier.lock().unwrap();
            let cf429_rem = cls.backoff_remaining_ms(now);
            let cf429_backing = cls.is_backing_off(now);
            let should_block_bg = srv_rem > 0
                || bg_rem > 0
                || cf429_backing
                || net.verify_attention_needed;
            let can_resume_img = !is_verifying
                && !media_in_cool
                && srv_rem <= 0
                && bg_rem <= 0
                && cf_until <= now
                && bg_chal_until <= now
                && !cf429_backing;
            let st = net.screentrack.lock().unwrap();
            json!({
                "networkChangeEpoch": net.network_change_epoch,
                "rateLimitEpoch": net.rate_limit_epoch,
                "serverRateLimitUntilMs": srv_until,
                "serverRateLimitRemainingMs": srv_rem,
                "backgroundReadWaitUntilMs": bg_until,
                "backgroundReadWaitRemainingMs": bg_rem,
                "cfBlockUntilMs": cf_until,
                "cfBlockRemainingMs": cf_rem,
                "mediaInCooldown": media_in_cool,
                "mediaRecoveryDelayMs": media_rem.max(srv_rem).max(bg_rem).max(cf_rem).max(cf429_rem),
                "fgChallenge429CrossOpRemainingMs": fg_cross_rem,
                "csrfInCooldown": now < net.csrf_cooldown_until_ms,
                "verifyAttentionNeeded": net.verify_attention_needed,
                "readingSyncVerifyNeeded": st.reading_sync_verify_needed,
                "hasUnresolvedTimingsChallenge": st.has_unresolved_timings_challenge,
                "pendingInteractiveVerifyFromBackground": net.pending_interactive_verify_from_background,
                "hasUnresolvedForegroundWriteChallenge": net.foreground_write_challenge_pending,
                "shouldBlockBackgroundForRateLimit": should_block_bg,
                "canResumePostImage": can_resume_img
            })
        }
        "ug_net_clear_verify_attention_preserving_snooze" => {
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            let had = net.verify_attention_needed || net.pending_interactive_verify_from_background;
            net.pending_interactive_verify_from_background = false;
            net.verify_attention_needed = false;
            let active = scope.verify_coord.lock().unwrap().active_round.is_some();
            json!({ "hadAttention": had, "verifyActive": active })
        }
        "ug_net_clear_verify_attention_and_snooze" => {
            let scope = reg.scope(args);
            let mut net = scope.net.lock().unwrap();
            let had = net.verify_attention_needed
                || net.user_dismissed_until_ms > 0
                || net.pending_interactive_verify_from_background
                || net.foreground_write_challenge_pending;
            net.user_dismissed_until_ms = 0;
            net.user_dismissed_net_sig.clear();
            net.pending_interactive_verify_from_background = false;
            net.foreground_write_challenge_pending = false;
            net.verify_attention_needed = false;
            let active = scope.verify_coord.lock().unwrap().active_round.is_some();
            json!({ "hadAttentionOrSnooze": had, "verifyActive": active })
        }
        "ug_net_reset_on_network_change" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            let keep_rate_limit = arg_bool(args, "keepRateLimit", true);
            let reset_reading_sync = arg_bool(args, "resetReadingSync", true);
            scope.verify_coord.lock().unwrap().reset_on_healthy_response();
            scope.blackhole.lock().unwrap().note_healthy_response();
            scope.bg_tracker.lock().unwrap().reset();
            scope.loop_detector.lock().unwrap().reset(false);
            scope.ech_pacer.lock().unwrap().reset();
            scope.bg_pacer.lock().unwrap().reset();
            if !keep_rate_limit {
                scope.pacer.lock().unwrap().reset();
                scope.api_bucket.lock().unwrap().reset(now);
            }
            if arg_bool(args, "resetCfAuth", true) {
                scope.cf_auth.lock().unwrap().reset();
            }
            let mut net = scope.net.lock().unwrap();
            net.network_change_epoch += 1;
            net.csrf_cooldown_until_ms = 0;
            net.media_cooldown_until_ms = 0;
            if reset_reading_sync {
                net.on_reading_sync_network_changed();
            }
            json!({ "networkChangeEpoch": net.network_change_epoch })
        }
        "ug_net_reset_for_testing" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            scope.verify_coord.lock().unwrap().reset_for_testing();
            scope.classifier.lock().unwrap().reset();
            scope.pacer.lock().unwrap().reset();
            scope.ech_pacer.lock().unwrap().reset();
            scope.bg_pacer.lock().unwrap().reset();
            scope.api_bucket.lock().unwrap().reset(now);
            scope.media_bucket.lock().unwrap().reset(now);
            scope.blackhole.lock().unwrap().reset();
            scope.bg_tracker.lock().unwrap().reset();
            scope.loop_detector.lock().unwrap().reset(true);
            if arg_bool(args, "resetCfAuth", false) {
                scope.cf_auth.lock().unwrap().reset();
            }
            scope.forum_unread.lock().unwrap().reset();
            scope.ech_keepalive.lock().unwrap().reset();
            let mut net = scope.net.lock().unwrap();
            let screentrack = std::sync::Arc::clone(&net.screentrack);
            {
                let mut st = screentrack.lock().unwrap();
                st.reset(true);
                st.timing_backoff.reset();
            }
            *net = UnifiedNetEngineState::with_screentrack(screentrack);
            json!(true)
        }

        // --- TopicLastViewedFloorStore ---
        "ug_floor_record" => {
            let mut store = reg.floor_store.lock().unwrap();
            json!(store.record_with_explicit(
                arg_i32(args, "topicId", 0),
                arg_i32(args, "floor", 0),
                arg_bool(args, "touchOnSame", false),
                arg_bool(args, "explicit", true),
            ))
        }
        "ug_floor_get" => {
            let mut store = reg.floor_store.lock().unwrap();
            json!(store.get(arg_i32(args, "topicId", 0)))
        }
        "ug_floor_remove" => {
            let mut store = reg.floor_store.lock().unwrap();
            let (removed, persisted) = store.remove(
                arg_i32(args, "topicId", 0),
                arg_bool(args, "persistNow", false),
            );
            json!({ "removed": removed, "persisted": persisted })
        }
        "ug_floor_clear" => {
            let mut store = reg.floor_store.lock().unwrap();
            let persisted = store.clear(arg_bool(args, "persist", true));
            json!({ "persisted": persisted })
        }
        "ug_floor_export" => json!(reg.floor_store.lock().unwrap().export()),
        "ug_floor_restore" => {
            reg.floor_store
                .lock()
                .unwrap()
                .restore(arg_str(args, "encoded"));
            json!(true)
        }
        "ug_floor_flush_persist" => {
            let persisted = reg.floor_store.lock().unwrap().flush_pending_persist();
            json!({ "persisted": persisted })
        }
        "ug_floor_resolve_open" => {
            let (target, resumed) = resolve_topic_open_floor(
                args.get("explicitTargetFloor")
                    .and_then(Value::as_i64)
                    .map(|x| x as i32),
                arg_bool(args, "isManualRetry", false),
                arg_bool(args, "bypassCache", false),
                args.get("openTabFloor")
                    .and_then(Value::as_i64)
                    .map(|x| x as i32),
                arg_bool(args, "rememberReadingFloor", true),
                args.get("localLastViewedFloor")
                    .and_then(Value::as_i64)
                    .map(|x| x as i32),
                args.get("serverLastReadFloor")
                    .and_then(Value::as_i64)
                    .map(|x| x as i32),
                arg_i32(args, "topicHighestPostNumber", 0),
            );
            json!({ "targetFloor": target, "resumedFromHistory": resumed })
        }

        // --- PinnedTopicsStore ---
        "ug_pinned_parse_topic_id" => json!(PinnedTopicsStoreState::parse_topic_id_from_input(
            arg_str(args, "raw").unwrap_or("")
        )),
        "ug_pinned_is_pinned" => {
            json!(reg
                .pinned_store
                .lock()
                .unwrap()
                .is_pinned(arg_i32(args, "topicId", 0)))
        }
        "ug_pinned_toggle" => {
            let mut store = reg.pinned_store.lock().unwrap();
            let (now_pinned, encoded) = store.toggle(
                arg_i32(args, "topicId", 0),
                arg_str(args, "title").unwrap_or(""),
                arg_str(args, "categoryName").unwrap_or(""),
                now_arg(args),
                arg_str(args, "categoryColorHex").unwrap_or(""),
                arg_bool(args, "categoryRestricted", false),
                &arg_str_vec(args, "tags"),
                arg_str(args, "authorUsername").unwrap_or(""),
                arg_str(args, "authorAvatarTemplate").unwrap_or(""),
                arg_bool(args, "opVerified", false),
            );
            json!({
                "nowPinned": now_pinned,
                "encoded": encoded,
                "entries": store.entries
            })
        }
        "ug_pinned_pin" => {
            let mut store = reg.pinned_store.lock().unwrap();
            let persisted = store.pin(
                arg_i32(args, "topicId", 0),
                arg_str(args, "title").unwrap_or(""),
                arg_str(args, "categoryName").unwrap_or(""),
                now_arg(args),
                arg_str(args, "categoryColorHex").unwrap_or(""),
                arg_bool(args, "categoryRestricted", false),
                &arg_str_vec(args, "tags"),
                arg_str(args, "authorUsername").unwrap_or(""),
                arg_str(args, "authorAvatarTemplate").unwrap_or(""),
                arg_bool(args, "opVerified", false),
            );
            json!({
                "pinned": persisted.is_some(),
                "encoded": persisted,
                "entries": store.entries
            })
        }
        "ug_pinned_update_meta" => {
            let mut store = reg.pinned_store.lock().unwrap();
            let (updated, encoded) = store.update_metadata_if_pinned(
                arg_i32(args, "topicId", 0),
                arg_str(args, "title").unwrap_or(""),
                arg_str(args, "categoryName").unwrap_or(""),
                arg_str(args, "categoryColorHex").unwrap_or(""),
                arg_bool(args, "categoryRestricted", false),
                &arg_str_vec(args, "tags"),
                arg_str(args, "authorUsername").unwrap_or(""),
                arg_str(args, "authorAvatarTemplate").unwrap_or(""),
                arg_bool(args, "opVerified", false),
            );
            json!({
                "updated": updated,
                "encoded": encoded,
                "entries": store.entries
            })
        }
        "ug_pinned_unpin" => {
            let mut store = reg.pinned_store.lock().unwrap();
            let (removed, encoded) = store.unpin(arg_i32(args, "topicId", 0));
            json!({
                "removed": removed,
                "encoded": encoded,
                "entries": store.entries
            })
        }
        "ug_pinned_move" => {
            let mut store = reg.pinned_store.lock().unwrap();
            let (moved, encoded) = store.move_entry(
                arg_i32(args, "topicId", 0),
                arg_bool(args, "moveUp", false),
            );
            json!({
                "moved": moved,
                "encoded": encoded,
                "entries": store.entries
            })
        }
        "ug_pinned_export" => json!(reg.pinned_store.lock().unwrap().export_str()),
        "ug_pinned_restore" => {
            let mut store = reg.pinned_store.lock().unwrap();
            store.restore(arg_str(args, "encoded"));
            json!({ "entries": store.entries })
        }
        "ug_pinned_clear" => {
            let mut store = reg.pinned_store.lock().unwrap();
            let should_persist = store.clear(arg_bool(args, "persist", true));
            json!({
                "shouldPersist": should_persist,
                "entries": store.entries
            })
        }

        // --- Explicit Handle Cleanup ---
        "ug_verify_destroy"
        | "ug_cf429_destroy"
        | "ug_bucket_destroy"
        | "ug_pacer_destroy"
        | "ug_ech_pacer_destroy"
        | "ug_bg_pacer_destroy"
        | "ug_forum_unread_destroy"
        | "ug_bg_tracker_destroy"
        | "ug_loop_detector_destroy"
        | "ug_blackhole_destroy"
        | "ug_fakeip_destroy"
        | "ug_nethist_destroy"
        | "ug_timing_backoff_destroy" => {
            let mut removed = false;
            if let Some(h) = arg_handle(args) {
                if !removed && reg.fake_ip_histories.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.blackholes.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.net_histories.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.forum_unreads.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.timing_backoffs.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.buckets.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.pacers.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.ech_pacers.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.bg_pacers.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.classifiers.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.bg_trackers.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.loop_detectors.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.verify_coords.lock().unwrap().remove(&h).is_some() { removed = true; }
            }
            json!(removed)
        }

        _ => return None,
    };
    Some(val)
}
