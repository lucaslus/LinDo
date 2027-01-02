use crate::discourse::error_codec::{
    decode_html_snippet, encode_url_component, is_discourse_unauthenticated, strip_html_tags,
};
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};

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

fn is_safe_search_filter_token(raw: &str, allow_category_sep: bool) -> bool {
    if raw.is_empty() || raw.len() > 128 || raw.contains("..") {
        return false;
    }
    let mut colon_count = 0usize;
    for (idx, c) in raw.char_indices() {
        if c.is_whitespace() || c.is_control() || matches!(c, '"' | '\'' | '\\' | '?' | '#' | '&') {
            return false;
        }
        if c == ':' {
            if !allow_category_sep {
                return false;
            }
            colon_count += 1;
            if colon_count > 1 || idx == 0 || idx + 1 >= raw.len() {
                return false;
            }
            continue;
        }
        if c == '/' && !allow_category_sep {
            return false;
        }
    }
    true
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

pub fn parse_topic_summary_from_obj(
    scope: Option<&str>,
    t: &Value,
    users_by_id: &HashMap<i64, Value>,
    private_messages: bool,
) -> Option<Value> {
    let id = t.get("id").and_then(Value::as_i64).filter(|&v| v > 0)?;
    let title = t
        .get("title")
        .and_then(Value::as_str)
        .or_else(|| t.get("fancy_title").and_then(Value::as_str))?;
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

    Some(json!({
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
        "pinned": !t.get("unpinned").and_then(Value::as_bool).unwrap_or(false)
            && (t.get("pinned").and_then(Value::as_bool).unwrap_or(false)
                || t.get("pinned_globally").and_then(Value::as_bool).unwrap_or(false)),
        "closed": t.get("closed").and_then(Value::as_bool).unwrap_or(false),
        "archived": t.get("archived").and_then(Value::as_bool).unwrap_or(false),
        "bookmarked": t.get("bookmarked").and_then(Value::as_bool).unwrap_or(false),
        "archetype": t.get("archetype").and_then(Value::as_str).unwrap_or_default(),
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
    }))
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
        if t.get("title").and_then(Value::as_str).is_none() {
            continue;
        }
        if let Some(parsed) = parse_topic_summary_from_obj(scope, t, &users_by_id, private_messages) {
            out.push(parsed);
        }
    }
    out
}

pub fn step_feed(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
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
        "fetch_topic_feed" => step_fetch_topic_feed(scope, params, step_state, http),
        "fetch_custom_range_top_topics" => step_fetch_custom_range_top_topics(scope, params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown feed op: {op}")),
        },
    }
}

fn is_safe_path_segment(raw: &str) -> bool {
    !raw.is_empty()
        && raw.len() <= 128
        && !raw.contains("..")
        && !raw.chars().any(|c| {
            c.is_whitespace() || c.is_control() || matches!(c, '?' | '#' | '\\' | '"' | '\'')
        })
}

