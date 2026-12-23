use serde_json::Value;

/// Percent-encode a URL path segment or query parameter (RFC 3986 unreserved characters preserved).
pub fn encode_url_component(input: &str) -> String {
    let mut out = String::with_capacity(input.len() + 8);
    for b in input.bytes() {
        let unreserved = b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~');
        if unreserved {
            out.push(b as char);
        } else {
            out.push('%');
            let hi = (b >> 4) & 0x0f;
            let lo = b & 0x0f;
            out.push(hex_upper(hi));
            out.push(hex_upper(lo));
        }
    }
    out
}

fn hex_upper(nibble: u8) -> char {
    match nibble {
        0..=9 => (b'0' + nibble) as char,
        10..=15 => (b'A' + (nibble - 10)) as char,
        _ => '0',
    }
}

/// Normalize a relative or absolute linux.do asset/avatar URL to an absolute `https://linux.do/...` URL.
pub fn normalize_site_url(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    if trimmed.starts_with("https://") || trimmed.starts_with("http://") {
        return trimmed.to_string();
    }
    if trimmed.starts_with("//") {
        return format!("https:{trimmed}");
    }
    if trimmed.starts_with('/') {
        return format!("https://linux.do{trimmed}");
    }
    format!("https://linux.do/{trimmed}")
}

/// Extract a Discourse human-readable error message from a JSON response body (`errors` array or `error` field).
pub fn extract_discourse_error(raw_body: &str) -> Option<String> {
    let trimmed = raw_body.trim();
    if !trimmed.starts_with('{') {
        return None;
    }
    let val: Value = serde_json::from_str(trimmed).ok()?;
    if let Some(arr) = val.get("errors").and_then(Value::as_array) {
        let msgs: Vec<String> = arr
            .iter()
            .filter_map(|v| v.as_str().map(str::trim).filter(|s| !s.is_empty()))
            .map(ToOwned::to_owned)
            .collect();
        if !msgs.is_empty() {
            return Some(msgs.join("；"));
        }
    }
    for key in ["error", "message", "error_type", "failed"] {
        if let Some(s) = val
            .get(key)
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty() && *s != "FAILED")
        {
            return Some(s.to_string());
        }
    }
    None
}

/// Translate common Discourse English server errors to natural Chinese while preserving already-Chinese messages.
pub fn translate_error_zh(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    let lower = trimmed.to_ascii_lowercase();
    if lower.contains("not_logged_in") || lower.contains("need to be logged in") {
        return "登录态已失效，请重新登录".to_string();
    }
    if lower.contains("invalid_access") || lower.contains("not allowed to") {
        return "当前账号没有执行该操作的权限".to_string();
    }
    if lower.contains("rate limit") || lower.contains("too many requests") || lower.contains("slow down") {
        return "操作过于频繁，请稍后再试".to_string();
    }
    if lower.contains("bad csrf") || lower.contains("csrf") {
        return "会话校验已刷新，请重试一次".to_string();
    }
    if lower.contains("title is too short") || lower.contains("title seems unclear") {
        return "标题过短或不够清晰，请补充后再发布".to_string();
    }
    if lower.contains("body is too short") || lower.contains("post can't be empty") {
        return "正文内容过短，请多写一点再提交".to_string();
    }
    if lower.contains("body seems unclear") {
        return "正文内容不够清晰，请补充完整表述".to_string();
    }
    if lower.contains("too similar to what you recently posted") {
        return "与最近发布的内容过于相似，请稍作修改".to_string();
    }
    if lower.contains("topic is closed") || lower.contains("topic has been closed") {
        return "该话题已关闭，无法继续回复".to_string();
    }
    if lower.contains("not found") || lower.contains("could not find") {
        return "目标内容不存在或已被删除".to_string();
    }
    trimmed.to_string()
}

/// Classify a `discourse-boosts` submit failure identically across Desktop, Android, and HarmonyOS.
/// Returns `(disable_can_boost, friendly_zh_message)` — 1:1 aligned with Android `LinDoNetworkStack.kt`.
pub fn classify_boost_submit_failure(raw_error: Option<&str>) -> (bool, String) {
    let raw = raw_error.map(str::trim).unwrap_or_default();
    let lower = raw.to_ascii_lowercase();
    if lower.contains("maximum number of boosts")
        || lower.contains("post_boost_limit_reached")
        || lower.contains("reached the maximum")
        || raw.contains("短评已达上限")
        || raw.contains("达到上限")
    {
        return (true, "该楼层短评已达上限".to_string());
    }
    if lower.contains("already boosted")
        || lower.contains("already_boosted")
        || raw.contains("已经发过短评")
        || raw.contains("已发过短评")
    {
        return (true, "你已发过短评".to_string());
    }
    if lower.contains("cannot boost")
        || lower.contains("not allowed to boost")
        || lower.contains("can_boost")
    {
        return (true, "当前楼层暂不支持发短评".to_string());
    }
    if raw.is_empty() {
        return (false, "发送短评失败，请稍后重试".to_string());
    }
    (false, raw.to_string())
}

