// @contract
// Owned state:    none (pure URI / deep-link allow-list parser)
// Inputs/Events:  resolve_feature_url, extract_first_shared_in_app_route_url, extract_in_app_route_url
// Forbidden:      network I/O, global mutable state
// Log tag:        [deeplink.route_url]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test routing_bdd

use serde::Serialize;

const FEATURE_SLUGS: &[&str] = &[
    "beta",
    "network",
    "diagnostics",
    "appearance",
    "apps",
    "shortcuts",
];
const OLD_GUIDE_PREFIX: &str = "https://lucaslus.github.io/LinDo/go/";
const BLOCKED_DEEP_LINK_PREFIXES: &[&str] =
    &["/user-api-key", "/login", "/session", "/challenge", "/auth"];

fn is_legacy_retired_host(host: &str) -> bool {
    if host.len() != 24 {
        return false;
    }
    let mut hash: u64 = 0xcbf29ce484222325;
    for b in host.bytes() {
        hash = (hash ^ (b as u64)).wrapping_mul(1099511628211);
    }
    hash == 0x1ce1003d48c6cef1
}

pub fn resolve_feature_url(raw: &str) -> Option<String> {
    let char_len = raw.chars().count();
    if !(12..=180).contains(&char_len) {
        return None;
    }
    let key: String = if raw.starts_with("lindo://go/") || raw.starts_with("#lindo-go-") {
        raw.to_string()
    } else if let Some(rest) = raw.strip_prefix(OLD_GUIDE_PREFIX) {
        format!("lindo://go/{}", rest.trim_end_matches('/'))
    } else if raw.contains("#lindo-go-") {
        let idx = raw.find("#lindo-go-")?;
        let prefix = &raw[..idx];
        let frag = &raw[idx..];
        let slug = frag.strip_prefix("#lindo-go-")?;
        if slug.is_empty() || !slug.bytes().all(|b| b.is_ascii_lowercase()) {
            return None;
        }
        let body = prefix.strip_prefix("https://linux.do").unwrap_or(prefix);
        let t_rest = body.strip_prefix("/t/")?.trim_end_matches('/');
        let segs: Vec<&str> = t_rest.split('/').collect();
        let valid_topic_path = match segs.as_slice() {
            [topic_id] => !topic_id.is_empty() && topic_id.bytes().all(|b| b.is_ascii_digit()),
            [slug_seg, topic_id] => {
                !slug_seg.is_empty()
                    && !slug_seg.chars().any(char::is_whitespace)
                    && !topic_id.is_empty()
                    && topic_id.bytes().all(|b| b.is_ascii_digit())
            }
            [slug_seg, topic_id, post_num] => {
                !slug_seg.is_empty()
                    && !slug_seg.chars().any(char::is_whitespace)
                    && !topic_id.is_empty()
                    && topic_id.bytes().all(|b| b.is_ascii_digit())
                    && !post_num.is_empty()
                    && post_num.bytes().all(|b| b.is_ascii_digit())
            }
            _ => false,
        };
        if !valid_topic_path {
            return None;
        }
        frag.to_string()
    } else {
        let idx = raw.find("/dl/assets/lindo-go/")?;
        let prefix = &raw[..idx];
        let host = prefix.strip_prefix("https://")?.strip_suffix(":18443")?;
        if host.len() != 24
            || !host
                .bytes()
                .all(|b| matches!(b, b'a'..=b'z' | b'0'..=b'9' | b'.' | b'-'))
            || !is_legacy_retired_host(host)
        {
            return None;
        }
        let slug = raw[idx + "/dl/assets/lindo-go/".len()..].trim_end_matches('/');
        if slug.is_empty() || !slug.bytes().all(|b| b.is_ascii_lowercase()) {
            return None;
        }
        format!("lindo://go/{slug}")
    };

    for &slug in FEATURE_SLUGS {
        let expected_url = format!("lindo://go/{slug}");
        let expected_anchor = format!("#lindo-go-{slug}");
        if key == expected_url || key == expected_anchor {
            return Some(expected_url);
        }
    }
    None
}

