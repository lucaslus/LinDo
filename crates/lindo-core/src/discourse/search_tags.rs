use crate::discourse::error_codec::{
    decode_html_snippet, encode_url_component, is_discourse_unauthenticated,
};
use crate::discourse::feed::{
    parse_tags_array, parse_topic_summary_from_obj, resolve_optional_category_meta_fields,
};
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};

fn contains_cjk(s: &str) -> bool {
    s.chars().any(|c| {
        matches!(
            c as u32,
            0x4E00..=0x9FFF | 0x3400..=0x4DBF | 0x3040..=0x30FF | 0xAC00..=0xD7AF
        )
    })
}

/// Exact port of Android/Desktop `extractInlineUserSearchTerm`.
pub fn extract_inline_user_term(raw_query: &str) -> Option<String> {
    let trimmed = raw_query.trim();
    if trimmed.is_empty() {
        return None;
    }
    let tokens: Vec<&str> = trimmed.split_whitespace().collect();
    if tokens.is_empty() {
        return None;
    }
    let has_operators = tokens.iter().any(|tok| {
        let low = tok.to_ascii_lowercase();
        tok.starts_with('#')
            || low.starts_with("tags:")
            || low.starts_with("in:")
            || low.starts_with("status:")
            || low.starts_with("after:")
            || low.starts_with("before:")
            || low.starts_with("order:")
            || low.starts_with("category:")
    });
    if has_operators {
        return None;
    }
    let first = tokens[0];
    if tokens.len() == 1 {
        if let Some(rest) = first
            .strip_prefix('@')
            .or_else(|| first.strip_prefix('＠'))
        {
            let handle = rest.trim();
            return (!handle.is_empty()).then(|| handle.to_string());
        }
        if first.contains(':') || first.contains('#') {
            return None;
        }
        if contains_cjk(first) {
            return Some(first.to_string());
        }
        return (first.chars().count() >= 2).then(|| first.to_string());
    }
    if let Some(rest) = first
        .strip_prefix('@')
        .or_else(|| first.strip_prefix('＠'))
    {
        let handle = rest.trim();
        return (!handle.is_empty()).then(|| handle.to_string());
    }
    None
}

fn civil_date_utc(epoch_days: i64) -> (i64, u32, u32) {
    // Howard Hinnant's civil-from-days algorithm (UTC YYYY-MM-DD).
    let z = epoch_days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = y + if m <= 2 { 1 } else { 0 };
    (year, m as u32, d as u32)
}

fn has_active_filters(filters: Option<&Value>) -> bool {
    let Some(f) = filters.and_then(Value::as_object) else {
        return false;
    };
    let non_empty_str = |k: &str| {
        f.get(k)
            .and_then(Value::as_str)
            .map(str::trim)
            .is_some_and(|s| !s.is_empty())
    };
    non_empty_str("categorySlug")
        || non_empty_str("tag")
        || non_empty_str("author")
        || non_empty_str("afterDate")
        || f.get("inTitle").and_then(Value::as_bool).unwrap_or(false)
        || f.get("solved").and_then(Value::as_bool).unwrap_or(false)
        || f.get("afterDays").and_then(Value::as_i64).unwrap_or(0) > 0
}

pub fn build_discourse_search_query(
    raw_query: &str,
    order: Option<&str>,
    filters: Option<&Value>,
) -> String {
    let mut parts: Vec<String> = Vec::new();
    let clean_q = raw_query.trim();
    if !clean_q.is_empty() {
        parts.push(clean_q.to_string());
    }
    if let Some(f) = filters.and_then(Value::as_object) {
        if let Some(slug) = f
            .get("categorySlug")
            .and_then(Value::as_str)
            .map(|s| s.trim().trim_start_matches('#').trim())
            .filter(|s| !s.is_empty())
        {
            parts.push(format!("#{slug}"));
        }
        if let Some(tag) = f
            .get("tag")
            .and_then(Value::as_str)
            .map(|s| s.trim().trim_start_matches('#').trim())
            .filter(|s| !s.is_empty())
        {
            parts.push(format!("tags:{tag}"));
        }
        if let Some(author) = f
            .get("author")
            .and_then(Value::as_str)
            .map(|s| s.trim().trim_start_matches(['@', '＠']).trim())
            .filter(|s| !s.is_empty())
        {
            parts.push(format!("@{author}"));
        }
        if f.get("inTitle").and_then(Value::as_bool).unwrap_or(false) {
            parts.push("in:title".to_string());
        }
        if f.get("solved").and_then(Value::as_bool).unwrap_or(false) {
            parts.push("status:solved".to_string());
        }
        if let Some(after_date) = f
            .get("afterDate")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            parts.push(format!("after:{after_date}"));
        } else if let Some(days) = f.get("afterDays").and_then(Value::as_i64).filter(|&d| d > 0) {
            let now_ms = crate::bridge::now_epoch_ms() as i64;
            let target_ms = now_ms - days.saturating_mul(86_400_000);
            let epoch_days = target_ms.div_euclid(86_400_000);
            let (y, m, d) = civil_date_utc(epoch_days);
            parts.push(format!("after:{y:04}-{m:02}-{d:02}"));
        }
    }
    if let Some(ord) = order.map(str::trim).filter(|s| !s.is_empty()) {
        parts.push(format!("order:{ord}"));
    }
    parts.join(" ").trim().to_string()
}

