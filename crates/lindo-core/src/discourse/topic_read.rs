use crate::discourse::error_codec::{
    decode_html_entities, decode_html_snippet, encode_url_component, is_discourse_unauthenticated,
    strip_html_tags,
};
use crate::discourse::feed::{
    effective_reply_count, parse_tags_array, parse_topic_user_json,
    resolve_optional_category_meta_fields,
};
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};

pub fn localize_small_action_code(action_code: &str) -> &'static str {
    match action_code.trim().to_ascii_lowercase().as_str() {
        "closed.enabled" => "已关闭此话题",
        "closed.disabled" => "重新打开了该话题",
        "autoclosed.enabled" => "话题已自动关闭",
        "autoclosed.disabled" => "话题已自动重新打开",
        "archived.enabled" => "归档了该话题",
        "archived.disabled" => "取消归档了该话题",
        "pinned.enabled" => "置顶了该话题",
        "pinned.disabled" => "取消置顶了该话题",
        "pinned_globally.enabled" => "全局置顶了该话题",
        "pinned_globally.disabled" => "取消了全局置顶",
        "banner.enabled" => "设为横幅公告",
        "banner.disabled" => "取消了横幅公告",
        "visible.enabled" => "公开列出了该话题",
        "visible.disabled" => "隐藏了该话题",
        "split_topic" => "拆分了该话题",
        "invited_user" => "邀请了新成员加入",
        "invited_group" => "邀请了群组加入",
        "removed_user" => "移除了参与者",
        "removed_group" => "移除了群组",
        "user_left" => "退出了此对话",
        "public_topic" => "将话题设为公开",
        "private_topic" => "将话题转为私信",
        "category_changed" => "修改了话题分类",
        "tags_changed" => "更新了话题标签",
        "title_changed" => "修改了话题标题",
        _ => "系统状态变更",
    }
}

pub fn is_lottery_topic_tags(tags: &[String]) -> bool {
    tags.iter().any(|raw| {
        let t = raw.trim();
        t == "抽奖" || t.eq_ignore_ascii_case("lottery")
    })
}

/// Linear UTF-8-safe lottery reply-cost extractor matching Android `LotteryReplyCost.kt` 1:1.
pub fn resolve_topic_reply_cost(
    api_reply_cost: Option<i64>,
    tags: &[String],
    op_post_cooked_or_plain: Option<&str>,
) -> i64 {
    if let Some(c) = api_reply_cost.filter(|&v| v > 0) {
        return c;
    }
    if !is_lottery_topic_tags(tags) {
        return 0;
    }
    let Some(raw) = op_post_cooked_or_plain.filter(|s| !s.trim().is_empty()) else {
        return 0;
    };
    let plain = decode_html_entities(&strip_html_tags(raw)).replace('\u{00A0}', " ");
    let markers = ["社区点数", "社区积分"];
    let verbs = ["扣除", "消耗", "扣"];
    let mut best_match: Option<(usize, i64)> = None;
    for marker in markers {
        let mut search_from = 0usize;
        while let Some(rel) = plain[search_from..].find(marker) {
            let marker_idx = search_from + rel;
            let before = plain[..marker_idx].trim_end();
            let digits_start = before
                .char_indices()
                .rev()
                .take_while(|(_, ch)| ch.is_ascii_digit())
                .last()
                .map(|(i, _)| i);
            if let Some(ds) = digits_start {
                let num_str = &before[ds..];
                if !num_str.is_empty() && num_str.len() <= 4 {
                    if let Ok(val) = num_str.parse::<i64>() {
                        if val > 0 {
                            let prefix = before[..ds].trim_end();
                            if verbs.iter().any(|v| prefix.ends_with(v)) {
                                if best_match.is_none_or(|(prev_idx, _)| marker_idx < prev_idx) {
                                    best_match = Some((marker_idx, val));
                                }
                            }
                        }
                    }
                }
            }
            search_from = marker_idx + marker.len();
        }
    }
    best_match.map(|(_, val)| val).unwrap_or(0)
}

/// Pure helper matching Android `TopicTailRefresh.extractNewTailIds`.
pub fn extract_new_tail_ids(loaded_ids: &[i64], candidate_ids: &[i64], batch_limit: usize) -> Vec<i64> {
    let loaded: HashSet<i64> = loaded_ids.iter().copied().collect();
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for &id in candidate_ids {
        if id <= 0 || loaded.contains(&id) || !seen.insert(id) {
            continue;
        }
        out.push(id);
        if out.len() >= batch_limit {
            break;
        }
    }
    out
}

/// Parse a Discourse poll array + user votes map into canonical cross-platform poll DTOs.
pub fn parse_polls_on_post(post: &Value) -> Vec<Value> {
    let Some(polls) = post.get("polls").and_then(Value::as_array) else {
        return Vec::new();
    };
    let votes_map = post.get("polls_votes").and_then(Value::as_object);
    let mut out = Vec::with_capacity(polls.len());
    for pl in polls {
        let Some(raw_opts) = pl.get("options").and_then(Value::as_array) else {
            continue;
        };
        if raw_opts.is_empty() {
            continue;
        }
        let name = pl
            .get("name")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("poll");
        let poll_type = pl
            .get("type")
            .and_then(Value::as_str)
            .unwrap_or("regular");
        let status = pl
            .get("status")
            .and_then(Value::as_str)
            .unwrap_or("open");
        let results_mode = pl
            .get("results")
            .and_then(Value::as_str)
            .unwrap_or("always");
        let my_votes: Vec<String> = votes_map
            .and_then(|m| m.get(name))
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
        let options: Vec<Value> = raw_opts
            .iter()
            .filter_map(|o| {
                let oid = o
                    .get("id")
                    .and_then(|v| {
                        v.as_str()
                            .map(|s| s.trim().to_string())
                            .or_else(|| v.as_i64().map(|n| n.to_string()))
                    })
                    .filter(|s| !s.is_empty())?;
                let html = o.get("html").and_then(Value::as_str).unwrap_or_default();
                let text = decode_html_snippet(html);
                let votes = o.get("votes").and_then(Value::as_i64).unwrap_or(0).max(0);
                Some(json!({
                    "id": oid,
                    "html": html,
                    "text": text,
                    "votes": votes,
                }))
            })
            .collect();
        if options.is_empty() {
            continue;
        }
        out.push(json!({
            "name": name,
            "pollType": poll_type,
            "status": status,
            "resultsMode": results_mode,
            "voters": pl.get("voters").and_then(Value::as_i64).unwrap_or(0).max(0),
            "myVotes": my_votes,
            "options": options,
            "min": pl.get("min").and_then(Value::as_i64),
            "max": pl.get("max").and_then(Value::as_i64),
            "title": pl.get("title").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
            "public": pl.get("public").and_then(Value::as_bool).unwrap_or(false),
            "close": pl.get("close").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
            "canVote": pl.get("can_vote").or_else(|| pl.get("canVote")).and_then(Value::as_bool),
        }));
    }
    out
}

pub fn build_badge_lookup_maps(
    root: &Value,
) -> (
    HashMap<i64, Value>,
    HashMap<i64, Vec<Value>>,
    HashMap<i64, Vec<Value>>,
) {
    let mut badges_by_id: HashMap<i64, Value> = HashMap::new();
    let collect_defs = |val: Option<&Value>, out: &mut HashMap<i64, Value>| {
        match val {
            Some(Value::Array(arr)) => {
                for b in arr {
                    if let Some(bid) = b.get("id").and_then(Value::as_i64).filter(|&v| v > 0) {
                        out.insert(bid, b.clone());
                    }
                }
            }
            Some(Value::Object(map)) => {
                for (k, b) in map {
                    let bid = b
                        .get("id")
                        .and_then(Value::as_i64)
                        .filter(|&v| v > 0)
                        .or_else(|| k.parse::<i64>().ok().filter(|&v| v > 0));
                    if let Some(bid) = bid {
                        out.insert(bid, b.clone());
                    }
                }
            }
            _ => {}
        }
    };
    collect_defs(root.get("badges"), &mut badges_by_id);
    if let Some(ps) = root.get("post_stream") {
        collect_defs(ps.get("badges"), &mut badges_by_id);
    }
    for container in [Some(root), root.get("post_stream")] {
        if let Some(ub_obj) = container.and_then(|c| c.get("user_badges")).and_then(Value::as_object) {
            collect_defs(ub_obj.get("badges"), &mut badges_by_id);
        }
    }

    let mut by_post: HashMap<i64, Vec<Value>> = HashMap::new();
    let mut by_user: HashMap<i64, Vec<Value>> = HashMap::new();
    for container in [Some(root), root.get("post_stream")] {
        let Some(ub_val) = container.and_then(|c| c.get("user_badges")) else {
            continue;
        };
        if let Some(arr) = ub_val.as_array() {
            for ub in arr {
                let Some(bid) = ub.get("badge_id").and_then(Value::as_i64).filter(|&v| v > 0) else {
                    continue;
                };
                let Some(b) = badges_by_id.get(&bid) else {
                    continue;
                };
                let normalized = normalize_badge_item(b, Some(ub));
                if let Some(pid) = ub.get("post_id").and_then(Value::as_i64).filter(|&v| v > 0) {
                    by_post.entry(pid).or_default().push(normalized.clone());
                }
                if let Some(uid) = ub.get("user_id").and_then(Value::as_i64).filter(|&v| v > 0) {
                    by_user.entry(uid).or_default().push(normalized);
                }
            }
        } else if let Some(ub_obj) = ub_val.as_object() {
            // Discourse `discourse-user-badges` topic payload: `{ badges: [...], users: [{ id, badge_ids }] | { "123": { id, badge_ids } } }`
            let user_entries: Vec<&Value> = match ub_obj.get("users") {
                Some(Value::Array(arr)) => arr.iter().collect(),
                Some(Value::Object(map)) => map.values().collect(),
                _ => Vec::new(),
            };
            for ur in user_entries {
                let Some(uid) = ur.get("id").and_then(Value::as_i64).filter(|&v| v > 0) else {
                    continue;
                };
                let Some(ids) = ur.get("badge_ids").and_then(Value::as_array) else {
                    continue;
                };
                let mut seen = HashSet::new();
                let mut list: Vec<Value> = Vec::new();
                let mut highest_trust_id: i64 = 0;
                for raw_id in ids {
                    let Some(bid) = raw_id.as_i64().filter(|&v| v > 0) else {
                        continue;
                    };
                    if !seen.insert(bid) {
                        continue;
                    }
                    let Some(def) = badges_by_id.get(&bid) else {
                        continue;
                    };
                    let item = normalize_badge_item(def, None);
                    let grp = item.get("badgeGroupingId").and_then(Value::as_i64).unwrap_or(0);
                    if grp == 4 && (1..=4).contains(&bid) && bid > highest_trust_id {
                        highest_trust_id = bid;
                    }
                    list.push(item);
                }
                if highest_trust_id > 0 {
                    list.retain(|item| {
                        let bid = item.get("id").and_then(Value::as_i64).unwrap_or(0);
                        let grp = item.get("badgeGroupingId").and_then(Value::as_i64).unwrap_or(0);
                        !(grp == 4 && (1..=4).contains(&bid) && bid != highest_trust_id)
                    });
                }
                if !list.is_empty() {
                    by_user.insert(uid, list);
                }
            }
        }
    }
    (badges_by_id, by_post, by_user)
}

fn normalize_badge_item(b: &Value, ub: Option<&Value>) -> Value {
    let id = b.get("id").and_then(Value::as_i64).unwrap_or(0);
    let badge_type_id = b.get("badge_type_id").and_then(Value::as_i64).unwrap_or(3);
    let badge_grouping_id = b.get("badge_grouping_id").and_then(Value::as_i64).unwrap_or(0);
    json!({
        "id": id,
        "name": b.get("name").and_then(Value::as_str).unwrap_or_default(),
        "description": decode_html_snippet(b.get("description").and_then(Value::as_str).unwrap_or_default()),
        "longDescription": decode_html_snippet(b.get("long_description").and_then(Value::as_str).unwrap_or_default()),
        "slug": b.get("slug").and_then(Value::as_str).unwrap_or_default(),
        "icon": b.get("icon").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "imageUrl": b.get("image_url").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
        "badgeTypeId": badge_type_id,
        "badgeGroupingId": badge_grouping_id,
        "grantCount": b.get("grant_count").and_then(Value::as_i64).unwrap_or(0),
        "allowTitle": b.get("allow_title").and_then(Value::as_bool).unwrap_or(false),
        "userBadgeId": ub.and_then(|u| u.get("id")).and_then(Value::as_i64),
        "grantedAt": ub.and_then(|u| u.get("granted_at")).and_then(Value::as_str),
        "count": ub.and_then(|u| u.get("count")).and_then(Value::as_i64).unwrap_or(1),
    })
}

