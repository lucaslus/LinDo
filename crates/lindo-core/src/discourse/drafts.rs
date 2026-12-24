use crate::discourse::error_codec::{
    encode_url_component, is_discourse_unauthenticated, strip_html_tags,
};
use crate::discourse::feed::parse_tags_array;
use crate::discourse::private_messages::normalize_pm_recipients;
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::BTreeMap;

fn resolve_draft_wire_action(action: &str, draft_key: &str) -> String {
    let a = action.trim().to_ascii_lowercase();
    if a == "private_message"
        || a == "privatemessage"
        || draft_key.starts_with("new_private_message")
        || draft_key.starts_with("pm_")
    {
        return "privateMessage".to_string();
    }
    if a.starts_with("edit") || draft_key.starts_with("edit_post_") || draft_key.starts_with("edit_") {
        return "edit".to_string();
    }
    if a == "reply" || draft_key.starts_with("topic_") || draft_key.starts_with("reply_") {
        return "reply".to_string();
    }
    "createTopic".to_string()
}

fn extract_recipients_from_value(val: Option<&Value>) -> String {
    match val {
        Some(Value::String(s)) => normalize_pm_recipients(s),
        Some(Value::Array(arr)) => {
            let joined = arr
                .iter()
                .filter_map(|item| {
                    item.as_str().or_else(|| {
                        item.as_object().and_then(|obj| {
                            obj.get("username")
                                .or_else(|| obj.get("id"))
                                .or_else(|| obj.get("name"))
                                .and_then(Value::as_str)
                        })
                    })
                })
                .collect::<Vec<_>>()
                .join(",");
            normalize_pm_recipients(&joined)
        }
        _ => String::new(),
    }
}

fn parse_cloud_draft_item(
    draft_key: &str,
    sequence: i64,
    data_obj: Option<&Value>,
    outer_title: &str,
    outer_cat_id: Option<i64>,
    outer_topic_id: Option<i64>,
    created_at_iso: Option<&str>,
) -> Value {
    let mut title = outer_title.trim().to_string();
    let mut raw_reply = String::new();
    let mut cat_id = outer_cat_id;
    let mut tags = Vec::new();
    let mut reply_to_post_number: Option<i64> = None;
    let mut action = resolve_draft_wire_action("", draft_key);
    let mut target_topic_id: Option<i64> = None;
    let mut target_post_id: Option<i64> = draft_key
        .strip_prefix("edit_post_")
        .or_else(|| draft_key.strip_prefix("edit_"))
        .and_then(|s| s.parse::<i64>().ok());
    let mut recipients = String::new();

    if let Some(d) = data_obj.filter(|v| v.is_object()) {
        if title.is_empty() {
            title = d
                .get("title")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .trim()
                .to_string();
        }
        raw_reply = d
            .get("reply")
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty())
            .or_else(|| d.get("raw").and_then(Value::as_str))
            .unwrap_or_default()
            .to_string();
        if cat_id.is_none() {
            cat_id = d
                .get("categoryId")
                .or_else(|| d.get("category_id"))
                .and_then(Value::as_i64);
        }
        tags = parse_tags_array(d.get("tags"));
        let raw_action = d
            .get("action")
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or_default();
        let raw_post_id = d
            .get("postId")
            .or_else(|| d.get("post_id"))
            .and_then(Value::as_i64)
            .filter(|&id| id > 0);
        let is_topic_edit_fallback = draft_key.starts_with("topic_")
            && raw_action.is_empty()
            && raw_post_id.is_some()
            && d.get("originalText").is_some();
        let resolved = resolve_draft_wire_action(raw_action, draft_key);
        action = if is_topic_edit_fallback || resolved == "edit" {
            "edit".to_string()
        } else if resolved == "privateMessage" {
            "privateMessage".to_string()
        } else if !raw_action.is_empty() {
            raw_action.to_string()
        } else {
            action
        };
        target_topic_id = d.get("topicId").or_else(|| d.get("topic_id")).and_then(Value::as_i64);
        if action.starts_with("edit") {
            target_post_id = target_post_id.or(raw_post_id);
        }
        reply_to_post_number = d
            .get("replyToPostNumber")
            .or_else(|| d.get("reply_to_post_number"))
            .and_then(Value::as_i64)
            .or_else(|| {
                if action == "reply" {
                    d.get("postId").and_then(Value::as_i64)
                } else {
                    None
                }
            });
        recipients = extract_recipients_from_value(d.get("recipients"));
        if recipients.is_empty() {
            recipients = extract_recipients_from_value(d.get("target_recipients"));
        }
    }

    let topic_id = outer_topic_id
        .or(target_topic_id)
        .or_else(|| {
            draft_key
                .strip_prefix("topic_")
                .or_else(|| draft_key.strip_prefix("reply_"))
                .and_then(|s| s.parse::<i64>().ok())
        })
        .unwrap_or(0);
    let excerpt = strip_html_tags(&raw_reply).trim().to_string();

    let action_code = match action.as_str() {
        "privateMessage" => "PRIVATE_MESSAGE",
        "edit" => "EDIT",
        "reply" => "REPLY",
        _ => "NEW_TOPIC",
    };

    // Preserve empty `title` verbatim (`""`) so untitled drafts never inject placeholder labels into
    // composer title inputs, never trigger false conflict prompts, and remain filterable when empty.
    json!({
        "draftKey": draft_key,
        "sequence": sequence,
        "title": title,
        "excerpt": excerpt,
        "topicId": topic_id,
        "createdAt": created_at_iso.unwrap_or_default(),
        "raw": raw_reply,
        "categoryId": cat_id,
        "tags": tags,
        "replyToPostNumber": reply_to_post_number,
        "action": action,
        "actionCode": action_code,
        "postId": target_post_id,
        "sequenceKnown": true,
        "recipients": recipients,
    })
}

