// @contract
// Owned state:    FakeIpProbeHistoryState
// Inputs/Events:  Fake-IP/TUN probe tracking & smart bypass recommendations
// Forbidden:      performing OS-level proxy mutation directly in Rust core
// Log tag:        [net.ech_routing]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test routing_bdd

use serde_json::{json, Value};

#[derive(Debug, Clone)]
pub struct FakeIpProbeHistoryState {
    pub(super) provisional: bool,
    pub detected: bool,
    pub(super) consecutive_public: i32,
}

impl FakeIpProbeHistoryState {
    pub fn new(provisional: bool) -> Self {
        Self {
            provisional,
            detected: provisional,
            consecutive_public: 0,
        }
    }

    pub fn confirmed(&self) -> bool {
        !self.provisional
    }

    pub fn awaiting_second_public(&self) -> bool {
        self.consecutive_public > 0
    }

    pub fn discard_hint(&mut self) {
        if self.provisional {
            self.detected = false;
        }
        self.provisional = false;
    }

    pub fn observe(&mut self, result: &str) {
        if result != "UNKNOWN" {
            self.discard_hint();
        }
        match result {
            "FAKE_IP" => {
                self.detected = true;
                self.consecutive_public = 0;
            }
            "UNKNOWN" => {
                self.consecutive_public = 0;
            }
            "PUBLIC" if self.detected => {
                self.consecutive_public += 1;
                if self.consecutive_public >= 2 {
                    self.detected = false;
                    self.consecutive_public = 0;
                }
            }
            "PUBLIC" => {}
            _ => {}
        }
    }

    pub fn snapshot(&self) -> Value {
        json!({
            "detected": self.detected,
            "confirmed": self.confirmed(),
            "awaitingSecondPublic": self.awaiting_second_public()
        })
    }
}

pub fn parse_ech_routing_mode(raw: &str) -> &'static str {
    match raw.trim().to_ascii_lowercase().as_str() {
        "ech_force_direct" | "force_direct" => "ech_force_direct",
        "system_default" => "system_default",
        "ech_priority" | "direct_only" | "smart_bypass" | "smart_auto" => "smart_auto",
        _ => "ech_force_direct",
    }
}

pub fn migrate_ech_routing_mode_v71(stored_v3_pref: Option<&str>) -> Value {
    let clean = stored_v3_pref.unwrap_or("").trim();
    if clean.is_empty() {
        json!({
            "mode": "ech_force_direct",
            "prefValue": "ech_force_direct",
            "migrated": true,
            "persist": true
        })
    } else {
        let mode = parse_ech_routing_mode(clean);
        json!({
            "mode": mode,
            "prefValue": mode,
            "migrated": false,
            "persist": false
        })
    }
}

pub fn parse_chromium_major_version(raw: &str) -> i32 {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return 0;
    }
    let lower = trimmed.to_ascii_lowercase();
    for marker in ["chrome/", "crios/"] {
        if let Some(pos) = lower.find(marker) {
            let after = &trimmed[pos + marker.len()..];
            let digits: String = after.chars().take_while(|c| c.is_ascii_digit()).collect();
            if let Ok(major) = digits.parse::<i32>() {
                if (1..=999).contains(&major) {
                    return major;
                }
            }
            return 0;
        }
    }
    let first_token = trimmed.split('.').next().unwrap_or("");
    let digits: String = first_token
        .chars()
        .take_while(|c| c.is_ascii_digit())
        .collect();
    if !digits.is_empty() {
        if let Ok(major) = digits.parse::<i32>() {
            if (1..=999).contains(&major) {
                return major;
            }
        }
    }
    0
}

pub fn decide_ech_gateway_route_full(
    mode: &str,
    vpn_now: bool,
    has_sys_proxy: bool,
    sys_proxy_supported_for_bridge: bool,
    upstream_fake_ip_detected: bool,
    has_ipv4_route: bool,
    can_bind_phys: bool,
) -> Value {
    let resolved = parse_ech_routing_mode(mode);
    let want_bridge = has_ipv4_route && (!has_sys_proxy || sys_proxy_supported_for_bridge);
    let (should_run, bypass_vpn, yielded, want_tls_bridge) = match resolved {
        "system_default" => (false, false, false, false),
        "smart_auto" => {
            let run =
                has_ipv4_route && !vpn_now && !has_sys_proxy && !upstream_fake_ip_detected;
            (run, false, false, !run && want_bridge)
        }
        // "ech_force_direct"
        _ => {
            if !has_ipv4_route {
                (false, false, false, false)
            } else if !vpn_now {
                (true, false, false, false)
            } else if can_bind_phys {
                (true, true, false, false)
            } else {
                (false, false, true, want_bridge)
            }
        }
    };
    json!({
        "shouldRun": should_run,
        "wantEchDirect": should_run,
        "wantTlsBridge": want_tls_bridge,
        "bypassVpn": bypass_vpn,
        "yielded": yielded
    })
}