/// Canonical Discourse post parser shared across Desktop, Android, HarmonyOS, and iOS.
pub fn parse_post_json(
    p: &Value,
    badges_by_id: &HashMap<i64, Value>,
    user_badges_by_post: &HashMap<i64, Vec<Value>>,
    user_badges_by_user: &HashMap<i64, Vec<Value>>,
    last_read_post_number: Option<i64>,
    topic_owner_username: Option<&str>,
) -> Value {
    let id = p.get("id").and_then(Value::as_i64).unwrap_or(0);
    let topic_id = p.get("topic_id").and_then(Value::as_i64).unwrap_or(0);
    let post_number = p.get("post_number").and_then(Value::as_i64).unwrap_or(1).max(1);
    let username = p
        .get("username")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("linuxdo");
    let display_name = p
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| {
            p.get("display_username")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
        })
        .unwrap_or(username);

    let flair_url = p.get("flair_url").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty());
    let flair_name = p.get("flair_name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty());
    let flair_bg = p.get("flair_bg_color").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty());
    let flair_fg = p.get("flair_color").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty());
    let flair_gid = p.get("flair_group_id").and_then(Value::as_i64);
    let flair = if flair_url.is_some()
        || flair_name.is_some()
        || flair_bg.is_some()
        || flair_fg.is_some()
        || flair_gid.is_some()
    {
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

    let user_status = p
        .get("user_status")
        .filter(|v| v.is_object())
        .and_then(|st| {
            let emoji = st.get("emoji").and_then(Value::as_str).map(str::trim).unwrap_or_default();
            let desc = st
                .get("description")
                .and_then(Value::as_str)
                .map(str::trim)
                .unwrap_or_default();
            if emoji.is_empty() && desc.is_empty() {
                None
            } else {
                Some(json!({ "emoji": emoji, "description": desc }))
            }
        });

    let mut like_count: i64 = 0;
    let mut actions_like_count: i64 = p.get("like_count").and_then(Value::as_i64).unwrap_or(0).max(0);
    let mut liked_by_me = false;
    let mut server_can_like: Option<bool> = None;
    let mut can_like = false;
    if let Some(actions) = p.get("actions_summary").and_then(Value::as_array) {
        for act in actions {
            if act.get("id").and_then(Value::as_i64) == Some(2) {
                like_count = act.get("count").and_then(Value::as_i64).unwrap_or(0).max(0);
                actions_like_count = like_count;
                liked_by_me = act.get("acted").and_then(Value::as_bool).unwrap_or(false);
                server_can_like = act.get("can_act").and_then(Value::as_bool);
                can_like = server_can_like.unwrap_or(false);
                break;
            }
        }
    }

    let reactions: Vec<Value> = p
        .get("reactions")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|r| {
                    let rid = r
                        .get("id")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())?;
                    let cnt = r.get("count").and_then(Value::as_i64).unwrap_or(0).max(0);
                    if cnt <= 0 {
                        return None;
                    }
                    Some(json!({ "id": rid, "count": cnt }))
                })
                .collect()
        })
        .unwrap_or_default();

    let current_user_reaction_id = p
        .get("current_user_reaction")
        .and_then(|cur| cur.get("id"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let current_user_used_main_reaction = p
        .get("current_user_used_main_reaction")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if current_user_reaction_id == Some("heart") {
        liked_by_me = true;
    }
    if like_count == 0 {
        if let Some(heart_cnt) = reactions
            .iter()
            .find(|r| r.get("id").and_then(Value::as_str) == Some("heart"))
            .and_then(|r| r.get("count").and_then(Value::as_i64))
        {
            like_count = heart_cnt;
        }
    }

    let has_boosts_field = p.get("boosts").is_some_and(Value::is_array);
    let server_can_boost = p.get("can_boost").and_then(Value::as_bool);
    let boosts: Vec<Value> = p
        .get("boosts")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|b| {
                    let bid = b.get("id").and_then(Value::as_i64).unwrap_or(0);
                    let cooked = b.get("cooked").and_then(Value::as_str).unwrap_or_default();
                    let raw = b
                        .get("raw")
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                        .map(ToOwned::to_owned)
                        .unwrap_or_else(|| decode_html_snippet(cooked));
                    if bid <= 0 && cooked.trim().is_empty() && raw.trim().is_empty() {
                        return None;
                    }
                    let u = b.get("user").filter(|v| v.is_object());
                    let uid = u
                        .and_then(|x| x.get("id").and_then(Value::as_i64))
                        .or_else(|| b.get("user_id").and_then(Value::as_i64))
                        .unwrap_or(0);
                    let uname = u
                        .and_then(|x| x.get("username").and_then(Value::as_str))
                        .or_else(|| b.get("username").and_then(Value::as_str))
                        .unwrap_or_default();
                    let u_name = u
                        .and_then(|x| x.get("name").and_then(Value::as_str))
                        .filter(|s| !s.trim().is_empty())
                        .unwrap_or(uname);
                    let u_avatar = u
                        .and_then(|x| x.get("avatar_template").and_then(Value::as_str))
                        .or_else(|| b.get("avatar_template").and_then(Value::as_str))
                        .unwrap_or_default();
                    Some(json!({
                        "id": bid,
                        "cooked": cooked,
                        "raw": raw,
                        "canDelete": b.get("can_delete").and_then(Value::as_bool).unwrap_or(false),
                        "canFlag": b.get("can_flag").and_then(Value::as_bool).unwrap_or(false),
                        "createdAt": b.get("created_at").and_then(Value::as_str).unwrap_or_default(),
                        "user": {
                            "id": uid,
                            "username": uname,
                            "name": u_name,
                            "avatarTemplate": u_avatar,
                        }
                    }))
                })
                .collect()
        })
        .unwrap_or_default();

    let mut badges_granted: Vec<Value> = Vec::new();
    let mut seen_granted_ids: HashSet<i64> = HashSet::new();
    if let Some(arr) = p.get("badges_granted").and_then(Value::as_array) {
        for item in arr {
            if let Some(raw_bid) = item.as_i64().filter(|&v| v > 0) {
                if seen_granted_ids.insert(raw_bid) {
                    if let Some(def) = badges_by_id.get(&raw_bid) {
                        badges_granted.push(normalize_badge_item(def, None));
                    } else {
                        badges_granted.push(json!({ "id": raw_bid, "badgeTypeId": 3, "count": 1 }));
                    }
                }
                continue;
            }
            let nested = item.get("badge").filter(|v| v.is_object());
            let b_obj = nested.unwrap_or(item);
            let bid = nested
                .and_then(|n| n.get("id").and_then(Value::as_i64))
                .or_else(|| item.get("badge_id").and_then(Value::as_i64))
                .or_else(|| item.get("id").and_then(Value::as_i64))
                .unwrap_or(0);
            if bid <= 0 || !seen_granted_ids.insert(bid) {
                continue;
            }
            if let Some(def) = badges_by_id.get(&bid) {
                badges_granted.push(normalize_badge_item(def, Some(item)));
            } else if b_obj.get("name").and_then(Value::as_str).is_some() {
                badges_granted.push(normalize_badge_item(b_obj, Some(item)));
            } else {
                badges_granted.push(json!({ "id": bid, "badgeTypeId": 3, "count": 1 }));
            }
        }
    }
    if let Some(extra) = user_badges_by_post.get(&id) {
        for item in extra {
            let bid = item.get("id").and_then(Value::as_i64).unwrap_or(0);
            if bid > 0 && seen_granted_ids.insert(bid) {
                badges_granted.push(item.clone());
            }
        }
    }
    let user_id = p.get("user_id").and_then(Value::as_i64).unwrap_or(0);
    let author_badges: Vec<Value> = if user_id > 0 {
        user_badges_by_user.get(&user_id).cloned().unwrap_or_default()
    } else {
        Vec::new()
    };

    let reply_to_user = p
        .get("reply_to_user")
        .filter(|v| v.is_object())
        .and_then(|ru| {
            let runame = ru.get("username").and_then(Value::as_str)?.trim();
            if runame.is_empty() {
                return None;
            }
            Some(json!({
                "username": runame,
                "name": ru.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
                "avatarTemplate": ru.get("avatar_template").and_then(Value::as_str).unwrap_or_default(),
            }))
        });

    let link_counts: Vec<Value> = p
        .get("link_counts")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|lc| {
                    let url = lc.get("url").and_then(Value::as_str)?.trim();
                    if url.is_empty() {
                        return None;
                    }
                    Some(json!({
                        "url": url,
                        "internal": lc.get("internal").and_then(Value::as_bool).unwrap_or(false),
                        "reflection": lc.get("reflection").and_then(Value::as_bool).unwrap_or(false),
                        "title": lc.get("title").and_then(Value::as_str).filter(|s| !s.trim().is_empty()),
                        "clicks": lc.get("clicks").and_then(Value::as_i64).unwrap_or(0).max(0),
                    }))
                })
                .collect()
        })
        .unwrap_or_default();

    let action_code = p
        .get("action_code")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let action_code_label = if action_code.is_empty() {
        ""
    } else {
        localize_small_action_code(action_code)
    };
    let read_flag = p.get("read").and_then(Value::as_bool).unwrap_or_else(|| {
        last_read_post_number.is_some_and(|lr| lr >= post_number)
    });
    let topic_owner = p.get("topic_owner").and_then(Value::as_bool).unwrap_or_else(|| {
        post_number == 1
            || topic_owner_username.is_some_and(|op| op.eq_ignore_ascii_case(username))
    });
    let deleted_at = p
        .get("deleted_at")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let user_deleted =
        p.get("user_deleted").and_then(Value::as_bool).unwrap_or(false) || deleted_at.is_some();

    let mut obj = serde_json::Map::with_capacity(64);
    obj.insert("id".into(), json!(id));
    obj.insert("topicId".into(), json!(topic_id));
    obj.insert("postNumber".into(), json!(post_number));
    obj.insert("userId".into(), json!(user_id));
    obj.insert("username".into(), json!(username));
    obj.insert("name".into(), json!(p.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty())));
    obj.insert("displayUsername".into(), json!(display_name));
    obj.insert("avatarTemplate".into(), json!(p.get("avatar_template").and_then(Value::as_str).unwrap_or_default()));
    obj.insert("animatedAvatar".into(), json!(p.get("animated_avatar").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("primaryGroupName".into(), json!(p.get("primary_group_name").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("userTitle".into(), json!(p.get("user_title").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("titleIsGroup".into(), json!(p.get("title_is_group").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("trustLevel".into(), json!(p.get("trust_level").and_then(Value::as_i64)));
    obj.insert("admin".into(), json!(p.get("admin").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("moderator".into(), json!(p.get("moderator").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("groupModerator".into(), json!(p.get("group_moderator").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("categoryGroupModerator".into(), json!(p.get("category_group_moderator").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("topicOwner".into(), json!(topic_owner));
    obj.insert("flair".into(), flair);
    obj.insert("flairUrl".into(), json!(flair_url));
    obj.insert("flairName".into(), json!(flair_name));
    obj.insert("flairBgColor".into(), json!(flair_bg));
    obj.insert("flairColor".into(), json!(flair_fg));
    obj.insert("flairGroupId".into(), json!(flair_gid));
    obj.insert("userStatus".into(), json!(user_status));
    obj.insert("iosDeviceName".into(), json!(p.get("ios_device_name").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("userBirthdate".into(), json!(p.get("user_birthdate").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("userCakedate".into(), json!(p.get("user_cakedate").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("userSignature".into(), json!(p.get("user_signature").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("badgesGranted".into(), json!(badges_granted));
    obj.insert("authorBadges".into(), json!(author_badges));
    obj.insert("createdAt".into(), json!(p.get("created_at").and_then(Value::as_str).unwrap_or_default()));
    obj.insert("updatedAt".into(), json!(p.get("updated_at").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("cooked".into(), json!(p.get("cooked").and_then(Value::as_str).unwrap_or_default()));
    obj.insert("raw".into(), json!(p.get("raw").and_then(Value::as_str)));
    obj.insert("postType".into(), json!(p.get("post_type").and_then(Value::as_i64).unwrap_or(1)));
    obj.insert("actionCode".into(), if action_code.is_empty() { Value::Null } else { json!(action_code) });
    obj.insert("actionCodeLabel".into(), if action_code_label.is_empty() { Value::Null } else { json!(action_code_label) });
    obj.insert("userDeleted".into(), json!(user_deleted));
    obj.insert("deletedAt".into(), json!(deleted_at));
    obj.insert("replyCount".into(), json!(p.get("reply_count").and_then(Value::as_i64).unwrap_or(0).max(0)));
    obj.insert("replyToPostNumber".into(), json!(p.get("reply_to_post_number").and_then(Value::as_i64).filter(|&v| v > 0)));
    obj.insert("replyToUser".into(), json!(reply_to_user));
    obj.insert("reads".into(), json!(p.get("reads").and_then(Value::as_i64).unwrap_or(0).max(0)));
    obj.insert("read".into(), json!(read_flag));
    obj.insert("rawRead".into(), json!(p.get("read").and_then(Value::as_bool)));
    obj.insert("yours".into(), json!(p.get("yours").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("canEdit".into(), json!(p.get("can_edit").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("rawCanEdit".into(), json!(p.get("can_edit").and_then(Value::as_bool)));
    obj.insert("canDelete".into(), json!(p.get("can_delete").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("rawCanDelete".into(), json!(p.get("can_delete").and_then(Value::as_bool)));
    obj.insert("version".into(), json!(p.get("version").and_then(Value::as_i64).unwrap_or(1).max(1)));
    obj.insert("canViewEditHistory".into(), json!(p.get("can_view_edit_history").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("rawCanViewEditHistory".into(), json!(p.get("can_view_edit_history").and_then(Value::as_bool)));
    obj.insert("editReason".into(), json!(p.get("edit_reason").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("likeCount".into(), json!(like_count));
    obj.insert("actionsLikeCount".into(), json!(actions_like_count));
    obj.insert("likedByMe".into(), json!(liked_by_me));
    obj.insert("canLike".into(), json!(can_like));
    obj.insert("serverCanLike".into(), json!(server_can_like));
    obj.insert("reactions".into(), json!(reactions));
    obj.insert("currentUserReactionId".into(), json!(current_user_reaction_id));
    obj.insert("currentUserUsedMainReaction".into(), json!(current_user_used_main_reaction));
    obj.insert("canBoost".into(), json!(server_can_boost.unwrap_or(false)));
    obj.insert("serverCanBoost".into(), json!(server_can_boost));
    obj.insert("hasBoostsField".into(), json!(has_boosts_field));
    obj.insert("boosts".into(), json!(boosts));
    obj.insert("polls".into(), json!(parse_polls_on_post(p)));
    obj.insert("bookmarked".into(), json!(p.get("bookmarked").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("bookmarkId".into(), json!(p.get("bookmark_id").and_then(Value::as_i64).filter(|&v| v > 0)));
    obj.insert("bookmarkName".into(), json!(p.get("bookmark_name").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("bookmarkReminderAt".into(), json!(p.get("bookmark_reminder_at").and_then(Value::as_str).filter(|s| !s.trim().is_empty())));
    obj.insert("acceptedAnswer".into(), json!(p.get("accepted_answer").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("canAcceptAnswer".into(), json!(p.get("can_accept_answer").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("canUnacceptAnswer".into(), json!(p.get("can_unaccept_answer").and_then(Value::as_bool).unwrap_or(false)));
    obj.insert("linkCounts".into(), json!(link_counts));
    Value::Object(obj)
}

fn parse_related_and_suggested_topics(
    scope: Option<&str>,
    root: &Value,
    current_topic_id: i64,
) -> (Vec<Value>, Vec<Value>, Vec<Value>) {
    let mut users_by_id: HashMap<i64, Value> = HashMap::new();
    let mut users_by_name: HashMap<String, Value> = HashMap::new();
    let mut index_user = |u: &Value| {
        if let Some(parsed) = parse_topic_user_json(scope, u) {
            let uid = parsed.get("id").and_then(Value::as_i64).unwrap_or(0);
            if uid > 0 {
                users_by_id.entry(uid).or_insert_with(|| parsed.clone());
            }
            if let Some(uname) = parsed.get("username").and_then(Value::as_str) {
                if !uname.is_empty() {
                    users_by_name.entry(uname.to_ascii_lowercase()).or_insert(parsed);
                }
            }
        }
    };
    for key in ["users", "suggested_users", "related_users"] {
        if let Some(arr) = root.get(key).and_then(Value::as_array) {
            for u in arr {
                index_user(u);
            }
        }
    }
    if let Some(details) = root.get("details").filter(|v| v.is_object()) {
        if let Some(arr) = details.get("participants").and_then(Value::as_array) {
            for u in arr {
                index_user(u);
            }
        }
        if let Some(cb) = details.get("created_by") {
            index_user(cb);
        }
        if let Some(lp) = details.get("last_poster") {
            index_user(lp);
        }
    }
    let parse_items = |items_opt: Option<&Vec<Value>>| -> Vec<Value> {
        let Some(items) = items_opt else {
            return Vec::new();
        };
        let mut out = Vec::with_capacity(items.len().min(8));
        for t in items.iter() {
            if out.len() >= 8 {
                break;
            }
            let Some(id) = t
                .get("id")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0 && v != current_topic_id)
            else {
                continue;
            };
            let Some(title) = t.get("title").and_then(Value::as_str) else {
                continue;
            };
            let cat_id = t.get("category_id").and_then(Value::as_i64).filter(|&v| v > 0);
            let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);
            let posts_count = t.get("posts_count").and_then(Value::as_i64).unwrap_or(1).max(1);
            let highest_post_number = t
                .get("highest_post_number")
                .and_then(Value::as_i64)
                .unwrap_or(posts_count)
                .max(posts_count);
            let op = t
                .get("posters")
                .and_then(Value::as_array)
                .and_then(|posters| {
                    posters
                        .iter()
                        .find_map(|p| {
                            let desc = p
                                .get("description")
                                .and_then(Value::as_str)
                                .unwrap_or_default()
                                .to_ascii_lowercase();
                            if desc.contains("original poster") || desc.contains("creator") {
                                p.get("user_id")
                                    .and_then(Value::as_i64)
                                    .and_then(|uid| users_by_id.get(&uid))
                                    .cloned()
                            } else {
                                None
                            }
                        })
                        .or_else(|| {
                            posters.first().and_then(|p| {
                                p.get("user_id")
                                    .and_then(Value::as_i64)
                                    .and_then(|uid| users_by_id.get(&uid))
                                    .cloned()
                                    .or_else(|| p.get("user").and_then(|u| parse_topic_user_json(scope, u)))
                            })
                        })
                })
                .or_else(|| t.get("user").and_then(|u| parse_topic_user_json(scope, u)))
                .or_else(|| {
                    t.get("last_poster_username")
                        .and_then(Value::as_str)
                        .and_then(|u| users_by_name.get(&u.to_ascii_lowercase()))
                        .cloned()
                })
                .unwrap_or_else(|| {
                    json!({
                        "id": 0,
                        "userId": 0,
                        "username": t.get("last_poster_username").and_then(Value::as_str).unwrap_or("linuxdo"),
                        "avatarTemplate": t.get("avatar_template").and_then(Value::as_str).unwrap_or_default()
                    })
                });
            let created_iso = t.get("created_at").and_then(Value::as_str).unwrap_or_default();
            let last_posted_iso = t
                .get("bumped_at")
                .and_then(Value::as_str)
                .or_else(|| t.get("last_posted_at").and_then(Value::as_str))
                .unwrap_or(created_iso);
            let unpinned = t.get("unpinned").and_then(Value::as_bool).unwrap_or(false);
            let pinned = !unpinned
                && (t.get("pinned").and_then(Value::as_bool).unwrap_or(false)
                    || t.get("pinned_globally").and_then(Value::as_bool).unwrap_or(false));
            out.push(json!({
                "id": id,
                "title": decode_html_snippet(title),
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
                "tags": parse_tags_array(t.get("tags")),
                "excerpt": t.get("excerpt").and_then(Value::as_str).map(decode_html_snippet).filter(|s| !s.is_empty()),
                "pinned": pinned,
                "closed": t.get("closed").and_then(Value::as_bool).unwrap_or(false),
                "archived": t.get("archived").and_then(Value::as_bool).unwrap_or(false),
                "bookmarked": t.get("bookmarked").and_then(Value::as_bool).unwrap_or(false),
                "unseen": t.get("unseen").and_then(Value::as_bool).unwrap_or(false),
                "unreadPosts": t.get("unread_posts").and_then(Value::as_i64).unwrap_or(0).max(0),
                "lastReadPostNumber": t.get("last_read_post_number").and_then(Value::as_i64),
                "hasAcceptedAnswer": t.get("has_accepted_answer").and_then(Value::as_bool).unwrap_or(false),
                "createdAt": created_iso,
                "lastPostedAt": last_posted_iso,
                "createdAtIso": created_iso,
                "lastPostedAtIso": last_posted_iso,
                "originalPoster": op.clone(),
                "participantAvatars": [op],
            }));
        }
        out
    };
    let related = parse_items(root.get("related_topics").and_then(Value::as_array));
    let recommended = parse_items(root.get("suggested_topics").and_then(Value::as_array));
    // Official Linux.do Web defaults the topic footer to `related_topics` ("相关性" via discourse-ai)
    // when available, with `suggested_topics` ("推荐" unread/new queue) as the secondary tab.
    let primary = if !related.is_empty() {
        related.clone()
    } else {
        recommended.clone()
    };
    (related, recommended, primary)
}

pub fn step_topic_read(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    match op {
        "resolve_topic_reply_cost" => {
            let api_cost = params.get("apiReplyCost").and_then(Value::as_i64);
            let tags: Vec<String> = params
                .get("tags")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(Value::as_str)
                        .map(ToOwned::to_owned)
                        .collect()
                })
                .unwrap_or_default();
            let cooked = params.get("opPostCookedHtml").and_then(Value::as_str);
            DiscourseStepOutput::Done {
                data: json!({ "replyCost": resolve_topic_reply_cost(api_cost, &tags, cooked) }),
            }
        }
        "extract_new_tail_ids" => {
            let loaded: Vec<i64> = params
                .get("loadedPostIds")
                .and_then(Value::as_array)
                .map(|arr| arr.iter().filter_map(Value::as_i64).collect())
                .unwrap_or_default();
            let candidates: Vec<i64> = params
                .get("candidatePostIds")
                .and_then(Value::as_array)
                .map(|arr| arr.iter().filter_map(Value::as_i64).collect())
                .unwrap_or_default();
            let limit = params
                .get("batchLimit")
                .and_then(Value::as_u64)
                .unwrap_or(20)
                .clamp(1, 50) as usize;
            DiscourseStepOutput::Done {
                data: json!({ "newIds": extract_new_tail_ids(&loaded, &candidates, limit) }),
            }
        }
        "localize_small_action_code" => {
            let code = params
                .get("actionCode")
                .and_then(Value::as_str)
                .unwrap_or_default();
            DiscourseStepOutput::Done {
                data: json!({ "label": localize_small_action_code(code) }),
            }
        }
        "fetch_post_location_by_id" => step_fetch_post_location_by_id(params, http),
        "fetch_topic_ai_summary" => step_fetch_topic_ai_summary(params, step_state, http),
        "fetch_topic_detail" => step_fetch_topic_detail(scope, params, step_state, http),
        "fetch_posts_by_ids" => step_fetch_posts_by_ids(params, http),
        "fetch_new_topic_replies" => step_fetch_new_topic_replies(params, http),
        "fetch_topic_tail_new_posts" => {
            step_fetch_topic_tail_new_posts(params, step_state, http, http_batch)
        }
        "fetch_post_by_number" => step_fetch_post_by_number(params, step_state, http),
        "fetch_post_by_id" => step_fetch_post_by_id(params, http),
        "fetch_post_replies" => step_fetch_post_replies(params, http),
        "fetch_nested_topic_tree" => step_fetch_nested_topic_tree(params, http),
        "fetch_nested_topic_children" => step_fetch_nested_topic_children(params, http),
        "fetch_direct_link_preview" => step_fetch_direct_link_preview(scope, params, http),
        "fetch_post_revisions" => step_fetch_post_revisions(params, http),
        "fetch_reaction_users" => step_fetch_reaction_users(params, http),
        "fetch_poll_voters" => step_fetch_poll_voters(params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown topic_read op: {op}")),
        },
    }
}

fn build_topic_detail_request(params: &Value, track_visit: bool) -> Result<HttpRequestSpec, DiscourseError> {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    if topic_id <= 0 {
        return Err(DiscourseError::invalid_params("无效的话题 ID"));
    }
    let target_post_number = params
        .get("targetPostNumber")
        .and_then(Value::as_i64)
        .filter(|&v| v > 1);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let always_send_track_param = params
        .get("alwaysSendTrackVisitParam")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let filter_username = params
        .get("filterUsername")
        .or_else(|| params.get("onlyOpUsername"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let summary_filter = params
        .get("summaryFilter")
        .and_then(Value::as_bool)
        .unwrap_or(false);

    let effective_track = track_visit && !background;
    let base_path = match target_post_number {
        Some(pn) => format!("{LINUX_DO_ORIGIN}/t/{topic_id}/{pn}.json"),
        None => format!("{LINUX_DO_ORIGIN}/t/{topic_id}.json"),
    };
    let mut qs: Vec<String> = Vec::new();
    if effective_track {
        qs.push("track_visit=true".to_string());
    } else if always_send_track_param {
        qs.push("track_visit=false".to_string());
    }
    if let Some(u) = filter_username {
        qs.push(format!("username_filters={}", encode_url_component(u)));
    }
    if summary_filter {
        qs.push("filter=summary".to_string());
    }
    // Discourse `/t/{id}/{post_number}.json` (`post_number > 1`, used when resuming reading progress)
    // omits `related_topics` and `suggested_topics` unless `include_suggested=true` is explicitly sent.
    if target_post_number.is_some() && !background {
        qs.push("include_suggested=true".to_string());
    }
    let url = if qs.is_empty() {
        base_path
    } else {
        format!("{base_path}?{}", qs.join("&"))
    };
    let mut req = HttpRequestSpec::get(url, "fetch_topic_detail").with_background(background);
    if effective_track {
        req = req
            .with_header("Discourse-Track-View", "1")
            .with_header("Discourse-Track-View-Topic-Id", topic_id.to_string());
    }
    Ok(req)
}

fn step_fetch_topic_detail(
    scope: Option<&str>,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let track_visit = params
        .get("trackVisit")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let retry_transient = params
        .get("retryTransientWithoutTrack")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("primary");

    match (stage, http) {
        (_, None) => match build_topic_detail_request(params, track_visit) {
            Ok(req) => DiscourseStepOutput::Http {
                request: req,
                next_state: json!({ "stage": "primary" }),
            },
            Err(error) => DiscourseStepOutput::Error { error },
        },
        ("primary", Some(resp))
            if retry_transient
                && track_visit
                && !background
                && !resp.is_challenge
                && matches!(resp.status, 502 | 503 | 504) =>
        {
            match build_topic_detail_request(params, false) {
                Ok(req) => DiscourseStepOutput::Http {
                    request: req,
                    next_state: json!({ "stage": "retry_untracked" }),
                },
                Err(error) => DiscourseStepOutput::Error { error },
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
                        "加载话题详情失败",
                    ),
                };
            }
            let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "话题详情响应格式无效",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            let Some(post_stream) = root.get("post_stream").filter(|v| v.is_object()) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "话题详情缺少 post_stream",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };
            let Some(raw_posts) = post_stream.get("posts").and_then(Value::as_array) else {
                let mut err = DiscourseError::from_http(
                    resp.status,
                    &resp.body,
                    false,
                    false,
                    "话题详情缺少 posts 列表",
                );
                err.code = "invalid_payload".to_string();
                return DiscourseStepOutput::Error { error: err };
            };

            let id = root
                .get("id")
                .and_then(Value::as_i64)
                .unwrap_or_else(|| params.get("topicId").and_then(Value::as_i64).unwrap_or(0));
            let details = root.get("details").filter(|v| v.is_object());
            let created_by_raw = details.and_then(|d| d.get("created_by")).filter(|v| v.is_object());
            let topic_owner_username = created_by_raw
                .and_then(|cb| cb.get("username").and_then(Value::as_str))
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let last_read_post_number = root.get("last_read_post_number").and_then(Value::as_i64);
            let (badges_by_id, user_badges_by_post, user_badges_by_user) =
                build_badge_lookup_maps(&root);
            let mut posts: Vec<Value> = raw_posts
                .iter()
                .map(|p| {
                    parse_post_json(
                        p,
                        &badges_by_id,
                        &user_badges_by_post,
                        &user_badges_by_user,
                        last_read_post_number,
                        topic_owner_username,
                    )
                })
                .collect();
            let stream: Vec<i64> = post_stream
                .get("stream")
                .and_then(Value::as_array)
                .map(|arr| arr.iter().filter_map(Value::as_i64).collect())
                .unwrap_or_default();

            let tags = parse_tags_array(root.get("tags"));
            let op_cooked = posts
                .iter()
                .find(|p| p.get("postNumber").and_then(Value::as_i64) == Some(1))
                .and_then(|p| p.get("cooked").and_then(Value::as_str));
            let reply_cost = resolve_topic_reply_cost(
                root.get("reply_cost").and_then(Value::as_i64),
                &tags,
                op_cooked,
            );
            let cat_id = root.get("category_id").and_then(Value::as_i64).filter(|&v| v > 0);
            let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);

            let first_stream_id = stream.first().copied();
            let mut topic_bm_id: Option<i64> = None;
            let mut topic_bm_name: Option<String> = None;
            let mut topic_bm_reminder: Option<String> = None;
            let mut topic_bm_target_id: Option<i64> = None;
            let mut topic_bm_type: Option<String> = None;
            if let Some(arr) = root.get("bookmarks").and_then(Value::as_array) {
                for bm in arr {
                    let Some(bid) = bm.get("id").and_then(Value::as_i64).filter(|&v| v > 0) else {
                        continue;
                    };
                    let btype = bm
                        .get("bookmarkable_type")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .unwrap_or_default();
                    let btarget = bm.get("bookmarkable_id").and_then(Value::as_i64).unwrap_or(0);
                    let bname = bm
                        .get("name")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(ToOwned::to_owned);
                    let brem = bm
                        .get("reminder_at")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(ToOwned::to_owned);
                    if btype.eq_ignore_ascii_case("Post") && btarget > 0 {
                        if let Some(target_post) = posts
                            .iter_mut()
                            .find(|pt| pt.get("id").and_then(Value::as_i64) == Some(btarget))
                        {
                            target_post["bookmarked"] = json!(true);
                            if target_post.get("bookmarkId").and_then(Value::as_i64).is_none() {
                                target_post["bookmarkId"] = json!(bid);
                            }
                            if target_post.get("bookmarkName").and_then(Value::as_str).is_none() {
                                target_post["bookmarkName"] = json!(bname);
                            }
                            if target_post.get("bookmarkReminderAt").and_then(Value::as_str).is_none() {
                                target_post["bookmarkReminderAt"] = json!(brem);
                            }
                            if target_post.get("postNumber").and_then(Value::as_i64) == Some(1)
                                && topic_bm_id.is_none()
                            {
                                topic_bm_id = Some(bid);
                                topic_bm_name = bname.clone();
                                topic_bm_reminder = brem.clone();
                                topic_bm_target_id = Some(btarget);
                                topic_bm_type = Some("Post".to_string());
                            }
                        } else if first_stream_id == Some(btarget) && topic_bm_id.is_none() {
                            topic_bm_id = Some(bid);
                            topic_bm_name = bname.clone();
                            topic_bm_reminder = brem.clone();
                            topic_bm_target_id = Some(btarget);
                            topic_bm_type = Some("Post".to_string());
                        }
                    } else if btype.eq_ignore_ascii_case("Topic")
                        && (btarget == id || btarget == 0)
                        && topic_bm_id.is_none()
                    {
                        topic_bm_id = Some(bid);
                        topic_bm_name = bname;
                        topic_bm_reminder = brem;
                        topic_bm_target_id = Some(id);
                        topic_bm_type = Some("Topic".to_string());
                    }
                }
            }
            if topic_bm_id.is_none() {
                if let Some(op_post) = posts
                    .iter()
                    .find(|p| p.get("postNumber").and_then(Value::as_i64) == Some(1))
                {
                    if let Some(bid) = op_post.get("bookmarkId").and_then(Value::as_i64).filter(|&v| v > 0) {
                        topic_bm_id = Some(bid);
                        topic_bm_name = op_post
                            .get("bookmarkName")
                            .and_then(Value::as_str)
                            .map(ToOwned::to_owned);
                        topic_bm_reminder = op_post
                            .get("bookmarkReminderAt")
                            .and_then(Value::as_str)
                            .map(ToOwned::to_owned);
                        topic_bm_target_id = op_post.get("id").and_then(Value::as_i64);
                        topic_bm_type = Some("Post".to_string());
                    }
                }
            }
            if topic_bm_id.is_none() && root.get("bookmarked").and_then(Value::as_bool).unwrap_or(false) {
                if let Some(bm) = root
                    .get("bookmarks")
                    .and_then(Value::as_array)
                    .and_then(|arr| arr.iter().find(|b| b.get("id").and_then(Value::as_i64).is_some_and(|v| v > 0)))
                {
                    topic_bm_id = bm.get("id").and_then(Value::as_i64);
                    topic_bm_name = bm.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()).map(ToOwned::to_owned);
                    topic_bm_reminder = bm.get("reminder_at").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()).map(ToOwned::to_owned);
                }
            }
            let topic_bookmark_id = topic_bm_id;

            let allowed_users: Vec<Value> = details
                .and_then(|d| d.get("allowed_users"))
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(|u| parse_topic_user_json(scope, u))
                        .collect()
                })
                .unwrap_or_default();
            let participants: Vec<Value> = details
                .and_then(|d| d.get("participants"))
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(|u| {
                            let mut parsed = parse_topic_user_json(scope, u)?;
                            parsed["postCount"] = json!(u.get("post_count").and_then(Value::as_i64).unwrap_or(0));
                            Some(parsed)
                        })
                        .collect()
                })
                .unwrap_or_default();
            let mut links: Vec<(i64, Value)> = details
                .and_then(|d| d.get("links"))
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter(|l| !l.get("reflection").and_then(Value::as_bool).unwrap_or(false))
                        .filter_map(|l| {
                            let raw_url = l.get("url").and_then(Value::as_str)?.trim();
                            if raw_url.is_empty() {
                                return None;
                            }
                            let clicks = l.get("clicks").and_then(Value::as_i64).unwrap_or(0).max(0);
                            let domain = l
                                .get("domain")
                                .or_else(|| l.get("root_domain"))
                                .and_then(Value::as_str)
                                .map(str::trim)
                                .filter(|s| !s.is_empty())
                                .map(ToOwned::to_owned)
                                .unwrap_or_else(|| {
                                    let resolved = if raw_url.starts_with('/') {
                                        format!("{LINUX_DO_ORIGIN}{raw_url}")
                                    } else if raw_url.starts_with("//") {
                                        format!("https:{raw_url}")
                                    } else {
                                        raw_url.to_string()
                                    };
                                    resolved
                                        .split("://")
                                        .nth(1)
                                        .and_then(|rest| rest.split(['/', '?', '#', ':']).next())
                                        .unwrap_or_default()
                                        .to_ascii_lowercase()
                                });
                            Some((
                                clicks,
                                json!({
                                    "url": raw_url,
                                    "title": decode_html_snippet(l.get("title").and_then(Value::as_str).unwrap_or_default()),
                                    "domain": domain,
                                    "internal": l.get("internal").and_then(Value::as_bool).unwrap_or(false)
                                        || raw_url.starts_with('/')
                                        || raw_url.to_ascii_lowercase().starts_with(LINUX_DO_ORIGIN),
                                    "attachment": l.get("attachment").and_then(Value::as_bool).unwrap_or(false),
                                    "clicks": clicks,
                                    "postNumber": l.get("post_number").and_then(Value::as_i64),
                                }),
                            ))
                        })
                        .collect()
                })
                .unwrap_or_default();
            links.sort_by(|a, b| b.0.cmp(&a.0));
            let links: Vec<Value> = links.into_iter().map(|(_, v)| v).collect();

            let created_by = created_by_raw.and_then(|cb| parse_topic_user_json(scope, cb));
            let accepted_answer_post_number = root
                .get("accepted_answer")
                .and_then(|a| a.get("post_number"))
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .or_else(|| {
                    posts
                        .iter()
                        .find(|p| p.get("acceptedAnswer").and_then(Value::as_bool) == Some(true))
                        .and_then(|p| p.get("postNumber").and_then(Value::as_i64))
                });
            let posts_count = root.get("posts_count").and_then(Value::as_i64).unwrap_or(posts.len() as i64).max(1);
            let highest_post_number = root
                .get("highest_post_number")
                .and_then(Value::as_i64)
                .unwrap_or(posts_count)
                .max(posts_count);

            let mut small_action_closed: Option<bool> = None;
            let mut small_action_archived: Option<bool> = None;
            for p in &posts {
                let code = p
                    .get("actionCode")
                    .and_then(Value::as_str)
                    .unwrap_or_default()
                    .to_ascii_lowercase();
                match code.as_str() {
                    "closed.enabled" | "autoclosed.enabled" => small_action_closed = Some(true),
                    "closed.disabled" | "autoclosed.disabled" => small_action_closed = Some(false),
                    "archived.enabled" => small_action_archived = Some(true),
                    "archived.disabled" => small_action_archived = Some(false),
                    _ => {}
                }
            }
            let raw_closed = root.get("closed").and_then(Value::as_bool);
            let raw_archived = root.get("archived").and_then(Value::as_bool);
            let effective_closed = raw_closed.or(small_action_closed).unwrap_or(false);
            let effective_archived = raw_archived.or(small_action_archived).unwrap_or(false);
            let has_details = details.is_some();
            let has_notification_level = details.is_some_and(|d| d.get("notification_level").is_some());

            let mut detail_obj = serde_json::Map::with_capacity(48);
            detail_obj.insert("id".into(), json!(id));
            detail_obj.insert("title".into(), json!(root.get("title").and_then(Value::as_str).unwrap_or_default()));
            detail_obj.insert("fancyTitle".into(), json!(root.get("fancy_title").and_then(Value::as_str).unwrap_or_default()));
            detail_obj.insert("slug".into(), json!(root.get("slug").and_then(Value::as_str).unwrap_or_default()));
            detail_obj.insert("archetype".into(), json!(root.get("archetype").and_then(Value::as_str).unwrap_or("regular")));
            detail_obj.insert("categoryId".into(), json!(cat_id));
            detail_obj.insert("categoryName".into(), json!(cat_name));
            detail_obj.insert("categoryColorHex".into(), json!(cat_color));
            detail_obj.insert("tags".into(), json!(tags));
            detail_obj.insert("views".into(), json!(root.get("views").and_then(Value::as_i64).unwrap_or(0).max(0)));
            detail_obj.insert("postsCount".into(), json!(posts_count));
            detail_obj.insert("likeCount".into(), json!(root.get("like_count").and_then(Value::as_i64).unwrap_or(0).max(0)));
            detail_obj.insert("highestPostNumber".into(), json!(highest_post_number));
            detail_obj.insert("lastReadPostNumber".into(), json!(last_read_post_number));
            detail_obj.insert("closed".into(), json!(effective_closed));
            detail_obj.insert("rawClosed".into(), json!(raw_closed.or(small_action_closed)));
            detail_obj.insert("archived".into(), json!(effective_archived));
            detail_obj.insert("rawArchived".into(), json!(raw_archived.or(small_action_archived)));
            detail_obj.insert("hasDetails".into(), json!(has_details));
            detail_obj.insert("hasNotificationLevel".into(), json!(has_notification_level));
            detail_obj.insert("bookmarked".into(), json!(root.get("bookmarked").and_then(Value::as_bool).unwrap_or(false) || topic_bookmark_id.is_some()));
            detail_obj.insert("topicBookmarkId".into(), json!(topic_bookmark_id));
            detail_obj.insert("topicBookmarkName".into(), json!(topic_bm_name));
            detail_obj.insert("topicBookmarkReminderAt".into(), json!(topic_bm_reminder));
            detail_obj.insert("topicBookmarkableId".into(), json!(topic_bm_target_id));
            detail_obj.insert("topicBookmarkableType".into(), json!(topic_bm_type));
            detail_obj.insert("hasSummary".into(), json!(root.get("has_summary").and_then(Value::as_bool).unwrap_or(false)));
            detail_obj.insert("summarizable".into(), json!(root.get("summarizable").and_then(Value::as_bool).unwrap_or(false)));
            detail_obj.insert("replyCost".into(), json!(reply_cost));
            detail_obj.insert("posted".into(), json!(root.get("posted").and_then(Value::as_bool).unwrap_or(false)));
            detail_obj.insert(
                "lastPosterUsername".into(),
                json!(root
                    .get("last_poster_username")
                    .and_then(Value::as_str)
                    .or_else(|| details.and_then(|d| d.get("last_poster")).and_then(|lp| lp.get("username")).and_then(Value::as_str))),
            );
            detail_obj.insert("createdAt".into(), json!(root.get("created_at").and_then(Value::as_str).unwrap_or_default()));
            detail_obj.insert("lastPostedAt".into(), json!(root.get("last_posted_at").and_then(Value::as_str).unwrap_or_default()));
            detail_obj.insert("participantCount".into(), json!(root.get("participant_count").and_then(Value::as_i64).unwrap_or(participants.len() as i64).max(participants.len() as i64)));
            detail_obj.insert("acceptedAnswerPostNumber".into(), json!(accepted_answer_post_number));
            detail_obj.insert("hasAcceptedAnswer".into(), json!(root.get("has_accepted_answer").and_then(Value::as_bool).unwrap_or(accepted_answer_post_number.is_some())));
            detail_obj.insert("notificationLevel".into(), json!(details.and_then(|d| d.get("notification_level")).and_then(Value::as_i64).unwrap_or(1)));
            detail_obj.insert("canInviteTo".into(), json!(details.and_then(|d| d.get("can_invite_to")).and_then(Value::as_bool).unwrap_or(false)));
            detail_obj.insert("canRemoveAllowedUsers".into(), json!(details.and_then(|d| d.get("can_remove_allowed_users")).and_then(Value::as_bool).unwrap_or(false)));
            detail_obj.insert("canEdit".into(), json!(details.and_then(|d| d.get("can_edit")).and_then(Value::as_bool)));
            detail_obj.insert("createdBy".into(), json!(created_by));
            detail_obj.insert("allowedUsers".into(), json!(allowed_users));
            detail_obj.insert("participants".into(), json!(participants));
            detail_obj.insert("links".into(), json!(links));
            detail_obj.insert("stream".into(), json!(stream));
            detail_obj.insert("posts".into(), json!(posts));
            let (related_topics, recommended_topics, suggested_topics) =
                parse_related_and_suggested_topics(scope, &root, id);
            detail_obj.insert("relatedTopics".into(), json!(related_topics));
            detail_obj.insert("recommendedTopics".into(), json!(recommended_topics));
            detail_obj.insert("suggestedTopics".into(), json!(suggested_topics));

            DiscourseStepOutput::Done {
                data: Value::Object(detail_obj),
            }
        }
    }
}

fn step_fetch_posts_by_ids(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let last_read = params.get("lastReadPostNumber").and_then(Value::as_i64);
    let topic_owner = params.get("topicOwnerUsername").and_then(Value::as_str);

    let Some(resp) = http else {
        if topic_id <= 0 {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("无效的话题 ID"),
            };
        }
        let ids: Vec<i64> = params
            .get("postIds")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(Value::as_i64)
                    .filter(|&v| v > 0)
                    .take(20)
                    .collect()
            })
            .unwrap_or_default();
        if ids.is_empty() {
            return DiscourseStepOutput::Done {
                data: json!({ "posts": [] }),
            };
        }
        let query = ids
            .iter()
            .map(|id| format!("post_ids[]={id}"))
            .collect::<Vec<_>>()
            .join("&");
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/t/{topic_id}/posts.json?{query}"),
                "fetch_posts_by_ids",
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
                "加载更多楼层失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "楼层数据格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let (badges_by_id, user_badges_by_post, user_badges_by_user) = build_badge_lookup_maps(&root);
    let Some(arr) = root
        .get("post_stream")
        .and_then(|ps| ps.get("posts"))
        .and_then(Value::as_array)
    else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "楼层数据格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let posts: Vec<Value> = arr
        .iter()
        .map(|p| {
            parse_post_json(
                p,
                &badges_by_id,
                &user_badges_by_post,
                &user_badges_by_user,
                last_read,
                topic_owner,
            )
        })
        .collect();
    DiscourseStepOutput::Done {
        data: json!({ "posts": posts }),
    }
}

fn step_fetch_new_topic_replies(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let after_floor = params
        .get("afterPostNumber")
        .or_else(|| params.get("afterFloor"))
        .and_then(Value::as_i64)
        .unwrap_or(1);
    let clamp_min_one = params
        .get("clampAnchorMinOne")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let filter_after = params
        .get("filterAfterFloor")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let sort_asc = params
        .get("sortAscending")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let last_read = params.get("lastReadPostNumber").and_then(Value::as_i64);
    let topic_owner = params.get("topicOwnerUsername").and_then(Value::as_str);

    let Some(resp) = http else {
        if topic_id <= 0 {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("无效的话题 ID"),
            };
        }
        let anchor = if clamp_min_one {
            after_floor.max(1)
        } else {
            after_floor
        };
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/t/{topic_id}/posts.json?post_number={anchor}&asc=true"),
                "fetch_new_topic_replies",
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
                "加载新回复失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "新回复数据格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let (badges_by_id, user_badges_by_post, user_badges_by_user) = build_badge_lookup_maps(&root);
    let mut posts: Vec<Value> = root
        .get("post_stream")
        .and_then(|ps| ps.get("posts"))
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .map(|p| {
                    parse_post_json(
                        p,
                        &badges_by_id,
                        &user_badges_by_post,
                        &user_badges_by_user,
                        last_read,
                        topic_owner,
                    )
                })
                .filter(|p| {
                    !filter_after
                        || p.get("postNumber").and_then(Value::as_i64).unwrap_or(0) > after_floor
                })
                .collect()
        })
        .unwrap_or_default();
    if sort_asc {
        posts.sort_by_key(|p| p.get("postNumber").and_then(Value::as_i64).unwrap_or(0));
    }
    DiscourseStepOutput::Done {
        data: json!({ "posts": posts }),
    }
}

fn step_fetch_topic_tail_new_posts(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let after_floor = params
        .get("afterPostNumber")
        .or_else(|| params.get("afterFloor"))
        .and_then(Value::as_i64)
        .unwrap_or(1)
        .max(1);
    let loaded_ids: Vec<i64> = params
        .get("loadedPostIds")
        .and_then(Value::as_array)
        .map(|arr| arr.iter().filter_map(Value::as_i64).collect())
        .unwrap_or_default();
    let max_fetch = params
        .get("maxFetch")
        .and_then(Value::as_u64)
        .unwrap_or(40)
        .clamp(1, 50) as usize;
    let last_read = params.get("lastReadPostNumber").and_then(Value::as_i64);
    let topic_owner = params.get("topicOwnerUsername").and_then(Value::as_str);

    if topic_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的话题 ID"),
        };
    }

    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("post_ids");

    let build_posts_fetch =
        |new_ids: Vec<i64>, inline_posts: Vec<Value>, candidate_ids: Vec<i64>| -> DiscourseStepOutput {
            let mut all_new_ids: Vec<i64> = inline_posts
                .iter()
                .filter_map(|p| p.get("id").and_then(Value::as_i64))
                .collect();
            for &id in &new_ids {
                if !all_new_ids.contains(&id) {
                    all_new_ids.push(id);
                }
            }
            if new_ids.is_empty() {
                let mut merged = inline_posts;
                merged.sort_by_key(|p| p.get("postNumber").and_then(Value::as_i64).unwrap_or(0));
                return DiscourseStepOutput::Done {
                    data: json!({ "posts": merged, "incomingStreamIds": candidate_ids, "newIds": all_new_ids }),
                };
            }
            let chunks: Vec<&[i64]> = new_ids.chunks(20).collect();
            if chunks.len() == 1 {
                let query = chunks[0]
                    .iter()
                    .map(|id| format!("post_ids[]={id}"))
                    .collect::<Vec<_>>()
                    .join("&");
                DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        format!("{LINUX_DO_ORIGIN}/t/{topic_id}/posts.json?{query}"),
                        "fetch_topic_tail_posts",
                    ),
                    next_state: json!({
                        "stage": "posts_single",
                        "inlinePosts": inline_posts,
                        "candidateIds": candidate_ids,
                        "newIds": all_new_ids,
                    }),
                }
            } else {
                let reqs = chunks
                    .into_iter()
                    .map(|chunk| {
                        let query = chunk
                            .iter()
                            .map(|id| format!("post_ids[]={id}"))
                            .collect::<Vec<_>>()
                            .join("&");
                        HttpRequestSpec::get(
                            format!("{LINUX_DO_ORIGIN}/t/{topic_id}/posts.json?{query}"),
                            "fetch_topic_tail_posts",
                        )
                    })
                    .collect();
                DiscourseStepOutput::HttpBatch {
                    requests: reqs,
                    next_state: json!({
                        "stage": "posts_batch",
                        "inlinePosts": inline_posts,
                        "candidateIds": candidate_ids,
                        "newIds": all_new_ids,
                    }),
                }
            }
        };

    match (stage, http, http_batch) {
        (_, None, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/t/{topic_id}/post_ids.json?post_number={after_floor}&limit=100"),
                "fetch_topic_tail_post_ids",
            ),
            next_state: json!({ "stage": "post_ids" }),
        },
        ("post_ids", Some(resp), _) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || resp.status == 429 || unauth || resp.status == 401 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "刷新最新回复失败",
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                if let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) {
                    if let Some(arr) = root.get("post_ids").and_then(Value::as_array) {
                        let candidates: Vec<i64> = arr.iter().filter_map(Value::as_i64).collect();
                        let new_ids = extract_new_tail_ids(&loaded_ids, &candidates, max_fetch);
                        return build_posts_fetch(new_ids, Vec::new(), candidates);
                    }
                }
            }
            // Fallback to `/t/{id}/{afterFloor}.json?track_visit=false`
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::get(
                    format!("{LINUX_DO_ORIGIN}/t/{topic_id}/{after_floor}.json?track_visit=false"),
                    "fetch_topic_tail_fallback",
                ),
                next_state: json!({ "stage": "fallback_stream" }),
            }
        }
        ("fallback_stream", Some(resp), _) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "刷新最新回复失败",
                    ),
                };
            }
            let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
                return DiscourseStepOutput::Done {
                    data: json!({ "posts": [], "incomingStreamIds": [] }),
                };
            };
            let (badges_by_id, user_badges_by_post, user_badges_by_user) =
                build_badge_lookup_maps(&root);
            let loaded_set: HashSet<i64> = loaded_ids.iter().copied().collect();
            let mut inline_posts: Vec<Value> = Vec::new();
            let mut already_have: Vec<i64> = loaded_ids.clone();
            if let Some(raw_posts) = root
                .get("post_stream")
                .and_then(|ps| ps.get("posts"))
                .and_then(Value::as_array)
            {
                for p in raw_posts {
                    let pid = p.get("id").and_then(Value::as_i64).unwrap_or(0);
                    let pnum = p.get("post_number").and_then(Value::as_i64).unwrap_or(0);
                    if pid > 0 && !loaded_set.contains(&pid) && pnum > after_floor {
                        already_have.push(pid);
                        inline_posts.push(parse_post_json(
                            p,
                            &badges_by_id,
                            &user_badges_by_post,
                            &user_badges_by_user,
                            last_read,
                            topic_owner,
                        ));
                    }
                }
            }
            let stream_ids: Vec<i64> = root
                .get("post_stream")
                .and_then(|ps| ps.get("stream"))
                .and_then(Value::as_array)
                .map(|arr| arr.iter().filter_map(Value::as_i64).collect())
                .unwrap_or_default();
            let remaining_budget = max_fetch.saturating_sub(inline_posts.len());
            let new_ids = if remaining_budget > 0 {
                extract_new_tail_ids(&already_have, &stream_ids, remaining_budget)
            } else {
                Vec::new()
            };
            build_posts_fetch(new_ids, inline_posts, stream_ids)
        }
        ("posts_single", Some(resp), _) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载最新回复楼层失败",
                    ),
                };
            }
            let mut merged = step_state
                .and_then(|s| s.get("inlinePosts").and_then(Value::as_array))
                .cloned()
                .unwrap_or_default();
            let candidate_ids = step_state
                .and_then(|s| s.get("candidateIds"))
                .cloned()
                .unwrap_or_else(|| json!([]));
            let new_ids_out = step_state
                .and_then(|s| s.get("newIds"))
                .cloned()
                .unwrap_or_else(|| json!([]));
            let mut seen_ids: HashSet<i64> = merged
                .iter()
                .filter_map(|p| p.get("id").and_then(Value::as_i64))
                .collect();
            if let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) {
                let (badges_by_id, user_badges_by_post, user_badges_by_user) =
                    build_badge_lookup_maps(&root);
                if let Some(arr) = root
                    .get("post_stream")
                    .and_then(|ps| ps.get("posts"))
                    .and_then(Value::as_array)
                {
                    for p in arr {
                        let parsed = parse_post_json(
                            p,
                            &badges_by_id,
                            &user_badges_by_post,
                            &user_badges_by_user,
                            last_read,
                            topic_owner,
                        );
                        let pid = parsed.get("id").and_then(Value::as_i64).unwrap_or(0);
                        if pid > 0 && seen_ids.insert(pid) {
                            merged.push(parsed);
                        }
                    }
                }
            }
            merged.sort_by_key(|p| p.get("postNumber").and_then(Value::as_i64).unwrap_or(0));
            DiscourseStepOutput::Done {
                data: json!({ "posts": merged, "incomingStreamIds": candidate_ids, "newIds": new_ids_out }),
            }
        }
        ("posts_batch", _, Some(batch)) => {
            let mut merged = step_state
                .and_then(|s| s.get("inlinePosts").and_then(Value::as_array))
                .cloned()
                .unwrap_or_default();
            let candidate_ids = step_state
                .and_then(|s| s.get("candidateIds"))
                .cloned()
                .unwrap_or_else(|| json!([]));
            let new_ids_out = step_state
                .and_then(|s| s.get("newIds"))
                .cloned()
                .unwrap_or_else(|| json!([]));
            let mut seen_ids: HashSet<i64> = merged
                .iter()
                .filter_map(|p| p.get("id").and_then(Value::as_i64))
                .collect();
            for (idx, resp) in batch.iter().enumerate() {
                let unauth = resp.is_unauthenticated
                    || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
                if resp.is_challenge || !(200..300).contains(&resp.status) {
                    if idx == 0 {
                        return DiscourseStepOutput::Error {
                            error: DiscourseError::from_http(
                                resp.status,
                                &resp.body,
                                resp.is_challenge,
                                unauth,
                                "加载最新回复楼层失败",
                            ),
                        };
                    }
                    continue;
                }
                if let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) {
                    let (badges_by_id, user_badges_by_post, user_badges_by_user) =
                        build_badge_lookup_maps(&root);
                    if let Some(arr) = root
                        .get("post_stream")
                        .and_then(|ps| ps.get("posts"))
                        .and_then(Value::as_array)
                    {
                        for p in arr {
                            let parsed = parse_post_json(
                                p,
                                &badges_by_id,
                                &user_badges_by_post,
                                &user_badges_by_user,
                                last_read,
                                topic_owner,
                            );
                            let pid = parsed.get("id").and_then(Value::as_i64).unwrap_or(0);
                            if pid > 0 && seen_ids.insert(pid) {
                                merged.push(parsed);
                            }
                        }
                    }
                }
            }
            merged.sort_by_key(|p| p.get("postNumber").and_then(Value::as_i64).unwrap_or(0));
            DiscourseStepOutput::Done {
                data: json!({ "posts": merged, "incomingStreamIds": candidate_ids, "newIds": new_ids_out }),
            }
        }
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("invalid topic tail state"),
        },
    }
}

fn step_fetch_post_by_number(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let post_number = params.get("postNumber").and_then(Value::as_i64).unwrap_or(0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let fallback_post_id = params
        .get("fallbackPostId")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);
    let last_read = params.get("lastReadPostNumber").and_then(Value::as_i64);
    let topic_owner = params.get("topicOwnerUsername").and_then(Value::as_str);

    if topic_id <= 0 || post_number <= 0 {
        return DiscourseStepOutput::Done {
            data: json!({ "post": Value::Null }),
        };
    }
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("by_number");

    match (stage, http) {
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/posts/by_number/{topic_id}/{post_number}.json"),
                "fetch_post_by_number",
            )
            .with_background(background),
            next_state: json!({ "stage": "by_number" }),
        },
        ("by_number", Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || resp.status == 429 || unauth || resp.status == 401 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "加载引用楼层失败",
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                if let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) {
                    let post_obj = root.get("post").filter(|v| v.is_object()).unwrap_or(&root);
                    if post_obj.get("id").and_then(Value::as_i64).is_some_and(|v| v > 0) {
                        let (b, ub, uu) = build_badge_lookup_maps(&root);
                        let parsed = parse_post_json(post_obj, &b, &ub, &uu, last_read, topic_owner);
                        return DiscourseStepOutput::Done {
                            data: json!({ "post": parsed }),
                        };
                    }
                }
            }
            if let Some(pid) = fallback_post_id {
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        format!("{LINUX_DO_ORIGIN}/t/{topic_id}/posts.json?post_ids[]={pid}"),
                        "fetch_post_by_number_fallback",
                    )
                    .with_background(background),
                    next_state: json!({ "stage": "fallback_id" }),
                };
            }
            if !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        false,
                        false,
                        "加载引用楼层失败",
                    ),
                };
            }
            DiscourseStepOutput::Done {
                data: json!({ "post": Value::Null }),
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
                        "加载引用楼层失败",
                    ),
                };
            }
            let parsed = serde_json::from_str::<Value>(resp.body.trim())
                .ok()
                .and_then(|root| {
                    let (b, ub, uu) = build_badge_lookup_maps(&root);
                    root.get("post_stream")
                        .and_then(|ps| ps.get("posts"))
                        .and_then(Value::as_array)
                        .and_then(|arr| arr.first())
                        .map(|p| parse_post_json(p, &b, &ub, &uu, last_read, topic_owner))
                });
            DiscourseStepOutput::Done {
                data: json!({ "post": parsed }),
            }
        }
    }
}

