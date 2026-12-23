//! Unified cross-platform Discourse / linux.do business API layer (`crates/lindo-core/src/discourse`).
//!
//! Architecture:
//! - Pure stateless Sans-IO step engine (`ug_discourse_step`) with ZERO per-request FFI handles.
//! - Native async driver (`execute_async`) running directly on `BridgeEngine::request_for_session`
//!   for Desktop, iOS 15.0+, Android (`AndroidLindoWebViewHost`), and HarmonyOS (`HarmonyLindoWebViewHost`).
//! - Canonical cross-platform DTOs (`types.rs`) and Chinese error codec (`error_codec.rs`).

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
            | "update_topic_metadata"
            | "delete_post"
            | "delete_post_boost"
            | "delete_bookmark"
            | "remove_topic_bookmarks"
            | "accept_solution"
            | "unaccept_solution"
            | "flag_post"
            | "set_topic_notification_level"
            | "send_private_message"
            | "archive_private_message"
            | "save_cloud_draft"
            | "delete_cloud_draft"
            | "toggle_follow_user"
            | "request_user_archive"
            | "send_topic_timings"
    )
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
        "record_template_use" => site_meta::step_site_meta(op, params, http),
        // Domain 2: Topic Feeds & Discovery
        "build_custom_range_query" | "fetch_read_history_topics" => {
            feed::step_feed(scope, op, params, http)
        }
        // Domain 3: Topic Detail & AI Summary
        "resolve_topic_reply_cost"
        | "extract_new_tail_ids"
        | "localize_small_action_code"
        | "fetch_post_location_by_id"
        | "fetch_topic_ai_summary" => topic_read::step_topic_read(op, params, step_state, http),
        // Domain 4: Post Editing / Deletion
        "fetch_post_raw" | "update_topic_metadata" | "delete_post" => {
            post_write::step_post_write(op, params, step_state, http)
        }
        // Domain 5: Post Interactions, Bookmarks, Solutions & Flags
        "delete_post_boost"
        | "delete_bookmark"
        | "remove_topic_bookmarks"
        | "accept_solution"
        | "unaccept_solution"
        | "flag_post"
        | "set_topic_notification_level" => {
            interactions::step_interactions(scope, op, params, http)
        }
        // Domain 6: Notifications
        "translate_notification_message"
        | "format_notification_group_summary"
        | "normalize_notifications_load_more" => notifications::step_notifications(op, params),
        // Domain 7: Private Messages
        "normalize_pm_recipients" | "send_private_message" | "archive_private_message" => {
            private_messages::step_private_messages(op, params, http)
        }
        // Domain 8: Search & Mentions
        "extract_inline_user_term" => search_tags::step_search_tags(op, params),
        // Domain 9: Cloud Drafts
        "fetch_cloud_drafts"
        | "fetch_cloud_draft_by_key"
        | "save_cloud_draft"
        | "delete_cloud_draft" => drafts::step_drafts(op, params, step_state, http),
        // Domain 10: Users, Social & Account Archive
        "fetch_pending_posts"
        | "toggle_follow_user"
        | "fetch_user_follow_list"
        | "request_user_archive" => {
            users_social::step_users_social(scope, op, params, step_state, http, http_batch)
        }
        // Domain 11: Connect HTML, Short-URLs & Topic Timings
        "parse_connect_html"
        | "build_connect_profile_report"
        | "build_connect_session_baseline"
        | "normalize_short_upload_key"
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
    let expected_session: Option<ExpectedSession> = params
        .get("expectedSession")
        .filter(|v| !v.is_null())
        .and_then(|v| serde_json::from_value(v.clone()).ok());

    let force_retry = params
        .get("forceRetry")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let mut step_state: Option<Value> = None;
    let mut last_http: Option<HttpResponseInput> = None;
    let mut last_batch: Option<Vec<HttpResponseInput>> = None;

    for step_idx in 0..MAX_SANS_IO_STEPS {
        match step_discourse_op_with_batch(
            scope.as_deref(),
            op,
            &params,
            step_state.as_ref(),
            last_http.as_ref(),
            last_batch.as_deref(),
        ) {
            DiscourseStepOutput::Done { data } => return Ok(data),
            DiscourseStepOutput::Error { error } => {
                return Err(serde_json::to_string(&error).unwrap_or(error.message_zh));
            }
            DiscourseStepOutput::Http {
                mut request,
                next_state,
            } => {
                if force_retry && step_idx == 0 {
                    request
                        .headers
                        .insert("X-LinDo-Force-Retry".to_string(), "1".to_string());
                }
                let is_write = request.is_write || is_write_op(op);
                step_state = Some(next_state);
                last_batch = None;
                last_http = Some(
                    dispatch_http_via_bridge(engine, app, request, expected_session.as_ref())
                        .await
                        .map_err(|msg| {
                            let err = DiscourseError::transport_error(msg, is_write);
                            serde_json::to_string(&err).unwrap_or(err.message_zh)
                        })?,
                );
            }
            DiscourseStepOutput::HttpBatch {
                requests,
                next_state,
            } => {
                let is_write_batch = is_write_op(op) || requests.iter().any(|r| r.is_write);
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
                            let err = DiscourseError::transport_error(msg, is_write_batch);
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
    Ok(site_resp_to_input(resp))
}

fn site_resp_to_input(resp: crate::bridge::SiteHttpResponse) -> HttpResponseInput {
    let is_challenge_429 = resp
        .diag
        .as_ref()
        .is_some_and(|d| d.is_challenge_429)
        || (resp.status == 429 && resp.is_challenge);
    HttpResponseInput {
        status: resp.status,
        body: resp.body,
        headers: BTreeMap::new(),
        is_challenge: resp.is_challenge,
        is_challenge_429,
        is_unauthenticated: resp.is_unauthenticated,
        local_cooldown: resp.diag.as_ref().is_some_and(|d| d.local_cooldown),
        rate_limited_ms: resp.rate_limited_ms,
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
}
