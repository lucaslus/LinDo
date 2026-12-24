use crate::discourse::error_codec::{decode_html_snippet, is_discourse_unauthenticated};
use crate::discourse::feed::parse_tags_array;
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};

pub fn step_site_meta(
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "record_template_use" => step_record_template_use(params, http),
        "fetch_site_categories" => step_fetch_site_categories(params, step_state, http),
        "fetch_forum_templates" => step_fetch_forum_templates(http),
        "fetch_site_emojis" => step_fetch_site_emojis(params, http),
        "fetch_community_about" => step_fetch_community_about(params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown site_meta op: {op}")),
        },
    }
}

fn step_record_template_use(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let id = params.get("id").and_then(Value::as_i64).unwrap_or(0);
    if id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的模板 ID"),
        };
    }
    if let Some(resp) = http {
        if let Some(err) = DiscourseError::check_write_http_response(resp, "记录模板使用失败", true) {
            return DiscourseStepOutput::Error { error: err };
        }
        return DiscourseStepOutput::Done {
            data: json!({ "ok": true }),
        };
    }
    DiscourseStepOutput::Http {
        request: HttpRequestSpec::post_form(
            format!("{LINUX_DO_ORIGIN}/discourse_templates/{id}/use"),
            BTreeMap::new(),
            "record_template_use",
        )
        .with_background(true),
        next_state: json!({ "step": 1 }),
    }
}

fn map_category_obj(rec: &Value, override_parent: Option<i64>) -> Option<Value> {
    let id = rec.get("id").and_then(Value::as_i64).filter(|&v| v > 0)?;
    let name = rec
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let slug = rec
        .get("slug")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let color = rec
        .get("color")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("0088CC");
    let desc_raw = rec
        .get("description_text")
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty())
        .or_else(|| rec.get("description").and_then(Value::as_str))
        .unwrap_or_default();
    let description = decode_html_snippet(desc_raw);
    let parent_id = override_parent
        .or_else(|| rec.get("parent_category_id").and_then(Value::as_i64))
        .filter(|&v| v > 0);
    let subs: Vec<Value> = rec
        .get("subcategory_list")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|sub| map_category_obj(sub, Some(id)))
                .collect()
        })
        .unwrap_or_default();
    Some(json!({
        "id": id,
        "name": name,
        "slug": slug,
        "colorHex": color,
        "description": description,
        "topicTemplate": rec.get("topic_template").and_then(Value::as_str).unwrap_or_default().trim(),
        "topicCount": rec.get("topic_count").and_then(Value::as_i64).unwrap_or(0).max(0),
        "parentCategoryId": parent_id,
        "readRestricted": rec.get("read_restricted").and_then(Value::as_bool).unwrap_or(false),
        "permission": rec.get("permission").and_then(Value::as_i64),
        "position": rec.get("position").and_then(Value::as_i64).unwrap_or(0),
        "subcategories": subs,
    }))
}

