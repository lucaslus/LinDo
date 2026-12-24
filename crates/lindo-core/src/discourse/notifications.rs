use crate::discourse::error_codec::{decode_html_snippet, is_discourse_unauthenticated};
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap};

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

/// Translate Discourse dotted i18n notification custom messages (aligned across Desktop/Android/Harmony).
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
    } else if lower.contains("vote") {
        "投票额度已归还".to_string()
    } else if lower.contains("approval") || lower.contains("approved") {
        "你的帖子已通过审核".to_string()
    } else if lower.contains("policy") {
        "提醒你确认政策条款".to_string()
    } else if lower.contains("lottery") || lower.contains("raffle") {
        "抽奖结果通知".to_string()
    } else {
        String::new()
    }
}

/// Format group notification summaries (1:1 aligned with Android & Desktop).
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

fn parse_consolidated_count_label(raw: &str) -> Option<i64> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let digit_end = trimmed
        .bytes()
        .take_while(|b| b.is_ascii_digit())
        .count();
    if digit_end == 0 {
        return None;
    }
    let count: i64 = trimmed[..digit_end].parse().ok()?;
    let mut rest = trimmed[digit_end..].trim_start();
    for unit in ["个", "条", "位", "次"] {
        if let Some(after) = rest.strip_prefix(unit) {
            rest = after.trim_start();
            break;
        }
    }
    if let Some(after) = rest.strip_prefix("新") {
        rest = after.trim_start();
    }
    let lower = rest.to_ascii_lowercase();
    let matches_suffix = rest.starts_with("回复")
        || rest.starts_with("消息")
        || rest.starts_with("用户")
        || rest.starts_with("人")
        || rest.starts_with("发言")
        || rest.starts_with("赞")
        || lower.starts_with("replies")
        || lower.starts_with("users")
        || lower.starts_with("messages")
        || lower.starts_with("notifications");
    matches_suffix.then_some(count)
}

fn extract_username_from_avatar_url(tpl: &str) -> Option<String> {
    let idx = tpl.find("/user_avatar/")?;
    let rest = &tpl[idx + "/user_avatar/".len()..];
    let mut segs = rest.split('/');
    let _host = segs.next()?;
    let user = segs.next()?.trim();
    if user.is_empty() || user.starts_with('{') {
        return None;
    }
    Some(user.to_string())
}

fn pick_clean_actor(cand: Option<&str>) -> Option<String> {
    let s = cand?.trim();
    if s.is_empty() || s == "系统" || parse_consolidated_count_label(s).is_some() {
        return None;
    }
    Some(s.to_string())
}

