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

fn normalize_chat_avatar(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    if trimmed.is_empty() || trimmed.contains('\\') || trimmed.bytes().any(|b| b.is_ascii_whitespace()) {
        return None;
    }
    if trimmed.starts_with("https://avatars.discourse-cdn.com/") {
        return Some(trimmed.to_string());
    }
    let rest = if let Some(r) = trimmed.strip_prefix("https://") {
        r
    } else if let Some(r) = trimmed.strip_prefix("//") {
        r
    } else if trimmed.starts_with('/') {
        trimmed
    } else {
        return None;
    };
    let path = if rest.starts_with('/') {
        rest
    } else {
        let Some((host, _path)) = rest.split_once('/') else {
            return None;
        };
        let lower_host = host.to_ascii_lowercase();
        let allowed_host = lower_host == "linux.do"
            || lower_host == "ldstatic.com"
            || lower_host.ends_with(".ldstatic.com");
        if !allowed_host {
            return None;
        }
        &rest[host.len()..]
    };
    if path.starts_with("/user_avatar/linux.do/")
        || path.starts_with("/letter_avatar/")
        || path.starts_with("/letter_avatar_proxy/")
    {
        Some(trimmed.to_string())
    } else {
        None
    }
}

fn normalize_chat_upload_url(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    if trimmed.is_empty() {
        return None;
    }
    let url = if trimmed
        .get(..9)
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case("upload://"))
    {
        let token = trimmed.get(9..).unwrap_or_default().trim_start_matches('/');
        if token.is_empty() {
            return None;
        }
        format!("{LINUX_DO_ORIGIN}/uploads/short-url/{token}")
    } else if trimmed.starts_with("//") {
        format!("https:{trimmed}")
    } else if trimmed.starts_with('/') {
        format!("{LINUX_DO_ORIGIN}{trimmed}")
    } else {
        trimmed.to_string()
    };
    let after_https = url.strip_prefix("https://")?;
    if after_https.contains('\\') || after_https.contains('#') || after_https.bytes().any(|b| b.is_ascii_whitespace()) {
        return None;
    }
    let (host, rest) = after_https.split_once('/')?;
    let lower_host = host.to_ascii_lowercase();
    let allowed_host = lower_host == "linux.do"
        || lower_host == "ldstatic.com"
        || lower_host.ends_with(".ldstatic.com");
    if !allowed_host {
        return None;
    }
    let path_only = rest.split('?').next().unwrap_or("");
    let allowed_prefix = path_only.starts_with("uploads/")
        || path_only.starts_with("original/")
        || path_only.starts_with("optimized/")
        || path_only.starts_with("secure-uploads/");
    if !allowed_prefix {
        return None;
    }
    if path_only.split('/').any(|seg| seg == "." || seg == ".." || seg.contains("%2e") || seg.contains("%2E")) {
        return None;
    }
    Some(url)
}

