use crate::discourse::error_codec::{
    decode_html_snippet, encode_url_component, is_discourse_unauthenticated,
};
use crate::discourse::feed::{resolve_category_meta_fields, resolve_optional_category_meta_fields};
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};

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
        "fetch_public_user_profile" => {
            step_fetch_public_user_profile(params, step_state, http, http_batch)
        }
        "fetch_user_card" => step_fetch_user_card(params, step_state, http),
        "fetch_user_summary" => step_fetch_user_summary(params, http),
        "fetch_user_actions" => step_fetch_user_actions(scope, params, http),
        "fetch_user_bookmarks" => step_fetch_user_bookmarks(scope, params, http),
        "fetch_user_badges" => step_fetch_user_badges(params, step_state, http),
        "fetch_all_site_badges" => step_fetch_all_site_badges(params, http),
        "fetch_badge_detail" => step_fetch_badge_detail(params, http),
        "fetch_user_follow_feed" => step_fetch_user_follow_feed(scope, params, step_state, http),
        "fetch_user_preferences" => {
            step_fetch_user_preferences(params, step_state, http, http_batch)
        }
        "update_user_profile" => step_update_user_profile(params, http),
        "set_user_badge_title" => step_set_user_badge_title(params, http),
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
    if let Some(err) = DiscourseError::check_write_http_response(
        resp,
        if follow { "关注用户失败" } else { "取消关注失败" },
        true,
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

fn build_follow_list_response(
    scope: Option<&str>,
    main_val: &Value,
    kind: &str,
    target: &str,
    my_username: Option<&str>,
    followers: bool,
    my_following: &HashSet<String>,
) -> Value {
    let has_more = main_val
        .get("has_more")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let next_cursor = main_val
        .get("next_cursor")
        .and_then(|v| match v {
            Value::String(s) if !s.trim().is_empty() => Some(Value::String(s.trim().to_string())),
            Value::Number(n) => Some(Value::String(n.to_string())),
            _ => None,
        })
        .unwrap_or(Value::Null);
    json!({
        "users": build_follow_entries(scope, main_val, kind, target, my_username, followers, my_following),
        "hasMore": has_more,
        "nextCursor": next_cursor,
    })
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
    let cursor = params
        .get("beforeId")
        .or_else(|| params.get("cursor"))
        .and_then(|v| match v {
            Value::String(s) if !s.trim().is_empty() => Some(s.trim().to_string()),
            Value::Number(n) => Some(n.to_string()),
            _ => None,
        });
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
        .unwrap_or("main_v2");

    let build_v2_main_url = || {
        let base = format!(
            "{LINUX_DO_ORIGIN}/u/{}/follow/{kind}_v2.json",
            encode_url_component(target)
        );
        if let Some(ref c) = cursor {
            format!("{base}?before_id={}", encode_url_component(c))
        } else {
            base
        }
    };
    let build_legacy_main_url = || {
        format!(
            "{LINUX_DO_ORIGIN}/u/{}/follow/{kind}.json",
            encode_url_component(target)
        )
    };

    match (stage, http, http_batch) {
        (_, None, None) => {
            let main_req = HttpRequestSpec::get(build_v2_main_url(), "fetch_user_follow_list");
            if let (true, Some(me)) = (need_mutual, my_username) {
                let mutual_req = HttpRequestSpec::get(
                    format!(
                        "{LINUX_DO_ORIGIN}/u/{}/follow/following_v2.json",
                        encode_url_component(me)
                    ),
                    "fetch_my_following_mutual",
                );
                return DiscourseStepOutput::HttpBatch {
                    requests: vec![main_req, mutual_req],
                    next_state: json!({ "stage": "batch_v2" }),
                };
            }
            DiscourseStepOutput::Http {
                request: main_req,
                next_state: json!({ "stage": "main_v2" }),
            }
        }
        ("batch_v2" | "batch_legacy" | "batch", _, Some(batch)) => {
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
            if stage == "batch_v2"
                && main_resp.status == 404
                && !main_resp.is_challenge
                && !unauth
            {
                let main_req =
                    HttpRequestSpec::get(build_legacy_main_url(), "fetch_user_follow_list");
                if let Some(me) = my_username {
                    let mutual_req = HttpRequestSpec::get(
                        format!(
                            "{LINUX_DO_ORIGIN}/u/{}/follow/following.json",
                            encode_url_component(me)
                        ),
                        "fetch_my_following_mutual",
                    );
                    return DiscourseStepOutput::HttpBatch {
                        requests: vec![main_req, mutual_req],
                        next_state: json!({ "stage": "batch_legacy" }),
                    };
                }
                return DiscourseStepOutput::Http {
                    request: main_req,
                    next_state: json!({ "stage": "main_legacy" }),
                };
            }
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
                data: build_follow_list_response(
                    scope,
                    &main_val,
                    kind,
                    target,
                    my_username,
                    followers,
                    &my_following,
                ),
            }
        }
        ("main_v2" | "main_legacy" | "main", Some(resp), _) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if stage == "main_v2" && resp.status == 404 && !resp.is_challenge && !unauth {
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        build_legacy_main_url(),
                        "fetch_user_follow_list",
                    ),
                    next_state: json!({ "stage": "main_legacy" }),
                };
            }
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
                let mutual_url = if stage == "main_v2" {
                    format!(
                        "{LINUX_DO_ORIGIN}/u/{}/follow/following_v2.json",
                        encode_url_component(me)
                    )
                } else {
                    format!(
                        "{LINUX_DO_ORIGIN}/u/{}/follow/following.json",
                        encode_url_component(me)
                    )
                };
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(mutual_url, "fetch_my_following_mutual"),
                    next_state: json!({ "stage": "mutual", "mainPayload": main_val }),
                };
            }
            DiscourseStepOutput::Done {
                data: build_follow_list_response(
                    scope,
                    &main_val,
                    kind,
                    target,
                    my_username,
                    followers,
                    &HashSet::new(),
                ),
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
                data: build_follow_list_response(
                    scope,
                    &main_val,
                    kind,
                    target,
                    my_username,
                    followers,
                    &my_following,
                ),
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
                "primaryGroupName": u.get("primary_group_name").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                "flairName": u.get("flair_name").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                "flairUrl": u.get("flair_url").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                "flairBgColor": u.get("flair_bg_color").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                "flairColor": u.get("flair_color").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                "flairGroupId": u.get("flair_group_id").and_then(Value::as_i64),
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
    if let Some(err) = DiscourseError::check_write_http_response(resp, "申请导出账号归档失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}

fn parse_badge_definition_obj(
    b: &Value,
    fallback_id: Option<i64>,
    grouping_names: &HashMap<i64, String>,
) -> Option<Value> {
    let obj = b.as_object()?;
    let id = obj
        .get("id")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0)
        .or_else(|| fallback_id.filter(|&v| v > 0))?;
    let name = obj
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let badge_grouping_id = obj
        .get("badge_grouping_id")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    let badge_grouping_name = grouping_names
        .get(&badge_grouping_id)
        .cloned()
        .unwrap_or_default();
    Some(json!({
        "id": id,
        "name": name,
        "description": decode_html_snippet(obj.get("description").and_then(Value::as_str).unwrap_or_default()),
        "longDescription": decode_html_snippet(obj.get("long_description").and_then(Value::as_str).unwrap_or_default()),
        "badgeTypeId": obj.get("badge_type_id").and_then(Value::as_i64).unwrap_or(3),
        "badgeGroupingId": badge_grouping_id,
        "badgeGroupingName": badge_grouping_name,
        "icon": obj.get("icon").and_then(Value::as_str).unwrap_or_default(),
        "imageUrl": obj.get("image_url").and_then(Value::as_str).unwrap_or_default(),
        "grantCount": obj.get("grant_count").and_then(Value::as_i64).unwrap_or(0).max(0),
        "count": obj.get("count").and_then(Value::as_i64).unwrap_or(1).max(1),
        "allowTitle": obj.get("allow_title").and_then(Value::as_bool).unwrap_or(false),
        "enabled": obj.get("enabled").and_then(Value::as_bool).unwrap_or(true),
        "listable": obj.get("listable").and_then(Value::as_bool).unwrap_or(true),
        "grantedAt": obj.get("granted_at").and_then(Value::as_str).unwrap_or_default(),
        "isEarned": obj.get("has_badge").and_then(Value::as_bool).unwrap_or(false),
        "userBadgeId": 0,
        "topicId": 0,
        "topicTitle": "",
        "postNumber": 0,
    }))
}

fn parse_badge_groupings(root: &Value) -> (HashMap<i64, String>, HashMap<i64, i64>) {
    let mut names = HashMap::new();
    let mut positions = HashMap::new();
    if let Some(arr) = root.get("badge_groupings").and_then(Value::as_array) {
        for g in arr {
            if let Some(id) = g.get("id").and_then(Value::as_i64).filter(|&v| v > 0) {
                if let Some(name) = g.get("name").and_then(Value::as_str).map(str::trim) {
                    if !name.is_empty() {
                        names.insert(id, name.to_string());
                    }
                }
                if let Some(pos) = g.get("position").and_then(Value::as_i64) {
                    positions.insert(id, pos);
                }
            }
        }
    }
    (names, positions)
}

fn parse_user_badges_from_root(root: &Value, include_fallback_defs: bool) -> Vec<Value> {
    let (grouping_names, _) = parse_badge_groupings(root);
    let mut defs: HashMap<i64, Value> = HashMap::new();
    let mut def_order: Vec<i64> = Vec::new();
    if let Some(arr) = root.get("badges").and_then(Value::as_array) {
        for b in arr {
            if let Some(parsed) = parse_badge_definition_obj(b, None, &grouping_names) {
                let bid = parsed["id"].as_i64().unwrap_or(0);
                if bid > 0 {
                    if !defs.contains_key(&bid) {
                        def_order.push(bid);
                    }
                    defs.insert(bid, parsed);
                }
            }
        }
    }
    let mut topic_titles: HashMap<i64, String> = HashMap::new();
    if let Some(topics) = root.get("topics").and_then(Value::as_array) {
        for t in topics {
            if let Some(tid) = t.get("id").and_then(Value::as_i64) {
                if let Some(title) = t.get("title").and_then(Value::as_str) {
                    topic_titles.insert(tid, title.to_string());
                }
            }
        }
    }

    let mut rows: Vec<(i64, i64, i64, Value)> = Vec::new();
    let mut seen: HashSet<i64> = HashSet::new();
    if let Some(grants) = root.get("user_badges").and_then(Value::as_array) {
        for grant in grants {
            let Some(bid) = grant
                .get("badge_id")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
            else {
                continue;
            };
            if !seen.insert(bid) {
                continue;
            }
            let base = defs
                .get(&bid)
                .cloned()
                .or_else(|| parse_badge_definition_obj(grant, Some(bid), &grouping_names));
            let Some(mut item) = base else {
                continue;
            };
            let topic_id = grant.get("topic_id").and_then(Value::as_i64).unwrap_or(0);
            let topic_title = grant
                .get("topic_title")
                .and_then(Value::as_str)
                .map(ToOwned::to_owned)
                .or_else(|| topic_titles.get(&topic_id).cloned())
                .unwrap_or_default();
            let count = grant.get("count").and_then(Value::as_i64).unwrap_or(1).max(1);
            item["count"] = json!(count);
            if count > 0 {
                if item["grantCount"].as_i64().unwrap_or(0) == 0 {
                    item["grantCount"] = json!(count);
                }
            }
            item["userBadgeId"] = json!(grant.get("id").and_then(Value::as_i64).unwrap_or(0));
            item["grantedAt"] = json!(grant.get("granted_at").and_then(Value::as_str).unwrap_or_default());
            item["isEarned"] = json!(true);
            item["topicId"] = json!(topic_id);
            item["topicTitle"] = json!(topic_title);
            item["postNumber"] = json!(grant.get("post_number").and_then(Value::as_i64).unwrap_or(0));
            let group_pos = grant
                .get("grouping_position")
                .and_then(Value::as_i64)
                .unwrap_or(i64::MAX);
            let b_type = item["badgeTypeId"].as_i64().unwrap_or(3);
            rows.push((group_pos, b_type, bid, item));
        }
        rows.sort_by_key(|(gp, bt, bid, _)| (*gp, *bt, *bid));
    }

    let mut out: Vec<Value> = rows.into_iter().map(|(_, _, _, v)| v).collect();
    if include_fallback_defs {
        for bid in def_order {
            if seen.insert(bid) {
                if let Some(mut def) = defs.remove(&bid) {
                    def["isEarned"] = json!(true);
                    out.push(def);
                }
            }
        }
    }
    out
}

fn parse_featured_badges(user_root: &Value, u: &Value) -> Vec<Value> {
    let (grouping_names, _) = parse_badge_groupings(user_root);
    let mut defs: HashMap<i64, Value> = HashMap::new();
    let mut def_order: Vec<i64> = Vec::new();
    if let Some(arr) = user_root.get("badges").and_then(Value::as_array) {
        for b in arr {
            if let Some(mut parsed) = parse_badge_definition_obj(b, None, &grouping_names) {
                parsed["isEarned"] = json!(true);
                let bid = parsed["id"].as_i64().unwrap_or(0);
                if bid > 0 {
                    if !defs.contains_key(&bid) {
                        def_order.push(bid);
                    }
                    defs.insert(bid, parsed);
                }
            }
        }
    }
    let mut ub_to_bid: HashMap<i64, i64> = HashMap::new();
    if let Some(ubs) = user_root.get("user_badges").and_then(Value::as_array) {
        for ub in ubs {
            if let (Some(ub_id), Some(bid)) = (
                ub.get("id").and_then(Value::as_i64).filter(|&v| v > 0),
                ub.get("badge_id").and_then(Value::as_i64).filter(|&v| v > 0),
            ) {
                ub_to_bid.insert(ub_id, bid);
            }
        }
    }
    let mut out: Vec<Value> = Vec::new();
    let mut seen: HashSet<i64> = HashSet::new();
    if let Some(featured_ids) = u.get("featured_user_badge_ids").and_then(Value::as_array) {
        for raw_ub_id in featured_ids {
            if out.len() >= 8 {
                break;
            }
            if let Some(ub_id) = raw_ub_id.as_i64().filter(|&v| v > 0) {
                if let Some(&bid) = ub_to_bid.get(&ub_id) {
                    if seen.insert(bid) {
                        if let Some(def) = defs.get(&bid) {
                            out.push(def.clone());
                        }
                    }
                }
            }
        }
    }
    for bid in def_order {
        if out.len() >= 8 {
            break;
        }
        if seen.insert(bid) {
            if let Some(def) = defs.get(&bid) {
                out.push(def.clone());
            }
        }
    }
    out
}

fn parse_flair_json(u: &Value) -> Value {
    let url = u
        .get("flair_url")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let name = u
        .get("flair_name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let bg = u
        .get("flair_bg_color")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let fg = u
        .get("flair_color")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let group_id = u.get("flair_group_id").and_then(Value::as_i64);
    json!({
        "url": url,
        "name": name,
        "bgColorHex": bg,
        "fgColorHex": fg,
        "groupId": group_id,
    })
}

fn parse_user_summary_fields(summary_root: Option<&Value>) -> Value {
    let us = summary_root.and_then(|r| r.get("user_summary"));
    let reported_days = us
        .and_then(|o| o.get("days_visited"))
        .and_then(Value::as_i64)
        .filter(|&v| v >= 0);
    json!({
        "reportedDaysVisited": reported_days,
        "daysVisited": reported_days.unwrap_or(0),
        "timeReadSeconds": us.and_then(|o| o.get("time_read")).and_then(Value::as_i64).unwrap_or(0).max(0),
        "recentTimeReadSeconds": us.and_then(|o| o.get("recent_time_read")).and_then(Value::as_i64).unwrap_or(0).max(0),
        "topicsEntered": us.and_then(|o| o.get("topics_entered")).and_then(Value::as_i64).unwrap_or(0).max(0),
        "postsReadCount": us.and_then(|o| o.get("posts_read_count")).and_then(Value::as_i64).unwrap_or(0).max(0),
        "likesReceived": us.and_then(|o| o.get("likes_received")).and_then(Value::as_i64).unwrap_or(0).max(0),
        "likesGiven": us.and_then(|o| o.get("likes_given")).and_then(Value::as_i64).unwrap_or(0).max(0),
        "topicCount": us.and_then(|o| o.get("topic_count")).and_then(Value::as_i64).unwrap_or(0).max(0),
        "postCount": us.and_then(|o| o.get("post_count")).and_then(Value::as_i64).unwrap_or(0).max(0),
        "solvedCount": us.and_then(|o| o.get("solved_count")).and_then(Value::as_i64).unwrap_or(0).max(0),
    })
}

fn parse_future_restriction_iso(raw: Option<&str>) -> (String, bool, bool) {
    let Some(clean) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return (String::new(), false, false);
    };
    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(clean) {
        let utc_dt = dt.with_timezone(&chrono::Utc);
        let now = chrono::Utc::now();
        if utc_dt > now {
            let permanent = chrono::Datelike::year(&utc_dt) >= 2099
                || (utc_dt - now).num_days() >= 3650;
            return (clean.to_string(), true, permanent);
        }
        return (clean.to_string(), false, false);
    }
    // Char-boundary-safe fallback for `YYYY-MM-DD...` timestamps without RFC3339 offset
    if let Some(date_prefix) = clean.get(..10) {
        if let Ok(naive_date) = chrono::NaiveDate::parse_from_str(date_prefix, "%Y-%m-%d") {
            let today = chrono::Utc::now().date_naive();
            if naive_date > today {
                let permanent = chrono::Datelike::year(&naive_date) >= 2099
                    || (naive_date - today).num_days() >= 3650;
                return (clean.to_string(), true, permanent);
            }
            return (clean.to_string(), false, false);
        }
    }
    if let Some(year_prefix) = clean.get(..4) {
        if let Ok(year) = year_prefix.parse::<i32>() {
            let cur_year = chrono::Datelike::year(&chrono::Utc::now());
            if year > cur_year {
                return (clean.to_string(), true, year >= 2099 || (year - cur_year) >= 10);
            }
        }
    }
    (clean.to_string(), false, false)
}

fn build_public_user_profile_dto(
    clean_username: &str,
    user_root: &Value,
    summary_root: Option<&Value>,
    following_checked: Option<bool>,
) -> Result<Value, DiscourseError> {
    let Some(u) = user_root.get("user").filter(|v| v.is_object()) else {
        return Err(DiscourseError::from_http(
            404,
            "",
            false,
            false,
            "未能读取该用户的公开资料",
        ));
    };
    let resolved_username = u
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(clean_username);
    let display_name = u
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(resolved_username);
    let website_url = u
        .get("website")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let website_name = u
        .get("website_name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(website_url);
    let bio_html = u
        .get("bio_excerpt")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| {
            u.get("bio_cooked")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
        })
        .unwrap_or_default();
    let bio_text = decode_html_snippet(
        u.get("bio_excerpt")
            .and_then(Value::as_str)
            .filter(|s| !s.trim().is_empty())
            .or_else(|| u.get("bio_raw").and_then(Value::as_str))
            .unwrap_or_default(),
    );
    let status = u.get("status").and_then(Value::as_object).and_then(|st| {
        let emoji = st
            .get("emoji")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let desc = st
            .get("description")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        if emoji.is_some() || desc.is_some() {
            Some(json!({ "emoji": emoji, "description": desc }))
        } else {
            None
        }
    });

    let featured_badges = parse_featured_badges(user_root, u);
    let mut merged_badges: Vec<Value> = Vec::new();
    let mut seen_badge_ids: HashSet<i64> = HashSet::new();
    for b in parse_user_badges_from_root(user_root, true)
        .into_iter()
        .chain(
            summary_root
                .map(|sr| parse_user_badges_from_root(sr, true))
                .unwrap_or_default(),
        )
    {
        let bid = b["id"].as_i64().unwrap_or(0);
        if bid > 0 && seen_badge_ids.insert(bid) {
            merged_badges.push(b);
        }
    }

    let summary_stats = parse_user_summary_fields(summary_root);
    let solved_count = summary_stats["solvedCount"]
        .as_i64()
        .filter(|&v| v > 0)
        .or_else(|| u.get("solved_count").and_then(Value::as_i64))
        .unwrap_or(0);
    let is_followed_hint = u
        .get("is_followed")
        .and_then(Value::as_bool)
        .or_else(|| u.get("following").and_then(Value::as_bool));
    let is_following = is_followed_hint.or(following_checked).unwrap_or(false);
    let raw_badge_count = u.get("badge_count").and_then(Value::as_i64).unwrap_or(0);
    let (suspended_till, is_suspended, is_permanently_suspended) =
        parse_future_restriction_iso(u.get("suspended_till").and_then(Value::as_str));
    let suspended_at = u
        .get("suspended_at")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let suspend_reason = u
        .get("suspend_reason")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let (silenced_till, is_silenced, is_permanently_silenced) =
        parse_future_restriction_iso(u.get("silenced_till").and_then(Value::as_str));
    let silence_reason = u
        .get("silence_reason")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let profile_hidden = u
        .get("profile_hidden")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let inactive = u.get("active").and_then(Value::as_bool) == Some(false);

    let mut out = json!({
        "id": u.get("id").and_then(Value::as_i64).unwrap_or(0),
        "username": resolved_username,
        "displayName": display_name,
        "rawName": u.get("name").and_then(Value::as_str).unwrap_or_default(),
        "avatarTemplate": u.get("avatar_template").and_then(Value::as_str).unwrap_or_default(),
        "animatedAvatar": u.get("animated_avatar").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "trustLevel": u.get("trust_level").and_then(Value::as_i64),
        "title": u.get("title").and_then(Value::as_str).unwrap_or_default().trim(),
        "bioExcerptHtml": bio_html,
        "bioExcerptText": bio_text,
        "primaryGroupName": u.get("primary_group_name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
        "admin": u.get("admin").and_then(Value::as_bool).unwrap_or(false),
        "moderator": u.get("moderator").and_then(Value::as_bool).unwrap_or(false),
        "flair": parse_flair_json(u),
        "status": status,
        "createdAt": u.get("created_at").and_then(Value::as_str).unwrap_or_default(),
        "lastSeenAt": u.get("last_seen_at").and_then(Value::as_str).filter(|s| !s.trim().is_empty())
            .or_else(|| u.get("last_posted_at").and_then(Value::as_str)).unwrap_or_default(),
        "location": u.get("location").and_then(Value::as_str).unwrap_or_default().trim(),
        "websiteName": website_name,
        "websiteUrl": website_url,
        "solvedCount": solved_count,
        "reportedDaysVisited": summary_stats["reportedDaysVisited"],
        "daysVisited": summary_stats["daysVisited"],
        "timeReadSeconds": summary_stats["timeReadSeconds"],
        "recentTimeReadSeconds": summary_stats["recentTimeReadSeconds"],
        "topicsEntered": summary_stats["topicsEntered"],
        "postsReadCount": summary_stats["postsReadCount"],
        "likesReceived": summary_stats["likesReceived"],
        "likesGiven": summary_stats["likesGiven"],
        "topicCount": summary_stats["topicCount"],
        "postCount": summary_stats["postCount"],
        "badgeCount": raw_badge_count.max(merged_badges.len() as i64),
        "rawBadgeCount": raw_badge_count,
        "badges": merged_badges,
        "featuredBadges": featured_badges,
        "canFollow": !is_suspended && u.get("can_follow").and_then(Value::as_bool).unwrap_or(true),
        "canChatUser": !is_suspended && u.get("can_chat_user").and_then(Value::as_bool).unwrap_or(true),
        "isFollowedHint": is_followed_hint,
        "isFollowing": is_following,
    });
    if let Some(obj) = out.as_object_mut() {
        obj.insert("isSuspended".to_string(), json!(is_suspended));
        obj.insert("isPermanentlySuspended".to_string(), json!(is_permanently_suspended));
        obj.insert("suspendedAt".to_string(), json!(suspended_at));
        obj.insert("suspendedTill".to_string(), json!(suspended_till));
        obj.insert("suspendReason".to_string(), json!(suspend_reason));
        obj.insert("isSilenced".to_string(), json!(is_silenced));
        obj.insert("isPermanentlySilenced".to_string(), json!(is_permanently_silenced));
        obj.insert("silencedTill".to_string(), json!(silenced_till));
        obj.insert("silenceReason".to_string(), json!(silence_reason));
        obj.insert("profileHidden".to_string(), json!(profile_hidden));
        obj.insert("inactive".to_string(), json!(inactive));
    }
    Ok(out)
}

fn step_fetch_public_user_profile(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    let clean = params
        .get("username")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_start_matches(['@', '＠']).trim())
        .unwrap_or_default();
    if clean.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("用户名不能为空"),
        };
    }
    let fallback_card = params
        .get("fallbackCardOnError")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let include_summary = params
        .get("includeSummary")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("batch");

    if http.is_none() && http_batch.is_none() {
        let encoded = encode_url_component(clean);
        let user_req = HttpRequestSpec::get(
            format!("{LINUX_DO_ORIGIN}/u/{encoded}.json"),
            "fetch_public_user_profile",
        );
        let mut reqs = vec![user_req];
        let mut summary_idx: Option<usize> = None;
        if include_summary {
            summary_idx = Some(reqs.len());
            reqs.push(HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/u/{encoded}/summary.json"),
                "fetch_public_user_summary",
            ));
        }
        if reqs.len() == 1 {
            return DiscourseStepOutput::Http {
                request: reqs.remove(0),
                next_state: json!({
                    "stage": "primary",
                    "summaryIdx": Value::Null,
                }),
            };
        }
        return DiscourseStepOutput::HttpBatch {
            requests: reqs,
            next_state: json!({
                "stage": "batch",
                "summaryIdx": summary_idx,
            }),
        };
    }

    if stage == "card_fallback" {
        let Some(resp) = http else {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("missing card fallback response"),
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
                    "未能读取该用户的公开资料",
                ),
            };
        }
        let Ok(user_root) = serde_json::from_str::<Value>(resp.body.trim()) else {
            let mut err = DiscourseError::from_http(
                resp.status,
                &resp.body,
                false,
                false,
                "未能读取该用户的公开资料",
            );
            err.code = "invalid_payload".to_string();
            return DiscourseStepOutput::Error { error: err };
        };
        let summary_root = step_state.and_then(|s| s.get("summaryRoot")).filter(|v| !v.is_null());
        return match build_public_user_profile_dto(clean, &user_root, summary_root, None) {
            Ok(data) => DiscourseStepOutput::Done { data },
            Err(error) => DiscourseStepOutput::Error { error },
        };
    }

    let (user_resp, summary_resp) = match (http, http_batch) {
        (_, Some(batch)) => {
            let s_idx = step_state
                .and_then(|s| s.get("summaryIdx"))
                .and_then(Value::as_u64)
                .map(|v| v as usize);
            (batch.first(), s_idx.and_then(|i| batch.get(i)))
        }
        (Some(r), _) => (Some(r), None),
        _ => (None, None),
    };
    let Some(user_resp) = user_resp else {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(500, "", false, false, "加载用户资料失败"),
        };
    };

    let summary_root = summary_resp.and_then(|r| {
        if !r.is_challenge && (200..300).contains(&r.status) {
            serde_json::from_str::<Value>(r.body.trim()).ok()
        } else {
            None
        }
    });

    let unauth = user_resp.is_unauthenticated
        || is_discourse_unauthenticated(
            user_resp.status,
            &user_resp.body,
            user_resp.is_challenge,
        );
    if user_resp.is_challenge || !(200..300).contains(&user_resp.status) {
        if fallback_card
            && !user_resp.is_challenge
            && user_resp.status != 429
            && !unauth
            && user_resp.status != 401
        {
            return DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(
                    format!("{LINUX_DO_ORIGIN}/u/{}/card.json", encode_url_component(clean)),
                    "fetch_public_user_card_fallback",
                ),
                next_state: json!({
                    "stage": "card_fallback",
                    "summaryRoot": summary_root,
                }),
            };
        }
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(
                user_resp.status,
                &user_resp.body,
                user_resp.is_challenge,
                unauth,
                "未能读取该用户的公开资料",
            ),
        };
    }

    let Ok(user_root) = serde_json::from_str::<Value>(user_resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            user_resp.status,
            &user_resp.body,
            false,
            false,
            "未能读取该用户的公开资料",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    match build_public_user_profile_dto(clean, &user_root, summary_root.as_ref(), None) {
        Ok(data) => DiscourseStepOutput::Done { data },
        Err(error) => DiscourseStepOutput::Error { error },
    }
}

