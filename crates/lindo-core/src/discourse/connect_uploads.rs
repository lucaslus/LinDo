use crate::discourse::error_codec::{decode_html_snippet, is_discourse_unauthenticated};
use crate::discourse::types::{
    ConnectMetricItem, ConnectMetricKind, ConnectProfileBaselineSummary, ConnectTrustLevelReport,
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, TopicTimingsOutcome,
    LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::BTreeMap;

// ============================================================================
// Lightweight Zero-Dependency HTML Scanner for connect.linux.do
// ============================================================================

#[derive(Debug, Clone)]
struct HtmlElementSlice {
    attrs: String,
    classes: Vec<String>,
    inner_html: String,
    text: String,
}

impl HtmlElementSlice {
    fn has_class(&self, cls: &str) -> bool {
        self.classes.iter().any(|c| c.eq_ignore_ascii_case(cls))
    }

    fn attr(&self, name: &str) -> Option<String> {
        extract_attr(&self.attrs, name)
    }

    fn class_string(&self) -> String {
        self.classes.join(" ")
    }
}

fn is_void_html_tag(tag: &str) -> bool {
    matches!(
        tag,
        "area" | "base" | "br" | "col" | "embed" | "hr" | "img" | "input" | "link" | "meta"
            | "param" | "source" | "track" | "wbr"
    )
}

fn extract_attr(attrs: &str, name: &str) -> Option<String> {
    let bytes = attrs.as_bytes();
    let len = bytes.len();
    let mut i = 0usize;
    while i < len {
        while i < len && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        let key_start = i;
        while i < len && !bytes[i].is_ascii_whitespace() && bytes[i] != b'=' && bytes[i] != b'/' {
            i += 1;
        }
        let key = &attrs[key_start..i];
        while i < len && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        let val = if i < len && bytes[i] == b'=' {
            i += 1;
            while i < len && bytes[i].is_ascii_whitespace() {
                i += 1;
            }
            if i < len && (bytes[i] == b'"' || bytes[i] == b'\'') {
                let q = bytes[i];
                i += 1;
                let v_start = i;
                while i < len && bytes[i] != q {
                    i += 1;
                }
                let v = &attrs[v_start..i];
                if i < len {
                    i += 1;
                }
                v
            } else {
                let v_start = i;
                while i < len && !bytes[i].is_ascii_whitespace() {
                    i += 1;
                }
                &attrs[v_start..i]
            }
        } else {
            ""
        };
        if key.eq_ignore_ascii_case(name) {
            return Some(val.to_string());
        }
    }
    None
}

fn find_closing_rawtext_end(html: &str, start: usize, raw_tag: &str) -> usize {
    let bytes = html.as_bytes();
    let len = bytes.len();
    let tag_bytes = raw_tag.as_bytes();
    let mut pos = start;
    while pos < len {
        let Some(rel) = html[pos..].find('<') else {
            return len;
        };
        let lt = pos + rel;
        if lt + 2 + tag_bytes.len() <= len && bytes[lt + 1] == b'/' {
            let candidate = &bytes[lt + 2..lt + 2 + tag_bytes.len()];
            if candidate.eq_ignore_ascii_case(tag_bytes) {
                let after = lt + 2 + tag_bytes.len();
                if let Some(close_rel) = find_tag_close(&html[after..]) {
                    let trailing = html[after..after + close_rel].trim();
                    if trailing.is_empty() {
                        return after + close_rel + 1;
                    }
                }
            }
        }
        pos = lt + 1;
    }
    len
}

fn strip_script_and_style_blocks(html: &str) -> String {
    let mut out = String::with_capacity(html.len());
    let len = html.len();
    let mut i = 0usize;
    while i < len {
        let Some(rel) = html[i..].find('<') else {
            out.push_str(&html[i..]);
            break;
        };
        let open_start = i + rel;
        out.push_str(&html[i..open_start]);
        if html[open_start..].starts_with("<!--") {
            if let Some(end_c) = html[open_start + 4..].find("-->") {
                i = open_start + 4 + end_c + 3;
                continue;
            }
            break;
        }
        let Some(tag_end_rel) = find_tag_close(&html[open_start..]) else {
            out.push_str(&html[open_start..]);
            break;
        };
        let open_end = open_start + tag_end_rel;
        let tag_header = html[open_start + 1..open_end].trim();
        let clean_header = tag_header.trim_end_matches('/').trim();
        let raw_tag = clean_header
            .split(|c: char| c.is_ascii_whitespace())
            .next()
            .unwrap_or("");
        if !tag_header.ends_with('/')
            && (raw_tag.eq_ignore_ascii_case("script") || raw_tag.eq_ignore_ascii_case("style"))
        {
            i = find_closing_rawtext_end(html, open_end + 1, &raw_tag.to_ascii_lowercase());
            continue;
        }
        out.push_str(&html[open_start..=open_end]);
        i = open_end + 1;
    }
    out
}

fn floor_char_boundary(s: &str, max_bytes: usize) -> usize {
    if max_bytes >= s.len() {
        return s.len();
    }
    let mut idx = max_bytes;
    while idx > 0 && !s.is_char_boundary(idx) {
        idx -= 1;
    }
    idx
}

/// Extract balanced HTML elements matching a predicate on `(tag_lower, classes)`.
fn find_elements(
    html: &str,
    mut pred: impl FnMut(&str, &[String]) -> bool,
) -> Vec<HtmlElementSlice> {
    let mut out = Vec::new();
    let bytes = html.as_bytes();
    let len = bytes.len();
    let mut i = 0usize;
    while i < len {
        let Some(rel) = html[i..].find('<') else {
            break;
        };
        let open_start = i + rel;
        if html[open_start..].starts_with("<!--") {
            if let Some(end_c) = html[open_start + 4..].find("-->") {
                i = open_start + 4 + end_c + 3;
                continue;
            }
            break;
        }
        let Some(tag_end_rel) = find_tag_close(&html[open_start..]) else {
            break;
        };
        let open_end = open_start + tag_end_rel;
        let tag_header = html[open_start + 1..open_end].trim();
        if tag_header.is_empty()
            || tag_header.starts_with('/')
            || tag_header.starts_with('!')
            || tag_header.starts_with('?')
        {
            i = open_end + 1;
            continue;
        }
        let self_closing = tag_header.ends_with('/');
        let clean_header = tag_header.trim_end_matches('/').trim();
        let (raw_tag, raw_attrs) = match clean_header.find(|c: char| c.is_ascii_whitespace()) {
            Some(pos) => (&clean_header[..pos], clean_header[pos..].trim()),
            None => (clean_header, ""),
        };
        let tag_lower = raw_tag.to_ascii_lowercase();
        if !self_closing && matches!(tag_lower.as_str(), "script" | "style") {
            i = find_closing_rawtext_end(html, open_end + 1, &tag_lower);
            continue;
        }
        let classes: Vec<String> = extract_attr(raw_attrs, "class")
            .map(|c| c.split_whitespace().map(ToOwned::to_owned).collect())
            .unwrap_or_default();

        if pred(&tag_lower, &classes) {
            let inner_start = open_end + 1;
            let (inner_html, _after_close) = if self_closing || is_void_html_tag(&tag_lower) {
                (String::new(), inner_start)
            } else {
                extract_balanced_inner(html, inner_start, &tag_lower)
            };
            let text = decode_html_snippet(&strip_script_and_style_blocks(&inner_html));
            out.push(HtmlElementSlice {
                attrs: raw_attrs.to_string(),
                classes,
                inner_html,
                text,
            });
        }
        i = open_end + 1;
    }
    out
}

fn find_tag_close(s: &str) -> Option<usize> {
    let mut quote: Option<u8> = None;
    for (idx, b) in s.bytes().enumerate() {
        if let Some(q) = quote {
            if b == q {
                quote = None;
            }
        } else if b == b'"' || b == b'\'' {
            quote = Some(b);
        } else if b == b'>' {
            return Some(idx);
        }
    }
    None
}

fn extract_balanced_inner(html: &str, start: usize, tag_lower: &str) -> (String, usize) {
    let mut depth = 1usize;
    let mut pos = start;
    while pos < html.len() {
        let Some(rel) = html[pos..].find('<') else {
            break;
        };
        let t_start = pos + rel;
        if html[t_start..].starts_with("<!--") {
            if let Some(end_c) = html[t_start + 4..].find("-->") {
                pos = t_start + 4 + end_c + 3;
                continue;
            }
            break;
        }
        let Some(t_end_rel) = find_tag_close(&html[t_start..]) else {
            break;
        };
        let t_end = t_start + t_end_rel;
        let hdr = html[t_start + 1..t_end].trim();
        if let Some(close_name) = hdr.strip_prefix('/') {
            let name = close_name
                .split_whitespace()
                .next()
                .unwrap_or("")
                .to_ascii_lowercase();
            if name == tag_lower {
                depth -= 1;
                if depth == 0 {
                    return (html[start..t_start].to_string(), t_end + 1);
                }
            }
        } else if !hdr.starts_with('!') && !hdr.starts_with('?') && !hdr.ends_with('/') {
            let name = hdr
                .split_whitespace()
                .next()
                .unwrap_or("")
                .to_ascii_lowercase();
            if matches!(name.as_str(), "script" | "style") && name != tag_lower {
                pos = find_closing_rawtext_end(html, t_end + 1, &name);
                continue;
            }
            if name == tag_lower && !is_void_html_tag(&name) {
                depth += 1;
            }
        }
        pos = t_end + 1;
    }
    (html[start..].to_string(), html.len())
}

fn select_by_class(html: &str, cls: &str) -> Vec<HtmlElementSlice> {
    find_elements(html, |_, classes| {
        classes.iter().any(|c| c.eq_ignore_ascii_case(cls))
    })
}

fn select_first_by_class(html: &str, cls: &str) -> Option<HtmlElementSlice> {
    select_by_class(html, cls).into_iter().next()
}

fn extract_first_number(raw: &str) -> Option<i64> {
    let clean = raw.replace([',', '，'], "");
    let mut digits = String::new();
    for ch in clean.chars() {
        if ch.is_ascii_digit() {
            digits.push(ch);
        } else if !digits.is_empty() {
            break;
        }
    }
    digits.parse::<i64>().ok()
}

fn parse_css_var(style: &str, var_name: &str) -> Option<i64> {
    let idx = style.find(var_name)?;
    let rest = &style[idx + var_name.len()..];
    let colon = rest.find(':')?;
    let val_part = rest[colon + 1..].trim_start();
    let mut num_str = String::new();
    for ch in val_part.chars() {
        if ch.is_ascii_digit() || ch == '.' {
            num_str.push(ch);
        } else {
            break;
        }
    }
    num_str.parse::<f64>().ok().map(|v| v.round() as i64)
}

fn extract_promotion_level_from_text(text: &str) -> Option<i32> {
    // Matches "当前信任等级：1", "当前信任级别: 1", "当前 0 级", "1 级用户".
    // For bare "当前", require a trailing "级" so unrelated counters like "当前 0 次违规，1 级用户"
    // do not misclassify Lv.1 as Lv.0.
    for (prefix, require_ji) in [
        ("当前信任等级", false),
        ("当前信任级别", false),
        ("当前", true),
    ] {
        let mut search_from = 0usize;
        while let Some(rel) = text[search_from..].find(prefix) {
            let idx = search_from + rel;
            let after_prefix = &text[idx + prefix.len()..];
            let tail = after_prefix.trim_start_matches([':', '：', ' ', '\t']);
            let mut digit_bytes = 0usize;
            for ch in tail.chars() {
                if ch.is_ascii_digit() {
                    digit_bytes += ch.len_utf8();
                } else {
                    break;
                }
            }
            if digit_bytes > 0 {
                let rest_after_digits = tail[digit_bytes..].trim_start();
                let ji_ok = !require_ji || rest_after_digits.starts_with('级');
                if ji_ok {
                    if let Ok(lvl) = tail[..digit_bytes].parse::<i32>() {
                        if (0..=1).contains(&lvl) {
                            return Some(lvl);
                        }
                    }
                }
            }
            search_from = idx + prefix.len();
        }
    }
    if let Some(idx) = text.find("级用户") {
        let head = text[..idx].trim_end();
        let digits: String = head
            .chars()
            .rev()
            .take_while(|c| c.is_ascii_digit())
            .collect::<String>()
            .chars()
            .rev()
            .collect();
        if let Ok(lvl) = digits.parse::<i32>() {
            if (0..=1).contains(&lvl) {
                return Some(lvl);
            }
        }
    }
    None
}

fn has_empty_state_login_trigger(inner_html: &str) -> bool {
    let lower = inner_html.to_ascii_lowercase();
    lower.contains("/login")
        || lower.contains("/oauth")
        || lower.contains("/oidc")
        || lower.contains("/auth/")
        || lower.contains("/auth?")
        || lower.contains("\"/auth\"")
        || lower.contains("'/auth'")
}

fn metric_progress(current_value: i64, target_value: i64, kind: ConnectMetricKind, is_met: bool) -> f64 {
    match kind {
        ConnectMetricKind::Status => if is_met { 1.0 } else { 0.0 },
        ConnectMetricKind::Stat => 0.0,
        ConnectMetricKind::Quota => {
            if target_value <= 0 {
                if is_met { 1.0 } else { 0.0 }
            } else {
                (current_value.max(0) as f64 / target_value as f64).clamp(0.0, 1.0)
            }
        }
        ConnectMetricKind::Ring | ConnectMetricKind::Bar => {
            if target_value <= 0 {
                if is_met { 1.0 } else { 0.0 }
            } else {
                (current_value.max(0) as f64 / target_value as f64).clamp(0.0, 1.0)
            }
        }
    }
}

/// Extract Lv.0 or Lv.1 promotion level from `connect.linux.do` `.empty-state` HTML.
pub fn promotion_level(html: &str) -> Option<i32> {
    if !html.contains("empty-state") {
        return None;
    }
    let card = select_first_by_class(html, "empty-state")?;
    if has_empty_state_login_trigger(&card.inner_html) {
        return None;
    }
    extract_promotion_level_from_text(&card.text)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum QualificationStatus {
    Qualified,
    Unqualified,
    Unspecified,
}

fn classify_qualification(badge_classes: &str, badge_text: &str, html: &str) -> QualificationStatus {
    let cls_low = badge_classes.to_ascii_lowercase();
    if cls_low.contains("unqualified")
        || cls_low.contains("fail")
        || cls_low.contains("danger")
        || cls_low.contains("warning")
        || badge_text.contains("未达标")
        || badge_text.contains("不符合")
        || badge_text.contains("尚未")
    {
        return QualificationStatus::Unqualified;
    }
    if cls_low.contains("qualified")
        || cls_low.contains("success")
        || cls_low.contains("met")
        || badge_text.contains("已达标")
        || badge_text.contains("符合")
    {
        return QualificationStatus::Qualified;
    }
    if html.contains("不符合信任等级") || html.contains("尚未达到信任级别") {
        return QualificationStatus::Unqualified;
    }
    if html.contains("符合信任等级") {
        return QualificationStatus::Qualified;
    }
    QualificationStatus::Unspecified
}

fn extract_window_phrase(text: &str) -> Option<String> {
    let idx = text.find("过去")?;
    let tail = &text[idx..];
    for unit in ["个月", "月", "天"] {
        if let Some(u_pos) = tail.find(unit) {
            let mid = tail["过去".len()..u_pos].trim();
            if !mid.is_empty() && mid.chars().all(|c| c.is_ascii_digit()) {
                return Some(tail[..u_pos + unit.len()].to_string());
            }
        }
    }
    None
}

fn extract_period_days(subtitle: &str) -> i32 {
    for unit in ["天", "days", "DAYS", "Days"] {
        if let Some(pos) = subtitle.find(unit) {
            let head = subtitle[..pos].trim_end();
            let digits: String = head
                .chars()
                .rev()
                .take_while(|c| c.is_ascii_digit())
                .collect::<String>()
                .chars()
                .rev()
                .collect();
            if let Ok(n) = digits.parse::<i32>() {
                if n > 0 {
                    return n;
                }
            }
        }
    }
    100
}

fn match_metric(metrics: &[ConnectMetricItem], keywords: &[&str], exclude: &[&str]) -> i64 {
    for item in metrics {
        let lower = item.label.to_ascii_lowercase();
        let hit = keywords
            .iter()
            .any(|k| lower.contains(&k.to_ascii_lowercase()));
        let excluded = exclude
            .iter()
            .any(|e| lower.contains(&e.to_ascii_lowercase()));
        if hit && !excluded {
            return item.current_value;
        }
    }
    0
}

/// Full `connect.linux.do` trust-level HTML parser — 1:1 aligned with Android `ConnectStatsParser.parseConnectHtml`.
pub fn parse_connect_html(
    html_content: &str,
    fallback_summary: Option<&ConnectProfileBaselineSummary>,
) -> Option<ConnectTrustLevelReport> {
    let lower_html = html_content.to_ascii_lowercase();
    if !html_content.contains("tl3-ring")
        && !html_content.contains("tl3-bar-item")
        && !html_content.contains("tl3-quota-card")
        && !html_content.contains("tl3-veto-item")
        && !html_content.contains("empty-state")
        && !html_content.contains("card-title")
        && !lower_html.contains("<table")
    {
        return None;
    }

    let title = select_first_by_class(html_content, "card-title")
        .map(|el| el.text)
        .filter(|s| !s.is_empty())
        .or_else(|| {
            find_elements(html_content, |tag, _| matches!(tag, "h1" | "h2" | "h3"))
                .into_iter()
                .map(|el| el.text)
                .find(|t| t.contains("信任等级"))
        })
        .unwrap_or_else(|| "信任等级 3 要求".to_string());

    let subtitle = select_first_by_class(html_content, "card-subtitle")
        .map(|el| el.text)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "过去 100 天内社区活跃度统计 (connect.linux.do)".to_string());

    let badge_el = find_elements(html_content, |tag, classes| {
        tag == "span"
            && classes
                .iter()
                .any(|c| c.to_ascii_lowercase().contains("badge"))
    })
    .into_iter()
    .next();
    let badge_classes = badge_el
        .as_ref()
        .map(HtmlElementSlice::class_string)
        .unwrap_or_default();
    let badge_text = badge_el
        .map(|e| e.text)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| {
            if html_content.contains("符合信任等级") || html_content.contains("已达标") {
                "已达标".to_string()
            } else {
                "实时数据".to_string()
            }
        });
    let qualification_status = classify_qualification(&badge_classes, &badge_text, html_content);
    let period_days = extract_period_days(&subtitle);

    let mut metrics: Vec<ConnectMetricItem> = Vec::new();

    // 1. `.tl3-ring` circular progress metrics
    for ring in select_by_class(html_content, "tl3-ring") {
        let Some(label) = select_first_by_class(&ring.inner_html, "tl3-ring-label")
            .map(|e| e.text)
            .filter(|s| !s.is_empty())
        else {
            continue;
        };
        let Some(circle) = select_first_by_class(&ring.inner_html, "tl3-ring-circle") else {
            continue;
        };
        let style = circle.attr("style").unwrap_or_default();
        let current = select_first_by_class(&ring.inner_html, "tl3-ring-current")
            .and_then(|e| extract_first_number(&e.text))
            .or_else(|| parse_css_var(&style, "--val"));
        let target = select_first_by_class(&ring.inner_html, "tl3-ring-target")
            .and_then(|e| extract_first_number(&e.text))
            .or_else(|| parse_css_var(&style, "--max"));
        if let (Some(cur), Some(tgt)) = (current, target) {
            if tgt > 0 {
                let is_met = circle.has_class("met") || cur >= tgt;
                metrics.push(ConnectMetricItem {
                    label,
                    current_value: cur,
                    target_value: tgt,
                    display_current: cur.to_string(),
                    display_target: tgt.to_string(),
                    is_met,
                    progress: metric_progress(cur, tgt, ConnectMetricKind::Ring, is_met),
                    kind: ConnectMetricKind::Ring,
                    sublabel: None,
                });
            }
        }
    }

    // 2. `.tl3-bar-item` progress bar metrics
    for bar in select_by_class(html_content, "tl3-bar-item") {
        let Some(label) = select_first_by_class(&bar.inner_html, "tl3-bar-label")
            .map(|e| e.text)
            .filter(|s| !s.is_empty())
        else {
            continue;
        };
        let nums_text = select_first_by_class(&bar.inner_html, "tl3-bar-nums")
            .map(|e| e.text)
            .unwrap_or_default();
        let mut parts = nums_text.splitn(2, '/');
        let fill = select_first_by_class(&bar.inner_html, "tl3-bar-fill");
        let style = fill
            .as_ref()
            .and_then(|f| f.attr("style"))
            .unwrap_or_default();
        let current = parts
            .next()
            .and_then(extract_first_number)
            .or_else(|| parse_css_var(&style, "--val"));
        let target = parts
            .next()
            .and_then(extract_first_number)
            .or_else(|| parse_css_var(&style, "--max"));
        if let (Some(cur), Some(tgt)) = (current, target) {
            if tgt > 0 {
                let is_met = fill.as_ref().is_some_and(|f| f.has_class("met")) || cur >= tgt;
                metrics.push(ConnectMetricItem {
                    label,
                    current_value: cur,
                    target_value: tgt,
                    display_current: cur.to_string(),
                    display_target: tgt.to_string(),
                    is_met,
                    progress: metric_progress(cur, tgt, ConnectMetricKind::Bar, is_met),
                    kind: ConnectMetricKind::Bar,
                    sublabel: None,
                });
            }
        }
    }

    // 3. `.tl3-quota-card` upper-bound quota cards (`current <= limit`)
    for quota in select_by_class(html_content, "tl3-quota-card") {
        let label = select_first_by_class(&quota.inner_html, "tl3-quota-label")
            .map(|e| e.text)
            .unwrap_or_default();
        let nums = select_first_by_class(&quota.inner_html, "tl3-quota-nums")
            .map(|e| e.text)
            .unwrap_or_default();
        let Some((lhs, rhs)) = nums.split_once('/') else {
            continue;
        };
        let (Some(cur), Some(limit)) = (extract_first_number(lhs), extract_first_number(rhs)) else {
            continue;
        };
        if !label.is_empty() {
            let is_met = cur <= limit;
            metrics.push(ConnectMetricItem {
                label,
                current_value: cur,
                target_value: limit,
                display_current: cur.to_string(),
                display_target: limit.to_string(),
                is_met,
                progress: metric_progress(cur, limit, ConnectMetricKind::Quota, is_met),
                kind: ConnectMetricKind::Quota,
                sublabel: None,
            });
        }
    }

    // 4. `.tl3-veto-item` 6-month compliance cards (and generic status-card fallback)
    for veto in select_by_class(html_content, "tl3-veto-item") {
        let is_met_class = !veto.has_class("unmet");
        let face = if is_met_class {
            select_first_by_class(&veto.inner_html, "tl3-veto-front")
        } else {
            select_first_by_class(&veto.inner_html, "tl3-veto-back")
        }
        .or_else(|| select_first_by_class(&veto.inner_html, "tl3-veto-front"))
        .unwrap_or_else(|| veto.clone());
        let raw_label = select_first_by_class(&face.inner_html, "tl3-veto-label")
            .map(|e| e.text)
            .unwrap_or_default();
        let normalized_label = if raw_label.contains("禁言") {
            "被禁言".to_string()
        } else if raw_label.contains("封禁") {
            "被封禁".to_string()
        } else {
            raw_label
        };
        if normalized_label.is_empty() || metrics.iter().any(|m| m.label == normalized_label) {
            continue;
        }
        let sub = select_first_by_class(&face.inner_html, "tl3-veto-desc")
            .map(|e| e.text)
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "过去 6 个月".to_string());
        let val_text = select_first_by_class(&face.inner_html, "tl3-veto-value")
            .map(|e| e.text)
            .unwrap_or_default();
        let Some(count) = extract_first_number(&val_text) else {
            continue;
        };
        let is_met = is_met_class && count == 0;
        metrics.push(ConnectMetricItem {
            label: normalized_label,
            current_value: count,
            target_value: 0,
            display_current: if val_text.is_empty() {
                count.to_string()
            } else {
                val_text
            },
            display_target: "0".to_string(),
            is_met,
            progress: metric_progress(count, 0, ConnectMetricKind::Status, is_met),
            kind: ConnectMetricKind::Status,
            sublabel: Some(sub),
        });
    }

    if !metrics.is_empty() {
        for status_label in ["被禁言", "被封禁"] {
            if !html_content.contains(status_label)
                || metrics.iter().any(|m| m.label == status_label)
            {
                continue;
            }
            let other_label = if status_label == "被禁言" {
                "被封禁"
            } else {
                "被禁言"
            };
            let mut candidates: Vec<(i32, usize, HtmlElementSlice)> =
                find_elements(html_content, |tag, _| {
                    !matches!(tag, "html" | "body" | "head" | "script" | "style")
                })
                .into_iter()
                .filter(|el| {
                    el.text.contains(status_label)
                        && !el.text.contains(other_label)
                        && el.text.chars().count() <= 120
                })
                .map(|el| {
                    let mut score = 0;
                    let win = extract_window_phrase(&el.text);
                    if win.is_some() {
                        score += 3;
                    }
                    let stripped = match win.as_deref() {
                        Some(w) => el.text.replace(w, " "),
                        None => el.text.clone(),
                    };
                    if extract_first_number(&stripped).is_some() {
                        score += 2;
                    }
                    let cls = el.class_string().to_ascii_lowercase();
                    if cls.contains("tl3") || cls.contains("status") {
                        score += 2;
                    }
                    let len = el.text.len();
                    (score, len, el)
                })
                .collect();
            candidates.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
            if let Some((_, _, best)) = candidates.into_iter().next() {
                let win = extract_window_phrase(&best.text);
                let sublabel = win.clone().unwrap_or_else(|| "过去 6 个月".to_string());
                let stripped = match win.as_deref() {
                    Some(w) => best.text.replace(w, " "),
                    None => best.text.clone(),
                };
                if let Some(count) = extract_first_number(&stripped) {
                    let cls = best.class_string().to_ascii_lowercase();
                    let is_unmet = count > 0
                        || cls.contains("unmet")
                        || cls.contains("fail")
                        || cls.contains("danger")
                        || cls.contains("red");
                    let is_met = !is_unmet;
                    metrics.push(ConnectMetricItem {
                        label: status_label.to_string(),
                        current_value: count,
                        target_value: 0,
                        display_current: count.to_string(),
                        display_target: "0".to_string(),
                        is_met,
                        progress: metric_progress(count, 0, ConnectMetricKind::Status, is_met),
                        kind: ConnectMetricKind::Status,
                        sublabel: Some(sublabel),
                    });
                }
            }
        }
    }

    // 5. Legacy `<table><tr><td>指标</td><td>当前</td><td>要求</td></tr></table>` fallback
    if metrics.is_empty() && lower_html.contains("<tr") {
        for tr in find_elements(html_content, |tag, _| tag == "tr") {
            let tds = find_elements(&tr.inner_html, |tag, _| tag == "td");
            if tds.len() < 3 {
                continue;
            }
            let raw_label = tds[0].text.clone();
            let raw_current = tds[1].text.clone();
            let raw_target = tds[2].text.clone();
            let (Some(cur_val), Some(target_val)) = (
                extract_first_number(&raw_current),
                extract_first_number(&raw_target),
            ) else {
                continue;
            };
            if raw_label.is_empty() || raw_label.contains("项目") {
                continue;
            }
            let is_compliance = raw_label.contains("禁言") || raw_label.contains("封禁");
            let is_quota = raw_label.contains("举报");
            let td1_low = tds[1].attrs.to_ascii_lowercase();
            let td1_inner_low = tds[1].inner_html.to_ascii_lowercase();
            let tr_low = tr.attrs.to_ascii_lowercase();
            let is_green = td1_low.contains("green") || td1_inner_low.contains("green");
            let is_unmet = td1_low.contains("red")
                || td1_inner_low.contains("red")
                || tr_low.contains("unmet");
            if is_compliance {
                let is_met = if is_green {
                    true
                } else if is_unmet {
                    false
                } else {
                    cur_val == 0
                };
                let norm = if raw_label.contains("禁言") {
                    "被禁言".to_string()
                } else if raw_label.contains("封禁") {
                    "被封禁".to_string()
                } else {
                    raw_label.clone()
                };
                let sub = extract_window_phrase(&raw_label)
                    .unwrap_or_else(|| "过去 6 个月".to_string());
                metrics.push(ConnectMetricItem {
                    label: norm,
                    current_value: cur_val,
                    target_value: target_val,
                    display_current: if raw_current.is_empty() {
                        cur_val.to_string()
                    } else {
                        raw_current
                    },
                    display_target: if raw_target.is_empty() {
                        target_val.to_string()
                    } else {
                        raw_target
                    },
                    is_met,
                    progress: metric_progress(cur_val, target_val, ConnectMetricKind::Status, is_met),
                    kind: ConnectMetricKind::Status,
                    sublabel: Some(sub),
                });
            } else if target_val > 0 {
                let is_met = if is_green {
                    true
                } else if is_unmet {
                    false
                } else if is_quota {
                    cur_val <= target_val
                } else {
                    cur_val >= target_val
                };
                let kind = if is_quota {
                    ConnectMetricKind::Quota
                } else {
                    ConnectMetricKind::Bar
                };
                metrics.push(ConnectMetricItem {
                    label: raw_label,
                    current_value: cur_val,
                    target_value: target_val,
                    display_current: if raw_current.is_empty() {
                        cur_val.to_string()
                    } else {
                        raw_current
                    },
                    display_target: if raw_target.is_empty() {
                        target_val.to_string()
                    } else {
                        raw_target
                    },
                    is_met,
                    progress: metric_progress(cur_val, target_val, kind, is_met),
                    kind,
                    sublabel: None,
                });
            }
        }
    }

    // 6. Logged-in Lv.0 / Lv.1 `.empty-state` promotion progress report
    if metrics.is_empty() {
        if let Some(empty_card) = select_first_by_class(html_content, "empty-state") {
            if !has_empty_state_login_trigger(&empty_card.inner_html) {
                if let Some(report) =
                    build_empty_state_promotion_report(&empty_card, &title, fallback_summary)
                {
                    return Some(report);
                }
            }
        }
    }

    if metrics.is_empty() {
        return None;
    }

    let plain_page_text = decode_html_snippet(&strip_script_and_style_blocks(html_content));
    let footer_summary = extract_footer_summary(&plain_page_text);
    let is_qualified = match qualification_status {
        QualificationStatus::Qualified => true,
        QualificationStatus::Unqualified => false,
        QualificationStatus::Unspecified => metrics.iter().all(|m| m.is_met),
    };

    Some(ConnectTrustLevelReport {
        title,
        subtitle,
        status_badge_text: badge_text,
        is_qualified,
        time_period_days: period_days,
        days_visited: match_metric(&metrics, &["访问天数", "days visited"], &[]),
        topics_entered: match_metric(
            &metrics,
            &["浏览话题", "浏览的话题", "浏览主题", "topics viewed"],
            &[],
        ),
        posts_read: match_metric(
            &metrics,
            &["浏览帖子", "浏览的帖子", "已读帖子", "posts read"],
            &[],
        ),
        topics_replied_to: match_metric(
            &metrics,
            &["回复话题", "回复的话题", "回复主题", "topics replied"],
            &[],
        ),
        likes_given: match_metric(&metrics, &["点赞", "送赞", "likes given"], &["获", "received"]),
        likes_received: match_metric(
            &metrics,
            &["获赞", "likes received"],
            &["天数", "用户", "人数", "单日", "days", "users"],
        ),
        likes_received_days: match_metric(&metrics, &["获赞天数", "单日最高", "liked days"], &[]),
        likes_received_users: match_metric(
            &metrics,
            &["获赞用户", "不同用户", "获赞人数", "liked users"],
            &[],
        ),
        metrics,
        is_live_connect_data: true,
        footer_summary,
    })
}