fn step_fetch_post_by_id(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if post_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的帖子编号"),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/posts/{post_id}.json"),
                "fetch_post_by_id",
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
                "加载帖子详情失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "帖子不存在");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let post_obj = root.get("post").filter(|v| v.is_object()).unwrap_or(&root);
    if !post_obj.is_object() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http(404, "", false, false, "帖子不存在"),
        };
    }
    let (b, ub, uu) = build_badge_lookup_maps(&root);
    let parsed = parse_post_json(post_obj, &b, &ub, &uu, None, None);
    DiscourseStepOutput::Done {
        data: json!({ "post": parsed }),
    }
}

fn step_fetch_post_replies(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let last_read = params.get("lastReadPostNumber").and_then(Value::as_i64);
    let topic_owner = params.get("topicOwnerUsername").and_then(Value::as_str);

    if post_id <= 0 {
        return DiscourseStepOutput::Done {
            data: json!({ "replies": [] }),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/posts/{post_id}/replies.json"),
                "fetch_post_replies",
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
                "加载回复列表失败",
            ),
        };
    }
    let Ok(parsed_val) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "回复列表响应格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let arr_opt = parsed_val
        .as_array()
        .or_else(|| parsed_val.get("replies").and_then(Value::as_array));
    let Some(arr) = arr_opt else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "回复列表格式无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let empty_b = HashMap::new();
    let empty_ub = HashMap::new();
    let empty_uu = HashMap::new();
    let replies: Vec<Value> = arr
        .iter()
        .map(|p| parse_post_json(p, &empty_b, &empty_ub, &empty_uu, last_read, topic_owner))
        .collect();
    DiscourseStepOutput::Done {
        data: json!({ "replies": replies }),
    }
}