fn step_fetch_user_card(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let clean = params
        .get("username")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_start_matches(['@', '＠']).trim())
        .unwrap_or_default();
    if clean.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("用户名不能为空"),
        };
    }
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let fallback_profile_on_404 = params
        .get("fallbackToProfileOn404")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let fallback_profile_on_error = params
        .get("fallbackToProfileOnError")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("card");

    match (stage, http) {
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/u/{}/card.json", encode_url_component(clean)),
                "fetch_user_card",
            )
            .with_background(background),
            next_state: json!({ "stage": "card" }),
        },
        ("card", Some(resp))
            if !resp.is_challenge
                && resp.status != 429
                && ((fallback_profile_on_404 && resp.status == 404)
                    || (fallback_profile_on_error && !(200..300).contains(&resp.status))) =>
        {
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(
                    format!("{LINUX_DO_ORIGIN}/u/{}.json", encode_url_component(clean)),
                    "fetch_user_card_profile_fallback",
                )
                .with_background(background),
                next_state: json!({ "stage": "profile" }),
            }
        }
        (_, Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载用户名片失败",
                    ),
                };
            }
            let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "用户名片响应格式无效",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            let u = root.get("user");
            DiscourseStepOutput::Done {
                data: json!({
                    "avatarTemplate": u.and_then(|o| o.get("avatar_template")).and_then(Value::as_str).unwrap_or_default(),
                    "animatedAvatar": u.and_then(|o| o.get("animated_avatar")).and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                    "primaryGroupName": u.and_then(|o| o.get("primary_group_name")).and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                    "flair": u.map(parse_flair_json),
                    "rawRoot": root,
                }),
            }
        }
    }
}