fn extract_footer_summary(plain: &str) -> Option<String> {
    for marker in ["符合信任", "不符合信任", "达到信任", "未达到信任"] {
        if let Some(pos) = plain.find(marker) {
            // Walk back up to 36 bytes on char boundaries for "您已"/"您尚未"/"恭喜..."
            let mut start = pos;
            for prefix in ["您尚未", "您已", "恭喜", "已", "未"] {
                if let Some(p_idx) = plain[..pos].rfind(prefix) {
                    if pos - p_idx <= 45 {
                        start = p_idx;
                        break;
                    }
                }
            }
            let tail = &plain[start..];
            let end_rel = tail
                .find(['。', '!', '！', '\n'])
                .map(|i| i + tail[i..].chars().next().map_or(0, char::len_utf8))
                .unwrap_or_else(|| floor_char_boundary(tail, 180));
            let slice = tail[..end_rel].trim();
            if slice.chars().count() >= 6 {
                return Some(slice.to_string());
            }
        }
    }
    None
}

fn build_empty_state_promotion_report(
    empty_card: &HtmlElementSlice,
    fallback_title: &str,
    summary: Option<&ConnectProfileBaselineSummary>,
) -> Option<ConnectTrustLevelReport> {
    let summary = summary?;
    let parsed_level = extract_promotion_level_from_text(&empty_card.text)?;
    let card_title = select_first_by_class(&empty_card.inner_html, "card-title")
        .map(|e| e.text)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| fallback_title.to_string());
    let paragraphs: Vec<String> = find_elements(&empty_card.inner_html, |tag, _| tag == "p")
        .into_iter()
        .map(|e| e.text)
        .filter(|s| !s.is_empty())
        .collect();
    let read_minutes = summary.time_read_seconds / 60;
    let req_bar = |label: &str, cur: i64, target: i64, suffix: &str| {
        let is_met = cur >= target;
        ConnectMetricItem {
            label: label.to_string(),
            current_value: cur,
            target_value: target,
            display_current: format!("{cur}{suffix}"),
            display_target: format!("{target}{suffix}"),
            is_met,
            progress: metric_progress(cur, target, ConnectMetricKind::Bar, is_met),
            kind: ConnectMetricKind::Bar,
            sublabel: None,
        }
    };
    let req_metrics = match parsed_level {
        0 => vec![
            req_bar("浏览话题", summary.topics_entered, 5, ""),
            req_bar("已读帖子", summary.posts_read_count, 30, ""),
            req_bar("阅读时间", read_minutes, 10, " 分钟"),
        ],
        1 => vec![
            req_bar("访问天数", summary.days_visited, 15, " 天"),
            req_bar("送出赞", summary.likes_given, 1, ""),
            req_bar("获赞", summary.likes_received, 1, ""),
            req_bar("发表回复", summary.post_count, 3, ""),
            req_bar("浏览话题", summary.topics_entered, 20, ""),
            req_bar("已读帖子", summary.posts_read_count, 100, ""),
            req_bar("阅读时间", read_minutes, 60, " 分钟"),
        ],
        _ => return None,
    };
    let all_met = req_metrics.iter().all(|m| m.is_met);
    let sub = paragraphs
        .first()
        .cloned()
        .unwrap_or_else(|| format!("当前 {parsed_level} 级，达到 2 级后解锁 100 天保级详情面板"));
    let footer = if paragraphs.len() > 1 {
        let joined = paragraphs[1..].join(" ");
        if joined.is_empty() {
            None
        } else {
            Some(joined)
        }
    } else {
        None
    };

    Some(ConnectTrustLevelReport {
        title: card_title,
        subtitle: sub,
        status_badge_text: format!("Lv.{parsed_level} → Lv.{} 晋升进度", parsed_level + 1),
        is_qualified: all_met,
        time_period_days: 100,
        days_visited: summary.days_visited,
        topics_entered: summary.topics_entered,
        posts_read: summary.posts_read_count,
        topics_replied_to: summary.post_count,
        likes_given: summary.likes_given,
        likes_received: summary.likes_received,
        likes_received_days: 0,
        likes_received_users: 0,
        metrics: req_metrics,
        is_live_connect_data: true,
        footer_summary: footer,
    })
}

