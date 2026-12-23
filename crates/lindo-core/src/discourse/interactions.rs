use crate::discourse::error_codec::is_discourse_unauthenticated;
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub fn step_interactions(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "delete_post_boost" => step_delete_post_boost(params, http),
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
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                "删除短评失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "删除短评失败") {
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
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                "删除书签失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "删除书签失败") {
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
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                "取消话题收藏失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "取消话题收藏失败") {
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
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                if accept { "采纳解答失败" } else { "取消采纳失败" },
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(
        resp.status,
        &resp.body,
        unauth,
        if accept { "采纳解答失败" } else { "取消采纳失败" },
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
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                "举报提交失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "举报提交失败") {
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
    let unauth = resp.is_unauthenticated
        || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
    if resp.is_challenge || !(200..300).contains(&resp.status) {
        return DiscourseStepOutput::Error {
            error: DiscourseError::from_http_write(
                resp.status,
                &resp.body,
                resp.is_challenge,
                unauth,
                "更新话题通知级别失败",
            ),
        };
    }
    if let Some(err) = DiscourseError::check_2xx_business_error(resp.status, &resp.body, unauth, "更新话题通知级别失败") {
        return DiscourseStepOutput::Error { error: err };
    }
    DiscourseStepOutput::Done {
        data: json!({ "ok": true, "level": level }),
    }
}