fn parse_search_user_obj(u: &Value) -> Option<Value> {
    let username = u.get("username").and_then(Value::as_str)?.trim();
    if username.is_empty() {
        return None;
    }
    let name = u
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let avatar_template = u
        .get("avatar_template")
        .and_then(Value::as_str)
        .unwrap_or_default();
    Some(json!({
        "id": u.get("id").and_then(Value::as_i64).unwrap_or(0),
        "username": username,
        "name": name,
        "avatarTemplate": avatar_template,
        "animatedAvatar": u.get("animated_avatar").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "primaryGroupName": u.get("primary_group_name").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "flairUrl": u.get("flair_url").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "trustLevel": u.get("trust_level").and_then(Value::as_i64),
        "admin": u.get("admin").and_then(Value::as_bool).unwrap_or(false),
        "moderator": u.get("moderator").and_then(Value::as_bool).unwrap_or(false),
    }))
}

fn merge_and_sort_search_users(
    primary: Vec<Value>,
    secondary: Vec<Value>,
    term: Option<&str>,
    limit: usize,
) -> Vec<Value> {
    let mut order: Vec<String> = Vec::new();
    let mut by_key: HashMap<String, Value> = HashMap::new();
    for list in [primary, secondary] {
        for u in list {
            let Some(uname) = u.get("username").and_then(Value::as_str).map(str::trim) else {
                continue;
            };
            if uname.is_empty() {
                continue;
            }
            let key = uname.to_ascii_lowercase();
            if let Some(prev) = by_key.get_mut(&key) {
                if prev.get("name").and_then(Value::as_str).is_none() {
                    if let Some(n) = u.get("name").and_then(Value::as_str) {
                        prev["name"] = json!(n);
                    }
                }
                if prev
                    .get("avatarTemplate")
                    .and_then(Value::as_str)
                    .unwrap_or_default()
                    .is_empty()
                {
                    if let Some(tpl) = u
                        .get("avatarTemplate")
                        .and_then(Value::as_str)
                        .filter(|s| !s.is_empty())
                    {
                        prev["avatarTemplate"] = json!(tpl);
                    }
                }
                if prev.get("trustLevel").and_then(Value::as_i64).is_none() {
                    if let Some(tl) = u.get("trustLevel").and_then(Value::as_i64) {
                        prev["trustLevel"] = json!(tl);
                    }
                }
                if prev.get("id").and_then(Value::as_i64).unwrap_or(0) == 0 {
                    if let Some(id) = u.get("id").and_then(Value::as_i64).filter(|&v| v > 0) {
                        prev["id"] = json!(id);
                    }
                }
            } else {
                order.push(key.clone());
                by_key.insert(key, u);
            }
        }
    }
    let mut merged: Vec<Value> = order
        .into_iter()
        .filter_map(|k| by_key.remove(&k))
        .collect();
    if let Some(norm) = term
        .map(|s| s.trim().trim_start_matches(['@', '＠']).trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty())
    {
        merged.sort_by_key(|u| {
            let lower = u
                .get("username")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_ascii_lowercase();
            if lower == norm {
                0u8
            } else if lower.starts_with(&norm) {
                1u8
            } else {
                2u8
            }
        });
    }
    if limit > 0 && merged.len() > limit {
        merged.truncate(limit);
    }
    merged
}

struct ParsedSearchRoot {
    posts: Vec<Value>,
    topics: Vec<Value>,
    users: Vec<Value>,
    tags: Vec<Value>,
    has_more: bool,
}