/// Build cumulative profile Connect report when `connect.linux.do` HTML is unavailable.
pub fn build_real_profile_connect_report(
    username: &str,
    trust_level: i32,
    s: &ConnectProfileBaselineSummary,
) -> ConnectTrustLevelReport {
    let metric = |label: &str, value: i64, suffix: &str| ConnectMetricItem {
        label: label.to_string(),
        current_value: value,
        target_value: 0,
        display_current: format!("{value}{suffix}"),
        display_target: "未提供".to_string(),
        is_met: false,
        progress: 0.0,
        kind: ConnectMetricKind::Stat,
        sublabel: None,
    };
    ConnectTrustLevelReport {
        title: format!("Lv.{trust_level} 账户累计统计 (@{username})"),
        subtitle: "Connect 周期数据暂未取得；以下为账户累计统计".to_string(),
        status_badge_text: "累计统计，非 Connect 周期数据".to_string(),
        is_qualified: false,
        time_period_days: 0,
        days_visited: s.days_visited,
        topics_entered: s.topics_entered,
        posts_read: s.posts_read_count,
        topics_replied_to: s.post_count,
        likes_given: s.likes_given,
        likes_received: s.likes_received,
        likes_received_days: 0,
        likes_received_users: 0,
        metrics: vec![
            metric("累计访问天数", s.days_visited, " 天"),
            metric("累计浏览话题", s.topics_entered, ""),
            metric("累计已读帖子", s.posts_read_count, ""),
            metric("发布话题", s.topic_count, ""),
            metric("发布回复", s.post_count, ""),
            metric("送出点赞", s.likes_given, ""),
            metric("获得点赞", s.likes_received, ""),
            metric("累计阅读时长", s.time_read_seconds / 60, " 分钟"),
        ],
        is_live_connect_data: false,
        footer_summary: None,
    }
}