pub fn step_drafts(
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "fetch_cloud_drafts" => step_fetch_cloud_drafts(http),
        "fetch_cloud_draft_by_key" => step_fetch_cloud_draft_by_key(params, http),
        "save_cloud_draft" => step_save_cloud_draft(params, http),
        "delete_cloud_draft" => step_delete_cloud_draft(params, step_state, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown drafts op: {op}")),
        },
    }
}

fn step_fetch_cloud_drafts(http: Option<&HttpResponseInput>) -> DiscourseStepOutput {
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/drafts.json"),
                "fetch_cloud_drafts",
            ),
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
                "加载云端草稿失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(resp.status, &resp.body, false, false, "草稿列表响应无效"),
        };
    };
    let Some(arr) = root.get("drafts").and_then(Value::as_array) else {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(resp.status, &resp.body, false, false, "缺少 drafts 字段"),
        };
    };
    let items: Vec<Value> = arr
        .iter()
        .filter_map(|obj| {
            let dk = obj.get("draft_key").and_then(Value::as_str)?;
            let seq = obj
                .get("sequence")
                .or_else(|| obj.get("draft_sequence"))
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let parsed_data: Option<Value> = match obj.get("data").or_else(|| obj.get("draft")) {
                Some(v) if v.is_object() => Some(v.clone()),
                Some(Value::String(s)) if s.trim_start().starts_with('{') => {
                    serde_json::from_str::<Value>(s.trim()).ok()
                }
                _ => None,
            };
            Some(parse_cloud_draft_item(
                dk,
                seq,
                parsed_data.as_ref(),
                obj.get("title").and_then(Value::as_str).unwrap_or_default(),
                obj.get("category_id").and_then(Value::as_i64),
                obj.get("topic_id").and_then(Value::as_i64),
                obj.get("created_at").and_then(Value::as_str),
            ))
        })
        .collect();
    DiscourseStepOutput::Done {
        data: json!({ "drafts": items }),
    }
}

fn step_fetch_cloud_draft_by_key(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let draft_key = params
        .get("draftKey")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if draft_key.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("草稿键不能为空"),
        };
    }
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/drafts/{}.json", encode_url_component(draft_key)),
                "fetch_cloud_draft_by_key",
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
                "查询云端草稿失败",
            ),
        };
    }
    if let Some(err) =
        DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "查询云端草稿失败")
    {
        return DiscourseStepOutput::Error { error: err };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "草稿响应格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let has_seq_field = root.get("draft_sequence").is_some() || root.get("sequence").is_some();
    let has_draft_field = root.get("draft").is_some() || root.get("data").is_some();
    if !has_seq_field && !has_draft_field {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "草稿响应格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    let sequence = if has_seq_field {
        let Some(seq) = root
            .get("draft_sequence")
            .or_else(|| root.get("sequence"))
            .and_then(Value::as_i64)
            .filter(|&v| v >= 0)
        else {
            let mut err =
                DiscourseError::from_http(resp.status, &resp.body, false, false, "草稿响应缺少有效版本号");
            err.code = "invalid_payload".to_string();
            return DiscourseStepOutput::Error { error: err };
        };
        seq
    } else {
        0
    };
    let draft_obj: Option<Value> = match root.get("draft").or_else(|| root.get("data")) {
        Some(Value::Null) => None,
        Some(Value::String(s)) if s.trim().is_empty() => None,
        Some(v) if v.is_object() => Some(v.clone()),
        Some(Value::String(s)) if s.trim_start().starts_with('{') => {
            match serde_json::from_str::<Value>(s.trim()) {
                Ok(v) if v.is_object() => Some(v),
                _ => {
                    let mut err =
                        DiscourseError::from_http(resp.status, &resp.body, false, false, "草稿内容解析失败");
                    err.code = "invalid_payload".to_string();
                    return DiscourseStepOutput::Error { error: err };
                }
            }
        }
        _ => None,
    };
    let parsed = draft_obj.and_then(|d| {
        let item = parse_cloud_draft_item(draft_key, sequence, Some(&d), "", None, None, None);
        let has_content = !item.get("raw").and_then(Value::as_str).unwrap_or_default().trim().is_empty()
            || !item.get("recipients").and_then(Value::as_str).unwrap_or_default().trim().is_empty()
            || !d.get("title").and_then(Value::as_str).unwrap_or_default().trim().is_empty();
        has_content.then_some(item)
    });
    DiscourseStepOutput::Done {
        data: json!({ "sequence": sequence, "draft": parsed }),
    }
}

