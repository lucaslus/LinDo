use crate::discourse::types::{DiscourseError, DiscourseStepOutput};
use serde_json::{json, Value};

fn contains_cjk(s: &str) -> bool {
    s.chars().any(|c| {
        matches!(
            c as u32,
            0x4E00..=0x9FFF | 0x3400..=0x4DBF | 0x3040..=0x30FF | 0xAC00..=0xD7AF
        )
    })
}

/// Exact port of Android `LinDoNetworkStack.extractInlineUserSearchTerm`.
pub fn extract_inline_user_term(raw_query: &str) -> Option<String> {
    let trimmed = raw_query.trim();
    if trimmed.is_empty() {
        return None;
    }
    let tokens: Vec<&str> = trimmed.split_whitespace().collect();
    if tokens.is_empty() {
        return None;
    }
    let has_operators = tokens.iter().any(|tok| {
        let low = tok.to_ascii_lowercase();
        tok.starts_with('#')
            || low.starts_with("tags:")
            || low.starts_with("in:")
            || low.starts_with("status:")
            || low.starts_with("after:")
            || low.starts_with("before:")
            || low.starts_with("order:")
            || low.starts_with("category:")
    });
    if has_operators {
        return None;
    }
    let first = tokens[0];
    if tokens.len() == 1 {
        if let Some(rest) = first.strip_prefix('@').or_else(|| first.strip_prefix('＠')) {
            let handle = rest.trim();
            return (!handle.is_empty()).then(|| handle.to_string());
        }
        if first.contains(':') || first.contains('#') {
            return None;
        }
        if contains_cjk(first) {
            return Some(first.to_string());
        }
        return (first.chars().count() >= 2).then(|| first.to_string());
    }
    if let Some(rest) = first.strip_prefix('@').or_else(|| first.strip_prefix('＠')) {
        let handle = rest.trim();
        return (!handle.is_empty()).then(|| handle.to_string());
    }
    None
}

pub fn step_search_tags(op: &str, params: &Value) -> DiscourseStepOutput {
    match op {
        "extract_inline_user_term" => {
            let q = params.get("query").and_then(Value::as_str).unwrap_or_default();
            DiscourseStepOutput::Done {
                data: json!({ "term": extract_inline_user_term(q) }),
            }
        }
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown search_tags op: {op}")),
        },
    }
}
