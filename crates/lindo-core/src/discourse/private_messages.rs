use crate::discourse::error_codec::is_discourse_unauthenticated;
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashSet};

/// Normalize comma/semicolon/whitespace-separated PM recipients identically across all 4 platforms.
pub fn normalize_pm_recipients(raw: &str) -> String {
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for part in raw.split(|c: char| matches!(c, ',' | '，' | ';' | '；') || c.is_whitespace()) {
        let clean = part.trim().trim_start_matches(['@', '＠']).trim();
        if clean.is_empty() {
            continue;
        }
        if seen.insert(clean.to_string()) {
            out.push(clean.to_string());
        }
    }
    out.join(",")
}

pub fn step_private_messages(
    op: &str,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "normalize_pm_recipients" => {
            let raw = params.get("recipients").and_then(Value::as_str).unwrap_or_default();
            DiscourseStepOutput::Done {
                data: json!({ "recipients": normalize_pm_recipients(raw) }),
            }
        }
        "send_private_message" => step_send_private_message(params, http),
        "archive_private_message" => step_archive_private_message(params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown pm op: {op}")),
        },
    }
}

fn step_send_private_message(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let Some(resp) = http else {
        let recipients = normalize_pm_recipients(
            params
                .get("targetUsernames")
                .or_else(|| params.get("recipients"))
                .and_then(Value::as_str)
                .unwrap_or_default(),
        );
        if recipients.is_empty() {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("请填写至少一位收件人"),
            };
        }
        let title = params
            .get("title")
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or_default();
        let raw = params.get("raw").and_then(Value::as_str).unwrap_or_default();
        if title.is_empty() || raw.trim().is_empty() {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("私信标题与内容不能为空"),
            };
        }
        let mut form = BTreeMap::new();
        form.insert("title".to_string(), title.to_string());
        form.insert("raw".to_string(), raw.to_string());
        form.insert("archetype".to_string(), "private_message".to_string());
        form.insert("target_recipients".to_string(), recipients);
        if let Some(dk) = params
            .get("draftKey")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            form.insert("draft_key".to_string(), dk.to_string());
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/posts.json"),
                form,
                "send_private_message",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };

    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                "发送私信失败，请检查内容后重试",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(
        resp.status,
        &resp.body,
        unauth,
        "发送私信失败，请检查内容后重试",
    ) {
        return DiscourseStepOutput::Error { error: err };
    }
    let Ok(obj) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(resp.status, &resp.body, false, false, "私信发送响应无效"),
        };
    };
    let enqueued = obj.get("action").and_then(Value::as_str) == Some("enqueued")
        || obj.get("pending_post").is_some_and(|v| !v.is_null());
    if enqueued {
        return DiscourseStepOutput::Done {
            data: json!({ "enqueued": true, "topicId": Value::Null }),
        };
    }
    let topic_id = obj
        .get("topic_id")
        .and_then(Value::as_i64)
        .or_else(|| obj.get("post").and_then(|p| p.get("topic_id")).and_then(Value::as_i64))
        .filter(|&v| v > 0);
    if let Some(tid) = topic_id {
        DiscourseStepOutput::Done {
            data: json!({ "enqueued": false, "topicId": tid }),
        }
    } else {
        DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(resp.status, &resp.body, false, false, "私信已发送但未返回会话编号"),
        }
    }
}

fn step_archive_private_message(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let archived = params.get("archived").and_then(Value::as_bool).unwrap_or(true);
    if topic_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的私信编号"),
        };
    }
    let Some(resp) = http else {
        let route = if archived {
            "archive-message"
        } else {
            "move-to-inbox"
        };
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/t/{topic_id}/{route}.json"),
                BTreeMap::new(),
                "archive_private_message",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                if archived { "归档私信失败" } else { "移回收件箱失败" },
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(
        resp.status,
        &resp.body,
        unauth,
        if archived { "归档私信失败" } else { "移回收件箱失败" },
    ) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "archived": archived }),
    }
}
