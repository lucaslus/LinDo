// @contract
// Owned state:    NATIVE_DIAG_RING (bounded 300-entry redacted ring buffer)
// Inputs/Events:  emit_diag, record_native_diag_ring, diag_runtime_snapshot
// Forbidden:      logging raw secrets/cookies/tokens/emails/QR URIs
// Log tag:        [bridge.diagnostics]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib bridge::tests::native_diag

use super::*;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SiteHttpDiag {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub response_source: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub target_dispatched: Option<bool>,
    #[serde(default)]
    pub shared_csrf: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub rate_limit_reset: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub wait_source: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub route_start: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub route_end: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub cf_ray: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub cf_mitigated: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub retry_after: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub content_type: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub request_id: Option<String>,
    pub local_cooldown: bool,
    pub is_challenge_429: bool,
    pub pace_wait_ms: u64,
    pub cooldown_wait_ms: u64,
    pub retried: bool,
    pub silent_cf_revalidated: bool,
    pub verify_attempted: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub verify_round: Option<u64>,
    pub verify_cooldown_ms: u64,
    pub ineffective_clearance: bool,
    pub csrf_refreshed: bool,
    pub guest_fallback: bool,
    pub body_bytes: usize,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DiagRuntimeSnapshot {
    pub startup_log: String,
    pub os: String,
    pub arch: String,
    pub bridge_ua: String,
    pub origin_ready: bool,
    pub verifying: bool,
    pub bootstrap_challenged: bool,
    pub cf_attention_notified: bool,
    pub has_cookie_t: bool,
    pub has_forum_session: bool,
    pub has_cf_clearance: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub cf_clearance_age_secs: Option<u64>,
    pub saved_accounts_count: usize,
    pub rate_limit_remain_ms: u64,
    pub fg_challenge_remain_ms: u64,
    pub bg_challenge_remain_ms: u64,
    pub media_cooldown_remain_ms: u64,
    pub challenge_429_streak: u32,
    pub chl429_recent_count: usize,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub last_pass_age_secs: Option<u64>,
    pub verify_round: u64,
    pub pending_connection_round: Option<u64>,
    pub verify_consecutive_failures: u32,
    pub verify_cooldown_remain_ms: u64,
    pub verify_ineffective_breaker: bool,
    pub pacer_rate_per_sec: f64,
    pub session_generation: u64,
    pub media_cache_entries: usize,
    pub media_cache_bytes: usize,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub memory_diag: Option<String>,
    pub ech_state: crate::ech_desktop::EchDesktopSnapshot,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub native_diag_ring: Vec<String>,
}


impl SiteHttpDiag {
    pub(super) fn response_context(reply: &Value, route_start: Option<String>, wait_source: Option<&str>) -> Self {
        let route_end = crate::ech_desktop::diagnostic_route().filter(|end| route_start.as_ref() != Some(end));
        Self {
            response_source: reply["responseSource"].as_str()
                .filter(|s| matches!(*s, "target" | "csrf" | "local" | "guest")).map(str::to_owned),
            target_dispatched: reply["targetDispatched"].as_bool(),
            shared_csrf: reply["responseSource"] == "csrf" && reply["sharedCsrf"] == true,
            rate_limit_reset: reply["rateLimitReset"].as_str().filter(|s| !s.is_empty()).map(str::to_owned),
            wait_source: wait_source.map(str::to_owned),
            route_start,
            route_end,
            ..Default::default()
        }
    }
}

// The JS bridge may have skipped the CSRF lookup locally. Never penalize
// the shared rate limiter or count this as another response from the site.

pub(super) const MAX_NATIVE_DIAG_RING_ENTRIES: usize = 300;
pub(super) static NATIVE_DIAG_RING: OnceLock<StdMutex<VecDeque<String>>> = OnceLock::new();
pub static NATIVE_DIAG_RING_TEST_LOCK: StdMutex<()> = StdMutex::new(());

pub(super) fn is_secret_value_delim(c: char) -> bool {
    matches!(
        c,
        ';' | '&' | ' ' | '\t' | '"' | '\'' | ',' | ')' | ']' | '}' | '|'
    )
}

pub(super) fn is_path_segment_delim(c: char) -> bool {
    matches!(
        c,
        '/' | '\\' | ' ' | '\t' | '"' | '\'' | ';' | ',' | ')' | ']' | '}' | '|'
    )
}

pub(super) fn redact_header_secrets_ci(input: &str) -> String {
    const HEADERS: &[&str] = &[
        "authorization:",
        "user-api-key:",
        "x-csrf-token:",
        "set-cookie:",
        "cookie:",
    ];
    let lower = input.to_ascii_lowercase();
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut cursor = 0usize;

    while cursor < input.len() {
        let mut next_match: Option<(usize, usize, bool)> = None;
        for &hdr in HEADERS {
            let mut search_from = cursor;
            while let Some(rel) = lower[search_from..].find(hdr) {
                let pos = search_from + rel;
                let boundary_ok = pos == 0
                    || (!bytes[pos - 1].is_ascii_alphanumeric()
                        && bytes[pos - 1] != b'-'
                        && bytes[pos - 1] != b'_');
                if boundary_ok {
                    let is_auth = hdr == "authorization:";
                    if next_match.is_none_or(|(best_pos, _, _)| pos < best_pos) {
                        next_match = Some((pos, hdr.len(), is_auth));
                    }
                    break;
                }
                search_from = pos + 1;
            }
        }

        let Some((pos, key_len, is_auth)) = next_match else {
            out.push_str(&input[cursor..]);
            break;
        };

        out.push_str(&input[cursor..pos + key_len]);
        let mut val_start = pos + key_len;
        while val_start < bytes.len() && matches!(bytes[val_start], b' ' | b'\t') {
            out.push(bytes[val_start] as char);
            val_start += 1;
        }
        let mut quote_char: Option<u8> = None;
        if val_start < bytes.len() && matches!(bytes[val_start], b'"' | b'\'') {
            quote_char = Some(bytes[val_start]);
            out.push(bytes[val_start] as char);
            val_start += 1;
        }
        let rest = &input[val_start..];
        let mut consume_from = val_start;
        if is_auth {
            let rest_lower = &lower[val_start..];
            for scheme in ["bearer ", "basic ", "token "] {
                if rest_lower.starts_with(scheme) {
                    let mut after_scheme = val_start + scheme.len();
                    while after_scheme < bytes.len() && matches!(bytes[after_scheme], b' ' | b'\t')
                    {
                        after_scheme += 1;
                    }
                    consume_from = after_scheme;
                    break;
                }
            }
        }
        let token_rest = &input[consume_from..];
        let token_end_rel = if let Some(q) = quote_char {
            token_rest
                .find(|c: char| (c as u32) == (q as u32) || is_secret_value_delim(c))
                .unwrap_or(token_rest.len())
        } else {
            token_rest
                .find(is_secret_value_delim)
                .unwrap_or(token_rest.len())
        };
        let val_end = consume_from + token_end_rel;
        if val_end > val_start {
            out.push_str("<REDACTED>");
            cursor = val_end;
        } else if !rest.is_empty() {
            cursor = val_start;
        } else {
            cursor = input.len();
        }
    }
    out
}

pub(super) fn redact_bearer_tokens_ci(input: &str) -> String {
    let lower = input.to_ascii_lowercase();
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut cursor = 0usize;

    while let Some(rel) = lower[cursor..].find("bearer") {
        let pos = cursor + rel;
        let before_ok = pos == 0
            || (!bytes[pos - 1].is_ascii_alphanumeric()
                && bytes[pos - 1] != b'_'
                && bytes[pos - 1] != b'-');
        let after = pos + "bearer".len();
        let has_ws = after < bytes.len() && matches!(bytes[after], b' ' | b'\t');
        if !before_ok || !has_ws {
            out.push_str(&input[cursor..after]);
            cursor = after;
            continue;
        }
        let mut tok_start = after;
        while tok_start < bytes.len() && matches!(bytes[tok_start], b' ' | b'\t') {
            tok_start += 1;
        }
        let tok_rest = &input[tok_start..];
        let tok_len = tok_rest
            .find(is_secret_value_delim)
            .unwrap_or(tok_rest.len());
        if tok_len == 0 {
            out.push_str(&input[cursor..tok_start]);
            cursor = tok_start;
            continue;
        }
        out.push_str(&input[cursor..tok_start]);
        out.push_str("<REDACTED>");
        cursor = tok_start + tok_len;
    }
    out.push_str(&input[cursor..]);
    out
}

pub(super) fn redact_cookie_kv_ci(input: &str) -> String {
    const KEYS: &[&str] = &[
        "_t=",
        "_rt=",
        "_forum_session=",
        "cf_clearance=",
        "__cf_bm=",
        "authentication_data=",
    ];
    let lower = input.to_ascii_lowercase();
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut cursor = 0usize;

    while cursor < input.len() {
        let mut next_match: Option<(usize, usize)> = None;
        for &key in KEYS {
            let mut search_from = cursor;
            while let Some(rel) = lower[search_from..].find(key) {
                let pos = search_from + rel;
                let boundary_ok = pos == 0
                    || (!bytes[pos - 1].is_ascii_alphanumeric() && bytes[pos - 1] != b'_');
                if boundary_ok {
                    if next_match.is_none_or(|(best_pos, _)| pos < best_pos) {
                        next_match = Some((pos, key.len()));
                    }
                    break;
                }
                search_from = pos + 1;
            }
        }

        let Some((pos, key_len)) = next_match else {
            out.push_str(&input[cursor..]);
            break;
        };

        let val_start = pos + key_len;
        let rest = &input[val_start..];
        let end_rel = rest.find(is_secret_value_delim).unwrap_or(rest.len());
        out.push_str(&input[cursor..val_start]);
        out.push_str("<REDACTED>");
        cursor = val_start + end_rel;
    }
    out
}

pub(super) fn is_b64url_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'-' || b == b'_'
}

