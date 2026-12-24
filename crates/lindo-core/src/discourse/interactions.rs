use crate::discourse::error_codec::{
    classify_boost_submit_failure, decode_html_snippet, encode_url_component,
    is_discourse_unauthenticated,
};
use crate::discourse::topic_read::{build_badge_lookup_maps, parse_polls_on_post, parse_post_json};
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub fn step_interactions(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "toggle_post_reaction" => step_toggle_post_reaction(params, step_state, http),
        "toggle_core_post_like" => step_toggle_core_post_like(params, step_state, http),
        "create_post_boost" => step_create_post_boost(params, http),
        "delete_post_boost" => step_delete_post_boost(params, http),
        "vote_in_poll" => step_vote_in_poll(params, http),
        "remove_poll_vote" => step_remove_poll_vote(params, http),
        "save_bookmark" => step_save_bookmark(params, http),
        "delete_bookmark" => step_delete_bookmark(scope, params, http),
        "remove_topic_bookmarks" => step_remove_topic_bookmarks(scope, params, http),
        "accept_solution" => step_solution(params, http, true),
        "unaccept_solution" => step_solution(params, http, false),
        "flag_post" => step_flag_post(params, http),
        "set_topic_notification_level" => step_set_topic_notification_level(params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown interaction op: {op}")),
        },
    }
}

fn evaluate_reaction_response(
    resp: &HttpResponseInput,
    post_id: i64,
    reaction: &str,
    reconcile_on_ambiguous: bool,
    checking: bool,
) -> DiscourseStepOutput {
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge
        || unauth
        || !(200..300).contains(&resp.status)
        || resp.target_dispatched == Some(false)
    {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                "未能确认表态结果，请刷新后核对",
            ),
        };
    }
    let trimmed = resp.body.trim();
    if trimmed.starts_with('<') {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                false,
                unauth,
                "未能确认表态结果，请刷新后核对",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(
        resp.status,
        &resp.body,
        unauth,
        "未能确认表态结果，请刷新后核对",
    ) {
        return DiscourseStepOutput::Error { error: err };
    }
    let parsed_root = serde_json::from_str::<Value>(trimmed).ok();
    let post_obj = parsed_root
        .as_ref()
        .and_then(|r| r.get("post").filter(|v| v.is_object()).or(Some(r)))
        .filter(|v| v.is_object());

    if let Some(obj) = post_obj {
        if obj.get("error_type").and_then(Value::as_str).is_some_and(|s| !s.is_empty()) {
            return DiscourseStepOutput::Error {
                error: DiscourseError::from_http_write(
                    resp.status,
                    &resp.body,
                    false,
                    unauth,
                    "未能确认表态结果，请刷新后核对",
                ),
            };
        }
        let resp_pid = obj.get("id").and_then(Value::as_i64);
        if (checking || resp_pid.is_some()) && resp_pid != Some(post_id) {
            return DiscourseStepOutput::Error {
                error: DiscourseError::from_http_write(
                    resp.status,
                    &resp.body,
                    false,
                    unauth,
                    "未能确认表态结果，请刷新后核对",
                ),
            };
        }
    }

    let has_reaction_fields = post_obj.is_some_and(|obj| {
        obj.get("current_user_reaction").is_some()
            || obj.get("reactions").is_some()
            || obj.get("actions_summary").is_some()
    });
    let confirmed_reacted: Option<bool> = post_obj.and_then(|obj| {
        if let Some(cur) = obj.get("current_user_reaction") {
            if cur.is_null() {
                return Some(false);
            }
            if let Some(cid) = cur.get("id").and_then(Value::as_str).map(str::trim) {
                return Some(cid == reaction);
            }
        }
        if reaction == "heart" && obj.get("current_user_reaction").is_none() {
            if let Some(arr) = obj.get("actions_summary").and_then(Value::as_array) {
                for act in arr {
                    if act.get("id").and_then(Value::as_i64) == Some(2) {
                        if let Some(acted) = act.get("acted").and_then(Value::as_bool) {
                            return Some(acted);
                        }
                    }
                }
            }
        }
        None
    });

    if confirmed_reacted.is_none() && reconcile_on_ambiguous && !checking {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/posts/{post_id}.json"),
                "reconcile_post_reaction",
            )
            .with_background(true),
            next_state: json!({ "stage": "reconcile" }),
        };
    }
    if confirmed_reacted.is_none() && reconcile_on_ambiguous && checking {
        let mut err = DiscourseError::from_http_write(
            resp.status,
            &resp.body,
            false,
            false,
            "未能确认表态结果，请刷新后核对",
        );
        err.code = "unconfirmed".to_string();
        return DiscourseStepOutput::Error { error: err };
    }

    let post_json = post_obj
        .filter(|obj| obj.get("id").and_then(Value::as_i64).is_some_and(|v| v > 0))
        .map(|obj| {
            let root = parsed_root.as_ref().unwrap_or(obj);
            let (b, ub, uu) = build_badge_lookup_maps(root);
            parse_post_json(obj, &b, &ub, &uu, None, None)
        });

    DiscourseStepOutput::Done {
        data: json!({
            "ok": true,
            "reacted": confirmed_reacted,
            "reactionId": reaction,
            "hasReactionFields": has_reaction_fields,
            "post": post_json,
        }),
    }
}

