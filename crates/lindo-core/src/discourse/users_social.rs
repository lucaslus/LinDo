use crate::discourse::error_codec::{
    decode_html_snippet, encode_url_component, is_discourse_unauthenticated,
};
use crate::discourse::feed::resolve_category_meta_fields;
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashSet};

pub fn step_users_social(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    match op {
        "fetch_pending_posts" => step_fetch_pending_posts(scope, params, http),
        "toggle_follow_user" => step_toggle_follow_user(params, http),
        "fetch_user_follow_list" => {
            step_fetch_user_follow_list(scope, params, step_state, http, http_batch)
        }
        "request_user_archive" => step_request_user_archive(http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown users_social op: {op}")),
        },
    }
}

fn step_fetch_pending_posts(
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
            error: DiscourseError::from_http(401, "", false, true, "请先登录后查看待审核帖子"),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/posts/{}/pending.json", encode_url_component(username)),
                "fetch_pending_posts",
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
                "加载待审核帖子失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(
                resp.status,
                &resp.body,
                false,
                false,
                "待审帖子响应格式无效",
            ),
        };
    };
    let items: Vec<Value> = root
        .get("pending_posts")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|obj| {
                    let id = obj.get("id").and_then(Value::as_i64).unwrap_or(0);
                    let raw_title = obj
                        .get("title")
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                        .or_else(|| {
                            obj.get("topic_title")
                                .and_then(Value::as_str)
                                .filter(|s| !s.trim().is_empty())
                        })
                        .unwrap_or_default();
                    let title = decode_html_snippet(raw_title);
                    let raw_text = obj
                        .get("raw_text")
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                        .or_else(|| {
                            obj.get("raw")
                                .and_then(Value::as_str)
                                .filter(|s| !s.trim().is_empty())
                        })
                        .or_else(|| {
                            obj.get("excerpt")
                                .and_then(Value::as_str)
                                .filter(|s| !s.trim().is_empty())
                        })
                        .unwrap_or_default()
                        .trim();
                    if id <= 0 && title.is_empty() && raw_text.is_empty() {
                        return None;
                    }
                    let cat_id = obj.get("category_id").and_then(Value::as_i64).filter(|&v| v > 0);
                    let cat_name = cat_id
                        .map(|cid| resolve_category_meta_fields(scope, cid).0)
                        .unwrap_or_default();
                    Some(json!({
                        "id": id,
                        "title": title,
                        "rawText": raw_text,
                        "categoryId": cat_id,
                        "categoryName": cat_name,
                        "topicId": obj.get("topic_id").and_then(Value::as_i64).filter(|&v| v > 0),
                        "topicUrl": obj.get("topic_url").and_then(Value::as_str),
                        "username": obj.get("username").and_then(Value::as_str).unwrap_or(username),
                        "createdAt": obj.get("created_at").and_then(Value::as_str).unwrap_or_default(),
                    }))
                })
                .collect()
        })
        .unwrap_or_default();
    DiscourseStepOutput::Done {
        data: json!({ "items": items }),
    }
}

fn step_toggle_follow_user(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let username = params
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let follow = params.get("follow").and_then(Value::as_bool).unwrap_or(true);
    if username.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("用户名不能为空"),
        };
    }
    let Some(resp) = http else {
        let url = format!("{LINUX_DO_ORIGIN}/follow/{}.json", encode_url_component(username));
        let req = if follow {
            HttpRequestSpec::put_form(url, BTreeMap::new(), "follow_user")
        } else {
            HttpRequestSpec::delete(url, "unfollow_user")
        };
        return DiscourseStepOutput::Http {
            request: req,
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
                if follow { "关注用户失败" } else { "取消关注失败" },
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(
        resp.status,
        &resp.body,
        unauth,
        if follow { "关注用户失败" } else { "取消关注失败" },
    ) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "following": follow }),
    }
}

fn extract_follow_user_array<'a>(val: &'a Value, kind: &str) -> &'a [Value] {
    if let Some(arr) = val.as_array() {
        return arr;
    }
    for key in ["users", kind, "follow"] {
        if let Some(arr) = val.get(key).and_then(Value::as_array) {
            return arr;
        }
    }
    &[]
}