fn parse_chat_channel_list(raw: Option<&Value>, direct: bool) -> Vec<Value> {
    let Some(arr) = raw.and_then(Value::as_array) else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|ch| {
            let id = ch.get("id").and_then(Value::as_i64).filter(|&v| v > 0)?;
            let members: Vec<Value> = ch
                .get("chatable")
                .and_then(|c| c.get("users"))
                .and_then(Value::as_array)
                .map(|users| {
                    users
                        .iter()
                        .filter_map(|u| {
                            let uname = u.get("username").and_then(Value::as_str)?;
                            Some(json!({
                                "id": u.get("id").and_then(Value::as_i64).unwrap_or(0),
                                "username": uname,
                                "avatarTemplate": normalize_chat_avatar(u.get("avatar_template").and_then(Value::as_str)),
                            }))
                        })
                        .collect()
                })
                .unwrap_or_default();
            let last_msg = ch
                .get("last_message")
                .filter(|m| m.is_object())
                .filter(|m| m.get("deleted_at").is_none_or(Value::is_null))
                .filter(|m| {
                    m.get("chat_channel_id")
                        .and_then(Value::as_i64)
                        .is_none_or(|cid| cid == id)
                })
                .map(|m| {
                    let excerpt = m
                        .get("excerpt")
                        .and_then(Value::as_str)
                        .filter(|s| !s.is_empty())
                        .or_else(|| m.get("message").and_then(Value::as_str))
                        .unwrap_or_default();
                    let preview: String = excerpt.chars().take(160).collect();
                    json!({
                        "id": m.get("id").and_then(Value::as_i64).filter(|&v| v > 0),
                        "preview": preview.trim(),
                        "createdAt": m.get("created_at").and_then(Value::as_str).unwrap_or_default(),
                    })
                });
            let membership = ch.get("current_user_membership");
            Some(json!({
                "id": id,
                "direct": direct,
                "title": ch.get("title").and_then(Value::as_str).map(str::trim).unwrap_or_default(),
                "members": members,
                "muted": membership.and_then(|m| m.get("muted")).and_then(Value::as_bool).unwrap_or(false),
                "memberRead": membership.and_then(|m| m.get("last_read_message_id")).and_then(Value::as_i64),
                "cursor": ch
                    .get("meta")
                    .and_then(|m| m.get("message_bus_last_ids"))
                    .and_then(|ids| ids.get("new_messages"))
                    .and_then(Value::as_i64),
                "lastMessage": last_msg,
            }))
        })
        .collect()
}

