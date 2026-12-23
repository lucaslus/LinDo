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

    // send_topic_timings keeps background + Discourse-Present + X-SILENCE-LOGGER headers
    let mut captured_req: Option<HttpRequestSpec> = None;
    let timing_res = run_sans_io_script(
        "bdd_connect",
        "send_topic_timings",
        json!({ "topicId": 1234, "topicTimeMs": 5000, "timings": { "1": 3000, "2": 2000 } }),
        |req| {
            captured_req = Some(req.clone());
            HttpResponseInput { status: 200, body: "{}".into(), ..Default::default() }
        },
    )
    .unwrap();
    assert_eq!(timing_res["ok"], true);
    let req = captured_req.unwrap();
    assert!(req.is_background);
    assert_eq!(req.headers.get("X-SILENCE-LOGGER").map(String::as_str), Some("true"));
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

    // Search filter injection is rejected
    let injected = run_sans_io_script(
        "bdd_pure",
        "build_custom_range_query",
        json!({
            "afterDate": "2026-06-01",
            "beforeDate": "2026-06-15",
            "categorySlug": "dev status:open"
        }),
        |_| unreachable!(),
    );
    assert!(injected.is_err());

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
    assert_eq!(small["label"], "关闭了该话题");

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

    // update_topic_metadata: omitted tags must NOT wipe tags; explicit empty tags: [] sends tags=""
    let mut captured_omit = None;
    run_sans_io_script(
        scope,
        "update_topic_metadata",
        json!({ "topicId": 12, "title": "Renamed Title" }),
        |req| {
            captured_omit = req.form.clone();
            HttpResponseInput { status: 200, body: "{}".into(), ..Default::default() }
        },
    )
    .unwrap();
    assert!(!captured_omit.as_ref().unwrap().contains_key("tags"));
    assert!(!captured_omit.as_ref().unwrap().contains_key("tags[0]"));

    let mut captured_clear = None;
    run_sans_io_script(
        scope,
        "update_topic_metadata",
        json!({ "topicId": 12, "title": "Renamed Title", "tags": [] }),
        |req| {
            captured_clear = req.form.clone();
            HttpResponseInput { status: 200, body: "{}".into(), ..Default::default() }
        },
    )
    .unwrap();
    assert_eq!(captured_clear.as_ref().unwrap().get("tags").map(String::as_str), Some(""));
    assert!(!captured_clear.as_ref().unwrap().contains_key("tags[0]"));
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

    // 1. Authenticated follow list uses 1-RTT HttpBatch and does NOT misattribute target's `following` field
    let mut batch_urls = Vec::new();
    let follow_res = run_sans_io_script(
        scope,
        "fetch_user_follow_list",
        json!({ "username": "bob", "followers": false, "myUsername": "alice" }),
        |req| {
            batch_urls.push(req.url.clone());
            if req.url.contains("/u/bob/follow/following.json") {
                HttpResponseInput {
                    status: 200,
                    body: json!([
                        { "id": 1, "username": "carol", "following": true },
                        { "id": 2, "username": "dave", "following": true }
                    ])
                    .to_string(),
                    ..Default::default()
                }
            } else {
                HttpResponseInput {
                    status: 200,
                    body: json!([{ "id": 1, "username": "carol" }]).to_string(),
                    ..Default::default()
                }
            }
        },
    )
    .unwrap();
    assert_eq!(batch_urls.len(), 2);
    assert_eq!(follow_res["users"][0]["isFollowing"], true);
    assert_eq!(follow_res["users"][1]["isFollowing"], false);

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
