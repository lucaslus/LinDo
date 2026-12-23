use crate::discourse::error_codec::{decode_html_entities, strip_html_tags};
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::HashSet;

pub fn localize_small_action_code(action_code: &str) -> &'static str {
    match action_code.trim().to_ascii_lowercase().as_str() {
        "closed.enabled" => "关闭了该话题",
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
        "public_topic" => "将话题设为公开",
        "private_topic" => "将话题转为私信",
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

pub fn step_topic_read(
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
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
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown topic_read op: {op}")),
        },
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
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("get");

    match (stage, http) {
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/discourse-ai/summarization/t/{topic_id}.json"),
                "fetch_topic_ai_summary",
            ),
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
            let mut form = std::collections::BTreeMap::new();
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