fn step_fetch_user_summary(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let clean = params
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if clean.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("缺少用户名"),
        };
    }
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/u/{}/summary.json", encode_url_component(clean)),
                "fetch_user_summary",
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
                "加载用户成长统计失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "无法解析成长统计数据",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    if root.get("user_summary").and_then(Value::as_object).is_none() {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "无法解析成长统计数据",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    let mut data = parse_user_summary_fields(Some(&root));
    data["badges"] = json!(parse_user_badges_from_root(&root, false));
    DiscourseStepOutput::Done { data }
}

fn step_fetch_user_actions(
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
            error: DiscourseError::from_http(401, "", false, true, "请先登录后查看用户动态"),
        };
    }
    let offset = params
        .get("offset")
        .and_then(Value::as_i64)
        .unwrap_or(0)
        .max(0);
    let filter = params
        .get("filter")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);

    let Some(resp) = http else {
        let mut url = format!(
            "{LINUX_DO_ORIGIN}/user_actions.json?offset={offset}&username={}",
            encode_url_component(username)
        );
        if let Some(f) = filter {
            url.push_str(&format!("&filter={}", encode_url_component(f)));
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_user_actions").with_background(background),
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
                "加载用户动态失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "用户动态响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(arr) = root.get("user_actions").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "用户动态响应缺少 user_actions",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let items: Vec<Value> = arr
        .iter()
        .filter_map(|obj| {
            let tid = obj.get("topic_id").and_then(Value::as_i64).filter(|&v| v > 0)?;
            let post_num = obj
                .get("post_number")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .unwrap_or(1);
            let post_id = obj
                .get("post_id")
                .and_then(Value::as_i64)
                .unwrap_or(tid * 10);
            let title = obj
                .get("title")
                .and_then(Value::as_str)
                .map(decode_html_snippet)
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| format!("话题 #{tid}"));
            let raw_excerpt = obj
                .get("excerpt")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let excerpt = decode_html_snippet(raw_excerpt);
            let cat_id = obj.get("category_id").and_then(Value::as_i64).filter(|&v| v > 0);
            let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);
            let actor = obj
                .get("acting_username")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
                .or_else(|| obj.get("username").and_then(Value::as_str).filter(|s| !s.trim().is_empty()))
                .unwrap_or(username);
            let avatar_tpl = obj
                .get("acting_avatar_template")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
                .or_else(|| obj.get("avatar_template").and_then(Value::as_str))
                .unwrap_or_default();
            Some(json!({
                "id": post_id,
                "topicId": tid,
                "postNumber": post_num,
                "title": title,
                "slug": obj.get("slug").and_then(Value::as_str).unwrap_or_default(),
                "excerpt": excerpt,
                "excerptHtml": raw_excerpt,
                "actionType": obj.get("action_type").and_then(Value::as_i64).unwrap_or(5),
                "createdAt": obj.get("created_at").and_then(Value::as_str).unwrap_or_default(),
                "categoryId": cat_id,
                "categoryName": cat_name,
                "categoryColorHex": cat_color,
                "username": actor,
                "actingUsername": obj.get("acting_username").and_then(Value::as_str),
                "targetUsername": obj.get("target_username").and_then(Value::as_str),
                "avatarTemplate": avatar_tpl,
                "actingAvatarTemplate": obj.get("acting_avatar_template").and_then(Value::as_str),
            }))
        })
        .collect();
    DiscourseStepOutput::Done {
        data: json!({
            "items": items,
        }),
    }
}