#[derive(Debug)]
struct ParsedBasicUri<'a> {
    scheme: String,
    host: String,
    port: Option<u16>,
    raw_path: &'a str,
    decoded_path: String,
    raw_query: &'a str,
    raw_fragment: &'a str,
}

fn percent_decode_utf8(input: &str) -> Option<String> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0usize;
    while i < bytes.len() {
        match bytes[i] {
            b'%' => {
                if i + 2 >= bytes.len() {
                    return None;
                }
                let h1 = (bytes[i + 1] as char).to_digit(16)?;
                let h2 = (bytes[i + 2] as char).to_digit(16)?;
                out.push(((h1 << 4) | h2) as u8);
                i += 3;
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8(out).ok()
}

fn contains_rfc2396_illegal_char(s: &str) -> bool {
    s.bytes().any(|b| {
        matches!(
            b,
            b'"' | b'<' | b'>' | b'`' | b'{' | b'}' | b'|' | b'^' | b'[' | b']' | b'\\'
        )
    })
}

fn parse_basic_uri(raw: &str) -> Option<ParsedBasicUri<'_>> {
    let scheme_sep = raw.find("://")?;
    if scheme_sep == 0 {
        return None;
    }
    let scheme_raw = &raw[..scheme_sep];
    let mut scheme_chars = scheme_raw.chars();
    if !scheme_chars.next()?.is_ascii_alphabetic() {
        return None;
    }
    if !scheme_chars.all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '.' | '-')) {
        return None;
    }
    let scheme = scheme_raw.to_ascii_lowercase();

    let mut rest = &raw[scheme_sep + 3..];
    let raw_fragment = if let Some(hash_idx) = rest.find('#') {
        let f = &rest[hash_idx + 1..];
        rest = &rest[..hash_idx];
        f
    } else {
        ""
    };
    let raw_query = if let Some(q_idx) = rest.find('?') {
        let q = &rest[q_idx + 1..];
        rest = &rest[..q_idx];
        q
    } else {
        ""
    };

    if rest.contains('\\')
        || contains_rfc2396_illegal_char(raw_query)
        || contains_rfc2396_illegal_char(raw_fragment)
    {
        return None;
    }

    let (authority, raw_path) = if let Some(slash_idx) = rest.find('/') {
        (&rest[..slash_idx], &rest[slash_idx..])
    } else {
        (rest, "")
    };

    if authority.is_empty() || authority.contains('@') || contains_rfc2396_illegal_char(raw_path) {
        return None;
    }

    let (host_raw, port) = if let Some(colon_idx) = authority.rfind(':') {
        if !authority.ends_with(']') {
            let port_str = &authority[colon_idx + 1..];
            if port_str.is_empty() || !port_str.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            let parsed_port: u16 = port_str.parse().ok()?;
            if parsed_port == 0 {
                return None;
            }
            (&authority[..colon_idx], Some(parsed_port))
        } else {
            (authority, None)
        }
    } else {
        (authority, None)
    };

    if host_raw.is_empty() {
        return None;
    }
    let is_ipv6_literal = host_raw.starts_with('[') && host_raw.ends_with(']');
    if !is_ipv6_literal && contains_rfc2396_illegal_char(host_raw) {
        return None;
    }
    let decoded_path = if raw_path.is_empty() {
        String::new()
    } else {
        percent_decode_utf8(raw_path)?
    };

    Some(ParsedBasicUri {
        scheme,
        host: host_raw.to_ascii_lowercase(),
        port,
        raw_path,
        decoded_path,
        raw_query,
        raw_fragment,
    })
}

fn has_web_one_query_param(raw_query: &str) -> bool {
    if raw_query.trim().is_empty() {
        return false;
    }
    raw_query.split('&').any(|pair| {
        let clean = pair.trim();
        if clean.eq_ignore_ascii_case("web=1") {
            return true;
        }
        clean
            .split_once('=')
            .is_some_and(|(k, v)| k.eq_ignore_ascii_case("web") && v.eq_ignore_ascii_case("1"))
    })
}