fn step_fetch_site_categories(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let prefer_categories_json = params
        .get("preferCategoriesJson")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let fallback_categories_json = params
        .get("fallbackCategoriesJson")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or(if prefer_categories_json {
            "categories"
        } else {
            "site"
        });

    match (stage, http) {
        ("categories", None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/categories.json?include_subcategories=true"),
                "fetch_site_categories",
            )
            .with_background(background),
            next_state: json!({ "stage": "categories" }),
        },
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/site.json"),
                "fetch_site_categories",
            )
            .with_background(background),
            next_state: json!({ "stage": "site" }),
        },
        ("site", Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || resp.status == 429 || unauth || resp.status == 401 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载站点版块失败",
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                if let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) {
                    if root.is_object() {
                        let categories: Vec<Value> = root
                            .get("categories")
                            .and_then(Value::as_array)
                            .map(|arr| {
                                arr.iter()
                                    .filter_map(|c| map_category_obj(c, None))
                                    .collect()
                            })
                            .unwrap_or_default();
                        let can_create_tag = root.get("can_create_tag").and_then(Value::as_bool);
                        if !categories.is_empty() || !fallback_categories_json {
                            return DiscourseStepOutput::Done {
                                data: json!({
                                    "source": "site",
                                    "canCreateTag": can_create_tag,
                                    "categories": categories,
                                    "rawRoot": root,
                                }),
                            };
                        }
                    }
                }
            }
            if fallback_categories_json {
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        format!("{LINUX_DO_ORIGIN}/categories.json?include_subcategories=true"),
                        "fetch_site_categories_fallback",
                    )
                    .with_background(true),
                    next_state: json!({ "stage": "categories" }),
                };
            }
            DiscourseStepOutput::Error {
                error: DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "加载站点版块失败",
                ),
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
                        "加载版块列表失败",
                    ),
                };
            }
            let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "版块列表响应格式无效",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            let arr = root
                .get("category_list")
                .and_then(|cl| cl.get("categories"))
                .and_then(Value::as_array)
                .map(Vec::as_slice)
                .unwrap_or(&[]);
            let categories: Vec<Value> = arr
                .iter()
                .filter_map(|c| map_category_obj(c, None))
                .collect();
            DiscourseStepOutput::Done {
                data: json!({
                    "source": "categories",
                    "canCreateTag": Value::Null,
                    "categories": categories,
                    "rawRoot": root,
                }),
            }
        }
    }
}

fn step_fetch_forum_templates(http: Option<&HttpResponseInput>) -> DiscourseStepOutput {
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/discourse_templates"),
                "fetch_forum_templates",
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
                "加载社区模板失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "社区模板响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(arr) = root.get("templates").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "社区模板响应缺少 templates 字段",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let mut rows: Vec<(i64, String, Value)> = arr
        .iter()
        .filter_map(|item| {
            let id = item.get("id").and_then(Value::as_i64).filter(|&v| v > 0)?;
            let title = item.get("title").and_then(Value::as_str)?;
            let content = item.get("content").and_then(Value::as_str)?;
            let usages = item.get("usages").and_then(Value::as_i64).unwrap_or(0);
            let tags = parse_tags_array(item.get("tags"));
            Some((
                usages,
                title.to_string(),
                json!({
                    "id": id,
                    "title": title,
                    "content": content,
                    "tags": tags,
                    "usages": usages,
                }),
            ))
        })
        .collect();
    rows.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
    let templates: Vec<Value> = rows.into_iter().map(|(_, _, v)| v).collect();
    DiscourseStepOutput::Done {
        data: json!({ "templates": templates }),
    }
}

fn step_fetch_site_emojis(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let single_attempt = params
        .get("singleAttempt")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let Some(resp) = http else {
        let mut req = HttpRequestSpec::get(
            format!("{LINUX_DO_ORIGIN}/emojis.json"),
            "fetch_site_emojis",
        )
        .with_background(background);
        if single_attempt {
            req = req.with_header("X-LinDo-Single-Attempt", "1");
        }
        return DiscourseStepOutput::Http {
            request: req,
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
                "加载站点表情包失败",
            ),
        };
    }
    let Ok(parsed) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "表情包响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let mut entries: Vec<Value> = Vec::new();
    let mut read_group = |default_group: &str, items: &[Value]| {
        for item in items {
            let Some(name) = item
                .get("name")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            let Some(url) = item
                .get("url")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            let group = item
                .get("group")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or(default_group);
            entries.push(json!({
                "group": group,
                "name": name,
                "url": url,
            }));
        }
    };
    match &parsed {
        Value::Array(arr) => read_group("default", arr),
        Value::Object(map) => {
            for (label, val) in map {
                if let Some(arr) = val.as_array() {
                    read_group(label, arr);
                }
            }
        }
        _ => {}
    }
    DiscourseStepOutput::Done {
        data: json!({ "entries": entries }),
    }
}

