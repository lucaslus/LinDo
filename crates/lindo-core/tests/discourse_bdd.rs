use lindo_core::bridge::{BridgeEngine, HostSessionAuthSync};
use lindo_core::discourse::connect_uploads::{
    build_connect_session_baseline, normalize_short_upload_key, parse_connect_html, promotion_level,
};
use lindo_core::discourse::error_codec::{
    classify_boost_submit_failure, extract_discourse_error, translate_error_zh,
};
use lindo_core::discourse::step_discourse_op_with_batch;
use lindo_core::discourse::types::{
    ConnectProfileBaselineSummary, DiscourseError, DiscourseStepOutput, HttpRequestSpec,
    HttpResponseInput,
};
use lindo_core::ech_desktop::{
    clear_host_managed_ech_snapshot, current_snapshot, refresh_status_snapshot,
    sync_host_managed_ech_snapshot, EchDesktopSnapshot,
};
use lindo_core::legacy::PersistedState;
use serde_json::{json, Value};

fn run_sans_io_script<F>(
    scope: &str,
    op: &str,
    params: Value,
    mut responder: F,
) -> Result<Value, DiscourseError>
where
    F: FnMut(&HttpRequestSpec) -> HttpResponseInput,
{
    let mut step_state: Option<Value> = None;
    let mut last_http: Option<HttpResponseInput> = None;
    let mut last_batch: Option<Vec<HttpResponseInput>> = None;
    for _ in 0..16 {
        match step_discourse_op_with_batch(
            Some(scope),
            op,
            &params,
            step_state.as_ref(),
            last_http.as_ref(),
            last_batch.as_deref(),
        ) {
            DiscourseStepOutput::Done { data } => return Ok(data),
            DiscourseStepOutput::Error { error } => return Err(error),
            DiscourseStepOutput::Http {
                request,
                next_state,
            } => {
                last_http = Some(responder(&request));
                last_batch = None;
                step_state = Some(next_state);
            }
            DiscourseStepOutput::HttpBatch {
                requests,
                next_state,
            } => {
                last_batch = Some(requests.iter().map(&mut responder).collect());
                last_http = None;
                step_state = Some(next_state);
            }
        }
    }
    panic!("op {op} exceeded sans-io step limit");
}