fn step_fetch_user_bookmarks(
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
            error: DiscourseError::from_http(401, "", false, true, "请先登录后查看收藏书签"),
        };
    }
    let page = params
        .get("page")
        .and_then(Value::as_i64)
        .unwrap_or(0)
        .max(0);
    let omit_page_zero = params
        .get("omitPageZero")
        .and_then(Value::as_bool)
        .unwrap_or(true);

    let Some(resp) = http else {
        let mut url = format!(
            "{LINUX_DO_ORIGIN}/u/{}/bookmarks.json",
            encode_url_component(username)
        );
        if page > 0 || !omit_page_zero {
            url.push_str(&format!("?page={page}"));
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_user_bookmarks"),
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
                "加载书签列表失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "书签响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let list_obj = root
        .get("user_bookmark_list")
        .filter(|v| v.is_object())
        .unwrap_or(&root);
    let Some(raw_arr) = list_obj
        .get("bookmarks")
        .and_then(Value::as_array)
        .or_else(|| root.get("bookmarks").and_then(Value::as_array))
    else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "书签响应缺少 bookmarks",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let more_url = list_obj
        .get("more_bookmarks_url")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let has_more = !more_url.is_empty() && !raw_arr.is_empty();
    let items: Vec<Value> = raw_arr
        .iter()
        .filter_map(|obj| {
            let id = obj.get("id").and_then(Value::as_i64).unwrap_or(0);
            let b_type = obj
                .get("bookmarkable_type")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or("Topic");
            let b_id = obj.get("bookmarkable_id").and_then(Value::as_i64);
            let tid = obj
                .get("topic_id")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .or_else(|| {
                    if b_type.eq_ignore_ascii_case("Topic") {
                        b_id.filter(|&v| v > 0)
                    } else {
                        None
                    }
                })
                .unwrap_or(0);
            let post_num = obj
                .get("linked_post_number")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .or_else(|| obj.get("post_number").and_then(Value::as_i64).filter(|&v| v > 0))
                .unwrap_or(1);
            let title = obj
                .get("title")
                .and_then(Value::as_str)
                .map(decode_html_snippet)
                .filter(|s| !s.is_empty())
                .or_else(|| {
                    obj.get("fancy_title")
                        .and_then(Value::as_str)
                        .map(decode_html_snippet)
                        .filter(|s| !s.is_empty())
                })
                .unwrap_or_else(|| if tid > 0 { format!("话题 #{tid}") } else { String::new() });
            let raw_excerpt = obj
                .get("excerpt")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let excerpt = decode_html_snippet(raw_excerpt);
            let cat_id = obj.get("category_id").and_then(Value::as_i64).filter(|&v| v > 0);
            let (cat_name, _, _) = resolve_optional_category_meta_fields(scope, cat_id);
            let u = obj.get("user");
            Some(json!({
                "id": id,
                "topicId": tid,
                "postNumber": post_num,
                "linkedPostNumber": obj.get("linked_post_number").and_then(Value::as_i64),
                "title": title,
                "fancyTitle": obj.get("fancy_title").and_then(Value::as_str),
                "excerpt": excerpt,
                "excerptHtml": raw_excerpt,
                "createdAt": obj.get("created_at").and_then(Value::as_str).unwrap_or_default(),
                "updatedAt": obj.get("updated_at").and_then(Value::as_str).unwrap_or_default(),
                "categoryId": cat_id,
                "categoryName": cat_name,
                "name": obj.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
                "reminderAt": obj.get("reminder_at").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
                "pinned": obj.get("pinned").and_then(Value::as_bool).unwrap_or(false),
                "tags": crate::discourse::feed::parse_tags_array(obj.get("tags")),
                "bookmarkableId": b_id,
                "bookmarkableType": b_type,
                "username": u.and_then(|o| o.get("username")).and_then(Value::as_str).unwrap_or_default(),
                "avatarTemplate": u.and_then(|o| o.get("avatar_template")).and_then(Value::as_str).unwrap_or_default(),
            }))
        })
        .collect();
    DiscourseStepOutput::Done {
        data: json!({
            "bookmarks": items,
            "hasMore": has_more,
        }),
    }
}

fn step_fetch_user_badges(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let clean = params
        .get("username")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_start_matches(['@', '＠']).trim())
        .unwrap_or_default();
    if clean.is_empty() {
        return DiscourseStepOutput::Done {
            data: json!({ "badges": [], "rawBadges": [] }),
        };
    }
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let allow_fallback = params
        .get("allowUnderscoreFallback")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("primary");

    match (stage, http) {
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!(
                    "{LINUX_DO_ORIGIN}/user-badges/{}.json?grouped=true",
                    encode_url_component(clean)
                ),
                "fetch_user_badges",
            )
            .with_background(background),
            next_state: json!({ "stage": "primary" }),
        },
        ("primary", Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || resp.status == 429 || unauth || resp.status == 401 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载用户徽章失败",
                    ),
                };
            }
            if !(200..300).contains(&resp.status) {
                if allow_fallback {
                    return DiscourseStepOutput::Http {
                        request: HttpRequestSpec::get(
                            format!(
                                "{LINUX_DO_ORIGIN}/user_badges.json?username={}&grouped=true",
                                encode_url_component(clean)
                            ),
                            "fetch_user_badges_fallback",
                        )
                        .with_background(background),
                        next_state: json!({ "stage": "fallback" }),
                    };
                }
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        false,
                        false,
                        "加载用户徽章失败",
                    ),
                };
            }
            finish_user_badges_response(resp)
        }
        (_, Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载用户徽章失败",
                    ),
                };
            }
            finish_user_badges_response(resp)
        }
    }
}

