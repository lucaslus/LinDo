// @contract
// Owned state:    NetworkHistoryState
// Inputs/Events:  record/prune/export/restore network history entries
// Forbidden:      unbounded growth or unredacted sensitive URLs
// Log tag:        [net.network_history]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

use crate::unified_net_guard::*;
use super::*;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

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
    pub(crate) fn fresh(&self, at_ms: i64) -> bool {
        self.observed > 0
            && at_ms >= self.observed
            && (at_ms - self.observed) < NETWORK_HISTORY_TTL_MS
    }
}

/// Canonical 16-entry / 24h TTL / 60s write-debounce LRU network routing history core
/// shared by Mobile JSON-string storage (`NetworkHistoryState`) and Desktop atomic file
/// storage (`crate::network_memory::History`).
#[derive(Debug, Default, Clone)]
pub struct NetworkHistoryCore {
    pub(crate) entries: Vec<NetworkHistoryEntryRecord>,
}

impl NetworkHistoryCore {
    pub fn from_entries(entries: Vec<NetworkHistoryEntryRecord>, at_ms: i64) -> Self {
        let mut core = Self { entries };
        core.prune(at_ms);
        core.entries.truncate(NETWORK_HISTORY_MAX_ENTRIES);
        core
    }

    pub fn entries(&self) -> &[NetworkHistoryEntryRecord] {
        &self.entries
    }

    pub fn prune(&mut self, at_ms: i64) {
        self.entries
            .retain(|e| is_hex64(&e.key) && e.fresh(at_ms));
    }

    pub fn hint(&self, key: &str, at_ms: i64) -> bool {
        self.entries
            .iter()
            .any(|e| e.key == key && e.fake && e.fresh(at_ms))
    }

    pub fn last_success(&self, key: &str) -> Option<bool> {
        self.entries
            .iter()
            .find(|e| e.key == key)
            .and_then(|e| e.ech_success)
    }

    /// Returns `true` when mutated and caller should persist (skips redundant writes within 60s debounce).
    pub fn record(&mut self, key: &str, fake: bool, at_ms: i64) -> bool {
        let previous = self
            .entries
            .iter()
            .find(|e| e.key == key && e.fake == fake && e.fresh(at_ms))
            .cloned();
        if let Some(ref prev) = previous {
            if at_ms - prev.observed < NETWORK_HISTORY_WRITE_DEBOUNCE_MS {
                return false;
            }
        }
        let mut next = vec![NetworkHistoryEntryRecord {
            key: key.to_string(),
            fake,
            observed: at_ms,
            ech_success: previous.and_then(|p| p.ech_success),
        }];
        for e in &self.entries {
            if next.len() >= NETWORK_HISTORY_MAX_ENTRIES {
                break;
            }
            if e.key != key && e.fresh(at_ms) {
                next.push(e.clone());
            }
        }
        self.entries = next;
        true
    }

    /// Returns `true` when `ech_success` changed on a fresh entry and caller should persist.
    pub fn success(&mut self, key: &str, ech: bool, at_ms: i64) -> bool {
        let Some(idx) = self
            .entries
            .iter()
            .position(|e| e.key == key && e.fresh(at_ms))
        else {
            return false;
        };
        if self.entries[idx].ech_success == Some(ech) {
            return false;
        }
        self.entries[idx].ech_success = Some(ech);
        true
    }

