use crate::discourse::error_codec::{decode_html_snippet, is_discourse_unauthenticated};
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::HashMap;

/// Pure helper matching Android `LinDoNetworkStack.buildCustomRangeTopSearchQuery`.
pub fn build_custom_range_query(
    after_date: &str,
    before_date: &str,
    order_by: &str,
    category_slug: Option<&str>,
    tag: Option<&str>,
) -> Result<String, DiscourseError> {
    let clean_after = after_date.trim();
    let clean_before = before_date.trim();
    if !is_iso_yyyy_mm_dd(clean_after) {
        return Err(DiscourseError::invalid_params(format!(
            "开始日期格式无效: {after_date}"
        )));
    }
    if !is_iso_yyyy_mm_dd(clean_before) {
        return Err(DiscourseError::invalid_params(format!(
            "结束日期格式无效: {before_date}"
        )));
    }
    let (effective_after, effective_before) = if clean_after <= clean_before {
        (clean_after, clean_before)
    } else {
        (clean_before, clean_after)
    };
    let clean_order = match order_by.trim().to_ascii_lowercase().as_str() {
        "views" => "views",
        "posts" => "posts",
        _ => "likes",
    };
    let mut query = format!(
        "in:first after:{effective_after} before:{effective_before} order:{clean_order}"
    );
    if let Some(cat) = category_slug
        .map(|s| s.trim().trim_matches('/'))
        .filter(|s| !s.is_empty())
    {
        if !is_safe_search_filter_token(cat, true) {
            return Err(DiscourseError::invalid_params("分类筛选参数无效"));
        }
        query.push_str(" category:");
        query.push_str(cat);
    }
    if let Some(clean_tag) = tag
        .map(|s| s.trim().trim_start_matches('#').trim())
        .filter(|s| !s.is_empty())
    {
        if !is_safe_search_filter_token(clean_tag, false) {
            return Err(DiscourseError::invalid_params("标签筛选参数无效"));
        }
        query.push_str(" tags:");
        query.push_str(clean_tag);
    }
    Ok(query)
}

fn is_safe_search_filter_token(raw: &str, allow_slash: bool) -> bool {
    !raw.is_empty()
        && raw.len() <= 128
        && !raw.contains("..")
        && raw.chars().all(|c| {
            !c.is_whitespace()
                && !c.is_control()
                && !matches!(c, ':' | '"' | '\'' | '\\' | '?' | '#' | '&')
                && (allow_slash || c != '/')
        })
}

fn is_iso_yyyy_mm_dd(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 10
        && b[4] == b'-'
        && b[7] == b'-'
        && b[0..4].iter().all(u8::is_ascii_digit)
        && b[5..7].iter().all(u8::is_ascii_digit)
        && b[8..10].iter().all(u8::is_ascii_digit)
}

pub fn parse_tags_array(val: Option<&Value>) -> Vec<String> {
    let Some(arr) = val.and_then(Value::as_array) else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(arr.len());
    for item in arr {
        let name = item
            .as_str()
            .or_else(|| item.get("name").and_then(Value::as_str))
            .map(str::trim)
            .filter(|s| !s.is_empty());
        if let Some(n) = name {
            out.push(n.to_string());
        }
    }
    out
}

pub fn parse_topic_user_json(scope: Option<&str>, u: &Value) -> Option<Value> {
    let id = u.get("id").and_then(Value::as_i64).unwrap_or(0);
    let username = u
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToOwned::to_owned)
        .or_else(|| if id > 0 { Some(format!("user_{id}")) } else { None })?;
    let avatar_template = u
        .get("avatar_template")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .trim()
        .to_string();
    let _ = scope;
    let flair_name = u.get("flair_name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty());
    let flair_url = u.get("flair_url").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty());
    let flair_bg = u.get("flair_bg_color").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty());
    let flair_fg = u.get("flair_color").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty());
    let flair_gid = u.get("flair_group_id").and_then(Value::as_i64);
    let flair_obj = if flair_name.is_some() || flair_url.is_some() || flair_bg.is_some() || flair_fg.is_some() || flair_gid.is_some() {
        json!({
            "url": flair_url,
            "name": flair_name,
            "bgColorHex": flair_bg,
            "fgColorHex": flair_fg,
            "groupId": flair_gid,
        })
    } else {
        Value::Null
    };
    Some(json!({
        "id": id,
        "userId": id,
        "username": username,
        "name": u.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
        "avatarTemplate": avatar_template,
        "animatedAvatar": u.get("animated_avatar").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
        "primaryGroupName": u.get("primary_group_name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
        "flair": flair_obj,
        "flairName": flair_name,
        "flairUrl": flair_url,
        "flairBgColor": flair_bg,
        "flairColor": flair_fg,
        "flairGroupId": flair_gid,
        "trustLevel": u.get("trust_level").and_then(Value::as_i64),
        "admin": u.get("admin").and_then(Value::as_bool).unwrap_or(false),
        "moderator": u.get("moderator").and_then(Value::as_bool).unwrap_or(false),
    }))
}