fn step_toggle_post_reaction(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    if post_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的帖子编号"),
        };
    }
    let clean_reaction = params
        .get("reactionId")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_matches(':').trim())
        .filter(|s| !s.is_empty())
        .unwrap_or("heart");
    let currently_reacted = params
        .get("currentlyReacted")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let allow_core_fallback = params
        .get("allowCoreLikeFallback")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let reconcile_ambiguous = params
        .get("reconcileOnAmbiguous2xx")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("toggle");

    match (stage, http) {
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!(
                    "{LINUX_DO_ORIGIN}/discourse-reactions/posts/{post_id}/custom-reactions/{}/toggle.json",
                    encode_url_component(clean_reaction)
                ),
                BTreeMap::new(),
                "toggle_post_reaction",
            ),
            next_state: json!({ "stage": "toggle" }),
        },
        ("toggle", Some(resp))
            if resp.status == 404
                && allow_core_fallback
                && clean_reaction == "heart"
                && !resp.is_challenge
                && !resp.is_unauthenticated
                && !resp.pre_send_abort
                && resp.target_dispatched != Some(false)
                && !resp.body.trim_start().starts_with('<') =>
        {
            if currently_reacted {
                DiscourseStepOutput::Http {
                    request: HttpRequestSpec::delete(
                        format!("{LINUX_DO_ORIGIN}/post_actions/{post_id}.json?post_action_type_id=2"),
                        "toggle_core_post_like_fallback",
                    ),
                    next_state: json!({ "stage": "core_fallback" }),
                }
            } else {
                let mut form = BTreeMap::new();
                form.insert("id".to_string(), post_id.to_string());
                form.insert("post_action_type_id".to_string(), "2".to_string());
                form.insert("flag_topic".to_string(), "false".to_string());
                DiscourseStepOutput::Http {
                    request: HttpRequestSpec::post_form(
                        format!("{LINUX_DO_ORIGIN}/post_actions.json"),
                        form,
                        "toggle_core_post_like_fallback",
                    ),
                    next_state: json!({ "stage": "core_fallback" }),
                }
            }
        }
        ("reconcile", Some(resp)) => {
            evaluate_reaction_response(resp, post_id, clean_reaction, reconcile_ambiguous, true)
        }
        (_, Some(resp)) => {
            evaluate_reaction_response(resp, post_id, clean_reaction, reconcile_ambiguous, false)
        }
    }
}