fn finish_user_badges_response(resp: &HttpResponseInput) -> DiscourseStepOutput {
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "用户徽章响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    if root.get("user_badges").and_then(Value::as_array).is_none()
        && root.get("badges").and_then(Value::as_array).is_none()
    {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "用户徽章响应缺少 user_badges",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    let badges = parse_user_badges_from_root(&root, false);
    let raw_defs = root.get("badges").cloned().unwrap_or_else(|| json!([]));
    let raw_grants = root.get("user_badges").cloned().unwrap_or_else(|| json!([]));
    DiscourseStepOutput::Done {
        data: json!({
            "badges": badges,
            "rawBadges": raw_defs,
            "rawUserBadges": raw_grants,
        }),
    }
}

fn step_fetch_all_site_badges(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let filter_listable = params
        .get("filterListableEnabled")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/badges.json"),
                "fetch_all_site_badges",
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
                "加载社区徽章图鉴失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "社区徽章响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(raw_arr) = root.get("badges").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "社区徽章响应缺少 badges",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let (grouping_names, grouping_positions) = parse_badge_groupings(&root);
    let mut seen: HashSet<i64> = HashSet::new();
    let mut rows: Vec<(i64, Value)> = Vec::new();
    for item in raw_arr {
        if filter_listable {
            if item.get("listable").and_then(Value::as_bool) == Some(false)
                || item.get("enabled").and_then(Value::as_bool) == Some(false)
            {
                continue;
            }
        }
        if let Some(mut parsed) = parse_badge_definition_obj(item, None, &grouping_names) {
            let bid = parsed["id"].as_i64().unwrap_or(0);
            if bid > 0 && seen.insert(bid) {
                parsed["isEarned"] = json!(false);
                let gid = parsed["badgeGroupingId"].as_i64().unwrap_or(0);
                let pos = grouping_positions.get(&gid).copied().unwrap_or(i64::MAX);
                rows.push((pos, parsed));
            }
        }
    }
    rows.sort_by_key(|(pos, _)| *pos);
    let badges: Vec<Value> = rows.into_iter().map(|(_, v)| v).collect();
    DiscourseStepOutput::Done {
        data: json!({
            "badges": badges,
            "rawBadges": raw_arr,
        }),
    }
}

fn step_fetch_badge_detail(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let badge_id = params.get("badgeId").and_then(Value::as_i64).unwrap_or(0);
    if badge_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效徽章编号"),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/badges/{badge_id}.json"),
                "fetch_badge_detail",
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
                "加载徽章详情失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "徽章详情响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let (grouping_names, _) = parse_badge_groupings(&root);
    let raw = root
        .get("badge")
        .or_else(|| root.get("badges").and_then(|a| a.get(0)))
        .unwrap_or(&root);
    let badge = parse_badge_definition_obj(raw, Some(badge_id), &grouping_names);
    DiscourseStepOutput::Done {
        data: json!({
            "badge": badge,
            "rawBadge": raw,
        }),
    }
}