fn matches_path_segment_prefix(lower_path: &str, prefix: &str) -> bool {
    if !lower_path.starts_with(prefix) {
        return false;
    }
    if lower_path.len() == prefix.len() {
        return true;
    }
    lower_path.as_bytes().get(prefix.len()) == Some(&b'/')
}

fn has_non_empty_tail(path: &str, prefix: &str) -> bool {
    let Some(head) = path.get(..prefix.len()) else {
        return false;
    };
    if !head.eq_ignore_ascii_case(prefix) {
        return false;
    }
    path.get(prefix.len()..)
        .is_some_and(|tail| !tail.trim_matches('/').is_empty())
}

fn is_allowed_https_content_path(raw_path: &str, decoded_path: &str) -> bool {
    if raw_path.is_empty() || !raw_path.starts_with('/') {
        return false;
    }
    if raw_path.starts_with("//") || raw_path.contains("//") {
        return false;
    }
    if decoded_path.contains('\\')
        || decoded_path.split('/').any(|seg| seg == ".." || seg == ".")
    {
        return false;
    }

    let lower_decoded = decoded_path.to_ascii_lowercase();
    let lower_raw = raw_path.to_ascii_lowercase();
    for &blocked in BLOCKED_DEEP_LINK_PREFIXES {
        if matches_path_segment_prefix(&lower_decoded, blocked)
            || matches_path_segment_prefix(&lower_raw, blocked)
        {
            return false;
        }
    }

    for prefix in ["/t/", "/p/", "/c/", "/tag/", "/tags/", "/u/"] {
        if has_non_empty_tail(raw_path, prefix) && has_non_empty_tail(decoded_path, prefix) {
            return true;
        }
    }

    matches_path_segment_prefix(&lower_raw, "/badges")
        && matches_path_segment_prefix(&lower_decoded, "/badges")
}

fn build_normalized_https_url(raw_path: &str, raw_query: &str, raw_fragment: &str) -> String {
    let mut out = String::with_capacity(16 + raw_path.len() + raw_query.len() + raw_fragment.len());
    out.push_str("https://linux.do");
    out.push_str(raw_path);
    if !raw_query.trim().is_empty() {
        out.push('?');
        out.push_str(raw_query);
    }
    if !raw_fragment.trim().is_empty() {
        out.push('#');
        out.push_str(raw_fragment);
    }
    out
}

