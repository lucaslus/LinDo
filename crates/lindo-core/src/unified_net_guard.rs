use chrono::{DateTime, NaiveDateTime};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet, VecDeque};
use std::net::Ipv4Addr;
use std::sync::atomic::{AtomicU64, Ordering};
use crate::sync::SafeMutex as Mutex;
use std::sync::{Arc, OnceLock};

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

pub const SILENT_FOREGROUND_BUDGET_MS: i64 = 8_000;
pub const SILENT_PREWARM_BUDGET_MS: i64 = 20_000;
pub const SILENT_USER_DISMISS_SNOOZE_MS: i64 = 180_000;
pub const SILENT_ACTIVE_TYPING_GUARD_MS: i64 = 2_500;

pub const POST_CHALLENGE_SETTLE_WINDOW_MS: i64 = 1_250;
pub const POST_CHALLENGE_SETTLE_MAX_BUDGET_MS: i64 = 2_500;
pub const POST_CHALLENGE_SETTLE_404_BUDGET_MS: i64 = 8_000;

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

const CHALLENGE_MARKERS: &[&str] = &[
    "_cf_chl_opt",
    "__cf_chl_tk",
    "cf-chl-bypass",
    "cdn-cgi/challenge-platform",
    "challenges.cloudflare.com",
    "id=\"challenge-running\"",
    "id=\"challenge-stage\"",
    "class=\"cf-turnstile\"",
    "<title>just a moment",
    "<title>请稍候",
    "<title>attention required",
    "enable javascript and cookies to continue",
];

const LOCAL_GATEWAY_502_PREFIXES: &[&str] = &[
    "DoH unavailable and OS DNS failed for ",
    "DoH unavailable under bypass_vpn for ",
    "OS DNS yielded no clean public addresses for ",
    "upstream boringssl connect ",
    "upstream boringssl ECH rejected for ",
    "upstream tcp connect ",
    "upstream tls handshake timeout for ",
    "upstream ECH connect exhausted retries for ",
    "pooled h2 send ",
    "h2 coalesced send ",
    "h2 handshake: ",
    "h2 sender ready: ",
    "h2 send",
    "http1 handshake: ",
    "http1 ready: ",
    "http1 send",
    "system bridge ",
    "system h2 ",
    "system http1 ",
];

const LOCAL_GATEWAY_502_NEEDS_EXTERNAL_ROTATE_PREFIXES: &[&str] = &[
    "DoH unavailable and OS DNS failed for ",
    "DoH unavailable under bypass_vpn for ",
    "OS DNS yielded no clean public addresses for ",
    "pooled h2 send ",
    "h2 coalesced send ",
    "h2 send timeout",
    "http1 send timeout",
];

const FORBIDDEN_JS_HEADERS: &[&str] = &[
    "accept-charset",
    "accept-encoding",
    "access-control-request-headers",
    "access-control-request-method",
    "connection",
    "content-length",
    "cookie",
    "cookie2",
    "date",
    "dnt",
    "expect",
    "host",
    "keep-alive",
    "origin",
    "referer",
    "te",
    "trailer",
    "transfer-encoding",
    "upgrade",
    "upgrade-insecure-requests",
    "user-agent",
    "via",
];

// ============================================================================
// Pure Network & Challenge Classifiers
// ============================================================================

fn contains_challenge_title(lower: &str) -> bool {
    let mut pos = 0usize;
    while let Some(rel) = lower[pos..].find("<title>") {
        let after = lower[pos + rel + "<title>".len()..].trim_start();
        if after.starts_with("just a moment")
            || after.starts_with("请稍候")
            || after.starts_with("attention required")
            || after.starts_with("security check")
        {
            return true;
        }
        pos += rel + "<title>".len();
    }
    false
}

pub fn looks_like_cloudflare_challenge(raw_body: &str) -> bool {
    if raw_body.trim().is_empty() {
        return false;
    }
    if raw_body.starts_with(CF_MITIGATED_CHALLENGE_PREFIX) {
        return true;
    }
    let trimmed = raw_body.trim_start();
    if trimmed.starts_with('{') || trimmed.starts_with('[') {
        return false;
    }
    let sample: String = trimmed.chars().take(4096).collect();
    let lower = sample.to_ascii_lowercase();
    CHALLENGE_MARKERS.iter().any(|m| lower.contains(m))
        || (lower.contains("请稍候") && lower.contains("cloudflare"))
        || contains_challenge_title(&lower)
}

pub fn is_bridge_cloudflare_challenge(status: i32, body: &str, cf_mitigated: &str) -> bool {
    let trimmed = body.trim();
    let starts_with_json = trimmed.starts_with('{') || trimmed.starts_with('[');
    let has_cf_mitigated = cf_mitigated.to_ascii_lowercase().contains("challenge");
    if starts_with_json && !has_cf_mitigated {
        return false;
    }
    let eligible_status =
        status == 200 || status == 403 || status == 429 || (500..=599).contains(&status);
    if has_cf_mitigated {
        return eligible_status;
    }
    let sample: String = body.chars().take(4096).collect();
    let lower = sample.to_ascii_lowercase();
    let explicit_marker = lower.contains("cf-turnstile")
        || lower.contains("challenges.cloudflare.com")
        || lower.contains("cdn-cgi/challenge-platform")
        || lower.contains("_cf_chl_opt")
        || lower.contains("id=\"challenge-running\"")
        || lower.contains("id=\"challenge-stage\"")
        || lower.contains("enable javascript and cookies to continue");
    if (lower.contains("cf-error-details") || lower.contains("something went wrong"))
        && !explicit_marker
    {
        return false;
    }
    if eligible_status && !starts_with_json {
        return explicit_marker || contains_challenge_title(&lower);
    }
    false
}

pub fn is_local_gateway_transport_failure_502(status: i32, raw_body: &str) -> bool {
    if status != 502 {
        return false;
    }
    let trimmed = raw_body.trim_start();
    if trimmed.is_empty()
        || trimmed.starts_with('<')
        || trimmed.starts_with('{')
        || trimmed.starts_with('[')
    {
        return false;
    }
    LOCAL_GATEWAY_502_PREFIXES
        .iter()
        .any(|prefix| trimmed.starts_with(prefix))
}

pub fn requires_external_sticky_rotate_for_local_502(status: i32, raw_body: &str) -> bool {
    if !is_local_gateway_transport_failure_502(status, raw_body) {
        return false;
    }
    let trimmed = raw_body.trim_start();
    LOCAL_GATEWAY_502_NEEDS_EXTERNAL_ROTATE_PREFIXES
        .iter()
        .any(|prefix| trimmed.starts_with(prefix))
}

pub fn is_passive_background_poll_url(method: &str, url: &str) -> bool {
    let trimmed = url.trim();
    let without_origin = if let Some(rest) = trimmed.strip_prefix("https://linux.do/") {
        rest
    } else if let Some(rest) = trimmed.strip_prefix('/') {
        rest
    } else {
        trimmed
    };
    let clean_path = without_origin
        .split('?')
        .next()
        .unwrap_or("")
        .split('#')
        .next()
        .unwrap_or("");
    let upper = method.trim().to_ascii_uppercase();
    if upper == "POST" {
        return clean_path == "topics/timings"
            || clean_path == "drafts.json"
            || clean_path.starts_with("message-bus/");
    }
    if upper == "GET" {
        if matches!(
            clean_path,
            "latest.json"
                | "hot.json"
                | "new.json"
                | "unread.json"
                | "top.json"
                | "read.json"
                | "session/current.json"
                | "site.json"
                | "notifications.json"
                | "chat/api/me/channels"
                | "chat/api/me/channels.json"
        ) {
            return true;
        }
        return clean_path.starts_with("t/") && clean_path.ends_with("/posts.json");
    }
    false
}

pub fn is_transient_transport_failure(status: i32, body: &str) -> bool {
    if matches!(status, 502..=504) {
        return true;
    }
    if status == 0 {
        if body.contains("[BRIDGE_DIAG:native_cancelled]")
            || body.contains("[BRIDGE_DIAG:app_paused]")
            || body.contains("[BRIDGE_DIAG:logout]")
            || body.contains("[BRIDGE_DIAG:switch_account]")
            || body.contains("[BRIDGE_DIAG:add_account]")
        {
            return false;
        }
        return true;
    }
    false
}

pub fn is_valid_linux_do_document_url(url: &str) -> bool {
    let clean = url.trim().to_ascii_lowercase();
    clean == "https://linux.do" || clean.starts_with("https://linux.do/")
}

pub fn is_critical_challenge_widget_subresource_failure(
    host: &str,
    description: &str,
    error_code: i32,
) -> bool {
    is_critical_challenge_widget_subresource_failure_with_path(
        host,
        description,
        "",
        Some(error_code),
    )
}

pub fn is_critical_challenge_widget_subresource_failure_with_path(
    host: &str,
    description: &str,
    path: &str,
    error_code: Option<i32>,
) -> bool {
    is_critical_challenge_widget_subresource_failure_for_platform(
        host,
        description,
        path,
        error_code,
        false,
    )
}

pub fn is_critical_challenge_widget_subresource_failure_for_platform(
    host: &str,
    description: &str,
    path: &str,
    error_code: Option<i32>,
    is_chromium_net_error: bool,
) -> bool {
    let clean = host.trim().to_ascii_lowercase();
    let clean = clean.trim_end_matches('.');
    if clean.is_empty() {
        return false;
    }
    let is_challenge_widget_host = clean == "challenges.cloudflare.com"
        || clean.ends_with(".challenges.cloudflare.com")
        || clean == "hcaptcha.com"
        || clean.ends_with(".hcaptcha.com")
        || clean == "recaptcha.net"
        || clean.ends_with(".recaptcha.net");
    if !is_challenge_widget_host {
        return false;
    }
    let desc = description.trim();
    let desc_upper = desc.to_ascii_uppercase();
    if (is_chromium_net_error && error_code == Some(-3))
        || desc_upper.contains("ERR_ABORTED")
        || desc_upper.contains("ERR_BLOCKED_BY_ORB")
    {
        return false;
    }
    let clean_path = path.trim().to_ascii_lowercase();
    // Cloudflare Turnstile's internal flow-orchestrator (/fo/), PAT (/pat/), and beacon (/rcv/, /b/)
    // sub-probes routinely cancel/supersede in-flight XHRs with Chromium ERROR_UNKNOWN (-1) / net::ERR_FAILED.
    if clean_path.contains("/cdn-cgi/challenge-platform/")
        && (clean_path.contains("/fo/") || clean_path.contains("/pat/"))
    {
        return false;
    }
    if matches!(error_code, None | Some(-1))
        && desc.eq_ignore_ascii_case("net::ERR_FAILED")
        && !clean_path.contains("/turnstile/")
    {
        return false;
    }
    true
}

pub fn is_challenge_frame_page_looping_console_message(message: &str) -> bool {
    let lower = message.trim().to_ascii_lowercase();
    !lower.is_empty()
        && lower.contains("/cdn-cgi/challenge-platform/")
        && lower.contains("page-looping")
}

pub fn is_verification_challenge_looping(
    challenge_responses: i32,
    elapsed_since_first_challenge_ms: i64,
) -> bool {
    challenge_responses >= CHALLENGE_LOOP_IMMEDIATE_RESPONSES
        || (challenge_responses >= CHALLENGE_LOOP_MIN_RESPONSES
            && elapsed_since_first_challenge_ms >= CHALLENGE_LOOP_MIN_ELAPSED_MS)
}

pub fn can_offer_force_direct_recovery(
    current_mode: &str,
    ech_supported: bool,
    ech_active: bool,
    vpn_lockdown_yielded: bool,
    has_ipv4_route: bool,
    last_error: &str,
) -> bool {
    let clean_mode = parse_ech_routing_mode(current_mode);
    clean_mode != "ech_force_direct"
        && ech_supported
        && !ech_active
        && !vpn_lockdown_yielded
        && has_ipv4_route
        && !last_error.to_ascii_lowercase().contains("native library")
}

pub fn can_offer_smart_auto_recovery(
    current_mode: &str,
    ech_supported: bool,
    ech_active: bool,
    vpn_or_proxy_active: bool,
    has_ipv4_route: bool,
    last_error: &str,
) -> bool {
    current_mode == "system_default"
        && ech_supported
        && !ech_active
        && !vpn_or_proxy_active
        && has_ipv4_route
        && !last_error.to_ascii_lowercase().contains("native library")
}

// ============================================================================
// 4-Source Retry-After Parser & Foreground Challenge-429 Helpers
// ============================================================================

fn parse_http_or_iso_epoch_sec(raw: &str) -> Option<i64> {
    if let Ok(dt) = DateTime::parse_from_rfc2822(raw) {
        return Some(dt.timestamp());
    }
    if let Ok(dt) = DateTime::parse_from_rfc3339(raw) {
        return Some(dt.timestamp());
    }
    // Minute-precision ISO-8601 without seconds ONLY when carrying an explicit timezone
    // (e.g. `2026-12-22T10:30Z`, `2026-12-22T10:30+08:00`, `2026-12-22T10:30+0800`).
    // Timezone-less ISO timestamps return `None` so callers fall back to `X-RateLimit-Reset`
    // rather than inventing an up-to-8h UTC offset mismatch.
    if raw.len() >= 16 && raw.is_ascii() {
        let bytes = raw.as_bytes();
        if bytes[4] == b'-'
            && bytes[7] == b'-'
            && (bytes[10] == b'T' || bytes[10] == b't' || bytes[10] == b' ')
            && bytes[13] == b':'
            && bytes.get(16).is_none_or(|&b| b != b':')
        {
            let tail = raw[16..].trim();
            if tail.is_empty() {
                return None;
            }
            let norm_tz = if tail.len() == 5
                && (tail.starts_with('+') || tail.starts_with('-'))
                && tail[1..].bytes().all(|b| b.is_ascii_digit())
            {
                format!("{}:{}", &tail[..3], &tail[3..])
            } else if tail.eq_ignore_ascii_case("z")
                || tail.eq_ignore_ascii_case("gmt")
                || tail.eq_ignore_ascii_case("utc")
            {
                "Z".to_string()
            } else {
                tail.to_string()
            };
            let normalized = format!("{}T{}:00{}", &raw[..10], &raw[11..16], norm_tz);
            if let Ok(dt) = DateTime::parse_from_rfc3339(&normalized) {
                return Some(dt.timestamp());
            }
        }
    }
    if let Some(clean_gmt) = raw.strip_suffix(" GMT").or_else(|| raw.strip_suffix(" UTC")) {
        for fmt in [
            "%a, %d %b %Y %H:%M:%S",
            "%A, %d-%b-%y %H:%M:%S",
            "%a %b %d %Y %H:%M:%S",
            "%d %b %Y %H:%M:%S",
            "%Y-%m-%d %H:%M:%S",
            "%Y-%m-%d %H:%M",
        ] {
            if let Ok(ndt) = NaiveDateTime::parse_from_str(clean_gmt, fmt) {
                return Some(ndt.and_utc().timestamp());
            }
        }
    }
    // RFC 9110 §5.6.7 ANSI C `asctime()` HTTP-date format (always GMT in HTTP headers).
    for fmt in ["%a %b %e %H:%M:%S %Y", "%a %b %d %Y %H:%M:%S"] {
        if let Ok(ndt) = NaiveDateTime::parse_from_str(raw, fmt) {
            return Some(ndt.and_utc().timestamp());
        }
    }
    None
}

fn parse_cn_wait_secs(body: &str) -> Option<i64> {
    let prefixes = ["等待", "请稍候", "再试", "间隔"];
    let mut best_match: Option<(usize, i64)> = None;
    for prefix in prefixes {
        let mut idx = 0usize;
        while let Some(rel) = body[idx..].find(prefix) {
            let match_start = idx + rel;
            let after_prefix = body[match_start + prefix.len()..].trim_start();
            let digit_len = after_prefix
                .bytes()
                .take_while(|b| b.is_ascii_digit())
                .count();
            if digit_len > 0 {
                if let Ok(n) = after_prefix[..digit_len].parse::<i64>() {
                    if n > 0 {
                        let unit_str = after_prefix[digit_len..].trim_start();
                        let secs = if unit_str.starts_with("天") {
                            Some(n.saturating_mul(86_400))
                        } else if unit_str.starts_with("小时") {
                            Some(n.saturating_mul(3_600))
                        } else if unit_str.starts_with("分钟") || unit_str.starts_with("分") {
                            Some(n.saturating_mul(60))
                        } else if unit_str.starts_with("秒") {
                            Some(n)
                        } else {
                            None
                        };
                        if let Some(s) = secs {
                            let clamped = s.clamp(1, MAX_RETRY_AFTER_SECS);
                            if best_match.is_none_or(|(pos, _)| match_start < pos) {
                                best_match = Some((match_start, clamped));
                            }
                            break;
                        }
                    }
                }
            }
            idx = match_start + prefix.len();
        }
    }

    // Reverse pattern: <digits> <unit> [后|之后] (再试|重试) — compare start offset with prefix match
    for (byte_idx, ch) in body.char_indices() {
        if best_match.is_some_and(|(pos, _)| byte_idx >= pos) {
            break;
        }
        if !ch.is_ascii_digit() {
            continue;
        }
        if byte_idx > 0
            && body[..byte_idx]
                .chars()
                .next_back()
                .is_some_and(|c| c.is_ascii_digit())
        {
            continue;
        }
        let slice = &body[byte_idx..];
        let digit_len = slice.bytes().take_while(|b| b.is_ascii_digit()).count();
        let Ok(n) = slice[..digit_len].parse::<i64>() else {
            continue;
        };
        if n <= 0 {
            continue;
        }
        let after_num = slice[digit_len..].trim_start();
        let (mult, unit_len) = if after_num.starts_with("天") {
            (86_400i64, "天".len())
        } else if after_num.starts_with("小时") {
            (3_600, "小时".len())
        } else if after_num.starts_with("分钟") {
            (60, "分钟".len())
        } else if after_num.starts_with("分") {
            (60, "分".len())
        } else if after_num.starts_with("秒") {
            (1, "秒".len())
        } else {
            continue;
        };
        let after_unit = after_num[unit_len..].trim_start();
        let after_post = after_unit
            .strip_prefix("之后")
            .or_else(|| after_unit.strip_prefix("后"))
            .unwrap_or(after_unit)
            .trim_start();
        if after_post.starts_with("再试") || after_post.starts_with("重试") {
            let clamped = n.saturating_mul(mult).clamp(1, MAX_RETRY_AFTER_SECS);
            if best_match.is_none_or(|(pos, _)| byte_idx < pos) {
                best_match = Some((byte_idx, clamped));
            }
            break;
        }
    }
    best_match.map(|(_, secs)| secs)
}

fn parse_en_wait_secs(body: &str) -> Option<i64> {
    let lower = body.to_ascii_lowercase();
    let prefixes = ["wait", "try again in", "retry in", "again in"];
    let mut best_match: Option<(usize, i64)> = None;
    for prefix in prefixes {
        let mut idx = 0usize;
        while let Some(rel) = lower[idx..].find(prefix) {
            let match_start = idx + rel;
            let after_pos = match_start + prefix.len();
            let rest = &lower[after_pos..];
            let ws_len = rest.bytes().take_while(|b| b.is_ascii_whitespace()).count();
            if ws_len > 0 {
                let after_ws = &rest[ws_len..];
                let digit_len = after_ws.bytes().take_while(|b| b.is_ascii_digit()).count();
                if digit_len > 0 {
                    if let Ok(n) = after_ws[..digit_len].parse::<i64>() {
                        if n > 0 {
                            let unit = after_ws[digit_len..].trim_start();
                            let secs = if unit.starts_with("day") {
                                Some(n.saturating_mul(86_400))
                            } else if unit.starts_with("hour") || unit.starts_with("hr") {
                                Some(n.saturating_mul(3_600))
                            } else if unit.starts_with("min") {
                                Some(n.saturating_mul(60))
                            } else if unit.starts_with("sec") {
                                Some(n)
                            } else {
                                None
                            };
                            if let Some(s) = secs {
                                let clamped = s.clamp(1, MAX_RETRY_AFTER_SECS);
                                if best_match.is_none_or(|(pos, _)| match_start < pos) {
                                    best_match = Some((match_start, clamped));
                                }
                                break;
                            }
                        }
                    }
                }
            }
            idx = after_pos;
        }
    }
    best_match.map(|(_, s)| s)
}

