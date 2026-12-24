use crate::discourse::error_codec::is_discourse_unauthenticated;
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub fn step_chat(
    op: &str,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "fetch_chat_channels" => step_fetch_chat_channels(params, http),
        "fetch_chat_history" => step_fetch_chat_history(params, http),
        "send_chat_message" => step_send_chat_message(params, http),
        "mark_chat_read" => step_mark_chat_read(params, http),
        "open_direct_chat_channel" => step_open_direct_chat_channel(params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown chat op: {op}")),
        },
    }
}

fn step_fetch_chat_channels(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/chat/api/me/channels"),
                "fetch_chat_channels",
            )
            .with_background(background),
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
                "加载聊天频道列表失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "聊天会话数据格式异常",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    if !root.is_object() {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "聊天会话数据格式异常",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({
            "rawRoot": root,
        }),
    }
}

fn step_fetch_chat_history(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let channel_id = params
        .get("channelId")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    if channel_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效聊天频道"),
        };
    }
    let before = params
        .get("beforeMessageId")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);
    let page_size = params
        .get("pageSize")
        .and_then(Value::as_i64)
        .unwrap_or(30)
        .clamp(1, 50);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);

    let Some(resp) = http else {
        let mut url = format!(
            "{LINUX_DO_ORIGIN}/chat/api/channels/{channel_id}/messages?page_size={page_size}&direction=past"
        );
        if let Some(before_id) = before {
            url.push_str(&format!("&target_message_id={before_id}"));
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_chat_history")
                .with_background(background)
                .with_header("Referer", format!("{LINUX_DO_ORIGIN}/chat/c/-/{channel_id}")),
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
                "加载聊天记录失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "无法解析聊天记录",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    if root.get("messages").and_then(Value::as_array).is_none() {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "无法读取聊天记录，请在网页版查看",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({
            "rawRoot": root,
        }),
    }
}

fn step_send_chat_message(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let channel_id = params
        .get("channelId")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    if channel_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效聊天频道"),
        };
    }
    let message = params
        .get("message")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let upload_id_raw = params.get("uploadId").and_then(Value::as_i64);
    if let Some(uid) = upload_id_raw {
        if uid <= 0 {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("附件无效"),
            };
        }
    }
    let reply_to_raw = params.get("replyToId").and_then(Value::as_i64);
    if let Some(rid) = reply_to_raw {
        if rid <= 0 {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("引用消息无效"),
            };
        }
    }
    if message.trim().is_empty() && upload_id_raw.is_none() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("请输入消息或附加文件"),
        };
    }

    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("message".to_string(), message.to_string());
        if let Some(rid) = reply_to_raw {
            form.insert("in_reply_to_id".to_string(), rid.to_string());
        }
        if let Some(uid) = upload_id_raw {
            form.insert("upload_ids[]".to_string(), uid.to_string());
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/chat/{channel_id}.json"),
                form,
                "send_chat_message",
            )
            .with_header("Referer", format!("{LINUX_DO_ORIGIN}/chat/c/-/{channel_id}")),
            next_state: json!({ "stage": "done" }),
        };
    };

    if let Some(err) = DiscourseError::check_write_http_response(resp, "发送聊天消息失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http_write(
            resp.status,
            &resp.body,
            false,
            false,
            "未确认发送结果，请先刷新核对",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(msg_id) = root.get("message_id").and_then(Value::as_i64).filter(|&v| v > 0) else {
        let mut err = DiscourseError::from_http_write(
            resp.status,
            &resp.body,
            false,
            false,
            "未确认发送结果，请先刷新核对",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    DiscourseStepOutput::Done {
        data: json!({ "messageId": msg_id }),
    }
}

fn step_mark_chat_read(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let channel_id = params
        .get("channelId")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    let message_id = params
        .get("messageId")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    if channel_id <= 0 || message_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效已读游标"),
        };
    }
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);

    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("message_id".to_string(), message_id.to_string());
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/chat/api/channels/{channel_id}/read"),
                form,
                "mark_chat_read",
            )
            .with_background(background)
            .with_header("Referer", format!("{LINUX_DO_ORIGIN}/chat/c/-/{channel_id}")),
            next_state: json!({ "stage": "done" }),
        };
    };

    if let Some(err) = DiscourseError::check_write_http_response(resp, "未能标为已读", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let confirmed = serde_json::from_str::<Value>(resp.body.trim())
        .ok()
        .is_some_and(|v| {
            v.get("success") == Some(&Value::Bool(true))
                || v.get("success")
                    .and_then(Value::as_str)
                    .is_some_and(|s| s.eq_ignore_ascii_case("ok") || s.eq_ignore_ascii_case("true"))
        });
    if !confirmed {
        let mut err = DiscourseError::from_http_write(
            resp.status,
            &resp.body,
            false,
            false,
            "未能确认已读状态",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}

fn step_open_direct_chat_channel(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let clean = params
        .get("targetUsername")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_start_matches(['@', '＠']).trim())
        .unwrap_or_default();
    if clean.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("目标用户名无效"),
        };
    }
    if let Some(self_u) = params
        .get("selfUsername")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        if self_u.eq_ignore_ascii_case(clean) {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("不能向自己发起一对一聊天"),
            };
        }
    }

    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("target_usernames[]".to_string(), clean.to_string());
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/chat/api/direct-message-channels"),
                form,
                "open_direct_chat_channel",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };

    if let Some(err) = DiscourseError::check_write_http_response(resp, "无法向该用户发起聊天", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http_write(
            resp.status,
            &resp.body,
            false,
            false,
            "无法创建或打开聊天会话",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let channel = root.get("channel").cloned().unwrap_or(Value::Null);
    let Some(id) = channel.get("id").and_then(Value::as_i64).filter(|&v| v > 0) else {
        let mut err = DiscourseError::from_http_write(
            resp.status,
            &resp.body,
            false,
            false,
            "无法获取聊天频道编号",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    DiscourseStepOutput::Done {
        data: json!({
            "id": id,
            "channel": channel,
        }),
    }
}
