//! Unified cross-platform Discourse / linux.do business API layer (`crates/lindo-core/src/discourse`).
//!
//! Architecture:
//! - Pure stateless Sans-IO step engine (`ug_discourse_step`) with ZERO per-request FFI handles.
//! - Native async driver (`execute_async`) running directly on `BridgeEngine::request_for_session`
//!   for Desktop, iOS 15.0+, Android (`AndroidLindoWebViewHost`), and HarmonyOS (`HarmonyLindoWebViewHost`).
//! - Canonical cross-platform DTOs (`types.rs`) and Chinese error codec (`error_codec.rs`).

pub mod chat;
pub mod connect_uploads;
pub mod drafts;
pub mod error_codec;
pub mod feed;
pub mod interactions;
pub mod notifications;
pub mod post_write;
pub mod private_messages;
pub mod search_tags;
pub mod site_meta;
pub mod topic_read;
pub mod types;
pub mod users_social;

use crate::bridge::{BridgeEngine, ExpectedSession};
use crate::discourse::types::{DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput};
use crate::host::CoreHostHandle;
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap};
use std::future::Future;
use std::pin::Pin;
use std::task::Poll;

const MAX_SANS_IO_STEPS: usize = 32;

/// Returns true for mutating/non-idempotent Discourse operations whose 5xx/status=0
/// failures must NEVER be marked `retryable: true` (prevents duplicate posts/toggles).
pub fn is_write_op(op: &str) -> bool {
    matches!(
        op,
        "record_template_use"
            | "create_topic"
            | "create_reply"
            | "update_post"
            | "update_topic_metadata"
            | "delete_post"
            | "toggle_post_reaction"
            | "toggle_core_post_like"
            | "create_post_boost"
            | "delete_post_boost"
            | "vote_in_poll"
            | "remove_poll_vote"
            | "save_bookmark"
            | "delete_bookmark"
            | "remove_topic_bookmarks"
            | "accept_solution"
            | "unaccept_solution"
            | "flag_post"
            | "set_topic_notification_level"
            | "send_private_message"
            | "archive_private_message"
            | "invite_pm_user"
            | "remove_pm_user"
            | "save_cloud_draft"
            | "delete_cloud_draft"
            | "toggle_follow_user"
            | "request_user_archive"
            | "send_topic_timings"
            | "mark_notifications_read"
            | "send_chat_message"
            | "mark_chat_read"
            | "open_direct_chat_channel"
            | "update_user_profile"
            | "set_user_badge_title"
    )
}

/// Returns true strictly for pure read-only Discourse operations.
/// Excludes mutating/POST endpoints (`poll_message_bus`, `fetch_upload_short_urls`,
/// and `fetch_topic_ai_summary` when generation is enabled).
pub fn is_read_only_op(op: &str, params: &Value) -> bool {
    if !op.starts_with("fetch_") && !op.starts_with("search_") {
        return false;
    }
    if op == "fetch_upload_short_urls" {
        return false;
    }
    if op == "fetch_topic_ai_summary"
        && params.get("allowGenerate").and_then(Value::as_bool) != Some(false)
    {
        return false;
    }
    true
}

fn stale_session_err_json(msg: &str) -> String {
    let err = DiscourseError {
        code: "stale_session".to_string(),
        message_zh: msg.to_string(),
        status: 0,
        retryable: false,
        is_challenge: false,
        is_challenge_429: false,
        is_unauthenticated: false,
        local_cooldown: false,
        rate_limited_ms: None,
        raw_error: None,
    };
    serde_json::to_string(&err).unwrap_or(err.message_zh)
}

/// Stateless Sans-IO step router for all unified Discourse business operations.
pub fn step_discourse_op(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    step_discourse_op_with_batch(scope, op, params, step_state, http, None)
}