pub fn server_retry_after_ms(
    retry_after_header: Option<&str>,
    rate_limit_reset_header: Option<&str>,
    body_text: Option<&str>,
    now_ms: i64,
) -> Option<i64> {
    let now_sec = now_ms.div_euclid(1_000);

    // 1. Retry-After header (seconds, RFC-7231/1123 HTTP-Date, or ISO-8601/RFC-3339)
    let ra = retry_after_header.unwrap_or("").trim();
    if !ra.is_empty() {
        let secs_opt = if let Ok(s) = ra.parse::<i64>() {
            Some(s)
        } else {
            parse_http_or_iso_epoch_sec(ra).map(|target| target - now_sec)
        };
        if let Some(secs) = secs_opt {
            if secs > 0 {
                return Some(secs.min(MAX_RETRY_AFTER_SECS) * 1_000);
            }
        }
    }

    // 2. X-RateLimit-Reset header (Unix epoch seconds/milliseconds or delta seconds)
    let rl = rate_limit_reset_header.unwrap_or("").trim();
    if !rl.is_empty() {
        if let Ok(raw) = rl.parse::<i64>() {
            let secs = if raw > 1_000_000_000_000 {
                if raw > now_ms {
                    (raw - now_ms + 999).div_euclid(1_000)
                } else {
                    0
                }
            } else if raw > 1_000_000_000 {
                raw - now_sec
            } else {
                raw
            };
            if secs > 0 {
                return Some(secs.clamp(1, MAX_RETRY_AFTER_SECS) * 1_000);
            }
        }
    }

    // 3. Discourse JSON extras.wait_seconds / extras.time_left
    let body = body_text.unwrap_or("");
    let trimmed = body.trim();
    if !trimmed.is_empty() {
        if trimmed.starts_with('{') {
            if let Ok(val) = serde_json::from_str::<Value>(trimmed) {
                let extras = val.get("extras").and_then(Value::as_object).or_else(|| val.as_object());
                if let Some(obj) = extras {
                    for key in ["wait_seconds", "time_left"] {
                        let parsed = match obj.get(key) {
                            Some(Value::Number(num)) => num.as_f64(),
                            Some(Value::String(s)) => s.trim().parse::<f64>().ok(),
                            _ => None,
                        };
                        if let Some(sec) = parsed {
                            if sec.is_finite() && sec > 0.0 {
                                return Some((sec.min(MAX_RETRY_AFTER_SECS as f64).ceil() as i64) * 1_000);
                            }
                        }
                    }
                }
            }
        }

        // 4. CN / EN text wait hints
        if let Some(secs) = parse_cn_wait_secs(trimmed) {
            return Some(secs * 1_000);
        }
        if let Some(secs) = parse_en_wait_secs(trimmed) {
            return Some(secs * 1_000);
        }
    }

    None
}

pub fn parse_retry_after_millis(
    retry_after_header: Option<&str>,
    rate_limit_reset_header: Option<&str>,
    body_text: Option<&str>,
    now_ms: i64,
) -> i64 {
    server_retry_after_ms(retry_after_header, rate_limit_reset_header, body_text, now_ms)
        .unwrap_or(2_000)
}

pub fn effective_retry_after(
    status: i32,
    retry_after: &str,
    rate_limit_reset: &str,
    now_ms: i64,
) -> String {
    if status != 429 {
        return retry_after.to_string();
    }
    match server_retry_after_ms(Some(retry_after), Some(rate_limit_reset), None, now_ms) {
        Some(wait_ms) if wait_ms > 0 => (wait_ms / 1_000).to_string(),
        _ => String::new(),
    }
}

pub fn challenge_read_key(generation: i64, method: &str, url: &str) -> String {
    let target = if url.starts_with("https://linux.do/t/") && url.contains("track_visit=") {
        if let Some((base, query)) = url.split_once('?') {
            let kept: Vec<&str> = query
                .split('&')
                .filter(|p| !p.starts_with("track_visit="))
                .collect();
            if kept.is_empty() {
                base.to_string()
            } else {
                format!("{base}?{}", kept.join("&"))
            }
        } else {
            url.to_string()
        }
    } else {
        url.to_string()
    };
    let input = format!("{generation}|{}|{target}", method.to_ascii_uppercase());
    format!("{:x}", Sha256::digest(input.as_bytes()))
}

pub fn is_local_paused_verification_response(raw_body: &str) -> bool {
    let clean = raw_body
        .strip_prefix(CF_MITIGATED_CHALLENGE_PREFIX)
        .unwrap_or(raw_body)
        .trim();
    raw_body == format!("{CF_MITIGATED_CHALLENGE_PREFIX}cooldown")
        || clean == "<html>需要完成站点验证</html>"
}

pub fn is_no_retry_after_challenge_429(
    status: i32,
    raw_body: Option<&str>,
    retry_after_header: Option<&str>,
    rate_limit_reset_header: Option<&str>,
    now_ms: i64,
) -> bool {
    if status != 429 {
        return false;
    }
    let Some(body) = raw_body else {
        return false;
    };
    if body.trim().is_empty() || is_local_paused_verification_response(body) {
        return false;
    }
    let stripped = body
        .strip_prefix(CF_MITIGATED_CHALLENGE_PREFIX)
        .unwrap_or(body)
        .trim_start();
    if stripped.starts_with('{') || stripped.starts_with('[') {
        return false;
    }
    if !looks_like_cloudflare_challenge(body) {
        return false;
    }
    server_retry_after_ms(retry_after_header, rate_limit_reset_header, None, now_ms)
        .is_none_or(|w| w <= 0)
}

pub fn effective_global_challenge_429_cooldown_ms(
    classifier_remaining_ms: i64,
    session_hits: i32,
    missing_clearance_cold_challenge: bool,
) -> i64 {
    let safe_remain = classifier_remaining_ms.max(0);
    if session_hits <= 1 && !missing_clearance_cold_challenge {
        safe_remain.min(FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS)
    } else {
        safe_remain
    }
}

// ============================================================================
// Parameterized State Machines (Handle-Based + Named Singletons)
// ============================================================================

#[derive(Debug, Clone)]
pub struct AdaptiveTokenBucketState {
    initial_rate: f64,
    min_rate: f64,
    max_rate: f64,
    max_burst: f64,
    rate: f64,
    tokens: f64,
    last_refill_ms: i64,
    total_429_count: i32,
}

impl AdaptiveTokenBucketState {
    pub fn new(initial_rate: f64, min_rate: f64, max_rate: f64, max_burst: f64, now_ms: i64) -> Self {
        let lo = min_rate.min(max_rate);
        let hi = max_rate.max(min_rate);
        Self {
            initial_rate,
            min_rate: lo,
            max_rate: hi,
            max_burst,
            rate: initial_rate.clamp(lo, hi),
            tokens: max_burst,
            last_refill_ms: now_ms,
            total_429_count: 0,
        }
    }

    pub fn current_rate(&self) -> f64 {
        self.rate
    }

    pub fn total_429s(&self) -> i32 {
        self.total_429_count
    }

    pub fn effective_burst(&self) -> f64 {
        if self.total_429_count == 0 || self.rate >= self.initial_rate {
            return self.max_burst;
        }
        let scaled = self.max_burst * (self.rate / self.initial_rate.max(0.1));
        scaled.min(self.max_burst).max(2.0)
    }

    pub fn reserve_delay_ms(&mut self, now_ms: i64, cost: f64) -> i64 {
        let elapsed_sec = (now_ms - self.last_refill_ms).max(0) as f64 / 1000.0;
        self.tokens = self.effective_burst().min(self.tokens + elapsed_sec * self.rate);
        self.last_refill_ms = now_ms;
        self.tokens -= cost;
        if self.tokens >= 0.0 {
            0
        } else {
            let wait_sec = (-self.tokens) / self.rate.max(0.2);
            ((wait_sec * 1000.0) as i64).clamp(0, 4_000)
        }
    }

    pub fn on_true_429(&mut self, now_ms: i64) {
        self.total_429_count += 1;
        self.rate = (self.rate * 0.55).max(self.min_rate);
        self.tokens = self.tokens.min(0.0);
        self.last_refill_ms = now_ms;
    }

    pub fn on_success_2xx(&mut self) {
        self.rate = (self.rate + 0.12).min(self.max_rate);
    }

    pub fn reset(&mut self, now_ms: i64) {
        self.rate = self.initial_rate.clamp(self.min_rate, self.max_rate);
        self.tokens = self.max_burst;
        self.last_refill_ms = now_ms;
        self.total_429_count = 0;
    }
}

#[derive(Debug, Clone)]
pub struct SlidingWindowPacerState {
    max_per_window: usize,
    window_ms: i64,
    scheduled_departures_ms: VecDeque<i64>,
    next_queued_slot_ms: Option<i64>,
}

impl SlidingWindowPacerState {
    pub fn new(max_per_window: usize, window_ms: i64) -> Self {
        Self {
            max_per_window: max_per_window.max(1),
            window_ms: window_ms.max(1),
            scheduled_departures_ms: VecDeque::new(),
            next_queued_slot_ms: None,
        }
    }

    pub fn reserve_delay_ms(&mut self, now_ms: i64) -> i64 {
        let cutoff = now_ms - self.window_ms;
        while let Some(&front) = self.scheduled_departures_ms.front() {
            if front <= cutoff {
                self.scheduled_departures_ms.pop_front();
            } else {
                break;
            }
        }
        let available = if self.scheduled_departures_ms.len() >= self.max_per_window {
            self.scheduled_departures_ms.pop_front().unwrap_or(now_ms) + self.window_ms
        } else {
            now_ms
        };
        let departure_at = now_ms
            .max(available)
            .max(self.next_queued_slot_ms.unwrap_or(now_ms));
        self.next_queued_slot_ms = if departure_at > now_ms {
            Some(departure_at + 100)
        } else {
            None
        };
        self.scheduled_departures_ms.push_back(departure_at);
        (departure_at - now_ms).max(0)
    }

    pub fn reset(&mut self) {
        self.scheduled_departures_ms.clear();
        self.next_queued_slot_ms = None;
    }
}

#[derive(Debug, Clone)]
pub struct EchDirectMicroPacerState {
    free_burst: usize,
    window_ms: i64,
    step_spacing_ms: i64,
    max_wait_ms: i64,
    scheduled_departures_ms: VecDeque<i64>,
}

impl EchDirectMicroPacerState {
    pub fn new(free_burst: usize, window_ms: i64, step_spacing_ms: i64, max_wait_ms: i64) -> Self {
        Self {
            free_burst,
            window_ms: window_ms.max(1),
            step_spacing_ms: step_spacing_ms.max(0),
            max_wait_ms: max_wait_ms.max(0),
            scheduled_departures_ms: VecDeque::new(),
        }
    }

    pub fn reserve_delay_ms(&mut self, ech_active: bool, now_ms: i64) -> i64 {
        if !ech_active {
            return 0;
        }
        let cutoff = now_ms - self.window_ms;
        while let Some(&front) = self.scheduled_departures_ms.front() {
            if front <= cutoff {
                self.scheduled_departures_ms.pop_front();
            } else {
                break;
            }
        }
        if self.scheduled_departures_ms.len() < self.free_burst {
            self.scheduled_departures_ms.push_back(now_ms);
            return 0;
        }
        let last_dep = self.scheduled_departures_ms.back().copied().unwrap_or(now_ms);
        let departure_at = (now_ms + self.max_wait_ms).min(now_ms.max(last_dep + self.step_spacing_ms));
        self.scheduled_departures_ms.push_back(departure_at);
        (departure_at - now_ms).max(0)
    }

    pub fn reset(&mut self) {
        self.scheduled_departures_ms.clear();
    }
}

/// Dedicated background-lane pacer (`Discourse-Background: true`) aligned with `v1.1.73`:
/// - `1,500ms` minimum spacing between passive background requests;
/// - `2,000ms` quiet hold immediately after foreground navigation;
/// - `4,500ms` max wait cap;
/// - `is_exempt_interactive_bg` bypasses with `0ms` delay.
#[derive(Debug, Clone)]
pub struct BackgroundRequestPacerState {
    min_spacing_ms: i64,
    post_foreground_hold_ms: i64,
    max_wait_ms: i64,
    last_bg_slot_ms: i64,
    foreground_quiet_until_ms: i64,
}

impl Default for BackgroundRequestPacerState {
    fn default() -> Self {
        Self::new(1_500, 2_000, 4_500)
    }
}

impl BackgroundRequestPacerState {
    pub fn new(min_spacing_ms: i64, post_foreground_hold_ms: i64, max_wait_ms: i64) -> Self {
        Self {
            min_spacing_ms: min_spacing_ms.max(0),
            post_foreground_hold_ms: post_foreground_hold_ms.max(0),
            max_wait_ms: max_wait_ms.max(0),
            last_bg_slot_ms: i64::MIN,
            foreground_quiet_until_ms: i64::MIN,
        }
    }

    pub fn note_foreground_navigation(&mut self, now_ms: i64) {
        let next_until = now_ms.saturating_add(self.post_foreground_hold_ms);
        if next_until > self.foreground_quiet_until_ms {
            self.foreground_quiet_until_ms = next_until;
        }
    }

    pub fn reserve_delay_ms(&mut self, now_ms: i64, is_exempt_interactive_bg: bool) -> i64 {
        if is_exempt_interactive_bg {
            return 0;
        }
        let mut next_allowed = now_ms;
        if self.foreground_quiet_until_ms > next_allowed {
            next_allowed = self.foreground_quiet_until_ms;
        }
        if self.last_bg_slot_ms != i64::MIN {
            let spaced = self.last_bg_slot_ms.saturating_add(self.min_spacing_ms);
            if spaced > next_allowed {
                next_allowed = spaced;
            }
        }
        let capped = now_ms.saturating_add(self.max_wait_ms).min(next_allowed);
        self.last_bg_slot_ms = capped;
        (capped - now_ms).max(0)
    }

    pub fn reset(&mut self) {
        self.last_bg_slot_ms = i64::MIN;
        self.foreground_quiet_until_ms = i64::MIN;
    }
}

/// Per-session `POST /topics/timings` backoff (`120s -> 240s -> 300s`, 10 min idle reset, `<4s` dedupe).
#[derive(Debug, Clone)]
pub struct ReadingTimingBackoffState {
    owner: i64,
    until_ms: i64,
    duration_ms: i64,
    last_hit_at_ms: i64,
}

impl Default for ReadingTimingBackoffState {
    fn default() -> Self {
        Self {
            owner: -1,
            until_ms: 0,
            duration_ms: 0,
            last_hit_at_ms: 0,
        }
    }
}

impl ReadingTimingBackoffState {
    const MIN_BACKOFF_MS: i64 = 120_000;
    const MAX_BACKOFF_MS: i64 = 300_000;
    const IDLE_RESET_MS: i64 = 600_000;
    const DEDUPE_MS: i64 = 4_000;

    pub fn record(&mut self, account: i64, now_ms: i64) -> i64 {
        let elapsed = now_ms - self.last_hit_at_ms;
        if self.duration_ms == 0 || self.owner != account || !(0..=Self::IDLE_RESET_MS).contains(&elapsed) {
            self.duration_ms = 0;
        } else if elapsed < Self::DEDUPE_MS {
            return self.remaining(account, now_ms);
        }
        self.owner = account;
        self.last_hit_at_ms = now_ms;
        self.duration_ms = (self.duration_ms.saturating_mul(2))
            .clamp(Self::MIN_BACKOFF_MS, Self::MAX_BACKOFF_MS);
        self.until_ms = now_ms.saturating_add(self.duration_ms);
        self.duration_ms
    }

    pub fn remaining(&self, account: i64, now_ms: i64) -> i64 {
        if self.owner == account && now_ms >= self.last_hit_at_ms {
            (self.until_ms - now_ms).max(0)
        } else {
            0
        }
    }

    pub fn reset(&mut self) {
        *self = Self::default();
    }
}

#[derive(Debug, Default, Clone)]
pub struct Cf429AdaptiveClassifierState {
    consecutive_hits: i32,
    session_hits: i32,
    backoff_until_ms: i64,
    operation: Option<String>,
    manual_until_ms: i64,
    early_retry_used: bool,
}

impl Cf429AdaptiveClassifierState {
    const FIRST_BACKOFF_MS: i64 = 30_000;
    const REPEAT_BACKOFF_MS: i64 = 60_000;
    const MANUAL_RETRY_WINDOW_MS: i64 = 5_000;

    pub fn mark_manual_retry(&mut self, now_ms: i64) {
        if self.operation.is_some() {
            self.manual_until_ms = now_ms + Self::MANUAL_RETRY_WINDOW_MS;
        }
    }

    pub fn consume_retry(&mut self, target: Option<&str>, now_ms: i64) -> bool {
        let Some(t) = target else {
            return false;
        };
        if self.operation.as_deref() != Some(t) || now_ms >= self.manual_until_ms {
            return false;
        }
        if now_ms < self.backoff_until_ms && self.early_retry_used {
            return false;
        }
        self.early_retry_used = now_ms < self.backoff_until_ms;
        self.manual_until_ms = 0;
        true
    }

    pub fn challenge_backoff(&mut self, now_ms: i64, target: Option<&str>, manual: bool) -> i64 {
        self.session_hits += 1;
        if now_ms >= self.backoff_until_ms {
            let repeat = manual
                && target.is_some()
                && target == self.operation.as_deref();
            self.operation = target.map(str::to_string);
            self.manual_until_ms = 0;
            self.early_retry_used = false;
            if !repeat {
                self.consecutive_hits = 0;
            }
            let wait = if repeat {
                Self::REPEAT_BACKOFF_MS
            } else {
                Self::FIRST_BACKOFF_MS
            };
            self.backoff_until_ms = now_ms + wait;
            self.consecutive_hits += 1;
        }
        (self.backoff_until_ms - now_ms).max(0)
    }

    pub fn confirm(&mut self, target: Option<&str>, now_ms: i64, manual_retry: bool) -> bool {
        if let Some(op) = self.operation.as_deref() {
            if target != Some(op) {
                return false;
            }
        }
        if now_ms < self.backoff_until_ms
            && !(manual_retry && target.is_some() && target == self.operation.as_deref())
        {
            return false;
        }
        self.reset();
        true
    }

    pub fn has_pending_read(&self) -> bool {
        self.operation.is_some()
    }

    pub fn is_paused_read(&self, target: &str, now_ms: i64) -> bool {
        self.operation.as_deref() == Some(target) && now_ms < self.backoff_until_ms
    }

    pub fn backoff_remaining_ms(&self, now_ms: i64) -> i64 {
        (self.backoff_until_ms - now_ms).max(0)
    }

    pub fn is_backing_off(&self, now_ms: i64) -> bool {
        now_ms < self.backoff_until_ms
    }