fn builtin_linuxdo_category_fallback(cat_id: i64) -> Option<(&'static str, &'static str, Option<i64>)> {
    match cat_id {
        4 => Some(("开发调优", "32C3C3", None)),
        14 => Some(("资源荟萃", "12A89D", None)),
        42 => Some(("文档共建", "9CB6C4", None)),
        11 => Some(("搞七捻三", "3AB54A", None)),
        36 => Some(("福利羊毛", "E45735", None)),
        34 => Some(("前沿快讯", "BB8FCE", None)),
        27 => Some(("非我莫属", "A8C6FE", None)),
        10 => Some(("跳蚤市场", "ED207B", None)),
        32 => Some(("读书成诗", "E0D900", None)),
        46 => Some(("扬帆起航", "F7941D", None)),
        2 => Some(("运营反馈", "808281", None)),
        98 => Some(("国产替代", "D12C25", None)),
        95 => Some(("积分乐园", "E0D900", None)),
        92 => Some(("网络记忆", "F7941D", None)),
        102 => Some(("社区孵化", "F7941D", None)),
        110 => Some(("虫洞广场", "FF00F7", None)),
        108 => Some(("深海幽域", "12A89D", None)),
        94 => Some(("网盘资源", "16B176", Some(14))),
        49 => Some(("公告", "808281", None)),
        123 => Some(("悬赏", "F7941D", None)),
        30 => Some(("活动", "808281", None)),
        124 => Some(("模板", "808281", None)),
        _ => None,
    }
}

pub fn resolve_category_meta_fields(_scope: Option<&str>, cat_id: i64) -> (String, String, Option<i64>) {
    if let Some((name, color, parent)) = builtin_linuxdo_category_fallback(cat_id) {
        (name.to_string(), color.to_string(), parent)
    } else {
        (String::new(), "0E76BD".to_string(), None)
    }
}

pub fn resolve_optional_category_meta_fields(
    scope: Option<&str>,
    cat_id: Option<i64>,
) -> (String, String, Option<i64>) {
    match cat_id.filter(|&id| id > 0) {
        Some(id) => resolve_category_meta_fields(scope, id),
        None => (String::new(), String::new(), None),
    }
}

pub(crate) fn effective_reply_count(raw_reply_count: Option<i64>, posts_count: i64) -> i64 {
    raw_reply_count
        .unwrap_or(0)
        .max(posts_count.saturating_sub(1))
        .max(0)
}

pub fn has_next_topic_list_page(root: &Value, count: usize) -> bool {
    if count == 0 {
        return false;
    }
    let Some(list) = root.get("topic_list").and_then(Value::as_object) else {
        return false;
    };
    list.get("more_topics_url")
        .and_then(Value::as_str)
        .map(str::trim)
        .is_some_and(|s| !s.is_empty())
}

