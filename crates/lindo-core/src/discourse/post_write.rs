use crate::discourse::error_codec::is_discourse_unauthenticated;
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashSet};

pub fn step_post_write(
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "fetch_post_raw" => step_fetch_post_raw(params, step_state, http),
        "update_topic_metadata" => step_update_topic_metadata(params, http),
        "delete_post" => step_delete_post(params, http),
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown post_write op: {op}")),
        },
    }
}

fn step_fetch_post_raw(
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let post_number = params.get("postNumber").and_then(Value::as_i64).unwrap_or(0);
    if post_id <= 0 && (topic_id <= 0 || post_number <= 0) {
        return DiscourseStepOutput::Done {
            data: json!({ "raw": Value::Null }),
        };
    }
    let stage = step_state
        .and_then(|s| s.get("stage").and_then(Value::as_str))
        .unwrap_or("post_json");

    match (stage, http) {
        (_, None) if post_id > 0 => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/posts/{post_id}.json"),
                "fetch_post_raw_json",
            ),
            next_state: json!({ "stage": "post_json" }),
        },
        (_, None) => DiscourseStepOutput::Http {
            request: HttpRequestSpec::get(
                format!("{LINUX_DO_ORIGIN}/raw/{topic_id}/{post_number}"),
                "fetch_post_raw_text",
            )
            .with_header("Accept", "text/plain"),
            next_state: json!({ "stage": "raw_text" }),
        },
        ("post_json", Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || unauth || resp.status == 401 || resp.status == 429 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "读取帖子原始内容失败",
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                if let Ok(root) = serde_json::from_str::<Value>(resp.body.trim()) {
                    let post = root.get("post").filter(|v| v.is_object()).unwrap_or(&root);
                    if let Some(raw) = post
                        .get("raw")
                        .and_then(Value::as_str)
                        .filter(|s| !s.trim().is_empty())
                    {
                        return DiscourseStepOutput::Done {
                            data: json!({ "raw": raw }),
                        };
                    }
                }
            }
            if topic_id > 0 && post_number > 0 {
                return DiscourseStepOutput::Http {
                    request: HttpRequestSpec::get(
                        format!("{LINUX_DO_ORIGIN}/raw/{topic_id}/{post_number}"),
                        "fetch_post_raw_text",
                    )
                    .with_header("Accept", "text/plain"),
                    next_state: json!({ "stage": "raw_text" }),
                };
            }
            if !(200..300).contains(&resp.status) {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        false,
                        false,
                        "读取帖子原始内容失败",
                    ),
                };
            }
            DiscourseStepOutput::Done {
                data: json!({ "raw": Value::Null }),
            }
        }
        (_, Some(resp)) => {
            let unauth = resp.is_unauthenticated
                || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
            if resp.is_challenge || unauth || resp.status == 401 || resp.status == 429 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::from_http(
                        resp.status,
                        &resp.body,
                        resp.is_challenge,
                        unauth,
                        "读取帖子原始内容失败",
                    ),
                };
            }
            if (200..300).contains(&resp.status) {
                let trimmed_start = resp.body.trim_start();
                let low = trimmed_start.get(..15).unwrap_or(trimmed_start).to_ascii_lowercase();
                if !low.starts_with("<!doctype") && !low.starts_with("<html") {
                    let text = resp.body.trim();
                    if !text.is_empty() {
                        return DiscourseStepOutput::Done {
                            data: json!({ "raw": text }),
                        };
                    }
                }
            }
            DiscourseStepOutput::Done {
                data: json!({ "raw": Value::Null }),
            }
        }
    }
}

fn step_update_topic_metadata(
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    let topic_id = params.get("topicId").and_then(Value::as_i64).unwrap_or(0);
    let Some(resp) = http else {
        if topic_id <= 0 {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("话题编号无效"),
            };
        }
        let title = params
            .get("title")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let include_cat_tags = params
            .get("includeCategoryAndTags")
            .and_then(Value::as_bool)
            .unwrap_or(true);
        let mut form = BTreeMap::new();
        if let Some(t) = title {
            form.insert("title".to_string(), t.to_string());
        }
        if include_cat_tags {
            if let Some(cid) = params.get("categoryId").and_then(Value::as_i64).filter(|&v| v > 0) {
                form.insert("category_id".to_string(), cid.to_string());
            }
            if let Some(tags_arr) = params.get("tags").and_then(Value::as_array) {
                let mut seen = HashSet::new();
                let clean_tags: Vec<String> = tags_arr
                    .iter()
                    .filter_map(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .filter(|s| seen.insert(s.to_string()))
                    .map(ToOwned::to_owned)
                    .collect();
                if clean_tags.is_empty() {
                    form.insert("tags".to_string(), String::new());
                } else {
                    for (idx, t) in clean_tags.into_iter().enumerate() {
                        form.insert(format!("tags[{idx}]"), t);
                    }
                }
            }
        }
        if form.is_empty() {
            return DiscourseStepOutput::Error {
                error: DiscourseError::invalid_params("请至少提供标题、分类或标签中的一项修改"),
            };
        }
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::put_form(
                format!("{LINUX_DO_ORIGIN}/t/-/{topic_id}.json"),
                form,
                "update_topic_metadata",
            )
            .with_referer(format!("{LINUX_DO_ORIGIN}/t/{topic_id}")),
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
                "更新话题信息失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "更新话题信息失败") {
        return DiscourseStepOutput::Error { error: err };
    }
    let updated_title = serde_json::from_str::<Value>(resp.body.trim())
        .ok()
        .and_then(|v| {
            v.get("basic_topic")
                .and_then(|bt| bt.get("title"))
                .and_then(Value::as_str)
                .or_else(|| v.get("title").and_then(Value::as_str))
                .map(ToOwned::to_owned)
        });
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "title": updated_title }),
    }
}

fn step_delete_post(params: &Value, http: Option<&HttpResponseInput>) -> DiscourseStepOutput {
    let post_id = params.get("postId").and_then(Value::as_i64).unwrap_or(0);
    if post_id <= 0 {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("无效的帖子编号"),
        };
    }
    let Some(resp) = http else {
        return DiscourseStepOutput::Http {
            request: HttpRequestSpec::delete(
                format!("{LINUX_DO_ORIGIN}/posts/{post_id}.json"),
                "delete_post",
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
                "删除帖子失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "删除帖子失败") {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true }),
    }
}