fn build_feed_request_url(params: &Value) -> Result<(String, String), DiscourseError> {
    let sort = params
        .get("sort")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase)
        .unwrap_or_else(|| "latest".to_string());
    let page = params.get("page").and_then(Value::as_i64).unwrap_or(0).max(0);
    let category_id = params
        .get("categoryId")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);
    let category_slug = params
        .get("categorySlug")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_matches('/'))
        .filter(|s| !s.is_empty());
    let parent_category_slug = params
        .get("parentCategorySlug")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_matches('/'))
        .filter(|s| !s.is_empty());
    let tag = params
        .get("tag")
        .and_then(Value::as_str)
        .map(|s| s.trim().trim_start_matches('#').trim())
        .filter(|s| !s.is_empty());
    let top_period = params
        .get("topPeriod")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let order = params
        .get("order")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let max_posts = params
        .get("maxPosts")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);

    // Explicit `/l/latest.json` inside categories overrides any category custom `default_view`
    // (`top`/`hot`) to match Official Discourse Web's `最新` tab, while keeping `/latest.json`,
    // `/tag/{tag}.json`, and `/c/{slug}/{id}.json?order=created` intact.
    let sort_suffix = if matches!(sort.as_str(), "top" | "new" | "unread" | "hot")
        || (sort == "latest" && category_id.is_some() && order.is_none())
    {
        format!("/l/{sort}.json")
    } else {
        ".json".to_string()
    };

    let encoded_tag = match tag {
        Some(t) => {
            if !is_safe_path_segment(t) {
                return Err(DiscourseError::invalid_params("标签参数无效"));
            }
            Some(encode_url_component(t))
        }
        None => None,
    };

    let base_path = if let Some(cid) = category_id {
        let cat_prefix = match (parent_category_slug, category_slug) {
            (Some(parent), Some(slug)) if !slug.contains('/') => {
                if !is_safe_path_segment(parent) || !is_safe_path_segment(slug) {
                    return Err(DiscourseError::invalid_params("分类路径参数无效"));
                }
                format!(
                    "c/{}/{}/{cid}",
                    encode_url_component(parent),
                    encode_url_component(slug)
                )
            }
            (_, Some(slug)) => {
                if !is_safe_path_segment(slug) {
                    return Err(DiscourseError::invalid_params("分类路径参数无效"));
                }
                let encoded_slug = slug
                    .split('/')
                    .filter(|s| !s.is_empty())
                    .map(encode_url_component)
                    .collect::<Vec<_>>()
                    .join("/");
                format!("c/{encoded_slug}/{cid}")
            }
            _ => format!("c/{cid}"),
        };
        if let Some(et) = encoded_tag {
            format!("tags/{cat_prefix}/{et}{sort_suffix}")
        } else {
            format!("{cat_prefix}{sort_suffix}")
        }
    } else if let Some(et) = encoded_tag {
        format!("tag/{et}{sort_suffix}")
    } else {
        let safe_root = match sort.as_str() {
            "latest" | "top" | "new" | "unread" | "hot" | "read" | "posted" | "bookmarks" => {
                format!("{sort}.json")
            }
            _ => "latest.json".to_string(),
        };
        safe_root
    };

    let mut qs = vec!["no_definitions=true".to_string()];
    if sort == "top" {
        if let Some(p) = top_period {
            let safe_period = match p.to_ascii_lowercase().as_str() {
                "daily" | "weekly" | "monthly" | "quarterly" | "yearly" | "all" => {
                    p.to_ascii_lowercase()
                }
                _ => "daily".to_string(),
            };
            qs.push(format!("period={safe_period}"));
        }
    }
    if sort == "latest" {
        if let Some(o) = order {
            if is_safe_path_segment(o) {
                qs.push(format!("order={}", encode_url_component(o)));
            }
        }
    }
    if let Some(mp) = max_posts {
        qs.push(format!("max_posts={mp}"));
    }
    if page > 0 {
        qs.push(format!("page={page}"));
    }

    Ok((sort, format!("{LINUX_DO_ORIGIN}/{base_path}?{}", qs.join("&"))))
}

