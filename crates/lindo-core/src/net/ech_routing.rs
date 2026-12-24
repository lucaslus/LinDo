// @contract
// Owned state:    FakeIpProbeHistoryState
// Inputs/Events:  Fake-IP/TUN probe tracking & smart bypass recommendations
// Forbidden:      performing OS-level proxy mutation directly in Rust core
// Log tag:        [net.ech_routing]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test routing_bdd

use crate::unified_net_guard::*;
use super::*;
use crate::stores::*;
use chrono::{DateTime, NaiveDateTime};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet, VecDeque};
use std::net::Ipv4Addr;
use std::sync::atomic::{AtomicU64, Ordering};
use crate::sync::SafeMutex as Mutex;
use std::sync::{Arc, OnceLock};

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