fn parse_search_root(scope: Option<&str>, root: &Value) -> Result<ParsedSearchRoot, DiscourseError> {
    if !root.is_object() {
        let mut err = DiscourseError::from_http(200, "", false, false, "搜索响应格式异常");
        err.code = "invalid_payload".to_string();
        return Err(err);
    }
    let has_valid_key = root.get("posts").and_then(Value::as_array).is_some()
        || root.get("grouped_search_result").is_some()
        || root.get("users").is_some()
        || root.get("topics").is_some();
    if !has_valid_key {
        let mut err = DiscourseError::from_http(200, "", false, false, "搜索响应缺少有效字段");
        err.code = "invalid_payload".to_string();
        return Err(err);
    }

    let empty_users: HashMap<i64, Value> = HashMap::new();
    let mut topics_map: HashMap<i64, &Value> = HashMap::new();
    let mut topic_order: Vec<i64> = Vec::new();
    let mut topic_summaries: Vec<Value> = Vec::new();
    if let Some(raw_topics) = root.get("topics").and_then(Value::as_array) {
        for t in raw_topics {
            let Some(tid) = t.get("id").and_then(Value::as_i64).filter(|&v| v > 0) else {
                continue;
            };
            if !topics_map.contains_key(&tid) {
                topic_order.push(tid);
            }
            topics_map.insert(tid, t);
            if let Some(summary) = parse_topic_summary_from_obj(scope, t, &empty_users, false) {
                topic_summaries.push(summary);
            }
        }
    }

    let mut seen_keys: HashSet<(i64, i64)> = HashSet::new();
    let mut hits: Vec<Value> = Vec::new();
    if let Some(raw_posts) = root.get("posts").and_then(Value::as_array) {
        for p in raw_posts {
            let Some(tid) = p.get("topic_id").and_then(Value::as_i64).filter(|&v| v > 0) else {
                continue;
            };
            let post_num = p
                .get("post_number")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .unwrap_or(1);
            let t = topics_map.get(&tid).copied();
            let cat_id = t
                .and_then(|to| to.get("category_id"))
                .and_then(Value::as_i64)
                .filter(|&v| v > 0);
            let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);
            let raw_title = t
                .and_then(|to| {
                    to.get("title")
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                        .or_else(|| {
                            to.get("fancy_title")
                                .and_then(Value::as_str)
                                .filter(|s| !s.trim().is_empty())
                        })
                })
                .or_else(|| {
                    p.get("topic_title_headline")
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                })
                .or_else(|| {
                    p.get("topic_title")
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                });
            let title = raw_title
                .map(decode_html_snippet)
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| format!("话题 #{tid}"));
            let blurb = decode_html_snippet(
                p.get("blurb").and_then(Value::as_str).unwrap_or_default(),
            );
            let visited = t
                .and_then(|to| to.get("last_read_post_number"))
                .and_then(Value::as_i64)
                .unwrap_or(0)
                > 0;
            let post_id = p.get("id").and_then(Value::as_i64).filter(|&v| v > 0);
            let hit_id = match post_id {
                Some(pid) => format!("p_{pid}"),
                None => format!("p_{tid}_{post_num}"),
            };
            seen_keys.insert((tid, post_num));
            seen_keys.insert((tid, 1));
            hits.push(json!({
                "id": hit_id,
                "postId": post_id,
                "topicId": tid,
                "visited": visited,
                "postNumber": post_num,
                "title": title,
                "blurb": blurb,
                "username": p.get("username").and_then(Value::as_str).unwrap_or_default(),
                "avatarTemplate": p.get("avatar_template").and_then(Value::as_str).unwrap_or_default(),
                "createdAt": p.get("created_at").and_then(Value::as_str).unwrap_or_default(),
                "categoryId": cat_id,
                "categoryName": cat_name,
                "categoryColorHex": cat_color,
                "likeCount": p.get("like_count").and_then(Value::as_i64).unwrap_or(0).max(0),
                "postsCount": t.and_then(|to| to.get("posts_count")).and_then(Value::as_i64).unwrap_or(1).max(1),
                "tags": t.map(|to| parse_tags_array(to.get("tags"))).unwrap_or_default(),
            }));
        }
    }

    for tid in topic_order {
        if seen_keys.contains(&(tid, 1)) {
            continue;
        }
        let Some(t) = topics_map.get(&tid).copied() else {
            continue;
        };
        let cat_id = t.get("category_id").and_then(Value::as_i64).filter(|&v| v > 0);
        let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);
        let raw_title = t
            .get("title")
            .and_then(Value::as_str)
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                t.get("fancy_title")
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
            });
        let title = raw_title
            .map(decode_html_snippet)
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("话题 #{tid}"));
        let blurb = decode_html_snippet(
            t.get("excerpt").and_then(Value::as_str).unwrap_or_default(),
        );
        let visited = t
            .get("last_read_post_number")
            .and_then(Value::as_i64)
            .unwrap_or(0)
            > 0;
        let created_at = t
            .get("created_at")
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty())
            .or_else(|| t.get("last_posted_at").and_then(Value::as_str))
            .unwrap_or_default();
        hits.push(json!({
            "id": format!("t_{tid}"),
            "postId": Value::Null,
            "topicId": tid,
            "visited": visited,
            "postNumber": 1,
            "title": title,
            "blurb": blurb,
            "username": t.get("last_poster_username").and_then(Value::as_str).unwrap_or_default(),
            "avatarTemplate": "",
            "createdAt": created_at,
            "categoryId": cat_id,
            "categoryName": cat_name,
            "categoryColorHex": cat_color,
            "likeCount": t.get("like_count").and_then(Value::as_i64).unwrap_or(0).max(0),
            "postsCount": t.get("posts_count").and_then(Value::as_i64).unwrap_or(1).max(1),
            "tags": parse_tags_array(t.get("tags")),
        }));
    }

    let users: Vec<Value> = root
        .get("users")
        .and_then(Value::as_array)
        .map(|arr| arr.iter().filter_map(parse_search_user_obj).collect())
        .unwrap_or_default();

    let mut tags: Vec<Value> = Vec::new();
    if let Some(raw_tags) = root.get("tags").and_then(Value::as_array) {
        for tg in raw_tags {
            if let Some(s) = tg.as_str().map(str::trim).filter(|s| !s.is_empty()) {
                tags.push(json!({ "name": s, "topicCount": 0 }));
            } else if let Some(obj) = tg.as_object() {
                let name = obj
                    .get("name")
                    .and_then(Value::as_str)
                    .or_else(|| obj.get("id").and_then(Value::as_str))
                    .map(str::trim)
                    .unwrap_or_default();
                if !name.is_empty() {
                    let count = obj
                        .get("topic_count")
                        .and_then(Value::as_i64)
                        .or_else(|| obj.get("count").and_then(Value::as_i64))
                        .unwrap_or(0)
                        .max(0);
                    tags.push(json!({ "name": name, "topicCount": count }));
                }
            }
        }
    }

    let has_more = root
        .get("grouped_search_result")
        .and_then(|g| g.get("more_full_page_results"))
        .and_then(Value::as_bool)
        .unwrap_or(false);

    Ok(ParsedSearchRoot {
        posts: hits,
        topics: topic_summaries,
        users,
        tags,
        has_more,
    })
}