/// Pure post-login WebView settle policy (`v1.1.72` `AndroidPostLoginSettlePolicy.kt`),
/// reusable across Android, HarmonyOS, and iOS `WKWebView`.
pub fn evaluate_post_login_settle(
    parked_elapsed_ms: i64,
    page_finished_elapsed_ms: Option<i64>,
    rt_rotated_while_parked: bool,
    session_still_matches: bool,
) -> Value {
    match crate::domains::session_auth::SessionAuthStateMachine::evaluate_post_login_settle_tick(
        parked_elapsed_ms,
        page_finished_elapsed_ms,
        rt_rotated_while_parked,
        session_still_matches,
    ) {
        crate::domains::session_auth::PostLoginSettleDecision::AbortSessionChanged => json!({
            "decision": "abort_session_changed",
            "reason": "session_changed"
        }),
        crate::domains::session_auth::PostLoginSettleDecision::Complete(reason) => json!({
            "decision": "complete",
            "reason": reason
        }),
        crate::domains::session_auth::PostLoginSettleDecision::Continue => json!({
            "decision": "continue",
            "reason": "settling"
        }),
    }
}

/// Chromium low-entropy Client Hints generator (`v1.1.73` `ClientHints.kt` GREASE algorithm).
/// Returns an empty JSON object for Safari/Firefox/WebKit UAs.
pub fn client_hints_from_ua(user_agent: Option<&str>, product_brand_override: Option<&str>) -> Value {
    let Some(ua) = user_agent.filter(|s| !s.trim().is_empty()) else {
        return json!({});
    };
    if !ua.contains("Chrome/") && !ua.contains("CriOS/") {
        return json!({});
    }
    let mut major_str: Option<String> = None;
    let mut search_from = 0usize;
    while search_from < ua.len() {
        let slice = &ua[search_from..];
        let next_chrome = slice.find("Chrome/").map(|i| (i, 7usize));
        let next_crios = slice.find("CriOS/").map(|i| (i, 6usize));
        let found = match (next_chrome, next_crios) {
            (Some(a), Some(b)) => Some(if a.0 <= b.0 { a } else { b }),
            (Some(a), None) => Some(a),
            (None, Some(b)) => Some(b),
            (None, None) => None,
        };
        let Some((rel, prefix_len)) = found else {
            break;
        };
        let after = &slice[rel + prefix_len..];
        let digits: String = after.chars().take_while(|c| c.is_ascii_digit()).collect();
        if !digits.is_empty() && after[digits.len()..].starts_with('.') {
            major_str = Some(digits);
            break;
        }
        search_from += rel + prefix_len;
    }
    let Some(major_str) = major_str else {
        return json!({});
    };
    let Ok(seed) = major_str.parse::<usize>() else {
        return json!({});
    };
    if seed < 89 {
        return json!({});
    }

    const GREASE_CHARS: [&str; 11] = [" ", "(", ":", "-", ".", "/", ")", ";", "=", "?", "_"];
    const GREASE_VERSIONS: [&str; 3] = ["8", "99", "24"];
    const BRAND_ORDERS: [[usize; 3]; 6] = [
        [0, 1, 2],
        [0, 2, 1],
        [1, 0, 2],
        [1, 2, 0],
        [2, 0, 1],
        [2, 1, 0],
    ];

    let c1 = GREASE_CHARS[seed % GREASE_CHARS.len()];
    let c2 = GREASE_CHARS[(seed + 1) % GREASE_CHARS.len()];
    let grease_brand = format!("Not{c1}A{c2}Brand");
    let grease_ver = GREASE_VERSIONS[seed % GREASE_VERSIONS.len()];

    let product_brand = product_brand_override
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| {
            if ua.contains("Edg/") || ua.contains("EdgA/") {
                "Microsoft Edge"
            } else if ua.contains("; wv)") || ua.contains(" wv)") {
                "Android WebView"
            } else {
                "Google Chrome"
            }
        });

    let pairs = [
        (grease_brand.as_str(), grease_ver),
        ("Chromium", major_str.as_str()),
        (product_brand, major_str.as_str()),
    ];
    let order = BRAND_ORDERS[seed % BRAND_ORDERS.len()];
    let sec_ch_ua = order
        .iter()
        .map(|&idx| format!("\"{}\";v=\"{}\"", pairs[idx].0, pairs[idx].1))
        .collect::<Vec<_>>()
        .join(", ");

    let lower_ua = ua.to_ascii_lowercase();
    let is_mobile = lower_ua.contains("mobile");
    let platform = if lower_ua.contains("android") {
        "Android"
    } else if lower_ua.contains("windows") {
        "Windows"
    } else if lower_ua.contains("macintosh") || lower_ua.contains("mac os x") {
        "macOS"
    } else if lower_ua.contains("iphone") || lower_ua.contains("ipad") {
        "iOS"
    } else {
        "Linux"
    };

    json!({
        "sec-ch-ua": sec_ch_ua,
        "sec-ch-ua-mobile": if is_mobile { "?1" } else { "?0" },
        "sec-ch-ua-platform": format!("\"{platform}\"")
    })
}