    pub fn reset(&mut self) {
        self.operation = None;
        self.manual_until_ms = 0;
        self.early_retry_used = false;
        self.consecutive_hits = 0;
        self.session_hits = 0;
        self.backoff_until_ms = 0;
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BackgroundChallengeDecisionOut {
    pub invalidate_clearance: bool,
    pub request_prewarm: bool,
    pub streak: i32,
    pub write_streak: i32,
    pub rotate_ech_sticky_ip: bool,
}

#[derive(Debug, Clone)]
pub struct BackgroundChallengeTrackerState {
    stale_reset_window_ms: i64,
    read_wave_window_ms: i64,
    write_bypasses_healthy_clearance: bool,
    read_waves: i32,
    last_read_wave_at_ms: i64,
    consecutive_write_hits: i32,
    telemetry_hits_without_cf: i32,
    consecutive_telemetry_hits: i32,
    last_hit_at_ms: i64,
}

impl BackgroundChallengeTrackerState {
    pub fn new(
        stale_reset_window_ms: i64,
        read_wave_window_ms: i64,
        write_bypasses_healthy_clearance: bool,
    ) -> Self {
        Self {
            stale_reset_window_ms,
            read_wave_window_ms,
            write_bypasses_healthy_clearance,
            read_waves: 0,
            last_read_wave_at_ms: 0,
            consecutive_write_hits: 0,
            telemetry_hits_without_cf: 0,
            consecutive_telemetry_hits: 0,
            last_hit_at_ms: 0,
        }
    }

    pub fn on_background_challenge(
        &mut self,
        is_write: bool,
        has_healthy_clearance: bool,
        now_ms: i64,
        is_telemetry_poll: bool,
    ) -> BackgroundChallengeDecisionOut {
        if self.last_hit_at_ms > 0 && (now_ms - self.last_hit_at_ms) > self.stale_reset_window_ms {
            self.read_waves = 0;
            self.last_read_wave_at_ms = 0;
            self.consecutive_write_hits = 0;
            self.telemetry_hits_without_cf = 0;
            self.consecutive_telemetry_hits = 0;
        }
        self.last_hit_at_ms = now_ms;
        if is_telemetry_poll {
            self.consecutive_telemetry_hits += 1;
            if !has_healthy_clearance {
                self.telemetry_hits_without_cf += 1;
            } else {
                self.telemetry_hits_without_cf = 0;
            }
            return BackgroundChallengeDecisionOut {
                invalidate_clearance: false,
                request_prewarm: !has_healthy_clearance && self.telemetry_hits_without_cf == 1,
                streak: self.read_waves + self.consecutive_write_hits + self.telemetry_hits_without_cf,
                write_streak: self.consecutive_write_hits,
                rotate_ech_sticky_ip: false,
            };
        }
        if is_write {
            self.consecutive_write_hits += 1;
            if self.write_bypasses_healthy_clearance {
                return BackgroundChallengeDecisionOut {
                    invalidate_clearance: false,
                    request_prewarm: true,
                    streak: self.read_waves + self.consecutive_write_hits,
                    write_streak: self.consecutive_write_hits,
                    rotate_ech_sticky_ip: (self.read_waves + self.consecutive_write_hits) >= 2,
                };
            }
        } else if self.last_read_wave_at_ms <= 0
            || (now_ms - self.last_read_wave_at_ms) >= self.read_wave_window_ms
        {
            self.read_waves += 1;
            self.last_read_wave_at_ms = now_ms;
        }

        if !has_healthy_clearance {
            return BackgroundChallengeDecisionOut {
                invalidate_clearance: false,
                request_prewarm: true,
                streak: self.read_waves + self.consecutive_write_hits,
                write_streak: self.consecutive_write_hits,
                rotate_ech_sticky_ip: (self.read_waves + self.consecutive_write_hits) >= 2,
            };
        }
        let should_escalate = self.consecutive_write_hits >= 2 || self.read_waves >= 3;
        BackgroundChallengeDecisionOut {
            invalidate_clearance: should_escalate,
            request_prewarm: should_escalate,
            streak: self.read_waves + self.consecutive_write_hits,
            write_streak: self.consecutive_write_hits,
            rotate_ech_sticky_ip: should_escalate,
        }
    }

    pub fn note_healthy_response(&mut self, is_write: bool) {
        self.telemetry_hits_without_cf = 0;
        self.consecutive_telemetry_hits = 0;
        self.read_waves = 0;
        self.last_read_wave_at_ms = 0;
        if is_write {
            self.consecutive_write_hits = 0;
            self.last_hit_at_ms = 0;
        } else if self.consecutive_write_hits == 0 {
            self.last_hit_at_ms = 0;
        }
    }

    pub fn has_unresolved_write_challenges(&self) -> bool {
        self.consecutive_write_hits > 0
    }

    pub fn reset(&mut self) {
        self.read_waves = 0;
        self.last_read_wave_at_ms = 0;
        self.consecutive_write_hits = 0;
        self.telemetry_hits_without_cf = 0;
        self.consecutive_telemetry_hits = 0;
        self.last_hit_at_ms = 0;
    }
}

#[derive(Debug, Clone)]
pub struct ChallengeLoopDetectorState {
    pass_window_ms: i64,
    post_pass_429_window_ms: i64,
    recent_429_count_window_ms: i64,
    dismiss_ttl_ms: i64,
    pass_times_ms: VecDeque<i64>,
    challenge_429_times_ms: VecDeque<i64>,
    last_pass_at_ms: i64,
    last_loop_hit_ms: Option<i64>,
    last_sticky_rotate_at_ms: i64,
    dismissed_until_ms: i64,
    dismissed_net_sig: String,
}

impl ChallengeLoopDetectorState {
    const SHORT_POST_PASS_ROTATE_WINDOW_MS: i64 = 5 * 60_000;
    const STICKY_ROTATE_COOLDOWN_MS: i64 = 60_000;

    pub fn new(
        pass_window_ms: i64,
        post_pass_429_window_ms: i64,
        recent_429_count_window_ms: i64,
        dismiss_ttl_ms: i64,
    ) -> Self {
        Self {
            pass_window_ms,
            post_pass_429_window_ms,
            recent_429_count_window_ms,
            dismiss_ttl_ms,
            pass_times_ms: VecDeque::new(),
            challenge_429_times_ms: VecDeque::new(),
            last_pass_at_ms: 0,
            last_loop_hit_ms: None,
            last_sticky_rotate_at_ms: 0,
            dismissed_until_ms: 0,
            dismissed_net_sig: String::new(),
        }
    }

    fn prune(&mut self, now_ms: i64) {
        let pass_cutoff = now_ms - self.pass_window_ms;
        while let Some(&front) = self.pass_times_ms.front() {
            if front < pass_cutoff {
                self.pass_times_ms.pop_front();
            } else {
                break;
            }
        }
        let hit_cutoff = now_ms - self.recent_429_count_window_ms;
        while let Some(&front) = self.challenge_429_times_ms.front() {
            if front < hit_cutoff {
                self.challenge_429_times_ms.pop_front();
            } else {
                break;
            }
        }
    }

    pub fn note_verify_passed(&mut self, now_ms: i64) {
        self.prune(now_ms);
        self.pass_times_ms.push_back(now_ms);
        self.last_pass_at_ms = now_ms;
    }

    pub fn note_challenge_429(&mut self, now_ms: i64, background: bool) -> bool {
        self.prune(now_ms);
        self.challenge_429_times_ms.push_back(now_ms);
        if !background
            && self.pass_times_ms.len() >= 2
            && self.last_pass_at_ms > 0
            && (now_ms >= self.last_pass_at_ms)
            && (now_ms - self.last_pass_at_ms) <= self.post_pass_429_window_ms
        {
            self.last_loop_hit_ms = Some(now_ms);
        }
        self.is_loop_detected(now_ms)
    }

    pub fn is_loop_detected(&mut self, now_ms: i64) -> bool {
        self.prune(now_ms);
        let Some(hit) = self.last_loop_hit_ms else {
            return false;
        };
        if self.pass_times_ms.len() < 2 || (now_ms - hit) > self.recent_429_count_window_ms {
            self.last_loop_hit_ms = None;
            return false;
        }
        true
    }

    pub fn should_show_hint(&mut self, network_signature: &str, now_ms: i64) -> bool {
        if !self.is_loop_detected(now_ms) {
            return false;
        }
        let norm = normalize_effective_network_signature_or_default(network_signature);
        if self.dismissed_until_ms > now_ms && self.dismissed_net_sig == norm {
            return false;
        }
        true
    }

    pub fn dismiss_hint(&mut self, network_signature: &str, now_ms: i64) {
        self.dismissed_net_sig = normalize_effective_network_signature_or_default(network_signature);
        self.dismissed_until_ms = now_ms + self.dismiss_ttl_ms;
    }

    pub fn recent_challenge_429_count(&mut self, now_ms: i64) -> usize {
        self.prune(now_ms);
        self.challenge_429_times_ms.len()
    }

    pub fn last_pass_age_secs(&self, now_ms: i64) -> Option<i64> {
        if self.last_pass_at_ms <= 0 {
            None
        } else {
            Some((now_ms - self.last_pass_at_ms).max(0) / 1_000)
        }
    }

    pub fn should_rotate_ech_sticky_ip_on_challenge_429(
        &mut self,
        ech_active: bool,
        verifying: bool,
        now_ms: i64,
    ) -> bool {
        if !ech_active || verifying {
            return false;
        }
        self.prune(now_ms);
        if self.last_sticky_rotate_at_ms > 0
            && now_ms >= self.last_sticky_rotate_at_ms
            && (now_ms - self.last_sticky_rotate_at_ms) < Self::STICKY_ROTATE_COOLDOWN_MS
        {
            return false;
        }
        let short_post_pass = self.last_pass_at_ms > 0
            && now_ms >= self.last_pass_at_ms
            && (now_ms - self.last_pass_at_ms) <= Self::SHORT_POST_PASS_ROTATE_WINDOW_MS;
        let repeated = self.challenge_429_times_ms.len() >= 2;
        if !short_post_pass && !repeated && !self.is_loop_detected(now_ms) {
            return false;
        }
        self.last_sticky_rotate_at_ms = now_ms;
        true
    }

    pub fn try_acquire_background_sticky_rotate(
        &mut self,
        ech_active: bool,
        verifying: bool,
        now_ms: i64,
    ) -> bool {
        if !ech_active || verifying {
            return false;
        }
        if self.last_sticky_rotate_at_ms > 0
            && now_ms >= self.last_sticky_rotate_at_ms
            && (now_ms - self.last_sticky_rotate_at_ms) < Self::STICKY_ROTATE_COOLDOWN_MS
        {
            return false;
        }
        self.last_sticky_rotate_at_ms = now_ms;
        true
    }

    pub fn reset(&mut self, clear_dismiss: bool) {
        self.pass_times_ms.clear();
        self.challenge_429_times_ms.clear();
        self.last_pass_at_ms = 0;
        self.last_loop_hit_ms = None;
        self.last_sticky_rotate_at_ms = 0;
        if clear_dismiss {
            self.dismissed_until_ms = 0;
            self.dismissed_net_sig.clear();
        }
    }
}

#[derive(Debug, Clone)]
pub struct TimeoutBlackholeDetectorState {
    wave_window_ms: i64,
    required_waves: i32,
    rotate_cooldown_ms: i64,
    max_gap_ms: i64,
    waves: i32,
    last_wave_at_ms: i64,
    last_rotated_at_ms: i64,
}

impl TimeoutBlackholeDetectorState {
    pub fn new(wave_window_ms: i64, required_waves: i32, rotate_cooldown_ms: i64) -> Self {
        Self::with_max_gap(wave_window_ms, required_waves, rotate_cooldown_ms, 60_000)
    }

    pub fn with_max_gap(
        wave_window_ms: i64,
        required_waves: i32,
        rotate_cooldown_ms: i64,
        max_gap_ms: i64,
    ) -> Self {
        Self {
            wave_window_ms,
            required_waves,
            rotate_cooldown_ms,
            max_gap_ms: max_gap_ms.max(wave_window_ms),
            waves: 0,
            last_wave_at_ms: 0,
            last_rotated_at_ms: 0,
        }
    }

    pub fn wave_count(&self) -> i32 {
        self.waves
    }

    pub fn note_healthy_response(&mut self) {
        self.waves = 0;
        self.last_wave_at_ms = 0;
    }

    pub fn mark_profile_rotated(&mut self, now_ms: i64) {
        self.waves = 0;
        self.last_wave_at_ms = 0;
        self.last_rotated_at_ms = now_ms;
    }

    pub fn should_rotate_profile(&self, now_ms: i64) -> bool {
        let gap = now_ms - self.last_wave_at_ms;
        if self.waves < self.required_waves || !(0..=self.max_gap_ms).contains(&gap) {
            return false;
        }
        self.last_rotated_at_ms <= 0 || (now_ms - self.last_rotated_at_ms) >= self.rotate_cooldown_ms
    }

    pub fn record_connect_timeout(&mut self, phase: Option<&str>, now_ms: i64) -> bool {
        let clean_phase = phase.unwrap_or("").trim().to_ascii_lowercase();
        if clean_phase.ends_with("_body") {
            return false;
        }
        let gap = now_ms - self.last_wave_at_ms;
        if !(0..=self.max_gap_ms).contains(&gap) {
            self.note_healthy_response();
        }
        if self.waves == 0 || (now_ms - self.last_wave_at_ms) >= self.wave_window_ms {
            self.waves += 1;
            self.last_wave_at_ms = now_ms;
        }
        self.should_rotate_profile(now_ms)
    }

    pub fn reset(&mut self) {
        self.waves = 0;
        self.last_wave_at_ms = 0;
        self.last_rotated_at_ms = 0;
    }
}

#[derive(Debug, Clone)]
pub struct AttemptBudgetState {
    pub is_idempotent: bool,
    max_transient_retries: i32,
    max_cf_replays: i32,
    transient_used: i32,
    cf_used: i32,
}

impl AttemptBudgetState {
    pub fn new(method: &str, max_transient_retries: i32, max_cf_replays: i32) -> Self {
        let upper = method.trim().to_ascii_uppercase();
        Self {
            is_idempotent: matches!(upper.as_str(), "GET" | "HEAD" | "OPTIONS"),
            max_transient_retries,
            max_cf_replays,
            transient_used: 0,
            cf_used: 0,
        }
    }

    pub fn can_retry_transient(&self) -> bool {
        self.is_idempotent && self.transient_used < self.max_transient_retries
    }

    pub fn consume_transient(&mut self) -> bool {
        if !self.can_retry_transient() {
            return false;
        }
        self.transient_used += 1;
        true
    }

    pub fn consume_cf_replay(&mut self) -> bool {
        if self.cf_used >= self.max_cf_replays {
            return false;
        }
        self.cf_used += 1;
        true
    }
}

#[derive(Debug, Clone)]
pub struct CallDeadlineState {
    budget_ms: i64,
    started_at_ms: i64,
    paused_at_ms: Option<i64>,
    paused_total_ms: i64,
}

impl CallDeadlineState {
    pub fn new(budget_ms: i64, started_at_ms: i64) -> Self {
        Self {
            budget_ms,
            started_at_ms,
            paused_at_ms: None,
            paused_total_ms: 0,
        }
    }

    pub fn for_request(is_read: bool, is_background: bool, now_ms: i64) -> Self {
        let budget = if is_background {
            18_000
        } else if is_read {
            28_000
        } else {
            38_000
        };
        Self::new(budget, now_ms)
    }

    pub fn pause(&mut self, now_ms: i64) {
        if self.paused_at_ms.is_none() {
            self.paused_at_ms = Some(now_ms);
        }
    }

    pub fn resume(&mut self, now_ms: i64) {
        if let Some(p) = self.paused_at_ms.take() {
            self.paused_total_ms += (now_ms - p).max(0);
        }
    }

    pub fn elapsed_active_ms(&self, now_ms: i64) -> i64 {
        let wall = (now_ms - self.started_at_ms).max(0);
        let live_pause = self.paused_at_ms.map_or(0, |p| (now_ms - p).max(0));
        (wall - self.paused_total_ms - live_pause).max(0)
    }

    pub fn remaining_ms(&self, now_ms: i64) -> i64 {
        (self.budget_ms - self.elapsed_active_ms(now_ms)).max(0)
    }

    pub fn is_expired(&self, now_ms: i64) -> bool {
        self.elapsed_active_ms(now_ms) >= self.budget_ms
    }
}

#[derive(Debug, Clone)]
pub struct ClearanceSettleTrackerState {
    initial_clean_set: HashSet<String>,
    started_at_ms: i64,
    settle_window_ms: i64,
    max_budget_ms: i64,
    last_observed: Option<String>,
    stable_since_ms: i64,
    pub settled_clearance: Option<String>,
}

impl ClearanceSettleTrackerState {
    pub fn new(
        initial_clearances: &[String],
        started_at_ms: i64,
        settle_window_ms: i64,
        max_budget_ms: i64,
    ) -> Self {
        let initial_clean_set = initial_clearances
            .iter()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .map(str::to_string)
            .collect();
        Self {
            initial_clean_set,
            started_at_ms,
            settle_window_ms,
            max_budget_ms,
            last_observed: None,
            stable_since_ms: started_at_ms,
            settled_clearance: None,
        }
    }

    pub fn evaluate_all(&mut self, observed: &[String], now_ms: i64) -> (bool, Option<String>) {
        self.settled_clearance = None;
        let expired = (now_ms - self.started_at_ms) >= self.max_budget_ms;
        let fresh = observed
            .iter()
            .map(|s| s.trim())
            .rfind(|s| !s.is_empty() && !self.initial_clean_set.contains(*s))
            .map(str::to_string);
        match fresh {
            Some(ref f) if self.last_observed.as_deref() == Some(f.as_str()) => {
                if (now_ms - self.stable_since_ms) >= self.settle_window_ms {
                    self.settled_clearance = Some(f.clone());
                }
            }
            other => {
                self.last_observed = other;
                self.stable_since_ms = now_ms;
            }
        }
        let done = expired || self.settled_clearance.is_some();
        (done, self.settled_clearance.clone())
    }
}

#[derive(Debug, Clone)]
pub struct ClearanceRejectionTrackerState {
    rejections_before_action: i32,
    last_observed_clearance_tag: Option<String>,
    fresh_rejections_in_phase: i32,
    circuit_broken: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ClearanceRejectionOutcomeOut {
    pub action: &'static str,
    pub rejected_fresh_ticket: bool,
    pub fresh_rejections_in_phase: i32,
    pub reset_already_performed: bool,
    pub observed_clearance_tag: Option<String>,
}

impl ClearanceRejectionTrackerState {
    pub fn new(rejections_before_action: i32) -> Self {
        Self {
            rejections_before_action: rejections_before_action.max(1),
            last_observed_clearance_tag: None,
            fresh_rejections_in_phase: 0,
            circuit_broken: false,
        }
    }

    fn clean_tag(tag: Option<&str>) -> Option<String> {
        tag.map(str::trim)
            .filter(|s| !s.is_empty() && *s != "none")
            .map(str::to_string)
    }

    pub fn seed_initial_clearance(&mut self, tag: Option<&str>) {
        self.last_observed_clearance_tag = Self::clean_tag(tag);
    }

    pub fn on_challenged_main_frame(
        &mut self,
        observed_tag: Option<&str>,
        in_auto_reset_cooldown: bool,
    ) -> ClearanceRejectionOutcomeOut {
        let clean = Self::clean_tag(observed_tag);
        if self.circuit_broken {
            return ClearanceRejectionOutcomeOut {
                action: "circuit_break",
                rejected_fresh_ticket: false,
                fresh_rejections_in_phase: self.fresh_rejections_in_phase,
                reset_already_performed: in_auto_reset_cooldown,
                observed_clearance_tag: clean,
            };
        }
        let Some(ref tag) = clean else {
            self.last_observed_clearance_tag = None;
            return ClearanceRejectionOutcomeOut {
                action: "none",
                rejected_fresh_ticket: false,
                fresh_rejections_in_phase: self.fresh_rejections_in_phase,
                reset_already_performed: in_auto_reset_cooldown,
                observed_clearance_tag: None,
            };
        };
        if self.last_observed_clearance_tag.as_deref() == Some(tag.as_str()) {
            return ClearanceRejectionOutcomeOut {
                action: "none",
                rejected_fresh_ticket: false,
                fresh_rejections_in_phase: self.fresh_rejections_in_phase,
                reset_already_performed: in_auto_reset_cooldown,
                observed_clearance_tag: clean,
            };
        }
        self.last_observed_clearance_tag = Some(tag.clone());
        self.fresh_rejections_in_phase += 1;
        let action = if self.fresh_rejections_in_phase >= self.rejections_before_action {
            self.circuit_broken = true;
            "circuit_break"
        } else {
            "none"
        };
        ClearanceRejectionOutcomeOut {
            action,
            rejected_fresh_ticket: true,
            fresh_rejections_in_phase: self.fresh_rejections_in_phase,
            reset_already_performed: in_auto_reset_cooldown,
            observed_clearance_tag: clean,
        }
    }

    pub fn on_forum_reached(&mut self) {
        self.last_observed_clearance_tag = None;
        self.fresh_rejections_in_phase = 0;
        self.circuit_broken = false;
    }

    pub fn on_manual_reload(&mut self) {
        self.circuit_broken = false;
        self.fresh_rejections_in_phase = 0;
    }

    pub fn is_circuit_broken(&self) -> bool {
        self.circuit_broken
    }
}

// ============================================================================
// CfClearanceAuthority (Superset supporting Android + HarmonyOS + Desktop)
// ============================================================================

#[derive(Debug, Default, Clone)]
pub struct UnifiedCfClearanceAuthority {
    pub incumbent: Option<String>,
    pub challenged_values: VecDeque<String>,
    pub hard_challenged_values: VecDeque<String>,
    pub updated_at_epoch_ms: i64,
    pub total_rotations: i32,
    pub last_verify_rotated_value: Option<String>,
    pub last_verify_rotated_at_epoch_ms: i64,
}

impl UnifiedCfClearanceAuthority {
    pub fn is_challenged(&self, value: &str) -> bool {
        let clean = value.trim();
        !clean.is_empty() && self.challenged_values.iter().any(|v| v == clean)
    }

    pub fn is_hard_challenged(&self, value: &str) -> bool {
        let clean = value.trim();
        !clean.is_empty() && self.hard_challenged_values.iter().any(|v| v == clean)
    }

    pub fn challenged_last(&self) -> Option<&str> {
        self.challenged_values.back().map(String::as_str)
    }

    pub fn has_healthy_incumbent(&self) -> bool {
        match self.incumbent.as_deref().map(str::trim) {
            Some(inc) if !inc.is_empty() => !self.is_challenged(inc),
            _ => false,
        }
    }

    pub fn age_secs(&self, now_ms: i64) -> Option<i64> {
        let inc = self.incumbent.as_deref()?;
        if inc.is_empty() || self.updated_at_epoch_ms <= 0 {
            return None;
        }
        Some((now_ms - self.updated_at_epoch_ms).max(0) / 1_000)
    }

    pub fn confirm_healthy(&mut self, value: &str, now_ms: i64) {
        let clean = value.trim();
        if clean.is_empty() || self.is_challenged(clean) {
            return;
        }
        if self.incumbent.as_deref() != Some(clean) {
            self.incumbent = Some(clean.to_string());
            self.updated_at_epoch_ms = now_ms;
        } else if self.updated_at_epoch_ms <= 0 {
            self.updated_at_epoch_ms = now_ms;
        }
    }

    pub fn note_verify_rotated(&mut self, value: &str, now_ms: i64) {
        let clean = value.trim();
        if clean.is_empty() || self.is_challenged(clean) {
            return;
        }
        self.last_verify_rotated_value = Some(clean.to_string());
        self.last_verify_rotated_at_epoch_ms = now_ms;
        self.confirm_healthy(clean, now_ms);
    }

    pub fn is_freshly_rotated_within(&self, value: &str, max_age_ms: i64, now_ms: i64) -> bool {
        let clean = value.trim();
        if clean.is_empty() || self.is_challenged(clean) {
            return false;
        }
        let Some(rotated) = self.last_verify_rotated_value.as_deref() else {
            return false;
        };
        if clean != rotated || self.last_verify_rotated_at_epoch_ms <= 0 {
            return false;
        }
        (now_ms - self.last_verify_rotated_at_epoch_ms).max(0) <= max_age_ms
    }

    pub fn fresh_verify_rotated_age_secs(&self, now_ms: i64) -> Option<i64> {
        let rotated = self.last_verify_rotated_value.as_deref()?.trim();
        if rotated.is_empty() || self.last_verify_rotated_at_epoch_ms <= 0 || self.is_challenged(rotated)
        {
            return None;
        }
        Some((now_ms - self.last_verify_rotated_at_epoch_ms).max(0) / 1_000)
    }

    fn push_challenged_token(&mut self, token: &str, soft_429: bool) {
        let clean = token.trim();
        if clean.is_empty() {
            return;
        }
        if self.incumbent.as_deref() == Some(clean) {
            self.incumbent = None;
        }
        if self.last_verify_rotated_value.as_deref() == Some(clean) {
            self.last_verify_rotated_value = None;
            self.last_verify_rotated_at_epoch_ms = 0;
        }
        self.challenged_values.retain(|v| v != clean);
        self.challenged_values.push_back(clean.to_string());
        if !soft_429 {
            self.hard_challenged_values.retain(|v| v != clean);
            self.hard_challenged_values.push_back(clean.to_string());
        }
        while self.challenged_values.len() > 4 {
            if let Some(oldest) = self.challenged_values.pop_front() {
                self.hard_challenged_values.retain(|v| v != &oldest);
            }
        }
    }

    pub fn note_challenged(&mut self, carried_value: Option<&str>, extra_values: &[String], soft_429: bool) {
        let carried = carried_value.map(str::trim).filter(|s| !s.is_empty());
        if let Some(val) = carried {
            self.push_challenged_token(val, soft_429);
        } else if extra_values.is_empty() {
            if let Some(inc) = self.incumbent.clone() {
                self.push_challenged_token(&inc, soft_429);
            }
        }
        for v in extra_values {
            self.push_challenged_token(v, soft_429);
        }
    }

    pub fn rehabilitate_soft_429_if_confirmed(&mut self, healthy_value: Option<&str>, now_ms: i64) -> bool {
        let clean = healthy_value.unwrap_or("").trim();
        if !self.hard_challenged_values.is_empty()
            || (!clean.is_empty() && self.is_hard_challenged(clean))
        {
            return false;
        }
        let removed_any = !self.challenged_values.is_empty();
        if removed_any {
            self.challenged_values.clear();
        }
        if !clean.is_empty() {
            self.confirm_healthy(clean, now_ms);
        }
        removed_any
    }

    pub fn evaluate_verify_outcome(
        fresh_clearance: Option<&str>,
        previous_clearance: Option<&str>,
        previous_was_challenged: bool,
    ) -> &'static str {
        let clean_fresh = fresh_clearance.unwrap_or("").trim();
        if clean_fresh.is_empty() {
            return "ABSENT";
        }
        let clean_prev = previous_clearance.unwrap_or("").trim();
        if clean_prev.is_empty() || clean_fresh != clean_prev {
            return "ROTATED";
        }
        if previous_was_challenged {
            "STALE_UNCHALLENGED_404"
        } else {
            "EXISTING_VALID"
        }
    }

    pub fn select_rotated_verify_candidate(
        &self,
        observed: &[String],
        initial_clearances: &[String],
        purged_stale: &[String],
        probed_failed: &[String],
    ) -> Option<String> {
        let init: HashSet<&str> = initial_clearances.iter().map(|s| s.trim()).collect();
        let purged: HashSet<&str> = purged_stale.iter().map(|s| s.trim()).collect();
        let failed: HashSet<&str> = probed_failed.iter().map(|s| s.trim()).collect();
        observed
            .iter()
            .map(|s| s.trim())
            .rfind(|s| {
                !s.is_empty()
                    && !init.contains(s)
                    && !purged.contains(s)
                    && !failed.contains(s)
                    && !self.is_challenged(s)
            })
            .map(str::to_string)
    }

    pub fn select_winner(&mut self, observed: &[String], verified: bool, now_ms: i64) -> Option<String> {
        let cleaned: Vec<String> = observed
            .iter()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .map(str::to_string)
            .collect();
        let unchallenged: Vec<&String> = cleaned.iter().filter(|v| !self.is_challenged(v)).collect();

        if verified && !cleaned.is_empty() {
            let rotated = unchallenged
                .iter()
                .rev()
                .find(|v| Some(v.as_str()) != self.incumbent.as_deref())
                .map(|v| (*v).clone())
                .or_else(|| unchallenged.last().map(|v| (*v).clone()))
                .or_else(|| {
                    cleaned
                        .iter()
                        .rev()
                        .find(|v| !self.challenged_values.iter().any(|c| c == *v))
                        .cloned()
                });
            if let Some(rot) = rotated {
                if self.incumbent.as_deref() != Some(rot.as_str()) {
                    self.total_rotations += 1;
                }
                self.incumbent = Some(rot.clone());
                self.challenged_values.clear();
                self.hard_challenged_values.clear();
                self.updated_at_epoch_ms = now_ms;
                return Some(rot);
            }
        }

        if let Some(current_inc) = self.incumbent.clone() {
            if !current_inc.is_empty() && !self.is_challenged(&current_inc) {
                let within_ttl = self.updated_at_epoch_ms <= 0
                    || (now_ms - self.updated_at_epoch_ms) < CF_NATURAL_ROTATION_AGE_MS;
                if within_ttl && unchallenged.iter().any(|v| v.as_str() == current_inc.as_str()) {
                    if self.updated_at_epoch_ms <= 0 {
                        self.updated_at_epoch_ms = now_ms;
                    }
                    return Some(current_inc);
                }
            }
        }

        if let Some(natural) = unchallenged.last().map(|v| (*v).clone()) {
            let changed = self.incumbent.as_deref() != Some(natural.as_str());
            if changed {
                self.total_rotations += 1;
                self.incumbent = Some(natural.clone());
                self.updated_at_epoch_ms = now_ms;
            } else if self.updated_at_epoch_ms <= 0 {
                self.updated_at_epoch_ms = now_ms;
            }
            return Some(natural);
        }

        if observed.is_empty() {
            if let Some(current_inc) = self.incumbent.clone() {
                if !current_inc.is_empty()
                    && !self.is_challenged(&current_inc)
                    && self.updated_at_epoch_ms > 0
                    && (now_ms - self.updated_at_epoch_ms) <= CF_COLD_SEED_MAX_AGE_MS
                {
                    return Some(current_inc);
                }
            }
        }

        None
    }

    pub fn clear_incumbent(&mut self) {
        self.incumbent = None;
        self.updated_at_epoch_ms = 0;
    }

    pub fn reset(&mut self) {
        *self = Self::default();
    }
}

// ============================================================================
// VerifyCoordinator State Core + SilentVerifyPolicy + ManualForceRefreshPolicy
// ============================================================================

#[derive(Debug, Default, Clone)]
pub struct VerifyCoordinatorState {
    round: i64,
    active_round: Option<i64>,
    active_presentation: i32,
    consecutive_failures: i32,
    failure_counted_round: Option<i64>,
    cooldown_until_ms: i64,
    cooldown_is_ineffective: bool,
    silent_backoff_until_ms: i64,
    last_passed_round: i64,
    last_passed_at_ms: i64,
    reply_prompt_quiet_until_ms: i64,
    unresolved_ineffective_clearance: bool,
}

impl VerifyCoordinatorState {
    fn expire_cooldowns(&mut self, now_ms: i64) {
        if self.cooldown_until_ms > 0 && now_ms >= self.cooldown_until_ms {
            self.cooldown_until_ms = 0;
            self.cooldown_is_ineffective = false;
            self.unresolved_ineffective_clearance = false;
            self.consecutive_failures = 0;
            self.failure_counted_round = None;
        }
        if self.silent_backoff_until_ms > 0 && now_ms >= self.silent_backoff_until_ms {
            self.silent_backoff_until_ms = 0;
        }
    }

    pub fn recent_pass_round_for_reply(&self, now_ms: i64) -> Option<i64> {
        if self.last_passed_round > 0 && now_ms < self.reply_prompt_quiet_until_ms {
            Some(self.last_passed_round)
        } else {
            None
        }
    }

    pub fn has_unresolved_ineffective_clearance(&mut self, now_ms: i64) -> bool {
        self.expire_cooldowns(now_ms);
        self.unresolved_ineffective_clearance
            || (self.cooldown_is_ineffective && self.cooldown_until_ms > now_ms)
    }

    pub fn is_in_cooldown(&mut self, now_ms: i64) -> bool {
        self.expire_cooldowns(now_ms);
        self.cooldown_until_ms > now_ms
    }

    pub fn clear_cooldown_for_manual_verify(&mut self) {
        self.consecutive_failures = 0;
        self.failure_counted_round = None;
        self.cooldown_until_ms = 0;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until_ms = 0;
        self.unresolved_ineffective_clearance = false;
        self.last_passed_at_ms = 0;
    }

    pub fn record_manual_verify_completed(&mut self, now_ms: i64) -> i64 {
        self.consecutive_failures = 0;
        self.failure_counted_round = None;
        self.cooldown_until_ms = 0;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until_ms = 0;
        self.unresolved_ineffective_clearance = false;
        if self.active_round.is_none() {
            self.round += 1;
            self.last_passed_round = self.round;
            self.last_passed_at_ms = now_ms;
            self.reply_prompt_quiet_until_ms = now_ms + VERIFY_REPLY_PROMPT_QUIET_MS;
        }
        self.last_passed_round
    }

    pub fn upgrade_active(&mut self, upgrade_to: Option<i32>) -> Value {
        let Some(active_r) = self.active_round else {
            return json!({ "active": false });
        };
        let mut upgraded = false;
        if let Some(lvl) = upgrade_to {
            if lvl > self.active_presentation {
                self.active_presentation = lvl;
                upgraded = true;
            }
        }
        json!({
            "active": true,
            "round": active_r,
            "presentation": self.active_presentation,
            "upgraded": upgraded
        })
    }

    pub fn join_or_start(
        &mut self,
        requested_level: i32,
        now_ms: i64,
        is_post_pass_replay: bool,
    ) -> Value {
        if let Some(active_r) = self.active_round {
            let mut upgraded = false;
            if requested_level > self.active_presentation {
                self.active_presentation = requested_level;
                upgraded = true;
            }
            return json!({
                "kind": "follower",
                "round": active_r,
                "presentation": self.active_presentation,
                "upgraded": upgraded
            });
        }

        self.expire_cooldowns(now_ms);
        // MANUAL == 3
        if requested_level != 3 {
            if self.cooldown_until_ms > now_ms {
                return json!({
                    "kind": "blocked",
                    "remainMs": self.cooldown_until_ms - now_ms,
                    "ineffective": self.cooldown_is_ineffective
                });
            }
            // SILENT == 0
            if requested_level == 0 && self.silent_backoff_until_ms > now_ms {
                return json!({
                    "kind": "blocked",
                    "remainMs": self.silent_backoff_until_ms - now_ms,
                    "ineffective": false
                });
            }
            if !is_post_pass_replay
                && self.last_passed_at_ms > 0
                && (now_ms - self.last_passed_at_ms) <= VERIFY_RECENT_PASS_COALESCE_MS
            {
                return json!({
                    "kind": "recent_pass",
                    "round": self.last_passed_round
                });
            }
        }

        self.round += 1;
        self.active_round = Some(self.round);
        self.active_presentation = requested_level;
        json!({
            "kind": "leader",
            "round": self.round,
            "presentation": requested_level
        })
    }

    pub fn finish_flight(
        &mut self,
        round: i64,
        passed: bool,
        final_level: i32,
        now_ms: i64,
        abandoned: bool,
    ) -> Value {
        if self.active_round != Some(round) {
            return json!({
                "matched": false,
                "passed": false,
                "round": round,
                "ineffectiveBlocked": false,
                "cooldownRemainMs": 0
            });
        }
        self.active_round = None;
        self.active_presentation = 0;

        if !passed && abandoned {
            // Passive abort never counts as a failure or backoff.
        } else if passed {
            self.consecutive_failures = 0;
            self.failure_counted_round = None;
            self.cooldown_until_ms = 0;
            self.cooldown_is_ineffective = false;
            self.silent_backoff_until_ms = 0;
            self.last_passed_round = round;
            self.last_passed_at_ms = now_ms;
            self.reply_prompt_quiet_until_ms = now_ms + VERIFY_REPLY_PROMPT_QUIET_MS;
        } else if final_level == 0 {
            self.silent_backoff_until_ms = now_ms + VERIFY_SILENT_BACKOFF_MS;
        } else {
            self.record_round_failure_locked(Some(round), now_ms);
        }

        let remain = (self.cooldown_until_ms - now_ms).max(0);
        json!({
            "matched": true,
            "passed": passed,
            "round": round,
            "ineffectiveBlocked": self.cooldown_is_ineffective && remain > 0,
            "cooldownRemainMs": remain
        })
    }

    fn record_round_failure_locked(&mut self, round: Option<i64>, now_ms: i64) {
        if let Some(r) = round {
            if self.failure_counted_round == Some(r) {
                return;
            }
            self.failure_counted_round = Some(r);
        }
        self.consecutive_failures += 1;
        if self.consecutive_failures >= VERIFY_MAX_FAILURES_BEFORE_COOLDOWN {
            self.cooldown_until_ms = now_ms + VERIFY_FAILURE_COOLDOWN_MS;
            self.cooldown_is_ineffective = false;
        }
    }

    pub fn record_round_failure(&mut self, round: Option<i64>, now_ms: i64) -> i64 {
        self.record_round_failure_locked(round, now_ms);
        (self.cooldown_until_ms - now_ms).max(0)
    }

    pub fn record_ineffective_clearance(&mut self, round: i64, now_ms: i64) -> i64 {
        if round == self.round && round == self.last_passed_round && self.last_passed_at_ms > 0 {
            self.unresolved_ineffective_clearance = true;
            self.failure_counted_round = Some(round);
            self.consecutive_failures = VERIFY_MAX_FAILURES_BEFORE_COOLDOWN;
            self.cooldown_until_ms = now_ms + VERIFY_INEFFECTIVE_COOLDOWN_MS;
            self.cooldown_is_ineffective = true;
            self.last_passed_at_ms = 0;
        }
        (self.cooldown_until_ms - now_ms).max(0)
    }

    pub fn reset_on_healthy_response(&mut self) {
        self.consecutive_failures = 0;
        self.failure_counted_round = None;
        self.cooldown_until_ms = 0;
        self.cooldown_is_ineffective = false;
        self.silent_backoff_until_ms = 0;
        self.unresolved_ineffective_clearance = false;
    }

    pub fn reset_on_session_change(&mut self, otp_start_passed_round: Option<i64>) {
        self.reset_on_healthy_response();
        self.last_passed_at_ms = 0;
        if otp_start_passed_round.is_none_or(|start| self.last_passed_round <= start) {
            self.reply_prompt_quiet_until_ms = 0;
        }
    }

    pub fn abort_active_round(&mut self, round: Option<i64>) {
        if round.is_none() || self.active_round == round {
            self.active_round = None;
            self.active_presentation = 0;
        }
    }

    pub fn reset_for_testing(&mut self) {
        self.active_round = None;
        self.active_presentation = 0;
        self.round = 0;
        self.last_passed_round = 0;
        self.reset_on_session_change(None);
    }

    pub fn snapshot(&self, now_ms: i64) -> Value {
        let last_passed_age_secs = if self.last_passed_at_ms > 0 {
            Some((now_ms - self.last_passed_at_ms).max(0) / 1_000)
        } else {
            None
        };
        json!({
            "active": self.active_round.is_some(),
            "round": self.round,
            "consecutiveFailures": self.consecutive_failures,
            "cooldownRemainMs": (self.cooldown_until_ms - now_ms).max(0),
            "cooldownIsIneffective": self.cooldown_is_ineffective && self.cooldown_until_ms > now_ms,
            "silentBackoffRemainMs": (self.silent_backoff_until_ms - now_ms).max(0),
            "lastPassedAgeSecs": last_passed_age_secs,
            "lastPassedRound": self.last_passed_round
        })
    }
}

#[allow(clippy::too_many_arguments)]
pub fn silent_verify_decide(
    trigger: &str,
    signal: &str,
    elapsed_ms: i64,
    app_foreground: bool,
    user_requested_panel: bool,
    is_foreground_write: bool,
    is_user_dismiss_snoozed: bool,
    is_user_actively_typing: bool,
) -> Value {
    if signal == "PASSED" {
        return json!({ "step": "pass" });
    }
    if signal == "GONE" {
        return json!({ "step": "fail", "reason": "webview_gone" });
    }
    if !app_foreground {
        return json!({ "step": "abandon", "reason": "app_backgrounded" });
    }
    if user_requested_panel {
        return json!({ "step": "escalate", "reason": "user_expanded_pill" });
    }
    let is_prewarm = trigger == "PREWARM";
    if signal == "INTERACTIVE_REQUIRED" {
        if is_user_dismiss_snoozed {
            return json!({ "step": "abandon", "reason": "snoozed_by_user_dismiss" });
        }
        if is_foreground_write {
            return json!({ "step": "escalate", "reason": "interactive_required" });
        }
        if is_prewarm {
            return json!({ "step": "abandon", "reason": "background_requires_user" });
        }
        if is_user_actively_typing {
            return json!({ "step": "hold_for_typing" });
        }
        return json!({ "step": "escalate", "reason": "interactive_required" });
    }
    let budget = if is_prewarm {
        SILENT_PREWARM_BUDGET_MS
    } else {
        SILENT_FOREGROUND_BUDGET_MS
    };
    if elapsed_ms >= budget {
        if is_prewarm {
            return json!({ "step": "abandon", "reason": "prewarm_timeout" });
        }
        if is_user_dismiss_snoozed {
            return json!({ "step": "abandon", "reason": "snoozed_by_user_dismiss" });
        }
        if !is_foreground_write && is_user_actively_typing {
            return json!({ "step": "hold_for_typing" });
        }
        return json!({ "step": "escalate", "reason": "foreground_budget_exhausted" });
    }
    json!({ "step": "continue" })
}

pub fn manual_force_refresh_evaluate_outcome(
    force_refresh: bool,
    fresh_clearance: Option<&str>,
    purged_stale: &[String],
    origin_reached: bool,
    has_challenge_or_widget: bool,
    csrf_probe_status: Option<i32>,
    csrf_probe_challenged: bool,
) -> &'static str {
    if !force_refresh {
        return if origin_reached && !has_challenge_or_widget {
            "PASS_NEW_TICKET"
        } else {
            "WAIT_FOR_CHALLENGE"
        };
    }
    if has_challenge_or_widget || !origin_reached {
        return "WAIT_FOR_CHALLENGE";
    }
    let clean_fresh = fresh_clearance.unwrap_or("").trim();
    if !clean_fresh.is_empty() {
        return if purged_stale.iter().any(|s| s.trim() == clean_fresh) {
            "REJECT_STALE_UNCHANGED"
        } else {
            "PASS_NEW_TICKET"
        };
    }
    if csrf_probe_challenged || csrf_probe_status.is_some_and(|st| !(200..=299).contains(&st)) {
        return "REJECT_CHALLENGED_OR_FAILED";
    }
    "PASS_CLEAN_IP_NO_COOKIE"
}

pub fn evaluate_rotated_xhr_probe(
    status: i32,
    challenged: bool,
    candidate_rotated: bool,
    candidate_post_challenge_navs: i32,
    transient_retry_count: i32,
    max_transient_retries: i32,
) -> &'static str {
    if (200..=299).contains(&status) && !challenged {
        "CONFIRMED_PASS"
    } else if status <= 0 {
        "TRANSIENT_ABORT_RETRYABLE"
    } else if status == 429 {
        if transient_retry_count < max_transient_retries {
            "TRANSIENT_ABORT_RETRYABLE"
        } else if candidate_rotated && candidate_post_challenge_navs >= 1 {
            "ADOPT_ROTATED_UNDER_RATE_LIMIT"
        } else {
            "REJECT_DO_NOT_REPOLL"
        }
    } else if (500..=599).contains(&status) {
        if transient_retry_count < max_transient_retries {
            "TRANSIENT_ABORT_RETRYABLE"
        } else {
            "REJECT_DO_NOT_REPOLL"
        }
    } else if status == 403 || challenged {
        "REJECT_MARK_CHALLENGED"
    } else {
        "REJECT_DO_NOT_REPOLL"
    }
}

