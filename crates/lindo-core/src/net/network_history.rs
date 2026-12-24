// @contract
// Owned state:    NetworkHistoryState
// Inputs/Events:  record/prune/export/restore network history entries
// Forbidden:      unbounded growth or unredacted sensitive URLs
// Log tag:        [net.network_history]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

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

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NetworkHistoryEntryRecord {
    pub key: String,
    pub fake: bool,
    pub observed: i64,
    #[serde(default)]
    pub ech_success: Option<bool>,
}

impl NetworkHistoryEntryRecord {
    fn fresh(&self, at_ms: i64) -> bool {
        self.observed > 0
            && at_ms >= self.observed
            && (at_ms - self.observed) < NETWORK_HISTORY_TTL_MS
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct NetworkHistoryDiskStore {
    pub(super) app_build: i64,
    pub(super) salt: String,
    pub(super) entries: Vec<NetworkHistoryEntryRecord>,
}

#[derive(Debug, Clone)]
pub struct NetworkHistoryState {
    pub(super) store: NetworkHistoryDiskStore,
}

pub(super) fn is_hex64(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

pub(super) fn random_hex32() -> String {
    let bytes: [u8; 32] = rand::random();
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

impl NetworkHistoryState {
    pub fn from_raw(raw: Option<&str>, now_ms: i64, app_build: i64) -> Self {
        let parsed = raw
            .filter(|r| !r.is_empty() && r.len() < NETWORK_HISTORY_MAX_RAW_CHARS)
            .and_then(|r| serde_json::from_str::<NetworkHistoryDiskStore>(r).ok())
            .filter(|s| {
                s.app_build == app_build
                    && is_hex64(&s.salt)
                    && s.entries.len() <= NETWORK_HISTORY_MAX_ENTRIES
            });
        let store = match parsed {
            Some(mut s) => {
                s.entries
                    .retain(|e| is_hex64(&e.key) && e.fresh(now_ms));
                s
            }
            None => NetworkHistoryDiskStore {
                app_build,
                salt: random_hex32(),
                entries: Vec::new(),
            },
        };
        Self { store }
    }

    pub fn key(&self, identity: &str) -> String {
        let input = format!("{}{identity}", self.store.salt);
        format!("{:x}", Sha256::digest(input.as_bytes()))
    }

    pub fn hint(&self, key: &str, at_ms: i64) -> bool {
        self.store
            .entries
            .iter()
            .any(|e| e.key == key && e.fake && e.fresh(at_ms))
    }

    pub fn last_success(&self, key: &str) -> Option<bool> {
        self.store
            .entries
            .iter()
            .find(|e| e.key == key)
            .and_then(|e| e.ech_success)
    }

    pub fn record(&mut self, key: &str, fake: bool, at_ms: i64) -> Option<String> {
        let previous = self
            .store
            .entries
            .iter()
            .find(|e| e.key == key && e.fake == fake && e.fresh(at_ms))
            .cloned();
        if let Some(ref prev) = previous {
            if at_ms - prev.observed < NETWORK_HISTORY_WRITE_DEBOUNCE_MS {
                return None;
            }
        }
        let mut next = vec![NetworkHistoryEntryRecord {
            key: key.to_string(),
            fake,
            observed: at_ms,
            ech_success: previous.and_then(|p| p.ech_success),
        }];
        for e in &self.store.entries {
            if next.len() >= NETWORK_HISTORY_MAX_ENTRIES {
                break;
            }
            if e.key != key && e.fresh(at_ms) {
                next.push(e.clone());
            }
        }
        self.store.entries = next;
        serde_json::to_string(&self.store).ok()
    }

    pub fn success(&mut self, key: &str, ech: bool, at_ms: i64) -> Option<String> {
        let idx = self
            .store
            .entries
            .iter()
            .position(|e| e.key == key && e.fresh(at_ms))?;
        if self.store.entries[idx].ech_success == Some(ech) {
            return None;
        }
        self.store.entries[idx].ech_success = Some(ech);
        serde_json::to_string(&self.store).ok()
    }

    pub fn clear(&mut self) -> String {
        self.store = NetworkHistoryDiskStore {
            app_build: self.store.app_build,
            salt: random_hex32(),
            entries: Vec::new(),
        };
        String::new()
    }

    #[allow(clippy::too_many_arguments)]
    pub fn identity_android(
        wifi: Option<&str>,
        boot: Option<i32>,
        handle: i64,
        iface: Option<&str>,
        gateways: &[String],
        dns: &[String],
        private_dns: bool,
        private_server: Option<&str>,
    ) -> Option<String> {
        let clean_iface = iface.unwrap_or("");
        if dns.is_empty() || clean_iface.trim().is_empty() {
            return None;
        }
        let anchor = if let Some(w) = wifi.filter(|s| !s.trim().is_empty()) {
            format!("wifi:{w}")
        } else {
            let b = boot.filter(|&b| b >= 0)?;
            if handle != 0 {
                format!("connection:{b}:{handle}")
            } else {
                return None;
            }
        };
        let mut sorted_gw = gateways.to_vec();
        sorted_gw.sort();
        let gw_fmt = format!("[{}]", sorted_gw.join(", "));
        let dns_fmt = format!("[{}]", dns.join(", "));
        let ps_fmt = private_server.unwrap_or("null");
        Some(format!(
            "{anchor}|{clean_iface}|{gw_fmt}|{dns_fmt}|{private_dns}|{ps_fmt}"
        ))
    }

    pub fn identity_harmony(
        net_id: i64,
        iface: &str,
        gateways: &[String],
        dnses: &[String],
        domains: &str,
    ) -> Option<String> {
        let clean_iface = iface.trim();
        if clean_iface.is_empty() || dnses.is_empty() {
            return None;
        }
        let mut sorted_gw = gateways.to_vec();
        sorted_gw.sort();
        let mut sorted_dns = dnses.to_vec();
        sorted_dns.sort();
        Some(format!(
            "net:{net_id}|{clean_iface}|{}|{}|{}",
            sorted_gw.join(","),
            sorted_dns.join(","),
            domains.trim()
        ))
    }
}

pub fn build_api_webview_route_signature(
    ech_active: bool,
    ech_listen_port: i32,
    ech_bridge_port: i32,
    network_signature: &str,
) -> String {
    format!(
        "ech={ech_active}:port={ech_listen_port}:bridge={ech_bridge_port}:net={}",
        network_signature.trim()
    )
}

pub fn should_arm_long_resume_recycle(
    paused_at_ms: i64,
    paused_ms: i64,
    last_rebuild_at_ms: i64,
    now_ms: i64,
) -> bool {
    if paused_ms < LONG_PAUSE_RECYCLE_THRESHOLD_MS {
        return false;
    }
    if last_rebuild_at_ms > 0 {
        if paused_at_ms > 0 && last_rebuild_at_ms >= paused_at_ms {
            return false;
        }
        if now_ms - last_rebuild_at_ms < SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS {
            return false;
        }
    }
    true
}

pub fn should_skip_redundant_network_recycle(
    reason: &str,
    has_ready_healthy_webview: bool,
    current_route_signature: &str,
    last_built_route_signature: &str,
    last_rebuild_at_ms: i64,
    now_ms: i64,
) -> bool {
    if reason != "network_changed_recycle" && reason != "long_resume_recycle" {
        return false;
    }
    if !has_ready_healthy_webview {
        return false;
    }
    if current_route_signature.trim().is_empty()
        || current_route_signature != last_built_route_signature
    {
        return false;
    }
    last_rebuild_at_ms > 0 && (now_ms - last_rebuild_at_ms) < SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS
}

pub fn account_cookie_snapshot(raw: &str) -> String {
    raw.split(';')
        .map(str::trim)
        .filter(|part| {
            let val_t = part
                .strip_prefix("_t=")
                .or_else(|| part.strip_prefix("_forum_session="));
            val_t.is_some_and(|v| !v.trim().is_empty())
        })
        .collect::<Vec<_>>()
        .join("; ")
}

pub fn user_agent_changed(previous: Option<&str>, current: &str) -> bool {
    let old_ua = previous
        .and_then(|p| p.split_once('|'))
        .map(|(_, r)| r.trim())
        .unwrap_or("");
    let new_ua = current
        .split_once('|')
        .map(|(_, r)| r.trim())
        .unwrap_or("");
    !old_ua.is_empty() && !new_ua.is_empty() && old_ua != new_ua
}

pub fn session_cookies_for_restore(browser_cookies: &str, saved_cookies: &str) -> String {
    fn parse_ordered_pairs(raw: &str) -> Vec<(String, String)> {
        let mut out: Vec<(String, String)> = Vec::new();
        for part in raw.split(';') {
            let trimmed = part.trim();
            let Some((k_raw, v_raw)) = trimmed.split_once('=') else {
                continue;
            };
            let k = k_raw.trim();
            let v = v_raw.trim();
            if k.is_empty() {
                continue;
            }
            // An empty or placeholder duplicate must not shadow a rotated browser token.
            if k == "_t" && (v.is_empty() || v == "demo_session_token") {
                continue;
            }
            if let Some(existing) = out.iter_mut().find(|(ek, _)| ek == k) {
                existing.1 = v.to_string();
            } else {
                out.push((k.to_string(), v.to_string()));
            }
        }
        out
    }

    let mut live = parse_ordered_pairs(browser_cookies);
    let get_val = |pairs: &[(String, String)], key: &str| -> Option<String> {
        pairs.iter().find(|(k, _)| k == key).map(|(_, v)| v.clone())
    };
    let set_val = |pairs: &mut Vec<(String, String)>, key: &str, val: String| {
        if let Some(existing) = pairs.iter_mut().find(|(k, _)| k == key) {
            existing.1 = val;
        } else {
            pairs.push((key.to_string(), val));
        }
    };

    let live_t = get_val(&live, "_t");
    if live_t
        .as_deref()
        .is_none_or(|v| v.trim().is_empty() || v == "demo_session_token")
    {
        let saved = parse_ordered_pairs(saved_cookies);
        if let Some(token) = get_val(&saved, "_t")
            .filter(|t| !t.trim().is_empty() && t != "demo_session_token")
        {
            set_val(&mut live, "_t", token);
            if get_val(&live, "_forum_session")
                .as_deref()
                .is_none_or(|v| v.trim().is_empty())
            {
                if let Some(sess) =
                    get_val(&saved, "_forum_session").filter(|s| !s.trim().is_empty())
                {
                    set_val(&mut live, "_forum_session", sess);
                }
            }
        }
    }

    live.into_iter()
        .map(|(k, v)| format!("{k}={v}"))
        .collect::<Vec<_>>()
        .join("; ")
}

pub fn is_session_cookie_allowed_for_profile_migration(cookie_name: &str) -> bool {
    matches!(
        cookie_name.trim(),
        "_t" | "_forum_session" | "authentication_data"
    )
}

pub fn is_logout_exempt_from_session_recovery(method: &str, url: &str) -> bool {
    let upper = method.trim().to_ascii_uppercase();
    let lower_url = url.to_ascii_lowercase();
    (upper == "DELETE" && lower_url.contains("/session/"))
        || (upper == "POST" && lower_url.contains("/user-api-key/revoke"))
}

pub fn should_trigger_near_expiry_silent_refresh(
    age_secs: Option<i64>,
    active_fg_requests: i32,
    is_verifying: bool,
) -> bool {
    if active_fg_requests > 0 || is_verifying {
        return false;
    }
    age_secs.is_some_and(|a| a >= CF_NEAR_EXPIRY_SILENT_REFRESH_SECS)
}

pub fn compute_bridge_timeouts(is_read: bool, is_background: bool) -> Value {
    let (csrf_h, csrf_b, csrf_m, h, b, cap, native) = match (is_background, is_read) {
        (true, true) => (0i64, 0i64, 0i32, 7_500i64, 5_000i64, 13_000i64, 19_000i64),
        (true, false) => (3_500, 2_500, 1, 6_500, 4_500, 16_000, 22_000),
        (false, true) => (0, 0, 0, 10_000, 12_000, 22_500, 28_500),
        (false, false) => (4_000, 3_000, 2, 14_000, 10_000, 30_000, 36_000),
    };
    json!({
        "csrfHeaderTimeoutMs": csrf_h,
        "csrfBodyTimeoutMs": csrf_b,
        "csrfMaxAttempts": csrf_m,
        "headerTimeoutMs": h,
        "bodyTimeoutMs": b,
        "jsHardCapMs": cap,
        "nativeTimeoutMs": native
    })
}

pub fn sanitize_js_headers(
    headers: &serde_json::Map<String, Value>,
    has_session_cookie: bool,
    strip_discourse_present: bool,
) -> serde_json::Map<String, Value> {
    let mut out = serde_json::Map::new();
    for (k, v) in headers {
        let lower = k.trim().to_ascii_lowercase();
        if lower.is_empty() {
            continue;
        }
        if FORBIDDEN_JS_HEADERS.contains(&lower.as_str())
            || lower.starts_with("sec-")
            || lower.starts_with("proxy-")
        {
            continue;
        }
        if strip_discourse_present && lower == "discourse-present" {
            continue;
        }
        if lower == "discourse-logged-in" && !has_session_cookie {
            continue;
        }
        out.insert(k.clone(), v.clone());
    }
    out
}

pub fn apply_presence_headers(
    headers: &mut serde_json::Map<String, Value>,
    authenticated: bool,
    background: bool,
    foreground: bool,
    last_activity_ms: i64,
    now_ms: i64,
) {
    let has_bg_header = headers
        .get("Discourse-Background")
        .or_else(|| headers.get("discourse-background"))
        .and_then(Value::as_str)
        == Some("true");
    let silent = background || has_bg_header;
    if authenticated {
        headers.insert(
            "Discourse-Logged-In".to_string(),
            Value::String("true".to_string()),
        );
    }
    if silent {
        headers.insert(
            "Discourse-Background".to_string(),
            Value::String("true".to_string()),
        );
    } else if authenticated
        && foreground
        && last_activity_ms > 0
        && now_ms >= last_activity_ms
        && (now_ms - last_activity_ms) < 60_000
    {
        headers.insert(
            "Discourse-Present".to_string(),
            Value::String("true".to_string()),
        );
    }
}

// ============================================================================
// Pure Domain Stores: TopicLastViewedFloorStore & PinnedTopicsStore
// ============================================================================