/// Pure deterministic network mode recommendation engine shared across Desktop, Android, HarmonyOS,
/// and iOS. Consumes privacy-safe two-path `/cdn-cgi/trace` probe metrics (no raw IPs) plus host
/// proxy/VPN/binding capabilities and returns an actionable recommendation (`ech_force_direct`,
/// `smart_auto`, or `system_default`) with Chinese user diagnosis and Windows restart detection.
pub fn recommend_network_mode(input: &Value) -> Value {
    let current_mode = parse_ech_routing_mode(
        input
            .get("currentMode")
            .and_then(Value::as_str)
            .unwrap_or("ech_force_direct"),
    );
    let has_sys_proxy = input
        .get("hasSysProxy")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let tun_active = input
        .get("tunActive")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let has_proxy_or_vpn = input
        .get("hasProxyOrVpn")
        .and_then(Value::as_bool)
        .unwrap_or(has_sys_proxy || tun_active);
    let can_bind_phys = input
        .get("canBindPhys")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let is_windows = input
        .get("isWindows")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let windows_pinned_port = input
        .get("windowsPinnedPort")
        .and_then(Value::as_u64)
        .unwrap_or(1);

    let direct = input.get("directEch").unwrap_or(&Value::Null);
    let system = input.get("systemRoute").unwrap_or(&Value::Null);

    let d_forum_ok = direct.get("forumOk").and_then(Value::as_bool).unwrap_or(false);
    let d_chl_ok = direct.get("challengeOk").and_then(Value::as_bool).unwrap_or(false);
    let d_both_ok = d_forum_ok && d_chl_ok;
    let d_ip_match = direct.get("egressIpMatch").and_then(Value::as_bool);
    let d_dual_stack = direct
        .get("dualStackMismatch")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let d_tls_reset = direct
        .get("forumTlsReset")
        .and_then(Value::as_bool)
        .unwrap_or(false)
        || direct
            .get("challengeTlsReset")
            .and_then(Value::as_bool)
            .unwrap_or(false);
    let d_rtt = direct.get("forumRttMs").and_then(Value::as_u64);
    let d_github_ok = direct.get("githubOk").and_then(Value::as_bool).unwrap_or(false);
    let d_consistent = d_both_ok && d_ip_match != Some(false) && !d_dual_stack;

    let s_forum_ok = system.get("forumOk").and_then(Value::as_bool).unwrap_or(false);
    let s_chl_ok = system.get("challengeOk").and_then(Value::as_bool).unwrap_or(false);
    let s_both_ok = s_forum_ok && s_chl_ok;
    let s_ip_match = system.get("egressIpMatch").and_then(Value::as_bool);
    let s_dual_stack = system
        .get("dualStackMismatch")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let s_tls_reset = system
        .get("forumTlsReset")
        .and_then(Value::as_bool)
        .unwrap_or(false)
        || system
            .get("challengeTlsReset")
            .and_then(Value::as_bool)
            .unwrap_or(false);
    let s_rtt = system.get("forumRttMs").and_then(Value::as_u64);
    let s_loc = system
        .get("forumLoc")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim()
        .to_ascii_uppercase();
    let s_github_ok = system.get("githubOk").and_then(Value::as_bool).unwrap_or(false);
    let s_egress_split = s_both_ok && (s_ip_match == Some(false) || s_dual_stack);
    let s_consistent = s_both_ok && !s_egress_split;

    let (recommended_mode, confidence, reason_code, title_zh, detail_zh, needs_proxy_global_rule) =
        if s_consistent && !has_proxy_or_vpn && !s_loc.is_empty() && s_loc != "CN" {
            (
                "system_default",
                "high",
                "overseas_native_direct",
                "推荐：跟随系统网络",
                "当前网络原生同出口直达论坛与验证码（海外/非受限网络），无需本地代理与 ECH，延迟最低。",
                false,
            )
        } else if s_egress_split || (has_proxy_or_vpn && s_forum_ok && !s_chl_ok) {
            if d_consistent && (!tun_active || can_bind_phys) {
                (
                    "ech_force_direct",
                    "high",
                    "proxy_split_bypass_with_ech",
                    "推荐：内部默认（内置直连）",
                    "检测到当前代理/VPN 分流导致论坛与 Cloudflare 验证码出口不一致（验证死循环根源），内置直连可同出口绕过。",
                    false,
                )
            } else {
                (
                    "smart_auto",
                    "high",
                    "proxy_split_requires_global_rule",
                    "推荐：代理优先（并调整代理规则）",
                    "检测到代理分流导致论坛与验证码出口不一致，且当前无法绕过代理直连。请将代理切为全局模式，或将 linux.do 与 challenges.cloudflare.com 放入同一策略组。",
                    true,
                )
            }
        } else if s_consistent && has_proxy_or_vpn && (!d_consistent || d_tls_reset || (!d_github_ok && s_github_ok)) {
            let detail = if d_tls_reset {
                "直连通道出现 TLS 连接重置（中间链路干扰），当前代理/VPN 可稳定同出口访问论坛与验证码，建议切换「代理优先」。"
            } else if !d_consistent {
                "直连通道当前受阻，而代理/VPN 可稳定同出口访问论坛与验证码，建议切换「代理优先」。"
            } else {
                "当前代理/VPN 可稳定同出口访问论坛、验证码与第三方登录（GitHub/OAuth），建议切换「代理优先」。"
            };
            (
                "smart_auto",
                "high",
                if d_tls_reset { "direct_tls_reset_use_proxy" } else { "proxy_clean_direct_blocked" },
                "推荐：代理优先",
                detail,
                false,
            )
        } else if !has_proxy_or_vpn && s_consistent && (!d_consistent || s_rtt.unwrap_or(u64::MAX) + 80 < d_rtt.unwrap_or(u64::MAX)) {
            (
                "system_default",
                "medium",
                "transparent_route_consistent",
                "推荐：跟随系统网络",
                "检测到当前网络（含透明软路由/无干扰线路）可同出口直达论坛与验证码，直接跟随系统网络更稳定且延迟更低。",
                false,
            )
        } else if d_consistent && (!s_both_ok || s_tls_reset) {
            (
                "ech_force_direct",
                "high",
                "domestic_direct_ech_clean",
                "推荐：内部默认（内置直连）",
                "系统默认连接论坛受阻，内置 DoH + ECH 实测论坛与验证码同出口畅通，推荐保持「内部默认」。",
                false,
            )
        } else if d_consistent && s_consistent {
            if has_proxy_or_vpn {
                (
                    "smart_auto",
                    "medium",
                    "both_clean_with_proxy",
                    "推荐：代理优先",
                    "检测到系统已开启代理/VPN 且出口一致，走代理可同时保障论坛、验证码与第三方登录稳定。",
                    false,
                )
            } else {
                (
                    "ech_force_direct",
                    "medium",
                    "both_clean_direct",
                    "推荐：内部默认（内置直连）",
                    "内置直连与系统网络均可连通，使用「内部默认」可固定同出口边缘节点，减少验证波动。",
                    false,
                )
            }
        } else if d_tls_reset && !s_both_ok {
            (
                if has_proxy_or_vpn { "smart_auto" } else { "system_default" },
                "medium",
                "direct_tls_reset_no_clean_path",
                "检测到 TLS 连接重置",
                "当前网络存在中间链路 TLS 重置（os error 104），直连与系统通道均不稳定。建议切换 Wi-Fi/蜂窝网络，或开启代理后选择「代理优先」。",
                has_proxy_or_vpn,
            )
        } else {
            (
                current_mode,
                "low",
                "both_paths_degraded",
                "当前两条通道均不稳定",
                "实测直连与系统路由均未能完整连通论坛与验证码，请检查本地网络或代理节点连通性后重试。",
                has_proxy_or_vpn,
            )
        };

    let restart_required =
        is_windows && windows_pinned_port == 0 && recommended_mode == "ech_force_direct";
    let mode_label = match recommended_mode {
        "smart_auto" => "代理优先",
        "system_default" => "跟随系统网络",
        _ => "内部默认",
    };
    let action_label_zh = if recommended_mode == current_mode {
        "当前已是推荐模式".to_string()
    } else if restart_required {
        format!("切换为「{mode_label}」（需重启生效）")
    } else {
        format!("一键切换为「{mode_label}」")
    };

    json!({
        "recommendedMode": recommended_mode,
        "recommendedLabel": mode_label,
        "currentMode": current_mode,
        "alreadyOptimal": recommended_mode == current_mode && !needs_proxy_global_rule,
        "confidence": confidence,
        "reasonCode": reason_code,
        "titleZh": title_zh,
        "detailZh": detail_zh,
        "actionLabelZh": action_label_zh,
        "restartRequired": restart_required,
        "needsProxyGlobalRule": needs_proxy_global_rule,
        "egressSplitDetected": s_egress_split || (d_both_ok && (d_ip_match == Some(false) || d_dual_stack)),
        "tlsResetDetected": d_tls_reset || s_tls_reset,
        "directEch": direct,
        "systemRoute": system
    })
}