fn parse_follow_feed_items(scope: Option<&str>, posts_arr: &[Value]) -> Vec<Value> {
    posts_arr
        .iter()
        .filter_map(|obj| {
            let topic_obj = obj.get("topic");
            let tid = obj
                .get("topic_id")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .or_else(|| {
                    topic_obj
                        .and_then(|t| t.get("id"))
                        .and_then(Value::as_i64)
                        .filter(|&v| v > 0)
                })?;
            let post_num = obj
                .get("post_number")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .unwrap_or(1);
            let raw_title = obj
                .get("title")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
                .or_else(|| {
                    topic_obj
                        .and_then(|t| t.get("title"))
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                })
                .or_else(|| {
                    topic_obj
                        .and_then(|t| t.get("fancy_title"))
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                });
            let title = raw_title
                .map(decode_html_snippet)
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| format!("话题 #{tid}"));
            let excerpt = decode_html_snippet(
                obj.get("excerpt")
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
                    .or_else(|| obj.get("cooked").and_then(Value::as_str))
                    .unwrap_or_default(),
            );
            let user_obj = obj.get("user");
            let username = user_obj
                .and_then(|u| u.get("username"))
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
                .or_else(|| obj.get("username").and_then(Value::as_str).filter(|s| !s.trim().is_empty()))
                .unwrap_or_default();
            let display_name = user_obj
                .and_then(|u| u.get("name"))
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or(username);
            let avatar_tpl = user_obj
                .and_then(|u| u.get("avatar_template"))
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
                .or_else(|| obj.get("avatar_template").and_then(Value::as_str))
                .unwrap_or_default();
            let cat_id = obj
                .get("category_id")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .or_else(|| {
                    topic_obj
                        .and_then(|t| t.get("category_id"))
                        .and_then(Value::as_i64)
                        .filter(|&v| v > 0)
                });
            let (cat_name, _, _) = resolve_optional_category_meta_fields(scope, cat_id);
            Some(json!({
                "id": obj.get("id").and_then(Value::as_i64).unwrap_or(tid),
                "topicId": tid,
                "postNumber": post_num,
                "title": title,
                "excerpt": excerpt,
                "categoryId": cat_id,
                "categoryName": cat_name,
                "createdAt": obj.get("created_at").and_then(Value::as_str).unwrap_or_default(),
                "username": username,
                "displayName": display_name,
                "avatarTemplate": avatar_tpl,
            }))
        })
        .collect()
}