/// Stateless Sans-IO step router supporting parallel `HttpBatch` responses in a single step.
pub fn step_discourse_op_with_batch(
    scope: Option<&str>,
    op: &str,
    params: &Value,
    step_state: Option<&Value>,
    http: Option<&HttpResponseInput>,
    http_batch: Option<&[HttpResponseInput]>,
) -> DiscourseStepOutput {
    if step_state.is_some() && http.is_none() && http_batch.is_none() {
        return DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params("stepState requires httpResponse"),
        };
    }
    let out = match op {
        // Domain 1: Site & Metadata
        "record_template_use"
        | "fetch_site_categories"
        | "fetch_forum_templates"
        | "fetch_site_emojis"
        | "fetch_community_about"
        | "fetch_current_session"
        | "fetch_site_enabled_reactions"
        | "poll_message_bus" => site_meta::step_site_meta(op, params, step_state, http),
        // Domain 2: Topic Feeds & Discovery
        "build_custom_range_query"
        | "fetch_read_history_topics"
        | "fetch_topic_feed"
        | "fetch_custom_range_top_topics" => {
            feed::step_feed(scope, op, params, step_state, http)
        }
        // Domain 3: Topic Detail & Post Stream
        "resolve_topic_reply_cost"
        | "extract_new_tail_ids"
        | "localize_small_action_code"
        | "fetch_post_location_by_id"
        | "fetch_topic_ai_summary"
        | "fetch_topic_detail"
        | "fetch_posts_by_ids"
        | "fetch_new_topic_replies"
        | "fetch_topic_tail_new_posts"
        | "fetch_post_by_number"
        | "fetch_post_by_id"
        | "fetch_post_replies"
        | "fetch_nested_topic_tree"
        | "fetch_nested_topic_children"
        | "fetch_direct_link_preview"
        | "fetch_post_revisions"
        | "fetch_reaction_users"
        | "fetch_poll_voters" => {
            topic_read::step_topic_read(scope, op, params, step_state, http, http_batch)
        }
        // Domain 4: Post Creation / Editing / Deletion
        "fetch_post_raw"
        | "create_topic"
        | "create_reply"
        | "update_post"
        | "update_topic_metadata"
        | "delete_post" => post_write::step_post_write(op, params, step_state, http),
        // Domain 5: Post Interactions, Polls, Bookmarks, Solutions & Flags
        "toggle_post_reaction"
        | "toggle_core_post_like"
        | "create_post_boost"
        | "delete_post_boost"
        | "vote_in_poll"
        | "remove_poll_vote"
        | "save_bookmark"
        | "delete_bookmark"
        | "remove_topic_bookmarks"
        | "accept_solution"
        | "unaccept_solution"
        | "flag_post"
        | "set_topic_notification_level" => {
            interactions::step_interactions(scope, op, params, step_state, http)
        }
        // Domain 6: Notifications
        "translate_notification_message"
        | "format_notification_group_summary"
        | "normalize_notifications_load_more"
        | "parse_notifications_payload"
        | "fetch_notifications_page"
        | "mark_notifications_read" => notifications::step_notifications(op, params, step_state, http),
        // Domain 7: Private Messages
        "normalize_pm_recipients"
        | "fetch_private_messages"
        | "send_private_message"
        | "archive_private_message"
        | "invite_pm_user"
        | "remove_pm_user" => private_messages::step_private_messages(scope, op, params, http),
        // Domain 7b: Direct & Public Chat
        "fetch_chat_channels"
        | "fetch_chat_history"
        | "send_chat_message"
        | "mark_chat_read"
        | "open_direct_chat_channel" => chat::step_chat(op, params, http),
        // Domain 8: Search & Mentions
        "extract_inline_user_term"
        | "search_community"
        | "search_directory_users"
        | "search_mention_users"
        | "search_topics_for_link_picker"
        | "fetch_category_allowed_tags"
        | "search_browse_tags" => {
            search_tags::step_search_tags(scope, op, params, step_state, http, http_batch)
        }
        // Domain 9: Cloud Drafts
        "fetch_cloud_drafts"
        | "fetch_cloud_draft_by_key"
        | "save_cloud_draft"
        | "delete_cloud_draft" => drafts::step_drafts(op, params, step_state, http),
        // Domain 10: Users, Social, Badges, Bookmarks & Preferences
        "fetch_pending_posts"
        | "toggle_follow_user"
        | "fetch_user_follow_list"
        | "request_user_archive"
        | "fetch_public_user_profile"
        | "fetch_user_card"
        | "fetch_user_summary"
        | "fetch_user_actions"
        | "fetch_user_bookmarks"
        | "fetch_user_badges"
        | "fetch_all_site_badges"
        | "fetch_badge_detail"
        | "fetch_user_follow_feed"
        | "fetch_user_preferences"
        | "update_user_profile"
        | "set_user_badge_title" => {
            users_social::step_users_social(scope, op, params, step_state, http, http_batch)
        }
        // Domain 11: Connect HTML, Short-URLs & Topic Timings
        "parse_connect_html"
        | "build_connect_profile_report"
        | "build_connect_session_baseline"
        | "normalize_short_upload_key"
        | "fetch_upload_short_urls"
        | "send_topic_timings" => connect_uploads::step_connect_uploads(op, params, http),
        // Pure helper shared across domains
        "classify_boost_error" => {
            let raw = params.get("rawError").and_then(Value::as_str);
            let (is_limit, msg) = error_codec::classify_boost_submit_failure(raw);
            DiscourseStepOutput::Done {
                data: json!({ "isLimitOrDuplicate": is_limit, "messageZh": msg }),
            }
        }
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unsupported discourse op: {op}")),
        },
    };
    if let DiscourseStepOutput::Error { mut error } = out {
        if is_write_op(op)
            || (op == "fetch_topic_ai_summary"
                && step_state.and_then(|s| s.get("stage").and_then(Value::as_str)) == Some("post"))
        {
            error.retryable = error.is_challenge || error.status == 429;
        }
        if let Some(resp) = http.or_else(|| http_batch.and_then(|b| b.first())) {
            if resp.local_cooldown {
                error.local_cooldown = true;
            }
            if resp.is_challenge_429 || (resp.status == 429 && resp.is_challenge) {
                error.is_challenge_429 = true;
            }
            if let Some(ms) = resp.rate_limited_ms.filter(|&m| m > 0) {
                error.rate_limited_ms = Some(ms);
            } else if error.rate_limited_ms.is_none() && resp.status == 429 {
                let retry_after = resp
                    .headers
                    .iter()
                    .find(|(k, _)| k.eq_ignore_ascii_case("retry-after"))
                    .map(|(_, v)| v.as_str());
                let reset = resp
                    .headers
                    .iter()
                    .find(|(k, _)| {
                        k.eq_ignore_ascii_case("x-ratelimit-reset")
                            || k.eq_ignore_ascii_case("ratelimit-reset")
                            || k.eq_ignore_ascii_case("x-rate-limit-reset")
                    })
                    .map(|(_, v)| v.as_str());
                if retry_after.is_some() || reset.is_some() {
                    error.rate_limited_ms = crate::unified_net_guard::server_retry_after_ms(
                        retry_after,
                        reset,
                        Some(&resp.body),
                        crate::bridge::now_epoch_ms() as i64,
                    )
                    .and_then(|ms| u64::try_from(ms).ok())
                    .filter(|&ms| ms > 0);
                }
            }
            // P8 single-track fix: when HTTP 429 carries header-only `Retry-After` /
            // `X-RateLimit-Reset` (e.g. `Retry-After: 60998` daily action quota with empty or
            // generic body), format `message_zh` canonically inside core so Desktop, Android,
            // HarmonyOS, and iOS all render hours/minutes identically without per-platform forks.
            if error.status == 429 && !error.local_cooldown {
                if let Some(ms) = error.rate_limited_ms.filter(|&m| m > 0) {
                    let needs_header_format = if error.is_challenge_429 {
                        !error.message_zh.contains("秒") && !error.message_zh.contains("分钟")
                    } else {
                        ms >= 60_000
                            || error.message_zh == "请求过于频繁，请稍后重试"
                            || error.message_zh.trim().is_empty()
                    };
                    if needs_header_format {
                        error.message_zh = crate::discourse::types::format_rate_limit_wait_zh(
                            ms,
                            error.is_challenge_429,
                        );
                    }
                }
            }
        }
        return DiscourseStepOutput::Error { error };
    }
    out
}