const MAX_NESTED_NODE_DEPTH: usize = 64;

fn parse_json_unbounded(raw: &str) -> Result<Value, serde_json::Error> {
    use serde::Deserialize;
    let mut de = serde_json::Deserializer::from_str(raw);
    de.disable_recursion_limit();
    let val = Value::deserialize(&mut de)?;
    de.end()?;
    Ok(val)
}

fn parse_nested_node(
    node: &Value,
    badges_by_id: &HashMap<i64, Value>,
    user_badges_by_post: &HashMap<i64, Vec<Value>>,
    user_badges_by_user: &HashMap<i64, Vec<Value>>,
    last_read: Option<i64>,
    topic_owner: Option<&str>,
    depth: usize,
) -> Value {
    let mut post = parse_post_json(
        node,
        badges_by_id,
        user_badges_by_post,
        user_badges_by_user,
        last_read,
        topic_owner,
    );
    let children: Vec<Value> = if depth >= MAX_NESTED_NODE_DEPTH {
        Vec::new()
    } else {
        node.get("children")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .map(|c| {
                        parse_nested_node(
                            c,
                            badges_by_id,
                            user_badges_by_post,
                            user_badges_by_user,
                            last_read,
                            topic_owner,
                            depth + 1,
                        )
                    })
                    .collect()
            })
            .unwrap_or_default()
    };
    let direct_reply_count = node
        .get("direct_reply_count")
        .and_then(Value::as_i64)
        .unwrap_or(children.len() as i64)
        .max(0);
    post["directReplyCount"] = json!(direct_reply_count);
    post["children"] = json!(children);
    post
}