    pub fn clear(&mut self) {
        self.entries.clear();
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
    pub(super) app_build: i64,
    pub(super) salt: String,
    pub(super) core: NetworkHistoryCore,
}

pub(crate) fn is_hex64(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

pub(super) fn random_hex32() -> String {
    let bytes: [u8; 32] = rand::random();
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

impl NetworkHistoryState {
    fn to_json_string(&self) -> Option<String> {
        let disk = NetworkHistoryDiskStore {
            app_build: self.app_build,
            salt: self.salt.clone(),
            entries: self.core.entries.clone(),
        };
        serde_json::to_string(&disk).ok()
    }

    pub fn from_raw(raw: Option<&str>, now_ms: i64, app_build: i64) -> Self {
        let parsed = raw
            .filter(|r| !r.is_empty() && r.len() < NETWORK_HISTORY_MAX_RAW_CHARS)
            .and_then(|r| serde_json::from_str::<NetworkHistoryDiskStore>(r).ok())
            .filter(|s| {
                s.app_build == app_build
                    && is_hex64(&s.salt)
                    && s.entries.len() <= NETWORK_HISTORY_MAX_ENTRIES
            });
        match parsed {
            Some(s) => Self {
                app_build: s.app_build,
                salt: s.salt,
                core: NetworkHistoryCore::from_entries(s.entries, now_ms),
            },
            None => Self {
                app_build,
                salt: random_hex32(),
                core: NetworkHistoryCore::default(),
            },
        }
    }

    pub fn key(&self, identity: &str) -> String {
        let input = format!("{}{identity}", self.salt);
        format!("{:x}", Sha256::digest(input.as_bytes()))
    }

    pub fn hint(&self, key: &str, at_ms: i64) -> bool {
        self.core.hint(key, at_ms)
    }

    pub fn last_success(&self, key: &str) -> Option<bool> {
        self.core.last_success(key)
    }

    pub fn record(&mut self, key: &str, fake: bool, at_ms: i64) -> Option<String> {
        self.core
            .record(key, fake, at_ms)
            .then(|| self.to_json_string())
            .flatten()
    }

    pub fn success(&mut self, key: &str, ech: bool, at_ms: i64) -> Option<String> {
        self.core
            .success(key, ech, at_ms)
            .then(|| self.to_json_string())
            .flatten()
    }

    pub fn clear(&mut self) -> String {
        self.salt = random_hex32();
        self.core.clear();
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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BridgeTimeoutSpec {
    pub fetch_timeout_ms: u64,
    pub csrf_timeout_ms: u64,
    pub retry_fetch_timeout_ms: u64,
    pub js_hard_cap_ms: u64,
    pub rust_ipc_timeout_secs: u64,
}

// Creating a post is user initiated and cannot be replayed on a lost response.
pub const POST_CREATION_TIMEOUTS: BridgeTimeoutSpec = BridgeTimeoutSpec {
    fetch_timeout_ms: 25_000,
    csrf_timeout_ms: 8_000,
    retry_fetch_timeout_ms: 0,
    js_hard_cap_ms: 34_000,
    rust_ipc_timeout_secs: 40,
};

// First-time Discourse AI summarization can take up to 35s to stream/generate server-side.
// Invariants: js_hard_cap_ms (45s) > csrf_timeout_ms (8s) + fetch_timeout_ms (35s) = 43s,
// and rust_ipc_timeout_secs (52s) >= js_hard_cap_ms (45s) + 5s.
pub const AI_SUMMARY_TIMEOUTS: BridgeTimeoutSpec = BridgeTimeoutSpec {
    fetch_timeout_ms: 35_000,
    csrf_timeout_ms: 8_000,
    retry_fetch_timeout_ms: 0,
    js_hard_cap_ms: 45_000,
    rust_ipc_timeout_secs: 52,
};

/// Single authoritative timeout budget matrix shared across JS `fetch()` / `AbortSignal`,
/// JS outer hard-cap, and native/Rust IPC timeouts.
/// Invariant: `rust_ipc_timeout_secs * 1000 >= js_hard_cap_ms + 5_000` and
/// `js_hard_cap_ms >= fetch_timeout_ms + csrf_timeout_ms` across ALL lanes!
pub fn compute_bridge_timeouts_spec(
    is_read: bool,
    is_background: bool,
    is_timings: bool,
) -> BridgeTimeoutSpec {
    if is_timings {
        return BridgeTimeoutSpec {
            fetch_timeout_ms: 6_000,
            csrf_timeout_ms: 5_000,
            retry_fetch_timeout_ms: 5_000,
            js_hard_cap_ms: 12_000,
            rust_ipc_timeout_secs: 18,
        };
    }
    match (is_read, is_background) {
        (true, true) => BridgeTimeoutSpec {
            fetch_timeout_ms: 9_000,
            csrf_timeout_ms: 0,
            retry_fetch_timeout_ms: 7_000,
            js_hard_cap_ms: 11_000,
            rust_ipc_timeout_secs: 17,
        },
        (false, true) => BridgeTimeoutSpec {
            fetch_timeout_ms: 10_000,
            csrf_timeout_ms: 6_000,
            retry_fetch_timeout_ms: 8_000,
            js_hard_cap_ms: 17_000,
            rust_ipc_timeout_secs: 23,
        },
        (true, false) => BridgeTimeoutSpec {
            fetch_timeout_ms: 12_000,
            csrf_timeout_ms: 0,
            retry_fetch_timeout_ms: 10_000,
            js_hard_cap_ms: 22_000,
            rust_ipc_timeout_secs: 28,
        },
        (false, false) => BridgeTimeoutSpec {
            fetch_timeout_ms: 15_000,
            csrf_timeout_ms: 8_000,
            retry_fetch_timeout_ms: 12_000,
            js_hard_cap_ms: 30_000,
            rust_ipc_timeout_secs: 36,
        },
    }
}

/// FFI JSON projection derived directly from the single canonical [`compute_bridge_timeouts_spec`] matrix,
/// preserving cellular-safe header/body split budgets (`bodyTimeoutMs >= 4.5s`) while remaining strictly
/// anchored to `jsHardCapMs` and `nativeTimeoutMs` (`nativeTimeoutMs >= jsHardCapMs + 5_000`).
pub fn compute_bridge_timeouts(is_read: bool, is_background: bool) -> Value {
    let spec = compute_bridge_timeouts_spec(is_read, is_background, false);
    let (csrf_h, csrf_b, csrf_m, header_ms, body_ms, cap_ms, native_ms) =
        match (is_background, is_read) {
            (true, true) => (
                0i64,
                0i64,
                0i32,
                7_500i64,
                5_000i64,
                spec.js_hard_cap_ms.max(13_000) as i64,
                (spec.rust_ipc_timeout_secs * 1_000).max(19_000) as i64,
            ),
            (true, false) => (
                3_500i64,
                (spec.csrf_timeout_ms as i64 - 3_500).max(2_500),
                1i32,
                6_500i64,
                4_500i64,
                spec.js_hard_cap_ms as i64,
                (spec.rust_ipc_timeout_secs * 1_000) as i64,
            ),
            (false, true) => (
                0i64,
                0i64,
                0i32,
                10_000i64,
                12_000i64,
                spec.js_hard_cap_ms.max(22_500) as i64,
                (spec.rust_ipc_timeout_secs * 1_000).max(28_500) as i64,
            ),
            (false, false) => (
                4_000i64,
                (spec.csrf_timeout_ms as i64 - 4_000).max(3_000),
                2i32,
                12_000i64,
                10_000i64,
                spec.js_hard_cap_ms as i64,
                (spec.rust_ipc_timeout_secs * 1_000) as i64,
            ),
        };
    json!({
        "csrfHeaderTimeoutMs": csrf_h,
        "csrfBodyTimeoutMs": csrf_b,
        "csrfMaxAttempts": csrf_m,
        "headerTimeoutMs": header_ms,
        "bodyTimeoutMs": body_ms,
        "fetchTimeoutMs": spec.fetch_timeout_ms,
        "csrfTimeoutMs": spec.csrf_timeout_ms,
        "retryFetchTimeoutMs": spec.retry_fetch_timeout_ms,
        "jsHardCapMs": cap_ms,
        "nativeTimeoutMs": native_ms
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