/// Returns true if an HTTP response indicates Discourse rejected authentication (not a Cloudflare challenge).
pub fn is_discourse_unauthenticated(status: u16, body: &str, is_challenge: bool) -> bool {
    if is_challenge {
        return false;
    }
    if status == 401 {
        return true;
    }
    if status == 403 {
        let t = body.trim_start();
        return t.contains("\"not_logged_in\"")
            || t.contains("need to be logged in")
            || t.contains("You need to be logged in");
    }
    false
}

/// Strip HTML tags linearly in O(n) without regex backtracking.
pub fn strip_html_tags(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut in_tag = false;
    let mut quote: Option<char> = None;
    for ch in input.chars() {
        if in_tag {
            if let Some(q) = quote {
                if ch == q {
                    quote = None;
                }
            } else if ch == '"' || ch == '\'' {
                quote = Some(ch);
            } else if ch == '>' {
                in_tag = false;
                out.push(' ');
            }
        } else if ch == '<' {
            in_tag = true;
            quote = None;
        } else {
            out.push(ch);
        }
    }
    out
}

/// Decode common HTML named & numeric entities (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&#39;`, `&#x...;`, `&#...;`).
pub fn decode_html_entities(input: &str) -> String {
    if !input.contains('&') {
        return input.to_string();
    }
    let bytes = input.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len);
    let mut i = 0usize;
    while i < len {
        if bytes[i] == b'&' {
            if let Some(semi_rel) = input[i + 1..].find(';') {
                if semi_rel > 0 && semi_rel <= 12 {
                    let entity = &input[i + 1..i + 1 + semi_rel];
                    if let Some(decoded) = decode_single_entity(entity) {
                        out.push_str(&decoded);
                        i += semi_rel + 2;
                        continue;
                    }
                }
            }
        }
        let ch = input[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

fn decode_single_entity(entity: &str) -> Option<String> {
    match entity {
        "amp" => Some("&".to_string()),
        "lt" => Some("<".to_string()),
        "gt" => Some(">".to_string()),
        "quot" => Some("\"".to_string()),
        "apos" => Some("'".to_string()),
        "nbsp" => Some(" ".to_string()),
        "hellip" => Some("…".to_string()),
        "mdash" => Some("—".to_string()),
        "ndash" => Some("–".to_string()),
        "middot" => Some("·".to_string()),
        "laquo" => Some("«".to_string()),
        "raquo" => Some("»".to_string()),
        "lsquo" => Some("‘".to_string()),
        "rsquo" => Some("’".to_string()),
        "ldquo" => Some("“".to_string()),
        "rdquo" => Some("”".to_string()),
        _ if entity.starts_with("#x") || entity.starts_with("#X") => {
            let cp = u32::from_str_radix(&entity[2..], 16).ok()?;
            char::from_u32(cp).map(|c| c.to_string())
        }
        _ if entity.starts_with('#') => {
            let cp = entity[1..].parse::<u32>().ok()?;
            char::from_u32(cp).map(|c| c.to_string())
        }
        _ => None,
    }
}

/// Collapse runs of ASCII/Unicode whitespace into single spaces and trim ends.
pub fn collapse_whitespace(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut last_was_ws = true;
    for ch in input.chars() {
        if ch.is_whitespace() || ch == '\u{00a0}' {
            if !last_was_ws {
                out.push(' ');
                last_was_ws = true;
            }
        } else {
            out.push(ch);
            last_was_ws = false;
        }
    }
    if out.ends_with(' ') {
        out.pop();
    }
    out
}

/// Decode a Discourse HTML title or excerpt snippet into clean plain text.
pub fn decode_html_snippet(raw: &str) -> String {
    let stripped = strip_html_tags(raw);
    let decoded = decode_html_entities(&stripped);
    collapse_whitespace(&decoded)
}

/// Clean search / notification excerpt snippets (strips tags, decodes entities, removes Discourse `&hellip;` artifacts).
pub fn clean_search_snippet(raw: Option<&str>) -> String {
    let Some(text) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return String::new();
    };
    decode_html_snippet(text)
}

/// Extract username from a Discourse `/user_avatar/linux.do/{username}/...` URL if present.
pub fn extract_username_from_avatar_url(raw: Option<&str>) -> Option<String> {
    let url = raw?.trim();
    let marker = "/user_avatar/";
    let idx = url.find(marker)?;
    let rest = &url[idx + marker.len()..];
    let mut parts = rest.split('/');
    let _host = parts.next()?;
    let user = parts.next()?.trim();
    if user.is_empty() || user.eq_ignore_ascii_case("system") {
        None
    } else {
        Some(user.to_string())
    }
}