#[test]
fn bdd_connect_html_parser_utf8_script_rawtext_and_session_baseline() {
    let modern_html = r#"
        <!doctype html>
        <html>
          <head><script>const x = "<div class='badge'>0</div>";</script></head>
          <body>
            <h1>你好，alice (TL2)</h1>
            <p>过去 100 天内的信任级别 3 要求</p>
            <table>
              <tr><td>访问天数</td><td>55</td><td>50</td></tr>
              <tr><td>回复的话题</td><td>12</td><td>10</td></tr>
              <tr><td>浏览的话题</td><td>520</td><td>500</td></tr>
              <tr><td>已读帖子</td><td>21000</td><td>20000</td></tr>
            </table>
            <p>当前未满足升级条件，请继续保持活跃参与社区讨论以提升信任等级，这是一段超过一百八十字节的中文尾部说明用于验证多字节字符截断边界安全性。</p>
          </body>
        </html>
    "#;
    let report = parse_connect_html(modern_html, None).expect("modern TL3 table must parse");
    assert!(report.is_live_connect_data);
    assert!(report.metrics.len() >= 4);

    // Empty-state promotion card parses TL0/TL1 while ignoring bare "当前 0 次" & script rawtext.
    let empty_state_tl1 =
        r#"<div class="empty-state"><script>var s = "当前 0 级";</script>当前 0 次违规，当前 1 级用户</div>"#;
    assert_eq!(promotion_level(empty_state_tl1), Some(1));
    let script_bait = r#"<div class="empty-state"><script>var s = "当前 1 级";</script><p>当前 0 项任务</p></div>"#;
    assert_eq!(promotion_level(script_bait), None);

    // Session baseline preserves caller-supplied counts verbatim.
    let baseline = build_connect_session_baseline(7, 42);
    assert_eq!(baseline.topics_entered, 7);
    assert_eq!(baseline.posts_read, 42);
    assert!(!baseline.is_live_connect_data);

    let via_op = run_sans_io_script(
        "bdd_connect",
        "build_connect_session_baseline",
        json!({ "sessionTopicsEntered": 9, "sessionPostsRead": 88 }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(via_op["topicsEntered"], 9);
    assert_eq!(via_op["postsRead"], 88);

    let profile = run_sans_io_script(
        "bdd_connect",
        "build_connect_profile_report",
        json!({
            "username": "alice",
            "trustLevel": 2,
            "summary": ConnectProfileBaselineSummary {
                days_visited: 40,
                topics_entered: 200,
                posts_read_count: 5000,
                likes_given: 30,
                likes_received: 25,
                post_count: 15,
                topic_count: 3,
                time_read_seconds: 36000,
            }
        }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(profile["isLiveConnectData"], false);
    assert_eq!(profile["daysVisited"], 40);
    assert_eq!(profile["topicsEntered"], 200);
    assert_eq!(profile["postsRead"], 5000);

    assert_eq!(
        normalize_short_upload_key("https://linux.do/uploads/short-url/abc123XYZ.png?dl=1"),
        Some("upload://abc123XYZ.png".to_string())
    );
    assert_eq!(normalize_short_upload_key("https://evil.example/uploads/short-url/x.png"), None);

    // send_topic_timings matches official Linux.do Web headers:
    // - `Accept: */*`, `Referer: https://linux.do/t/topic/{id}`, `Discourse-Background: true`, `X-SILENCE-LOGGER: true`
    // - `Discourse-Present: true` ONLY when `isPresent: true`; omitted when `isPresent: false` or omitted
    // - propagates diagnostic cf-ray / cf-mitigated / content-type on failures, and marks non-challenge CSRF 403/422 transient
    let mut captured_present_req: Option<HttpRequestSpec> = None;
    let timing_res = run_sans_io_script(
        "bdd_connect",
        "send_topic_timings",
        json!({ "topicId": 1234, "topicTimeMs": 5000, "timings": { "1": 3000, "2": 2000 }, "isPresent": true }),
        |req| {
            captured_present_req = Some(req.clone());
            HttpResponseInput { status: 200, body: "{}".into(), ..Default::default() }
        },
    )
    .unwrap();
    assert_eq!(timing_res["ok"], true);
    let present_req = captured_present_req.unwrap();
    assert!(present_req.is_background);
    assert_eq!(present_req.headers.get("Accept").map(String::as_str), Some("*/*"));
    assert_eq!(present_req.headers.get("X-SILENCE-LOGGER").map(String::as_str), Some("true"));
    assert_eq!(present_req.headers.get("Discourse-Present").map(String::as_str), Some("true"));
    assert_eq!(
        present_req.headers.get("X-LinDo-Referer").map(String::as_str),
        Some("https://linux.do/t/topic/1234")
    );

    let mut captured_idle_req: Option<HttpRequestSpec> = None;
    let idle_res = run_sans_io_script(
        "bdd_connect",
        "send_topic_timings",
        json!({ "topicId": 1234, "topicTimeMs": 5000, "timings": { "1": 3000 } }),
        |req| {
            captured_idle_req = Some(req.clone());
            let mut headers = std::collections::BTreeMap::new();
            headers.insert("cf-ray".to_string(), "9a1b2c3d-LAX".to_string());
            headers.insert("cf-mitigated".to_string(), "challenge".to_string());
            headers.insert("content-type".to_string(), "text/html; charset=UTF-8".to_string());
            HttpResponseInput {
                status: 403,
                body: "<!DOCTYPE html><title>Just a moment...</title>".into(),
                headers,
                is_challenge: true,
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert!(
        !captured_idle_req.unwrap().headers.contains_key("Discourse-Present"),
        "send_topic_timings must omit Discourse-Present when isPresent is omitted or false"
    );
    assert_eq!(idle_res["ok"], false);
    assert_eq!(idle_res["isChallenge"], true);
    assert_eq!(idle_res["cfRay"], "9a1b2c3d-LAX");
    assert_eq!(idle_res["cfMitigated"], "challenge");
    assert_eq!(idle_res["contentType"], "text/html; charset=UTF-8");

    for (csrf_status, csrf_body) in [
        (403, r#"{"errors":["BAD CSRF"]}"#),
        (422, r#"{"errors":["Invalid authenticity token"]}"#),
    ] {
        let csrf_res = run_sans_io_script(
            "bdd_connect",
            "send_topic_timings",
            json!({ "topicId": 1234, "topicTimeMs": 5000, "timings": { "1": 3000 } }),
            |_| HttpResponseInput {
                status: csrf_status,
                body: csrf_body.into(),
                is_challenge: false,
                ..Default::default()
            },
        )
        .unwrap();
        assert_eq!(csrf_res["ok"], false);
        assert_eq!(csrf_res["isChallenge"], false);
        assert_eq!(csrf_res["isUnauthenticated"], false);
        assert_eq!(
            csrf_res["transientError"], true,
            "non-challenge CSRF {csrf_status} must be marked transientError=true so platforms requeue timings instead of dropping Connect reading time"
        );
    }
}

#[test]
fn bdd_notifications_helpers_pm_recipients_search_helpers_and_custom_range_query() {
    let translated = run_sans_io_script(
        "bdd_pure",
        "translate_notification_message",
        json!({ "raw": "discourse_solved.accepted_notification" }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(translated["text"], "采纳了你的回答为解决方案");

    let summary = run_sans_io_script(
        "bdd_pure",
        "format_notification_group_summary",
        json!({ "notificationType": 16, "groupName": "dev", "count": 4 }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(summary["text"], "群组「dev」有 4 条消息");

    let lm = run_sans_io_script(
        "bdd_pure",
        "normalize_notifications_load_more",
        json!({ "url": "/notifications?offset=60&limit=60#frag" }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(lm["url"], "https://linux.do/notifications.json?offset=60&limit=60");

    let pm = run_sans_io_script(
        "bdd_pure",
        "normalize_pm_recipients",
        json!({ "recipients": "@alice，＠bob; alice charlie" }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(pm["recipients"], "alice,bob,charlie");

    let inline = run_sans_io_script(
        "bdd_pure",
        "extract_inline_user_term",
        json!({ "query": "@jedilus" }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(inline["term"], "jedilus");

    let q = run_sans_io_script(
        "bdd_pure",
        "build_custom_range_query",
        json!({
            "afterDate": "2026-06-15",
            "beforeDate": "2026-06-01",
            "orderBy": "views",
            "categorySlug": "/develop/",
            "tag": "#rust"
        }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(
        q["query"],
        "in:first after:2026-06-01 before:2026-06-15 order:views category:develop tags:rust"
    );

    // Subcategory `parent:slug` is allowed in categorySlug (matching Discourse `#parent:slug` / Desktop parity)
    let subcat = run_sans_io_script(
        "bdd_pure",
        "build_custom_range_query",
        json!({
            "afterDate": "2026-06-01",
            "beforeDate": "2026-06-15",
            "orderBy": "likes",
            "categorySlug": "develop:rust",
            "tag": "async"
        }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(
        subcat["query"],
        "in:first after:2026-06-01 before:2026-06-15 order:likes category:develop:rust tags:async"
    );

    // Search filter injection & malformed colon syntax are rejected
    for bad_params in [
        json!({ "afterDate": "2026-06-01", "beforeDate": "2026-06-15", "categorySlug": "dev status:open" }),
        json!({ "afterDate": "2026-06-01", "beforeDate": "2026-06-15", "categorySlug": ":develop" }),
        json!({ "afterDate": "2026-06-01", "beforeDate": "2026-06-15", "categorySlug": "develop:" }),
        json!({ "afterDate": "2026-06-01", "beforeDate": "2026-06-15", "categorySlug": "a:b:c" }),
        json!({ "afterDate": "2026-06-01", "beforeDate": "2026-06-15", "tag": "rust:evil" }),
    ] {
        assert!(run_sans_io_script("bdd_pure", "build_custom_range_query", bad_params, |_| unreachable!()).is_err());
    }

    let cost = run_sans_io_script(
        "bdd_pure",
        "resolve_topic_reply_cost",
        json!({ "tags": ["抽奖"], "opPostCookedHtml": "<p>本帖回复扣除 15 社区点数</p>" }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(cost["replyCost"], 15);

    let tail = run_sans_io_script(
        "bdd_pure",
        "extract_new_tail_ids",
        json!({ "loadedPostIds": [10, 11], "candidatePostIds": [10, 11, 12, 12, 13], "batchLimit": 20 }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(tail["newIds"], json!([12, 13]));

    let small = run_sans_io_script(
        "bdd_pure",
        "localize_small_action_code",
        json!({ "actionCode": "closed.enabled" }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(small["label"], "已关闭此话题");

    let (is_limit, msg) = classify_boost_submit_failure(Some("You have already boosted this post"));
    assert!(is_limit);
    assert!(!msg.is_empty());
    assert_eq!(
        extract_discourse_error(r#"{"errors":["Topic is closed"]}"#).as_deref(),
        Some("Topic is closed")
    );
    assert!(!translate_error_zh("not_logged_in").is_empty());
}

#[test]
fn bdd_wired_write_ops_never_retry_5xx_reject_2xx_business_errors_and_preserve_tags() {
    let scope = "bdd_writes";

    // Step state without HTTP response must be rejected cleanly
    let bad_replay = step_discourse_op_with_batch(
        Some(scope),
        "delete_post",
        &json!({ "postId": 77 }),
        Some(&json!({ "stage": "done" })),
        None,
        None,
    );
    assert!(matches!(bad_replay, DiscourseStepOutput::Error { .. }));

    // Every wired write op must mark HTTP 502 as retryable=false AND reject 2xx {"failed":"FAILED"}
    let write_cases: &[(&str, Value)] = &[
        ("record_template_use", json!({ "id": 5 })),
        ("delete_post", json!({ "postId": 77 })),
        ("delete_post_boost", json!({ "boostId": 9 })),
        ("delete_bookmark", json!({ "bookmarkId": 11 })),
        ("remove_topic_bookmarks", json!({ "topicId": 12 })),
        ("accept_solution", json!({ "postId": 77 })),
        ("unaccept_solution", json!({ "postId": 77 })),
        ("flag_post", json!({ "postId": 77, "flagTypeId": 4 })),
        ("set_topic_notification_level", json!({ "topicId": 12, "level": 3 })),
        ("send_private_message", json!({ "targetUsernames": "bob", "title": "Hi", "raw": "Body" })),
        ("archive_private_message", json!({ "topicId": 55, "archived": true })),
        ("toggle_follow_user", json!({ "username": "bob", "follow": true })),
        ("request_user_archive", json!({})),
    ];
    for (op, params) in write_cases {
        let err_502 = run_sans_io_script(scope, op, params.clone(), |_| HttpResponseInput {
            status: 502,
            body: "Bad Gateway".into(),
            ..Default::default()
        })
        .expect_err(&format!("{op} 502 must fail"));
        assert!(!err_502.retryable, "{op} 502 must NEVER be retryable");

        let err_2xx = run_sans_io_script(scope, op, params.clone(), |_| HttpResponseInput {
            status: 200,
            body: r#"{"failed":"FAILED","errors":["action blocked"]}"#.into(),
            ..Default::default()
        })
        .expect_err(&format!("{op} 2xx failed payload must fail"));
        assert!(!err_2xx.retryable, "{op} 2xx business error must not be retryable");
    }

    // update_topic_metadata: sends JSON body; omitted tags must NOT wipe tags; explicit empty tags: [] sends `"tags": []`
    let mut captured_omit_req = None;
    run_sans_io_script(
        scope,
        "update_topic_metadata",
        json!({ "topicId": 12, "title": "Renamed Title" }),
        |req| {
            captured_omit_req = Some(req.clone());
            HttpResponseInput { status: 200, body: "{}".into(), ..Default::default() }
        },
    )
    .unwrap();
    let omit_req = captured_omit_req.unwrap();
    assert!(omit_req.form.is_none(), "update_topic_metadata must use JSON body, not form params");
    let omit_json: Value = serde_json::from_str(omit_req.json_body.as_deref().unwrap()).unwrap();
    assert_eq!(omit_json["title"], "Renamed Title");
    assert!(omit_json.get("tags").is_none(), "omitted tags must not appear in JSON payload");

    let mut captured_clear_req = None;
    run_sans_io_script(
        scope,
        "update_topic_metadata",
        json!({ "topicId": 12, "title": "Renamed Title", "tags": [] }),
        |req| {
            captured_clear_req = Some(req.clone());
            HttpResponseInput { status: 200, body: "{}".into(), ..Default::default() }
        },
    )
    .unwrap();
    let clear_req = captured_clear_req.unwrap();
    let clear_json: Value = serde_json::from_str(clear_req.json_body.as_deref().unwrap()).unwrap();
    assert_eq!(clear_json["tags"], json!([]), "explicit empty tags must serialize as JSON array []");
}

#[test]
fn bdd_topic_create_and_update_serialize_discourse_json_tags_never_hash_or_scalar() {
    let scope = "bdd_topic_tags_json";

    // Given a new topic with category + tags (including leading #, duplicate case, known ID + unknown ID)
    // When create_topic dispatches POST /posts.json
    // Then it sends Content-Type: application/json with `tags` as a real JSON array of `{id?, name}` objects
    let mut create_req = None;
    let created = run_sans_io_script(
        scope,
        "create_topic",
        json!({
            "title": "  纪念帖子标题  ",
            "raw": "正文内容足够长用于测试发布",
            "categoryId": 11,
            "tags": [" #纯水 ", "纯水", "Rust", "rust", "  "],
            "tagIds": { "纯水": 77 },
            "draftKey": "new_topic",
            "typingDurationMs": 2100,
            "composerOpenDurationMs": 3200
        }),
        |req| {
            create_req = Some(req.clone());
            HttpResponseInput {
                status: 200,
                body: r#"{"topic_id":9912,"id":1001}"#.into(),
                ..Default::default()
            }
        },
    )
    .expect("create_topic must succeed");
    assert_eq!(created["topicId"], 9912);
    let req = create_req.expect("POST /posts.json request must be captured");
    assert_eq!(req.method, "POST");
    assert_eq!(req.url, "https://linux.do/posts.json");
    assert!(req.form.is_none(), "create_topic must not use legacy form-encoded tags[0]");
    assert!(
        req.headers
            .get("Content-Type")
            .is_some_and(|v| v.starts_with("application/json")),
        "create_topic must declare application/json Content-Type"
    );
    let body: Value = serde_json::from_str(req.json_body.as_deref().unwrap()).unwrap();
    assert_eq!(body["title"], "纪念帖子标题");
    assert_eq!(body["category"], 11);
    assert_eq!(body["nested_post"], true);
    assert_eq!(body["tags"], json!([{ "id": 77, "name": "纯水" }, { "name": "Rust" }]));

    // Given a new topic with empty tags -> `tags` field is omitted so tag-disabled categories never reject it
    let mut no_tag_req = None;
    run_sans_io_script(
        scope,
        "create_topic",
        json!({
            "title": "无标签话题标题",
            "raw": "无标签话题正文内容",
            "categoryId": 4,
            "tags": []
        }),
        |req| {
            no_tag_req = Some(req.clone());
            HttpResponseInput {
                status: 200,
                body: r#"{"topic_id":9913}"#.into(),
                ..Default::default()
            }
        },
    )
    .expect("tagless create_topic must succeed");
    let no_tag_body: Value =
        serde_json::from_str(no_tag_req.unwrap().json_body.as_deref().unwrap()).unwrap();
    assert!(no_tag_body.get("tags").is_none());

    // Given update_topic_metadata with known tagIds -> sends JSON `{id, name}` array
    let mut update_req = None;
    run_sans_io_script(
        scope,
        "update_topic_metadata",
        json!({
            "topicId": 9912,
            "title": "编辑后的标题",
            "categoryId": 14,
            "tags": ["纯水", "新标签"],
            "tagIds": { "纯水": 77 }
        }),
        |req| {
            update_req = Some(req.clone());
            HttpResponseInput {
                status: 200,
                body: r#"{"basic_topic":{"title":"编辑后的标题"}}"#.into(),
                ..Default::default()
            }
        },
    )
    .expect("update_topic_metadata must succeed");
    let upd_body: Value =
        serde_json::from_str(update_req.unwrap().json_body.as_deref().unwrap()).unwrap();
    assert_eq!(upd_body["category_id"], 14);
    assert_eq!(
        upd_body["tags"],
        json!([{ "id": 77, "name": "纯水" }, { "name": "新标签" }])
    );

    // Given fetch_category_allowed_tags with duplicate / #-prefixed tags -> query params are clean & deduped
    let mut search_url = String::new();
    run_sans_io_script(
        scope,
        "fetch_category_allowed_tags",
        json!({
            "categoryId": 11,
            "query": "",
            "selectedTags": ["#纯水", "纯水", "Rust"],
            "selectedTagIds": [77, 77, 88]
        }),
        |req| {
            search_url = req.url.clone();
            HttpResponseInput {
                status: 200,
                body: r#"{"results":[{"id":77,"name":"纯水","count":50}]}"#.into(),
                ..Default::default()
            }
        },
    )
    .expect("fetch_category_allowed_tags must succeed");
    assert!(search_url.contains("selected_tag_ids%5B%5D=77"));
    assert!(search_url.contains("selected_tag_ids%5B%5D=88"));
    assert_eq!(search_url.matches("selected_tag_ids%5B%5D=77").count(), 1);
    assert!(!search_url.contains("selected_tags%5B%5D="));
}

#[test]
fn bdd_cloud_drafts_delete_verify_empty_payload_and_topic_edit_fallback() {
    let scope = "bdd_drafts";

    // delete_cloud_draft verify=true recognizes null, "", and empty JSON {"reply":""} as deleted
    for verify_body in [
        r#"{"draft":null,"draft_sequence":4}"#,
        r#"{"draft":"","draft_sequence":4}"#,
        r#"{"draft":"{\"reply\":\"   \"}","draft_sequence":4}"#,
    ] {
        let res = run_sans_io_script(
            scope,
            "delete_cloud_draft",
            json!({ "draftKey": "new_topic", "sequence": 3, "verify": true }),
            |req| {
                if req.method == "DELETE" {
                    HttpResponseInput { status: 200, body: r#"{"success":"OK"}"#.into(), ..Default::default() }
                } else {
                    HttpResponseInput { status: 200, body: verify_body.into(), ..Default::default() }
                }
            },
        )
        .unwrap();
        assert_eq!(res["deleted"], true, "empty draft payload `{verify_body}` must verify as deleted");
    }

    // Non-empty draft with older/same sequence returns deleted=false; preserveNewerVersion with newer sequence returns deleted=true
    let held = run_sans_io_script(
        scope,
        "delete_cloud_draft",
        json!({ "draftKey": "topic_99", "sequence": 3, "verify": true, "preserveNewerVersion": false }),
        |req| {
            if req.method == "DELETE" {
                HttpResponseInput { status: 200, body: r#"{"success":"OK"}"#.into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: r#"{"draft":"{\"reply\":\"still here\"}","draft_sequence":5}"#.into(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(held["deleted"], false);
    assert_eq!(held["remainingSequence"], 5);

    // "topic_<id>" edit draft with postId + originalText falls back to action = "edit" / actionCode = "EDIT"
    let fetched = run_sans_io_script(
        scope,
        "fetch_cloud_draft_by_key",
        json!({ "draftKey": "topic_456" }),
        |_| HttpResponseInput {
            status: 200,
            body: r#"{"draft":"{\"reply\":\"edited body\",\"postId\":999,\"originalText\":\"old\"}","draft_sequence":2}"#.into(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(fetched["draft"]["action"], "edit");
    assert_eq!(fetched["draft"]["actionCode"], "EDIT");
    assert_eq!(fetched["draft"]["postId"], 999);
}

#[test]
fn bdd_follow_list_http_batch_anonymous_is_following_and_read_history_last_page() {
    let scope = "bdd_social_feed";

    // 1. Authenticated follow list uses 1-RTT HttpBatch on v2 endpoints (`following_v2.json`)
    //    and does NOT misattribute target's `following` field; also returns cursor metadata.
    let mut batch_urls = Vec::new();
    let follow_res = run_sans_io_script(
        scope,
        "fetch_user_follow_list",
        json!({ "username": "bob", "followers": false, "myUsername": "alice", "beforeId": "999" }),
        |req| {
            batch_urls.push(req.url.clone());
            if req.url.contains("/u/bob/follow/following_v2.json") {
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "users": [
                            { "id": 1, "username": "carol", "following": true },
                            { "id": 2, "username": "dave", "following": true }
                        ],
                        "has_more": true,
                        "next_cursor": 12345
                    })
                    .to_string(),
                    ..Default::default()
                }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({ "users": [{ "id": 1, "username": "carol" }], "has_more": false })
                        .to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(batch_urls.len(), 2);
    assert!(batch_urls[0].ends_with("/u/bob/follow/following_v2.json?before_id=999"));
    assert!(batch_urls[1].ends_with("/u/alice/follow/following_v2.json"));
    assert_eq!(follow_res["users"][0]["isFollowing"], true);
    assert_eq!(follow_res["users"][1]["isFollowing"], false);
    assert_eq!(follow_res["hasMore"], true);
    assert_eq!(follow_res["nextCursor"], "12345");

    // 1b. Legacy 404 fallback: when `*_v2.json` returns 404 (older Discourse), fall back cleanly to `{kind}.json`
    let mut fallback_urls = Vec::new();
    let legacy_res = run_sans_io_script(
        scope,
        "fetch_user_follow_list",
        json!({ "username": "alice", "followers": false, "myUsername": "alice" }),
        |req| {
            fallback_urls.push(req.url.clone());
            if req.url.ends_with("/following_v2.json") {
                HttpResponseInput { status: 404, body: "{}".into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!([{ "id": 7, "username": "neo" }]).to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(fallback_urls.len(), 2);
    assert!(fallback_urls[0].ends_with("/u/alice/follow/following_v2.json"));
    assert!(fallback_urls[1].ends_with("/u/alice/follow/following.json"));
    assert_eq!(legacy_res["users"][0]["username"], "neo");
    assert_eq!(legacy_res["users"][0]["isFollowing"], true);

    // 2. Anonymous viewer (myUsername: null) MUST always get isFollowing: false
    let anon_res = run_sans_io_script(
        scope,
        "fetch_user_follow_list",
        json!({ "username": "bob", "followers": false, "myUsername": null }),
        |_| HttpResponseInput {
            status: 200,
            body: json!([{ "id": 1, "username": "carol", "is_following": true, "following": true }]).to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(anon_res["users"][0]["isFollowing"], false);

    // 3. Read history last page omitting more_topics_url returns hasMore: false
    let hist = run_sans_io_script(
        scope,
        "fetch_read_history_topics",
        json!({ "page": 0 }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "users": [{ "id": 1, "username": "op", "avatar_template": "/a.png" }],
                "topic_list": {
                    "topics": (1..=30).map(|i| json!({
                        "id": i, "title": format!("T{i}"), "posts_count": 2, "category_id": 4,
                        "posters": [{ "user_id": 1, "description": "Original Poster" }]
                    })).collect::<Vec<_>>()
                }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(hist["hasMore"], false);

    // 4. Pending posts fall back cleanly to topic_title / raw / excerpt
    let pending = run_sans_io_script(
        scope,
        "fetch_pending_posts",
        json!({ "username": "alice" }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "pending_posts": [{ "id": 5, "topic_title": "待审主题", "excerpt": "摘要内容" }]
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(pending["items"][0]["title"], "待审主题");
    assert_eq!(pending["items"][0]["rawText"], "摘要内容");

    // 5. fetch_post_raw falls back from 404 JSON to /raw/{topic}/{num}, but stops immediately on 429
    let raw_ok = run_sans_io_script(
        scope,
        "fetch_post_raw",
        json!({ "postId": 88, "topicId": 10, "postNumber": 2 }),
        |req| {
            if req.url.ends_with("/posts/88.json") {
                HttpResponseInput { status: 404, body: "{}".into(), ..Default::default() }
            } else {
                HttpResponseInput { status: 200, body: "markdown raw".into(), ..Default::default() }
            }
        },
    )
    .unwrap();
    assert_eq!(raw_ok["raw"], "markdown raw");

    let mut raw_429_calls = 0;
    let raw_429 = run_sans_io_script(
        scope,
        "fetch_post_raw",
        json!({ "postId": 88, "topicId": 10, "postNumber": 2 }),
        |_| {
            raw_429_calls += 1;
            HttpResponseInput { status: 429, body: "rate limited".into(), ..Default::default() }
        },
    )
    .unwrap_err();
    assert_eq!(raw_429.status, 429);
    assert_eq!(raw_429_calls, 1);

    // 6. fetch_topic_ai_summary falls back GET 404 -> POST generate
    let summary = run_sans_io_script(
        scope,
        "fetch_topic_ai_summary",
        json!({ "topicId": 777 }),
        |req| {
            if req.method == "GET" {
                HttpResponseInput { status: 404, body: "{}".into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: r#"{"ai_topic_summary":{"summarized_text":"精炼总结"}}"#.into(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(summary["summary"], "精炼总结");
}

#[test]
fn bdd_429_vs_challenge_classification_and_host_ech_and_session_auth_sync() {
    // 1. HTTP 429 with is_challenge=true MUST stay code="rate_limited" + isChallenge429=true (never "需要完成站点验证")
    let err_429 = run_sans_io_script(
        "bdd_429",
        "fetch_read_history_topics",
        json!({ "page": 0 }),
        |_| HttpResponseInput {
            status: 429,
            body: "<html>Just a moment...</html>".into(),
            is_challenge: true,
            is_challenge_429: true,
            rate_limited_ms: Some(15_000),
            ..Default::default()
        },
    )
    .unwrap_err();
    assert_eq!(err_429.code, "rate_limited");
    assert!(err_429.is_challenge_429);
    assert!(!err_429.message_zh.contains("需要完成站点验证"));

    // 1b. Non-429 challenge response always surfaces fixed copy "需要完成站点验证" even if body has JSON errors
    let err_403_cf = run_sans_io_script(
        "bdd_err_403_cf",
        "fetch_read_history_topics",
        json!({ "page": 0 }),
        |_| HttpResponseInput {
            status: 403,
            body: r#"{"errors":["raw backend noise"]}"#.into(),
            is_challenge: true,
            ..Default::default()
        },
    )
    .unwrap_err();
    assert_eq!(err_403_cf.code, "challenge");
    assert!(err_403_cf.is_challenge);
    assert_eq!(err_403_cf.message_zh, "需要完成站点验证");

    // 2. Host-managed ECH snapshot persists across refresh_status_snapshot
    let mut snap = EchDesktopSnapshot::default();
    snap.mode = "ech_force_direct".into();
    snap.active = true;
    snap.listen_port = 41234;
    snap.sticky_ip = "104.18.1.1".into();
    sync_host_managed_ech_snapshot(snap);
    assert!(current_snapshot().active);
    assert_eq!(refresh_status_snapshot("ech_force_direct").listen_port, 41234);
    clear_host_managed_ech_snapshot();

    // 3. Session sync: cookie login "" -> "alice" with SAME `_t` preserves session generation;
    // switching to another user bumps session generation; `ug_discourse_cache_clear` stays ABI-compatible.
    let scope = "bdd_session_sync_scope";
    let engine = BridgeEngine::new(PersistedState::default());
    let g1 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some(scope.into()),
        username: None,
        is_logged_in: true,
        raw_cookies: Some("_t=tok_same".into()),
        ..Default::default()
    });

    // Hydrating username "" -> "alice" with identical `_t` preserves session generation
    let g2 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some(scope.into()),
        username: Some("alice".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_same".into()),
        ..Default::default()
    });
    assert_eq!(g2, g1);

    // Switching to another user bumps session generation
    let g3 = engine.sync_host_session_auth(HostSessionAuthSync {
        scope: Some(scope.into()),
        username: Some("bob".into()),
        is_logged_in: true,
        raw_cookies: Some("_t=tok_bob".into()),
        ..Default::default()
    });
    assert!(g3 > g2);
    assert_eq!(
        lindo_core::discourse::try_dispatch_sync_command(
            "ug_discourse_cache_clear",
            &json!({ "scope": scope, "all": false })
        )
        .unwrap()
        .unwrap(),
        json!({ "ok": true })
    );
}

#[test]
fn bdd_cloud_drafts_accept_dual_data_draft_fields_and_preserve_composer_metadata() {
    use lindo_core::discourse::step_discourse_op;
    use lindo_core::discourse::types::{DiscourseStepOutput, HttpResponseInput};

    // List endpoint accepts both `data` and `draft` fields, and `draft_sequence` fallback
    let list_body = json!({
        "drafts": [
            { "draft_key": "topic_10", "sequence": 2, "data": "{\"reply\":\"from data\"}" },
            { "draft_key": "topic_11", "draft_sequence": 5, "draft": "{\"reply\":\"from draft\"}" }
        ]
    })
    .to_string();
    let list_out = step_discourse_op(
        Some("bdd_drafts"),
        "fetch_cloud_drafts",
        &json!({}),
        None,
        Some(&HttpResponseInput {
            status: 200,
            body: list_body,
            ..Default::default()
        }),
    );
    match list_out {
        DiscourseStepOutput::Done { data } => {
            let drafts = data["drafts"].as_array().unwrap();
            assert_eq!(drafts.len(), 2);
            assert_eq!(drafts[0]["raw"], "from data");
            assert_eq!(drafts[1]["raw"], "from draft");
            assert_eq!(drafts[1]["sequence"], 5);
        }
        other => panic!("unexpected list output: {other:?}"),
    }

    // Single-draft endpoint accepts `data` fallback and defaults missing sequence to 0
    let single_out = step_discourse_op(
        Some("bdd_drafts"),
        "fetch_cloud_draft_by_key",
        &json!({ "draftKey": "topic_12" }),
        None,
        Some(&HttpResponseInput {
            status: 200,
            body: json!({ "data": { "reply": "alt payload" } }).to_string(),
            ..Default::default()
        }),
    );
    match single_out {
        DiscourseStepOutput::Done { data } => {
            assert_eq!(data["sequence"], 0);
            assert_eq!(data["draft"]["raw"], "alt payload");
        }
        other => panic!("unexpected single output: {other:?}"),
    }

    // Save preserves optional composer metadata (`archetypeId`, `metaData`, `composerTime`, `typingTime`, `originalText`)
    let save_out = step_discourse_op(
        Some("bdd_drafts"),
        "save_cloud_draft",
        &json!({
            "draftKey": "new_topic",
            "sequence": 1,
            "replyRaw": "hello",
            "title": "World",
            "archetypeId": "regular",
            "metaData": null,
            "composerTime": 4200,
            "typingTime": 1800,
            "originalText": "orig"
        }),
        None,
        None,
    );
    match save_out {
        DiscourseStepOutput::Http { request, .. } => {
            let encoded = request.form.unwrap()["data"].clone();
            let parsed: Value = serde_json::from_str(&encoded).unwrap();
            assert_eq!(parsed["archetypeId"], "regular");
            assert!(parsed.get("metaData").is_some());
            assert_eq!(parsed["composerTime"], 4200);
            assert_eq!(parsed["typingTime"], 1800);
            assert_eq!(parsed["originalText"], "orig");
        }
        other => panic!("unexpected save output: {other:?}"),
    }
}

#[test]
fn bdd_feed_categories_emojis_about_and_upload_short_urls() {
    let scope = "bdd_feed_meta";

    // 1. fetch_site_categories falls back from empty /site.json to /categories.json?include_subcategories=true,
    //    but stops immediately on 429 without firing a fallback request.
    let mut cat_urls = Vec::new();
    let cats = run_sans_io_script(
        scope,
        "fetch_site_categories",
        json!({ "background": true, "fallbackCategoriesJson": true }),
        |req| {
            cat_urls.push(req.url.clone());
            if req.url.ends_with("/site.json") {
                HttpResponseInput {
                    status: 200,
                    body: r#"{"categories":[]}"#.into(),
                    ..Default::default()
                }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "category_list": {
                            "categories": [{
                                "id": 4,
                                "name": "开发调优",
                                "slug": "develop",
                                "color": "0088CC",
                                "subcategory_list": [{ "id": 42, "name": "Rust", "slug": "rust", "color": "DD4422" }]
                            }]
                        }
                    })
                    .to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(cat_urls.len(), 2);
    assert_eq!(cats["source"], "categories");
    assert_eq!(cats["categories"][0]["id"], 4);
    assert_eq!(cats["categories"][0]["subcategories"][0]["parentCategoryId"], 4);

    let mut cat_429_calls = 0;
    let cat_429 = run_sans_io_script(
        scope,
        "fetch_site_categories",
        json!({ "background": true, "fallbackCategoriesJson": true }),
        |_| {
            cat_429_calls += 1;
            HttpResponseInput { status: 429, body: "{}".into(), ..Default::default() }
        },
    )
    .unwrap_err();
    assert_eq!(cat_429.status, 429);
    assert_eq!(cat_429_calls, 1);

    // 2. fetch_topic_feed parses topics + posters + pagination
    let feed = run_sans_io_script(
        scope,
        "fetch_topic_feed",
        json!({ "sort": "latest", "page": 0 }),
        |req| {
            assert!(req.url.contains("/latest.json"));
            HttpResponseInput {
                status: 200,
                body: json!({
                    "users": [{ "id": 7, "username": "alice", "name": "Alice", "avatar_template": "/a/{size}.png" }],
                    "topic_list": {
                        "more_topics_url": "/latest?page=1",
                        "topics": [{
                            "id": 9001,
                            "title": "Unified Rust Feed",
                            "slug": "unified-rust-feed",
                            "posts_count": 5,
                            "views": 120,
                            "like_count": 12,
                            "category_id": 4,
                            "tags": ["rust", "lindo"],
                            "posters": [{ "user_id": 7, "description": "Original Poster" }]
                        }]
                    }
                })
                .to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert_eq!(feed["hasMore"], true);
    assert_eq!(feed["topics"][0]["id"], 9001);
    assert_eq!(feed["topics"][0]["originalPoster"]["username"], "alice");

    // 3. fetch_site_emojis & fetch_community_about & fetch_upload_short_urls
    let emojis = run_sans_io_script(
        scope,
        "fetch_site_emojis",
        json!({ "background": true }),
        |req| {
            assert!(req.url.ends_with("/emojis.json"));
            HttpResponseInput {
                status: 200,
                body: json!({ "custom": [{ "name": "lindo_wave", "url": "/uploads/emoji/wave.png" }] }).to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert_eq!(emojis["entries"][0]["name"], "lindo_wave");

    let about = run_sans_io_script(
        scope,
        "fetch_community_about",
        json!({ "background": false }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "about": {
                    "title": "LINUX DO",
                    "description": "真诚、友善、团结、专业",
                    "version": "3.4.0",
                    "admin_ids": [1],
                    "moderator_ids": [2],
                    "stats": { "topics_count": 100, "posts_count": 1000, "users_count": 500, "active_users_7_days": 80 }
                },
                "users": [
                    { "id": 1, "username": "neo", "name": "Neo", "avatar_template": "/a.png" },
                    { "id": 2, "username": "mod1", "name": "Mod", "avatar_template": "/b.png" }
                ]
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(about["title"], "LINUX DO");
    assert_eq!(about["admins"][0]["username"], "neo");
    assert_eq!(about["moderators"][0]["username"], "mod1");

    let uploads = run_sans_io_script(
        scope,
        "fetch_upload_short_urls",
        json!({ "shortUrls": ["upload://abc123.png"] }),
        |req| {
            assert_eq!(req.method, "POST");
            assert!(req.url.ends_with("/uploads/lookup-urls"));
            HttpResponseInput {
                status: 200,
                body: json!([{ "short_url": "upload://abc123.png", "url": "https://linux.do/uploads/default/original/abc123.png" }]).to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert_eq!(
        uploads["resolved"]["upload://abc123.png"],
        "https://linux.do/uploads/default/original/abc123.png"
    );
}

#[test]
fn bdd_topic_detail_post_stream_revisions_reactions_and_poll_voters() {
    let scope = "bdd_topic_read";

    // 1. fetch_topic_detail retries transient 502 once without track_visit when retryTransientWithoutTrack=true
    let mut detail_urls = Vec::new();
    let detail = run_sans_io_script(
        scope,
        "fetch_topic_detail",
        json!({ "topicId": 500, "trackVisit": true, "retryTransientWithoutTrack": true }),
        |req| {
            detail_urls.push(req.url.clone());
            if detail_urls.len() == 1 {
                HttpResponseInput { status: 502, body: "Bad Gateway".into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "id": 500,
                        "title": "Topic 500",
                        "slug": "topic-500",
                        "posts_count": 2,
                        "highest_post_number": 2,
                        "category_id": 4,
                        "tags": ["抽奖"],
                        "badges": [{ "id": 9, "name": "架构师", "icon": "fa-star" }],
                        "post_stream": {
                            "stream": [101, 102],
                            "posts": [
                                {
                                    "id": 101,
                                    "post_number": 1,
                                    "username": "alice",
                                    "cooked": "<p>本帖回复扣除 10 社区点数</p>",
                                    "badges_granted": [{ "badge_id": 9 }]
                                },
                                {
                                    "id": 102,
                                    "post_number": 2,
                                    "username": "mod",
                                    "post_type": 3,
                                    "action_code": "closed.enabled",
                                    "cooked": ""
                                }
                            ]
                        }
                    })
                    .to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(detail_urls.len(), 2);
    assert!(detail_urls[0].contains("track_visit=true"));
    assert!(!detail_urls[1].contains("track_visit=true"));
    assert_eq!(detail["posts"][0]["badgesGranted"][0]["name"], "架构师");
    assert_eq!(detail["posts"][1]["actionCode"], "closed.enabled");
    assert_eq!(detail["replyCost"], 10);

    // 2. fetch_topic_tail_new_posts performs 2-step stream diff + batch post fetch
    let tail = run_sans_io_script(
        scope,
        "fetch_topic_tail_new_posts",
        json!({ "topicId": 500, "afterPostNumber": 2, "loadedPostIds": [101, 102], "maxFetch": 10 }),
        |req| {
            if req.url.contains("/posts.json?post_ids[]=") {
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "post_stream": {
                            "posts": [{ "id": 103, "post_number": 3, "username": "bob", "cooked": "<p>New reply</p>" }]
                        }
                    })
                    .to_string(),
                    ..Default::default()
                }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({ "post_stream": { "stream": [101, 102, 103] } }).to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(tail["newIds"], json!([103]));
    assert_eq!(tail["posts"][0]["id"], 103);

    // 3. fetch_post_by_number falls back to /posts/{fallbackPostId}.json on 404
    let by_num = run_sans_io_script(
        scope,
        "fetch_post_by_number",
        json!({ "topicId": 500, "postNumber": 3, "fallbackPostId": 103 }),
        |req| {
            if req.url.contains("/posts/by_number/") {
                HttpResponseInput { status: 404, body: "{}".into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "post_stream": {
                            "posts": [{ "id": 103, "topic_id": 500, "post_number": 3, "username": "bob", "cooked": "<p>Found</p>" }]
                        }
                    })
                    .to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(by_num["post"]["id"], 103);

    // 4. fetch_post_revisions, fetch_reaction_users, fetch_poll_voters
    let rev = run_sans_io_script(
        scope,
        "fetch_post_revisions",
        json!({ "postId": 101 }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "current_revision": 2,
                "first_revision": 2,
                "previous_revision": null,
                "next_revision": null,
                "last_revision": 2,
                "version_count": 2,
                "username": "alice",
                "edit_reason": "fix typo",
                "body_changes": { "inline": "<ins>fixed</ins>" }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(rev["currentRevision"], 2);
    assert_eq!(rev["editReason"], "fix typo");

    let react_users = run_sans_io_script(
        scope,
        "fetch_reaction_users",
        json!({ "postId": 101 }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "reaction_users": [{
                    "id": "heart",
                    "count": 1,
                    "users": [{ "username": "bob", "name": "Bob", "avatar_template": "/b.png" }]
                }]
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(react_users["groups"][0]["id"], "heart");
    assert_eq!(react_users["groups"][0]["users"][0]["username"], "bob");

    let voters = run_sans_io_script(
        scope,
        "fetch_poll_voters",
        json!({ "postId": 101, "pollName": "poll", "optionId": "opt1", "page": 1 }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "voters": { "opt1": [{ "id": 2, "username": "bob", "avatar_template": "/b.png" }] }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(voters["voters"][0]["username"], "bob");
}

#[test]
fn bdd_all_34_write_ops_never_retry_502_and_interactions_preserve_contracts() {
    let scope = "bdd_all_writes";

    // Exhaustive contract: EVERY write op in `is_write_op` MUST report retryable=false on 502
    let all_write_cases: &[(&str, Value)] = &[
        ("record_template_use", json!({ "id": 5 })),
        ("create_topic", json!({ "title": "Valid Title Here", "raw": "Long enough body text", "categoryId": 4, "tags": [] })),
        ("create_reply", json!({ "topicId": 10, "raw": "Reply body text" })),
        ("update_post", json!({ "postId": 77, "raw": "Updated post body" })),
        ("update_topic_metadata", json!({ "topicId": 12, "title": "Updated Title" })),
        ("delete_post", json!({ "postId": 77 })),
        ("toggle_post_reaction", json!({ "postId": 77, "reactionId": "heart", "allowCoreLikeFallback": false })),
        ("toggle_core_post_like", json!({ "postId": 77, "currentlyLiked": false })),
        ("create_post_boost", json!({ "postId": 77, "raw": "Nice!" })),
        ("delete_post_boost", json!({ "boostId": 9 })),
        ("vote_in_poll", json!({ "postId": 77, "pollName": "poll", "options": ["opt1"] })),
        ("remove_poll_vote", json!({ "postId": 77, "pollName": "poll" })),
        ("save_bookmark", json!({ "bookmarkableId": 77, "bookmarkableType": "Post" })),
        ("delete_bookmark", json!({ "bookmarkId": 11 })),
        ("remove_topic_bookmarks", json!({ "topicId": 12 })),
        ("accept_solution", json!({ "postId": 77 })),
        ("unaccept_solution", json!({ "postId": 77 })),
        ("flag_post", json!({ "postId": 77, "flagTypeId": 4 })),
        ("set_topic_notification_level", json!({ "topicId": 12, "level": 3 })),
        ("send_private_message", json!({ "targetUsernames": "bob", "title": "Hi", "raw": "Body" })),
        ("archive_private_message", json!({ "topicId": 55, "archived": true })),
        ("invite_pm_user", json!({ "topicId": 55, "username": "carol" })),
        ("remove_pm_user", json!({ "topicId": 55, "username": "carol" })),
        ("save_cloud_draft", json!({ "draftKey": "new_topic", "sequence": 0, "replyRaw": "draft" })),
        ("delete_cloud_draft", json!({ "draftKey": "new_topic", "sequence": 1 })),
        ("toggle_follow_user", json!({ "username": "bob", "follow": true })),
        ("request_user_archive", json!({})),
        ("mark_notifications_read", json!({ "id": 100 })),
        ("send_chat_message", json!({ "channelId": 7, "message": "hello" })),
        ("mark_chat_read", json!({ "channelId": 7, "messageId": 99 })),
        ("open_direct_chat_channel", json!({ "usernames": ["bob"] })),
        ("update_user_profile", json!({ "username": "alice", "bioRaw": "hi" })),
        ("set_user_badge_title", json!({ "username": "alice", "title": "架构师" })),
    ];
    for (op, params) in all_write_cases {
        assert!(lindo_core::discourse::is_write_op(op), "{op} must be registered in is_write_op");
        let err = run_sans_io_script(scope, op, params.clone(), |_| HttpResponseInput {
            status: 502,
            body: "Bad Gateway".into(),
            ..Default::default()
        })
        .expect_err(&format!("{op} 502 must error"));
        assert!(!err.retryable, "{op} 502 MUST NEVER be retryable");
    }

    // create_reply: enqueued moderation + pre_send_abort code
    let queued = run_sans_io_script(
        scope,
        "create_reply",
        json!({ "topicId": 10, "raw": "Needs review" }),
        |_| HttpResponseInput {
            status: 200,
            body: r#"{"action":"enqueued","pending_post":{"id":1}}"#.into(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(queued["enqueued"], true);

    let pre_abort = run_sans_io_script(
        scope,
        "create_reply",
        json!({ "topicId": 10, "raw": "Aborted before send" }),
        |_| HttpResponseInput {
            status: 0,
            body: "csrf aborted".into(),
            pre_send_abort: true,
            target_dispatched: Some(false),
            ..Default::default()
        },
    )
    .unwrap_err();
    assert_eq!(pre_abort.code, "pre_send_abort");

    // toggle_post_reaction: 404 falls back to core post_actions when reactionId == heart; target_dispatched=false is rejected
    let mut reaction_urls = Vec::new();
    let fallback_like = run_sans_io_script(
        scope,
        "toggle_post_reaction",
        json!({ "postId": 77, "reactionId": "heart", "currentlyReacted": false, "allowCoreLikeFallback": true }),
        |req| {
            reaction_urls.push(req.url.clone());
            if req.url.contains("/discourse-reactions/") {
                HttpResponseInput { status: 404, body: "{}".into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({ "id": 77, "actions_summary": [{ "id": 2, "count": 1, "acted": true }] }).to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(reaction_urls.len(), 2);
    assert_eq!(fallback_like["reacted"], true);

    let unconfirmed_react = run_sans_io_script(
        scope,
        "toggle_post_reaction",
        json!({ "postId": 77, "reactionId": "heart" }),
        |_| HttpResponseInput {
            status: 200,
            body: "{}".into(),
            target_dispatched: Some(false),
            ..Default::default()
        },
    )
    .unwrap_err();
    assert!(!unconfirmed_react.retryable);

    // save_bookmark creates via POST /bookmarks.json and updates via PUT /bookmarks/{id}.json
    let created_bm = run_sans_io_script(
        scope,
        "save_bookmark",
        json!({ "bookmarkableId": 77, "bookmarkableType": "Post", "name": "稍后看" }),
        |req| {
            assert_eq!(req.method, "POST");
            assert!(req.url.ends_with("/bookmarks.json"));
            HttpResponseInput { status: 200, body: r#"{"id":321}"#.into(), ..Default::default() }
        },
    )
    .unwrap();
    assert_eq!(created_bm["id"], 321);

    let updated_bm = run_sans_io_script(
        scope,
        "save_bookmark",
        json!({ "bookmarkableId": 77, "existingBookmarkId": 321, "name": "已更新" }),
        |req| {
            assert_eq!(req.method, "PUT");
            assert!(req.url.ends_with("/bookmarks/321.json"));
            HttpResponseInput { status: 200, body: "{}".into(), ..Default::default() }
        },
    )
    .unwrap();
    assert_eq!(updated_bm["id"], 321);
}

#[test]
fn bdd_search_community_http_batch_directory_link_picker_and_tags() {
    let scope = "bdd_search";

    // 1. search_community executes parallel HttpBatch (/search.json + /u/search/users.json)
    //    and degrades gracefully when the secondary user search hits 429.
    let mut urls = Vec::new();
    let search_res = run_sans_io_script(
        scope,
        "search_community",
        json!({ "query": "rust", "page": 1, "omitPageOne": true, "includeInlineUsers": true }),
        |req| {
            urls.push(req.url.clone());
            if req.url.contains("/u/search/users.json") {
                HttpResponseInput { status: 429, body: "{}".into(), ..Default::default() }
            } else {
                assert!(!req.url.contains("&page=1"));
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "posts": [{ "id": 10, "topic_id": 50, "post_number": 1, "username": "alice", "blurb": "Rust &amp; Tauri" }],
                        "topics": [{ "id": 50, "title": "Rust Architecture", "posts_count": 3, "category_id": 4 }],
                        "grouped_search_result": { "more_full_page_results": true }
                    })
                    .to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(urls.len(), 2);
    assert_eq!(search_res["hasMore"], true);
    assert_eq!(search_res["posts"][0]["blurb"], "Rust & Tauri");

    // 2. search_directory_users ranks exact -> prefix -> contains
    let dir = run_sans_io_script(
        scope,
        "search_directory_users",
        json!({ "term": "lin" }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "users": [
                    { "id": 3, "username": "superlin" },
                    { "id": 2, "username": "lindo" },
                    { "id": 1, "username": "lin" }
                ]
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(dir["users"][0]["username"], "lin");
    assert_eq!(dir["users"][1]["username"], "lindo");
    assert_eq!(dir["users"][2]["username"], "superlin");

    // 3. search_topics_for_link_picker falls back /search/query.json -> /search.json, but stops on 429
    let mut picker_urls = Vec::new();
    let picked = run_sans_io_script(
        scope,
        "search_topics_for_link_picker",
        json!({ "query": "lindo" }),
        |req| {
            picker_urls.push(req.url.clone());
            if req.url.contains("/search/query.json") {
                HttpResponseInput { status: 200, body: r#"{"topics":[]}"#.into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({ "topics": [{ "id": 88, "title": "Lindo Guide", "slug": "lindo-guide", "posts_count": 4 }] }).to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(picker_urls.len(), 2);
    assert_eq!(picked["posts"][0]["topicId"], 88);

    let mut picker_429_calls = 0;
    assert!(run_sans_io_script(
        scope,
        "search_topics_for_link_picker",
        json!({ "query": "lindo" }),
        |_| {
            picker_429_calls += 1;
            HttpResponseInput { status: 429, body: "{}".into(), ..Default::default() }
        },
    )
    .is_err());
    assert_eq!(picker_429_calls, 1);

    // 4. fetch_category_allowed_tags omits limit on primary and falls back to &limit=5 on 400
    let mut tag_urls = Vec::new();
    let allowed = run_sans_io_script(
        scope,
        "fetch_category_allowed_tags",
        json!({ "categoryId": 4, "fallbackLimitFive": true }),
        |req| {
            tag_urls.push(req.url.clone());
            if tag_urls.len() == 1 {
                assert!(!req.url.contains("limit="));
                HttpResponseInput { status: 400, body: "{}".into(), ..Default::default() }
            } else {
                assert!(req.url.contains("limit=5"));
                HttpResponseInput {
                    status: 200,
                    body: json!({ "results": [{ "text": "rust", "count": 42 }], "required_tag_group": { "name": "语言", "min_count": 1 } }).to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(tag_urls.len(), 2);
    assert_eq!(allowed["options"][0]["name"], "rust");
    assert_eq!(allowed["requiredGroup"], "语言");
}

#[test]
fn bdd_notifications_pm_chat_and_user_profile_http_batch() {
    let scope = "bdd_social_msg";

    // 1. fetch_notifications_page handles consolidated counts, dotted i18n keys, avatar warmup, and loadMore normalization
    let notif = run_sans_io_script(
        scope,
        "fetch_notifications_page",
        json!({ "limit": 60 }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "load_more_notifications": "/notifications?offset=60&limit=60",
                "notifications": [
                    {
                        "id": 7001,
                        "notification_type": 5,
                        "read": false,
                        "topic_id": 500,
                        "post_number": 2,
                        "fancy_title": "架构统一讨论",
                        "acting_user_avatar_template": "/user_avatar/linux.do/alice/{size}/1.png",
                        "data": { "display_username": "3 个赞", "original_username": "alice", "count": 3 }
                    },
                    {
                        "id": 7002,
                        "notification_type": 14,
                        "read": true,
                        "topic_id": 501,
                        "data": { "display_username": "alice", "message": "discourse_solved.accepted_notification" }
                    }
                ]
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(notif["nextPageUrl"], "https://linux.do/notifications.json?offset=60&limit=60");
    assert_eq!(notif["items"][0]["actorUsername"], "alice");
    assert_eq!(notif["items"][0]["count"], 3);
    assert_eq!(notif["items"][1]["actorAvatarTemplate"], "/user_avatar/linux.do/alice/{size}/1.png");
    assert_eq!(notif["items"][1]["customActionLabel"], "采纳了你的回答为解决方案");

    // 2. fetch_private_messages preserves participants & pagination
    let pm_list = run_sans_io_script(
        scope,
        "fetch_private_messages",
        json!({ "username": "alice", "page": 0 }),
        |req| {
            assert!(req.url.contains("/topics/private-messages/alice.json"));
            HttpResponseInput {
                status: 200,
                body: json!({
                    "users": [
                        { "id": 1, "username": "alice", "avatar_template": "/a.png" },
                        { "id": 2, "username": "bob", "avatar_template": "/b.png" }
                    ],
                    "topic_list": {
                        "more_topics_url": "/topics/private-messages/alice?page=1",
                        "topics": [{
                            "id": 808,
                            "title": "私信主题",
                            "archetype": "private_message",
                            "posts_count": 2,
                            "posters": [{ "user_id": 1, "description": "Original Poster" }],
                            "participants": [{ "user_id": 1 }, { "user_id": 2 }]
                        }]
                    }
                })
                .to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert_eq!(pm_list["hasMore"], true);
    assert_eq!(pm_list["topics"][0]["participantAvatars"].as_array().unwrap().len(), 2);

    // 3. Chat ops: Referer header on history & send, empty message rejected, message_id required
    let mut chat_referer = None;
    let sent = run_sans_io_script(
        scope,
        "send_chat_message",
        json!({ "channelId": 42, "message": "Hello!" }),
        |req| {
            chat_referer = req.headers.get("Referer").cloned();
            HttpResponseInput { status: 200, body: r#"{"message_id":999}"#.into(), ..Default::default() }
        },
    )
    .unwrap();
    assert_eq!(sent["messageId"], 999);
    assert_eq!(chat_referer.as_deref(), Some("https://linux.do/chat/c/-/42"));

    assert!(run_sans_io_script(
        scope,
        "send_chat_message",
        json!({ "channelId": 42, "message": "   " }),
        |_| unreachable!(),
    )
    .is_err());

    // 4. fetch_public_user_profile executes 1-RTT HttpBatch (/u/{u}.json + /u/{u}/summary.json)
    //    and derives `isFollowing` directly from authoritative `user.is_followed` WITHOUT hitting
    //    the deprecated `/u/{viewer}/follow/following.json` endpoint (even if legacy callers pass `includeFollowingCheck: true`).
    let mut profile_urls = Vec::new();
    let profile = run_sans_io_script(
        scope,
        "fetch_public_user_profile",
        json!({ "username": "bob", "viewerUsername": "alice", "includeSummary": true, "includeFollowingCheck": true }),
        |req| {
            profile_urls.push(req.url.clone());
            if req.url.ends_with("/u/bob.json") {
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "user": { "id": 2, "username": "bob", "name": "Bob", "trust_level": 3, "avatar_template": "/b.png", "is_followed": true, "can_follow": true },
                        "badges": [{ "id": 1, "name": "常客" }],
                        "user_badges": [{ "badge_id": 1 }]
                    })
                    .to_string(),
                    ..Default::default()
                }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({ "user_summary": { "days_visited": 100, "likes_received": 500, "posts_read_count": 9000 } }).to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(profile_urls.len(), 2);
    assert!(profile_urls.iter().all(|u| !u.contains("/follow/following")));
    assert_eq!(profile["username"], "bob");
    assert_eq!(profile["isFollowing"], true);
    assert_eq!(profile["isFollowedHint"], true);
    assert_eq!(profile["daysVisited"], 100);

    // 5. fetch_user_badges falls back to /user_badges.json?username=... on 404
    let mut badge_urls = Vec::new();
    let badges = run_sans_io_script(
        scope,
        "fetch_user_badges",
        json!({ "username": "bob" }),
        |req| {
            badge_urls.push(req.url.clone());
            if req.url.contains("/user-badges/") {
                HttpResponseInput { status: 404, body: "{}".into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "badges": [{ "id": 7, "name": "好贴", "allow_title": true }],
                        "user_badges": [{ "badge_id": 7 }]
                    })
                    .to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(badge_urls.len(), 2);
    assert_eq!(badges["badges"][0]["name"], "好贴");

    // 6. fetch_user_follow_feed falls back /follow/posts/{u}.json -> /u/{u}/follow/feed.json on 404
    let mut ff_urls = Vec::new();
    let ff = run_sans_io_script(
        scope,
        "fetch_user_follow_feed",
        json!({ "username": "alice", "page": 0 }),
        |req| {
            ff_urls.push(req.url.clone());
            if req.url.contains("/follow/posts/") {
                HttpResponseInput { status: 404, body: "{}".into(), ..Default::default() }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({ "posts": [{ "id": 301, "topic_id": 99, "post_number": 1, "username": "bob", "excerpt": "Hello" }] }).to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(ff_urls.len(), 2);
    assert_eq!(ff["items"][0]["id"], 301);
    assert_eq!(ff["items"][0]["topicId"], 99);

    // 7. update_user_profile rejects unknown/out-of-range options, no-ops on empty payload, and encodes valid fields
    assert!(run_sans_io_script(
        scope,
        "update_user_profile",
        json!({ "username": "alice", "options": { "email_level": 99 } }),
        |_| unreachable!(),
    )
    .is_err());

    let noop_upd = run_sans_io_script(
        scope,
        "update_user_profile",
        json!({ "username": "alice" }),
        |_| unreachable!(),
    )
    .unwrap();
    assert_eq!(noop_upd["ok"], true);

    let updated = run_sans_io_script(
        scope,
        "update_user_profile",
        json!({ "username": "alice", "bioRaw": "Rustacean", "location": "Earth", "options": { "email_level": 2 } }),
        |req| {
            assert_eq!(req.method, "PUT");
            assert_eq!(req.form.as_ref().unwrap().get("bio_raw").map(String::as_str), Some("Rustacean"));
            assert_eq!(req.form.as_ref().unwrap().get("email_level").map(String::as_str), Some("2"));
            HttpResponseInput { status: 200, body: r#"{"user":{"username":"alice"}}"#.into(), ..Default::default() }
        },
    )
    .unwrap();
    assert_eq!(updated["ok"], true);

    // 8. fetch_user_preferences never fans out to /user-badges/ when /u/{u}.json is 429-blocked,
    //    and sends /user-badges/ strictly as a second background-only step after profile succeeds.
    let mut blocked_urls = Vec::new();
    let pref_429 = run_sans_io_script(
        scope,
        "fetch_user_preferences",
        json!({ "username": "alice", "includeBadgeTitlesEndpoint": true }),
        |req| {
            blocked_urls.push(req.url.clone());
            HttpResponseInput { status: 429, body: r#"{"errors":["slow down"]}"#.into(), ..Default::default() }
        },
    )
    .unwrap_err();
    assert_eq!(pref_429.status, 429);
    assert_eq!(blocked_urls, vec!["https://linux.do/u/alice.json"]);

    let mut seq_calls: Vec<(String, bool)> = Vec::new();
    let pref_ok = run_sans_io_script(
        scope,
        "fetch_user_preferences",
        json!({ "username": "alice", "includeBadgeTitlesEndpoint": true }),
        |req| {
            seq_calls.push((req.url.clone(), req.is_background));
            if req.url.ends_with("/u/alice.json") {
                HttpResponseInput {
                    status: 200,
                    body: json!({ "user": { "username": "alice", "title": "Current" } }).to_string(),
                    ..Default::default()
                }
            } else {
                HttpResponseInput { status: 503, body: "unavailable".into(), ..Default::default() }
            }
        },
    )
    .unwrap();
    assert_eq!(pref_ok["title"], "Current");
    assert_eq!(
        seq_calls,
        vec![
            ("https://linux.do/u/alice.json".to_string(), false),
            ("https://linux.do/user-badges/alice.json?grouped=true".to_string(), true),
        ]
    );
}

#[test]
fn bdd_read_only_classification_bg_502_no_double_retry_timings_and_host_gen_serde() {
    use lindo_core::bridge::ExpectedSession;
    use lindo_core::discourse::is_read_only_op;

    // 1. Strict read-only op classification excludes mutating `fetch_*` endpoints
    assert!(is_read_only_op("fetch_topic_feed", &json!({})));
    assert!(is_read_only_op("search_community", &json!({})));
    assert!(!is_read_only_op("fetch_upload_short_urls", &json!({})));
    assert!(!is_read_only_op("fetch_topic_ai_summary", &json!({})));
    assert!(!is_read_only_op("fetch_topic_ai_summary", &json!({ "allowGenerate": true })));
    assert!(is_read_only_op("fetch_topic_ai_summary", &json!({ "allowGenerate": false })));

    // 2. Background fetch_topic_detail on HTTP 502 MUST NOT trigger secondary untracked retry
    let mut bg_detail_calls = 0;
    let bg_err = run_sans_io_script(
        "bdd_bg_502",
        "fetch_topic_detail",
        json!({ "topicId": 500, "trackVisit": true, "background": true, "retryTransientWithoutTrack": true }),
        |_| {
            bg_detail_calls += 1;
            HttpResponseInput { status: 502, body: "Bad Gateway".into(), ..Default::default() }
        },
    )
    .unwrap_err();
    assert_eq!(bg_err.status, 502);
    assert_eq!(bg_detail_calls, 1, "background topic detail 502 must never double traffic");

    // 3. send_topic_timings clamps to [100, 360_000], rejects HTML / unconfirmed target, and marks local deferrals
    let mut clamped_form = None;
    let ok_res = run_sans_io_script(
        "bdd_timings",
        "send_topic_timings",
        json!({
            "topicId": 99,
            "topicTimeMs": 5000,
            "includePresentHeader": false,
            "timings": { "1": 10, "2": 999_999 }
        }),
        |req| {
            assert!(!req.headers.contains_key("Discourse-Present"));
            clamped_form = req.form.clone();
            HttpResponseInput { status: 204, body: String::new(), target_dispatched: Some(true), ..Default::default() }
        },
    )
    .unwrap();
    assert_eq!(ok_res["ok"], true);
    assert_eq!(clamped_form.as_ref().unwrap().get("timings[1]").map(String::as_str), Some("100"));
    assert_eq!(clamped_form.as_ref().unwrap().get("timings[2]").map(String::as_str), Some("360000"));

    let html_res = run_sans_io_script(
        "bdd_timings",
        "send_topic_timings",
        json!({ "topicId": 99, "topicTimeMs": 1000, "timings": { "4": 1000 } }),
        |_| HttpResponseInput { status: 200, body: "<html>login</html>".into(), target_dispatched: Some(true), ..Default::default() },
    )
    .unwrap();
    assert_eq!(html_res["ok"], false);

    let csrf_only_res = run_sans_io_script(
        "bdd_timings",
        "send_topic_timings",
        json!({ "topicId": 99, "topicTimeMs": 1000, "timings": { "4": 1000 } }),
        |_| HttpResponseInput { status: 200, body: "{}".into(), target_dispatched: Some(false), ..Default::default() },
    )
    .unwrap();
    assert_eq!(csrf_only_res["ok"], false);
    assert_eq!(csrf_only_res["transientError"], true);

    let deferred_res = run_sans_io_script(
        "bdd_timings",
        "send_topic_timings",
        json!({ "topicId": 99, "topicTimeMs": 1000, "timings": { "4": 1000 } }),
        |_| HttpResponseInput { status: 0, body: "[BRIDGE_DIAG:silent_blocked_during_verify]".into(), ..Default::default() },
    )
    .unwrap();
    assert_eq!(deferred_res["locallyDeferred"], true);
    assert_eq!(deferred_res["transientError"], false);

    // 4. ExpectedSession accepts optional hostGeneration & keeps legacy generation backward compatibility
    let legacy: ExpectedSession = serde_json::from_value(json!({ "username": "alice", "generation": 5 })).unwrap();
    assert_eq!(legacy.generation, 5);
    assert_eq!(legacy.host_generation, None);
    let host_pinned: ExpectedSession = serde_json::from_value(json!({ "username": "alice", "hostGeneration": 12 })).unwrap();
    assert_eq!(host_pinned.generation, 0);
    assert_eq!(host_pinned.host_generation, Some(12));

    // 5. Deeply nested topic reply tree (>140 JSON levels, exceeding serde_json's default 128 limit)
    //    parses cleanly via `unbounded_depth` and caps output tree depth at 64.
    let mut deep_json = String::from(r#"{"id":71,"post_number":71,"username":"u71","cooked":"<p>leaf</p>","children":[]}"#);
    for idx in (1..=70).rev() {
        deep_json = format!(
            r#"{{"id":{idx},"post_number":{idx},"username":"u{idx}","cooked":"<p>n{idx}</p>","children":[{deep_json}]}}"#
        );
    }
    let tree_body = format!(r#"{{"topic":{{"id":42}},"roots":[{deep_json}]}}"#);
    let tree = run_sans_io_script(
        "bdd_nested_deep",
        "fetch_nested_topic_tree",
        json!({ "topicId": 42, "page": 0 }),
        |_| HttpResponseInput { status: 200, body: tree_body.clone(), ..Default::default() },
    )
    .expect("70-level nested reply tree (>140 JSON nesting) must parse without hitting serde_json 128 limit");
    let mut depth = 0usize;
    let mut cur = &tree["roots"][0];
    while let Some(next) = cur["children"].as_array().and_then(|a| a.first()) {
        depth += 1;
        cur = next;
    }
    assert_eq!(depth, 64, "output nested tree must be bounded cleanly at MAX_NESTED_NODE_DEPTH=64");

    // 6. Write 429 challenge preserves `is_challenge_429` and header-parsed `rate_limited_ms` even
    //    when transport sets `is_challenge_429=true` without `is_challenge=true`.
    let write_429 = run_sans_io_script(
        "bdd_write_429",
        "create_reply",
        json!({ "topicId": 100, "raw": "hello world" }),
        |_| HttpResponseInput {
            status: 429,
            body: String::new(),
            is_challenge: false,
            is_challenge_429: true,
            rate_limited_ms: Some(12_000),
            ..Default::default()
        },
    )
    .unwrap_err();
    assert_eq!(write_429.code, "rate_limited");
    assert!(write_429.is_challenge_429);
    assert_eq!(write_429.rate_limited_ms, Some(12_000));

    // 7. `fetch_topic_ai_summary` with `allowGenerate != false` is non-read-only, so transport
    //    failures surface non-retryable unconfirmed semantics (never silently triggering a 2nd POST).
    assert!(!lindo_core::discourse::is_read_only_op(
        "fetch_topic_ai_summary",
        &json!({ "topicId": 42, "allowGenerate": true })
    ));
    assert!(lindo_core::discourse::is_read_only_op(
        "fetch_topic_ai_summary",
        &json!({ "topicId": 42, "allowGenerate": false })
    ));
    let ai_err = lindo_core::discourse::types::DiscourseError::transport_error(
        "request timeout",
        true,
    );
    assert!(!ai_err.retryable);
    assert!(ai_err.message_zh.contains("暂未确认"));
}

#[test]
fn bdd_m2_typed_discourse_dtos_eliminate_raw_root_and_site_request_bypasses() {
    use lindo_core::discourse::types::HttpResponseInput;

    // 1. `fetch_current_session`: returns typed currentUser on 200 and authenticated=false on 404
    let sess_ok = run_sans_io_script(
        "bdd_m2",
        "fetch_current_session",
        json!({}),
        |req| {
            assert!(req.url.ends_with("/session/current.json"));
            assert!(req.is_background);
            HttpResponseInput {
                status: 200,
                body: json!({
                    "current_user": {
                        "id": 77,
                        "username": "alice",
                        "name": "Alice",
                        "avatar_template": "/user_avatar/linux.do/alice/{size}/1.png",
                        "trust_level": 3,
                        "can_use_templates": true,
                        "unread_notifications": 4,
                        "unread_private_messages": 1
                    }
                })
                .to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert_eq!(sess_ok["authenticated"], true);
    assert_eq!(sess_ok["currentUser"]["username"], "alice");
    assert_eq!(sess_ok["currentUser"]["unreadNotifications"], 4);

    let sess_404 = run_sans_io_script("bdd_m2", "fetch_current_session", json!({}), |_| {
        HttpResponseInput {
            status: 404,
            body: String::new(),
            ..Default::default()
        }
    })
    .unwrap();
    assert_eq!(sess_404["authenticated"], false);
    assert!(sess_404["currentUser"].is_null());

    // Ambiguous non-2xx (403/408) or malformed 200 payload MUST return Error (never false logout!)
    for bad_resp in [
        HttpResponseInput { status: 403, body: "forbidden".to_string(), ..Default::default() },
        HttpResponseInput { status: 408, body: String::new(), ..Default::default() },
        HttpResponseInput { status: 200, body: "<html>proxy error</html>".to_string(), ..Default::default() },
        HttpResponseInput { status: 200, body: json!({ "unexpected": true }).to_string(), ..Default::default() },
        HttpResponseInput { status: 200, body: json!({ "current_user": "malformed_string" }).to_string(), ..Default::default() },
    ] {
        let err = run_sans_io_script("bdd_m2", "fetch_current_session", json!({}), |_| bad_resp.clone())
            .expect_err("ambiguous session response must never emit authenticated=false");
        assert!(!err.is_unauthenticated);
    }
    // Explicit Discourse guest JSON (`{"current_user": null}`) cleanly reports authenticated=false
    let sess_guest = run_sans_io_script("bdd_m2", "fetch_current_session", json!({}), |_| {
        HttpResponseInput {
            status: 200,
            body: json!({ "current_user": null }).to_string(),
            ..Default::default()
        }
    })
    .unwrap();
    assert_eq!(sess_guest["authenticated"], false);
    assert!(sess_guest["currentUser"].is_null());

    // 2. `fetch_site_enabled_reactions`: parses preloaded HTML data-preloaded script & attribute
    let html_attr = r#"<html><body><div id="data-preloaded" data-preloaded="{&quot;siteSettings&quot;:&quot;{\&quot;discourse_reactions_reaction_for_like\&quot;:\&quot;heart\&quot;,\&quot;discourse_reactions_enabled_reactions\&quot;:\&quot;+1|laughing|heart|tieba_087\&quot;}&quot;}"></div></body></html>"#;
    let react_out = run_sans_io_script("bdd_m2", "fetch_site_enabled_reactions", json!({}), |_| {
        HttpResponseInput {
            status: 200,
            body: html_attr.to_string(),
            ..Default::default()
        }
    })
    .unwrap();
    assert_eq!(
        react_out["reactions"],
        json!(["heart", "+1", "laughing", "tieba_087"])
    );

    // 3. `fetch_direct_link_preview`: parses background /t/{id}/{floor}.json into typed preview
    let preview_out = run_sans_io_script(
        "bdd_m2",
        "fetch_direct_link_preview",
        json!({ "topicId": 555, "postNumber": 3 }),
        |req| {
            assert!(req.url.ends_with("/t/555/3.json"));
            assert!(req.is_background);
            HttpResponseInput {
                status: 200,
                body: json!({
                    "title": "Hello &amp; World",
                    "posts_count": 9,
                    "last_read_post_number": 2,
                    "post_stream": {
                        "posts": [
                            { "post_number": 3, "username": "bob", "cooked": "<p>Floor <b>three</b></p>", "like_count": 5 }
                        ]
                    }
                })
                .to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert_eq!(preview_out["preview"]["title"], "Hello & World");
    assert_eq!(preview_out["preview"]["postNumber"], 3);
    assert_eq!(preview_out["preview"]["likeCount"], 5);
    assert_eq!(preview_out["preview"]["visited"], true);

    // 4. `poll_message_bus`: sends POST with X-Silence-Logger + channels form and returns messages array
    // Must NEVER be classified as read-only (POST long-poll must not trigger read-only auto-retry)
    assert!(!lindo_core::discourse::is_read_only_op("poll_message_bus", &json!({})));
    let bus_out = run_sans_io_script(
        "bdd_m2",
        "poll_message_bus",
        json!({ "clientId": "abc123", "channels": { "/topic/555": 10 } }),
        |req| {
            assert_eq!(req.method, "POST");
            assert!(req.url.contains("/message-bus/abc123/poll?dlp=t"));
            assert!(req.is_background);
            assert_eq!(req.form.as_ref().unwrap().get("/topic/555").map(String::as_str), Some("10"));
            HttpResponseInput {
                status: 200,
                body: json!([{ "channel": "/topic/555", "message_id": 11, "data": { "type": "created" } }]).to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert_eq!(bus_out["messages"].as_array().unwrap().len(), 1);
    let bus_bad = run_sans_io_script(
        "bdd_m2",
        "poll_message_bus",
        json!({ "clientId": "abc123", "channels": { "/topic/555": 10 } }),
        |_| HttpResponseInput {
            status: 200,
            body: "<html>not-json</html>".to_string(),
            ..Default::default()
        },
    )
    .expect_err("malformed 200 MessageBus body must return error instead of silent empty array");
    assert_eq!(bus_bad.code, "invalid_payload");

    // 5. `fetch_nested_topic_tree`: handles flat fallback with typed meta + posts (no rawRoot!)
    let flat_tree = run_sans_io_script(
        "bdd_m2",
        "fetch_nested_topic_tree",
        json!({ "topicId": 777 }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "title": "Flat Topic",
                "posts_count": 2,
                "highest_post_number": 2,
                "last_read_post_number": 1,
                "valid_reactions": ["heart", "+1"],
                "post_stream": {
                    "stream": [101, 102],
                    "posts": [
                        { "id": 101, "post_number": 1, "username": "op", "cooked": "<p>OP</p>" },
                        { "id": 102, "post_number": 2, "username": "replier", "cooked": "<p>Reply</p>" }
                    ]
                }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(flat_tree["kind"], "flat");
    assert!(flat_tree.get("rawRoot").is_none());
    assert_eq!(flat_tree["meta"]["title"], "Flat Topic");
    assert_eq!(flat_tree["meta"]["lastReadPostNumber"], 1);
    assert_eq!(flat_tree["opPost"]["postNumber"], 1);
    assert_eq!(flat_tree["posts"].as_array().unwrap().len(), 1);
    assert_eq!(flat_tree["streamIds"], json!([101, 102]));

    // 6. `fetch_user_actions` & `fetch_user_bookmarks`: emit typed HTML/metadata fields without rawActions/rawBookmarks
    let actions = run_sans_io_script(
        "bdd_m2",
        "fetch_user_actions",
        json!({ "username": "alice", "filter": "5" }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "user_actions": [{
                    "topic_id": 12,
                    "post_number": 3,
                    "post_id": 345,
                    "title": "Topic 12",
                    "excerpt": "<p>Hello <b>world</b></p>",
                    "action_type": 5
                }]
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert!(actions.get("rawActions").is_none());
    assert_eq!(actions["items"][0]["excerptHtml"], "<p>Hello <b>world</b></p>");

    let bookmarks = run_sans_io_script(
        "bdd_m2",
        "fetch_user_bookmarks",
        json!({ "username": "alice" }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "user_bookmark_list": {
                    "bookmarks": [{
                        "id": 9,
                        "topic_id": 12,
                        "bookmarkable_id": 345,
                        "bookmarkable_type": "Post",
                        "linked_post_number": 4,
                        "title": "BM",
                        "fancy_title": "BM Fancy",
                        "updated_at": "2026-01-02T00:00:00Z",
                        "excerpt": "<em>note</em>"
                    }]
                }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert!(bookmarks.get("rawBookmarks").is_none());
    assert_eq!(bookmarks["bookmarks"][0]["updatedAt"], "2026-01-02T00:00:00Z");
    assert_eq!(bookmarks["bookmarks"][0]["linkedPostNumber"], 4);
    assert_eq!(bookmarks["bookmarks"][0]["excerptHtml"], "<em>note</em>");

    // 7. `fetch_chat_channels` & `fetch_chat_history`: emit typed DTOs cleanly
    let ch = run_sans_io_script("bdd_m2", "fetch_chat_channels", json!({}), |_| {
        HttpResponseInput {
            status: 200,
            body: json!({
                "direct_message_channels": [{
                    "id": 8,
                    "title": "",
                    "chatable": { "users": [{ "id": 1, "username": "me" }, { "id": 2, "username": "peer", "avatar_template": "/user_avatar/linux.do/peer/{size}/1.png" }] },
                    "current_user_membership": { "muted": false, "last_read_message_id": 50 },
                    "last_message": { "id": 55, "message": "hi there", "created_at": "2026-01-01T00:00:00Z" }
                }],
                "public_channels": [],
                "tracking": { "channel_tracking": { "8": { "unread_count": 2, "watched_threads_unread_count": 0 } } }
            })
            .to_string(),
            ..Default::default()
        }
    })
    .unwrap();
    assert_eq!(ch["directMessageChannels"][0]["id"], 8);
    assert_eq!(ch["channelTracking"]["8"]["unreadCount"], 2);

    let hist = run_sans_io_script(
        "bdd_m2",
        "fetch_chat_history",
        json!({ "channelId": 8 }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "messages": [
                    {
                        "id": 10,
                        "chat_channel_id": 8,
                        "message": "hello",
                        "created_at": "2026-01-01T00:00:00Z",
                        "user": { "username": "peer" },
                        "uploads": [
                            { "id": 1, "url": "你好世界测试.png", "original_filename": "utf8.png" },
                            { "id": 2, "url": "UPLOAD://abc123.png", "original_filename": "ok.png" }
                        ]
                    },
                    { "id": 11, "chat_channel_id": 8, "message": "deleted", "deleted_at": "2026-01-01T00:01:00Z", "user": { "username": "peer" } }
                ]
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(hist["messages"].as_array().unwrap().len(), 1);
    assert_eq!(hist["messages"][0]["author"], "peer");
    assert_eq!(
        hist["messages"][0]["attachments"][0]["url"],
        "https://linux.do/uploads/short-url/abc123.png"
    );

    // 8. `fetch_posts_by_ids`: missing `post_stream.posts` MUST fail with `invalid_payload`
    //    so callers never mistake malformed 200 JSON for deleted posts and drop valid stream IDs;
    //    explicit empty `post_stream.posts: []` still succeeds with empty list.
    let malformed_posts = run_sans_io_script(
        "bdd_m2",
        "fetch_posts_by_ids",
        json!({ "topicId": 875, "postIds": [2, 3] }),
        |_| HttpResponseInput {
            status: 200,
            body: r#"{"post_stream":{}}"#.to_string(),
            ..Default::default()
        },
    )
    .unwrap_err();
    assert_eq!(malformed_posts.code, "invalid_payload");

    let explicit_empty_posts = run_sans_io_script(
        "bdd_m2",
        "fetch_posts_by_ids",
        json!({ "topicId": 875, "postIds": [2, 3] }),
        |_| HttpResponseInput {
            status: 200,
            body: r#"{"post_stream":{"posts":[]}}"#.to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(explicit_empty_posts["posts"].as_array().unwrap().len(), 0);
}

#[test]
fn bdd_muted_category_new_feed_falls_back_to_created_order_and_quota_429_formats_hours() {
    // LD-199: Muted category `/c/market/10/l/new.json` returns empty on page 0 -> single fallback
    // to `/c/market/10.json?order=created` so muted categories like 跳蚤市场 never show empty.
    let mut urls = Vec::new();
    let feed = run_sans_io_script(
        "bdd_w2b",
        "fetch_topic_feed",
        json!({ "sort": "new", "categoryId": 10, "categorySlug": "market", "page": 0 }),
        |req| {
            urls.push(req.url.clone());
            if req.url.contains("/l/new.json") {
                HttpResponseInput {
                    status: 200,
                    body: r#"{"topic_list":{"topics":[]}}"#.to_string(),
                    ..Default::default()
                }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "topic_list": {
                            "topics": [{
                                "id": 9001,
                                "title": "Muted market newest topic",
                                "slug": "muted-market-newest-topic",
                                "posts_count": 1,
                                "reply_count": 0,
                                "views": 12,
                                "like_count": 0,
                                "category_id": 10,
                                "created_at": "2026-12-25T01:00:00Z",
                                "last_posted_at": "2026-12-25T01:00:00Z",
                                "posters": [{ "user_id": 1, "description": "Original Poster" }]
                            }]
                        },
                        "users": [{ "id": 1, "username": "seller", "avatar_template": "/a.png" }]
                    })
                    .to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(urls.len(), 2);
    assert!(urls[0].contains("/c/market/10/l/new.json"));
    assert!(urls[1].contains("/c/market/10.json"));
    assert!(urls[1].contains("order=created"));
    assert_eq!(feed["mutedCategoryNewFallback"], true);
    assert_eq!(feed["topics"].as_array().unwrap().len(), 1);
    assert_eq!(feed["topics"][0]["id"], 9001);

    // LD-206: Multi-hour community action quota 429 (`Retry-After: 60998`) formats cleanly as
    // hours & minutes instead of raw 60998s or Cloudflare challenge text.
    let quota_msg = lindo_core::discourse::types::format_rate_limit_wait_zh(60_998_000, false);
    assert!(quota_msg.contains("16 小时 56 分钟"), "unexpected quota msg: {quota_msg}");
    assert!(quota_msg.contains("社区每日限额"), "unexpected quota msg: {quota_msg}");
    let cf_msg = lindo_core::discourse::types::format_rate_limit_wait_zh(45_000, true);
    assert!(cf_msg.contains("45 秒"), "unexpected cf msg: {cf_msg}");
}

#[test]
fn bdd_official_discourse_related_priority_floor_jump_include_suggested_unpinned_and_category_latest() {
    let scope = "bdd_official_align";

    // 1. Floor jump (`/t/700/18.json`) passes `include_suggested=true` on foreground opens,
    // prioritizes `related_topics` ("相关性") over random `suggested_topics` ("推荐"), and exposes both arrays.
    let mut seen_detail_url = String::new();
    let detail = run_sans_io_script(
        scope,
        "fetch_topic_detail",
        json!({ "topicId": 700, "targetPostNumber": 18, "trackVisit": true, "background": false }),
        |req| {
            seen_detail_url = req.url.clone();
            HttpResponseInput {
                status: 200,
                body: json!({
                    "id": 700,
                    "title": "Rust ECH Anycast",
                    "slug": "rust-ech-anycast",
                    "posts_count": 20,
                    "highest_post_number": 20,
                    "category_id": 4,
                    "users": [
                        { "id": 11, "username": "ai_rel", "avatar_template": "/rel.png" },
                        { "id": 22, "username": "rand_sug", "avatar_template": "/sug.png" }
                    ],
                    "related_topics": [{
                        "id": 701,
                        "title": "Cloudflare ECH 同出口技术解析",
                        "slug": "cf-ech",
                        "category_id": 4,
                        "posts_count": 6,
                        "posters": [{ "user_id": 11, "description": "Original Poster" }]
                    }],
                    "suggested_topics": [{
                        "id": 899,
                        "title": "今天中午吃什么",
                        "slug": "lunch",
                        "category_id": 11,
                        "posts_count": 30,
                        "posters": [{ "user_id": 22, "description": "Original Poster" }]
                    }],
                    "post_stream": {
                        "stream": [1801],
                        "posts": [{
                            "id": 1801,
                            "post_number": 18,
                            "username": "author",
                            "cooked": "<p>floor 18</p>",
                            "created_at": "2027-01-01T00:00:00Z"
                        }]
                    }
                })
                .to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert!(
        seen_detail_url.contains("/t/700/18.json")
            && seen_detail_url.contains("track_visit=true")
            && seen_detail_url.contains("include_suggested=true"),
        "unexpected floor jump detail url: {seen_detail_url}"
    );
    assert_eq!(detail["suggestedTopics"][0]["id"], 701, "primary suggestedTopics must prioritize AI related_topics");
    assert_eq!(detail["relatedTopics"][0]["id"], 701);
    assert_eq!(detail["recommendedTopics"][0]["id"], 899);

    // 2. Category `latest` uses explicit `/c/{slug}/{cid}/l/latest.json`, `maxPosts` maps to `max_posts=1`,
    // and already-read auto-unpinned announcements (`pinned: true, unpinned: true`) resolve to `pinned = false`.
    let mut seen_feed_url = String::new();
    let feed = run_sans_io_script(
        scope,
        "fetch_topic_feed",
        json!({ "sort": "latest", "categoryId": 4, "categorySlug": "develop", "maxPosts": 1, "page": 0 }),
        |req| {
            seen_feed_url = req.url.clone();
            HttpResponseInput {
                status: 200,
                body: json!({
                    "users": [{ "id": 1, "username": "admin", "avatar_template": "/a.png" }],
                    "topic_list": {
                        "topics": [
                            {
                                "id": 100,
                                "title": "已读自动解置顶的旧公告",
                                "slug": "old-pinned",
                                "pinned": true,
                                "pinned_globally": true,
                                "unpinned": true,
                                "posts_count": 1,
                                "posters": [{ "user_id": 1, "description": "Original Poster" }]
                            },
                            {
                                "id": 101,
                                "title": "未读仍置顶的新公告",
                                "slug": "active-pinned",
                                "pinned": true,
                                "unpinned": false,
                                "posts_count": 1,
                                "posters": [{ "user_id": 1, "description": "Original Poster" }]
                            }
                        ]
                    }
                })
                .to_string(),
                ..Default::default()
            }
        },
    )
    .unwrap();
    assert_eq!(
        seen_feed_url,
        "https://linux.do/c/develop/4/l/latest.json?no_definitions=true&max_posts=1"
    );
    assert_eq!(feed["topics"][0]["pinned"], false, "unpinned=true must clear pinned flag");
    assert_eq!(feed["topics"][1]["pinned"], true);
}

#[test]
fn bdd_header_only_retry_after_429_formats_daily_quota_hours_through_step_discourse_op() {
    use std::collections::BTreeMap;

    // Given + When: Discourse returns HTTP 429 on `save_bookmark` with ONLY HTTP `Retry-After: 60998`
    // header and an empty body (no JSON `wait_seconds`).
    let mut headers = BTreeMap::new();
    headers.insert("Retry-After".to_string(), "60998".to_string());
    let err = run_sans_io_script(
        "bdd_p8_quota",
        "save_bookmark",
        json!({ "bookmarkableId": 4242, "bookmarkableType": "Post" }),
        |_| HttpResponseInput {
            status: 429,
            body: String::new(),
            headers: headers.clone(),
            is_challenge: false,
            ..Default::default()
        },
    )
    .expect_err("header-only 429 must return structured DiscourseError");

    // Then: core canonically formats hours/minutes & community daily quota text for ALL 4 platforms
    assert_eq!(err.code, "rate_limited");
    assert_eq!(err.status, 429);
    assert!(!err.is_challenge);
    assert!(!err.is_challenge_429);
    assert_eq!(err.rate_limited_ms, Some(60_998_000));
    assert!(
        err.message_zh.contains("16 小时 56 分钟"),
        "header-only 429 must format hours/minutes in core: {}",
        err.message_zh
    );
    assert!(
        err.message_zh.contains("社区每日限额"),
        "header-only 429 must distinguish community daily quota from CF: {}",
        err.message_zh
    );

    // When: HTTP 429 carries `cf-mitigated: challenge` + Retry-After: 45
    let mut cf_headers = BTreeMap::new();
    cf_headers.insert("Retry-After".to_string(), "45".to_string());
    let cf_err = run_sans_io_script(
        "bdd_p8_quota",
        "save_bookmark",
        json!({ "bookmarkableId": 4242, "bookmarkableType": "Post" }),
        |_| HttpResponseInput {
            status: 429,
            body: "<html>Just a moment</html>".to_string(),
            headers: cf_headers.clone(),
            is_challenge: true,
            is_challenge_429: true,
            ..Default::default()
        },
    )
    .expect_err("challenge-429 must return structured DiscourseError");
    assert_eq!(cf_err.code, "rate_limited");
    assert!(cf_err.is_challenge_429);
    assert_eq!(cf_err.rate_limited_ms, Some(45_000));
    assert!(
        cf_err.message_zh.contains("45 秒"),
        "challenge 429 with Retry-After must preserve seconds copy: {}",
        cf_err.message_zh
    );
}

#[test]
fn bdd_post_challenge_404_close_followed_by_non_cf_403_distinguishes_forbidden_vs_unauthenticated() {
    use lindo_core::domains::verify_routing::{VerifyMainFrameAction, VerifySessionStateMachine};

    // Given: /challenge passes Turnstile and reaches Discourse origin 404 -> settles in place
    let mut sm = VerifySessionStateMachine::new(
        "https://linux.do/challenge",
        false,
        true,
        Some("cf_old".to_string()),
    );
    assert_eq!(
        sm.step_main_frame_status(Some(403), true, true, false, true),
        VerifyMainFrameAction::ContinuePolling
    );
    assert_eq!(
        sm.step_main_frame_status(Some(404), false, true, true, true),
        VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace
    );

    // When: immediately after verify closes, `fetch_private_messages` gets a non-CF 403 `invalid_access`
    let forbidden = run_sans_io_script(
        "bdd_p5_403",
        "fetch_private_messages",
        json!({ "username": "alice", "box": "inbox", "page": 0 }),
        |_| HttpResponseInput {
            status: 403,
            body: r#"{"errors":["You are not permitted to view the requested resource."],"error_type":"invalid_access"}"#.to_string(),
            is_challenge: false,
            is_unauthenticated: false,
            ..Default::default()
        },
    )
    .expect_err("non-CF 403 invalid_access must return forbidden");
    assert_eq!(forbidden.code, "forbidden");
    assert!(!forbidden.is_challenge);
    assert!(!forbidden.is_unauthenticated);

    // When: the non-CF 403 carries `not_logged_in` (unauthenticated)
    let unauth = run_sans_io_script(
        "bdd_p5_403",
        "fetch_private_messages",
        json!({ "username": "alice", "box": "inbox", "page": 0 }),
        |_| HttpResponseInput {
            status: 403,
            body: r#"{"errors":["You need to be logged in to do that."],"error_type":"not_logged_in"}"#.to_string(),
            is_challenge: false,
            is_unauthenticated: true,
            ..Default::default()
        },
    )
    .expect_err("non-CF 403 not_logged_in must return unauthenticated");
    assert_eq!(unauth.code, "unauthenticated");
    assert!(!unauth.is_challenge);
    assert!(unauth.is_unauthenticated);
}

#[test]
fn bdd_public_user_profile_exposes_suspension_permanent_ban_silence_and_hidden_profile_fields() {
    let scope = "bdd_suspended_profile";
    let banned = run_sans_io_script(
        scope,
        "fetch_public_user_profile",
        json!({ "username": "banned_actor", "includeSummary": false }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "user": {
                    "id": 9901,
                    "username": "banned_actor",
                    "name": "Banned User",
                    "avatar_template": "/user_avatar/linux.do/banned_actor/{size}/1_2.png",
                    "trust_level": 1,
                    "suspended_at": "2026-12-30T10:00:00.000Z",
                    "suspended_till": "3026-12-30T10:00:00.000Z",
                    "suspend_reason": "违反社区规定：批量刷帖滥用",
                    "profile_hidden": true,
                    "can_follow": true,
                    "can_chat_user": true
                }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(banned["isSuspended"], true);
    assert_eq!(banned["isPermanentlySuspended"], true);
    assert_eq!(banned["suspendReason"], "违反社区规定：批量刷帖滥用");
    assert_eq!(banned["profileHidden"], true);
    assert_eq!(banned["canFollow"], false, "suspended accounts must disable follow CTA");
    assert_eq!(banned["canChatUser"], false, "suspended accounts must disable chat CTA");

    let active_silence_till = (chrono::Utc::now() + chrono::Duration::days(30)).to_rfc3339();
    let silenced = run_sans_io_script(
        scope,
        "fetch_public_user_profile",
        json!({ "username": "muted_actor", "includeSummary": false }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "user": {
                    "id": 9902,
                    "username": "muted_actor",
                    "avatar_template": "/a.png",
                    "silenced_till": active_silence_till,
                    "silence_reason": "临时禁言处理"
                }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(silenced["isSuspended"], false);
    assert_eq!(silenced["isSilenced"], true);
    assert_eq!(silenced["isPermanentlySilenced"], false);
    assert_eq!(silenced["silenceReason"], "临时禁言处理");

    let expired_ban_till = (chrono::Utc::now() - chrono::Duration::days(30)).to_rfc3339();
    let naive_future_date = (chrono::Utc::now() + chrono::Duration::days(15))
        .format("%Y-%m-%d")
        .to_string();
    let expired_and_naive = run_sans_io_script(
        scope,
        "fetch_public_user_profile",
        json!({ "username": "recovered_actor", "includeSummary": false }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "user": {
                    "id": 9903,
                    "username": "recovered_actor",
                    "avatar_template": "/a.png",
                    "suspended_till": expired_ban_till,
                    "silenced_till": naive_future_date,
                    "can_follow": true,
                    "can_chat_user": true
                }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(expired_and_naive["isSuspended"], false);
    assert_eq!(expired_and_naive["isPermanentlySuspended"], false);
    assert_eq!(expired_and_naive["canFollow"], true);
    assert_eq!(expired_and_naive["canChatUser"], true);
    assert_eq!(expired_and_naive["isSilenced"], true);

    let multibyte_malformed = run_sans_io_script(
        scope,
        "fetch_public_user_profile",
        json!({ "username": "multibyte_actor", "includeSummary": false }),
        |_| HttpResponseInput {
            status: 200,
            body: json!({
                "user": {
                    "id": 9904,
                    "username": "multibyte_actor",
                    "avatar_template": "/a.png",
                    "suspended_till": "永久封禁"
                }
            })
            .to_string(),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(multibyte_malformed["isSuspended"], false);
}

#[test]
fn bdd_search_community_supports_latest_topic_and_read_sort_orders() {
    let scope = "bdd_search_orders";
    for (order_key, expected_token) in [
        ("latest_topic", "order%3Alatest_topic"),
        ("read", "order%3Aread"),
    ] {
        let mut captured_url = String::new();
        let out = run_sans_io_script(
            scope,
            "search_community",
            json!({
                "query": "Claude",
                "order": order_key,
                "page": 1,
                "includeInlineUsers": false,
            }),
            |req| {
                captured_url = req.url.clone();
                HttpResponseInput {
                    status: 200,
                    body: json!({
                        "posts": [
                            {
                                "id": 501,
                                "topic_id": 1001,
                                "post_number": 1,
                                "username": "alice",
                                "avatar_template": "/a/{size}.png",
                                "blurb": "first matched topic",
                                "created_at": "2027-01-01T12:00:00Z",
                                "like_count": 5
                            },
                            {
                                "id": 502,
                                "topic_id": 1002,
                                "post_number": 1,
                                "username": "bob",
                                "avatar_template": "/b/{size}.png",
                                "blurb": "second matched topic",
                                "created_at": "2027-01-01T10:00:00Z",
                                "like_count": 2
                            }
                        ],
                        "topics": [
                            { "id": 1001, "title": "First Topic", "posts_count": 8, "last_read_post_number": 3 },
                            { "id": 1002, "title": "Second Topic", "posts_count": 2, "last_read_post_number": 1 }
                        ],
                        "grouped_search_result": { "more_full_page_results": true }
                    })
                    .to_string(),
                    ..Default::default()
                }
            },
        )
        .unwrap();
        assert!(
            captured_url.contains(expected_token),
            "search URL should include {expected_token}, got {captured_url}"
        );
        let posts = out["posts"].as_array().expect("posts array");
        assert_eq!(posts.len(), 2);
        assert_eq!(posts[0]["topicId"], 1001);
        assert_eq!(posts[0]["visited"], true);
        assert_eq!(posts[1]["topicId"], 1002);
        assert_eq!(out["hasMore"], true);
    }
}