#[allow(clippy::too_many_arguments)]
pub fn should_hold_post_challenge_confirm_mask(
    post_challenge_nav_count: i32,
    elapsed_since_post_challenge_nav_ms: i64,
    has_unfailed_rotated_candidate: bool,
    is_rotated_probe_in_flight: bool,
    document_ready: bool,
    elapsed_since_doc_ready_ms: i64,
    settle_grace_ms: i64,
    max_confirm_hold_ms: i64,
) -> bool {
    if post_challenge_nav_count < 1 {
        return false;
    }
    let safe_nav_elapsed = elapsed_since_post_challenge_nav_ms.max(0);
    if safe_nav_elapsed >= max_confirm_hold_ms {
        return false;
    }
    if !document_ready {
        return true;
    }
    if elapsed_since_doc_ready_ms.max(0) < settle_grace_ms {
        return true;
    }
    is_rotated_probe_in_flight || has_unfailed_rotated_candidate
}

pub fn strip_rejected_stale_clearance(raw_cookies: &str, purged_stale: &[String]) -> String {
    if raw_cookies.trim().is_empty() || purged_stale.is_empty() {
        return raw_cookies.to_string();
    }
    let stale_set: HashSet<&str> = purged_stale.iter().map(|s| s.trim()).collect();
    let kept: Vec<&str> = raw_cookies
        .split(';')
        .filter_map(|part| {
            let trimmed = part.trim();
            if trimmed.is_empty() {
                return None;
            }
            if let Some((name, val)) = trimmed.split_once('=') {
                if name.trim().eq_ignore_ascii_case("cf_clearance")
                    && stale_set.contains(val.trim())
                {
                    return None;
                }
            }
            Some(trimmed)
        })
        .collect();
    kept.join("; ")
}