pub(super) fn redact_jwts(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut cursor = 0usize;

    while let Some(rel) = input[cursor..].find("eyJ") {
        let pos = cursor + rel;
        let boundary_ok = pos == 0 || !is_b64url_byte(bytes[pos - 1]);
        if !boundary_ok {
            out.push_str(&input[cursor..pos + 3]);
            cursor = pos + 3;
            continue;
        }
        let mut i = pos;
        while i < bytes.len() && is_b64url_byte(bytes[i]) {
            i += 1;
        }
        let seg1_len = i - pos;
        if seg1_len >= 6 && i < bytes.len() && bytes[i] == b'.' {
            let seg2_start = i + 1;
            let mut j = seg2_start;
            while j < bytes.len() && is_b64url_byte(bytes[j]) {
                j += 1;
            }
            let seg2_len = j - seg2_start;
            if seg2_len >= 6 && j < bytes.len() && bytes[j] == b'.' {
                let seg3_start = j + 1;
                let mut k = seg3_start;
                while k < bytes.len() && is_b64url_byte(bytes[k]) {
                    k += 1;
                }
                let seg3_len = k - seg3_start;
                if seg3_len >= 4 {
                    out.push_str(&input[cursor..pos]);
                    out.push_str("<REDACTED_JWT>");
                    cursor = k;
                    continue;
                }
            }
        }
        out.push_str(&input[cursor..pos + 3]);
        cursor = pos + 3;
    }
    out.push_str(&input[cursor..]);
    out
}