fn is_safe_feature_slug(slug: &str) -> bool {
    !slug.is_empty()
        && slug.len() <= 48
        && slug
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn is_shared_url_terminator(c: char) -> bool {
    c.is_whitespace()
        || matches!(
            c,
            '"' | '\''
                | '`'
                | '<'
                | '>'
                | '（'
                | '）'
                | '【'
                | '】'
                | '《'
                | '》'
                | '「'
                | '」'
                | '『'
                | '』'
                | '“'
                | '”'
                | '‘'
                | '’'
                | '、'
                | '，'
                | '。'
                | '！'
                | '？'
                | '；'
                | '：'
        )
}

fn is_leading_wrapper_char(c: char) -> bool {
    matches!(
        c,
        '"' | '\''
            | '`'
            | '<'
            | '('
            | '['
            | '{'
            | '（'
            | '【'
            | '《'
            | '「'
            | '『'
            | '“'
            | '‘'
    )
}

fn is_trailing_wrapper_char(c: char) -> bool {
    matches!(
        c,
        '"' | '\''
            | '`'
            | '>'
            | ')'
            | ']'
            | '}'
            | '）'
            | '】'
            | '》'
            | '」'
            | '』'
            | '”'
            | '’'
            | '，'
            | '。'
            | '、'
            | '！'
            | '？'
            | '；'
            | '：'
            | ','
            | '.'
            | '!'
            | '?'
            | ';'
            | ':'
    )
}

/// Safely extracts the first allow-listed LINUX DO content link from `Intent.ACTION_SEND` plain text
/// (aligned 1:1 with `v1.1.73` `AndroidDeepLinkPolicy.extractFirstSharedInAppRouteUrl`).
pub fn extract_first_shared_in_app_route_url(shared_text: Option<&str>) -> Option<String> {
    let raw = shared_text?;
    let bounded_owned: String = raw.chars().take(8192).collect();
    let bounded = bounded_owned.trim();
    if bounded.is_empty() {
        return None;
    }
    let bytes = bounded.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        let rest_slice = &bounded[i..];
        let matched_prefix_len = if rest_slice.len() >= 8
            && rest_slice.is_char_boundary(8)
            && rest_slice[..8].eq_ignore_ascii_case("https://")
        {
            8
        } else if rest_slice.len() >= 11
            && rest_slice.is_char_boundary(11)
            && rest_slice[..11].eq_ignore_ascii_case("lindo://go/")
        {
            11
        } else {
            let step = rest_slice.chars().next().map_or(1, char::len_utf8);
            i += step;
            continue;
        };

        let tail = &rest_slice[matched_prefix_len..];
        let mut end_rel = tail.len();
        for (idx, ch) in tail.char_indices() {
            if is_shared_url_terminator(ch) {
                end_rel = idx;
                break;
            }
        }
        let match_len = matched_prefix_len + end_rel;
        if end_rel > 0 {
            let mut candidate = rest_slice[..match_len].trim_start_matches(is_leading_wrapper_char);
            while !candidate.is_empty() {
                if let Some(valid) = extract_in_app_route_url(Some(candidate)) {
                    return Some(valid);
                }
                let Some(last) = candidate.chars().next_back() else {
                    break;
                };
                if !is_trailing_wrapper_char(last) {
                    break;
                }
                let next_len = candidate.len() - last.len_utf8();
                candidate = &candidate[..next_len];
            }
        }
        i += match_len.max(1);
    }
    None
}

pub fn extract_in_app_route_url(raw_uri: Option<&str>) -> Option<String> {
    let trimmed = raw_uri.unwrap_or("").trim();
    if trimmed.is_empty() || trimmed.encode_utf16().count() > 2048 {
        return None;
    }
    if trimmed
        .chars()
        .any(|c| (c as u32) < 32 || (c as u32) == 127 || c.is_whitespace())
    {
        return None;
    }

    let uri = parse_basic_uri(trimmed)?;
    if has_web_one_query_param(uri.raw_query) || uri.raw_fragment.eq_ignore_ascii_case("lindo-verify")
    {
        return None;
    }

    if uri.scheme == "lindo" {
        if uri.host != "go" || uri.port.is_some() {
            return None;
        }
        if is_allowed_https_content_path(uri.raw_path, &uri.decoded_path) {
            return Some(build_normalized_https_url(
                uri.raw_path,
                uri.raw_query,
                uri.raw_fragment,
            ));
        }
        let slug = uri.raw_path.trim_matches('/');
        let feature_candidate = format!("lindo://go/{slug}");
        if let Some(resolved) = resolve_feature_url(&feature_candidate) {
            return Some(resolved);
        }
        if is_safe_feature_slug(slug) {
            return Some(format!("lindo://go/{slug}"));
        }
        return None;
    }

    if uri.scheme != "https" {
        return None;
    }
    if uri.host != "linux.do" && uri.host != "www.linux.do" {
        return None;
    }
    if !matches!(uri.port, None | Some(443)) {
        return None;
    }
    if !is_allowed_https_content_path(uri.raw_path, &uri.decoded_path) {
        return None;
    }

    Some(build_normalized_https_url(
        uri.raw_path,
        uri.raw_query,
        uri.raw_fragment,
    ))
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CoordinatorPairOutput {
    pub channel_id: i32,
    pub message_id: i64,
}