fn parse_follow_posts_into_topics(scope: Option<&str>, posts_arr: &[Value]) -> Vec<Value> {
    let mut seen_topics = HashSet::new();
    let mut out = Vec::with_capacity(posts_arr.len());
    for p in posts_arr {
        let topic_obj = p.get("topic").filter(|v| v.is_object());
        let user_obj = p.get("user").filter(|v| v.is_object());
        let tid = topic_obj
            .and_then(|t| t.get("id"))
            .and_then(Value::as_i64)
            .or_else(|| p.get("topic_id").and_then(Value::as_i64))
            .unwrap_or(0);
        if tid <= 0 || !seen_topics.insert(tid) {
            continue;
        }
        let raw_title = topic_obj
            .and_then(|t| t.get("title").and_then(Value::as_str))
            .filter(|s| !s.trim().is_empty())
            .or_else(|| p.get("title").and_then(Value::as_str).filter(|s| !s.trim().is_empty()))
            .or_else(|| {
                topic_obj
                    .and_then(|t| t.get("fancy_title").and_then(Value::as_str))
                    .filter(|s| !s.trim().is_empty())
            });
        let title = raw_title
            .map(decode_html_snippet)
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("话题 #{tid}"));
        let slug = topic_obj
            .and_then(|t| t.get("slug").and_then(Value::as_str))
            .or_else(|| p.get("slug").and_then(Value::as_str))
            .unwrap_or("topic");
        let cat_id = topic_obj
            .and_then(|t| t.get("category_id").and_then(Value::as_i64))
            .or_else(|| p.get("category_id").and_then(Value::as_i64))
            .filter(|&v| v > 0);
        let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);
        let post_number = p.get("post_number").and_then(Value::as_i64).unwrap_or(1).max(1);
        let posts_count = topic_obj
            .and_then(|t| t.get("posts_count").and_then(Value::as_i64))
            .unwrap_or(if post_number > 1 { 2 } else { 1 })
            .max(1);
        let highest_post_number = topic_obj
            .and_then(|t| t.get("highest_post_number").and_then(Value::as_i64))
            .unwrap_or(posts_count)
            .max(posts_count)
            .max(post_number);
        let reply_count = effective_reply_count(
            topic_obj.and_then(|t| t.get("reply_count").and_then(Value::as_i64)),
            posts_count,
        );
        let tags = parse_tags_array(topic_obj.and_then(|t| t.get("tags")).or_else(|| p.get("tags")));
        let excerpt_raw = p
            .get("excerpt")
            .and_then(Value::as_str)
            .filter(|s| !s.trim().is_empty())
            .or_else(|| p.get("cooked").and_then(Value::as_str))
            .unwrap_or_default();
        let excerpt_plain = decode_html_snippet(excerpt_raw);
        let excerpt: Option<String> = if excerpt_plain.is_empty() {
            None
        } else {
            Some(excerpt_plain.chars().take(180).collect())
        };
        let created_iso = p.get("created_at").and_then(Value::as_str).unwrap_or_default();
        let op = user_obj
            .and_then(|u| parse_topic_user_json(scope, u))
            .unwrap_or_else(|| {
                let uname = p
                    .get("username")
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .unwrap_or("linuxdo");
                json!({
                    "id": p.get("user_id").and_then(Value::as_i64).unwrap_or(0),
                    "userId": p.get("user_id").and_then(Value::as_i64).unwrap_or(0),
                    "username": uname,
                    "name": p.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
                    "avatarTemplate": p.get("avatar_template").and_then(Value::as_str).unwrap_or_default(),
                })
            });

        out.push(json!({
            "id": tid,
            "title": title,
            "fancyTitle": topic_obj.and_then(|t| t.get("fancy_title").and_then(Value::as_str)).unwrap_or_default(),
            "slug": slug,
            "postsCount": posts_count,
            "highestPostNumber": highest_post_number,
            "replyCount": reply_count,
            "views": topic_obj.and_then(|t| t.get("views").and_then(Value::as_i64)).unwrap_or(0).max(0),
            "likeCount": topic_obj.and_then(|t| t.get("like_count").and_then(Value::as_i64)).unwrap_or(0).max(0),
            "categoryId": cat_id,
            "categoryName": cat_name,
            "categoryColorHex": cat_color,
            "tags": tags,
            "excerpt": excerpt,
            "pinned": !topic_obj
                .and_then(|t| t.get("unpinned").and_then(Value::as_bool))
                .unwrap_or(false)
                && (topic_obj.and_then(|t| t.get("pinned").and_then(Value::as_bool)).unwrap_or(false)
                    || topic_obj.and_then(|t| t.get("pinned_globally").and_then(Value::as_bool)).unwrap_or(false)),
            "closed": topic_obj.and_then(|t| t.get("closed").and_then(Value::as_bool)).unwrap_or(false),
            "archived": topic_obj.and_then(|t| t.get("archived").and_then(Value::as_bool)).unwrap_or(false),
            "bookmarked": topic_obj.and_then(|t| t.get("bookmarked").and_then(Value::as_bool)).unwrap_or(false),
            "unseen": topic_obj.and_then(|t| t.get("unseen").and_then(Value::as_bool)).unwrap_or(false),
            "unreadPosts": 0,
            "lastReadPostNumber": topic_obj.and_then(|t| t.get("last_read_post_number").and_then(Value::as_i64)),
            "hasAcceptedAnswer": topic_obj.and_then(|t| t.get("has_accepted_answer").and_then(Value::as_bool)).unwrap_or(false),
            "createdAt": created_iso,
            "lastPostedAt": created_iso,
            "createdAtIso": created_iso,
            "lastPostedAtIso": created_iso,
            "originalPoster": op.clone(),
            "participantAvatars": [op],
        }));
    }
    out
}