fn normalize_reaction_list_value(raw: Option<&Value>) -> Vec<String> {
    let Some(arr) = raw.and_then(Value::as_array) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for item in arr {
        let Some(name) = item
            .as_str()
            .map(|s| s.trim().trim_matches(':'))
            .filter(|s| !s.is_empty())
        else {
            continue;
        };
        if seen.insert(name.to_ascii_lowercase()) {
            out.push(name.to_string());
        }
    }
    out
}

fn step_fetch_nested_topic_tree(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let page = params.get("page").and_then(Value::as_i64).unwrap_or(0).max(0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if topic_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的话题 ID"),
        };
    }
    let Some(resp) = http else {
        let mut url = format!("{LINUX_DO_ORIGIN}/n/-/{topic_id}.json?sort=old");
        if page > 0 {
            url.push_str(&format!("&page={page}"));
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_nested_topic_tree")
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
                "加载嵌套回复树失败",
            ),
        };
    }
    let Ok(root) = parse_json_unbounded(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "嵌套回复树数据无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let topic_meta = root.get("topic").filter(|v| v.is_object()).unwrap_or(&root);
    let last_read = root
        .get("last_read_post_number")
        .and_then(Value::as_i64)
        .or_else(|| topic_meta.get("last_read_post_number").and_then(Value::as_i64));
    let topic_owner = root
        .get("details")
        .and_then(|d| d.get("created_by"))
        .and_then(|cb| cb.get("username"))
        .and_then(Value::as_str)
        .or_else(|| {
            topic_meta
                .get("details")
                .and_then(|d| d.get("created_by"))
                .and_then(|cb| cb.get("username"))
                .and_then(Value::as_str)
        })
        .or_else(|| {
            root.get("op_post")
                .and_then(|p| p.get("username"))
                .and_then(Value::as_str)
        });
    let (b, ub, uu) = build_badge_lookup_maps(&root);
    let is_nested = root.get("roots").and_then(Value::as_array).is_some()
        || root.get("op_post").is_some_and(Value::is_object);

    let (op_post, roots, flat_posts, stream_ids) = if is_nested {
        let op = root
            .get("op_post")
            .filter(|v| v.is_object())
            .map(|p| parse_nested_node(p, &b, &ub, &uu, last_read, topic_owner, 0));
        let roots_vec: Vec<Value> = root
            .get("roots")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .map(|r| parse_nested_node(r, &b, &ub, &uu, last_read, topic_owner, 0))
                    .collect()
            })
            .unwrap_or_default();
        (op, roots_vec, Vec::new(), Vec::new())
    } else {
        let mut parsed: Vec<Value> = root
            .get("post_stream")
            .and_then(|ps| ps.get("posts"))
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter(|v| v.is_object())
                    .map(|p| parse_post_json(p, &b, &ub, &uu, last_read, topic_owner))
                    .collect()
            })
            .unwrap_or_default();
        parsed.sort_by_key(|p| p.get("postNumber").and_then(Value::as_i64).unwrap_or(0));
        let op = parsed
            .iter()
            .find(|p| p.get("postNumber").and_then(Value::as_i64) == Some(1))
            .cloned();
        let rest: Vec<Value> = parsed
            .into_iter()
            .filter(|p| p.get("postNumber").and_then(Value::as_i64) != Some(1))
            .collect();
        let stream: Vec<i64> = root
            .get("post_stream")
            .and_then(|ps| ps.get("stream"))
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(Value::as_i64)
                    .filter(|&id| id > 0)
                    .collect()
            })
            .unwrap_or_default();
        (op, Vec::new(), rest, stream)
    };

    let title = topic_meta
        .get("title")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| {
            root.get("title")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
        })
        .unwrap_or_default();
    let category_id = topic_meta
        .get("category_id")
        .and_then(Value::as_i64)
        .or_else(|| root.get("category_id").and_then(Value::as_i64))
        .filter(|&v| v > 0);
    let category_name = topic_meta
        .get("category_name")
        .and_then(Value::as_str)
        .or_else(|| root.get("category_name").and_then(Value::as_str))
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let tags = parse_tags_array(topic_meta.get("tags").or_else(|| root.get("tags")));
    let posts_count = topic_meta
        .get("posts_count")
        .and_then(Value::as_i64)
        .or_else(|| root.get("posts_count").and_then(Value::as_i64))
        .or_else(|| {
            op_post
                .as_ref()
                .and_then(|p| p.get("replyCount"))
                .and_then(Value::as_i64)
        })
        .filter(|&v| v > 0)
        .unwrap_or(1);
    let highest_post_number = topic_meta
        .get("highest_post_number")
        .and_then(Value::as_i64)
        .or_else(|| root.get("highest_post_number").and_then(Value::as_i64))
        .filter(|&v| v > 0)
        .unwrap_or(posts_count);
    let views = root
        .get("views")
        .and_then(Value::as_i64)
        .or_else(|| topic_meta.get("views").and_then(Value::as_i64))
        .filter(|&v| v > 0);
    let bookmarked = topic_meta
        .get("bookmarked")
        .and_then(Value::as_bool)
        .or_else(|| root.get("bookmarked").and_then(Value::as_bool))
        .or_else(|| {
            op_post
                .as_ref()
                .and_then(|p| p.get("bookmarked"))
                .and_then(Value::as_bool)
        })
        .unwrap_or(false);
    let bookmark_id = topic_meta
        .get("bookmark_id")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0)
        .or_else(|| root.get("bookmark_id").and_then(Value::as_i64).filter(|&v| v > 0))
        .or_else(|| {
            op_post
                .as_ref()
                .and_then(|p| p.get("bookmarkId"))
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
        });
    let mut valid_reactions = normalize_reaction_list_value(
        topic_meta
            .get("valid_reactions")
            .or_else(|| root.get("valid_reactions")),
    );
    if valid_reactions.is_empty() {
        if let Some(arr) = op_post
            .as_ref()
            .and_then(|p| p.get("reactions"))
            .and_then(Value::as_array)
        {
            let ids: Vec<Value> = arr
                .iter()
                .filter_map(|r| r.get("id").cloned())
                .collect();
            valid_reactions = normalize_reaction_list_value(Some(&Value::Array(ids)));
        }
    }
    let op_username = op_post
        .as_ref()
        .and_then(|p| p.get("username"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| topic_owner.map(str::trim).filter(|s| !s.is_empty()));

    DiscourseStepOutput::Done {
        data: json!({
            "kind": if is_nested { "nested" } else { "flat" },
            "meta": {
                "title": title,
                "categoryId": category_id,
                "categoryName": category_name,
                "tags": tags,
                "postsCount": posts_count,
                "highestPostNumber": highest_post_number,
                "views": views,
                "bookmarked": bookmarked,
                "bookmarkId": bookmark_id,
                "validReactions": valid_reactions,
                "opUsername": op_username,
                "lastReadPostNumber": last_read,
            },
            "opPost": op_post,
            "roots": roots,
            "posts": flat_posts,
            "streamIds": stream_ids,
            "hasMoreRoots": root.get("has_more_roots").and_then(Value::as_bool).unwrap_or(false),
            "page": root.get("page").and_then(Value::as_i64).unwrap_or(page),
        }),
    }
}