/// Dispatch synchronous `ug_discourse_*` commands from JNI / N-API / C-ABI.
pub fn try_dispatch_sync_command(cmd: &str, args: &Value) -> Option<Result<Value, String>> {
    let scope = args.get("scope").and_then(Value::as_str);
    match cmd {
        "ug_discourse_step" => {
            let op = args.get("op").and_then(Value::as_str).unwrap_or_default();
            let params = args.get("params").cloned().unwrap_or_else(|| json!({}));
            let step_state = args.get("stepState").filter(|v| !v.is_null());
            let http: Option<HttpResponseInput> = args
                .get("httpResponse")
                .filter(|v| !v.is_null())
                .and_then(|v| serde_json::from_value(v.clone()).ok());
            let http_batch: Option<Vec<HttpResponseInput>> = args
                .get("httpResponses")
                .filter(|v| !v.is_null())
                .and_then(|v| serde_json::from_value(v.clone()).ok());
            let out = step_discourse_op_with_batch(
                scope,
                op,
                &params,
                step_state,
                http.as_ref(),
                http_batch.as_deref(),
            );
            Some(serde_json::to_value(out).map_err(|e| e.to_string()))
        }
        "ug_discourse_cache_clear" => {
            // Kept as an ABI-compatible no-op after removing the 0-reader ScopedDiscourseCache.
            let _ = (scope, args);
            Some(Ok(json!({ "ok": true })))
        }
        _ => None,
    }
}

/// Zero-dependency concurrent join over a small batch of borrowed futures.
/// Preserves exact request ordering and automatically drops all sibling futures on cancellation.
async fn join_all_boxed<'a, T>(
    mut futures: Vec<Pin<Box<dyn Future<Output = T> + Send + 'a>>>,
) -> Vec<T> {
    let len = futures.len();
    let mut results: Vec<Option<T>> = (0..len).map(|_| None).collect();
    std::future::poll_fn(|cx| {
        let mut all_ready = true;
        for idx in 0..len {
            if results[idx].is_some() {
                continue;
            }
            match futures[idx].as_mut().poll(cx) {
                Poll::Ready(val) => results[idx] = Some(val),
                Poll::Pending => all_ready = false,
            }
        }
        if all_ready {
            Poll::Ready(())
        } else {
            Poll::Pending
        }
    })
    .await;
    results.into_iter().map(|v| v.unwrap()).collect()
}