pub(super) fn is_email_local_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'%' | b'+' | b'-')
}

pub(super) fn is_email_domain_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-')
}

pub(super) fn is_valid_email_domain(domain: &str) -> bool {
    if !domain.contains('.') || domain.starts_with('.') || domain.ends_with('.') {
        return false;
    }
    let mut tld = "";
    for label in domain.split('.') {
        if label.is_empty() || label.starts_with('-') || label.ends_with('-') {
            return false;
        }
        tld = label;
    }
    tld.len() >= 2 && tld.bytes().all(|b| b.is_ascii_alphabetic())
}

pub(super) fn redact_emails(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut cursor = 0usize;
    let mut search = 0usize;

    while let Some(rel) = input[search..].find('@') {
        let at = search + rel;
        let mut local_start = at;
        while local_start > cursor && is_email_local_byte(bytes[local_start - 1]) {
            local_start -= 1;
        }
        while local_start < at && bytes[local_start] == b'.' {
            local_start += 1;
        }
        let mut dom_end = at + 1;
        while dom_end < bytes.len() && is_email_domain_byte(bytes[dom_end]) {
            dom_end += 1;
        }
        while dom_end > at + 1 && bytes[dom_end - 1] == b'.' {
            dom_end -= 1;
        }
        let local_ok = local_start < at && bytes[at - 1] != b'.';
        let domain = &input[at + 1..dom_end];
        if local_ok && is_valid_email_domain(domain) {
            out.push_str(&input[cursor..local_start]);
            out.push_str("<REDACTED_EMAIL>");
            cursor = dom_end;
            search = dom_end;
        } else {
            search = at + 1;
        }
    }
    out.push_str(&input[cursor..]);
    out
}