pub fn parse_topic_list_root(scope: Option<&str>, root: &Value, private_messages: bool) -> Vec<Value> {
    let mut users_by_id: HashMap<i64, Value> = HashMap::new();
    if let Some(users) = root.get("users").and_then(Value::as_array) {
        for u in users {
            if let Some(uid) = u.get("id").and_then(Value::as_i64) {
                if let Some(parsed) = parse_topic_user_json(scope, u) {
                    users_by_id.insert(uid, parsed);
                }
            }
        }
    }
    let Some(topics) = root
        .get("topic_list")
        .and_then(|tl| tl.get("topics"))
        .and_then(Value::as_array)
    else {
        return Vec::new();
    };

    let mut out = Vec::with_capacity(topics.len());
    for t in topics {
        let Some(id) = t.get("id").and_then(Value::as_i64).filter(|&v| v > 0) else {
            continue;
        };
        let Some(title) = t.get("title").and_then(Value::as_str) else {
            continue;
        };
        let mut poster_entries: Vec<(String, Value)> = Vec::new();
        if let Some(posters) = t.get("posters").and_then(Value::as_array) {
            for p in posters {
                if let Some(uid) = p.get("user_id").and_then(Value::as_i64) {
                    if let Some(user) = users_by_id.get(&uid) {
                        let desc = p
                            .get("description")
                            .and_then(Value::as_str)
                            .unwrap_or_default()
                            .to_string();
                        poster_entries.push((desc, user.clone()));
                    }
                }
            }
        }
        let op = poster_entries
            .iter()
            .find(|(desc, _)| {
                let l = desc.to_ascii_lowercase();
                l.contains("original poster") || desc.contains("原始") || l.contains("creator")
            })
            .map(|(_, u)| u.clone())
            .or_else(|| poster_entries.first().map(|(_, u)| u.clone()))
            .unwrap_or_else(|| {
                json!({
                    "id": 0,
                    "username": t.get("last_poster_username").and_then(Value::as_str).unwrap_or("linuxdo"),
                    "avatarTemplate": ""
                })
            });

        let participant_avatars: Vec<Value> = if private_messages {
            let pm_users: Vec<Value> = t
                .get("participants")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(|r| r.get("user_id").and_then(Value::as_i64))
                        .filter_map(|uid| users_by_id.get(&uid).cloned())
                        .collect()
                })
                .unwrap_or_default();
            if pm_users.is_empty() {
                poster_entries.iter().map(|(_, u)| u.clone()).collect()
            } else {
                pm_users
            }
        } else {
            poster_entries.iter().map(|(_, u)| u.clone()).collect()
        };

        let cat_id = t.get("category_id").and_then(Value::as_i64).filter(|&v| v > 0);
        let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);
        let tags = parse_tags_array(t.get("tags"));
        let created_iso = t
            .get("created_at")
            .and_then(Value::as_str)
            .unwrap_or_default();
        let last_posted_iso = t
            .get("bumped_at")
            .and_then(Value::as_str)
            .or_else(|| t.get("last_posted_at").and_then(Value::as_str))
            .unwrap_or(created_iso);
        let posts_count = t
            .get("posts_count")
            .and_then(Value::as_i64)
            .unwrap_or(1)
            .max(1);
        let highest_post_number = t
            .get("highest_post_number")
            .and_then(Value::as_i64)
            .unwrap_or(posts_count)
            .max(posts_count);
        let unread_posts = t
            .get("unread_posts")
            .and_then(Value::as_i64)
            .or_else(|| t.get("unread").and_then(Value::as_i64))
            .or_else(|| t.get("new_posts").and_then(Value::as_i64))
            .unwrap_or(0)
            .max(0);
        let excerpt = t
            .get("excerpt")
            .and_then(Value::as_str)
            .map(decode_html_snippet)
            .filter(|s| !s.is_empty());

        out.push(json!({
            "id": id,
            "title": title,
            "fancyTitle": t.get("fancy_title").and_then(Value::as_str).unwrap_or_default(),
            "slug": t.get("slug").and_then(Value::as_str).unwrap_or_default(),
            "postsCount": posts_count,
            "highestPostNumber": highest_post_number,
            "replyCount": effective_reply_count(t.get("reply_count").and_then(Value::as_i64), posts_count),
            "views": t.get("views").and_then(Value::as_i64).unwrap_or(0).max(0),
            "likeCount": t.get("like_count").and_then(Value::as_i64).unwrap_or(0).max(0),
            "categoryId": cat_id,
            "categoryName": cat_name,
            "categoryColorHex": cat_color,
            "tags": tags,
            "excerpt": excerpt,
            "pinned": t.get("pinned").and_then(Value::as_bool).unwrap_or(false)
                || t.get("pinned_globally").and_then(Value::as_bool).unwrap_or(false),
            "closed": t.get("closed").and_then(Value::as_bool).unwrap_or(false),
            "archived": t.get("archived").and_then(Value::as_bool).unwrap_or(false),
            "bookmarked": t.get("bookmarked").and_then(Value::as_bool).unwrap_or(false),
            "unseen": t.get("unseen").and_then(Value::as_bool).unwrap_or(false),
            "unreadPosts": unread_posts,
            "lastReadPostNumber": t.get("last_read_post_number").and_then(Value::as_i64),
            "hasAcceptedAnswer": t.get("has_accepted_answer").and_then(Value::as_bool).unwrap_or(false),
            "createdAt": created_iso,
            "lastPostedAt": last_posted_iso,
            "createdAtIso": created_iso,
            "lastPostedAtIso": last_posted_iso,
            "originalPoster": op,
            "participantAvatars": participant_avatars,
        }));
    }
    out
}

pub fn step_feed(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "build_custom_range_query" => {
            let after = params.get("afterDate").and_then(Value::as_str).unwrap_or_default();
            let before = params.get("beforeDate").and_then(Value::as_str).unwrap_or_default();
            let order = params.get("orderBy").and_then(Value::as_str).unwrap_or("likes");
            let cat = params.get("categorySlug").and_then(Value::as_str);
            let tag = params.get("tag").and_then(Value::as_str);
            match build_custom_range_query(after, before, order, cat, tag) {
                Ok(q) => DiscourseStepOutput::Done {
                    data: json!({ "query": q }),
                },
                Err(error) => DiscourseStepOutput::Error { error },
            }
        }
        "fetch_read_history_topics" => step_fetch_read_history_topics(scope, params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown feed op: {op}")),
        },
    }
}

fn step_fetch_read_history_topics(
    scope: Option<&str>,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let page = params.get("page").and_then(Value::as_i64).unwrap_or(0).max(0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let Some(resp) = http else {
        let mut url = format!("{LINUX_DO_ORIGIN}/read.json?no_definitions=true");
        if page > 0 {
            url.push_str(&format!("&page={page}"));
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_read_history_topics")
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
                "加载阅读历史失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(resp.status, &resp.body, false, false, "阅读历史响应无效"),
        };
    };
    let topics = parse_topic_list_root(scope, &root, false);
    let has_more = has_next_topic_list_page(&root, topics.len());
    DiscourseStepOutput::Done {
        data: json!({ "topics": topics, "hasMore": has_more }),
    }
}