/// Native async execution of any unified Discourse op directly over `BridgeEngine::request_for_session`
/// (`LindoHttpTransport`). Runs the entire multi-step Sans-IO loop inside Rust with zero extra FFI hops.
pub async fn execute_async(
    engine: &BridgeEngine,
    app: &CoreHostHandle,
    op: &str,
    params: Value,
) -> Result<Value, String> {
    let scope = params
        .get("scope")
        .and_then(Value::as_str)
        .map(ToOwned::to_owned);
    let explicit_expected_session: Option<ExpectedSession> = params
        .get("expectedSession")
        .filter(|v| !v.is_null())
        .and_then(|v| serde_json::from_value(v.clone()).ok());
    let is_read_only = is_read_only_op(op, &params);
    let is_write = is_write_op(op);
    let has_write_side_effect = is_write || !is_read_only;
    let is_data_returning_read = !is_write || op == "fetch_upload_short_urls" || op == "fetch_topic_ai_summary";
    let (entry_rust_gen, entry_user, entry_switching) = engine.current_session_pin();
    if entry_switching && has_write_side_effect {
        return Err(stale_session_err_json("正在切换账号，操作未发送，请稍后再试"));
    }
    let expected_session: Option<ExpectedSession> = explicit_expected_session.or_else(|| {
        if has_write_side_effect {
            entry_user.as_ref().map(|uname| ExpectedSession {
                username: uname.clone(),
                generation: entry_rust_gen,
                host_generation: None,
            })
        } else {
            None
        }
    });

    let stale_msg_for = |write_op: bool, dispatched: bool| -> &'static str {
        if write_op {
            if dispatched {
                "账号已切换，提交结果暂未确认，请先刷新核对后再操作"
            } else {
                "账号已切换，操作未发送"
            }
        } else {
            "账号已切换，请求已取消"
        }
    };

    let force_retry = params
        .get("forceRetry")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let mut step_state: Option<Value> = None;
    let mut last_http: Option<HttpResponseInput> = None;
    let mut last_batch: Option<Vec<HttpResponseInput>> = None;
    let mut dispatched_any_http = false;

    for step_idx in 0..MAX_SANS_IO_STEPS {
        match step_discourse_op_with_batch(
            scope.as_deref(),
            op,
            &params,
            step_state.as_ref(),
            last_http.as_ref(),
            last_batch.as_deref(),
        ) {
            DiscourseStepOutput::Done { data } => {
                // Discard stale read/data-returning payloads (including side-effect reads like
                // `fetch_topic_ai_summary` and `fetch_upload_short_urls`) so Account A data never
                // populates Account B UI, while never turning committed user writes into fake errors.
                if dispatched_any_http
                    && is_data_returning_read
                    && engine.current_session_generation() != entry_rust_gen
                {
                    return Err(stale_session_err_json("账号已切换，请求已取消"));
                }
                return Ok(data);
            }
            DiscourseStepOutput::Error { error } => {
                return Err(serde_json::to_string(&error).unwrap_or(error.message_zh));
            }
            DiscourseStepOutput::Http {
                mut request,
                next_state,
            } => {
                let req_is_write = request.is_write || has_write_side_effect;
                if engine.current_session_generation() != entry_rust_gen {
                    return Err(stale_session_err_json(stale_msg_for(
                        req_is_write,
                        dispatched_any_http,
                    )));
                }
                if force_retry && step_idx == 0 {
                    request
                        .headers
                        .insert("X-LinDo-Force-Retry".to_string(), "1".to_string());
                }
                let prev_dispatched = dispatched_any_http;
                dispatched_any_http = true;
                step_state = Some(next_state);
                last_batch = None;
                last_http = Some(
                    dispatch_http_via_bridge(engine, app, request, expected_session.as_ref())
                        .await
                        .map_err(|msg| {
                            let mut err = DiscourseError::transport_error(msg, req_is_write);
                            if err.code == "stale_session" && req_is_write && prev_dispatched {
                                err.message_zh =
                                    "账号已切换，提交结果暂未确认，请先刷新核对后再操作".to_string();
                            }
                            serde_json::to_string(&err).unwrap_or(err.message_zh)
                        })?,
                );
            }
            DiscourseStepOutput::HttpBatch {
                requests,
                next_state,
            } => {
                let is_write_batch = has_write_side_effect || requests.iter().any(|r| r.is_write);
                if engine.current_session_generation() != entry_rust_gen {
                    return Err(stale_session_err_json(stale_msg_for(
                        is_write_batch,
                        dispatched_any_http,
                    )));
                }
                let prev_dispatched = dispatched_any_http;
                dispatched_any_http = true;
                let exp_ref = expected_session.as_ref();
                let mut futs: Vec<
                    Pin<Box<dyn Future<Output = Result<HttpResponseInput, String>> + Send + '_>>,
                > = Vec::with_capacity(requests.len());
                for (req_idx, mut req) in requests.into_iter().enumerate() {
                    if force_retry && step_idx == 0 && req_idx == 0 {
                        req.headers
                            .insert("X-LinDo-Force-Retry".to_string(), "1".to_string());
                    }
                    futs.push(Box::pin(dispatch_http_via_bridge(engine, app, req, exp_ref)));
                }
                let raw_results = join_all_boxed(futs).await;
                let mut collected = Vec::with_capacity(raw_results.len());
                for (idx, res) in raw_results.into_iter().enumerate() {
                    match res {
                        Ok(r) => collected.push(r),
                        Err(msg) if idx == 0 => {
                            let mut err = DiscourseError::transport_error(msg, is_write_batch);
                            if err.code == "stale_session" && is_write_batch && prev_dispatched {
                                err.message_zh =
                                    "账号已切换，提交结果暂未确认，请先刷新核对后再操作".to_string();
                            }
                            return Err(serde_json::to_string(&err).unwrap_or(err.message_zh));
                        }
                        Err(msg) => {
                            // Preserve original challenge/auth classification on secondary batch items
                            // instead of blindly downgrading to a generic 503.
                            let classified = DiscourseError::transport_error(msg.clone(), is_write_batch);
                            collected.push(HttpResponseInput {
                                status: if classified.status > 0 { classified.status } else { 503 },
                                body: msg,
                                is_challenge: classified.is_challenge,
                                is_challenge_429: classified.is_challenge_429,
                                is_unauthenticated: classified.is_unauthenticated,
                                ..Default::default()
                            });
                        }
                    }
                }
                step_state = Some(next_state);
                last_http = None;
                last_batch = Some(collected);
            }
        }
    }

    Err(serde_json::to_string(&DiscourseError::invalid_params(format!(
        "discourse op `{op}` exceeded max step limit"
    )))
    .unwrap_or_else(|_| "请求步骤超限".to_string()))
}