pub(super) fn redact_os_home_paths_ci(input: &str) -> String {
    let lower = input.to_ascii_lowercase();
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut cursor = 0usize;

    while cursor < input.len() {
        let mut next_match: Option<(usize, usize)> = None;

        for prefix in ["/users/", "/home/"] {
            let mut search_from = cursor;
            while let Some(rel) = lower[search_from..].find(prefix) {
                let pos = search_from + rel;
                let boundary_ok =
                    pos == 0 || (!bytes[pos - 1].is_ascii_alphanumeric() && bytes[pos - 1] != b'_');
                if boundary_ok {
                    if next_match.is_none_or(|(best, _)| pos < best) {
                        next_match = Some((pos, prefix.len()));
                    }
                    break;
                }
                search_from = pos + 1;
            }
        }

        for win_prefix in [":\\users\\", ":/users/"] {
            let mut search_from = cursor;
            while let Some(rel) = lower[search_from..].find(win_prefix) {
                let colon_pos = search_from + rel;
                if colon_pos >= 1 && bytes[colon_pos - 1].is_ascii_alphabetic() {
                    let drive_pos = colon_pos - 1;
                    let boundary_ok = drive_pos == 0
                        || (!bytes[drive_pos - 1].is_ascii_alphanumeric()
                            && bytes[drive_pos - 1] != b'_');
                    if boundary_ok {
                        if next_match.is_none_or(|(best, _)| drive_pos < best) {
                            next_match = Some((drive_pos, 1 + win_prefix.len()));
                        }
                        break;
                    }
                }
                search_from = colon_pos + 1;
            }
        }

        let Some((pos, prefix_len)) = next_match else {
            out.push_str(&input[cursor..]);
            break;
        };

        let seg_start = pos + prefix_len;
        let rest = &input[seg_start..];
        let seg_len = rest.find(is_path_segment_delim).unwrap_or(rest.len());
        out.push_str(&input[cursor..seg_start]);
        if seg_len > 0 {
            out.push_str("<USER>");
            cursor = seg_start + seg_len;
        } else {
            cursor = seg_start;
        }
    }
    out
}

// Strip the entire grant before a native diagnostic can enter the ring or be truncated.
pub(super) fn redact_qr_login_uris(input: &str) -> String {
    let lower = input.to_ascii_lowercase();
    let mut out = String::with_capacity(input.len());
    let mut cursor = 0;
    for (start, _) in lower.match_indices("lindo:") {
        if start < cursor {
            continue;
        }
        let rest = &input[start..];
        // Legacy clients masked individual fields. A placeholder in the middle
        // of a grant must not expose the remaining OTP or username.
        let mut len = 0;
        loop {
            let tail = &rest[len..];
            len += tail
                .find(|c: char| c.is_whitespace() || matches!(c, '"' | '\'' | '<' | '>'))
                .unwrap_or(tail.len());
            if !rest[len..].starts_with("<REDACTED>") {
                break;
            }
            len += "<REDACTED>".len();
        }
        let Some((route, query)) = rest[..len].split_once('?') else {
            continue;
        };
        if !query.is_empty() && is_qr_login_uri(route) {
            out.push_str(&input[cursor..start]);
            out.push_str("lindo://qr-login?<REDACTED>");
            cursor = start + len;
        }
    }
    out.push_str(&input[cursor..]);
    out
}