pub fn step_search_tags(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    match op {
        "extract_inline_user_term" => {
            let q = params
                .get("query")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let term = if has_active_filters(params.get("filters")) {
                None
            } else {
                extract_inline_user_term(q)
            };
            DiscourseStepOutput::Done {
                data: json!({ "term": term }),
            }
        }
        "search_community" => {
            step_search_community(scope, params, step_state, http, http_batch)
        }
        "search_directory_users" => step_search_directory_users(params, http),
        "search_mention_users" => step_search_mention_users(params, http),
        "search_topics_for_link_picker" => {
            step_search_topics_for_link_picker(scope, params, step_state, http)
        }
        "fetch_category_allowed_tags" => {
            step_fetch_category_allowed_tags(params, step_state, http)
        }
        "search_browse_tags" => step_search_browse_tags(params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown search_tags op: {op}")),
        },
    }
}

fn step_search_community(
    scope: Option<&str>,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    let raw_query = params
        .get("query")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let order = params.get("order").and_then(Value::as_str);
    let filters = params.get("filters");
    let full_q = build_discourse_search_query(raw_query, order, filters);
    if full_q.is_empty() {
        return DiscourseStepOutput::Done {
            data: json!({
                "posts": [],
                "topics": [],
                "users": [],
                "tags": [],
                "hasMore": false,
            }),
        };
    }

    let page = params
        .get("page")
        .and_then(Value::as_i64)
        .unwrap_or(1)
        .max(1);
    let omit_page_one = params
        .get("omitPageOne")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let include_inline_users = params
        .get("includeInlineUsers")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let inline_limit = params
        .get("inlineUserLimit")
        .and_then(Value::as_i64)
        .unwrap_or(6)
        .clamp(1, 30) as usize;
    let inline_max_len = params
        .get("inlineUserMaxLen")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0)
        .map(|v| v as usize);

    if http.is_none() && http_batch.is_none() {
        let mut search_url = format!(
            "{LINUX_DO_ORIGIN}/search.json?q={}",
            encode_url_component(&full_q)
        );
        if !omit_page_one || page > 1 {
            search_url.push_str(&format!("&page={page}"));
        }
        let main_req =
            HttpRequestSpec::get(search_url, "search_community").with_background(background);
        let inline_term = if page == 1 && include_inline_users && !has_active_filters(filters) {
            extract_inline_user_term(raw_query)
                .filter(|t| inline_max_len.is_none_or(|cap| t.chars().count() <= cap))
        } else {
            None
        };
        if let Some(term) = inline_term {
            let user_url = format!(
                "{LINUX_DO_ORIGIN}/u/search/users.json?term={}&include_groups=false&limit={inline_limit}",
                encode_url_component(&term)
            );
            let user_req = HttpRequestSpec::get(user_url, "search_community_inline_users")
                .with_background(true);
            return DiscourseStepOutput::HttpBatch {
                requests: vec![main_req, user_req],
                next_state: json!({ "stage": "batch", "inlineTerm": term }),
            };
        }
        return DiscourseStepOutput::Http {
            request: main_req,
            next_state: json!({ "stage": "main" }),
        };
    }

    let main_resp = match (http, http_batch) {
        (_, Some(batch)) => match batch.first() {
            Some(r) => r,
            None => {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(500, "", false, false, "搜索失败"),
                };
            }
        },
        (Some(r), _) => r,
        _ => {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("missing search response"),
            };
        }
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
                "搜索社区内容失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(main_resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            main_resp.status,
            &main_resp.body,
            false,
            false,
            "响应格式异常，请稍后重试",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let parsed = match parse_search_root(scope, &root) {
        Ok(p) => p,
        Err(err) => return DiscourseStepOutput::Error { error: err },
    };

    let inline_term = step_state
        .and_then(|s| s.get("inlineTerm"))
        .and_then(Value::as_str);
    let mut dir_users: Vec<Value> = Vec::new();
    if let Some(user_resp) = http_batch.and_then(|b| b.get(1)) {
        if !user_resp.is_challenge && (200..300).contains(&user_resp.status) {
            if let Ok(u_root) = serde_json::from_str::<Value>(user_resp.body.trim()) {
                if let Some(arr) = u_root.get("users").and_then(Value::as_array) {
                    dir_users = arr.iter().filter_map(parse_search_user_obj).collect();
                }
            }
        }
    }

    let users = if !dir_users.is_empty() {
        merge_and_sort_search_users(dir_users, parsed.users, inline_term, inline_limit)
    } else {
        merge_and_sort_search_users(parsed.users, Vec::new(), None, 0)
    };

    DiscourseStepOutput::Done {
        data: json!({
            "posts": parsed.posts,
            "topics": parsed.topics,
            "users": users,
            "tags": parsed.tags,
            "hasMore": parsed.has_more,
        }),
    }
}