fn step_toggle_core_post_like(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    if post_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的帖子编号"),
        };
    }
    let currently_liked = params
        .get("currentlyLiked")
        .or_else(|| params.get("wasLiked"))
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let reconcile_ambiguous = params
        .get("reconcileOnAmbiguous2xx")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("toggle");

    match (stage, http) {
        (_, None) => {
            let req = if currently_liked {
                HttpRequestSpec::delete(
                    format!("{LINUX_DO_ORIGIN}/post_actions/{post_id}.json?post_action_type_id=2"),
                    "toggle_core_post_like",
                )
            } else {
                let mut form = BTreeMap::new();
                form.insert("id".to_string(), post_id.to_string());
                form.insert("post_action_type_id".to_string(), "2".to_string());
                form.insert("flag_topic".to_string(), "false".to_string());
                HttpRequestSpec::post_form(
                    format!("{LINUX_DO_ORIGIN}/post_actions.json"),
                    form,
                    "toggle_core_post_like",
                )
            };
            DiscourseStepOutput::Http {
                request: req,
                next_state: json!({ "stage": "toggle" }),
            }
        }
        ("reconcile", Some(resp)) => {
            evaluate_reaction_response(resp, post_id, "heart", reconcile_ambiguous, true)
        }
        (_, Some(resp)) => {
            evaluate_reaction_response(resp, post_id, "heart", reconcile_ambiguous, false)
        }
    }
}

fn step_create_post_boost(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let trimmed = params
        .get("raw")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if post_id <= 0 || trimmed.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("请输入助力内容"),
        };
    }
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("raw".to_string(), trimmed.to_string());
        let mut req = HttpRequestSpec::post_form(
            format!("{LINUX_DO_ORIGIN}/discourse-boosts/posts/{post_id}/boosts.json"),
            form,
            "create_post_boost",
        );
        if let Some(r) = params
            .get("referer")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| s.starts_with(LINUX_DO_ORIGIN))
        {
            req = req.with_referer(r);
        }
        return DiscourseStepOutput::Http {
            request: req,
            next_state: json!({ "stage": "done" }),
        };
    };
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        let mut err = DiscourseError::from_http_write(
            resp.status,
            &resp.body,
            resp.is_challenge,
            unauth,
            "发送短评失败",
        );
        if !resp.is_challenge && !unauth && resp.status != 429 {
            let (is_limit, friendly) = classify_boost_submit_failure(Some(&err.message_zh));
            err.message_zh = friendly;
            if is_limit {
                err.code = "boost_limit".to_string();
            }
        }
        return DiscourseStepOutput::Error { error: err };
    }
    if let Some(mut err) = DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "发送短评失败") {
        let (is_limit, friendly) = classify_boost_submit_failure(Some(&err.message_zh));
        err.message_zh = friendly;
        if is_limit {
            err.code = "boost_limit".to_string();
        }
        return DiscourseStepOutput::Error { error: err };
    }
    let boost = serde_json::from_str::<Value>(resp.body.trim())
        .ok()
        .and_then(|root| {
            let b = root.get("boost").filter(|v| v.is_object()).unwrap_or(&root);
            let bid = b.get("id").and_then(Value::as_i64).filter(|&v| v > 0)?;
            let cooked = b.get("cooked").and_then(Value::as_str).unwrap_or(trimmed);
            let raw = b
                .get("raw")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
                .map(ToOwned::to_owned)
                .unwrap_or_else(|| decode_html_snippet(cooked));
            let u = b.get("user").filter(|v| v.is_object());
            let uname = u
                .and_then(|x| x.get("username").and_then(Value::as_str))
                .or_else(|| b.get("username").and_then(Value::as_str))
                .unwrap_or_default();
            Some(json!({
                "id": bid,
                "cooked": cooked,
                "raw": raw,
                "canDelete": b.get("can_delete").and_then(Value::as_bool).unwrap_or(true),
                "canFlag": b.get("can_flag").and_then(Value::as_bool).unwrap_or(false),
                "createdAt": b.get("created_at").and_then(Value::as_str).unwrap_or_default(),
                "user": {
                    "id": u.and_then(|x| x.get("id").and_then(Value::as_i64)).or_else(|| b.get("user_id").and_then(Value::as_i64)).unwrap_or(0),
                    "username": uname,
                    "name": u.and_then(|x| x.get("name").and_then(Value::as_str)).filter(|s| !s.trim().is_empty()),
                    "avatarTemplate": u.and_then(|x| x.get("avatar_template").and_then(Value::as_str)).or_else(|| b.get("avatar_template").and_then(Value::as_str)).unwrap_or_default(),
                }
            }))
        });
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "boost": boost }),
    }
}