fn step_fetch_topic_feed(
    scope: Option<&str>,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let sort = params
        .get("sort")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase)
        .unwrap_or_else(|| "latest".to_string());
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let single_attempt = params
        .get("singleAttempt")
        .and_then(Value::as_bool)
        .unwrap_or(false);

    if sort == "follow" {
        return step_fetch_follow_feed(scope, params, step_state, http, background, single_attempt);
    }

    let Some(resp) = http else {
        let (norm_sort, url) = match build_feed_request_url(params) {
            Ok(v) => v,
            Err(error) => return DiscourseStepOutput::Error { error },
        };
        let mut req = HttpRequestSpec::get(url, "fetch_topic_feed").with_background(background);
        if single_attempt {
            req = req.with_header("X-LinDo-Single-Attempt", "1");
        }
        return DiscourseStepOutput::Http {
            request: req,
            next_state: json!({ "stage": "standard", "sort": norm_sort }),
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
                "加载话题列表失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "话题列表响应格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let has_topics_array = root
        .get("topic_list")
        .and_then(|tl| tl.get("topics"))
        .and_then(Value::as_array)
        .is_some();
    if !has_topics_array {
        let msg = if sort == "top" {
            "排行榜响应不完整，请稍后重试"
        } else if sort == "hot" {
            "热门话题响应不完整，请稍后重试"
        } else {
            "话题列表响应缺少 topic_list.topics"
        };
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, msg);
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    }
    let topics = parse_topic_list_root(scope, &root, false);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("standard");
    let page = params.get("page").and_then(Value::as_i64).unwrap_or(0);
    let has_category = params
        .get("categoryId")
        .and_then(Value::as_i64)
        .is_some_and(|v| v > 0);
    // LD-199: Discourse `/c/{slug}/{cid}/l/new.json` returns an empty list for muted categories
    // (e.g. 跳蚤市场). Fall back once to `order=created` so muted categories still show newest topics.
    if stage == "standard" && sort == "new" && has_category && page == 0 && topics.is_empty() {
        let mut fallback_params = params.clone();
        if let Some(obj) = fallback_params.as_object_mut() {
            obj.insert("sort".to_string(), json!("latest"));
            obj.insert("order".to_string(), json!("created"));
        }
        if let Ok((_, fallback_url)) = build_feed_request_url(&fallback_params) {
            let mut req =
                HttpRequestSpec::get(fallback_url, "fetch_topic_feed_muted_new_fallback")
                    .with_background(background);
            if single_attempt {
                req = req.with_header("X-LinDo-Single-Attempt", "1");
            }
            return DiscourseStepOutput::Http {
                request: req,
                next_state: json!({ "stage": "muted_new_fallback", "sort": "new" }),
            };
        }
    }
    let has_more = has_next_topic_list_page(&root, topics.len());
    let more_url = root
        .get("topic_list")
        .and_then(|tl| tl.get("more_topics_url"))
        .and_then(Value::as_str);
    DiscourseStepOutput::Done {
        data: json!({
            "topics": topics,
            "hasMore": has_more,
            "moreTopicsUrl": more_url,
            "sourceFormat": "topic_list",
            "mutedCategoryNewFallback": stage == "muted_new_fallback",
        }),
    }
}