fn step_search_directory_users(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let raw_term = params
        .get("term")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let clean = raw_term
        .trim()
        .trim_start_matches(['@', '＠'])
        .trim();
    if clean.is_empty() {
        return DiscourseStepOutput::Done {
            data: json!({ "users": [] }),
        };
    }
    let cap = params
        .get("limit")
        .and_then(Value::as_i64)
        .unwrap_or(15)
        .clamp(1, 30) as usize;
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);

    let Some(resp) = http else {
        let url = format!(
            "{LINUX_DO_ORIGIN}/u/search/users.json?term={}&include_groups=false&limit={cap}",
            encode_url_component(clean)
        );
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "search_directory_users")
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
                "用户搜索暂不可用，请稍后重试",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "用户搜索响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(arr) = root.get("users").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "用户搜索响应缺少 users 字段",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let raw_users: Vec<Value> = arr.iter().filter_map(parse_search_user_obj).collect();
    let users = merge_and_sort_search_users(raw_users, Vec::new(), Some(clean), cap);
    DiscourseStepOutput::Done {
        data: json!({ "users": users }),
    }
}

fn step_search_mention_users(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let raw_term = params
        .get("term")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let clean = raw_term.trim().trim_start_matches(['@', '＠']);
    let cap = params
        .get("limit")
        .and_then(Value::as_i64)
        .unwrap_or(8)
        .clamp(1, 30);
    let topic_id = params
        .get("topicId")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);
    let category_id = params
        .get("categoryId")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);

    let Some(resp) = http else {
        let mut url = format!(
            "{LINUX_DO_ORIGIN}/u/search/users.json?term={}&include_groups=true&include_mentionable_groups=true&limit={cap}",
            encode_url_component(clean)
        );
        if let Some(tid) = topic_id {
            url.push_str(&format!("&topic_id={tid}"));
        }
        if let Some(cid) = category_id {
            url.push_str(&format!("&category_id={cid}"));
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "search_mention_users")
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
                "搜索提及用户失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "提及用户响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(raw_users) = root.get("users").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "提及用户响应缺少 users 字段",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let users: Vec<Value> = raw_users.iter().filter_map(parse_search_user_obj).collect();
    let groups: Vec<Value> = root
        .get("groups")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|g| {
                    let name = g.get("name").and_then(Value::as_str)?.trim();
                    if name.is_empty() {
                        return None;
                    }
                    let full_name = g
                        .get("full_name")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty());
                    Some(json!({
                        "name": name,
                        "fullName": full_name,
                    }))
                })
                .collect()
        })
        .unwrap_or_default();

    DiscourseStepOutput::Done {
        data: json!({
            "users": users,
            "groups": groups,
        }),
    }
}