fn step_vote_in_poll(params: &Value, http: Option<&HttpResponseInput>) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let poll_name = params
        .get("pollName")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let options: Vec<String> = params
        .get("options")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|v| {
                    v.as_str()
                        .map(|s| s.trim().to_string())
                        .or_else(|| v.as_i64().map(|n| n.to_string()))
                })
                .filter(|s| !s.is_empty())
                .collect()
        })
        .unwrap_or_default();
    if post_id <= 0 || poll_name.is_empty() || options.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的投票参数"),
        };
    }
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("post_id".to_string(), post_id.to_string());
        form.insert("poll_name".to_string(), poll_name.to_string());
        for (idx, opt) in options.iter().enumerate() {
            form.insert(format!("options[{idx}]"), opt.clone());
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/polls/vote.json"),
                form,
                "vote_in_poll",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "投票失败，请稍后重试", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(resp.status, &resp.body, false, false, "投票响应异常"),
        };
    };
    let has_vote_field = root.get("vote").is_some();
    let my_votes: Vec<String> = root
        .get("vote")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|v| {
                    v.as_str()
                        .map(|s| s.trim().to_string())
                        .or_else(|| v.as_i64().map(|n| n.to_string()))
                })
                .filter(|s| !s.is_empty())
                .collect()
        })
        .unwrap_or_else(|| options.clone());
    let poll = root.get("poll").and_then(|p| {
        let synthetic = json!({ "polls": [p], "polls_votes": { poll_name: my_votes } });
        parse_polls_on_post(&synthetic).into_iter().next()
    });
    DiscourseStepOutput::Done {
        data: json!({
            "ok": true,
            "poll": poll,
            "vote": my_votes,
            "hasVoteField": has_vote_field,
        }),
    }
}

fn step_remove_poll_vote(params: &Value, http: Option<&HttpResponseInput>) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let poll_name = params
        .get("pollName")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if post_id <= 0 || poll_name.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的投票参数"),
        };
    }
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("post_id".to_string(), post_id.to_string());
        form.insert("poll_name".to_string(), poll_name.to_string());
        let url = format!(
            "{LINUX_DO_ORIGIN}/polls/vote.json?post_id={post_id}&poll_name={}",
            encode_url_component(poll_name)
        );
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::delete_form(url, form, "remove_poll_vote"),
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "撤回投票失败，请稍后重试", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let poll = serde_json::from_str::<Value>(resp.body.trim())
        .ok()
        .and_then(|root| {
            let p = root
                .get("poll")
                .filter(|v| v.is_object())
                .or_else(|| root.get("options").map(|_| &root))?;
            let synthetic = json!({ "polls": [p], "polls_votes": {} });
            parse_polls_on_post(&synthetic).into_iter().next()
        });
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "poll": poll }),
    }
}

