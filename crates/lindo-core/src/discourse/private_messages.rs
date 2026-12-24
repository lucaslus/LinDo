use crate::discourse::error_codec::{encode_url_component, is_discourse_unauthenticated};
use crate::discourse::feed::{has_next_topic_list_page, parse_topic_list_root};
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
    scope: Option<&str>,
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
        "fetch_private_messages" => step_fetch_private_messages(scope, params, http),
        "send_private_message" => step_send_private_message(params, http),
        "archive_private_message" => step_archive_private_message(params, http),
        "invite_pm_user" => step_pm_member_change(params, http, false),
        "remove_pm_user" => step_pm_member_change(params, http, true),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown pm op: {op}")),
        },
    }
}

fn step_fetch_private_messages(
    scope: Option<&str>,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let username = params
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if username.is_empty() || username == "linuxdo_user" {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(401, "", false, true, "请先登录后查看站内私信"),
        };
    }
    let mailbox = params
        .get("box")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("inbox");
    let segment = match mailbox {
        "sent" => "private-messages-sent",
        "new" => "private-messages-new",
        "unread" => "private-messages-unread",
        "archive" | "archived" => "private-messages-archive",
        _ => "private-messages",
    };
    let page = params
        .get("page")
        .and_then(Value::as_i64)
        .unwrap_or(0)
        .max(0);
    let omit_page_zero = params
        .get("omitPageZero")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);

    let Some(resp) = http else {
        let mut url = format!(
            "{LINUX_DO_ORIGIN}/topics/{segment}/{}.json",
            encode_url_component(username)
        );
        if page > 0 || !omit_page_zero {
            url.push_str(&format!("?page={page}"));
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_private_messages").with_background(background),
            next_state: json!({ "stage": "done" }),
        };
    };

    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                "加载站内私信失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "私信列表响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(topic_list) = root.get("topic_list").and_then(Value::as_object) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "私信列表响应缺少 topic_list",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    if topic_list.get("topics").and_then(Value::as_array).is_none() {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "私信列表响应缺少 topics",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    let topics = parse_topic_list_root(scope, &root, true);
    let has_more = has_next_topic_list_page(&root, topics.len());
    let more_topics_url = topic_list
        .get("more_topics_url")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let per_page = topic_list
        .get("per_page")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    DiscourseStepOutput::Done {
        data: json!({
            "topics": topics,
            "hasMore": has_more,
            "moreTopicsUrl": more_topics_url,
            "perPage": per_page,
            "page": page,
        }),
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

    if let Some(err) = DiscourseError::check_write_http_response(resp, "发送私信失败，请检查内容后重试", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let Ok(obj) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(resp.status, &resp.body, false, false, "私信发送响应无效"),
        };
    };
    let enqueued = obj
        .get("action")
        .and_then(Value::as_str)
        .is_some_and(|a| a.eq_ignore_ascii_case("enqueued"))
        || obj
            .get("pending_post")
            .and_then(|p| p.get("id"))
            .and_then(Value::as_i64)
            .is_some_and(|id| id > 0);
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
    if let Some(err) = DiscourseError::check_write_http_response(
        resp,
        if archived { "归档私信失败" } else { "移回收件箱失败" },
        true,
    ) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "archived": archived }),
    }
}

fn step_pm_member_change(
    params: &Value,
    http: Option<&HttpResponseInput>,
    remove: bool,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let username = params
        .get("username")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_start_matches(['@', '＠']).trim())
        .unwrap_or_default();
    if topic_id <= 0 || username.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("请输入有效用户名"),
        };
    }
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        let req = if remove {
            form.insert("username".to_string(), username.to_string());
            HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/t/{topic_id}/remove-allowed-user.json"),
                form,
                "remove_pm_user",
            )
        } else {
            form.insert("user".to_string(), username.to_string());
            HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/t/{topic_id}/invite.json"),
                form,
                "invite_pm_user",
            )
        };
        return DiscourseStepOutput::Http {
            request: req,
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "成员变更未确认，请刷新私信核对", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let confirmed = serde_json::from_str::<Value>(resp.body.trim())
        .ok()
        .is_some_and(|v| {
            v.get("success") == Some(&Value::Bool(true))
                || v.get("success").and_then(Value::as_str) == Some("OK")
                || v.get("ok") == Some(&Value::Bool(true))
        });
    if params
        .get("requireExplicitConfirmation")
        .and_then(Value::as_bool)
        .unwrap_or(false)
        && !confirmed
    {
        let mut err = DiscourseError::from_http_write(
            resp.status,
            &resp.body,
            false,
            false,
            "成员变更未确认，请刷新私信核对",
        );
        err.code = "unconfirmed".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "confirmed": confirmed }),
    }
}