fn dedupe_hits_by_topic(hits: Vec<Value>, limit: usize) -> Vec<Value> {
    let mut seen: HashSet<i64> = HashSet::new();
    let mut out = Vec::with_capacity(hits.len());
    for h in hits {
        let tid = h.get("topicId").and_then(Value::as_i64).unwrap_or(0);
        if tid <= 0 || !seen.insert(tid) {
            continue;
        }
        out.push(h);
        if limit > 0 && out.len() >= limit {
            break;
        }
    }
    out
}

fn step_search_topics_for_link_picker(
    scope: Option<&str>,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let clean_q = params
        .get("query")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if clean_q.is_empty() {
        return DiscourseStepOutput::Done {
            data: json!({ "posts": [] }),
        };
    }
    let limit = params
        .get("limit")
        .and_then(Value::as_i64)
        .unwrap_or(12)
        .max(0) as usize;
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("quick");

    match (stage, http) {
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!(
                    "{LINUX_DO_ORIGIN}/search/query.json?term={}&include_blurbs=true",
                    encode_url_component(clean_q)
                ),
                "search_topics_for_link_picker_quick",
            )
            .with_background(background),
            next_state: json!({ "stage": "quick" }),
        },
        ("quick", Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || resp.status == 429 || unauth || resp.status == 401 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "搜索引用话题失败",
                    ),
                };
            }
            let mut quick_error: Option<Value> = None;
            if (200..300).contains(&resp.status) {
                match serde_json::from_str::<Value>(resp.body.trim())
                    .map_err(|_| {
                        let mut e = DiscourseError::from_http(
                            resp.status,
                            &resp.body,
                            false,
                            false,
                            "搜索响应格式无效",
                        );
                        e.code = "invalid_payload".to_string();
                        e
                    })
                    .and_then(|root| parse_search_root(scope, &root))
                {
                    Ok(parsed) if !parsed.posts.is_empty() => {
                        let posts = dedupe_hits_by_topic(parsed.posts, limit);
                        return DiscourseStepOutput::Done {
                            data: json!({ "posts": posts }),
                        };
                    }
                    Ok(_) => {}
                    Err(e) => {
                        quick_error = serde_json::to_value(&e).ok();
                    }
                }
            } else if resp.status != 404 {
                let e = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "搜索引用话题失败",
                );
                quick_error = serde_json::to_value(&e).ok();
            }
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(
                    format!(
                        "{LINUX_DO_ORIGIN}/search.json?q={}&page=1",
                        encode_url_component(clean_q)
                    ),
                    "search_topics_for_link_picker_fallback",
                )
                .with_background(background),
                next_state: json!({ "stage": "fallback", "quickError": quick_error }),
            }
        }
        (_, Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                if !resp.is_challenge && resp.status != 429 && !unauth && resp.status != 401 {
                    if let Some(qe) = step_state
                        .and_then(|s| s.get("quickError"))
                        .filter(|v| !v.is_null())
                        .and_then(|v| serde_json::from_value::<DiscourseError>(v.clone()).ok())
                    {
                        return DiscourseStepOutput::Error { error: qe };
                    }
                }
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "搜索引用话题失败",
                    ),
                };
            }
            let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                if let Some(qe) = step_state
                    .and_then(|s| s.get("quickError"))
                    .filter(|v| !v.is_null())
                    .and_then(|v| serde_json::from_value::<DiscourseError>(v.clone()).ok())
                {
                    return DiscourseStepOutput::Error { error: qe };
                }
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "搜索响应格式无效",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            match parse_search_root(scope, &root) {
                Ok(parsed) => {
                    let posts = dedupe_hits_by_topic(parsed.posts, limit);
                    DiscourseStepOutput::Done {
                        data: json!({ "posts": posts }),
                    }
                }
                Err(err) => DiscourseStepOutput::Error { error: err },
            }
        }
    }
}