async fn dispatch_http_via_bridge(
    engine: &BridgeEngine,
    app: &CoreHostHandle,
    req: HttpRequestSpec,
    expected_session: Option<&ExpectedSession>,
) -> Result<HttpResponseInput, String> {
    let mut headers: HashMap<String, String> = req.headers.into_iter().collect();
    if req.is_background {
        let has_bg = headers
            .keys()
            .any(|k| k.eq_ignore_ascii_case("discourse-background"));
        if !has_bg {
            headers.insert("Discourse-Background".to_string(), "true".to_string());
        }
    }
    if let Some(json_body) = req.json_body {
        // BridgeEngine forwards JSON payloads via the special `__raw_json_body__` form key or Content-Type header.
        headers
            .entry("Content-Type".to_string())
            .or_insert_with(|| "application/json".to_string());
        let mut form = HashMap::new();
        form.insert("__lindo_json_body__".to_string(), json_body);
        let resp = engine
            .request_for_session(
                app,
                &req.url,
                &req.method,
                Some(form),
                Some(headers),
                expected_session,
            )
            .await?;
        log_non_cf_auth_or_forbidden(app, &req.method, &req.url, &resp);
        return Ok(site_resp_to_input(resp));
    }

    let form_map: Option<HashMap<String, String>> = req
        .form
        .map(|m| m.into_iter().collect());
    let headers_opt = if headers.is_empty() {
        None
    } else {
        Some(headers)
    };
    let resp = engine
        .request_for_session(
            app,
            &req.url,
            &req.method,
            form_map,
            headers_opt,
            expected_session,
        )
        .await?;
    log_non_cf_auth_or_forbidden(app, &req.method, &req.url, &resp);
    Ok(site_resp_to_input(resp))
}

/// Emits privacy-safe sanitized diagnostics for non-Cloudflare HTTP 401/403 responses across all
/// platforms (Desktop/Android/HarmonyOS/iOS) so permission/WAF/session denials are never blind.
fn log_non_cf_auth_or_forbidden(
    app: &CoreHostHandle,
    method: &str,
    raw_url: &str,
    resp: &crate::bridge::SiteHttpResponse,
) {
    if (resp.status != 401 && resp.status != 403) || resp.is_challenge {
        return;
    }
    let path = url::Url::parse(raw_url)
        .map(|u| u.path().to_string())
        .unwrap_or_else(|_| raw_url.split('?').next().unwrap_or(raw_url).to_string());
    let cf_ray = resp
        .diag
        .as_ref()
        .and_then(|d| d.cf_ray.as_deref())
        .filter(|s| !s.is_empty())
        .unwrap_or("-");
    let content_type = resp
        .diag
        .as_ref()
        .and_then(|d| d.content_type.as_deref())
        .filter(|s| !s.is_empty())
        .unwrap_or("-");
    let mut error_type = String::new();
    let mut error_head = String::new();
    let trimmed = resp.body.trim();
    if trimmed.starts_with('{') {
        if let Ok(v) = serde_json::from_str::<Value>(trimmed) {
            if let Some(et) = v.get("error_type").and_then(Value::as_str) {
                error_type = et.chars().take(48).collect();
            }
            if let Some(first_err) = v
                .get("errors")
                .and_then(Value::as_array)
                .and_then(|arr| arr.first())
                .and_then(Value::as_str)
            {
                error_head = first_err
                    .replace(['\r', '\n'], " ")
                    .chars()
                    .take(80)
                    .collect();
            }
        }
    }
    let detail = format!(
        "method={} path={} status={} unauth={} bodyBytes={} cfRay={} ct={} errorType={} err={}",
        method,
        path,
        resp.status,
        resp.is_unauthenticated,
        resp.body.len(),
        cf_ray,
        content_type,
        if error_type.is_empty() { "-" } else { error_type.as_str() },
        if error_head.is_empty() { "-" } else { error_head.as_str() }
    );
    crate::bridge::emit_diag(
        app,
        "WARN",
        "NET",
        "DiscourseAuthDeny",
        &format!("非挑战 HTTP {} ({} {})", resp.status, method, path),
        Some(&detail),
    );
}