fn parse_about_staff_user(u: &Value) -> Option<Value> {
    let uid = u.get("id").and_then(Value::as_i64)?;
    let uname = u.get("username").and_then(Value::as_str)?.trim();
    if uname.is_empty() {
        return None;
    }
    let display_name = u
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(uname);
    Some(json!({
        "id": uid,
        "username": uname,
        "displayName": display_name,
        "avatarTemplate": u.get("avatar_template").and_then(Value::as_str).unwrap_or_default(),
        "animatedAvatar": u.get("animated_avatar").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "primaryGroupName": u.get("primary_group_name").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "flairName": u.get("flair_name").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "flairUrl": u.get("flair_url").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "flairBgColor": u.get("flair_bg_color").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "flairColor": u.get("flair_color").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "flairGroupId": u.get("flair_group_id").and_then(Value::as_i64),
        "title": u.get("title").and_then(Value::as_str).unwrap_or_default(),
        "trustLevel": u.get("trust_level").and_then(Value::as_i64).unwrap_or(4),
    }))
}

fn collect_about_staff_list(
    about: &Value,
    direct_key: &str,
    ids_key: &str,
    users_by_id: &HashMap<i64, Value>,
) -> Vec<Value> {
    let mut out: Vec<Value> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();
    if let Some(arr) = about.get(direct_key).and_then(Value::as_array) {
        for elem in arr {
            if let Some(parsed) = parse_about_staff_user(elem) {
                let uname = parsed["username"].as_str().unwrap_or_default().to_string();
                if seen.insert(uname) {
                    out.push(parsed);
                }
            }
        }
    }
    if out.is_empty() {
        if let Some(ids) = about.get(ids_key).and_then(Value::as_array) {
            for id_val in ids {
                if let Some(uid) = id_val.as_i64() {
                    if let Some(parsed) = users_by_id.get(&uid) {
                        let uname = parsed["username"].as_str().unwrap_or_default().to_string();
                        if seen.insert(uname) {
                            out.push(parsed.clone());
                        }
                    }
                }
            }
        }
    }
    out
}

fn step_fetch_community_about(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let no_cache = params
        .get("noCache")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let Some(resp) = http else {
        let mut req = HttpRequestSpec::get(
            format!("{LINUX_DO_ORIGIN}/about.json"),
            "fetch_community_about",
        )
        .with_background(background);
        if no_cache {
            req = req.with_header("Cache-Control", "no-cache");
        }
        return DiscourseStepOutput::Http {
            request: req,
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
                "加载社区关于信息失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "关于信息响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(about) = root.get("about").filter(|v| v.is_object()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "关于信息缺少 about 字段",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let stats = about.get("stats");
    let mut users_by_id: HashMap<i64, Value> = HashMap::new();
    if let Some(users) = root.get("users").and_then(Value::as_array) {
        for u in users {
            if let Some(parsed) = parse_about_staff_user(u) {
                if let Some(uid) = parsed["id"].as_i64() {
                    users_by_id.insert(uid, parsed);
                }
            }
        }
    }
    let admins = collect_about_staff_list(about, "admins", "admin_ids", &users_by_id);
    let moderators = collect_about_staff_list(about, "moderators", "moderator_ids", &users_by_id);
    DiscourseStepOutput::Done {
        data: json!({
            "title": about.get("title").and_then(Value::as_str).unwrap_or("LINUX DO"),
            "description": decode_html_snippet(about.get("description").and_then(Value::as_str).unwrap_or_default()),
            "topicCount": stats.and_then(|s| s.get("topics_count").or_else(|| s.get("topic_count"))).and_then(Value::as_i64).unwrap_or(0),
            "postCount": stats.and_then(|s| s.get("posts_count").or_else(|| s.get("post_count"))).and_then(Value::as_i64).unwrap_or(0),
            "userCount": stats.and_then(|s| s.get("users_count").or_else(|| s.get("user_count"))).and_then(Value::as_i64).unwrap_or(0),
            "activeUsers7Days": stats.and_then(|s| s.get("active_users_7_days")).and_then(Value::as_i64).unwrap_or(0),
            "activeUsers30Days": stats.and_then(|s| s.get("active_users_30_days")).and_then(Value::as_i64).unwrap_or(0),
            "likeCount": stats.and_then(|s| s.get("likes_count").or_else(|| s.get("like_count"))).and_then(Value::as_i64).unwrap_or(0),
            "admins": admins,
            "moderators": moderators,
        }),
    }
}