fn step_fetch_user_follow_feed(
    scope: Option<&str>,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let target = params
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if target.is_empty() || target == "linuxdo_user" {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(401, "", false, true, "请先登录后查看关注动态"),
        };
    }
    let page = params
        .get("page")
        .and_then(Value::as_i64)
        .unwrap_or(0)
        .max(0);
    let limit = params
        .get("limit")
        .and_then(Value::as_i64)
        .unwrap_or(30)
        .clamp(1, 50);
    let created_before = params
        .get("createdBefore")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let skip_primary = params
        .get("skipPrimaryPostsEndpoint")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or(if skip_primary { "legacy" } else { "posts" });
    let encoded = encode_url_component(target);

    match (stage, http) {
        ("legacy", None) => {
            let mut url = format!("{LINUX_DO_ORIGIN}/u/{encoded}/follow/feed.json");
            if page > 0 {
                url.push_str(&format!("?offset={}", page * 20));
            }
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(url, "fetch_user_follow_feed_legacy"),
                next_state: json!({ "stage": "legacy" }),
            }
        }
        (_, None) => {
            let mut url = format!("{LINUX_DO_ORIGIN}/follow/posts/{encoded}.json?limit={limit}");
            if let Some(cb) = created_before {
                url.push_str(&format!("&created_before={}", encode_url_component(cb)));
            }
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(url, "fetch_user_follow_feed"),
                next_state: json!({ "stage": "posts" }),
            }
        }
        ("posts", Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge
                || resp.status == 429
                || unauth
                || resp.status == 401
                || resp.status == 403
                || (500..600).contains(&resp.status)
            {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载关注动态失败",
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                if let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) {
                    if let Some(posts_arr) = root
                        .get("posts")
                        .and_then(Value::as_array)
                        .or_else(|| root.get("feed").and_then(Value::as_array))
                    {
                        let has_more = root
                            .get("extras")
                            .and_then(|e| e.get("has_more"))
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                        let next_cursor = posts_arr
                            .last()
                            .and_then(|p| p.get("created_at"))
                            .and_then(Value::as_str)
                            .map(str::trim)
                            .filter(|s| !s.is_empty());
                        let items = parse_follow_feed_items(scope, posts_arr);
                        return DiscourseStepOutput::Done {
                            data: json!({
                                "items": items,
                                "hasMore": has_more && next_cursor.is_some(),
                                "nextCursor": if has_more { next_cursor } else { None },
                            }),
                        };
                    }
                }
            }
            let mut url = format!("{LINUX_DO_ORIGIN}/u/{encoded}/follow/feed.json");
            if page > 0 {
                url.push_str(&format!("?offset={}", page * 20));
            }
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(url, "fetch_user_follow_feed_legacy"),
                next_state: json!({ "stage": "legacy" }),
            }
        }
        (_, Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载关注动态失败",
                    ),
                };
            }
            let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "关注动态响应格式无效",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            let posts_arr = root
                .get("posts")
                .and_then(Value::as_array)
                .or_else(|| root.get("user_actions").and_then(Value::as_array))
                .or_else(|| root.get("feed").and_then(Value::as_array))
                .map(Vec::as_slice)
                .unwrap_or(&[]);
            let items = parse_follow_feed_items(scope, posts_arr);
            DiscourseStepOutput::Done {
                data: json!({
                    "items": items,
                    "hasMore": false,
                    "nextCursor": Value::Null,
                }),
            }
        }
    }
}