pub fn redact_native_diag_fragment(raw: &str) -> String {
    let normalized = redact_qr_login_uris(raw).replace(['\r', '\n'], " ");
    let step1 = redact_header_secrets_ci(&normalized);
    let step2 = redact_bearer_tokens_ci(&step1);
    let step3 = redact_cookie_kv_ci(&step2);
    let step4 = redact_jwts(&step3);
    let step5 = redact_emails(&step4);
    redact_os_home_paths_ci(&step5)
}

pub(super) fn format_native_diag_line(
    level: &str,
    category: &str,
    tag: &str,
    summary: &str,
    detail: Option<&str>,
) -> String {
    let ts = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Millis, true);
    let safe_summary = redact_native_diag_fragment(summary);
    let mut line = format!("[{ts}] [{level}] [{category}/{tag}] {safe_summary}");
    if let Some(d) = detail.map(str::trim).filter(|s| !s.is_empty()) {
        let safe_detail = redact_native_diag_fragment(d);
        line.push_str(" | ");
        line.push_str(&safe_detail);
    }
    if line.chars().count() > 600 {
        line = line.chars().take(600).collect::<String>() + "…";
    }
    line
}

pub fn record_native_diag_ring(
    level: &str,
    category: &str,
    tag: &str,
    summary: &str,
    detail: Option<&str>,
) {
    let ring = NATIVE_DIAG_RING
        .get_or_init(|| StdMutex::new(VecDeque::with_capacity(MAX_NATIVE_DIAG_RING_ENTRIES)));
    let line = format_native_diag_line(level, category, tag, summary, detail);
    {
        let mut guard = ring.lock().unwrap();
        while guard.len() >= MAX_NATIVE_DIAG_RING_ENTRIES {
            guard.pop_front();
        }
        guard.push_back(line);
    }
}

/// Non-blocking variant of `record_native_diag_ring` for panic hooks and `log::Log` callbacks:
/// uses `try_lock()` so a panic or warning occurring while the current thread already holds
/// `NATIVE_DIAG_RING` can never self-deadlock.
pub fn try_record_native_diag_ring(
    level: &str,
    category: &str,
    tag: &str,
    summary: &str,
    detail: Option<&str>,
) -> bool {
    let ring = NATIVE_DIAG_RING
        .get_or_init(|| StdMutex::new(VecDeque::with_capacity(MAX_NATIVE_DIAG_RING_ENTRIES)));
    let line = format_native_diag_line(level, category, tag, summary, detail);
    match ring.try_lock() {
        Ok(mut guard) => {
            while guard.len() >= MAX_NATIVE_DIAG_RING_ENTRIES {
                guard.pop_front();
            }
            guard.push_back(line);
            true
        }
        Err(_) => false,
    }
}

pub fn lock_native_diag_ring_for_test() -> std::sync::MutexGuard<'static, VecDeque<String>> {
    NATIVE_DIAG_RING
        .get_or_init(|| StdMutex::new(VecDeque::with_capacity(MAX_NATIVE_DIAG_RING_ENTRIES)))
        .lock()
        .unwrap()
}

pub fn snapshot_native_diag_ring() -> Vec<String> {
    NATIVE_DIAG_RING
        .get()
        .and_then(|ring| ring.lock().ok())
        .map(|guard| guard.iter().cloned().collect())
        .unwrap_or_default()
}

pub fn clear_native_diag_ring() {
    if let Some(ring) = NATIVE_DIAG_RING.get() {
        ring.lock().unwrap().clear();
    }
}

pub fn emit_diag(
    app: &CoreHostHandle,
    level: &str,
    category: &str,
    tag: &str,
    summary: &str,
    detail: Option<&str>,
) {
    record_native_diag_ring(level, category, tag, summary, detail);
    let safe_summary = redact_native_diag_fragment(summary);
    let mut payload = json!({
        "level": level,
        "category": category,
        "tag": tag,
        "summary": safe_summary
    });
    if let Some(d) = detail.map(str::trim).filter(|s| !s.is_empty()) {
        payload["detail"] = json!(redact_native_diag_fragment(d));
    }
    let _ = app.emit("lindo://diag-event", payload);
}


