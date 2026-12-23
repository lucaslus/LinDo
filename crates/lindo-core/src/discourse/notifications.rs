use crate::discourse::types::{DiscourseError, DiscourseStepOutput, LINUX_DO_ORIGIN};
use serde_json::{json, Value};

fn is_dotted_i18n_key(s: &str) -> bool {
    if !s.contains('.') {
        return false;
    }
    let parts: Vec<&str> = s.split('.').collect();
    parts.len() >= 2
        && parts.iter().all(|p| {
            !p.is_empty()
                && p.bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'_')
        })
}

/// Translate Discourse dotted i18n notification custom messages (1:1 aligned with Android).
pub fn translate_notification_custom_message(raw: Option<&str>) -> String {
    let trimmed = raw.map(str::trim).unwrap_or_default();
    if trimmed.is_empty() {
        return String::new();
    }
    if !is_dotted_i18n_key(trimmed) {
        return trimmed.to_string();
    }
    let lower = trimmed.to_ascii_lowercase();
    if lower.contains("solved") || lower.contains("accepted_notification") {
        "采纳了你的回答为解决方案".to_string()
    } else if lower.contains("assign") {
        "指派了话题给你".to_string()
    } else if lower.contains("follow") {
        "关注了你".to_string()
    } else if lower.contains("bookmark") {
        "书签定时提醒".to_string()
    } else {
        String::new()
    }
}

/// Format group notification summaries (1:1 aligned with Android).
pub fn format_notification_group_summary(n_type: i32, group_name: &str, count: i32) -> String {
    let g = group_name.trim();
    if g.is_empty() {
        return String::new();
    }
    match n_type {
        15 => format!("提及了群组 @{g}"),
        16 => {
            if count > 0 {
                format!("群组「{g}」有 {count} 条消息")
            } else {
                format!("群组「{g}」新消息")
            }
        }
        22 => format!("已通过加入群组「{g}」的申请"),
        23 => {
            if count > 1 {
                format!("收到 {count} 条加入群组「{g}」的申请")
            } else {
                format!("收到加入群组「{g}」的申请")
            }
        }
        _ => {
            if count > 0 {
                format!("群组「{g}」有 {count} 条消息")
            } else {
                format!("群组：{g}")
            }
        }
    }
}

/// Normalize `load_more_notifications` URL strictly to `https://linux.do/notifications.json?<query>`.
pub fn normalize_notifications_load_more_url(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    if trimmed.is_empty() {
        return None;
    }
    let without_fragment = trimmed.split('#').next().unwrap_or("").trim();
    let lower = without_fragment.to_ascii_lowercase();
    let rel_path = if lower.starts_with("https://linux.do/") {
        &without_fragment["https://linux.do".len()..]
    } else if without_fragment.starts_with('/') && !without_fragment.starts_with("//") {
        without_fragment
    } else {
        return None;
    };
    let (path, query) = rel_path.split_once('?')?;
    let query = query.trim();
    if query.is_empty() {
        return None;
    }
    if path != "/notifications" && path != "/notifications.json" {
        return None;
    }
    Some(format!("{LINUX_DO_ORIGIN}/notifications.json?{query}"))
}

pub fn step_notifications(op: &str, params: &Value) -> DiscourseStepOutput {
    match op {
        "translate_notification_message" => {
            let raw = params.get("raw").and_then(Value::as_str);
            DiscourseStepOutput::Done {
                data: json!({ "text": translate_notification_custom_message(raw) }),
            }
        }
        "format_notification_group_summary" => {
            let n_type = params
                .get("notificationType")
                .and_then(Value::as_i64)
                .unwrap_or(0) as i32;
            let group_name = params
                .get("groupName")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let count = params.get("count").and_then(Value::as_i64).unwrap_or(0) as i32;
            DiscourseStepOutput::Done {
                data: json!({ "text": format_notification_group_summary(n_type, group_name, count) }),
            }
        }
        "normalize_notifications_load_more" => {
            let raw = params.get("url").and_then(Value::as_str);
            DiscourseStepOutput::Done {
                data: json!({ "url": normalize_notifications_load_more_url(raw) }),
            }
        }
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown notifications op: {op}")),
        },
    }
}