fn build_category_allowed_tags_url(params: &Value) -> String {
    let category_id = params
        .get("categoryId")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    let raw_q = params
        .get("query")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .trim()
        .trim_start_matches('#')
        .trim();
    let lowercase_q = params
        .get("lowercaseQuery")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let clean_q = if lowercase_q {
        raw_q.to_lowercase()
    } else {
        raw_q.to_string()
    };
    let prioritize_recent = params
        .get("prioritizeRecentWhenBlank")
        .and_then(Value::as_bool)
        .unwrap_or(true);

    let mut url = format!(
        "{LINUX_DO_ORIGIN}/tags/filter/search.json?q={}&filterForInput=true&categoryId={category_id}",
        encode_url_component(&clean_q)
    );
    if clean_q.is_empty() && prioritize_recent {
        url.push_str("&prioritizeRecentTags=true");
    }
    let selected_ids: Vec<i64> = params
        .get("selectedTagIds")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(Value::as_i64)
                .filter(|&id| id > 0)
                .collect()
        })
        .unwrap_or_default();
    let selected_tags: Vec<String> = params
        .get("selectedTags")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned)
                .collect()
        })
        .unwrap_or_default();

    if !selected_ids.is_empty()
        && (selected_tags.is_empty() || selected_ids.len() == selected_tags.len())
    {
        for id in selected_ids {
            url.push_str(&format!("&selected_tag_ids%5B%5D={id}"));
        }
    } else {
        for tag in selected_tags {
            url.push_str(&format!(
                "&selected_tags%5B%5D={}",
                encode_url_component(&tag)
            ));
        }
    }
    url
}

fn parse_category_allowed_tags_root(root: &Value) -> Result<Value, DiscourseError> {
    let Some(results) = root.get("results").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(200, "", false, false, "标签响应缺少 results 字段");
        err.code = "invalid_payload".to_string();
        return Err(err);
    };
    let mut seen: HashSet<String> = HashSet::new();
    let mut options: Vec<Value> = Vec::new();
    for item in results {
        let Some(obj) = item.as_object() else {
            continue;
        };
        let raw_name = obj
            .get("name")
            .and_then(Value::as_str)
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                obj.get("text")
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
            })
            .or_else(|| {
                obj.get("id")
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
            });
        let Some(name) = raw_name.map(str::trim).filter(|s| !s.is_empty()) else {
            continue;
        };
        if !seen.insert(name.to_lowercase()) {
            continue;
        }
        let id = obj.get("id").and_then(Value::as_i64);
        let count = obj.get("count").and_then(Value::as_i64);
        let disabled = obj
            .get("disabled")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let reason = obj
            .get("title")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        options.push(json!({
            "name": name,
            "id": id,
            "count": count,
            "disabled": disabled,
            "reason": reason,
        }));
        if options.len() >= 100 {
            break;
        }
    }
    let required_group = root
        .get("required_tag_group")
        .and_then(|g| g.get("name"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let forbidden = root
        .get("forbidden")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let forbidden_message = root
        .get("forbidden_message")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let max_tags_per_topic = root
        .get("max_tags_per_topic")
        .and_then(Value::as_i64)
        .unwrap_or(5)
        .max(0);

    Ok(json!({
        "options": options,
        "requiredGroup": required_group,
        "forbiddenMessage": forbidden_message,
        "forbidden": forbidden,
        "maxTagsPerTopic": max_tags_per_topic,
    }))
}

fn step_fetch_category_allowed_tags(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let allow_limit5_fallback = params
        .get("allowLimit5Fallback")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("primary");

    match (stage, http) {
        (_, None) => {
            let url = build_category_allowed_tags_url(params);
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(url.clone(), "fetch_category_allowed_tags")
                    .with_background(background),
                next_state: json!({ "stage": "primary", "url": url }),
            }
        }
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
                        "加载可选标签失败",
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                if let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) {
                    if let Ok(data) = parse_category_allowed_tags_root(&root) {
                        return DiscourseStepOutput::Done { data };
                    }
                }
            }
            if allow_limit5_fallback {
                let base_url = step_state
                    .and_then(|s| s.get("url").and_then(Value::as_str))
                    .map(ToOwned::to_owned)
                    .unwrap_or_else(|| build_category_allowed_tags_url(params));
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        format!("{base_url}&limit=5"),
                        "fetch_category_allowed_tags_fallback",
                    )
                    .with_background(true),
                    next_state: json!({ "stage": "fallback" }),
                };
            }
            DiscourseStepOutput::Error {
                error: DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "加载可选标签失败",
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
                        "加载可选标签失败",
                    ),
                };
            }
            let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "标签响应格式无效",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            match parse_category_allowed_tags_root(&root) {
                Ok(data) => DiscourseStepOutput::Done { data },
                Err(err) => DiscourseStepOutput::Error { error: err },
            }
        }
    }
}