pub fn build_expired_set_cookie_spec(cookie_name: &str, raw_attrs: &str) -> String {
    let clean_name = cookie_name.trim();
    let preserved: Vec<&str> = raw_attrs
        .split(';')
        .map(str::trim)
        .filter(|seg| {
            if seg.is_empty() {
                return false;
            }
            let attr = seg.split('=').next().unwrap_or("").trim();
            !attr.eq_ignore_ascii_case("expires") && !attr.eq_ignore_ascii_case("max-age")
        })
        .collect();
    let has_path = preserved.iter().any(|s| {
        s.split('=')
            .next()
            .unwrap_or("")
            .trim()
            .eq_ignore_ascii_case("path")
    });
    let has_secure = preserved.iter().any(|s| s.eq_ignore_ascii_case("secure"));
    let mut parts: Vec<String> = preserved.into_iter().map(str::to_string).collect();
    if !has_path {
        parts.push("Path=/".to_string());
    }
    if !has_secure {
        parts.push("Secure".to_string());
    }
    parts.push("Max-Age=0".to_string());
    parts.push("Expires=Thu, 01 Jan 1970 00:00:00 GMT".to_string());
    format!("{clean_name}=; {}", parts.join("; "))
}

// ============================================================================
// Routing, NetworkSignature, NetworkHistory, WebView Recycle, Session Cookies
// ============================================================================

pub fn normalize_dns_server_list_signature(raw_dns_csv: &str) -> String {
    let mut saw_link_local = false;
    let mut kept: Vec<String> = Vec::new();
    for raw_entry in raw_dns_csv.split(',') {
        let trimmed = raw_entry.trim();
        if trimmed.is_empty() {
            continue;
        }
        let no_zone = trimmed.split('%').next().unwrap_or("").trim();
        if no_zone.is_empty() {
            continue;
        }
        let lower = no_zone.to_ascii_lowercase();
        let bytes = lower.as_bytes();
        let is_ipv6_link_local = bytes.len() >= 5
            && bytes[0] == b'f'
            && bytes[1] == b'e'
            && matches!(bytes[2], b'8' | b'9' | b'a' | b'b')
            && bytes[3].is_ascii_hexdigit()
            && bytes[4] == b':';
        if is_ipv6_link_local {
            saw_link_local = true;
        } else {
            kept.push(no_zone.to_string());
        }
    }
    if kept.is_empty() {
        return if saw_link_local {
            "linklocal".to_string()
        } else {
            String::new()
        };
    }
    kept.sort();
    kept.dedup();
    kept.join(",")
}

pub fn normalize_effective_network_signature(raw_sig: &str) -> String {
    let clean = raw_sig.trim();
    if clean.is_empty() {
        return String::new();
    }
    let parts: Vec<&str> = clean.split('|').collect();
    if parts.len() == 3 {
        let transports: Vec<&str> = parts[0]
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect();
        let iface = parts[1].trim();
        let normalized_dns = normalize_dns_server_list_signature(parts[2]);
        if transports.contains(&"vpn") && !iface.is_empty() && !normalized_dns.is_empty() {
            return format!("vpn|{iface}|{normalized_dns}");
        }
        return format!("{}|{iface}|{normalized_dns}", transports.join(","));
    }
    clean.to_string()
}

fn normalize_effective_network_signature_or_default(raw_sig: &str) -> String {
    let norm = normalize_effective_network_signature(raw_sig);
    if norm.is_empty() {
        "default".to_string()
    } else {
        norm
    }
}

pub fn extract_physical_transport_set(raw_sig: &str) -> String {
    let clean = raw_sig.trim();
    if clean.is_empty() {
        return String::new();
    }
    let first = clean.split('|').next().unwrap_or("");
    let mut items: Vec<String> = first
        .split(',')
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| matches!(s.as_str(), "wifi" | "cell" | "eth"))
        .collect();
    items.sort();
    items.dedup();
    items.join(",")
}

pub fn is_fake_or_tun_ipv4(ip: &str) -> bool {
    let Ok(addr) = ip.trim().parse::<Ipv4Addr>() else {
        return false;
    };
    let [o0, o1, ..] = addr.octets();
    (o0 == 198 && (o1 == 18 || o1 == 19)) || (o0 == 172 && o1 == 19)
}

fn parse_ipv4_str(raw: &str) -> Option<Ipv4Addr> {
    raw.trim()
        .trim_start_matches('[')
        .trim_end_matches(']')
        .parse::<Ipv4Addr>()
        .ok()
}

fn parse_ipv6_str(raw: &str) -> Option<std::net::Ipv6Addr> {
    let clean = raw
        .trim()
        .trim_start_matches('[')
        .trim_end_matches(']')
        .split('%')
        .next()
        .unwrap_or("");
    clean.parse::<std::net::Ipv6Addr>().ok()
}

pub fn classify_system_dns_addresses(addresses: &[String]) -> &'static str {
    if addresses.is_empty() {
        return "UNKNOWN";
    }
    let mut all_public = true;
    for raw in addresses {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            all_public = false;
            continue;
        }
        if let Some(v4) = parse_ipv4_str(trimmed) {
            let [a, b, c, _] = v4.octets();
            // Strictly RFC 2544 `198.18.0.0/15` for system DNS Fake-IP classification (matching
            // v1.1.76 across Android/Desktop/Harmony so corporate/campus/Docker `172.19.0.0/16`
            // DNS resolves to UNKNOWN; local TUN interface helpers still detect `172.19.0.0/16`).
            if a == 198 && (b == 18 || b == 19) {
                return "FAKE_IP";
            }
            let public_v4 = (1..=223).contains(&a)
                && a != 10
                && a != 127
                && !(a == 100 && (64..=127).contains(&b))
                && !(a == 169 && b == 254)
                && !(a == 172 && (16..=31).contains(&b))
                && !(a == 192 && (b == 168 || (b == 0 && (c == 0 || c == 2)) || (b == 88 && c == 99)))
                && !(a == 198 && ((b == 18 || b == 19) || (b == 51 && c == 100)))
                && !(a == 203 && b == 0 && c == 113);
            if !public_v4 {
                all_public = false;
            }
            continue;
        }
        if let Some(v6) = parse_ipv6_str(trimmed) {
            let octets = v6.octets();
            let first = octets[0];
            let second = octets[1];
            let third = octets[2];
            let fourth = octets[3];
            let global_unicast = (0x20..=0x3f).contains(&first)
                && !(first == 0x20 && second == 0x01 && third == 0x0d && fourth == 0xb8);
            if !global_unicast {
                all_public = false;
            }
            continue;
        }
        all_public = false;
    }
    if all_public {
        "PUBLIC"
    } else {
        "UNKNOWN"
    }
}