fn step_fetch_user_follow_list(
    scope: Option<&str>,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    let target = params
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if target.is_empty() || target == "linuxdo_user" {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(401, "", false, true, "请先登录后查看关注列表"),
        };
    }
    let followers = params
        .get("followers")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let kind = if followers { "followers" } else { "following" };
    let explicit_my_username = params
        .get("myUsername")
        .or_else(|| params.get("viewerUsername"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "linuxdo_user");
    let include_mutual = params
        .get("includeMutual")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let my_username = explicit_my_username;
    let need_mutual = include_mutual
        && my_username.is_some_and(|me| followers || !target.eq_ignore_ascii_case(me));
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("main");

    match (stage, http, http_batch) {
        (_, None, None) => {
            let main_req = HttpRequestSpec::get(
                format!(
                    "{LINUX_DO_ORIGIN}/u/{}/follow/{kind}.json",
                    encode_url_component(target)
                ),
                "fetch_user_follow_list",
            );
            if let (true, Some(me)) = (need_mutual, my_username) {
                let mutual_req = HttpRequestSpec::get(
                    format!(
                        "{LINUX_DO_ORIGIN}/u/{}/follow/following.json",
                        encode_url_component(me)
                    ),
                    "fetch_my_following_mutual",
                );
                return DiscourseStepOutput::HttpBatch {
                    requests: vec![main_req, mutual_req],
                    next_state: json!({ "stage": "batch" }),
                };
            }
            DiscourseStepOutput::Http {
                request: main_req,
                next_state: json!({ "stage": "main" }),
            }
        }
        ("batch", _, Some(batch)) => {
            let Some(main_resp) = batch.first() else {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(500, "", false, false, "加载关注列表失败"),
                };
            };
            let unauth = main_resp.is_unauthenticated
                || is_discourse_unauthenticated(
                    main_resp.status,
                    &main_resp.body,
                    main_resp.is_challenge,
                );
            if main_resp.is_challenge || !(200..300).contains(&main_resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        main_resp.status,
                        &main_resp.body,
                        main_resp.is_challenge,
                        unauth,
                        "加载关注列表失败",
                    ),
                };
            }
            let Ok(main_val) = serde_json::from_str::<Value>(main_resp.body.trim()) else {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        main_resp.status,
                        &main_resp.body,
                        false,
                        false,
                        "关注列表数据无效",
                    ),
                };
            };
            let mut my_following = HashSet::new();
            if let Some(mutual_resp) = batch.get(1) {
                if !mutual_resp.is_challenge && (200..300).contains(&mutual_resp.status) {
                    if let Ok(mine_val) = serde_json::from_str::<Value>(mutual_resp.body.trim()) {
                        for u in extract_follow_user_array(&mine_val, "following") {
                            if let Some(name) = u
                                .get("username")
                                .and_then(Value::as_str)
                                .map(str::trim)
                                .filter(|s| !s.is_empty())
                            {
                                my_following.insert(name.to_ascii_lowercase());
                            }
                        }
                    }
                }
            }
            DiscourseStepOutput::Done {
                data: json!({
                    "users": build_follow_entries(scope, &main_val, kind, target, my_username, followers, &my_following)
                }),
            }
        }
        ("main", Some(resp), _) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载关注列表失败",
                    ),
                };
            }
            let Ok(main_val) = serde_json::from_str::<Value>(resp.body.trim()) else {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(resp.status, &resp.body, false, false, "关注列表数据无效"),
                };
            };
            if let (true, Some(me)) = (need_mutual, my_username) {
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        format!(
                            "{LINUX_DO_ORIGIN}/u/{}/follow/following.json",
                            encode_url_component(me)
                        ),
                        "fetch_my_following_mutual",
                    ),
                    next_state: json!({ "stage": "mutual", "mainPayload": main_val }),
                };
            }
            DiscourseStepOutput::Done {
                data: json!({
                    "users": build_follow_entries(scope, &main_val, kind, target, my_username, followers, &HashSet::new())
                }),
            }
        }
        (_, Some(resp), _) => {
            let main_val = step_state
                .and_then(|s| s.get("mainPayload"))
                .cloned()
                .unwrap_or(Value::Null);
            let mut my_following = HashSet::new();
            if !resp.is_challenge && (200..300).contains(&resp.status) {
                if let Ok(mine_val) = serde_json::from_str::<Value>(resp.body.trim()) {
                    for u in extract_follow_user_array(&mine_val, "following") {
                        if let Some(name) = u
                            .get("username")
                            .and_then(Value::as_str)
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                        {
                            my_following.insert(name.to_ascii_lowercase());
                        }
                    }
                }
            }
            DiscourseStepOutput::Done {
                data: json!({
                    "users": build_follow_entries(scope, &main_val, kind, target, my_username, followers, &my_following)
                }),
            }
        }
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("invalid follow list step state"),
        },
    }
}

fn build_follow_entries(
    scope: Option<&str>,
    main_val: &Value,
    kind: &str,
    target: &str,
    my_username: Option<&str>,
    followers: bool,
    my_following: &HashSet<String>,
) -> Vec<Value> {
    let viewing_own_following =
        !followers && my_username.is_some_and(|me| target.eq_ignore_ascii_case(me));
    let is_anonymous_viewer = my_username.is_none();
    extract_follow_user_array(main_val, kind)
        .iter()
        .filter_map(|u| {
            let uname = u.get("username").and_then(Value::as_str)?.trim();
            if uname.is_empty() {
                return None;
            }
            let tpl = u
                .get("avatar_template")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let _ = scope;
            let is_following = if is_anonymous_viewer {
                false
            } else {
                viewing_own_following
                    || my_following.contains(&uname.to_ascii_lowercase())
                    || u.get("is_following").and_then(Value::as_bool).unwrap_or(false)
                    || u.get("is_followed").and_then(Value::as_bool).unwrap_or(false)
            };
            let bio = decode_html_snippet(
                u.get("bio_excerpt")
                    .or_else(|| u.get("bio_raw"))
                    .and_then(Value::as_str)
                    .unwrap_or_default(),
            );
            Some(json!({
                "id": u.get("id").and_then(Value::as_i64).unwrap_or(0),
                "username": uname,
                "displayName": u.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()).unwrap_or(uname),
                "avatarTemplate": tpl,
                "animatedAvatar": u.get("animated_avatar").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                "title": u.get("title").and_then(Value::as_str).unwrap_or_default(),
                "bio": bio,
                "trustLevel": u.get("trust_level").and_then(Value::as_i64),
                "isFollowing": is_following,
            }))
        })
        .collect()
}

fn step_request_user_archive(http: Option<&HttpResponseInput>) -> DiscourseStepOutput {
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("entity".to_string(), "user_archive".to_string());
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::post_form(
                format!("{LINUX_DO_ORIGIN}/export_csv/export_entity.json"),
                form,
                "request_user_archive",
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
                "申请导出账号归档失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(
        resp.status,
        &resp.body,
        unauth,
        "申请导出账号归档失败",
    ) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}