fn step_fetch_direct_link_preview(
    scope: Option<&str>,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    if topic_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的话题 ID"),
        };
    }
    let post_number = params
        .get("postNumber")
        .and_then(Value::as_i64)
        .filter(|&v| v > 1 && v != 999_999);
    let Some(resp) = http else {
        let url = match post_number {
            Some(floor) => format!("{LINUX_DO_ORIGIN}/t/{topic_id}/{floor}.json"),
            None => format!("{LINUX_DO_ORIGIN}/t/{topic_id}.json"),
        };
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_direct_link_preview").with_background(true),
            next_state: json!({ "stage": "done" }),
        };
    };
    if resp.is_challenge || resp.is_unauthenticated || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Done {
            data: json!({ "preview": Value::Null }),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Done {
            data: json!({ "preview": Value::Null }),
        };
    };
    let raw_title = root
        .get("title")
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty())
        .or_else(|| root.get("fancy_title").and_then(Value::as_str))
        .unwrap_or_default();
    let title = decode_html_snippet(raw_title);
    if title.is_empty() {
        return DiscourseStepOutput::Done {
            data: json!({ "preview": Value::Null }),
        };
    }
    let posts = root
        .get("post_stream")
        .and_then(|ps| ps.get("posts"))
        .and_then(Value::as_array);
    let chosen_post = posts.and_then(|arr| {
        post_number
            .and_then(|f| arr.iter().find(|p| p.get("post_number").and_then(Value::as_i64) == Some(f)))
            .or_else(|| arr.iter().find(|p| p.get("post_number").and_then(Value::as_i64) == Some(1)))
            .or_else(|| arr.first())
    });
    let created_by = root.get("details").and_then(|d| d.get("created_by"));
    let chosen_num = chosen_post
        .and_then(|p| p.get("post_number"))
        .and_then(Value::as_i64)
        .unwrap_or(1);
    let blurb: String = decode_html_snippet(
        chosen_post
            .and_then(|p| p.get("cooked"))
            .and_then(Value::as_str)
            .unwrap_or_default(),
    )
    .chars()
    .take(220)
    .collect();
    let username = chosen_post
        .and_then(|p| p.get("username"))
        .and_then(Value::as_str)
        .or_else(|| created_by.and_then(|u| u.get("username")).and_then(Value::as_str))
        .unwrap_or_default();
    let avatar_template = chosen_post
        .and_then(|p| p.get("avatar_template"))
        .and_then(Value::as_str)
        .or_else(|| {
            created_by
                .and_then(|u| u.get("avatar_template"))
                .and_then(Value::as_str)
        })
        .unwrap_or_default();
    let created_at = chosen_post
        .and_then(|p| p.get("created_at"))
        .and_then(Value::as_str)
        .or_else(|| root.get("created_at").and_then(Value::as_str))
        .unwrap_or_default();
    let like_count = chosen_post
        .and_then(|p| {
            p.get("like_count")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .or_else(|| {
                    p.get("actions_summary")
                        .and_then(Value::as_array)
                        .and_then(|arr| {
                            arr.iter()
                                .find(|a| a.get("id").and_then(Value::as_i64) == Some(2))
                                .and_then(|a| a.get("count"))
                                .and_then(Value::as_i64)
                        })
                        .filter(|&v| v > 0)
                })
        })
        .unwrap_or(0);
    let cat_id = root
        .get("category_id")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);
    let (cat_name, cat_color, _) = resolve_optional_category_meta_fields(scope, cat_id);
    DiscourseStepOutput::Done {
        data: json!({
            "preview": {
                "topicId": topic_id,
                "postNumber": chosen_num,
                "visited": root.get("last_read_post_number").and_then(Value::as_i64).unwrap_or(0) > 0,
                "title": title,
                "blurb": blurb,
                "username": username,
                "avatarTemplate": avatar_template,
                "createdAt": created_at,
                "categoryId": cat_id,
                "categoryName": cat_name,
                "categoryColorHex": cat_color,
                "likeCount": like_count,
                "postsCount": root.get("posts_count").and_then(Value::as_i64).unwrap_or(1).max(1),
            }
        }),
    }
}