fn step_fetch_follow_feed(
    scope: Option<&str>,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    background: bool,
    single_attempt: bool,
) -> DiscourseStepOutput {
    let username = params
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if username.is_empty() || username.eq_ignore_ascii_case("linuxdo_user") {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(401, "", false, true, "请先登录账号查看关注动态"),
        };
    }
    let page = params.get("page").and_then(Value::as_i64).unwrap_or(0).max(0);
    let created_before = params
        .get("createdBefore")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let allow_fallbacks = params
        .get("allowFollowFallbacks")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let encoded_user = encode_url_component(username);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("posts");

    let make_req = |url: String, tag: &'static str| {
        let mut req = HttpRequestSpec::get(url, tag).with_background(background);
        if single_attempt {
            req = req.with_header("X-LinDo-Single-Attempt", "1");
        }
        req
    };

    match (stage, http) {
        (_, None) => {
            let mut url = format!("{LINUX_DO_ORIGIN}/follow/posts/{encoded_user}.json?limit=30");
            if let Some(cursor) = created_before {
                url.push_str(&format!("&created_before={}", encode_url_component(cursor)));
            }
            DiscourseStepOutput::Http {
                request: make_req(url, "fetch_follow_feed_posts"),
                next_state: json!({ "stage": "posts" }),
            }
        }
        ("posts", Some(resp))
            if allow_fallbacks && resp.status == 404 && !resp.is_challenge && !resp.is_unauthenticated =>
        {
            let offset = if page > 0 {
                format!("?offset={}", page * 20)
            } else {
                String::new()
            };
            DiscourseStepOutput::Http {
                request: make_req(
                    format!("{LINUX_DO_ORIGIN}/u/{encoded_user}/follow/feed.json{offset}"),
                    "fetch_follow_feed_legacy",
                ),
                next_state: json!({ "stage": "u_feed" }),
            }
        }
        ("u_feed", Some(resp))
            if allow_fallbacks && resp.status == 404 && !resp.is_challenge && !resp.is_unauthenticated =>
        {
            let qs = if page > 0 {
                format!("?no_definitions=true&page={page}")
            } else {
                "?no_definitions=true".to_string()
            };
            DiscourseStepOutput::Http {
                request: make_req(
                    format!("{LINUX_DO_ORIGIN}/follow.json{qs}"),
                    "fetch_follow_feed_root",
                ),
                next_state: json!({ "stage": "root_follow" }),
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
                let mut err =
                    DiscourseError::from_http(resp.status, &resp.body, false, false, "关注动态响应无效");
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            if let Some(posts_arr) = root
                .get("posts")
                .and_then(Value::as_array)
                .or_else(|| root.get("feed").and_then(Value::as_array))
            {
                let has_more_flag = root
                    .get("extras")
                    .and_then(|e| e.get("has_more"))
                    .and_then(Value::as_bool)
                    .unwrap_or(false);
                let next_cursor = posts_arr
                    .last()
                    .and_then(|p| p.get("created_at").and_then(Value::as_str))
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(ToOwned::to_owned);
                let topics = parse_follow_posts_into_topics(scope, posts_arr);
                let has_more = has_more_flag && next_cursor.is_some();
                return DiscourseStepOutput::Done {
                    data: json!({
                        "topics": topics,
                        "hasMore": has_more,
                        "nextCursor": next_cursor,
                        "sourceFormat": "follow_posts",
                    }),
                };
            }
            if root.get("topic_list").is_some_and(Value::is_object) {
                let topics = parse_topic_list_root(scope, &root, false);
                let has_more = has_next_topic_list_page(&root, topics.len());
                return DiscourseStepOutput::Done {
                    data: json!({
                        "topics": topics,
                        "hasMore": has_more,
                        "nextCursor": if has_more { Some("") } else { None::<&str> },
                        "sourceFormat": "topic_list",
                    }),
                };
            }
            let mut err =
                DiscourseError::from_http(resp.status, &resp.body, false, false, "关注动态响应格式无效");
            err.code = "invalid_payload".to_string();
            DiscourseStepOutput::Error { error: err }
        }
    }
}