#[derive(Debug, Clone)]
pub struct FakeIpProbeHistoryState {
    provisional: bool,
    pub detected: bool,
    consecutive_public: i32,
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

pub fn decide_ech_gateway_route(
    mode: &str,
    vpn_now: bool,
    has_sys_proxy: bool,
    upstream_fake_ip_detected: bool,
    has_ipv4_route: bool,
    can_bind_phys: bool,
) -> Value {
    decide_ech_gateway_route_full(
        mode,
        vpn_now,
        has_sys_proxy,
        true,
        upstream_fake_ip_detected,
        has_ipv4_route,
        can_bind_phys,
    )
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

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ForumUnreadNotificationInput {
    #[serde(default)]
    pub id: i32,
    #[serde(default)]
    pub topic_id: i32,
    #[serde(default = "default_forum_unread_post_number")]
    pub post_number: i32,
    #[serde(default)]
    pub read: bool,
    #[serde(default)]
    pub is_private_message: bool,
}

fn default_forum_unread_post_number() -> i32 {
    1
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ForumUnreadInboxRowInput {
    #[serde(default)]
    pub id: i32,
    #[serde(default)]
    pub unseen: bool,
    #[serde(default)]
    pub unread_posts: i32,
    #[serde(default)]
    pub highest_post_number: i32,
    #[serde(default)]
    pub posts_count: i32,
}

/// Pure PM-thread vs notification unread deduplication state machine (`v1.1.68` `ForumUnread.kt`).
#[derive(Debug, Default, Clone)]
pub struct ForumUnreadState {
    published: Option<(i32, i32)>,
    notices: HashMap<i32, i32>,
    inbox: HashMap<i32, i32>,
    summary_pm: i32,
    has_inbox: bool,
    has_page: bool,
    version: i64,
}

impl ForumUnreadState {
    fn snapshot_with_changed(&self, changed: bool) -> Value {
        match self.published {
            Some((notifications, private_messages)) => {
                let total = (notifications as i64 + private_messages as i64)
                    .min(i32::MAX as i64) as i32;
                json!({
                    "hasValue": true,
                    "notifications": notifications,
                    "privateMessages": private_messages,
                    "total": total,
                    "changed": changed,
                    "version": self.version,
                    "summaryPm": self.summary_pm,
                    "hasInbox": self.has_inbox,
                    "hasPage": self.has_page,
                    "noticeCount": self.notices.len(),
                    "inboxCount": self.inbox.len()
                })
            }
            None => json!({
                "hasValue": false,
                "notifications": Value::Null,
                "privateMessages": Value::Null,
                "total": Value::Null,
                "changed": changed,
                "version": self.version,
                "summaryPm": self.summary_pm,
                "hasInbox": self.has_inbox,
                "hasPage": self.has_page,
                "noticeCount": self.notices.len(),
                "inboxCount": self.inbox.len()
            }),
        }
    }

    pub fn snapshot(&self) -> Value {
        self.snapshot_with_changed(false)
    }

    fn publish(&mut self, notifications: i32) -> Value {
        let mut union_keys: HashSet<i32> = HashSet::with_capacity(self.notices.len() + self.inbox.len());
        union_keys.extend(self.notices.keys().copied());
        union_keys.extend(self.inbox.keys().copied());
        let next = (
            notifications.max(0),
            self.summary_pm.max(union_keys.len() as i32),
        );
        let changed = self.published != Some(next);
        if changed {
            self.published = Some(next);
        }
        self.snapshot_with_changed(changed)
    }

    pub fn reset(&mut self) -> Value {
        let had_value = self.published.is_some();
        self.version += 1;
        self.notices.clear();
        self.inbox.clear();
        self.summary_pm = 0;
        self.has_inbox = false;
        self.has_page = false;
        self.published = None;
        self.snapshot_with_changed(had_value)
    }

    pub fn on_summary(&mut self, total: i32, private_messages: Option<i32>) -> Value {
        if !self.has_inbox {
            if let Some(pm) = private_messages {
                self.summary_pm = pm.max(0);
            }
        }
        let regular = if self.has_page {
            self.published.map_or(0, |(n, _)| n)
        } else {
            total - self.summary_pm
        };
        self.publish(regular)
    }

    pub fn on_notifications(
        &mut self,
        items: &[ForumUnreadNotificationInput],
        previous: i32,
        page_size_limit: usize,
    ) -> Value {
        self.version += 1;
        self.has_page = true;
        self.notices.clear();
        for item in items {
            if item.read {
                continue;
            }
            if item.is_private_message {
                let key = if item.topic_id > 0 {
                    item.topic_id
                } else {
                    -item.id
                };
                let floor = item.post_number.max(1);
                let entry = self.notices.entry(key).or_insert(0);
                if floor > *entry {
                    *entry = floor;
                }
            }
        }
        let previous_regular = previous - self.summary_pm.max(self.notices.len() as i32);
        let page_unread = items
            .iter()
            .filter(|i| !i.read && !i.is_private_message)
            .count() as i32;
        let resolved_regular = if items.len() < page_size_limit || items.iter().any(|i| i.read) {
            page_unread
        } else {
            previous_regular.max(0).max(page_unread)
        };
        self.publish(resolved_regular)
    }

    pub fn mark_notifications_read(&mut self) -> Value {
        for (&id, &floor) in &self.notices {
            if id > 0 {
                let entry = self.inbox.entry(id).or_insert(0);
                if floor > *entry {
                    *entry = floor;
                }
            }
        }
        self.on_notifications(&[], 0, 60)
    }

    pub fn on_inbox(
        &mut self,
        rows: &[ForumUnreadInboxRowInput],
        complete: bool,
        fallback: i32,
    ) -> Value {
        self.version += 1;
        self.has_inbox = true;
        if complete {
            self.inbox.clear();
            self.summary_pm = 0;
        }
        for row in rows {
            if row.unseen || row.unread_posts > 0 {
                let floor = if row.unread_posts > 0 {
                    row.highest_post_number.max(row.posts_count).max(1)
                } else {
                    1
                };
                self.inbox.insert(row.id, floor);
            } else {
                self.inbox.remove(&row.id);
                if self.notices.get(&row.id).copied().unwrap_or(0) <= row.highest_post_number {
                    self.notices.remove(&row.id);
                }
            }
        }
        let regular = self.published.map_or(fallback, |(n, _)| n);
        self.publish(regular)
    }

    pub fn mark_topic_read(&mut self, topic_id: i32, floor: i32) -> Value {
        let latest = self
            .notices
            .get(&topic_id)
            .copied()
            .unwrap_or(0)
            .max(self.inbox.get(&topic_id).copied().unwrap_or(0));
        if latest <= 0 || floor < latest {
            return self.snapshot_with_changed(false);
        }
        self.version += 1;
        self.has_inbox = true;
        self.notices.remove(&topic_id);
        self.inbox.remove(&topic_id);
        self.summary_pm = (self.summary_pm - 1).max(0);
        let regular = self.published.map_or(0, |(n, _)| n);
        self.publish(regular)
    }

    pub fn mark_notification_read(&mut self, fallback: i32) -> Value {
        self.version += 1;
        self.has_page = true;
        let base = self.published.map_or(fallback, |(n, _)| n);
        self.publish(base - 1)
    }
}

pub fn reset_scope_forum_unread(scope_name: Option<&str>) {
    let reg = registry();
    let name = scope_name.unwrap_or("default").trim();
    let key = if name.is_empty() { "default" } else { name };
    let scope_opt = reg.scopes.lock().unwrap().get(key).cloned();
    if let Some(scope) = scope_opt {
        scope.forum_unread.lock().unwrap().reset();
    }
}

pub fn should_mitm_host(host: &str) -> bool {
    let clean = host.trim().trim_end_matches('.').to_ascii_lowercase();
    if clean.is_empty() {
        return false;
    }
    clean == "linux.do"
        || clean.ends_with(".linux.do")
        || clean == "ldstatic.com"
        || clean.ends_with(".ldstatic.com")
        || clean == "idcflare.com"
        || clean.ends_with(".idcflare.com")
}

pub fn forum_proxy_applies(
    host: &str,
    http: bool,
    socks: bool,
    pac: bool,
    bypass_entries: &[String],
) -> bool {
    if !http && !socks && !pac {
        return false;
    }
    let target = host.trim().trim_end_matches('.').to_ascii_lowercase();
    for raw in bypass_entries {
        for part in raw.split(['|', ',']) {
            let pattern = part.trim().to_ascii_lowercase();
            if pattern.is_empty() {
                continue;
            }
            let bypassed = if pattern == "*" {
                true
            } else if let Some(rest) = pattern.strip_prefix("*.") {
                target.ends_with(&format!(".{rest}")) || target == rest
            } else if let Some(suffix) = pattern.strip_prefix('*') {
                target.ends_with(suffix)
            } else if let Some(prefix) = pattern.strip_suffix('*') {
                target.starts_with(prefix)
            } else {
                target == pattern
            };
            if bypassed {
                return false;
            }
        }
    }
    true
}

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
struct NetworkHistoryDiskStore {
    app_build: i64,
    salt: String,
    entries: Vec<NetworkHistoryEntryRecord>,
}

#[derive(Debug, Clone)]
pub struct NetworkHistoryState {
    store: NetworkHistoryDiskStore,
}

fn is_hex64(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

fn random_hex32() -> String {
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

#[derive(Debug, Default, Clone)]
pub struct TopicLastViewedFloorStoreState {
    entries: Vec<(i32, i32)>,
    dirty: bool,
}

impl TopicLastViewedFloorStoreState {
    pub fn record(&mut self, topic_id: i32, floor: i32, touch_on_same: bool) -> bool {
        if topic_id <= 0 || floor <= 0 {
            return false;
        }
        if let Some(pos) = self.entries.iter().position(|&(tid, _)| tid == topic_id) {
            if self.entries[pos].1 == floor {
                if touch_on_same && pos + 1 != self.entries.len() {
                    let item = self.entries.remove(pos);
                    self.entries.push(item);
                    self.dirty = true;
                }
                return false;
            }
            self.entries.remove(pos);
        }
        self.entries.push((topic_id, floor));
        while self.entries.len() > FLOOR_STORE_MAX_ENTRIES {
            self.entries.remove(0);
        }
        self.dirty = true;
        true
    }

    pub fn get(&mut self, topic_id: i32) -> Option<i32> {
        if topic_id <= 0 {
            return None;
        }
        let pos = self.entries.iter().position(|&(tid, _)| tid == topic_id)?;
        let item = self.entries.remove(pos);
        let floor = item.1;
        self.entries.push(item);
        Some(floor)
    }

    pub fn remove(&mut self, topic_id: i32, persist_now: bool) -> (bool, Option<String>) {
        if topic_id <= 0 {
            return (false, None);
        }
        let Some(pos) = self.entries.iter().position(|&(tid, _)| tid == topic_id) else {
            return (false, None);
        };
        self.entries.remove(pos);
        self.dirty = true;
        if persist_now {
            self.dirty = false;
            (true, Some(self.export()))
        } else {
            (true, None)
        }
    }

    pub fn clear(&mut self, persist: bool) -> Option<String> {
        let had = !self.entries.is_empty() || self.dirty;
        self.entries.clear();
        self.dirty = false;
        if persist && had {
            Some(String::new())
        } else {
            None
        }
    }

    pub fn export(&self) -> String {
        self.entries
            .iter()
            .filter(|&&(tid, floor)| tid > 0 && floor > 0)
            .map(|&(tid, floor)| format!("{tid}:{floor}"))
            .collect::<Vec<_>>()
            .join(",")
    }

    pub fn restore(&mut self, encoded: Option<&str>) {
        self.entries.clear();
        self.dirty = false;
        let raw = encoded.unwrap_or("").trim();
        if raw.is_empty() {
            return;
        }
        for token in raw.split(',') {
            let trimmed = token.trim();
            let Some((tid_s, floor_s)) = trimmed.split_once(':') else {
                continue;
            };
            let Ok(tid) = tid_s.trim().parse::<i32>() else {
                continue;
            };
            let Ok(floor) = floor_s.trim().parse::<i32>() else {
                continue;
            };
            if tid <= 0 || floor <= 0 {
                continue;
            }
            if let Some(pos) = self.entries.iter().position(|&(t, _)| t == tid) {
                self.entries.remove(pos);
            }
            self.entries.push((tid, floor));
            while self.entries.len() > FLOOR_STORE_MAX_ENTRIES {
                self.entries.remove(0);
            }
        }
    }

    pub fn flush_pending_persist(&mut self) -> Option<String> {
        if !self.dirty {
            return None;
        }
        self.dirty = false;
        Some(self.export())
    }
}

fn clamp_resume_floor(floor: i32, highest_post_number: i32) -> Option<i32> {
    let clamped = if highest_post_number > 1 {
        floor.clamp(1, highest_post_number)
    } else {
        floor.max(1)
    };
    (clamped > 1).then_some(clamped)
}

#[allow(clippy::too_many_arguments)]
pub fn resolve_topic_open_floor(
    explicit_target_floor: Option<i32>,
    is_manual_retry: bool,
    bypass_cache: bool,
    open_tab_floor: Option<i32>,
    remember_reading_floor: bool,
    local_last_viewed_floor: Option<i32>,
    server_last_read_floor: Option<i32>,
    highest_post_number: i32,
) -> (Option<i32>, bool) {
    if let Some(explicit) = explicit_target_floor.filter(|&f| f > 0) {
        return (Some(explicit), false);
    }
    if is_manual_retry || bypass_cache {
        return (None, false);
    }
    if let Some(tab_floor) = open_tab_floor.filter(|&f| f > 1) {
        return (clamp_resume_floor(tab_floor, highest_post_number), false);
    }
    if !remember_reading_floor {
        return (None, false);
    }
    if let Some(local_floor) = local_last_viewed_floor {
        if local_floor <= 1 {
            return (None, false);
        }
        let target = clamp_resume_floor(local_floor, highest_post_number);
        return (target, target.is_some());
    }
    if let Some(server_floor) = server_last_read_floor.filter(|&f| f > 1) {
        let target = clamp_resume_floor(server_floor, highest_post_number);
        return (target, target.is_some());
    }
    (None, false)
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VisibleFloorSliceIn {
    pub floor: i32,
    pub offset_px: i32,
    pub size_px: i32,
}

pub fn resolve_anchor_visible_floor(
    first_visible_item_index: i32,
    first_visible_item_scroll_offset: i32,
    first_loaded_floor: Option<i32>,
    slices: &[VisibleFloorSliceIn],
    viewport_start_offset: i32,
) -> Option<i32> {
    if first_visible_item_index == 0
        && first_visible_item_scroll_offset == 0
        && first_loaded_floor == Some(1)
    {
        return Some(1);
    }
    if slices.is_empty() {
        return if first_visible_item_index == 0 && first_loaded_floor == Some(1) {
            Some(1)
        } else {
            None
        };
    }
    for (idx, slice) in slices.iter().enumerate() {
        let has_next = idx + 1 < slices.len();
        if !has_next {
            return Some(slice.floor);
        }
        let visible_px = (slice.offset_px + slice.size_px) - viewport_start_offset;
        if visible_px <= 0 {
            continue;
        }
        let threshold = if slice.size_px > 0 {
            (slice.size_px / 3).min(48)
        } else {
            0
        };
        if visible_px >= threshold {
            return Some(slice.floor);
        }
    }
    slices.last().map(|s| s.floor)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PinnedTopicEntryRecord {
    pub topic_id: i32,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub category_name: String,
    #[serde(default)]
    pub pinned_at_ms: i64,
    #[serde(default)]
    pub category_color_hex: String,
    #[serde(default)]
    pub category_restricted: bool,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub author_username: String,
    #[serde(default)]
    pub author_avatar_template: String,
    #[serde(default)]
    pub op_verified: bool,
}

#[derive(Debug, Default, Clone)]
pub struct PinnedTopicsStoreState {
    pub entries: Vec<PinnedTopicEntryRecord>,
}

impl PinnedTopicsStoreState {
    const MAX_TITLE_LEN: usize = 160;
    const MAX_CAT_LEN: usize = 48;
    const MAX_COLOR_LEN: usize = 16;
    const MAX_TAG_LEN: usize = 36;
    const MAX_TAGS_PER_TOPIC: usize = 5;
    const MAX_USERNAME_LEN: usize = 64;
    const MAX_AVATAR_LEN: usize = 300;

    fn sanitize_field(raw: &str, max_chars: usize) -> String {
        let mut out = String::new();
        let mut prev_space = true;
        let mut chars_count = 0usize;
        for ch in raw.chars() {
            if ch < ' ' || ch == '\u{007f}' || ch.is_whitespace() {
                if !prev_space && chars_count < max_chars {
                    out.push(' ');
                    chars_count += 1;
                    prev_space = true;
                }
            } else {
                if chars_count >= max_chars {
                    break;
                }
                out.push(ch);
                chars_count += 1;
                prev_space = false;
            }
        }
        out.trim().to_string()
    }

    fn sanitize_tags(raw: &[String]) -> Vec<String> {
        let mut seen: HashSet<String> = HashSet::new();
        let mut out: Vec<String> = Vec::new();
        for item in raw {
            let clean = Self::sanitize_field(item, Self::MAX_TAG_LEN);
            if clean.is_empty() {
                continue;
            }
            let lower = clean.to_lowercase();
            if seen.insert(lower) {
                out.push(clean);
                if out.len() >= Self::MAX_TAGS_PER_TOPIC {
                    break;
                }
            }
        }
        out
    }

    fn normalize_list(raw: Vec<PinnedTopicEntryRecord>) -> Vec<PinnedTopicEntryRecord> {
        let mut seen: HashSet<i32> = HashSet::new();
        let mut out: Vec<PinnedTopicEntryRecord> = Vec::new();
        for item in raw {
            if item.topic_id <= 0 || !seen.insert(item.topic_id) {
                continue;
            }
            let title_s = Self::sanitize_field(&item.title, Self::MAX_TITLE_LEN);
            let title = if title_s.is_empty() {
                format!("话题 #{}", item.topic_id)
            } else {
                title_s
            };
            let author = Self::sanitize_field(&item.author_username, Self::MAX_USERNAME_LEN);
            out.push(PinnedTopicEntryRecord {
                topic_id: item.topic_id,
                title,
                category_name: Self::sanitize_field(&item.category_name, Self::MAX_CAT_LEN),
                pinned_at_ms: item.pinned_at_ms.max(0),
                category_color_hex: Self::sanitize_field(
                    &item.category_color_hex,
                    Self::MAX_COLOR_LEN,
                ),
                category_restricted: item.category_restricted,
                tags: Self::sanitize_tags(&item.tags),
                op_verified: item.op_verified && !author.is_empty(),
                author_username: author,
                author_avatar_template: Self::sanitize_field(
                    &item.author_avatar_template,
                    Self::MAX_AVATAR_LEN,
                ),
            });
            if out.len() >= PINNED_TOPICS_MAX_ITEMS {
                break;
            }
        }
        out
    }

    pub fn parse_topic_id_from_input(raw: &str) -> Option<i32> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return None;
        }
        if trimmed.bytes().all(|b| b.is_ascii_digit()) {
            return trimmed.parse::<i32>().ok().filter(|&id| id > 0);
        }
        let lower = trimmed.to_ascii_lowercase();
        let path = if let Some(rest) = lower.strip_prefix("https://linux.do") {
            rest
        } else if let Some(rest) = lower.strip_prefix("https://www.linux.do") {
            rest
        } else if let Some(rest) = lower.strip_prefix("http://linux.do") {
            rest
        } else if let Some(rest) = lower.strip_prefix("http://www.linux.do") {
            rest
        } else if lower.starts_with('/') {
            lower.as_str()
        } else {
            return None;
        };
        let rest = path.strip_prefix("/t/")?;
        let no_qf = rest.split(['?', '#']).next().unwrap_or("");
        let mut segs = no_qf.split('/').filter(|s| !s.is_empty());
        let first = segs.next()?;
        if first.bytes().all(|b| b.is_ascii_digit()) {
            return first.parse::<i32>().ok().filter(|&id| id > 0);
        }
        let second = segs.next()?;
        if second.bytes().all(|b| b.is_ascii_digit()) {
            return second.parse::<i32>().ok().filter(|&id| id > 0);
        }
        None
    }

    pub fn export_str(&self) -> String {
        if self.entries.is_empty() {
            String::new()
        } else {
            serde_json::to_string(&self.entries).unwrap_or_default()
        }
    }

    pub fn is_pinned(&self, topic_id: i32) -> bool {
        topic_id > 0 && self.entries.iter().any(|e| e.topic_id == topic_id)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn toggle(
        &mut self,
        topic_id: i32,
        title: &str,
        category_name: &str,
        now_ms: i64,
        category_color_hex: &str,
        category_restricted: bool,
        tags: &[String],
        author_username: &str,
        author_avatar_template: &str,
        op_verified: bool,
    ) -> (bool, String) {
        if topic_id <= 0 {
            return (false, self.export_str());
        }
        if self.is_pinned(topic_id) {
            self.entries.retain(|e| e.topic_id != topic_id);
            return (false, self.export_str());
        }
        let clean_author = Self::sanitize_field(author_username, Self::MAX_USERNAME_LEN);
        let title_s = Self::sanitize_field(title, Self::MAX_TITLE_LEN);
        let entry = PinnedTopicEntryRecord {
            topic_id,
            title: if title_s.is_empty() {
                format!("话题 #{topic_id}")
            } else {
                title_s
            },
            category_name: Self::sanitize_field(category_name, Self::MAX_CAT_LEN),
            pinned_at_ms: now_ms.max(0),
            category_color_hex: Self::sanitize_field(category_color_hex, Self::MAX_COLOR_LEN),
            category_restricted,
            tags: Self::sanitize_tags(tags),
            op_verified: op_verified && !clean_author.is_empty(),
            author_username: clean_author,
            author_avatar_template: Self::sanitize_field(
                author_avatar_template,
                Self::MAX_AVATAR_LEN,
            ),
        };
        let mut combined = Vec::with_capacity(self.entries.len() + 1);
        combined.push(entry);
        combined.extend(self.entries.iter().cloned());
        self.entries = Self::normalize_list(combined);
        (true, self.export_str())
    }

    #[allow(clippy::too_many_arguments)]
    pub fn pin(
        &mut self,
        topic_id: i32,
        title: &str,
        category_name: &str,
        now_ms: i64,
        category_color_hex: &str,
        category_restricted: bool,
        tags: &[String],
        author_username: &str,
        author_avatar_template: &str,
        op_verified: bool,
    ) -> Option<String> {
        if topic_id <= 0 {
            return None;
        }
        let existing = self.entries.iter().find(|e| e.topic_id == topic_id).cloned();
        let s_title = Self::sanitize_field(title, Self::MAX_TITLE_LEN);
        let resolved_title = if !s_title.is_empty() {
            s_title
        } else if let Some(ref ex) = existing {
            if !ex.title.is_empty() {
                ex.title.clone()
            } else {
                format!("话题 #{topic_id}")
            }
        } else {
            format!("话题 #{topic_id}")
        };
        let s_cat = Self::sanitize_field(category_name, Self::MAX_CAT_LEN);
        let resolved_cat = if !s_cat.is_empty() {
            s_cat
        } else {
            existing.as_ref().map(|e| e.category_name.clone()).unwrap_or_default()
        };
        let s_color = Self::sanitize_field(category_color_hex, Self::MAX_COLOR_LEN);
        let resolved_color = if !s_color.is_empty() {
            s_color
        } else {
            existing
                .as_ref()
                .map(|e| e.category_color_hex.clone())
                .unwrap_or_default()
        };
        let s_tags = Self::sanitize_tags(tags);
        let resolved_tags = if !s_tags.is_empty() {
            s_tags
        } else {
            existing.as_ref().map(|e| e.tags.clone()).unwrap_or_default()
        };
        let s_author = Self::sanitize_field(author_username, Self::MAX_USERNAME_LEN);
        let s_avatar = Self::sanitize_field(author_avatar_template, Self::MAX_AVATAR_LEN);
        let author_changed = !s_author.is_empty()
            && existing.as_ref().is_some_and(|e| {
                !e.author_username.is_empty()
                    && e.author_username.to_lowercase() != s_author.to_lowercase()
            });
        let resolved_author = if !s_author.is_empty() {
            s_author
        } else {
            existing
                .as_ref()
                .map(|e| e.author_username.clone())
                .unwrap_or_default()
        };
        let resolved_avatar = if !s_avatar.is_empty() {
            s_avatar
        } else if author_changed {
            String::new()
        } else {
            existing
                .as_ref()
                .map(|e| e.author_avatar_template.clone())
                .unwrap_or_default()
        };
        let resolved_op = if author_changed {
            op_verified && !resolved_author.is_empty()
        } else {
            (op_verified || existing.as_ref().is_some_and(|e| e.op_verified))
                && !resolved_author.is_empty()
        };
        let entry = PinnedTopicEntryRecord {
            topic_id,
            title: resolved_title,
            category_name: resolved_cat,
            pinned_at_ms: existing
                .as_ref()
                .map(|e| e.pinned_at_ms)
                .filter(|&t| t > 0)
                .unwrap_or_else(|| now_ms.max(0)),
            category_color_hex: resolved_color,
            category_restricted: category_restricted
                || existing.as_ref().is_some_and(|e| e.category_restricted),
            tags: resolved_tags,
            author_username: resolved_author,
            author_avatar_template: resolved_avatar,
            op_verified: resolved_op,
        };
        let mut combined = vec![entry];
        combined.extend(self.entries.iter().filter(|e| e.topic_id != topic_id).cloned());
        self.entries = Self::normalize_list(combined);
        Some(self.export_str())
    }

    #[allow(clippy::too_many_arguments)]
    pub fn update_metadata_if_pinned(
        &mut self,
        topic_id: i32,
        title: &str,
        category_name: &str,
        category_color_hex: &str,
        category_restricted: bool,
        tags: &[String],
        author_username: &str,
        author_avatar_template: &str,
        op_verified: bool,
    ) -> (bool, String) {
        if topic_id <= 0 {
            return (false, self.export_str());
        }
        let s_title = Self::sanitize_field(title, Self::MAX_TITLE_LEN);
        let s_cat = Self::sanitize_field(category_name, Self::MAX_CAT_LEN);
        let s_color = Self::sanitize_field(category_color_hex, Self::MAX_COLOR_LEN);
        let s_tags = Self::sanitize_tags(tags);
        let s_author = Self::sanitize_field(author_username, Self::MAX_USERNAME_LEN);
        let s_avatar = Self::sanitize_field(author_avatar_template, Self::MAX_AVATAR_LEN);
        if s_title.is_empty()
            && s_cat.is_empty()
            && s_color.is_empty()
            && !category_restricted
            && s_tags.is_empty()
            && s_author.is_empty()
            && s_avatar.is_empty()
            && !op_verified
        {
            return (false, self.export_str());
        }
        let Some(idx) = self.entries.iter().position(|e| e.topic_id == topic_id) else {
            return (false, self.export_str());
        };
        let existing = self.entries[idx].clone();
        let author_changed = !s_author.is_empty()
            && !existing.author_username.is_empty()
            && existing.author_username.to_lowercase() != s_author.to_lowercase();
        let resolved_author = if !s_author.is_empty() {
            s_author
        } else {
            existing.author_username.clone()
        };
        let resolved_avatar = if !s_avatar.is_empty() {
            s_avatar
        } else if author_changed {
            String::new()
        } else {
            existing.author_avatar_template.clone()
        };
        let resolved_op = if author_changed {
            op_verified && !resolved_author.is_empty()
        } else {
            (existing.op_verified || op_verified) && !resolved_author.is_empty()
        };
        let next = PinnedTopicEntryRecord {
            topic_id,
            title: if !s_title.is_empty() {
                s_title
            } else {
                existing.title.clone()
            },
            category_name: if !s_cat.is_empty() {
                s_cat
            } else {
                existing.category_name.clone()
            },
            pinned_at_ms: existing.pinned_at_ms,
            category_color_hex: if !s_color.is_empty() {
                s_color
            } else {
                existing.category_color_hex.clone()
            },
            category_restricted: category_restricted || existing.category_restricted,
            tags: if !s_tags.is_empty() {
                s_tags
            } else {
                existing.tags.clone()
            },
            author_username: resolved_author,
            author_avatar_template: resolved_avatar,
            op_verified: resolved_op,
        };
        if next == existing {
            return (false, self.export_str());
        }
        self.entries[idx] = next;
        (true, self.export_str())
    }

    pub fn unpin(&mut self, topic_id: i32) -> (bool, String) {
        if topic_id <= 0 {
            return (false, self.export_str());
        }
        let before = self.entries.len();
        self.entries.retain(|e| e.topic_id != topic_id);
        (self.entries.len() != before, self.export_str())
    }

    pub fn move_entry(&mut self, topic_id: i32, move_up: bool) -> (bool, String) {
        if topic_id <= 0 {
            return (false, self.export_str());
        }
        let Some(idx) = self.entries.iter().position(|e| e.topic_id == topic_id) else {
            return (false, self.export_str());
        };
        let target = if move_up {
            idx.checked_sub(1)
        } else if idx + 1 < self.entries.len() {
            Some(idx + 1)
        } else {
            None
        };
        let Some(target_idx) = target else {
            return (false, self.export_str());
        };
        let moved = self.entries.remove(idx);
        self.entries.insert(target_idx, moved);
        (true, self.export_str())
    }

    pub fn restore(&mut self, encoded: Option<&str>) {
        let raw = encoded.unwrap_or("").trim();
        if raw.is_empty() {
            self.entries.clear();
            return;
        }
        let Ok(arr) = serde_json::from_str::<Vec<Value>>(raw) else {
            self.entries.clear();
            return;
        };
        let parsed: Vec<PinnedTopicEntryRecord> = arr
            .into_iter()
            .filter_map(|v| serde_json::from_value::<PinnedTopicEntryRecord>(v).ok())
            .collect();
        self.entries = Self::normalize_list(parsed);
    }

    pub fn clear(&mut self, persist: bool) -> bool {
        let had = !self.entries.is_empty();
        self.entries.clear();
        persist && had
    }
}

// ============================================================================
// Global Engine State & Handle Registry
// ============================================================================

#[derive(Debug, Default)]
pub struct UnifiedNetEngineState {
    server_rate_limit_until_ms: i64,
    background_read_wait_until_ms: i64,
    media_cooldown_until_ms: i64,
    rate_limit_epoch: i64,
    fg_challenge_429_cooldown_until_ms: i64,
    cf_block_until_ms: i64,
    verify_attention_needed: bool,
    fg_probe_in_flight: bool,
    fg_probe_exhausted: bool,
    csrf_cooldown_until_ms: i64,
    network_change_epoch: i64,
    user_dismissed_until_ms: i64,
    user_dismissed_net_sig: String,
    last_user_typing_at_ms: i64,
    ime_composing_active: bool,
    active_composer_opened_at_ms: i64,
    pending_interactive_verify_from_background: bool,
    foreground_write_challenge_pending: bool,
    screentrack: crate::domains::screentrack::ScreenTrackStateMachine,
}

impl UnifiedNetEngineState {
    pub fn reading_sync_status(&self) -> Value {
        json!({
            "streak": self.screentrack.consecutive_timings_hard_challenges,
            "consecutiveChallenges": self.screentrack.consecutive_timings_hard_challenges,
            "readingSyncVerifyNeeded": self.screentrack.reading_sync_verify_needed,
            "verifyNeeded": self.screentrack.reading_sync_verify_needed,
            "dismissedCfKey": self.screentrack.dismissed_reading_sync_cf_key,
            "forceRefreshClearanceOnNextManualVerify": self.screentrack.force_refresh_clearance_on_next_manual_verify,
            "forceRefreshArmed": self.screentrack.force_refresh_clearance_on_next_manual_verify,
            "hasUnresolved": self.screentrack.has_unresolved_timings_challenge,
            "verifyArmedInFlight": self.screentrack.reading_sync_verify_armed_in_flight,
            "snoozedUntilMs": self.screentrack.reading_sync_snoozed_until_ms,
            "snoozedNetSig": self.screentrack.reading_sync_snoozed_net_sig
        })
    }

    pub fn note_timings_hard_challenge(
        &mut self,
        carried_cf: Option<&str>,
        net_sig: &str,
        now_ms: i64,
    ) -> bool {
        self.screentrack
            .note_timings_hard_challenge(carried_cf, net_sig, now_ms)
    }

    pub fn note_timings_healthy(&mut self) {
        self.screentrack.note_timings_healthy();
    }

    pub fn dismiss_reading_sync_verify_hint(
        &mut self,
        carried_cf: Option<&str>,
        net_sig: &str,
        now_ms: i64,
    ) {
        self.screentrack
            .dismiss_verify_hint(carried_cf, net_sig, now_ms);
    }

    pub fn arm_reading_sync_force_verify(&mut self) {
        self.screentrack.arm_force_verify();
    }

    pub fn on_verification_finished_without_pass(&mut self, net_sig: &str, now_ms: i64) {
        self.screentrack
            .on_verification_finished_without_pass(net_sig, now_ms);
    }

    pub fn consume_force_refresh_clearance_on_next_manual_verify(&mut self) -> bool {
        self.screentrack
            .consume_force_refresh_on_next_manual_verify()
    }

    pub fn reset_reading_sync_challenge_state(&mut self, clear_dismiss: bool) {
        self.screentrack.reset(clear_dismiss);
    }
    pub fn record_server_rate_limit(&mut self, wait_ms: Option<i64>, now_ms: i64) {
        let safe = wait_ms.unwrap_or(2_000).clamp(1_000, MAX_RETRY_AFTER_MS);
        let next = now_ms + safe;
        if next > self.server_rate_limit_until_ms {
            self.server_rate_limit_until_ms = next;
            self.rate_limit_epoch += 1;
        }
    }

    pub fn record_background_rate_limit(&mut self, wait_ms: Option<i64>, now_ms: i64) {
        let safe = wait_ms.unwrap_or(10_000).clamp(2_000, MAX_RETRY_AFTER_MS);
        let next = now_ms + safe;
        if next > self.background_read_wait_until_ms {
            self.background_read_wait_until_ms = next;
        }
    }

    pub fn get_server_rate_limit_until_ms(&mut self, now_ms: i64) -> i64 {
        if self.server_rate_limit_until_ms > 0 && now_ms >= self.server_rate_limit_until_ms {
            self.server_rate_limit_until_ms = 0;
            self.fg_probe_exhausted = false;
        }
        self.server_rate_limit_until_ms
    }

    pub fn get_server_rate_limit_remaining_ms(&mut self, now_ms: i64) -> i64 {
        let until = self.get_server_rate_limit_until_ms(now_ms);
        if until > now_ms {
            until - now_ms
        } else {
            0
        }
    }

    pub fn get_background_read_wait_until_ms(&mut self, now_ms: i64) -> i64 {
        if self.background_read_wait_until_ms > 0 && now_ms >= self.background_read_wait_until_ms {
            self.background_read_wait_until_ms = 0;
        }
        self.background_read_wait_until_ms
    }

    pub fn get_background_read_wait_remaining_ms(&mut self, now_ms: i64) -> i64 {
        let until = self.get_background_read_wait_until_ms(now_ms);
        if until > now_ms {
            until - now_ms
        } else {
            0
        }
    }

    pub fn note_cf_challenge(&mut self, now_ms: i64, duration_ms: i64) {
        let next = now_ms + duration_ms.max(5_000);
        if next > self.cf_block_until_ms {
            self.cf_block_until_ms = next;
        }
    }

    pub fn get_cf_block_until_ms(&mut self, now_ms: i64) -> i64 {
        if self.cf_block_until_ms > 0 && now_ms >= self.cf_block_until_ms {
            self.cf_block_until_ms = 0;
        }
        self.cf_block_until_ms
    }

    pub fn note_media_rate_limit(
        &mut self,
        bucket: &mut AdaptiveTokenBucketState,
        is_challenge: bool,
        retry_after: Option<&str>,
        now_ms: i64,
    ) -> i64 {
        bucket.on_true_429(now_ms);
        let default_ms = if is_challenge { 8_000 } else { 4_000 };
        let hinted = server_retry_after_ms(retry_after, None, None, now_ms)
            .map(|m| m.clamp(4_000, 60_000));
        let wait_ms = default_ms.max(hinted.unwrap_or(default_ms));
        let until = now_ms + wait_ms;
        if until > self.media_cooldown_until_ms {
            self.media_cooldown_until_ms = until;
        }
        wait_ms
    }

    pub fn note_fg_challenge_429_cross_op_cooldown(&mut self, cooldown_ms: i64, now_ms: i64) {
        let clamped = cooldown_ms.max(0);
        if clamped <= 0 {
            self.fg_challenge_429_cooldown_until_ms = 0;
            return;
        }
        let next = now_ms + clamped;
        if next > self.fg_challenge_429_cooldown_until_ms {
            self.fg_challenge_429_cooldown_until_ms = next;
        }
    }

    pub fn get_fg_challenge_429_cross_op_remaining_ms(&mut self, now_ms: i64) -> i64 {
        if self.fg_challenge_429_cooldown_until_ms > 0
            && now_ms >= self.fg_challenge_429_cooldown_until_ms
        {
            self.fg_challenge_429_cooldown_until_ms = 0;
        }
        if self.fg_challenge_429_cooldown_until_ms > now_ms {
            self.fg_challenge_429_cooldown_until_ms - now_ms
        } else {
            0
        }
    }

    pub fn try_acquire_fg_probe(&mut self, now_ms: i64, max_wait_ms: i64) -> bool {
        let remaining = self.get_server_rate_limit_remaining_ms(now_ms);
        if remaining <= 0 {
            self.fg_probe_exhausted = false;
            return true;
        }
        if self.fg_probe_exhausted || self.fg_probe_in_flight || remaining > max_wait_ms {
            return false;
        }
        self.fg_probe_in_flight = true;
        true
    }

    pub fn release_fg_probe(&mut self, probe_failed_with_429: bool) {
        if probe_failed_with_429 {
            self.fg_probe_exhausted = true;
        }
        self.fg_probe_in_flight = false;
    }

    pub fn record_user_dismissed_verify(&mut self, net_sig: &str, now_ms: i64) {
        self.user_dismissed_net_sig = normalize_effective_network_signature_or_default(net_sig);
        self.user_dismissed_until_ms = now_ms + SILENT_USER_DISMISS_SNOOZE_MS;
        self.verify_attention_needed = true;
    }

    pub fn is_proactive_verify_snoozed(&mut self, net_sig: &str, now_ms: i64) -> bool {
        let norm = normalize_effective_network_signature_or_default(net_sig);
        if self.user_dismissed_until_ms <= 0 {
            return false;
        }
        if now_ms >= self.user_dismissed_until_ms || norm != self.user_dismissed_net_sig {
            self.user_dismissed_until_ms = 0;
            self.user_dismissed_net_sig.clear();
            return false;
        }
        true
    }

    pub fn proactive_verify_snooze_remain_ms(&self, net_sig: &str, now_ms: i64) -> i64 {
        let norm = normalize_effective_network_signature_or_default(net_sig);
        if self.user_dismissed_until_ms <= 0
            || now_ms >= self.user_dismissed_until_ms
            || norm != self.user_dismissed_net_sig
        {
            0
        } else {
            (self.user_dismissed_until_ms - now_ms).max(0)
        }
    }

    pub fn is_user_actively_typing(&self, now_ms: i64, latest_draft_updated_at_ms: i64) -> bool {
        if self.last_user_typing_at_ms > 0
            && (now_ms - self.last_user_typing_at_ms).max(0) < SILENT_ACTIVE_TYPING_GUARD_MS
        {
            return true;
        }
        if self.ime_composing_active
            && self.last_user_typing_at_ms > 0
            && (now_ms - self.last_user_typing_at_ms).max(0) < 8_000
        {
            return true;
        }
        if self.active_composer_opened_at_ms > 0
            && latest_draft_updated_at_ms > self.active_composer_opened_at_ms + 250
            && (now_ms - latest_draft_updated_at_ms).max(0) < SILENT_ACTIVE_TYPING_GUARD_MS
        {
            return true;
        }
        false
    }
}

struct ScopeEngines {
    is_harmony: bool,
    cf_auth: Mutex<UnifiedCfClearanceAuthority>,
    verify_coord: Mutex<VerifyCoordinatorState>,
    classifier: Mutex<Cf429AdaptiveClassifierState>,
    loop_detector: Mutex<ChallengeLoopDetectorState>,
    bg_tracker: Mutex<BackgroundChallengeTrackerState>,
    blackhole: Mutex<TimeoutBlackholeDetectorState>,
    pacer: Mutex<SlidingWindowPacerState>,
    ech_pacer: Mutex<EchDirectMicroPacerState>,
    bg_pacer: Mutex<BackgroundRequestPacerState>,
    api_bucket: Mutex<AdaptiveTokenBucketState>,
    media_bucket: Mutex<AdaptiveTokenBucketState>,
    forum_unread: Mutex<ForumUnreadState>,
    session_auth: Mutex<crate::domains::session_auth::SessionAuthStateMachine>,
    net: Mutex<UnifiedNetEngineState>,
}

impl ScopeEngines {
    fn new(scope: &str) -> Self {
        let is_harmony = scope == "harmony";
        let now_ms = crate::bridge::now_epoch_ms() as i64;
        Self {
            is_harmony,
            cf_auth: Mutex::new(UnifiedCfClearanceAuthority::default()),
            verify_coord: Mutex::new(VerifyCoordinatorState::default()),
            classifier: Mutex::new(Cf429AdaptiveClassifierState::default()),
            loop_detector: Mutex::new(ChallengeLoopDetectorState::new(
                15 * 60_000,
                10 * 60_000,
                10 * 60_000,
                24 * 3_600_000,
            )),
            bg_tracker: Mutex::new(if is_harmony {
                BackgroundChallengeTrackerState::new(180_000, 25_000, false)
            } else {
                BackgroundChallengeTrackerState::new(30 * 60_000, 5_000, false)
            }),
            blackhole: Mutex::new(TimeoutBlackholeDetectorState::new(4_000, 2, 300_000)),
            pacer: Mutex::new(SlidingWindowPacerState::new(6, 3_000)),
            ech_pacer: Mutex::new(EchDirectMicroPacerState::new(3, 6_000, 280, 1_400)),
            bg_pacer: Mutex::new(BackgroundRequestPacerState::default()),
            api_bucket: Mutex::new(AdaptiveTokenBucketState::new(2.0, 0.5, 2.0, 6.0, now_ms)),
            media_bucket: Mutex::new(AdaptiveTokenBucketState::new(2.0, 0.8, 2.5, 3.0, now_ms)),
            forum_unread: Mutex::new(ForumUnreadState::default()),
            session_auth: Mutex::new(crate::domains::session_auth::SessionAuthStateMachine::default()),
            net: Mutex::new(UnifiedNetEngineState::default()),
        }
    }
}

const MAX_DYNAMIC_HANDLES: usize = 256;

struct BoundedLruHandleMap<T> {
    entries: HashMap<u64, (u64, T)>,
    tick: u64,
}

impl<T> BoundedLruHandleMap<T> {
    fn new() -> Self {
        Self {
            entries: HashMap::new(),
            tick: 0,
        }
    }

    fn next_tick(&mut self) -> u64 {
        self.tick = self.tick.wrapping_add(1);
        self.tick
    }

    fn insert(&mut self, id: u64, val: T) {
        while self.entries.len() >= MAX_DYNAMIC_HANDLES && !self.entries.contains_key(&id) {
            let Some(&lru_key) = self
                .entries
                .iter()
                .min_by_key(|(_, (last_used, _))| *last_used)
                .map(|(k, _)| k)
            else {
                break;
            };
            self.entries.remove(&lru_key);
        }
        let t = self.next_tick();
        self.entries.insert(id, (t, val));
    }

    fn get(&mut self, id: &u64) -> Option<&T> {
        let t = self.next_tick();
        if let Some((last_used, val)) = self.entries.get_mut(id) {
            *last_used = t;
            Some(val)
        } else {
            None
        }
    }

    fn get_mut(&mut self, id: &u64) -> Option<&mut T> {
        let t = self.next_tick();
        if let Some((last_used, val)) = self.entries.get_mut(id) {
            *last_used = t;
            Some(val)
        } else {
            None
        }
    }

    fn remove(&mut self, id: &u64) -> Option<T> {
        self.entries.remove(id).map(|(_, val)| val)
    }

    fn clear(&mut self) {
        self.entries.clear();
    }
}

fn insert_bounded<T>(map: &mut BoundedLruHandleMap<T>, id: u64, val: T) {
    map.insert(id, val);
}

struct Registry {
    next_id: AtomicU64,
    scopes: Mutex<HashMap<String, Arc<ScopeEngines>>>,
    buckets: Mutex<BoundedLruHandleMap<AdaptiveTokenBucketState>>,
    pacers: Mutex<BoundedLruHandleMap<SlidingWindowPacerState>>,
    ech_pacers: Mutex<BoundedLruHandleMap<EchDirectMicroPacerState>>,
    bg_pacers: Mutex<BoundedLruHandleMap<BackgroundRequestPacerState>>,
    classifiers: Mutex<BoundedLruHandleMap<Cf429AdaptiveClassifierState>>,
    bg_trackers: Mutex<BoundedLruHandleMap<BackgroundChallengeTrackerState>>,
    loop_detectors: Mutex<BoundedLruHandleMap<ChallengeLoopDetectorState>>,
    blackholes: Mutex<BoundedLruHandleMap<TimeoutBlackholeDetectorState>>,
    budgets: Mutex<BoundedLruHandleMap<AttemptBudgetState>>,
    deadlines: Mutex<BoundedLruHandleMap<CallDeadlineState>>,
    settle_trackers: Mutex<BoundedLruHandleMap<ClearanceSettleTrackerState>>,
    rejection_trackers: Mutex<BoundedLruHandleMap<ClearanceRejectionTrackerState>>,
    verify_coords: Mutex<BoundedLruHandleMap<VerifyCoordinatorState>>,
    fake_ip_histories: Mutex<BoundedLruHandleMap<FakeIpProbeHistoryState>>,
    net_histories: Mutex<BoundedLruHandleMap<NetworkHistoryState>>,
    forum_unreads: Mutex<BoundedLruHandleMap<ForumUnreadState>>,
    floor_store: Mutex<TopicLastViewedFloorStoreState>,
    pinned_store: Mutex<PinnedTopicsStoreState>,
}

impl Registry {
    fn new() -> Self {
        Self {
            next_id: AtomicU64::new(100),
            scopes: Mutex::new(HashMap::new()),
            buckets: Mutex::new(BoundedLruHandleMap::new()),
            pacers: Mutex::new(BoundedLruHandleMap::new()),
            ech_pacers: Mutex::new(BoundedLruHandleMap::new()),
            bg_pacers: Mutex::new(BoundedLruHandleMap::new()),
            classifiers: Mutex::new(BoundedLruHandleMap::new()),
            bg_trackers: Mutex::new(BoundedLruHandleMap::new()),
            loop_detectors: Mutex::new(BoundedLruHandleMap::new()),
            blackholes: Mutex::new(BoundedLruHandleMap::new()),
            budgets: Mutex::new(BoundedLruHandleMap::new()),
            deadlines: Mutex::new(BoundedLruHandleMap::new()),
            settle_trackers: Mutex::new(BoundedLruHandleMap::new()),
            rejection_trackers: Mutex::new(BoundedLruHandleMap::new()),
            verify_coords: Mutex::new(BoundedLruHandleMap::new()),
            fake_ip_histories: Mutex::new(BoundedLruHandleMap::new()),
            net_histories: Mutex::new(BoundedLruHandleMap::new()),
            forum_unreads: Mutex::new(BoundedLruHandleMap::new()),
            floor_store: Mutex::new(TopicLastViewedFloorStoreState::default()),
            pinned_store: Mutex::new(PinnedTopicsStoreState::default()),
        }
    }

    fn alloc_id(&self) -> u64 {
        self.next_id.fetch_add(1, Ordering::Relaxed)
    }

    fn scope(&self, args: &Value) -> Arc<ScopeEngines> {
        let name = args
            .get("scope")
            .and_then(Value::as_str)
            .unwrap_or("default")
            .trim();
        let mut map = self.scopes.lock().unwrap();
        if let Some(existing) = map.get(name) {
            return Arc::clone(existing);
        }
        let created = Arc::new(ScopeEngines::new(name));
        map.insert(name.to_string(), Arc::clone(&created));
        created
    }
}

fn registry() -> &'static Registry {
    static REG: OnceLock<Registry> = OnceLock::new();
    REG.get_or_init(Registry::new)
}

fn arg_str<'a>(args: &'a Value, key: &str) -> Option<&'a str> {
    args.get(key).and_then(Value::as_str)
}

fn arg_i64(args: &Value, key: &str, default: i64) -> i64 {
    args.get(key).and_then(Value::as_i64).unwrap_or(default)
}

fn arg_i32(args: &Value, key: &str, default: i32) -> i32 {
    arg_i64(args, key, default as i64).clamp(i32::MIN as i64, i32::MAX as i64) as i32
}

fn arg_f64(args: &Value, key: &str, default: f64) -> f64 {
    args.get(key).and_then(Value::as_f64).unwrap_or(default)
}

fn arg_bool(args: &Value, key: &str, default: bool) -> bool {
    args.get(key).and_then(Value::as_bool).unwrap_or(default)
}

fn arg_handle(args: &Value) -> Option<u64> {
    args.get("handle")
        .and_then(Value::as_u64)
        .filter(|&h| h > 0)
}

fn arg_str_vec(args: &Value, key: &str) -> Vec<String> {
    args.get(key)
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(Value::as_str)
                .map(str::to_string)
                .collect()
        })
        .unwrap_or_default()
}

fn now_arg(args: &Value) -> i64 {
    args.get("nowMs")
        .and_then(Value::as_i64)
        .unwrap_or_else(|| crate::bridge::now_epoch_ms() as i64)
}

// ============================================================================
// Sync Command Dispatcher (invoked by ffi::call_sync_str)
// ============================================================================

pub fn dispatch_sync_command(cmd: &str, args: &Value) -> Option<Value> {
    let reg = registry();
    let val = match cmd {
        // --- Pure Classifiers & Light-DDD Domain State Machines ---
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
        "ug_decide_rescue_banner" => {
            let reason = if arg_str(args, "reason") == Some("challenge_loop") {
                crate::domains::verify_routing::RescueReason::ChallengeLoop
            } else {
                crate::domains::verify_routing::RescueReason::WidgetBlocked
            };
            match crate::domains::verify_routing::decide_rescue_banner(
                reason,
                arg_bool(args, "echSupported", true),
                arg_bool(args, "echActive", false),
                arg_str(args, "echMode").unwrap_or("smart_auto"),
                arg_bool(args, "vpnYielded", false),
            ) {
                crate::domains::verify_routing::RescueBannerDecision::SuppressEmptyBanner => {
                    json!({ "emit": false, "suppressed": true })
                }
                crate::domains::verify_routing::RescueBannerDecision::Emit {
                    can_force_direct,
                    show_native_button,
                    vpn_yielded,
                    ..
                } => json!({
                    "emit": true,
                    "suppressed": false,
                    "canForceDirect": can_force_direct,
                    "showNativeButton": show_native_button,
                    "vpnYielded": vpn_yielded,
                }),
            }
        }
        "ug_verify_session_step_main_frame" => {
            let mut sm = crate::domains::verify_routing::VerifySessionStateMachine::new(
                arg_str(args, "targetUrl").unwrap_or("https://linux.do/challenge"),
                arg_bool(args, "needsUser", false),
                arg_bool(args, "challengeRouteAttempted", false),
                arg_str(args, "preVerifyCf").map(str::to_string),
            );
            sm.saw_challenge = arg_bool(args, "sawChallenge", false);
            sm.escalated_from_challenged_reprobe =
                arg_bool(args, "escalatedFromChallengedReprobe", false);
            sm.fallback_to_root_attempted = arg_bool(args, "fallbackToRootAttempted", false);
            let status_opt = args.get("mainFrameStatus").and_then(Value::as_u64);
            let action = sm.step_main_frame_status(
                status_opt,
                arg_bool(args, "mainFrameChallenge", false),
                arg_bool(args, "observedMainFrameChallenge", false),
                arg_bool(args, "origin404", false),
                arg_bool(args, "loading", false),
            );
            json!({
                "action": action,
                "targetUrl": sm.target_url,
                "sawChallenge": sm.saw_challenge,
                "fallbackToRootAttempted": sm.fallback_to_root_attempted,
            })
        }
        "ug_verify_session_should_salvage_close" => json!(
            crate::domains::verify_routing::VerifySessionStateMachine::should_salvage_closed_clearance(
                arg_bool(args, "outcomeWasClosed", false),
                arg_bool(args, "originRecoveredReady", false),
                arg_str(args, "preVerifyCf"),
                arg_str(args, "postVerifyCf"),
                arg_bool(args, "postCfChallenged", false),
            )
        ),
        "ug_session_auth_eval_cookie_jar_t" => {
            let entries: Vec<(String, bool)> = args
                .get("entries")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(|item| {
                            let val = item.get("value")?.as_str()?.to_string();
                            let host_only = item
                                .get("hostOnly")
                                .and_then(Value::as_bool)
                                .unwrap_or(true);
                            Some((val, host_only))
                        })
                        .collect()
                })
                .unwrap_or_default();
            let decision =
                crate::domains::session_auth::SessionAuthStateMachine::evaluate_cookie_jar_t_sync(
                    arg_str(args, "persistedT"),
                    &entries,
                    arg_bool(args, "hasCurrentUser", false),
                    arg_bool(args, "expectAuth", false),
                    arg_bool(args, "accountChangePending", false),
                );
            json!(decision)
        }
        "ug_session_auth_note_login" => {
            let scope = reg.scope(args);
            scope
                .session_auth
                .lock()
                .unwrap()
                .note_login_committed(now_arg(args));
            json!(true)
        }
        "ug_session_auth_clear_login" => {
            let scope = reg.scope(args);
            scope.session_auth.lock().unwrap().clear_login_settle();
            json!(true)
        }
        "ug_session_auth_note_authenticated" => {
            let scope = reg.scope(args);
            scope
                .session_auth
                .lock()
                .unwrap()
                .note_authenticated_evidence();
            json!(true)
        }
        "ug_session_auth_eval_server_expiry" => {
            let scope = reg.scope(args);
            let decision = scope
                .session_auth
                .lock()
                .unwrap()
                .evaluate_server_expiry_evidence(
                    arg_bool(args, "hasCurrentUser", false),
                    arg_bool(args, "accountChangePending", false),
                    arg_bool(args, "tokenVerifiedSeeded", false),
                    arg_i32(args, "httpStatus", 0).clamp(0, u16::MAX as i32) as u16,
                    arg_bool(args, "isCfChallenge", false),
                    arg_bool(args, "confirmedGuestPayload", false),
                    now_arg(args),
                );
            json!(decision)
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
        "ug_is_local_paused_verify_resp" => json!(is_local_paused_verification_response(
            arg_str(args, "rawBody").unwrap_or("")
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
        "ug_normalize_dns_sig" => json!(normalize_dns_server_list_signature(
            arg_str(args, "rawDnsCsv").unwrap_or("")
        )),
        "ug_normalize_net_sig" => json!(normalize_effective_network_signature(
            arg_str(args, "rawSig").unwrap_or("")
        )),
        "ug_extract_physical_transports" => json!(extract_physical_transport_set(
            arg_str(args, "rawSig").unwrap_or("")
        )),
        "ug_is_fake_or_tun_ipv4" => json!(is_fake_or_tun_ipv4(arg_str(args, "ip").unwrap_or(""))),
        "ug_classify_system_dns" => {
            let addrs = arg_str_vec(args, "addresses");
            json!(classify_system_dns_addresses(&addrs))
        }
        "ug_ech_parse_mode" => json!(parse_ech_routing_mode(
            arg_str(args, "rawMode")
                .or_else(|| arg_str(args, "mode"))
                .unwrap_or("")
        )),
        "ug_ech_migrate_v71" => migrate_ech_routing_mode_v71(
            arg_str(args, "storedV3Pref").or_else(|| arg_str(args, "storedPref")),
        ),
        "ug_parse_chromium_major_version" => json!(parse_chromium_major_version(
            arg_str(args, "versionName")
                .or_else(|| arg_str(args, "userAgent"))
                .or_else(|| arg_str(args, "raw"))
                .unwrap_or("")
        )),
        "ug_decide_ech_gateway_route" => decide_ech_gateway_route_full(
            arg_str(args, "mode").unwrap_or("ech_force_direct"),
            arg_bool(args, "vpnNow", false),
            arg_bool(args, "hasSysProxy", false),
            arg_bool(args, "sysProxySupportedForBridge", true),
            arg_bool(args, "upstreamFakeIpDetected", false),
            arg_bool(args, "hasIpv4Route", true),
            arg_bool(args, "canBindPhys", false),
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
        "ug_client_hints_from_ua" => client_hints_from_ua(
            arg_str(args, "userAgent"),
            arg_str(args, "productBrandOverride"),
        ),
        "ug_should_mitm_host" => json!(should_mitm_host(arg_str(args, "host").unwrap_or(""))),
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

        // --- Silent & Manual Force Refresh Pure Rules ---
        "ug_silent_verify_decide" => silent_verify_decide(
            arg_str(args, "trigger").unwrap_or("FOREGROUND"),
            arg_str(args, "signal").unwrap_or("PENDING"),
            arg_i64(args, "elapsedMs", 0),
            arg_bool(args, "appForeground", true),
            arg_bool(args, "userRequestedPanel", false),
            arg_bool(args, "isForegroundWrite", false),
            arg_bool(args, "isUserDismissSnoozed", false),
            arg_bool(args, "isUserActivelyTyping", false),
        ),
        "ug_manual_force_refresh_eval" => json!(manual_force_refresh_evaluate_outcome(
            arg_bool(args, "forceRefresh", false),
            arg_str(args, "freshClearance"),
            &arg_str_vec(args, "purgedStaleClearances"),
            arg_bool(args, "originReached", false),
            arg_bool(args, "hasChallengeOrWidget", false),
            args.get("csrfProbeStatus").and_then(Value::as_i64).map(|v| v as i32),
            arg_bool(args, "csrfProbeChallenged", false)
        )),
        "ug_evaluate_rotated_xhr_probe" => json!(evaluate_rotated_xhr_probe(
            arg_i32(args, "status", 0),
            arg_bool(args, "challenged", false),
            arg_bool(args, "candidateRotated", false),
            arg_i32(args, "candidatePostChallengeNavs", 0),
            arg_i32(args, "transientRetryCount", 0),
            arg_i32(args, "maxTransientRetries", 0)
        )),
        "ug_should_hold_post_challenge_mask" => {
            json!(should_hold_post_challenge_confirm_mask(
                arg_i32(args, "postChallengeNavCount", 0),
                arg_i64(args, "elapsedSincePostChallengeNavMs", 0),
                arg_bool(args, "hasUnfailedRotatedCandidate", false),
                arg_bool(args, "isRotatedProbeInFlight", false),
                arg_bool(args, "documentReady", true),
                arg_i64(args, "elapsedSinceDocReadyMs", 0),
                arg_i64(args, "settleGraceMs", 650),
                arg_i64(args, "maxConfirmHoldMs", 4_500)
            ))
        }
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
            let auth = scope.cf_auth.lock().unwrap();
            let now = now_arg(args);
            json!({
                "incumbent": auth.incumbent,
                "challenged": auth.challenged_last(),
                "challengedValues": auth.challenged_values,
                "hardChallengedValues": auth.hard_challenged_values,
                "updatedAtEpochMs": auth.updated_at_epoch_ms,
                "totalRotations": auth.total_rotations,
                "hasHealthyIncumbent": auth.has_healthy_incumbent(),
                "ageSecs": auth.age_secs(now),
                "freshVerifyRotatedAgeSecs": auth.fresh_verify_rotated_age_secs(now)
            })
        }
        "ug_cf_is_challenged" => {
            let scope = reg.scope(args);
            let auth = scope.cf_auth.lock().unwrap();
            json!(auth.is_challenged(arg_str(args, "value").unwrap_or("")))
        }
        "ug_cf_is_hard_challenged" => {
            let scope = reg.scope(args);
            let auth = scope.cf_auth.lock().unwrap();
            json!(auth.is_hard_challenged(arg_str(args, "value").unwrap_or("")))
        }
        "ug_cf_confirm_healthy" => {
            let scope = reg.scope(args);
            let mut auth = scope.cf_auth.lock().unwrap();
            auth.confirm_healthy(arg_str(args, "value").unwrap_or(""), now_arg(args));
            json!(true)
        }
        "ug_cf_note_verify_rotated" => {
            let scope = reg.scope(args);
            let mut auth = scope.cf_auth.lock().unwrap();
            auth.note_verify_rotated(arg_str(args, "value").unwrap_or(""), now_arg(args));
            json!(true)
        }
        "ug_cf_is_freshly_rotated_within" => {
            let scope = reg.scope(args);
            let auth = scope.cf_auth.lock().unwrap();
            json!(auth.is_freshly_rotated_within(
                arg_str(args, "value").unwrap_or(""),
                arg_i64(args, "maxAgeMs", 30_000),
                now_arg(args)
            ))
        }
        "ug_cf_note_challenged" => {
            let scope = reg.scope(args);
            let mut auth = scope.cf_auth.lock().unwrap();
            let extra = arg_str_vec(args, "cookieValues");
            auth.note_challenged(
                arg_str(args, "carriedValue"),
                &extra,
                arg_bool(args, "soft429", false),
            );
            json!(true)
        }
        "ug_cf_rehabilitate_soft_429" => {
            let scope = reg.scope(args);
            let mut auth = scope.cf_auth.lock().unwrap();
            json!(auth.rehabilitate_soft_429_if_confirmed(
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
            let auth = scope.cf_auth.lock().unwrap();
            json!(auth.select_rotated_verify_candidate(
                &arg_str_vec(args, "observedClearances"),
                &arg_str_vec(args, "initialClearances"),
                &arg_str_vec(args, "purgedStaleClearances"),
                &arg_str_vec(args, "probedFailedClearances")
            ))
        }
        "ug_cf_select_winner" => {
            let scope = reg.scope(args);
            let mut auth = scope.cf_auth.lock().unwrap();
            let winner = auth.select_winner(
                &arg_str_vec(args, "observedValues"),
                arg_bool(args, "verified", false),
                now_arg(args),
            );
            json!({
                "winner": winner,
                "incumbent": auth.incumbent,
                "totalRotations": auth.total_rotations,
                "updatedAtEpochMs": auth.updated_at_epoch_ms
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
            let auth = scope.cf_auth.lock().unwrap();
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
        "ug_forum_unread_snapshot" => {
            if let Some(h) = arg_handle(args) {
                reg.forum_unreads
                    .lock()
                    .unwrap()
                    .get(&h)
                    .map(ForumUnreadState::snapshot)
                    .unwrap_or(Value::Null)
            } else {
                reg.scope(args).forum_unread.lock().unwrap().snapshot()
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
            let is_tel = arg_bool(args, "isTelemetryPoll", false);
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

        // --- AttemptBudget & CallDeadline ---
        "ug_budget_create" => {
            let id = reg.alloc_id();
            let b = AttemptBudgetState::new(
                arg_str(args, "method").unwrap_or("GET"),
                arg_i32(args, "maxTransientRetries", 2),
                arg_i32(args, "maxCfReplays", 1),
            );
            let is_idem = b.is_idempotent;
            insert_bounded(&mut reg.budgets.lock().unwrap(), id, b);
            json!({ "handle": id, "isIdempotent": is_idem })
        }
        "ug_budget_can_retry_transient" => json!(arg_handle(args).is_some_and(|h| {
            reg.budgets
                .lock()
                .unwrap()
                .get(&h)
                .is_some_and(AttemptBudgetState::can_retry_transient)
        })),
        "ug_budget_consume_transient" => json!(arg_handle(args).is_some_and(|h| {
            reg.budgets
                .lock()
                .unwrap()
                .get_mut(&h)
                .is_some_and(AttemptBudgetState::consume_transient)
        })),
        "ug_budget_consume_cf_replay" => json!(arg_handle(args).is_some_and(|h| {
            reg.budgets
                .lock()
                .unwrap()
                .get_mut(&h)
                .is_some_and(AttemptBudgetState::consume_cf_replay)
        })),
        "ug_deadline_create" => {
            let id = reg.alloc_id();
            let d = CallDeadlineState::new(arg_i64(args, "budgetMs", 28_000), now_arg(args));
            insert_bounded(&mut reg.deadlines.lock().unwrap(), id, d);
            json!(id)
        }
        "ug_deadline_for_request" => {
            let id = reg.alloc_id();
            let d = CallDeadlineState::for_request(
                arg_bool(args, "isRead", true),
                arg_bool(args, "isBackground", false),
                now_arg(args),
            );
            insert_bounded(&mut reg.deadlines.lock().unwrap(), id, d);
            json!(id)
        }
        "ug_deadline_pause" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(d) = reg.deadlines.lock().unwrap().get_mut(&h) {
                    d.pause(now);
                }
            }
            json!(true)
        }
        "ug_deadline_resume" => {
            let now = now_arg(args);
            if let Some(h) = arg_handle(args) {
                if let Some(d) = reg.deadlines.lock().unwrap().get_mut(&h) {
                    d.resume(now);
                }
            }
            json!(true)
        }
        "ug_deadline_query" => {
            let now = now_arg(args);
            arg_handle(args)
                .and_then(|h| {
                    reg.deadlines.lock().unwrap().get(&h).map(|d| {
                        json!({
                            "elapsedActiveMs": d.elapsed_active_ms(now),
                            "remainingMs": d.remaining_ms(now),
                            "isExpired": d.is_expired(now)
                        })
                    })
                })
                .unwrap_or(Value::Null)
        }

        // --- ClearanceSettleTracker & ClearanceRejectionTracker ---
        "ug_settle_create" => {
            let id = reg.alloc_id();
            let t = ClearanceSettleTrackerState::new(
                &arg_str_vec(args, "initialClearances"),
                arg_i64(args, "startedAtMs", now_arg(args)),
                arg_i64(args, "settleWindowMs", POST_CHALLENGE_SETTLE_WINDOW_MS),
                arg_i64(args, "maxBudgetMs", POST_CHALLENGE_SETTLE_MAX_BUDGET_MS),
            );
            insert_bounded(&mut reg.settle_trackers.lock().unwrap(), id, t);
            json!(id)
        }
        "ug_settle_evaluate" => {
            let observed = arg_str_vec(args, "observedClearances");
            let now = now_arg(args);
            arg_handle(args)
                .and_then(|h| {
                    reg.settle_trackers.lock().unwrap().get_mut(&h).map(|t| {
                        let (done, settled) = t.evaluate_all(&observed, now);
                        json!({ "done": done, "settledClearance": settled })
                    })
                })
                .unwrap_or_else(|| json!({ "done": true, "settledClearance": null }))
        }
        "ug_rejection_create" => {
            let id = reg.alloc_id();
            let t = ClearanceRejectionTrackerState::new(arg_i32(args, "rejectionsBeforeAction", 2));
            insert_bounded(&mut reg.rejection_trackers.lock().unwrap(), id, t);
            json!(id)
        }
        "ug_rejection_seed" => {
            if let Some(h) = arg_handle(args) {
                if let Some(t) = reg.rejection_trackers.lock().unwrap().get_mut(&h) {
                    t.seed_initial_clearance(arg_str(args, "tag"));
                }
            }
            json!(true)
        }
        "ug_rejection_on_challenged" => {
            let tag = arg_str(args, "observedClearanceTag");
            let in_cool = arg_bool(args, "inAutoResetCooldown", false);
            arg_handle(args)
                .and_then(|h| {
                    reg.rejection_trackers.lock().unwrap().get_mut(&h).map(|t| {
                        serde_json::to_value(t.on_challenged_main_frame(tag, in_cool)).unwrap()
                    })
                })
                .unwrap_or_else(|| {
                    json!({
                        "action": "none",
                        "rejectedFreshTicket": false,
                        "freshRejectionsInPhase": 0,
                        "resetAlreadyPerformed": in_cool,
                        "observedClearanceTag": tag
                    })
                })
        }
        "ug_rejection_on_forum_reached" => {
            if let Some(h) = arg_handle(args) {
                if let Some(t) = reg.rejection_trackers.lock().unwrap().get_mut(&h) {
                    t.on_forum_reached();
                }
            }
            json!(true)
        }
        "ug_rejection_on_manual_reload" => {
            if let Some(h) = arg_handle(args) {
                if let Some(t) = reg.rejection_trackers.lock().unwrap().get_mut(&h) {
                    t.on_manual_reload();
                }
            }
            json!(true)
        }
        "ug_rejection_is_broken" => json!(arg_handle(args).is_some_and(|h| {
            reg.rejection_trackers
                .lock()
                .unwrap()
                .get(&h)
                .is_some_and(ClearanceRejectionTrackerState::is_circuit_broken)
        })),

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

            scope.api_bucket.lock().unwrap().on_success_2xx();
            let confirmed = {
                let mut cls = scope.classifier.lock().unwrap();
                if let Some(k) = confirmed_key {
                    cls.confirm(Some(k), now, was_manual)
                } else {
                    !cls.has_pending_read()
                }
            };
            let mut net = scope.net.lock().unwrap();
            net.fg_probe_exhausted = false;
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
            net.fg_probe_exhausted = false;
            net.media_cooldown_until_ms = 0;
            json!(true)
        }
        "ug_net_try_acquire_fg_probe" => {
            let now = now_arg(args);
            let ok = reg
                .scope(args)
                .net
                .lock()
                .unwrap()
                .try_acquire_fg_probe(now, arg_i64(args, "maxAutoWaitMs", 10_000));
            json!(ok)
        }
        "ug_net_release_fg_probe" => {
            reg.scope(args)
                .net
                .lock()
                .unwrap()
                .release_fg_probe(arg_bool(args, "probeFailedWith429", false));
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
        "ug_net_set_fg_write_challenge" => {
            reg.scope(args)
                .net
                .lock()
                .unwrap()
                .foreground_write_challenge_pending = arg_bool(args, "pending", true);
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
        "ug_net_note_fg_nav" => {
            let scope = reg.scope(args);
            let now = now_arg(args);
            scope
                .bg_pacer
                .lock()
                .unwrap()
                .note_foreground_navigation(now);
            json!(true)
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
            let out = scope.net.lock().unwrap().reading_sync_status();
            out
        }
        "ug_net_defer_reading_timings" => {
            let scope = reg.scope(args);
            let account = args
                .get("account")
                .or_else(|| args.get("sessionGen"))
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let now = now_arg(args);
            let out = scope.net.lock().unwrap().screentrack.timing_backoff.record(account, now);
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
            let out = scope.net.lock().unwrap().screentrack.timing_backoff.remaining(account, now);
            json!(out)
        }
        "ug_net_reset_reading_timings" => {
            let scope = reg.scope(args);
            scope.net.lock().unwrap().screentrack.timing_backoff.reset();
            json!(true)
        }
        "ug_net_pace_outgoing_delay_ms" => {
            let scope = reg.scope(args);
            let is_bg = arg_bool(args, "isBackground", false);
            let ech_active = arg_bool(args, "echDirectActive", false);
            let is_exempt_interactive_bg = arg_bool(args, "isExemptInteractiveBg", false);
            let include_bg_pacer = arg_bool(args, "includeBgPacer", true);
            let now = now_arg(args);
            let pacer_wait = scope.pacer.lock().unwrap().reserve_delay_ms(now);
            let bucket_cost = 1.0;
            let bucket_wait = scope
                .api_bucket
                .lock()
                .unwrap()
                .reserve_delay_ms(now, bucket_cost);
            let raw_ech_wait = scope
                .ech_pacer
                .lock()
                .unwrap()
                .reserve_delay_ms(ech_active, now);
            // Harmony 0058357 caps foreground interactive ECH micro-pacer waits at 120ms.
            let ech_wait = if is_bg || !scope.is_harmony {
                raw_ech_wait
            } else {
                raw_ech_wait.min(120)
            };
            let bg_wait = if is_bg && include_bg_pacer {
                scope
                    .bg_pacer
                    .lock()
                    .unwrap()
                    .reserve_delay_ms(now, is_exempt_interactive_bg)
            } else {
                0
            };
            let short_429_wait = scope
                .net
                .lock()
                .unwrap()
                .get_fg_challenge_429_cross_op_remaining_ms(now)
                .min(FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS);
            json!(pacer_wait
                .max(bucket_wait)
                .max(ech_wait)
                .max(bg_wait)
                .max(short_429_wait))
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
                || net.verify_attention_needed
                || net.fg_probe_in_flight;
            let can_resume_img = !is_verifying
                && !media_in_cool
                && srv_rem <= 0
                && bg_rem <= 0
                && cf_until <= now
                && bg_chal_until <= now
                && !cf429_backing;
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
                "fgProbeInFlight": net.fg_probe_in_flight,
                "fgProbeExhausted": net.fg_probe_exhausted,
                "csrfInCooldown": now < net.csrf_cooldown_until_ms,
                "verifyAttentionNeeded": net.verify_attention_needed,
                "readingSyncVerifyNeeded": net.screentrack.reading_sync_verify_needed,
                "hasUnresolvedTimingsChallenge": net.screentrack.has_unresolved_timings_challenge,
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
            net.fg_probe_exhausted = false;
            if reset_reading_sync {
                net.reset_reading_sync_challenge_state(true);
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
            scope.session_auth.lock().unwrap().clear_login_settle();
            *scope.net.lock().unwrap() = UnifiedNetEngineState::default();
            json!(true)
        }

        // --- TopicLastViewedFloorStore ---
        "ug_floor_record" => {
            let mut store = reg.floor_store.lock().unwrap();
            json!(store.record(
                arg_i32(args, "topicId", 0),
                arg_i32(args, "floor", 0),
                arg_bool(args, "touchOnSame", false)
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
        "ug_floor_resolve_anchor" => {
            let slices: Vec<VisibleFloorSliceIn> = args
                .get("visiblePostSlices")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            json!(resolve_anchor_visible_floor(
                arg_i32(args, "firstVisibleItemIndex", 0),
                arg_i32(args, "firstVisibleItemScrollOffset", 0),
                args.get("firstLoadedFloor")
                    .and_then(Value::as_i64)
                    .map(|x| x as i32),
                &slices,
                arg_i32(args, "viewportStartOffset", 0)
            ))
        }

        // --- PinnedTopicsStore ---
        "ug_pinned_parse_topic_id" => json!(PinnedTopicsStoreState::parse_topic_id_from_input(
            arg_str(args, "raw").unwrap_or("")
        )),
        "ug_pinned_entries" => json!(reg.pinned_store.lock().unwrap().entries),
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

        // --- Explicit Handle Cleanup & Test Handle Hygiene ---
        "ug_handle_destroy"
        | "ug_budget_destroy"
        | "ug_deadline_destroy"
        | "ug_fakeip_destroy"
        | "ug_settle_destroy"
        | "ug_rejection_destroy"
        | "ug_blackhole_destroy"
        | "ug_nethist_destroy"
        | "ug_forum_unread_destroy" => {
            let mut removed = false;
            if let Some(h) = arg_handle(args) {
                if !removed && reg.budgets.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.deadlines.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.fake_ip_histories.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.settle_trackers.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.rejection_trackers.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.blackholes.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.net_histories.lock().unwrap().remove(&h).is_some() { removed = true; }
                if !removed && reg.forum_unreads.lock().unwrap().remove(&h).is_some() { removed = true; }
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
        "ug_reset_all_handles" => {
            reg.buckets.lock().unwrap().clear();
            reg.pacers.lock().unwrap().clear();
            reg.ech_pacers.lock().unwrap().clear();
            reg.bg_pacers.lock().unwrap().clear();
            reg.classifiers.lock().unwrap().clear();
            reg.bg_trackers.lock().unwrap().clear();
            reg.loop_detectors.lock().unwrap().clear();
            reg.blackholes.lock().unwrap().clear();
            reg.budgets.lock().unwrap().clear();
            reg.deadlines.lock().unwrap().clear();
            reg.settle_trackers.lock().unwrap().clear();
            reg.rejection_trackers.lock().unwrap().clear();
            reg.verify_coords.lock().unwrap().clear();
            reg.fake_ip_histories.lock().unwrap().clear();
            reg.net_histories.lock().unwrap().clear();
            reg.forum_unreads.lock().unwrap().clear();
            json!(true)
        }

        _ => return None,
    };
    Some(val)
}

#[cfg(test)]
mod tests {
    use super::*;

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
        assert_eq!(
            resolve_topic_open_floor(None, false, false, None, true, Some(42), Some(88), 100),
            (Some(42), true)
        );
        assert_eq!(
            resolve_topic_open_floor(None, false, false, None, true, Some(1), Some(88), 100),
            (None, false)
        );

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

        // Dispatch integration with scope engines + Harmony foreground ECH micro-pacer cap
        let scope = "bg_pacer_test_scope";
        let _ = dispatch_sync_command("ug_net_reset_for_testing", &json!({ "scope": scope, "nowMs": 50_000 }));
        let _ = dispatch_sync_command("ug_net_note_fg_nav", &json!({ "scope": scope, "nowMs": 50_000 }));
        let delayed = dispatch_sync_command(
            "ug_net_pace_outgoing_delay_ms",
            &json!({ "scope": scope, "isBackground": true, "nowMs": 50_000 }),
        )
        .unwrap();
        assert!(delayed.as_i64().unwrap() >= 2_000);
        let exempt = dispatch_sync_command(
            "ug_net_pace_outgoing_delay_ms",
            &json!({ "scope": scope, "isBackground": true, "isExemptInteractiveBg": true, "nowMs": 50_000 }),
        )
        .unwrap();
        assert_eq!(exempt.as_i64().unwrap(), 0);
        let _ = dispatch_sync_command("ug_net_reset_on_network_change", &json!({ "scope": scope, "nowMs": 50_000 }));
        let after_reset = dispatch_sync_command(
            "ug_net_pace_outgoing_delay_ms",
            &json!({ "scope": scope, "isBackground": true, "nowMs": 50_000 }),
        )
        .unwrap();
        assert_eq!(after_reset.as_i64().unwrap(), 0);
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
        let direct_proxy = decide_ech_gateway_route("force_direct", false, true, true, true, false);
        assert_eq!(direct_proxy["shouldRun"], true);
        assert_eq!(direct_proxy["bypassVpn"], false);
        assert_eq!(direct_proxy["yielded"], false);

        // FORCE_DIRECT with VPN + canBindPhys=true bypasses VPN
        let vpn_bind = decide_ech_gateway_route("ech_force_direct", true, true, true, true, true);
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
        assert_eq!(net.screentrack.timing_backoff.record(1, 10_000), 120_000);
        assert_eq!(net.screentrack.timing_backoff.record(1, 12_000), 118_000);
        assert_eq!(net.screentrack.timing_backoff.record(1, 20_000), 240_000);
        assert_eq!(net.screentrack.timing_backoff.record(1, 30_000), 300_000);
        net.reset_reading_sync_challenge_state(true);
        // P1-3 invariant: reset_reading_sync_challenge_state NEVER wipes an active timings backoff!
        assert_eq!(net.screentrack.timing_backoff.remaining(1, 31_000), 299_000);
        net.screentrack.timing_backoff.reset();
        assert_eq!(net.screentrack.timing_backoff.remaining(1, 31_000), 0);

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
}