fn step_fetch_user_preferences(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    _http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    let target = params
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if target.is_empty() || target == "linuxdo_user" {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(401, "", false, true, "请先登录后查看账号设置"),
        };
    }
    let include_badges_endpoint = params
        .get("includeBadgeTitlesEndpoint")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("user");

    let (root, badges_resp): (Value, Option<&HttpResponseInput>) = match (stage, http) {
        (_, None) => {
            let encoded = encode_url_component(target);
            return DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(
                    format!("{LINUX_DO_ORIGIN}/u/{encoded}.json"),
                    "fetch_user_preferences",
                ),
                next_state: json!({ "stage": "user" }),
            };
        }
        ("user", Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载账号设置失败",
                    ),
                };
            }
            let Ok(parsed_root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "当前账号资料不可用",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            let Some(u) = parsed_root.get("user").filter(|v| v.is_object()) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "当前账号资料不可用",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            let returned_user = u
                .get("username")
                .and_then(Value::as_str)
                .map(str::trim)
                .unwrap_or_default();
            if !returned_user.eq_ignore_ascii_case(target) {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "当前账号资料不可用",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            }
            if include_badges_endpoint {
                let encoded = encode_url_component(target);
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        format!("{LINUX_DO_ORIGIN}/user-badges/{encoded}.json?grouped=true"),
                        "fetch_user_preferences_badge_titles",
                    )
                    .with_background(true),
                    next_state: json!({ "stage": "badges", "userRoot": parsed_root }),
                };
            }
            (parsed_root, None)
        }
        ("badges", Some(resp)) => {
            let Some(saved_root) = step_state.and_then(|s| s.get("userRoot")).cloned() else {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(500, "", false, false, "加载账号设置失败"),
                };
            };
            (saved_root, Some(resp))
        }
        _ => {
            return DiscourseStepOutput::Error {
                error: DiscourseError::from_http(500, "", false, false, "加载账号设置失败"),
            };
        }
    };
    let Some(u) = root.get("user").filter(|v| v.is_object()) else {
        let mut err = DiscourseError::from_http(200, "", false, false, "当前账号资料不可用");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let returned_user = u
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();

    let u_opt = u.get("user_option");
    let mut titles: Vec<String> = Vec::new();
    let mut seen_titles: HashSet<String> = HashSet::new();
    let mut push_title = |s: &str| {
        let t = s.trim();
        if !t.is_empty() && seen_titles.insert(t.to_string()) {
            titles.push(t.to_string());
        }
    };
    if let Some(br) = badges_resp {
        if !br.is_challenge && (200..300).contains(&br.status) {
            if let Ok(b_root) = serde_json::from_str::<Value>(br.body.trim()) {
                for b in parse_user_badges_from_root(&b_root, true) {
                    if b.get("allowTitle").and_then(Value::as_bool) == Some(true) {
                        if let Some(name) = b.get("name").and_then(Value::as_str) {
                            push_title(name);
                        }
                    }
                }
            }
        }
    }
    for b in parse_user_badges_from_root(&root, true) {
        if b.get("allowTitle").and_then(Value::as_bool) == Some(true) {
            if let Some(name) = b.get("name").and_then(Value::as_str) {
                push_title(name);
            }
        }
    }
    if let Some(groups) = u.get("groups").and_then(Value::as_array) {
        for g in groups {
            if let Some(gt) = g.get("title").and_then(Value::as_str) {
                push_title(gt);
            }
        }
    }
    let current_title = u
        .get("title")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    push_title(current_title);

    let active_device_count = u
        .get("user_auth_tokens")
        .and_then(Value::as_array)
        .map(|a| a.len() as i64);
    let associated_accounts: Vec<String> = u
        .get("associated_accounts")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|acc| {
                    let name = acc.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty())?;
                    let desc = acc.get("description").and_then(Value::as_str).map(str::trim).unwrap_or_default();
                    Some(if desc.is_empty() {
                        name.to_string()
                    } else {
                        format!("{name} ({desc})")
                    })
                })
                .collect()
        })
        .unwrap_or_default();

    let mut options = serde_json::Map::new();
    for (k, max_val) in [
        ("email_level", 2i64),
        ("email_messages_level", 2i64),
        ("like_notification_frequency", 3i64),
    ] {
        if let Some(v) = u_opt.and_then(|o| o.get(k)).and_then(Value::as_i64) {
            if (0..=max_val).contains(&v) {
                options.insert(k.to_string(), json!(v));
            }
        }
    }

    DiscourseStepOutput::Done {
        data: json!({
            "username": returned_user,
            "displayName": u.get("name").and_then(Value::as_str).unwrap_or_default(),
            "email": u.get("email").and_then(Value::as_str).unwrap_or_default(),
            "bioRaw": u.get("bio_raw").and_then(Value::as_str).unwrap_or_default(),
            "canEditBio": u.get("bio_raw").and_then(Value::as_str).is_some(),
            "title": current_title,
            "location": u.get("location").and_then(Value::as_str).unwrap_or_default(),
            "website": u.get("website").and_then(Value::as_str).unwrap_or_default(),
            "trustLevel": u.get("trust_level").and_then(Value::as_i64).unwrap_or(1),
            "createdAtText": u.get("created_at").and_then(Value::as_str).unwrap_or_default().chars().take(10).collect::<String>(),
            "twoFactorEnabled": u.get("second_factor_enabled").and_then(Value::as_bool),
            "hideProfileAndPresence": u_opt.and_then(|o| o.get("hide_profile_and_presence")).and_then(Value::as_bool).unwrap_or(false),
            "allowPrivateMessages": u_opt.and_then(|o| o.get("allow_private_messages")).and_then(Value::as_bool).unwrap_or(true),
            "activeDeviceCount": active_device_count,
            "associatedAccounts": associated_accounts,
            "availableTitles": titles,
            "options": Value::Object(options),
        }),
    }
}

fn step_update_user_profile(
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
            error: DiscourseError::from_http(401, "", false, true, "请先登录后修改个人资料"),
        };
    }

    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        if let Some(opts) = params.get("options").and_then(Value::as_object) {
            for (k, v) in opts {
                let max_val = match k.as_str() {
                    "email_level" | "email_messages_level" => 2i64,
                    "like_notification_frequency" => 3i64,
                    _ => {
                        return DiscourseStepOutput::Error {
                            error: DiscourseError::invalid_params("不支持的偏好"),
                        };
                    }
                };
                let Some(n) = v.as_i64().filter(|&n| (0..=max_val).contains(&n)) else {
                    return DiscourseStepOutput::Error {
                        error: DiscourseError::invalid_params("偏好取值超出范围"),
                    };
                };
                form.insert(k.clone(), n.to_string());
            }
        }
        if let Some(s) = params.get("displayName").and_then(Value::as_str) {
            form.insert("name".to_string(), s.trim().to_string());
        }
        if let Some(s) = params.get("bioRaw").and_then(Value::as_str) {
            form.insert("bio_raw".to_string(), s.to_string());
        }
        if let Some(s) = params.get("title").and_then(Value::as_str) {
            form.insert("title".to_string(), s.trim().to_string());
        }
        if let Some(s) = params.get("location").and_then(Value::as_str) {
            form.insert("location".to_string(), s.trim().to_string());
        }
        if let Some(s) = params.get("website").and_then(Value::as_str) {
            form.insert("website".to_string(), s.trim().to_string());
        }
        if let Some(b) = params.get("hidePresence").and_then(Value::as_bool) {
            form.insert("hide_profile_and_presence".to_string(), b.to_string());
        }
        if let Some(b) = params.get("allowPrivateMessages").and_then(Value::as_bool) {
            form.insert("allow_private_messages".to_string(), b.to_string());
        }
        if form.is_empty() {
            return DiscourseStepOutput::Done {
                data: json!({ "ok": true }),
            };
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/u/{}.json", encode_url_component(username)),
                form,
                "update_user_profile",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };

    if let Some(err) = DiscourseError::check_write_http_response(resp, "保存个人资料失败", true) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}

fn step_set_user_badge_title(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let username = params
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let user_badge_id = params
        .get("userBadgeId")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    if username.is_empty() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("用户名不能为空"),
        };
    }
    let Some(resp) = http else {
        let mut form = BTreeMap::new();
        form.insert("user_badge_id".to_string(), user_badge_id.to_string());
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!(
                    "{LINUX_DO_ORIGIN}/u/{}/preferences/badge_title.json",
                    encode_url_component(username)
                ),
                form,
                "set_user_badge_title",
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
                "设置徽章头衔失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(
        resp.status,
        &resp.body,
        unauth,
        "设置徽章头衔失败",
    ) {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}