impl BridgeEngine {
    pub fn diag_runtime_snapshot(&self) -> DiagRuntimeSnapshot {
        let now = Instant::now();
        let now_ms = now_epoch_ms();
        let rem = |opt: Option<Instant>| -> u64 {
            opt.and_then(|t| t.checked_duration_since(now))
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0)
        };
        let (
            bridge_ua,
            origin_ready,
            verifying,
            bootstrap_challenged,
            cf_attention_notified,
            rate_limit_remain_ms,
            fg_challenge_remain_ms,
            bg_challenge_remain_ms,
            media_cooldown_remain_ms,
            challenge_429_streak,
        ) = {
            let rt = self.inner.lock().unwrap();
            (
                rt.bridge_ua.clone(),
                rt.origin_ready,
                rt.verifying,
                rt.bootstrap_challenged,
                rt.cf_attention_notified,
                rem(rt.rate_limit_until),
                rem(rt.fg_challenge_until),
                rem(rt.bg_challenge_until),
                rem(rt.media_cooldown_until),
                rt.challenge_429_streak,
            )
        };
        let (has_cookie_t, has_forum_session, has_cf_clearance, saved_accounts_count) = {
            let st = self.state.lock().unwrap();
            let cmap = Self::parse_cookie_map(&st.raw_cookies);
            (
                cmap.get("_t").map(|v| !v.trim().is_empty()).unwrap_or(false),
                cmap.get("_forum_session")
                    .map(|v| !v.trim().is_empty())
                    .unwrap_or(false),
                cmap.get("cf_clearance")
                    .map(|v| !v.trim().is_empty())
                    .unwrap_or(false),
                st.saved_accounts.len(),
            )
        };
        let cf_clearance_age_secs = self.cf_authority.lock().unwrap().age_secs(now_ms);
        let v_snap = self.verify_coord.lock().unwrap().snapshot(now);
        let pacer_rate_per_sec =
            (self.api_pacer.lock().unwrap().current_rate() * 100.0).round() / 100.0;
        let session_generation = self.session_generation.load(Ordering::Acquire);
        let (media_cache_entries, media_cache_bytes) = {
            let mc = self.media_cache.lock().unwrap();
            (mc.entries.len(), mc.total_bytes)
        };
        let ech_mode_pref = self.state.lock().unwrap().preferences.ech_routing_mode.clone();
        let ech_state = crate::ech_desktop::refresh_status_snapshot(&ech_mode_pref);
        let (chl429_recent_count, last_pass_age_secs) = {
            let mut det = self.challenge_loop_detector.lock().unwrap();
            (
                det.recent_challenge_429_count(now_ms),
                det.last_pass_age_secs(now_ms),
            )
        };
        DiagRuntimeSnapshot {
            startup_log: String::new(),
            os: std::env::consts::OS.to_string(),
            arch: std::env::consts::ARCH.to_string(),
            bridge_ua,
            origin_ready,
            verifying: verifying || v_snap.active,
            bootstrap_challenged,
            cf_attention_notified,
            has_cookie_t,
            has_forum_session,
            has_cf_clearance,
            cf_clearance_age_secs,
            saved_accounts_count,
            rate_limit_remain_ms,
            fg_challenge_remain_ms,
            bg_challenge_remain_ms,
            media_cooldown_remain_ms,
            challenge_429_streak,
            chl429_recent_count,
            last_pass_age_secs,
            verify_round: v_snap.round,
            pending_connection_round: v_snap.pending_connection_round,
            verify_consecutive_failures: v_snap.consecutive_failures,
            verify_cooldown_remain_ms: v_snap.cooldown_remain_ms,
            verify_ineffective_breaker: v_snap.cooldown_is_ineffective
                && v_snap.cooldown_remain_ms > 0,
            pacer_rate_per_sec,
            session_generation,
            media_cache_entries,
            media_cache_bytes,
            memory_diag: None,
            ech_state,
            native_diag_ring: snapshot_native_diag_ring(),
        }
    }

}