pub fn parse_notifications_root(root: &Value) -> Result<Value, DiscourseError> {
    let Some(arr) = root.get("notifications").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(200, "", false, false, "通知列表响应缺少 notifications 字段");
        err.code = "invalid_payload".to_string();
        return Err(err);
    };

    // Pass 1: warm user avatar map across consolidated items in the same page.
    let mut avatar_by_user: HashMap<String, String> = HashMap::new();
    let mut avatar_warmups: Vec<Value> = Vec::new();
    for n in arr {
        let d = n.get("data");
        let tpl = n
            .get("acting_user_avatar_template")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .or_else(|| {
                d.and_then(|o| o.get("acting_user_avatar_template"))
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
            })
            .or_else(|| {
                d.and_then(|o| o.get("original_user_avatar_template"))
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
            });
        let Some(tpl) = tpl else {
            continue;
        };
        let from_url = extract_username_from_avatar_url(tpl);
        let candidates = [
            d.and_then(|o| o.get("original_username")).and_then(Value::as_str),
            d.and_then(|o| o.get("username")).and_then(Value::as_str),
            d.and_then(|o| o.get("display_username")).and_then(Value::as_str),
            n.get("acting_user_name").and_then(Value::as_str),
            from_url.as_deref(),
        ];
        for cand in candidates {
            if let Some(valid_user) = pick_clean_actor(cand) {
                let key = valid_user.to_ascii_lowercase();
                if !avatar_by_user.contains_key(&key) {
                    avatar_by_user.insert(key, tpl.to_string());
                    avatar_warmups.push(json!({
                        "username": valid_user,
                        "avatarTemplate": tpl,
                    }));
                }
                break;
            }
        }
    }

    let mut items: Vec<Value> = Vec::with_capacity(arr.len());
    for n in arr {
        let Some(id) = n.get("id").and_then(Value::as_i64).filter(|&v| v > 0) else {
            continue;
        };
        let d = n.get("data");
        let n_type = n
            .get("notification_type")
            .and_then(Value::as_i64)
            .unwrap_or(0) as i32;
        let read = n.get("read").and_then(Value::as_bool).unwrap_or(true);
        let created_at = n
            .get("created_at")
            .and_then(Value::as_str)
            .unwrap_or_default();
        let topic_id = n.get("topic_id").and_then(Value::as_i64).filter(|&v| v > 0);
        let post_number = n
            .get("post_number")
            .and_then(Value::as_i64)
            .filter(|&v| v > 0)
            .unwrap_or(1);
        let slug = n
            .get("slug")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let original_post_id = d
            .and_then(|o| o.get("original_post_id"))
            .and_then(Value::as_i64)
            .filter(|&v| v > 0);

        let raw_acting_tpl = n
            .get("acting_user_avatar_template")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .or_else(|| {
                d.and_then(|o| o.get("acting_user_avatar_template"))
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
            })
            .or_else(|| {
                d.and_then(|o| o.get("original_user_avatar_template"))
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
            });

        let raw_display = d
            .and_then(|o| o.get("display_username"))
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or_default();
        let consol_count_match = parse_consolidated_count_label(raw_display);
        let supports_consolidated = matches!(n_type, 2 | 5 | 9 | 17 | 19 | 25 | 38 | 39 | 802);
        let count = (if supports_consolidated {
            d.and_then(|o| o.get("consolidated_count"))
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
        } else {
            None
        })
        .or_else(|| {
            d.and_then(|o| o.get("count"))
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
        })
        .or_else(|| {
            d.and_then(|o| o.get("inbox_count"))
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
        })
        .or(consol_count_match)
        .unwrap_or(0);

        let from_url = raw_acting_tpl.and_then(extract_username_from_avatar_url);
        let primary_actor = (if consol_count_match.is_none() {
            pick_clean_actor(Some(raw_display))
        } else {
            None
        })
        .or_else(|| pick_clean_actor(d.and_then(|o| o.get("original_username")).and_then(Value::as_str)))
        .or_else(|| pick_clean_actor(d.and_then(|o| o.get("username")).and_then(Value::as_str)))
        .or_else(|| {
            pick_clean_actor(
                d.and_then(|o| o.get("mentioned_by_username"))
                    .and_then(Value::as_str),
            )
        })
        .or_else(|| pick_clean_actor(from_url.as_deref()))
        .or_else(|| pick_clean_actor(n.get("acting_user_name").and_then(Value::as_str)));

        let second_actor = pick_clean_actor(d.and_then(|o| o.get("username2")).and_then(Value::as_str));
        let actor_username = match (&primary_actor, &second_actor) {
            (Some(p), Some(s)) if s != p => format!("{p}、{s}"),
            (Some(p), _) => p.clone(),
            (None, _) => String::new(),
        };

        let resolved_avatar_tpl = raw_acting_tpl
            .map(ToOwned::to_owned)
            .or_else(|| {
                primary_actor
                    .as_deref()
                    .and_then(|p| avatar_by_user.get(&p.to_ascii_lowercase()).cloned())
            });

        let badge_id = d
            .and_then(|o| o.get("badge_id"))
            .and_then(Value::as_i64)
            .filter(|&v| v > 0);
        let badge_name = d
            .and_then(|o| o.get("badge_name"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let chat_channel_id = n
            .get("chat_channel_id")
            .and_then(Value::as_i64)
            .filter(|&v| v > 0)
            .or_else(|| {
                d.and_then(|o| o.get("chat_channel_id"))
                    .and_then(Value::as_i64)
                    .filter(|&v| v > 0)
            });
        let chat_message_id = n
            .get("chat_message_id")
            .and_then(Value::as_i64)
            .filter(|&v| v > 0)
            .or_else(|| {
                d.and_then(|o| o.get("chat_message_id"))
                    .and_then(Value::as_i64)
                    .filter(|&v| v > 0)
            });
        let chat_channel_title = d
            .and_then(|o| o.get("chat_channel_title"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let group_name = d
            .and_then(|o| o.get("group_name"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let custom_msg = d
            .and_then(|o| o.get("message"))
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or_default();
        let is_custom_i18n_key = !custom_msg.is_empty() && is_dotted_i18n_key(custom_msg);
        let translated_custom_msg = translate_notification_custom_message(Some(custom_msg));
        let group_summary = group_name
            .map(|g| format_notification_group_summary(n_type, g, count as i32))
            .filter(|s| !s.is_empty());

        let clean_fancy_title = n
            .get("fancy_title")
            .and_then(Value::as_str)
            .map(decode_html_snippet)
            .filter(|s| !s.is_empty());
        let raw_topic_title = d
            .and_then(|o| o.get("topic_title"))
            .and_then(Value::as_str)
            .map(decode_html_snippet)
            .filter(|s| !s.is_empty())
            .or(clean_fancy_title)
            .or_else(|| {
                d.and_then(|o| o.get("title"))
                    .and_then(Value::as_str)
                    .map(decode_html_snippet)
                    .filter(|s| !s.is_empty())
            })
            .or_else(|| {
                d.and_then(|o| o.get("bookmark_name"))
                    .and_then(Value::as_str)
                    .map(decode_html_snippet)
                    .filter(|s| !s.is_empty())
            });
        let slug_title = slug
            .filter(|&s| s != "topic")
            .map(|s| s.replace('-', " "));

        let title = if let Some(ref t) = raw_topic_title {
            t.clone()
        } else if let Some(bn) = badge_name {
            bn.to_string()
        } else if let Some(ct) = chat_channel_title {
            ct.to_string()
        } else if let Some(ref gs) = group_summary {
            gs.clone()
        } else if !translated_custom_msg.is_empty() {
            decode_html_snippet(&translated_custom_msg)
        } else if let Some(ref st) = slug_title {
            st.clone()
        } else if let Some(tid) = topic_id {
            format!("话题 #{tid}")
        } else {
            String::new()
        };

        let raw_excerpt = d
            .and_then(|o| o.get("excerpt"))
            .and_then(Value::as_str)
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                n.get("excerpt")
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
            })
            .or_else(|| {
                d.and_then(|o| o.get("chat_message"))
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
            })
            .or_else(|| {
                d.and_then(|o| o.get("original_post_excerpt"))
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
            })
            .or_else(|| {
                if !is_custom_i18n_key && !translated_custom_msg.is_empty() {
                    Some(translated_custom_msg.as_str())
                } else {
                    None
                }
            })
            .map(decode_html_snippet)
            .filter(|s| !s.is_empty());

        let reaction_icon = d
            .and_then(|o| {
                o.get("reaction_icon")
                    .or_else(|| o.get("reaction"))
                    .or_else(|| o.get("emoji"))
            })
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());

        let is_private_message = n_type == 6
            || n_type == 7
            || n.get("topic_archetype").and_then(Value::as_str) == Some("private_message")
            || d.and_then(|o| o.get("topic_archetype")).and_then(Value::as_str)
                == Some("private_message")
            || d.and_then(|o| o.get("is_private_message"))
                .and_then(Value::as_bool)
                .unwrap_or(false);

        let is_consolidated_replies =
            consol_count_match.is_some() && matches!(n_type, 2 | 9 | 17 | 38 | 802);

        items.push(json!({
            "id": id,
            "notificationType": n_type,
            "isPrivateMessage": is_private_message,
            "read": read,
            "createdAt": created_at,
            "topicId": topic_id,
            "postNumber": post_number,
            "originalPostId": original_post_id,
            "slug": slug,
            "title": title,
            "primaryActor": primary_actor,
            "actorUsername": actor_username,
            "actorAvatarTemplate": resolved_avatar_tpl,
            "excerpt": raw_excerpt,
            "count": count,
            "reactionIcon": reaction_icon,
            "isConsolidatedReplies": is_consolidated_replies,
            "badgeId": badge_id,
            "badgeName": badge_name,
            "chatChannelId": chat_channel_id,
            "chatMessageId": chat_message_id,
            "chatChannelTitle": chat_channel_title,
            "groupName": group_name,
            "customActionLabel": if is_custom_i18n_key && !translated_custom_msg.is_empty() {
                Some(translated_custom_msg)
            } else {
                None
            },
        }));
    }

    let next_url = normalize_notifications_load_more_url(
        root.get("load_more_notifications").and_then(Value::as_str),
    );
    Ok(json!({
        "items": items,
        "nextPageUrl": next_url,
        "avatarWarmups": avatar_warmups,
    }))
}

pub fn step_notifications(
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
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
        "parse_notifications_payload" => {
            let root = params.get("root").unwrap_or(&Value::Null);
            match parse_notifications_root(root) {
                Ok(data) => DiscourseStepOutput::Done { data },
                Err(error) => DiscourseStepOutput::Error { error },
            }
        }
        "fetch_notifications_page" => step_fetch_notifications_page(params, step_state, http),
        "mark_notifications_read" => step_mark_notifications_read(params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown notifications op: {op}")),
        },
    }
}

fn step_fetch_notifications_page(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let next_raw = params
        .get("nextPageUrl")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let Some(resp) = http else {
        let request_url = if let Some(raw_next) = next_raw {
            let Some(normalized) = normalize_notifications_load_more_url(Some(raw_next)) else {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::invalid_params("无效的通知分页链接"),
                };
            };
            normalized
        } else {
            format!("{LINUX_DO_ORIGIN}/notifications.json?limit=60&silent=true")
        };
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(request_url.clone(), "fetch_notifications_page")
                .with_background(background),
            next_state: json!({ "requestUrl": request_url }),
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
                "加载消息通知失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "通知响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let mut parsed = match parse_notifications_root(&root) {
        Ok(data) => data,
        Err(error) => return DiscourseStepOutput::Error { error },
    };
    let request_url = step_state
        .and_then(|s| s.get("requestUrl").and_then(Value::as_str))
        .unwrap_or_default();
    if parsed.get("nextPageUrl").and_then(Value::as_str) == Some(request_url) {
        parsed["nextPageUrl"] = Value::Null;
    }
    DiscourseStepOutput::Done { data: parsed }
}

fn step_mark_notifications_read(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let notif_id = match params.get("notificationId") {
        None | Some(Value::Null) => None,
        Some(raw) => match raw.as_i64().filter(|&v| v > 0) {
            Some(valid) => Some(valid),
            None => {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::invalid_params("无效的通知 ID"),
                };
            }
        },
    };
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(notif_id.is_some());

    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        if let Some(id) = notif_id {
            form.insert("id".to_string(), id.to_string());
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/notifications/mark-read.json"),
                form,
                "mark_notifications_read",
            )
            .with_background(background),
            next_state: json!({ "stage": "done" }),
        };
    };

    if let Some(err) = DiscourseError::check_write_http_response(resp, "标记通知已读失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({
            "ok": true,
            "notificationId": notif_id,
        }),
    }
}