fn step_save_bookmark(params: &Value, http: Option<&HttpResponseInput>) -> DiscourseStepOutput {
    let target_id = params
        .get("bookmarkableId")
        .or_else(|| params.get("postId"))
        .and_then(Value::as_i64)
        .unwrap_or(0);
    let existing_id = params
        .get("existingBookmarkId")
        .or_else(|| params.get("bookmarkId"))
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);
    let btype = match params
        .get("bookmarkableType")
        .and_then(Value::as_str)
        .map(str::trim)
    {
        Some(t) if t.eq_ignore_ascii_case("topic") => "Topic",
        _ => "Post",
    };
    let clean_name = params
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let clean_reminder = params
        .get("reminderAt")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if target_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效书签目标"),
        };
    }
    let Some(resp) = http else {
        let is_update = existing_id.is_some();
        let auto_delete = params
            .get("autoDeletePreference")
            .and_then(Value::as_i64);
        let include_empty_name = params
            .get("includeEmptyName")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let mut form = BTreeMap::new();
        form.insert("bookmarkable_id".to_string(), target_id.to_string());
        form.insert("bookmarkable_type".to_string(), btype.to_string());
        if let Some(adp) = auto_delete {
            form.insert("auto_delete_preference".to_string(), adp.to_string());
        }
        if !clean_name.is_empty() || is_update || include_empty_name {
            form.insert("name".to_string(), clean_name.to_string());
        }
        if !clean_reminder.is_empty() || is_update {
            form.insert("reminder_at".to_string(), clean_reminder.to_string());
        }
        let req = if let Some(bid) = existing_id {
            HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/bookmarks/{bid}.json"),
                form,
                "save_bookmark",
            )
        } else {
            HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/bookmarks.json"),
                form,
                "save_bookmark",
            )
        };
        return DiscourseStepOutput::Http {
            request: req,
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "保存书签失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let parsed_id = serde_json::from_str::<Value>(resp.body.trim())
        .ok()
        .and_then(|root| {
            root.get("id")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .or_else(|| {
                    root.get("bookmark")
                        .and_then(|b| b.get("id"))
                        .and_then(Value::as_i64)
                        .filter(|&v| v > 0)
                })
        })
        .or(existing_id)
        .unwrap_or(0);
    DiscourseStepOutput::Done {
        data: json!({
            "id": parsed_id,
            "name": if clean_name.is_empty() { Value::Null } else { json!(clean_name) },
            "reminderAt": if clean_reminder.is_empty() { Value::Null } else { json!(clean_reminder) },
        }),
    }
}

fn step_delete_post_boost(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let boost_id = params.get("boostId").and_then(Value::as_i64).unwrap_or(0);
    if boost_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的短评编号"),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::delete(
                format!("{LINUX_DO_ORIGIN}/discourse-boosts/boosts/{boost_id}.json"),
                "delete_post_boost",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "删除短评失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}

fn step_delete_bookmark(
    scope: Option<&str>,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let bid = params.get("bookmarkId").and_then(Value::as_i64).unwrap_or(0);
    if bid <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的书签编号"),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::delete(
                format!("{LINUX_DO_ORIGIN}/bookmarks/{bid}.json"),
                "delete_bookmark",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "删除书签失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let _ = (scope, bid);
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}

fn step_remove_topic_bookmarks(
    scope: Option<&str>,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    if topic_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的话题编号"),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/t/{topic_id}/remove_bookmarks.json"),
                BTreeMap::new(),
                "remove_topic_bookmarks",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "取消话题收藏失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    let _ = (scope, topic_id);
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}

fn step_solution(
    params: &Value,
    http: Option<&HttpResponseInput>,
    accept: bool,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    if post_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的帖子编号"),
        };
    }
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("id".to_string(), post_id.to_string());
        let route = if accept { "accept" } else { "unaccept" };
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/solution/{route}.json"),
                form,
                if accept { "accept_solution" } else { "unaccept_solution" },
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(
        resp,
        if accept { "采纳解答失败" } else { "取消采纳失败" },
        true,
    ) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}

fn step_flag_post(params: &Value, http: Option<&HttpResponseInput>) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let flag_type_id = params.get("flagTypeId").and_then(Value::as_i64).unwrap_or(4);
    if post_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的帖子编号"),
        };
    }
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("id".to_string(), post_id.to_string());
        form.insert("post_action_type_id".to_string(), flag_type_id.to_string());
        form.insert("flag_topic".to_string(), "false".to_string());
        if let Some(msg) = params
            .get("message")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            form.insert("message".to_string(), msg.to_string());
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/post_actions.json"),
                form,
                "flag_post",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "举报提交失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}

fn step_set_topic_notification_level(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let level = params
        .get("level")
        .and_then(Value::as_i64)
        .unwrap_or(1)
        .clamp(0, 3);
    if topic_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的话题编号"),
        };
    }
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("notification_level".to_string(), level.to_string());
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/t/{topic_id}/notifications.json"),
                form,
                "set_topic_notification_level",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    if let Some(err) = DiscourseError::check_write_http_response(resp, "更新话题通知级别失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "level": level }),
    }
}