fn parse_chat_history_messages(raw_messages: &[Value], channel_id: i64) -> Vec<Value> {
    let mut by_id: BTreeMap<i64, Value> = BTreeMap::new();
    for m in raw_messages {
        let Some(id) = m.get("id").and_then(Value::as_i64).filter(|&v| v > 0) else {
            continue;
        };
        if !m.get("deleted_at").is_none_or(Value::is_null) {
            continue;
        }
        if m.get("chat_channel_id")
            .and_then(Value::as_i64)
            .is_some_and(|cid| cid != channel_id)
        {
            continue;
        }
        let quote = m.get("in_reply_to").and_then(|r| {
            let ref_id = r.get("id").and_then(Value::as_i64).filter(|&v| v > 0 && v < id)?;
            if !r.get("deleted_at").is_none_or(Value::is_null) {
                return None;
            }
            if r.get("chat_channel_id")
                .and_then(Value::as_i64)
                .is_some_and(|cid| cid != channel_id)
            {
                return None;
            }
            let author = r
                .get("user")
                .and_then(|u| u.get("username"))
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
                .unwrap_or("原消息");
            let text: String = r
                .get("excerpt")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
                .unwrap_or("查看原消息")
                .chars()
                .take(180)
                .collect();
            Some(json!({ "id": ref_id, "author": author, "text": text }))
        });
        let attachments: Vec<Value> = m
            .get("uploads")
            .and_then(Value::as_array)
            .map(|uploads| {
                uploads
                    .iter()
                    .filter_map(|u| {
                        let uid = u.get("id").and_then(Value::as_i64).filter(|&v| v > 0)?;
                        let raw_url = u
                            .get("url")
                            .and_then(Value::as_str)
                            .filter(|s| !s.trim().is_empty())
                            .or_else(|| u.get("short_path").and_then(Value::as_str).filter(|s| !s.trim().is_empty()))
                            .or_else(|| u.get("short_url").and_then(Value::as_str));
                        let url = normalize_chat_upload_url(raw_url)?;
                        let name: String = u
                            .get("original_filename")
                            .and_then(Value::as_str)
                            .filter(|s| !s.is_empty())
                            .unwrap_or("附件")
                            .chars()
                            .take(160)
                            .collect();
                        let thumb = normalize_chat_upload_url(
                            u.get("thumbnail").and_then(|t| t.get("url")).and_then(Value::as_str),
                        );
                        let ext = u
                            .get("extension")
                            .and_then(Value::as_str)
                            .map(|s| s.trim().trim_start_matches('.').to_ascii_lowercase())
                            .unwrap_or_default();
                        let w = u.get("width").and_then(Value::as_i64).unwrap_or(0);
                        let h = u.get("height").and_then(Value::as_i64).unwrap_or(0);
                        let is_image = (w > 0 && h > 0)
                            || matches!(ext.as_str(), "png" | "jpg" | "jpeg" | "webp" | "gif" | "avif");
                        let mut obj = serde_json::Map::new();
                        obj.insert("id".to_string(), json!(uid));
                        obj.insert("name".to_string(), json!(name));
                        obj.insert("url".to_string(), json!(url));
                        if let Some(t) = thumb {
                            obj.insert("thumbnailUrl".to_string(), json!(t));
                        }
                        if is_image {
                            obj.insert("isImage".to_string(), json!(true));
                        }
                        Some(Value::Object(obj))
                    })
                    .collect()
            })
            .unwrap_or_default();
        let raw_msg = m.get("message").and_then(Value::as_str).unwrap_or_default();
        let text = if !raw_msg.trim().is_empty() {
            raw_msg.to_string()
        } else if !attachments.is_empty() {
            String::new()
        } else {
            "请在网页版查看附件或卡片".to_string()
        };
        let mut row = serde_json::Map::new();
        row.insert("id".to_string(), json!(id));
        row.insert(
            "author".to_string(),
            json!(m
                .get("user")
                .and_then(|u| u.get("username"))
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
                .unwrap_or("系统")),
        );
        row.insert(
            "date".to_string(),
            json!(m.get("created_at").and_then(Value::as_str).unwrap_or_default()),
        );
        row.insert("text".to_string(), json!(text));
        if let Some(av) = normalize_chat_avatar(
            m.get("user")
                .and_then(|u| u.get("avatar_template"))
                .and_then(Value::as_str),
        ) {
            row.insert("avatar".to_string(), json!(av));
        }
        if let Some(q) = quote {
            row.insert("quote".to_string(), q);
        }
        if !attachments.is_empty() {
            row.insert("attachments".to_string(), Value::Array(attachments));
        }
        by_id.insert(id, Value::Object(row));
    }
    by_id.into_values().collect()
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
    let dm_channels = parse_chat_channel_list(root.get("direct_message_channels"), true);
    let public_channels = parse_chat_channel_list(root.get("public_channels"), false);
    let mut channel_tracking = serde_json::Map::new();
    if let Some(tr) = root
        .get("tracking")
        .and_then(|t| t.get("channel_tracking"))
        .and_then(Value::as_object)
    {
        for (cid, state) in tr {
            channel_tracking.insert(
                cid.clone(),
                json!({
                    "unreadCount": state.get("unread_count").and_then(Value::as_i64).unwrap_or(0).max(0),
                    "watchedThreadsUnreadCount": state.get("watched_threads_unread_count").and_then(Value::as_i64).unwrap_or(0).max(0),
                }),
            );
        }
    }
    let ids = root
        .get("meta")
        .and_then(|m| m.get("message_bus_last_ids"));
    DiscourseStepOutput::Done {
        data: json!({
            "directMessageChannels": dm_channels,
            "publicChannels": public_channels,
            "channelTracking": Value::Object(channel_tracking),
            "messageBusLastIds": {
                "newChannel": ids.and_then(|i| i.get("new_channel")).and_then(Value::as_i64).unwrap_or(-1),
                "userTrackingState": ids.and_then(|i| i.get("user_tracking_state")).and_then(Value::as_i64).unwrap_or(-1),
                "bulkUserTrackingState": ids.and_then(|i| i.get("bulk_user_tracking_state")).and_then(Value::as_i64).unwrap_or(-1),
                "userChannelMute": ids.and_then(|i| i.get("user_channel_mute")).and_then(Value::as_i64).unwrap_or(-1),
            },
            "hasDirectMessageChannels": root.get("direct_message_channels").and_then(Value::as_array).is_some(),
            "hasChannelTracking": root.get("tracking").and_then(|t| t.get("channel_tracking")).is_some_and(Value::is_object),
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
    let Some(raw_messages) = root.get("messages").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "无法读取聊天记录，请在网页版查看",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let messages = parse_chat_history_messages(raw_messages, channel_id);
    DiscourseStepOutput::Done {
        data: json!({
            "messages": messages,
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