fn step_fetch_nested_topic_children(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let post_number = params.get("postNumber").and_then(Value::as_i64).unwrap_or(0);
    let page = params.get("page").and_then(Value::as_i64).unwrap_or(0).max(0);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if topic_id <= 0 || post_number <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的话题或楼层编号"),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/n/-/{topic_id}/children/{post_number}.json?sort=old&page={page}&depth=1"),
                "fetch_nested_topic_children",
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
                "加载子回复失败",
            ),
        };
    }
    let Ok(root) = parse_json_unbounded(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "子回复数据无效");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let (b, ub, uu) = build_badge_lookup_maps(&root);
    let children: Vec<Value> = root
        .get("children")
        .and_then(Value::as_array)
        .map(|arr| arr.iter().map(|c| parse_nested_node(c, &b, &ub, &uu, None, None, 0)).collect())
        .unwrap_or_default();
    DiscourseStepOutput::Done {
        data: json!({
            "children": children,
            "hasMore": root.get("has_more").and_then(Value::as_bool).unwrap_or(false),
            "page": root.get("page").and_then(Value::as_i64).unwrap_or(page),
            "rawRoot": root,
        }),
    }
}

fn step_fetch_post_revisions(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let revision = params
        .get("revision")
        .and_then(Value::as_i64)
        .filter(|&v| v > 0);
    if post_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的帖子编号"),
        };
    }
    let Some(resp) = http else {
        let seg = revision
            .map(|r| r.to_string())
            .unwrap_or_else(|| "latest".to_string());
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/posts/{post_id}/revisions/{seg}.json"),
                "fetch_post_revisions",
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
                "加载编辑历史失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        let mut err = DiscourseError::from_http(resp.status, &resp.body, false, false, "编辑记录解析失败");
        err.code = "invalid_payload".to_string();
        return DiscourseStepOutput::Error { error: err };
    };
    let current_rev = root
        .get("current_revision")
        .and_then(Value::as_i64)
        .unwrap_or_else(|| revision.unwrap_or(2));
    let body_changes = root.get("body_changes").filter(|v| v.is_object());
    let body_changes_html = body_changes
        .and_then(|bc| {
            bc.get("inline")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
                .or_else(|| bc.get("side_by_side_markdown").and_then(Value::as_str).filter(|s| !s.is_empty()))
                .or_else(|| bc.get("side_by_side").and_then(Value::as_str).filter(|s| !s.is_empty()))
        })
        .unwrap_or_default();
    let title_changes = root.get("title_changes").filter(|v| v.is_object());
    let title_changes_html = title_changes
        .and_then(|tc| {
            tc.get("inline")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
                .or_else(|| tc.get("side_by_side").and_then(Value::as_str).filter(|s| !s.is_empty()))
        })
        .unwrap_or_default();
    let display_name = root
        .get("display_name")
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty())
        .or_else(|| root.get("display_username").and_then(Value::as_str).filter(|s| !s.trim().is_empty()))
        .unwrap_or_default();

    DiscourseStepOutput::Done {
        data: json!({
            "postId": post_id,
            "currentRevision": current_rev,
            "previousRevision": root.get("previous_revision").and_then(Value::as_i64),
            "nextRevision": root.get("next_revision").and_then(Value::as_i64),
            "versionCount": root.get("version_count").and_then(Value::as_i64).unwrap_or(current_rev),
            "username": root.get("username").and_then(Value::as_str).unwrap_or_default(),
            "displayName": display_name,
            "avatarTemplate": root.get("avatar_template").and_then(Value::as_str).unwrap_or_default(),
            "createdAt": root.get("created_at").and_then(Value::as_str).unwrap_or_default(),
            "editReason": root.get("edit_reason").and_then(Value::as_str).unwrap_or_default(),
            "bodyChangesHtml": body_changes_html,
            "titleChangesHtml": title_changes_html,
        }),
    }
}