pub fn build_connect_session_baseline(
    session_topics_entered: i64,
    session_posts_read: i64,
) -> ConnectTrustLevelReport {
    ConnectTrustLevelReport {
        title: "Connect".to_string(),
        subtitle: "尚未取得 Connect 数据".to_string(),
        status_badge_text: "尚未同步".to_string(),
        is_qualified: false,
        time_period_days: 0,
        days_visited: 0,
        topics_entered: session_topics_entered.max(0),
        posts_read: session_posts_read.max(0),
        topics_replied_to: 0,
        likes_given: 0,
        likes_received: 0,
        likes_received_days: 0,
        likes_received_users: 0,
        metrics: Vec::new(),
        is_live_connect_data: false,
        footer_summary: None,
    }
}

// ============================================================================
// Upload Short-URL Normalization & Lookup + Topic Timings + QR API Key Codecs
// ============================================================================

fn is_valid_short_upload_token(token: &str) -> bool {
    !token.is_empty()
        && token
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b'-'))
}

/// Normalize `upload://abc.png` or `https://linux.do/uploads/short-url/abc.png` into canonical `upload://abc.png`
/// (1:1 aligned with Android `LinDoNetworkStack.normalizeShortUploadKey`).
pub fn normalize_short_upload_key(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.len() >= "upload://".len()
        && trimmed[.."upload://".len()].eq_ignore_ascii_case("upload://")
    {
        let rest = &trimmed["upload://".len()..];
        let token = rest
            .trim_start_matches('/')
            .split(['?', '#'])
            .next()
            .unwrap_or("");
        return is_valid_short_upload_token(token).then(|| format!("upload://{token}"));
    }
    let lower = trimmed.to_ascii_lowercase();
    let rest_after_host = if lower.starts_with("https://linux.do/uploads/short-url/") {
        &trimmed["https://linux.do/uploads/short-url/".len()..]
    } else if lower.starts_with("http://linux.do/uploads/short-url/") {
        &trimmed["http://linux.do/uploads/short-url/".len()..]
    } else if lower.starts_with("https://www.linux.do/uploads/short-url/") {
        &trimmed["https://www.linux.do/uploads/short-url/".len()..]
    } else if lower.starts_with("http://www.linux.do/uploads/short-url/") {
        &trimmed["http://www.linux.do/uploads/short-url/".len()..]
    } else {
        return None;
    };
    let token = rest_after_host.split(['?', '#']).next().unwrap_or("");
    is_valid_short_upload_token(token).then(|| format!("upload://{token}"))
}