fn step_save_cloud_draft(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let draft_key = params
        .get("draftKey")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if draft_key.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("草稿键不能为空"),
        };
    }
    let Some(resp) = http else {
        let sequence = params.get("sequence").and_then(Value::as_i64).unwrap_or(0);
        let reply_raw = params.get("replyRaw").and_then(Value::as_str).unwrap_or_default();
        let raw_action = params
            .get("action")
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or_default();
        let action = if !raw_action.is_empty() {
            resolve_draft_wire_action(raw_action, draft_key)
        } else if draft_key.starts_with("topic_")
            && params.get("postId").and_then(Value::as_i64).is_some_and(|id| id > 0)
            && params.get("replyToPostNumber").and_then(Value::as_i64).is_none()
        {
            "edit".to_string()
        } else {
            resolve_draft_wire_action("", draft_key)
        };
        let mut data_map = serde_json::Map::new();
        data_map.insert("reply".to_string(), json!(reply_raw));
        data_map.insert("action".to_string(), json!(action));
        if let Some(t) = params.get("title").and_then(Value::as_str).filter(|s| !s.trim().is_empty()) {
            data_map.insert("title".to_string(), json!(t));
        }
        if let Some(cid) = params.get("categoryId").and_then(Value::as_i64) {
            data_map.insert("categoryId".to_string(), json!(cid));
        }
        let tags = parse_tags_array(params.get("tags"));
        data_map.insert("tags".to_string(), json!(tags));
        let topic_id = params.get("topicId").and_then(Value::as_i64);
        if let Some(tid) = topic_id {
            data_map.insert("topicId".to_string(), json!(tid));
        }
        if let Some(pid) = params.get("postId").and_then(Value::as_i64) {
            data_map.insert("postId".to_string(), json!(pid));
        }
        if let Some(rpn) = params.get("replyToPostNumber").and_then(Value::as_i64) {
            data_map.insert("replyToPostNumber".to_string(), json!(rpn));
        }
        let norm_rec = normalize_pm_recipients(
            params.get("recipients").and_then(Value::as_str).unwrap_or_default(),
        );
        if !norm_rec.is_empty() {
            data_map.insert("recipients".to_string(), json!(norm_rec));
        }
        if let Some(arch) = params.get("archetypeId").and_then(Value::as_str).filter(|s| !s.is_empty()) {
            data_map.insert("archetypeId".to_string(), json!(arch));
        }
        if let Some(meta) = params.get("metaData") {
            data_map.insert("metaData".to_string(), meta.clone());
        }
        if let Some(ct) = params.get("composerTime").and_then(Value::as_i64) {
            data_map.insert("composerTime".to_string(), json!(ct));
        }
        if let Some(tt) = params.get("typingTime").and_then(Value::as_i64) {
            data_map.insert("typingTime".to_string(), json!(tt));
        }
        if let Some(orig) = params.get("originalText").and_then(Value::as_str) {
            data_map.insert("originalText".to_string(), json!(orig));
        }
        let mut form = BTreeMap::new();
        form.insert("draft_key".to_string(), draft_key.to_string());
        form.insert("sequence".to_string(), sequence.to_string());
        form.insert("data".to_string(), Value::Object(data_map).to_string());
        let background = params
            .get("background")
            .and_then(Value::as_bool)
            .unwrap_or(true);
        let mut req = HttpRequestSpec::post_form(
            format!("{LINUX_DO_ORIGIN}/drafts.json"),
            form,
            "save_cloud_draft",
        )
        .with_background(background);
        if let Some(tid) = topic_id.filter(|&v| v > 0) {
            req = req.with_referer(format!("{LINUX_DO_ORIGIN}/t/{tid}"));
        }
        return DiscourseStepOutput::Http {
            request: req,
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "保存云端草稿失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let parsed_root = serde_json::from_str::<Value>(resp.body.trim()).ok();
    if parsed_root
        .as_ref()
        .and_then(|v| v.get("conflict"))
        .and_then(Value::as_bool)
        == Some(true)
    {
        return DiscourseStepOutput::Error {
            error: DiscourseError {
                code: "conflict".to_string(),
                message_zh: "云端版本已变化，请核对草稿".to_string(),
                status: 409,
                retryable: false,
                is_challenge: false,
                is_challenge_429: false,
                is_unauthenticated: false,
                local_cooldown: false,
                rate_limited_ms: None,
                raw_error: Some("conflict".to_string()),
            },
        };
    }
    let draft_seq = parsed_root
        .as_ref()
        .and_then(|v| v.get("draft_sequence").and_then(Value::as_i64));
    let Some(seq) = draft_seq else {
        let mut err = DiscourseError::from_http_write(resp.status, &resp.body, false, false, "保存草稿响应缺少 draft_sequence");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    DiscourseStepOutput::Done {
        data: json!({ "draftSequence": seq }),
    }
}

fn step_delete_cloud_draft(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let draft_key = params
        .get("draftKey")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if draft_key.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("草稿键不能为空"),
        };
    }
    let sequence = params.get("sequence").and_then(Value::as_i64).unwrap_or(0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let preserve_newer = params
        .get("preserveNewerVersion")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let verify = params
        .get("verify")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let encoded = encode_url_component(draft_key);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("delete");

    match (stage, http) {
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::delete(
                format!("{LINUX_DO_ORIGIN}/drafts/{encoded}.json?sequence={sequence}"),
                "delete_cloud_draft",
            )
            .with_background(background),
            next_state: json!({ "stage": "delete" }),
        },
        ("delete", Some(resp)) => {
            if let Some(err) = DiscourseError::check_write_http_response(resp, "删除云端草稿失败", true) {
                return DiscourseStepOutput::Error { error: err };
            }
            if !verify {
                return DiscourseStepOutput::Done {
                    data: json!({ "deleted": true, "remainingSequence": Value::Null }),
                };
            }
            // Discourse returns 200 OK even on sequence conflicts; verify actual state.
            // Keep post-delete verification non-intrusive background traffic.
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(
                    format!("{LINUX_DO_ORIGIN}/drafts/{encoded}.json"),
                    "verify_delete_cloud_draft",
                )
                .with_background(true),
                next_state: json!({ "stage": "verify" }),
            }
        }
        (_, Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if !resp.is_challenge && resp.status == 404 {
                return DiscourseStepOutput::Done {
                    data: json!({ "deleted": true, "remainingSequence": Value::Null }),
                };
            }
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "校验草稿删除状态失败",
                    ),
                };
            }
            let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                return DiscourseStepOutput::Done {
                    data: json!({ "deleted": false }),
                };
            };
            let remaining_seq = root.get("draft_sequence").and_then(Value::as_i64);
            let cleared = is_cloud_draft_empty_payload(root.get("draft"))
                || (preserve_newer && remaining_seq.is_some_and(|s| s > sequence));
            DiscourseStepOutput::Done {
                data: json!({ "deleted": cleared, "remainingSequence": remaining_seq }),
            }
        }
    }
}

fn is_cloud_draft_empty_payload(val: Option<&Value>) -> bool {
    let Some(v) = val else {
        return true;
    };
    match v {
        Value::Null => true,
        Value::String(s) => {
            let trimmed = s.trim();
            if trimmed.is_empty() {
                return true;
            }
            if trimmed.starts_with('{') {
                if let Ok(parsed) = serde_json::from_str::<Value>(trimmed) {
                    return is_cloud_draft_empty_payload(Some(&parsed));
                }
            }
            false
        }
        Value::Object(map) => {
            let has_text = ["reply", "raw", "title"].iter().any(|k| {
                map.get(*k)
                    .and_then(Value::as_str)
                    .is_some_and(|s| !s.trim().is_empty())
            });
            let has_recipients = ["recipients", "target_recipients"]
                .iter()
                .any(|k| !extract_recipients_from_value(map.get(*k)).is_empty());
            !(has_text || has_recipients)
        }
        _ => false,
    }
}