fn build_flexible_custom_range_query(params: &Value) -> Result<String, DiscourseError> {
    let allow_partial = params
        .get("allowPartialDates")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let after = params.get("afterDate").and_then(Value::as_str).unwrap_or_default().trim();
    let before = params.get("beforeDate").and_then(Value::as_str).unwrap_or_default().trim();
    let order = params.get("orderBy").and_then(Value::as_str).unwrap_or("likes");
    let cat = params.get("categorySlug").and_then(Value::as_str);
    let tag = params.get("tag").and_then(Value::as_str);
    if !allow_partial {
        return build_custom_range_query(after, before, order, cat, tag);
    }
    let mut parts = vec!["in:first".to_string()];
    if is_iso_yyyy_mm_dd(after) {
        parts.push(format!("after:{after}"));
    }
    if is_iso_yyyy_mm_dd(before) {
        parts.push(format!("before:{before}"));
    }
    if let Some(c) = cat
        .map(|s| s.trim().trim_start_matches('#').trim_matches('/'))
        .filter(|s| !s.is_empty())
    {
        if !is_safe_search_filter_token(c, true) {
            return Err(DiscourseError::invalid_params("分类筛选参数无效"));
        }
        parts.push(format!("category:{c}"));
    }
    if let Some(t) = tag
        .map(|s| s.trim().trim_start_matches('#').trim())
        .filter(|s| !s.is_empty())
    {
        if !is_safe_search_filter_token(t, false) {
            return Err(DiscourseError::invalid_params("标签筛选参数无效"));
        }
        parts.push(format!("tags:{t}"));
    }
    let clean_order = match order.trim().to_ascii_lowercase().as_str() {
        "views" => "views",
        "posts" => "posts",
        _ => "likes",
    };
    parts.push(format!("order:{clean_order}"));
    Ok(parts.join(" "))
}