fn step_search_browse_tags(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let raw_q = params
        .get("query")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .trim()
        .trim_start_matches('#')
        .trim();
    let allow_empty = params
        .get("allowEmptyQuery")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if raw_q.is_empty() && !allow_empty {
        return DiscourseStepOutput::Done {
            data: json!({ "tags": [] }),
        };
    }
    let lowercase_q = params
        .get("lowercaseQuery")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let clean_q = if lowercase_q {
        raw_q.to_lowercase()
    } else {
        raw_q.to_string()
    };
    let max_results = params
        .get("maxResults")
        .and_then(Value::as_i64)
        .unwrap_or(24)
        .clamp(1, 100) as usize;
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);

    let Some(resp) = http else {
        let url = format!(
            "{LINUX_DO_ORIGIN}/tags/filter/search.json?q={}",
            encode_url_component(&clean_q)
        );
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "search_browse_tags").with_background(background),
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
                "搜索标签失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "标签搜索响应格式无效",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let Some(results) = root.get("results").and_then(Value::as_array) else {
        let mut err = DiscourseError::from_http(
            resp.status,
            &resp.body,
            false,
            false,
            "标签搜索响应缺少 results 字段",
        );
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let mut seen: HashSet<String> = HashSet::new();
    let mut tags: Vec<Value> = Vec::new();
    for item in results {
        let Some(obj) = item.as_object() else {
            continue;
        };
        let raw_name = obj
            .get("name")
            .and_then(Value::as_str)
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                obj.get("text")
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
            })
            .or_else(|| {
                obj.get("id")
                    .and_then(Value::as_str)
                    .filter(|s| !s.trim().is_empty())
            });
        let Some(name) = raw_name
            .map(|s| s.trim().trim_start_matches('#').trim())
            .filter(|s| !s.is_empty())
        else {
            continue;
        };
        if !seen.insert(name.to_lowercase()) {
            continue;
        }
        let count = obj
            .get("count")
            .and_then(Value::as_i64)
            .or_else(|| obj.get("topic_count").and_then(Value::as_i64))
            .or_else(|| obj.get("pm_count").and_then(Value::as_i64))
            .unwrap_or(0)
            .max(0);
        tags.push(json!({
            "name": name,
            "count": count,
        }));
        if tags.len() >= max_results {
            break;
        }
    }
    let required_group = root
        .get("required_tag_group")
        .and_then(|g| g.get("name"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let forbidden_message = root
        .get("forbidden_message")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let max_tags_per_topic = root
        .get("max_tags_per_topic")
        .and_then(Value::as_i64)
        .unwrap_or(5)
        .max(0);

    DiscourseStepOutput::Done {
        data: json!({
            "tags": tags,
            "requiredGroup": required_group,
            "forbiddenMessage": forbidden_message,
            "maxTagsPerTopic": max_tags_per_topic,
        }),
    }
}