fn step_fetch_reaction_users(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let reaction_id = params
        .get("reactionId")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    if post_id <= 0 {
        return DiscourseStepOutput::Done {
            data: json!({ "groups": [] }),
        };
    }
    let Some(resp) = http else {
        let mut url = format!("{LINUX_DO_ORIGIN}/discourse-reactions/posts/{post_id}/reactions-users.json");
        if let Some(rid) = reaction_id {
            url.push_str(&format!("?reaction_value={}", encode_url_component(rid)));
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_reaction_users"),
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
                "加载表态用户失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Done {
            data: json!({ "groups": [] }),
        };
    };
    let raw_groups = root
        .get("reaction_users")
        .and_then(Value::as_array)
        .or_else(|| root.as_array());
    let groups: Vec<Value> = raw_groups
        .map(|arr| {
            arr.iter()
                .filter_map(|g| {
                    let id = g.get("id").and_then(Value::as_str)?.trim();
                    if id.is_empty() {
                        return None;
                    }
                    let users: Vec<Value> = g
                        .get("users")
                        .and_then(Value::as_array)
                        .map(|u_arr| {
                            u_arr
                                .iter()
                                .filter_map(|u| {
                                    let uname = u.get("username").and_then(Value::as_str)?.trim();
                                    if uname.is_empty() {
                                        return None;
                                    }
                                    Some(json!({
                                        "username": uname,
                                        "name": u.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
                                        "avatarTemplate": u.get("avatar_template").and_then(Value::as_str).unwrap_or_default(),
                                    }))
                                })
                                .collect()
                        })
                        .unwrap_or_default();
                    let count = g
                        .get("count")
                        .and_then(Value::as_i64)
                        .unwrap_or(users.len() as i64)
                        .max(users.len() as i64);
                    Some(json!({ "id": id, "count": count, "users": users }))
                })
                .collect()
        })
        .unwrap_or_default();
    DiscourseStepOutput::Done {
        data: json!({ "groups": groups }),
    }
}

fn step_fetch_poll_voters(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let poll_name = params
        .get("pollName")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let option_id = params
        .get("optionId")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let page = params.get("page").and_then(Value::as_i64).unwrap_or(1).max(1);
    if post_id <= 0 || poll_name.is_empty() || option_id.is_empty() {
        return DiscourseStepOutput::Done {
            data: json!({ "voters": [] }),
        };
    }
    let Some(resp) = http else {
        let url = format!(
            "{LINUX_DO_ORIGIN}/polls/voters.json?post_id={post_id}&poll_name={}&option_id={}&page={page}",
            encode_url_component(poll_name),
            encode_url_component(option_id),
        );
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(url, "fetch_poll_voters"),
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
                "加载投票成员失败",
            ),
        };
    }
    let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) else {
        return DiscourseStepOutput::Done {
            data: json!({ "voters": [] }),
        };
    };
    let raw_voters = match root.get("voters") {
        Some(Value::Array(arr)) => Some(arr.as_slice()),
        Some(Value::Object(map)) => map
            .get(option_id)
            .and_then(Value::as_array)
            .or_else(|| map.values().find_map(Value::as_array))
            .map(Vec::as_slice),
        _ => None,
    };
    let voters: Vec<Value> = raw_voters
        .map(|arr| {
            arr.iter()
                .filter_map(|u| {
                    let uname = u.get("username").and_then(Value::as_str)?.trim();
                    if uname.is_empty() {
                        return None;
                    }
                    Some(json!({
                        "username": uname,
                        "name": u.get("name").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()),
                        "avatarTemplate": u.get("avatar_template").and_then(Value::as_str).unwrap_or_default(),
                    }))
                })
                .collect()
        })
        .unwrap_or_default();
    DiscourseStepOutput::Done {
        data: json!({ "voters": voters }),
    }
}

fn step_fetch_post_location_by_id(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    if post_id <= 0 {
        return DiscourseStepOutput::Done { data: Value::Null };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/posts/{post_id}.json"),
                "fetch_post_location_by_id",
            ),
            next_state: json!({ "stage": "done" }),
        };
    };
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Done { data: Value::Null };
    }
    let location = serde_json::from_str::<Value>(resp.body.trim())
        .ok()
        .and_then(|obj| {
            let tid = obj.get("topic_id").and_then(Value::as_i64).filter(|&v| v > 0)?;
            let pnum = obj
                .get("post_number")
                .and_then(Value::as_i64)
                .filter(|&v| v > 0)
                .unwrap_or(1);
            Some(json!({ "topicId": tid, "postNumber": pnum }))
        });
    DiscourseStepOutput::Done {
        data: location.unwrap_or(Value::Null),
    }
}

fn extract_ai_summary_text(body: &str) -> Option<String> {
    let val: Value = serde_json::from_str(body.trim()).ok()?;
    let raw = val
        .get("ai_topic_summary")
        .and_then(|s| s.get("summarized_text"))
        .and_then(Value::as_str)
        .or_else(|| val.get("summarized_text").and_then(Value::as_str))
        .or_else(|| val.get("summary").and_then(Value::as_str))?;
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn step_fetch_topic_ai_summary(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    if topic_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的话题 ID"),
        };
    }
    let allow_generate = params
        .get("allowGenerate")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let background = params
        .get("background")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("get");

    match (stage, http) {
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/discourse-ai/summarization/t/{topic_id}.json"),
                "fetch_topic_ai_summary",
            )
            .with_background(background),
            next_state: json!({ "stage": "get" }),
        },
        ("get", Some(resp)) => {
            if resp.is_challenge || resp.status == 429 || resp.status == 403 || resp.status == 401 {
                let msg = if resp.status == 403 {
                    "当前账号等级或该话题暂不支持 AI 总结"
                } else {
                    "加载 AI 总结失败"
                };
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        resp.is_unauthenticated || resp.status == 401,
                        msg,
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                if let Some(text) = extract_ai_summary_text(&resp.body) {
                    return DiscourseStepOutput::Done {
                        data: json!({ "summary": text }),
                    };
                }
            } else if !matches!(resp.status, 404 | 405) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(resp.status, &resp.body, false, false, "加载 AI 总结失败"),
                };
            }
            if !allow_generate {
                return DiscourseStepOutput::Done {
                    data: json!({ "summary": Value::Null }),
                };
            }
            let mut form = BTreeMap::new();
            form.insert("stream".to_string(), "false".to_string());
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::post_form(
                    format!("{LINUX_DO_ORIGIN}/discourse-ai/summarization/t/{topic_id}"),
                    form,
                    "generate_topic_ai_summary",
                ),
                next_state: json!({ "stage": "post" }),
            }
        }
        ("post", Some(resp)) => {
            if resp.is_challenge || resp.status == 429 || resp.status == 403 || resp.status == 401 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http_write(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        resp.is_unauthenticated || resp.status == 401,
                        "生成 AI 总结失败",
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                if let Some(text) = extract_ai_summary_text(&resp.body) {
                    return DiscourseStepOutput::Done {
                        data: json!({ "summary": text }),
                    };
                }
                return DiscourseStepOutput::Done {
                    data: json!({ "summary": Value::Null, "pending": true }),
                };
            }
            if matches!(resp.status, 404 | 405) {
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        format!("{LINUX_DO_ORIGIN}/discourse-ai/summarization/t/{topic_id}.json?stream=true"),
                        "fetch_topic_ai_summary_legacy",
                    ),
                    next_state: json!({ "stage": "legacy" }),
                };
            }
            DiscourseStepOutput::Error {
                error: DiscourseError::from_http_write(resp.status, &resp.body, false, false, "生成 AI 总结失败"),
            }
        }
        (_, Some(resp)) => {
            if !resp.is_challenge && (200..300).contains(&resp.status) {
                if let Some(text) = extract_ai_summary_text(&resp.body) {
                    return DiscourseStepOutput::Done {
                        data: json!({ "summary": text }),
                    };
                }
            }
            DiscourseStepOutput::Done {
                data: json!({ "summary": Value::Null }),
            }
        }
    }
}