fn step_fetch_custom_range_top_topics(
    scope: Option<&str>,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let page = params.get("page").and_then(Value::as_i64).unwrap_or(1).max(1);
    let query = match build_flexible_custom_range_query(params) {
        Ok(q) => q,
        Err(error) => return DiscourseStepOutput::Error { error },
    };
    let Some(resp) = http else {
        let url = format!(
            "{LINUX_DO_ORIGIN}/search.json?q={}&page={page}",
            encode_url_component(&query).replace("%20", "+")
        );
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_custom_range_top_topics")
                .with_background(true),
            next_state: json!({ "stage": "done", "query": query }),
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
                "加载自定义时间排行失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err =
            DiscourseError::from_http(resp.status, &resp.body, false, false, "自定义排行响应格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };

    let mut topics_by_id: HashMap<i64, &Value> = HashMap::new();
    let mut topic_order: Vec<i64> = Vec::new();
    if let Some(arr) = root.get("topics").and_then(Value::as_array) {
        for t in arr {
            if let Some(tid) = t.get("id").and_then(Value::as_i64).filter(|&v| v > 0) {
                if !topics_by_id.contains_key(&tid) {
                    topic_order.push(tid);
                }
                topics_by_id.insert(tid, t);
            }
        }
    }
    let mut users_by_id: HashMap<i64, Value> = HashMap::new();
    let mut users_by_name: HashMap<String, Value> = HashMap::new();
    if let Some(arr) = root.get("users").and_then(Value::as_array) {
        for u in arr {
            if let Some(parsed) = parse_topic_user_json(scope, u) {
                if let Some(uid) = parsed.get("id").and_then(Value::as_i64).filter(|&v| v > 0) {
                    users_by_id.insert(uid, parsed.clone());
                }
                if let Some(uname) = parsed.get("username").and_then(Value::as_str) {
                    users_by_name.insert(uname.to_ascii_lowercase(), parsed);
                }
            }
        }
    }

    let mut first_post_by_tid: HashMap<i64, &Value> = HashMap::new();
    let mut ordered_tids: Vec<i64> = Vec::new();
    let mut seen_tids: HashSet<i64> = HashSet::new();
    if let Some(posts) = root.get("posts").and_then(Value::as_array) {
        for p in posts {
            if let Some(tid) = p.get("topic_id").and_then(Value::as_i64).filter(|&v| v > 0) {
                if seen_tids.insert(tid) {
                    ordered_tids.push(tid);
                }
                let is_op = p.get("post_number").and_then(Value::as_i64) == Some(1);
                if !first_post_by_tid.contains_key(&tid) || is_op {
                    first_post_by_tid.insert(tid, p);
                }
            }
        }
    }
    for tid in topic_order {
        if seen_tids.insert(tid) {
            ordered_tids.push(tid);
        }
    }

    let mut out = Vec::with_capacity(ordered_tids.len());
    for tid in ordered_tids {
        let t = topics_by_id.get(&tid).copied();
        let p = first_post_by_tid.get(&tid).copied();
        let raw_title = t
            .and_then(|x| x.get("title").and_then(Value::as_str))
            .filter(|s| !s.trim().is_empty())
            .or_else(|| t.and_then(|x| x.get("fancy_title").and_then(Value::as_str)).filter(|s| !s.trim().is_empty()))
            .or_else(|| p.and_then(|x| x.get("topic_title_headline").and_then(Value::as_str)).filter(|s| !s.trim().is_empty()));
        let title = raw_title
            .map(|s| decode_html_snippet(&strip_html_tags(s)))
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("话题 #{tid}"));
        let cat_id = t
            .and_then(|x| x.get("category_id").and_then(Value::as_i64))
            .filter(|&v| v > 0);
        let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);
        let posts_count = t
            .and_then(|x| x.get("posts_count").and_then(Value::as_i64))
            .unwrap_or(1)
            .max(1);
        let highest_post_number = t
            .and_then(|x| x.get("highest_post_number").and_then(Value::as_i64))
            .unwrap_or(posts_count)
            .max(posts_count);
        let reply_count = effective_reply_count(
            t.and_then(|x| x.get("reply_count").and_then(Value::as_i64)),
            posts_count,
        );
        let like_count = t
            .and_then(|x| x.get("like_count").and_then(Value::as_i64))
            .unwrap_or(0)
            .max(p.and_then(|x| x.get("like_count").and_then(Value::as_i64)).unwrap_or(0))
            .max(0);
        let excerpt_raw = p
            .and_then(|x| x.get("blurb").and_then(Value::as_str))
            .filter(|s| !s.trim().is_empty())
            .or_else(|| t.and_then(|x| x.get("excerpt").and_then(Value::as_str)))
            .unwrap_or_default();
        let excerpt_clean = decode_html_snippet(&strip_html_tags(excerpt_raw));
        let excerpt: Option<String> = if excerpt_clean.is_empty() {
            None
        } else {
            Some(excerpt_clean.chars().take(180).collect())
        };
        let created_iso = t
            .and_then(|x| x.get("created_at").and_then(Value::as_str))
            .or_else(|| p.and_then(|x| x.get("created_at").and_then(Value::as_str)))
            .unwrap_or_default();
        let last_posted_iso = t
            .and_then(|x| x.get("bumped_at").and_then(Value::as_str))
            .or_else(|| t.and_then(|x| x.get("last_posted_at").and_then(Value::as_str)))
            .unwrap_or(created_iso);

        let poster_from_topic = t
            .and_then(|x| x.get("posters").and_then(Value::as_array))
            .and_then(|arr| {
                arr.iter()
                    .find_map(|item| {
                        let desc = item.get("description").and_then(Value::as_str).unwrap_or_default().to_ascii_lowercase();
                        if desc.contains("original poster") || desc.contains("creator") {
                            item.get("user_id").and_then(Value::as_i64).and_then(|uid| users_by_id.get(&uid)).cloned()
                        } else {
                            None
                        }
                    })
                    .or_else(|| {
                        arr.first()
                            .and_then(|item| item.get("user_id").and_then(Value::as_i64))
                            .and_then(|uid| users_by_id.get(&uid))
                            .cloned()
                    })
            });
        let op = poster_from_topic.unwrap_or_else(|| {
            let uname = p
                .and_then(|x| x.get("username").and_then(Value::as_str))
                .filter(|s| !s.trim().is_empty())
                .or_else(|| t.and_then(|x| x.get("last_poster_username").and_then(Value::as_str)).filter(|s| !s.trim().is_empty()))
                .unwrap_or("linuxdo");
            let post_tpl = p
                .and_then(|x| x.get("avatar_template").and_then(Value::as_str))
                .unwrap_or_default();
            if let Some(cached) = users_by_name.get(&uname.to_ascii_lowercase()) {
                let mut merged = cached.clone();
                if merged.get("avatarTemplate").and_then(Value::as_str).unwrap_or_default().is_empty() && !post_tpl.is_empty() {
                    merged["avatarTemplate"] = json!(post_tpl);
                }
                merged
            } else {
                json!({
                    "id": p.and_then(|x| x.get("user_id").and_then(Value::as_i64)).unwrap_or(0),
                    "userId": p.and_then(|x| x.get("user_id").and_then(Value::as_i64)).unwrap_or(0),
                    "username": uname,
                    "name": p.and_then(|x| x.get("name").and_then(Value::as_str)).map(str::trim).filter(|s| !s.is_empty()),
                    "avatarTemplate": post_tpl,
                })
            }
        });

        out.push(json!({
            "id": tid,
            "title": title,
            "fancyTitle": t.and_then(|x| x.get("fancy_title").and_then(Value::as_str)).unwrap_or_default(),
            "slug": t.and_then(|x| x.get("slug").and_then(Value::as_str)).unwrap_or("topic"),
            "postsCount": posts_count,
            "highestPostNumber": highest_post_number,
            "replyCount": reply_count,
            "views": t.and_then(|x| x.get("views").and_then(Value::as_i64)).unwrap_or(0).max(0),
            "likeCount": like_count,
            "categoryId": cat_id,
            "categoryName": cat_name,
            "categoryColorHex": cat_color,
            "tags": parse_tags_array(t.and_then(|x| x.get("tags"))),
            "excerpt": excerpt,
            "pinned": false,
            "closed": t.and_then(|x| x.get("closed").and_then(Value::as_bool)).unwrap_or(false),
            "archived": t.and_then(|x| x.get("archived").and_then(Value::as_bool)).unwrap_or(false),
            "bookmarked": t.and_then(|x| x.get("bookmarked").and_then(Value::as_bool)).unwrap_or(false),
            "unseen": t.and_then(|x| x.get("unseen").and_then(Value::as_bool)).unwrap_or(false),
            "unreadPosts": t.and_then(|x| x.get("unread_posts").and_then(Value::as_i64)).unwrap_or(0).max(0),
            "lastReadPostNumber": t.and_then(|x| x.get("last_read_post_number").and_then(Value::as_i64)),
            "hasAcceptedAnswer": t.and_then(|x| x.get("has_accepted_answer").and_then(Value::as_bool)).unwrap_or(false),
            "createdAt": created_iso,
            "lastPostedAt": last_posted_iso,
            "createdAtIso": created_iso,
            "lastPostedAtIso": last_posted_iso,
            "originalPoster": op.clone(),
            "participantAvatars": [op],
        }));
    }

    let has_more = root
        .get("grouped_search_result")
        .and_then(|g| g.get("more_full_page_results"))
        .and_then(Value::as_bool)
        .unwrap_or(false);
    DiscourseStepOutput::Done {
        data: json!({
            "topics": out,
            "hasMore": has_more,
            "query": query,
        }),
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
