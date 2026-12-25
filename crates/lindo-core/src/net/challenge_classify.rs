// @contract
// Owned state:    Cf429AdaptiveClassifierState, BackgroundChallengeTrackerState
// Inputs/Events:  is_bridge_cloudflare_challenge, server_retry_after_ms, is_no_retry_after_challenge_429
// Forbidden:      treating background telemetry hits as foreground hard challenges
// Log tag:        [net.challenge_classify]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

use crate::unified_net_guard::*;
use super::*;
use chrono::{DateTime, NaiveDateTime};
use serde::Serialize;
use serde_json::Value;
use sha2::{Digest, Sha256};

pub(super) const CHALLENGE_MARKERS: &[&str] = &[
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

pub(super) const LOCAL_GATEWAY_502_PREFIXES: &[&str] = &[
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

pub(super) const LOCAL_GATEWAY_502_NEEDS_EXTERNAL_ROTATE_PREFIXES: &[&str] = &[
    "OS DNS yielded no clean public addresses for ",
    "pooled h2 send ",
    "h2 coalesced send ",
    "h2 send: ",
    "h2 send timeout",
    "http1 send: ",
    "http1 send timeout",
];

pub(super) const FORBIDDEN_JS_HEADERS: &[&str] = &[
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

pub(super) fn contains_challenge_title(lower: &str) -> bool {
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

/// Canonical telemetry-poll URL classifier (single source of truth across Desktop, Android,
/// HarmonyOS, and iOS). Matches clean path only (ignoring query/fragment strings) so query
/// parameters can never misclassify normal reads/writes as telemetry.
pub fn is_telemetry_poll_url(url: &str) -> bool {
    let trimmed = url.trim();
    let without_origin = if let Some(rest) = trimmed.strip_prefix("https://linux.do/") {
        rest
    } else if let Some(rest) = trimmed.strip_prefix("https://www.linux.do/") {
        rest
    } else if let Some(rest) = trimmed.strip_prefix('/') {
        rest
    } else {
        trimmed
    };
    let clean_path = without_origin
        .split(['?', '#'])
        .next()
        .unwrap_or("")
        .to_ascii_lowercase();
    clean_path == "topics/timings"
        || clean_path == "message-bus"
        || clean_path.starts_with("message-bus/")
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

pub(super) fn parse_http_or_iso_epoch_sec(raw: &str) -> Option<i64> {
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

pub(super) fn parse_cn_wait_secs(body: &str) -> Option<i64> {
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

pub(super) fn parse_en_wait_secs(body: &str) -> Option<i64> {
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
                // Decode JSON string fields (`error` / `errors`) so `\uXXXX`-escaped Chinese/English
                // wait messages are parsed cleanly before falling back to raw text.
                let mut decoded_msgs: Vec<&str> = Vec::new();
                if let Some(err_str) = val.get("error").and_then(Value::as_str) {
                    decoded_msgs.push(err_str);
                }
                if let Some(errs) = val.get("errors") {
                    if let Some(arr) = errs.as_array() {
                        for item in arr {
                            if let Some(s) = item.as_str() {
                                decoded_msgs.push(s);
                            }
                        }
                    } else if let Some(s) = errs.as_str() {
                        decoded_msgs.push(s);
                    }
                }
                for msg in decoded_msgs {
                    if let Some(secs) = parse_cn_wait_secs(msg) {
                        return Some(secs * 1_000);
                    }
                    if let Some(secs) = parse_en_wait_secs(msg) {
                        return Some(secs * 1_000);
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

#[derive(Debug, Default, Clone)]
pub struct Cf429AdaptiveClassifierState {
    pub(crate) consecutive_hits: i32,
    pub(crate) session_hits: i32,
    pub(super) backoff_until_ms: i64,
    pub(super) operation: Option<String>,
    pub(super) manual_until_ms: i64,
    pub(super) early_retry_used: bool,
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
        if self.backoff_until_ms > 0
            && self.backoff_until_ms.saturating_sub(now_ms) > Self::REPEAT_BACKOFF_MS
        {
            self.backoff_until_ms = now_ms.saturating_add(Self::REPEAT_BACKOFF_MS);
        }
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
        (self.backoff_until_ms - now_ms).clamp(0, Self::REPEAT_BACKOFF_MS)
    }

    pub fn confirm(&mut self, target: Option<&str>, now_ms: i64, manual_retry: bool) -> bool {
        if let Some(op) = self.operation.as_deref() {
            if target != Some(op) {
                return false;
            }
        }
        if self.backoff_until_ms > 0
            && self.backoff_until_ms.saturating_sub(now_ms) > Self::REPEAT_BACKOFF_MS
        {
            self.backoff_until_ms = now_ms.saturating_add(Self::REPEAT_BACKOFF_MS);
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
        (self.backoff_until_ms - now_ms).clamp(0, Self::REPEAT_BACKOFF_MS)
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
    pub is_telemetry_poll: bool,
    pub cooldown_ms: i64,
}

#[derive(Debug, Clone)]
pub struct BackgroundChallengeTrackerState {
    pub(super) stale_reset_window_ms: i64,
    pub(super) read_wave_window_ms: i64,
    pub(super) write_bypasses_healthy_clearance: bool,
    pub(crate) read_waves: i32,
    pub(super) last_read_wave_at_ms: i64,
    pub(crate) consecutive_write_hits: i32,
    pub(super) telemetry_hits_without_cf: i32,
    pub(crate) consecutive_telemetry_hits: i32,
    pub(super) last_hit_at_ms: i64,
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
        if self.last_hit_at_ms > 0
            && (now_ms.saturating_sub(self.last_hit_at_ms) > self.stale_reset_window_ms
                || self.last_hit_at_ms.saturating_sub(now_ms) > self.read_wave_window_ms)
        {
            self.read_waves = 0;
            self.last_read_wave_at_ms = 0;
            self.consecutive_write_hits = 0;
            self.telemetry_hits_without_cf = 0;
            self.consecutive_telemetry_hits = 0;
        }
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
                is_telemetry_poll: true,
                cooldown_ms: 0,
            };
        }
        self.last_hit_at_ms = now_ms;
        if is_write {
            self.consecutive_write_hits += 1;
            if self.write_bypasses_healthy_clearance {
                return BackgroundChallengeDecisionOut {
                    invalidate_clearance: false,
                    request_prewarm: true,
                    streak: self.read_waves + self.consecutive_write_hits,
                    write_streak: self.consecutive_write_hits,
                    rotate_ech_sticky_ip: (self.read_waves + self.consecutive_write_hits) >= 2,
                    is_telemetry_poll: false,
                    cooldown_ms: if self.consecutive_write_hits == 1 { 10_000 } else { 30_000 },
                };
            }
        } else if self.last_read_wave_at_ms <= 0
            || self.last_read_wave_at_ms.saturating_sub(now_ms) > self.read_wave_window_ms
            || now_ms.saturating_sub(self.last_read_wave_at_ms) >= self.read_wave_window_ms
        {
            self.read_waves += 1;
            self.last_read_wave_at_ms = now_ms;
        }

        if !has_healthy_clearance {
            let cooldown_ms = if is_write && self.consecutive_write_hits == 1 {
                10_000
            } else {
                30_000
            };
            return BackgroundChallengeDecisionOut {
                invalidate_clearance: false,
                request_prewarm: true,
                streak: self.read_waves + self.consecutive_write_hits,
                write_streak: self.consecutive_write_hits,
                rotate_ech_sticky_ip: (self.read_waves + self.consecutive_write_hits) >= 2,
                is_telemetry_poll: false,
                cooldown_ms,
            };
        }
        let should_escalate = self.consecutive_write_hits >= 2 || self.read_waves >= 3;
        let cooldown_ms = if is_write && self.consecutive_write_hits == 1 && !should_escalate {
            10_000
        } else {
            30_000
        };
        BackgroundChallengeDecisionOut {
            invalidate_clearance: should_escalate,
            request_prewarm: should_escalate,
            streak: self.read_waves + self.consecutive_write_hits,
            write_streak: self.consecutive_write_hits,
            rotate_ech_sticky_ip: should_escalate,
            is_telemetry_poll: false,
            cooldown_ms,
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