fn site_resp_to_input(resp: crate::bridge::SiteHttpResponse) -> HttpResponseInput {
    let is_challenge_429 = resp
        .diag
        .as_ref()
        .is_some_and(|d| d.is_challenge_429)
        || (resp.status == 429 && resp.is_challenge);
    let target_dispatched = resp.diag.as_ref().and_then(|d| d.target_dispatched);
    let pre_send_abort = target_dispatched == Some(false)
        && !resp.is_challenge
        && !resp.is_unauthenticated
        && resp.status != 429
        && !(200..300).contains(&resp.status);
    let mut headers = BTreeMap::new();
    if let Some(diag) = resp.diag.as_ref() {
        if let Some(ra) = diag.retry_after.as_ref().filter(|s| !s.is_empty()) {
            headers.insert("retry-after".to_string(), ra.clone());
        }
        if let Some(rl) = diag.rate_limit_reset.as_ref().filter(|s| !s.is_empty()) {
            headers.insert("x-ratelimit-reset".to_string(), rl.clone());
        }
        if let Some(ct) = diag.content_type.as_ref().filter(|s| !s.is_empty()) {
            headers.insert("content-type".to_string(), ct.clone());
        }
    }
    HttpResponseInput {
        status: resp.status,
        body: resp.body,
        headers,
        is_challenge: resp.is_challenge,
        is_challenge_429,
        is_unauthenticated: resp.is_unauthenticated,
        local_cooldown: resp.diag.as_ref().is_some_and(|d| d.local_cooldown),
        rate_limited_ms: resp.rate_limited_ms,
        pre_send_abort,
        target_dispatched,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bridge::{HostSessionAuthSync, TEST_NATIVE_CALL_HOOK};
    use crate::host::CoreHostBackend;
    use crate::legacy::{
        with_host_managed_encrypted_storage_for_test, PersistedState, try_save_state,
        try_save_state_to_path,
    };
    use std::sync::{Arc, Mutex};

    struct MockHost {
        events: Mutex<Vec<(String, Value)>>,
    }

    impl CoreHostBackend for MockHost {
        fn emit_json(&self, event: &str, payload: Value) {
            self.events.lock().unwrap().push((event.to_string(), payload));
        }
        fn open_external_url(&self, _url: &str) -> Result<(), String> {
            Ok(())
        }
        fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
            None
        }
    }

    #[test]
    fn e2e_discourse_call_user_api_key_post_and_background_header_and_encrypted_storage() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let backend = Arc::new(MockHost {
            events: Mutex::new(Vec::new()),
        });
        let host = CoreHostHandle::from_arc(Arc::clone(&backend) as Arc<dyn CoreHostBackend>);

        let captured_scripts: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
        let (reply_res, tail_res) = with_host_managed_encrypted_storage_for_test(true, || {
            let engine = BridgeEngine::new(PersistedState::default());
            assert!(try_save_state(&PersistedState::default()).is_ok());
            // C9: `try_save_state_to_path` MUST also refuse plaintext writes and purge stale files.
            let probe_dir = std::env::temp_dir().join(format!(
                "lindo_c9_probe_{}",
                std::process::id()
            ));
            let _ = std::fs::create_dir_all(&probe_dir);
            let probe_path = probe_dir.join("tauri_state.json");
            std::fs::write(&probe_path, r#"{"rawCookies":"_t=leak"}"#).unwrap();
            assert!(try_save_state_to_path(&PersistedState::default(), &probe_path).is_ok());
            assert!(
                !probe_path.exists(),
                "C9: host-managed encrypted storage must never leave plaintext tauri_state.json"
            );
            // Minor 1: `save_pending_rsa` / `load_pending_rsa` must also skip plaintext disk I/O
            crate::legacy::save_pending_rsa(&crate::legacy::PendingRsaDiskRecord {
                private_base64: "secret_rsa_key".into(),
                nonce: "nonce_test".into(),
                created_at_ms: 1_750_000_000_000,
            });
            assert!(
                !crate::legacy::pending_rsa_path().exists(),
                "Minor 1: host-managed encrypted storage must never write plaintext pending_rsa.json"
            );
            assert!(crate::legacy::load_pending_rsa().is_none());
            let _ = std::fs::remove_dir_all(&probe_dir);

            engine.sync_host_session_auth(HostSessionAuthSync {
                scope: Some("e2e_user_api_key_test".into()),
                username: None,
                user_id: None,
                is_logged_in: true,
                session_generation: Some(1),
                raw_cookies: Some("cf_clearance=fresh_cf".into()),
                user_api_key: Some("mobile_oauth_key_123".into()),
                user_api_client_id: Some("mobile_client_1".into()),
                cf_clearance_updated_at_ms: None,
                ..Default::default()
            });

            let scripts_ref = Arc::clone(&captured_scripts);
            let hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
                Arc::new(move |method, params| match method {
                    "init" | "navigate" => Ok(json!(true)),
                    "status" => Ok(json!({
                        "url": "https://linux.do/about",
                        "title": "LINUX DO",
                        "loading": false,
                        "forum": true,
                        "originCommitted": true,
                        "mainFrameStatus": 200,
                        "userAgent": "LindoTest/1.0"
                    })),
                    "cookies" => Ok(json!({
                        "cookies": [{ "name": "cf_clearance", "value": "fresh_cf", "domain": ".linux.do", "hostOnly": false }]
                    })),
                    "evaluate" => {
                        let script = params
                            .get("script")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .to_string();
                        if script.contains("__lindoLeavingNonce") {
                            return Ok(json!({ "state": "ready", "csrf": true, "guest": false }));
                        }
                        let is_read_hist = script.contains("\"https://linux.do/read.json");
                        scripts_ref.lock().unwrap().push(script);
                        if is_read_hist {
                            Ok(json!({
                                "status": 200,
                                "body": r#"{"topic_list":{"topics":[]},"users":[]}"#,
                                "responseSource": "target",
                                "targetDispatched": true
                            }))
                        } else {
                            Ok(json!({
                                "status": 200,
                                "body": r#"{"id":999,"topic_id":42,"post_number":1,"username":"alice","cooked":"<p>ok</p>"}"#,
                                "responseSource": "target",
                                "targetDispatched": true
                            }))
                        }
                    }
                    _ => Ok(json!(true)),
                });

            rt.block_on(TEST_NATIVE_CALL_HOOK.scope(hook, async {
                let r1 = engine
                    .discourse_call(
                        &host,
                        "send_private_message",
                        json!({
                            "scope": "e2e_user_api_key_test",
                            "targetUsernames": "bob",
                            "title": "PM title",
                            "raw": "Hello from mobile User-Api-Key"
                        }),
                    )
                    .await;
                let r2 = engine
                    .discourse_call(
                        &host,
                        "fetch_read_history_topics",
                        json!({
                            "scope": "e2e_user_api_key_test",
                            "page": 0,
                            "background": true
                        }),
                    )
                    .await;
                (r1, r2)
            }))
        });

        let data = reply_res.expect("User-Api-Key send_private_message without browser _t must succeed");
        assert_eq!(data["topicId"], json!(42));
        assert!(tail_res.is_ok(), "background read history must succeed via BridgeEngine::discourse_call");
        let scripts = captured_scripts.lock().unwrap();
        let parsed_cfgs: Vec<Value> = scripts
            .iter()
            .filter_map(|script| {
                let raw_cfg = script.lines().find_map(|line| {
                    let trimmed = line.trim();
                    trimmed.strip_prefix("const c = ")?.strip_suffix(';')
                })?;
                serde_json::from_str::<Value>(raw_cfg).ok()
            })
            .collect();
        let post_cfg = parsed_cfgs
            .iter()
            .find(|c| {
                c.get("url")
                    .and_then(Value::as_str)
                    .is_some_and(|u| u.ends_with("/posts.json"))
            })
            .expect("POST /posts.json request config must be dispatched");
        assert_eq!(
            post_cfg["headers"]["User-Api-Key"],
            json!("mobile_oauth_key_123"),
            "POST /posts.json must carry User-Api-Key header"
        );
        let bg_cfg = parsed_cfgs
            .iter()
            .find(|c| {
                c.get("url")
                    .and_then(Value::as_str)
                    .is_some_and(|u| u.contains("/read.json"))
            })
            .expect("GET read.json background request config must be dispatched");
        assert_eq!(
            bg_cfg["headers"]["Discourse-Background"],
            json!("true"),
            "dispatch_http_via_bridge must forward Discourse-Background: true for background ops"
        );
    }

    #[test]
    fn multi_step_write_aborts_with_stale_session_on_mid_flight_account_switch() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let backend = Arc::new(MockHost {
            events: Mutex::new(Vec::new()),
        });
        let host = CoreHostHandle::from_arc(Arc::clone(&backend) as Arc<dyn CoreHostBackend>);
        let engine = Arc::new(BridgeEngine::new(PersistedState::default()));
        engine.sync_host_session_auth(HostSessionAuthSync {
            scope: Some("harmony".into()),
            username: Some("alice".into()),
            is_logged_in: true,
            session_generation: Some(10),
            raw_cookies: Some("_t=tok_alice; cf_clearance=cf_ok".into()),
            user_api_key: Some("key_alice".into()),
            ..Default::default()
        });
        let eng_for_hook = Arc::clone(&engine);
        let step_hits = Arc::new(Mutex::new(0usize));
        let step_hits_hook = Arc::clone(&step_hits);
        let hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "init" | "navigate" => Ok(json!(true)),
                "status" => Ok(json!({
                    "url": "https://linux.do/about",
                    "title": "LINUX DO",
                    "loading": false,
                    "forum": true,
                    "originCommitted": true,
                    "mainFrameStatus": 200,
                    "userAgent": "LindoTest/1.0"
                })),
                "cookies" => Ok(json!({
                    "cookies": [{ "name": "cf_clearance", "value": "cf_ok", "domain": ".linux.do", "hostOnly": false }]
                })),
                "evaluate" => {
                    let script = params.get("script").and_then(Value::as_str).unwrap_or("");
                    if script.contains("__lindoLeavingNonce") {
                        return Ok(json!({ "state": "ready", "csrf": true, "guest": false }));
                    }
                    let mut n = step_hits_hook.lock().unwrap();
                    *n += 1;
                    if *n == 1 {
                        eng_for_hook.sync_host_session_auth(HostSessionAuthSync {
                            scope: Some("harmony".into()),
                            username: Some("bob".into()),
                            is_logged_in: true,
                            session_generation: Some(11),
                            raw_cookies: Some("_t=tok_bob; cf_clearance=cf_ok".into()),
                            user_api_key: Some("key_bob".into()),
                            ..Default::default()
                        });
                    }
                    Ok(json!({
                        "status": 200,
                        "body": r#"{"success":"OK"}"#,
                        "responseSource": "target",
                        "targetDispatched": true
                    }))
                }
                _ => Ok(json!(true)),
            });

        let err_str = rt
            .block_on(TEST_NATIVE_CALL_HOOK.scope(hook, async {
                engine
                    .discourse_call(
                        &host,
                        "delete_cloud_draft",
                        json!({
                            "scope": "harmony",
                            "draftKey": "topic_99",
                            "sequence": 1,
                            "verify": true,
                            "expectedSession": { "username": "alice", "generation": 0, "hostGeneration": 10 }
                        }),
                    )
                    .await
            }))
            .expect_err("multi-step write must abort with stale_session when account switches mid-flight");
        let err_json: Value = serde_json::from_str(&err_str).expect("structured DiscourseError JSON");
        assert_eq!(err_json["code"], "stale_session", "unexpected err_json={err_json}");
        assert!(
            err_json["messageZh"].as_str().unwrap_or("").contains("暂未确认"),
            "dispatched write stale error must use unconfirmed wording: {err_json}"
        );
        assert_eq!(*step_hits.lock().unwrap(), 1, "step 2 verify GET must NOT run under bob's session");
    }

    #[test]
    fn mid_flight_account_switch_uses_unconfirmed_wording_for_writes_and_drops_stale_reads() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let backend = Arc::new(MockHost {
            events: Mutex::new(Vec::new()),
        });
        let host = CoreHostHandle::from_arc(Arc::clone(&backend) as Arc<dyn CoreHostBackend>);

        // 1. Single-step write whose account switched during in-flight HTTP fetch:
        //    bridge discards cross-account response AND DiscourseError MUST report unconfirmed
        //    wording (`暂未确认`, retryable=false) rather than "请求已取消"/"未发送" so the user
        //    never double-posts.
        let write_engine = Arc::new(BridgeEngine::new(PersistedState::default()));
        write_engine.sync_host_session_auth(HostSessionAuthSync {
            scope: Some("harmony".into()),
            username: Some("alice".into()),
            is_logged_in: true,
            session_generation: Some(10),
            raw_cookies: Some("_t=tok_alice; cf_clearance=cf_ok".into()),
            user_api_key: Some("key_alice".into()),
            ..Default::default()
        });
        let eng_w = Arc::clone(&write_engine);
        let write_hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "init" | "navigate" => Ok(json!(true)),
                "status" => Ok(json!({
                    "url": "https://linux.do/about",
                    "title": "LINUX DO",
                    "loading": false,
                    "forum": true,
                    "originCommitted": true,
                    "mainFrameStatus": 200,
                    "userAgent": "LindoTest/1.0"
                })),
                "cookies" => Ok(json!({
                    "cookies": [{ "name": "cf_clearance", "value": "cf_ok", "domain": ".linux.do", "hostOnly": false }]
                })),
                "evaluate" => {
                    let script = params.get("script").and_then(Value::as_str).unwrap_or("");
                    if script.contains("__lindoLeavingNonce") {
                        return Ok(json!({ "state": "ready", "csrf": true, "guest": false }));
                    }
                    if script.contains("/drafts/topic_77") {
                        eng_w.sync_host_session_auth(HostSessionAuthSync {
                            scope: Some("harmony".into()),
                            username: Some("bob".into()),
                            is_logged_in: true,
                            session_generation: Some(11),
                            raw_cookies: Some("_t=tok_bob; cf_clearance=cf_ok".into()),
                            user_api_key: Some("key_bob".into()),
                            ..Default::default()
                        });
                    }
                    Ok(json!({
                        "status": 200,
                        "body": r#"{"success":"OK"}"#,
                        "responseSource": "target",
                        "targetDispatched": true
                    }))
                }
                _ => Ok(json!(true)),
            });
        let write_err = rt
            .block_on(TEST_NATIVE_CALL_HOOK.scope(write_hook, async {
                write_engine
                    .discourse_call(
                        &host,
                        "delete_cloud_draft",
                        json!({
                            "scope": "harmony",
                            "draftKey": "topic_77",
                            "sequence": 1,
                            "verify": false,
                            "expectedSession": { "username": "alice", "generation": 0, "hostGeneration": 10 }
                        }),
                    )
                    .await
            }))
            .expect_err("mid-fetch switched write must return stale_session unconfirmed error");
        let write_err_json: Value = serde_json::from_str(&write_err).unwrap();
        assert_eq!(write_err_json["code"], "stale_session");
        assert_eq!(write_err_json["retryable"], false);
        assert!(
            write_err_json["messageZh"].as_str().unwrap_or("").contains("暂未确认"),
            "write stale error must use unconfirmed wording: {write_err_json}"
        );

        // 2. Pure read whose session switched before Done MUST still abort with stale_session so
        //    Account A's data never backfills Account B's UI.
        let read_engine = Arc::new(BridgeEngine::new(PersistedState::default()));
        read_engine.sync_host_session_auth(HostSessionAuthSync {
            scope: Some("desktop".into()),
            username: Some("alice".into()),
            is_logged_in: true,
            session_generation: Some(20),
            raw_cookies: Some("_t=tok_alice; cf_clearance=cf_ok".into()),
            ..Default::default()
        });
        let eng_r = Arc::clone(&read_engine);
        let read_hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "init" | "navigate" => Ok(json!(true)),
                "status" => Ok(json!({
                    "url": "https://linux.do/about",
                    "title": "LINUX DO",
                    "loading": false,
                    "forum": true,
                    "originCommitted": true,
                    "mainFrameStatus": 200,
                    "userAgent": "LindoTest/1.0"
                })),
                "cookies" => Ok(json!({
                    "cookies": [{ "name": "cf_clearance", "value": "cf_ok", "domain": ".linux.do", "hostOnly": false }]
                })),
                "evaluate" => {
                    let script = params.get("script").and_then(Value::as_str).unwrap_or("");
                    if script.contains("__lindoLeavingNonce") {
                        return Ok(json!({ "state": "ready", "csrf": true, "guest": false }));
                    }
                    if script.contains("/notifications.json") {
                        eng_r.sync_host_session_auth(HostSessionAuthSync {
                            scope: Some("desktop".into()),
                            username: Some("bob".into()),
                            is_logged_in: true,
                            session_generation: Some(21),
                            raw_cookies: Some("_t=tok_bob; cf_clearance=cf_ok".into()),
                            ..Default::default()
                        });
                    }
                    Ok(json!({
                        "status": 200,
                        "body": r#"{"notifications":[]}"#,
                        "responseSource": "target",
                        "targetDispatched": true
                    }))
                }
                _ => Ok(json!(true)),
            });
        let read_err = rt
            .block_on(TEST_NATIVE_CALL_HOOK.scope(read_hook, async {
                read_engine
                    .discourse_call(&host, "fetch_notifications_page", json!({ "scope": "desktop" }))
                    .await
            }))
            .expect_err("stale read payload must be dropped on account switch");
        let err_json: Value = serde_json::from_str(&read_err).unwrap();
        assert_eq!(err_json["code"], "stale_session");
    }
}