pub fn step_connect_uploads(
    op: &str,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "parse_connect_html" => {
            let html = params.get("html").and_then(Value::as_str).unwrap_or_default();
            let fallback: Option<ConnectProfileBaselineSummary> = params
                .get("fallbackSummary")
                .and_then(|v| serde_json::from_value(v.clone()).ok());
            let report = parse_connect_html(html, fallback.as_ref());
            DiscourseStepOutput::Done {
                data: json!({
                    "report": report,
                    "promotionLevel": promotion_level(html),
                }),
            }
        }
        "build_connect_profile_report" => {
            let username = params
                .get("username")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let trust_level = params
                .get("trustLevel")
                .and_then(Value::as_i64)
                .unwrap_or(0) as i32;
            let summary: ConnectProfileBaselineSummary = params
                .get("summary")
                .and_then(|v| serde_json::from_value(v.clone()).ok())
                .unwrap_or_default();
            let report = build_real_profile_connect_report(username, trust_level, &summary);
            DiscourseStepOutput::Done {
                data: serde_json::to_value(report).unwrap_or(Value::Null),
            }
        }
        "build_connect_session_baseline" => {
            let topics_entered = params
                .get("sessionTopicsEntered")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let posts_read = params
                .get("sessionPostsRead")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            DiscourseStepOutput::Done {
                data: serde_json::to_value(build_connect_session_baseline(
                    topics_entered,
                    posts_read,
                ))
                .unwrap_or(Value::Null),
            }
        }
        "normalize_short_upload_key" => {
            let raw = params.get("url").and_then(Value::as_str).unwrap_or_default();
            DiscourseStepOutput::Done {
                data: json!({ "key": normalize_short_upload_key(raw) }),
            }
        }
        "fetch_upload_short_urls" => {
            let single_attempt = params
                .get("singleAttempt")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            if let Some(resp) = http {
                if resp.is_challenge || resp.is_unauthenticated || !(200..300).contains(&resp.status) {
                    return DiscourseStepOutput::Done {
                        data: json!({ "resolved": {} }),
                    };
                }
                let mut resolved = serde_json::Map::new();
                if let Ok(parsed) = serde_json::from_str::<Value>(resp.body.trim()) {
                    let list_slice: &[Value] = if let Some(arr) = parsed.as_array() {
                        arr.as_slice()
                    } else if let Some(arr) = parsed.get("uploads").and_then(Value::as_array) {
                        arr.as_slice()
                    } else {
                        &[]
                    };
                    for item in list_slice {
                        let s_url = item
                            .get("short_url")
                            .and_then(Value::as_str)
                            .map(str::trim)
                            .unwrap_or_default();
                        let raw_target = item
                            .get("url")
                            .and_then(Value::as_str)
                            .map(str::trim)
                            .unwrap_or_default();
                        if s_url.len() > 9
                            && s_url[..9].eq_ignore_ascii_case("upload://")
                            && !raw_target.is_empty()
                            && !raw_target.to_ascii_lowercase().contains("/uploads/short-url/")
                        {
                            let full_url = if raw_target.starts_with("https://")
                                || raw_target.starts_with("http://")
                            {
                                raw_target.to_string()
                            } else if raw_target.starts_with("//") {
                                format!("https:{raw_target}")
                            } else if raw_target.starts_with('/') {
                                format!("{LINUX_DO_ORIGIN}{raw_target}")
                            } else {
                                format!("{LINUX_DO_ORIGIN}/{raw_target}")
                            };
                            resolved.insert(s_url.to_string(), json!(full_url));
                        }
                    }
                }
                return DiscourseStepOutput::Done {
                    data: json!({ "resolved": Value::Object(resolved) }),
                };
            }
            let mut form = BTreeMap::new();
            let mut seen = std::collections::HashSet::new();
            let mut idx = 0usize;
            if let Some(arr) = params.get("shortUrls").and_then(Value::as_array) {
                for item in arr {
                    if idx >= 50 {
                        break;
                    }
                    if let Some(raw) = item.as_str() {
                        if let Some(key) = normalize_short_upload_key(raw) {
                            if seen.insert(key.clone()) {
                                form.insert(format!("short_urls[{idx}]"), key);
                                idx += 1;
                            }
                        }
                    }
                }
            }
            if idx == 0 {
                return DiscourseStepOutput::Done {
                    data: json!({ "resolved": {} }),
                };
            }
            let mut req = HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/uploads/lookup-urls"),
                form,
                "fetch_upload_short_urls",
            )
            .with_background(true);
            req.is_write = false;
            if single_attempt {
                req = req.with_header("X-LinDo-Single-Attempt", "1");
            }
            DiscourseStepOutput::Http {
                request: req,
                next_state: json!({ "stage": "done" }),
            }
        }
        "send_topic_timings" => {
            let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
            let topic_time = params
                .get("topicTimeMs")
                .and_then(Value::as_i64)
                .unwrap_or(0)
                .max(100);
            if topic_id <= 0 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::invalid_params("无效的话题 ID"),
                };
            }
            if let Some(resp) = http {
                let unauth = resp.is_unauthenticated
                    || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
                let trimmed = resp.body.trim();
                let is_html = trimmed.starts_with('<');
                let biz_err =
                    DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "")
                        .is_some();
                let locally_deferred = resp.local_cooldown
                    || (resp.status == 0
                        && (resp.body.contains("silent_blocked_during_verify")
                            || resp.body.contains("app_paused")));
                let ok = (200..300).contains(&resp.status)
                    && !resp.is_challenge
                    && !unauth
                    && resp.target_dispatched != Some(false)
                    && !is_html
                    && !biz_err;
                let transient_error = !ok
                    && !resp.is_challenge
                    && resp.status != 429
                    && !unauth
                    && !locally_deferred
                    && (resp.status == 0
                        || resp.status == 408
                        || (500..=599).contains(&resp.status)
                        || ((200..300).contains(&resp.status)
                            && resp.target_dispatched == Some(false)));
                let outcome = TopicTimingsOutcome {
                    ok,
                    status: resp.status,
                    is_challenge: resp.is_challenge,
                    is_rate_limited: resp.status == 429,
                    is_unauthenticated: unauth,
                    local_cooldown: resp.local_cooldown,
                    locally_deferred,
                    transient_error,
                    retry_after_ms: resp.rate_limited_ms,
                };
                return DiscourseStepOutput::Done {
                    data: serde_json::to_value(outcome).unwrap_or(Value::Null),
                };
            }
            let mut form = BTreeMap::new();
            let mut valid_count = 0usize;
            if let Some(map) = params.get("timings").and_then(Value::as_object) {
                for (post_num, ms_val) in map {
                    if let Some(ms) = ms_val.as_i64().filter(|&v| v > 0) {
                        form.insert(format!("timings[{post_num}]"), ms.clamp(100, 360_000).to_string());
                        valid_count += 1;
                    }
                }
            }
            if valid_count == 0 {
                let outcome = TopicTimingsOutcome {
                    ok: true,
                    status: 200,
                    is_challenge: false,
                    is_rate_limited: false,
                    is_unauthenticated: false,
                    local_cooldown: false,
                    locally_deferred: false,
                    transient_error: false,
                    retry_after_ms: None,
                };
                return DiscourseStepOutput::Done {
                    data: serde_json::to_value(outcome).unwrap_or(Value::Null),
                };
            }
            form.insert("topic_id".to_string(), topic_id.to_string());
            form.insert("topic_time".to_string(), topic_time.to_string());
            let is_present = params
                .get("isPresent")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let include_present = params
                .get("includePresentHeader")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let mut req = HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/topics/timings"),
                form,
                "send_topic_timings",
            )
            .with_background(true)
            .with_header("Discourse-Logged-In", "true")
            .with_header("X-SILENCE-LOGGER", "true")
            .with_referer(format!("{LINUX_DO_ORIGIN}/t/{topic_id}"));
            if include_present {
                req = req.with_header("Discourse-Present", if is_present { "true" } else { "false" });
            }
            DiscourseStepOutput::Http {
                request: req,
                next_state: json!({ "topicId": topic_id }),
            }
        }
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown connect_uploads op: {op}")),
        },
    }
}
