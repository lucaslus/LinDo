    use super::*;
    use crate::bridge::{
        ChallengeLoopHintPayload, LOOP_HINT_ENV_DIRECT, LOOP_HINT_ENV_FAKE_IP,
        LOOP_HINT_ENV_SYSTEM_PROXY, LOOP_HINT_ENV_TUN,
    };

    #[test]
    fn ffi_sync_qr_login_roundtrip_matches_v2_contract() {
        let cmd_enc = CString::new("encode_qr_login_uri").unwrap();
        let args_enc = CString::new(
            json!({
                "apiKey": "ak_live_123",
                "otp": "otp_xyz",
                "username": "lucas",
                "expiresAtEpochMs": 4_102_444_800_000u64
            })
            .to_string(),
        )
        .unwrap();
        let raw_ptr = lindo_core_call_sync(cmd_enc.as_ptr(), args_enc.as_ptr());
        assert!(!raw_ptr.is_null());
        let encoded_resp: Value =
            serde_json::from_str(unsafe { CStr::from_ptr(raw_ptr) }.to_str().unwrap()).unwrap();
        unsafe { lindo_core_free_string(raw_ptr) };
        unsafe { lindo_core_free_string(ptr::null_mut()) };

        assert_eq!(encoded_resp["ok"], true);
        let uri = encoded_resp["value"].as_str().unwrap();
        assert!(uri.starts_with("lindo://qr-login?v=2&"));

        let cmd_parse = CString::new("parse_qr_login_uri").unwrap();
        let args_parse = CString::new(json!({ "uri": uri, "nowMs": 1_765_900_000_000u64 }).to_string()).unwrap();
        let parse_ptr = lindo_core_call_sync(cmd_parse.as_ptr(), args_parse.as_ptr());
        let parsed_resp: Value =
            serde_json::from_str(unsafe { CStr::from_ptr(parse_ptr) }.to_str().unwrap()).unwrap();
        unsafe { lindo_core_free_string(parse_ptr) };

        assert_eq!(parsed_resp["ok"], true);
        assert_eq!(parsed_resp["value"]["username"], "lucas");
        assert_eq!(parsed_resp["value"]["apiKey"], "ak_live_123");
        assert_eq!(parsed_resp["value"]["otp"], "otp_xyz");
    }

    #[test]
    fn partial_preferences_patch_preserves_unspecified_fields() {
        let mut base = UserPreferences::default();
        base.compact_feed = false;
        base.reader_font_step = 2;
        base.discover_section_order = vec![
            "ecosystem".into(),
            "categories".into(),
            "tags".into(),
            "hot-topics".into(),
        ];
        let merged = merge_preferences_patch(
            &base,
            json!({
                "appearance": "light",
                "themeOption": "GEEK_BLUE"
            }),
        )
        .unwrap();
        assert_eq!(merged.appearance, "light");
        assert_eq!(merged.theme_option, "GEEK_BLUE");
        assert!(!merged.compact_feed);
        assert_eq!(merged.reader_font_step, 2);
        assert_eq!(merged.discover_section_order[0], "ecosystem");
    }

    #[test]
    fn export_cross_language_swift_contract_fixtures() {
        use crate::bridge::SiteHttpResponse;
        use crate::ech_desktop::EchDesktopSnapshot;

        let profile = UserProfile {
            user_id: 42,
            username: "alice".into(),
            display_name: "Alice Wonderland".into(),
            avatar_template: "/user_avatar/linux.do/alice/{size}/1.png".into(),
            animated_avatar: None,
            trust_level: 3,
            user_title: Some("活跃会员".into()),
            can_use_templates: Some(true),
            admin: false,
            moderator: true,
        };
        let draft = LocalDraftRecord {
            key: "new_topic".into(),
            action: "createTopic".into(),
            topic_id: None,
            post_id: None,
            reply_to_post_number: None,
            category_id: Some(4),
            title: "Rust 跨端核心测试草稿".into(),
            raw: "这是草稿正文内容".into(),
            tags: vec!["rust".into(), "ios".into()],
            sequence: 3,
            updated_at: 1_765_950_000_000,
        };
        let mut persisted = PersistedState::default();
        persisted.current_user = Some(profile.clone());
        persisted.unread_notifications = 5;
        persisted.read_floors.insert("1024".into(), 18);
        persisted.drafts.insert(draft.key.clone(), draft);
        let boot_state = FfiBootstrapState::from(&persisted);

        let bundle = json!({
            "bootstrap": {
                "isAuthorized": true,
                "sessionGeneration": 7u64,
                "recentBrowserLoginMs": 0u64,
                "state": boot_state,
                "platform": "ios",
            },
            "responses": {
                "ok200": SiteHttpResponse {
                    status: 200,
                    body: "{\"topic_list\":{\"topics\":[]}}".into(),
                    is_challenge: false,
                    is_unauthenticated: false,
                    rate_limited_ms: None,
                    diag: None,
                },
                "unauth401": SiteHttpResponse {
                    status: 401,
                    body: "{\"errors\":[\"not logged in\"]}".into(),
                    is_challenge: false,
                    is_unauthenticated: true,
                    rate_limited_ms: None,
                    diag: None,
                },
                "rateLimit429": SiteHttpResponse {
                    status: 429,
                    body: "{\"extras\":{\"wait_seconds\":12}}".into(),
                    is_challenge: false,
                    is_unauthenticated: false,
                    rate_limited_ms: Some(12_000),
                    diag: None,
                },
                "challenge403": SiteHttpResponse {
                    status: 403,
                    body: "<html>Just a moment...</html>".into(),
                    is_challenge: true,
                    is_unauthenticated: false,
                    rate_limited_ms: None,
                    diag: None,
                },
            },
            "echSnapshot": EchDesktopSnapshot {
                supported: true,
                active: true,
                mode: "smart_auto".into(),
                listen_port: 18443,
                sticky_ip: "104.26.10.2".into(),
                proxy_or_vpn_active: false,
                tun_active: false,
                upstream_fake_ip: false,
                http_proxy: String::new(),
                route_iface: "en0".into(),
                vpn_yielded: false,
                last_bind_errno: 0,
                ech_handshake_count: 3,
                last_ech_accepted: true,
                status_subtitle: "智能 ECH 已激活".into(),
                diag_line: "mode=smart_auto ech=true".into(),
            },
            "events": {
                "verifyPill": { "visible": true, "round": 2u64, "stage": "recovering" },
                "challengeLoopShow": ChallengeLoopHintPayload::new(
                    true,
                    LOOP_HINT_ENV_SYSTEM_PROXY,
                    "smart_auto",
                ),
                "challengeLoopTun": ChallengeLoopHintPayload::new(
                    true,
                    LOOP_HINT_ENV_TUN,
                    "smart_auto",
                ),
                "challengeLoopFakeIp": ChallengeLoopHintPayload::new(
                    true,
                    LOOP_HINT_ENV_FAKE_IP,
                    "smart_auto",
                ),
                "challengeLoopDirect": ChallengeLoopHintPayload::new(
                    true,
                    LOOP_HINT_ENV_DIRECT,
                    "smart_auto",
                ),
                "challengeLoopHide": ChallengeLoopHintPayload::new(
                    false,
                    LOOP_HINT_ENV_DIRECT,
                    "smart_auto",
                ),
                "sessionLoginHint": { "username": "alice", "needed": true },
            }
        });

        assert_eq!(bundle["responses"]["ok200"]["isUnauthenticated"], false);
        assert_eq!(bundle["responses"]["unauth401"]["isUnauthenticated"], true);
        assert_eq!(bundle["responses"]["rateLimit429"]["rateLimitedMs"], 12_000);
        assert_eq!(bundle["responses"]["challenge403"]["isChallenge"], true);
        assert_eq!(
            bundle["bootstrap"]["state"]["currentUser"]["displayName"],
            "Alice Wonderland"
        );

        if let Ok(out_path) = std::env::var("LINDO_SWIFT_CONTRACT_FIXTURE_OUT") {
            if !out_path.trim().is_empty() {
                std::fs::write(out_path, serde_json::to_string_pretty(&bundle).unwrap()).unwrap();
            }
        }
    }

    struct DummyTestHost;
    impl CoreHostBackend for DummyTestHost {
        fn emit_json(&self, _event: &str, _payload: Value) {}
        fn open_external_url(&self, _url: &str) -> Result<(), String> {
            Ok(())
        }
        fn is_main_window_visible(&self) -> bool {
            true
        }
        fn app_version(&self) -> Option<String> {
            Some("1.1.66-beta.1".to_string())
        }
        fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
            None
        }
    }

    fn make_test_user(id: i64, username: &str) -> UserProfile {
        UserProfile {
            user_id: id,
            username: username.to_string(),
            display_name: username.to_string(),
            avatar_template: String::new(),
            animated_avatar: None,
            trust_level: 2,
            user_title: None,
            can_use_templates: None,
            admin: false,
            moderator: false,
        }
    }

    #[tokio::test]
    async fn ffi_draft_and_badge_commands_enforce_session_ownership_sequence_and_disk_errors() {
        use crate::legacy::{apply_switch_saved_account_state, SavedAccountEntry};

        let dir = std::env::temp_dir().join(format!(
            "lindo_ffi_draft_isolation_{}",
            uuid::Uuid::new_v4().simple()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let state_path = dir.join("tauri_state.json");
        let host = CoreHostHandle::from_arc(Arc::new(DummyTestHost));

        let mut initial = PersistedState::default();
        initial.current_user = Some(make_test_user(101, "alice"));
        initial.raw_cookies = "_t=alice_tok".into();
        initial.unread_notifications = 7;
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(101, "alice"),
            cookies: "_t=alice_tok".into(),
            needs_login: false,
            unread_notifications: 7,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(202, "bob"),
            cookies: "_t=bob_tok".into(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });

        let engine = BridgeEngine::new(initial);
        let alice_gen = engine.current_session_generation();

        // 1. Alice saves v1 draft on real disk
        let save_v1 = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "Alice v1",
                    "sequence": 1,
                    "updatedAt": 1000
                }
            }),
            &state_path,
        )
        .await
        .expect("Alice v1 save succeeds");
        assert_eq!(save_v1["saved"], true);
        assert_eq!(save_v1["sequence"], 1);

        // 2. R2-03: Block `.json.tmp` with a directory -> save v2 and delete MUST fail and keep v1 in memory & disk!
        let tmp_blocker = state_path.with_extension("json.tmp");
        std::fs::create_dir_all(&tmp_blocker).unwrap();
        let blocked_save = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "Alice v2 disk fail",
                    "sequence": 2,
                    "updatedAt": 2000
                }
            }),
            &state_path,
        )
        .await;
        assert!(blocked_save.is_err(), "disk write failure must return Err over FFI");
        assert_eq!(
            engine.state.lock().unwrap().drafts["topic_42_reply_3"].raw,
            "Alice v1",
            "in-memory state must roll back when disk write fails"
        );
        let blocked_del = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "delete_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen }
            }),
            &state_path,
        )
        .await;
        assert!(blocked_del.is_err(), "disk delete failure must return Err over FFI");
        let disk_after_fault: PersistedState =
            serde_json::from_str(&std::fs::read_to_string(&state_path).unwrap()).unwrap();
        assert_eq!(disk_after_fault.drafts["topic_42_reply_3"].raw, "Alice v1");
        std::fs::remove_dir_all(&tmp_blocker).unwrap();

        // 3. R2-02: Monotonic sequence & versioned delete (`maxSequence`)
        let save_v3 = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "Alice newer v3",
                    "sequence": 3,
                    "updatedAt": 3000
                }
            }),
            &state_path,
        )
        .await
        .unwrap();
        assert_eq!(save_v3["sequence"], 3);

        // Out-of-order late save with sequence=2 must NOT overwrite sequence=3
        let stale_save = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "Alice late v2",
                    "sequence": 2,
                    "updatedAt": 2500
                }
            }),
            &state_path,
        )
        .await
        .unwrap();
        assert_eq!(stale_save["stale"], true);
        assert_eq!(
            engine.state.lock().unwrap().drafts["topic_42_reply_3"].raw,
            "Alice newer v3"
        );

        // Late publish receipt for sequence=1 must NOT delete sequence=3!
        let guarded_del = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "delete_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "maxSequence": 1,
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen }
            }),
            &state_path,
        )
        .await
        .unwrap();
        assert_eq!(guarded_del["deleted"], false);
        assert_eq!(guarded_del["keptNewerSequence"], 3);
        assert!(engine.state.lock().unwrap().drafts.contains_key("topic_42_reply_3"));

        // 4. R2-01 & R2-07: Switch to Bob, then send late Alice save/delete/badge commands -> ALL rejected!
        {
            let mut st = engine.state.lock().unwrap();
            assert!(apply_switch_saved_account_state(&mut st, "bob").is_some());
            try_save_state_to_path(&st, &state_path).unwrap();
        }
        let bob_boot = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "bootstrap_state",
            json!({}),
            &state_path,
        )
        .await
        .unwrap();
        assert_eq!(bob_boot["state"]["currentUser"]["username"], "bob");
        assert_eq!(
            bob_boot["state"]["unreadNotifications"], 0,
            "Bob must not inherit Alice's unread=7"
        );

        let cross_acct_save = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "save_local_draft",
            json!({
                "key": "topic_42_reply_3",
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen },
                "draft": {
                    "key": "topic_42_reply_3",
                    "action": "reply",
                    "topicId": 42,
                    "replyToPostNumber": 3,
                    "title": "",
                    "raw": "private Alice leaked!",
                    "sequence": 9,
                    "updatedAt": 9000
                }
            }),
            &state_path,
        )
        .await;
        assert!(cross_acct_save.is_err(), "Alice's delayed draft save must be rejected when Bob is active");

        let cross_acct_badge = dispatch_ffi_command_with_state_path(
            &host,
            &engine,
            "set_unread_badge",
            json!({
                "count": 99,
                "expectedGeneration": alice_gen,
                "expectedSession": { "username": "alice", "generation": alice_gen }
            }),
            &state_path,
        )
        .await;
        assert!(cross_acct_badge.is_err(), "Alice's delayed unread badge update must be rejected for Bob");

        let disk_bob: PersistedState =
            serde_json::from_str(&std::fs::read_to_string(&state_path).unwrap()).unwrap();
        assert_eq!(disk_bob.current_user.as_ref().unwrap().username, "bob");
        assert!(disk_bob.drafts.is_empty(), "Bob's disk drafts must stay completely clean");
        assert_eq!(disk_bob.unread_notifications, 0);

        let _ = std::fs::remove_dir_all(&dir);
    }

    struct RecordingTestHost {
        events: std::sync::Mutex<Vec<(String, Value)>>,
    }

    impl RecordingTestHost {
        fn new() -> Self {
            Self {
                events: std::sync::Mutex::new(Vec::new()),
            }
        }
        fn count_event(&self, name: &str) -> usize {
            self.events
                .lock()
                .unwrap()
                .iter()
                .filter(|(e, _)| e == name)
                .count()
        }
    }

    impl CoreHostBackend for RecordingTestHost {
        fn emit_json(&self, event: &str, payload: Value) {
            self.events
                .lock()
                .unwrap()
                .push((event.to_string(), payload));
        }
        fn open_external_url(&self, _url: &str) -> Result<(), String> {
            Ok(())
        }
        fn is_main_window_visible(&self) -> bool {
            true
        }
        fn app_version(&self) -> Option<String> {
            Some("1.1.66-beta.1".to_string())
        }
        fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
            None
        }
    }

    #[tokio::test]
    async fn round3_logout_disk_faults_switch_rollback_guest_drafts_post_delete_stale_and_dock_badge() {
        use crate::bridge::TEST_NATIVE_CALL_HOOK;
        use crate::legacy::{load_or_migrate_state_from_paths, SavedAccountEntry};
        use std::sync::atomic::{AtomicBool, AtomicUsize};

        let dir = std::env::temp_dir().join(format!(
            "lindo_ffi_round3_{}",
            uuid::Uuid::new_v4().simple()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let state_path = dir.join("tauri_state.json");
        let legacy_path = dir.join("session.properties");
        let tmp_blocker = state_path.with_extension("json.tmp");

        let rec_host = Arc::new(RecordingTestHost::new());
        let host = CoreHostHandle::from_arc(Arc::clone(&rec_host) as Arc<dyn CoreHostBackend>);

        let mut bob_drafts = HashMap::new();
        bob_drafts.insert(
            "new_topic".to_string(),
            LocalDraftRecord {
                key: "new_topic".into(),
                action: "createTopic".into(),
                topic_id: None,
                post_id: None,
                reply_to_post_number: None,
                category_id: Some(7),
                title: "Bob existing title".into(),
                raw: "Bob existing body".into(),
                tags: Vec::new(),
                sequence: 4,
                updated_at: 1000,
            },
        );

        let mut initial = PersistedState::default();
        initial.current_user = Some(make_test_user(101, "alice"));
        initial.raw_cookies = "_t=alice_secret_tok".into();
        initial.unread_notifications = 7;
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(101, "alice"),
            cookies: "_t=alice_secret_tok".into(),
            needs_login: false,
            unread_notifications: 7,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(202, "bob"),
            cookies: "_t=bob_secret_tok".into(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: bob_drafts,
            pinned_topics: Vec::new(),
        });
        initial.saved_accounts.push(SavedAccountEntry {
            profile: make_test_user(303, "charlie"),
            cookies: "_t=charlie_secret_tok".into(),
            needs_login: false,
            unread_notifications: 3,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        try_save_state_to_path(&initial, &state_path).unwrap();

        let engine = BridgeEngine::new(initial);
        let fail_first_set_cookies = Arc::new(AtomicBool::new(false));
        let block_second_disk_write_on_reset = Arc::new(AtomicBool::new(false));
        let set_cookies_calls = Arc::new(AtomicUsize::new(0));
        let dock_badges: Arc<std::sync::Mutex<Vec<String>>> =
            Arc::new(std::sync::Mutex::new(Vec::new()));

        let fail_sc = Arc::clone(&fail_first_set_cookies);
        let block_2nd = Arc::clone(&block_second_disk_write_on_reset);
        let sc_calls = Arc::clone(&set_cookies_calls);
        let badges_ref = Arc::clone(&dock_badges);
        let tmp_for_hook = tmp_blocker.clone();

        let hook: Arc<dyn Fn(&str, &Value) -> Result<Value, String> + Send + Sync> =
            Arc::new(move |method, params| match method {
                "init" | "navigate" | "sweepAuthCookies" | "deleteCookie" => Ok(json!(true)),
                "resetAccountBrowser" => {
                    // When armed, block the 2nd (final commit) disk write right after the 1st write succeeded!
                    if block_2nd.swap(false, Ordering::SeqCst) {
                        let _ = std::fs::create_dir_all(&tmp_for_hook);
                    }
                    Ok(json!(true))
                }
                "cookies" => Ok(json!({ "cookies": [] })),
                "evaluate" => Ok(json!(true)),
                "setCookies" => {
                    sc_calls.fetch_add(1, Ordering::SeqCst);
                    if fail_sc.swap(false, Ordering::SeqCst) {
                        return Err("simulated WebKit setCookies failure".to_string());
                    }
                    Ok(json!(true))
                }
                "setDockBadge" => {
                    let lbl = params
                        .get("label")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string();
                    badges_ref.lock().unwrap().push(lbl);
                    Ok(json!(true))
                }
                _ => Ok(Value::Null),
            });

        TEST_NATIVE_CALL_HOOK
            .scope(hook, async {
                // --- R3-07: Save v2 -> Delete maxSequence=2 -> Late Save v1 MUST be rejected on disk & memory ---
                let gen1 = engine.current_session_generation();
                assert_eq!(gen1, 1);
                let s_v2 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "topic_42_reply_3",
                        "expectedGeneration": gen1,
                        "expectedSession": { "username": "alice", "generation": gen1 },
                        "draft": {
                            "key": "topic_42_reply_3",
                            "action": "reply",
                            "topicId": 42,
                            "replyToPostNumber": 3,
                            "title": "",
                            "raw": "v2 content",
                            "sequence": 2,
                            "updatedAt": 2000
                        }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(s_v2["saved"], true);

                let d_v2 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "delete_local_draft",
                    json!({
                        "key": "topic_42_reply_3",
                        "maxSequence": 2,
                        "expectedGeneration": gen1,
                        "expectedSession": { "username": "alice", "generation": gen1 }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(d_v2["deleted"], true);

                let late_v1 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "topic_42_reply_3",
                        "expectedGeneration": gen1,
                        "expectedSession": { "username": "alice", "generation": gen1 },
                        "draft": {
                            "key": "topic_42_reply_3",
                            "action": "reply",
                            "topicId": 42,
                            "replyToPostNumber": 3,
                            "title": "",
                            "raw": "resurrected v1",
                            "sequence": 1,
                            "updatedAt": 1000
                        }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(late_v1["saved"], false, "R3-07: late v1 after v2 delete must not save");
                assert_eq!(late_v1["stale"], true);
                let reloaded_after_del = load_or_migrate_state_from_paths(&state_path, &legacy_path);
                assert!(
                    !reloaded_after_del.drafts.contains_key("topic_42_reply_3"),
                    "R3-07: deleted draft must remain absent on disk after late v1 save"
                );

                // --- R3-03: Switch Alice -> Bob fails on `setCookies` -> rolls back to Alice, bumps gen to 2, emits state-updated ---
                let events_before = rec_host.count_event("lindo://state-updated");
                fail_first_set_cookies.store(true, Ordering::SeqCst);
                let failed_switch = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "switch_account",
                    json!({ "username": "bob" }),
                    &state_path,
                )
                .await;
                assert!(failed_switch.is_err(), "setCookies failure must return Err");
                let gen2 = engine.current_session_generation();
                assert_eq!(gen2, 2, "session_generation incremented monotonically");
                assert!(
                    rec_host.count_event("lindo://state-updated") > events_before,
                    "R3-03: rollback must emit lindo://state-updated so host syncs new generation"
                );
                assert!(!engine.state.lock().unwrap().account_change_pending);
                assert_eq!(
                    engine.state.lock().unwrap().current_user.as_ref().unwrap().username,
                    "alice"
                );
                // Old generation 1 write rejected, refreshed generation 2 write succeeds!
                assert!(dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "topic_88",
                        "expectedGeneration": 1,
                        "expectedSession": { "username": "alice", "generation": 1 },
                        "draft": { "key": "topic_88", "action": "reply", "raw": "old gen", "sequence": 1 }
                    }),
                    &state_path,
                )
                .await
                .is_err());
                assert!(dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "topic_88",
                        "expectedGeneration": gen2,
                        "expectedSession": { "username": "alice", "generation": gen2 },
                        "draft": { "key": "topic_88", "action": "reply", "raw": "new gen ok", "sequence": 1 }
                    }),
                    &state_path,
                )
                .await
                .is_ok());

                // --- R3-10: Native dock/app-icon badge updates immediately on offline account switch (7 -> 0 -> 3) ---
                dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "set_unread_badge",
                    json!({
                        "count": 7,
                        "expectedGeneration": gen2,
                        "expectedSession": { "username": "alice", "generation": gen2 }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(dock_badges.lock().unwrap().last().map(String::as_str), Some("7"));

                // Switch Alice (7) -> Bob (0): native badge immediately becomes "" (0) without needing online notifications fetch!
                let sw_bob = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "switch_account",
                    json!({ "username": "bob" }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(sw_bob, json!(true));
                assert_eq!(
                    dock_badges.lock().unwrap().last().map(String::as_str),
                    Some(""),
                    "R3-10: switching 7 -> 0 must immediately clear native app icon badge"
                );

                // Switch Bob (0) -> Charlie (3): native badge immediately becomes "3"!
                let sw_charlie = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "switch_account",
                    json!({ "username": "charlie" }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(sw_charlie, json!(true));
                assert_eq!(
                    dock_badges.lock().unwrap().last().map(String::as_str),
                    Some("3"),
                    "R3-10: switching 0 -> 3 must immediately update native app icon badge to 3"
                );

                // --- R3-01: Block 1st write AND block 2nd (final) write during logout_account ---
                // Fault A: Block 1st write (`begin_account_change`)
                std::fs::create_dir_all(&tmp_blocker).unwrap();
                let logout_fault_1 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "logout_account",
                    json!({ "removeSaved": false }),
                    &state_path,
                )
                .await;
                assert!(logout_fault_1.is_err(), "R3-01: 1st disk write failure must fail logout");
                assert_eq!(
                    engine.state.lock().unwrap().current_user.as_ref().unwrap().username,
                    "charlie",
                    "R3-01: failed logout must not falsely turn memory into guest"
                );
                std::fs::remove_dir_all(&tmp_blocker).unwrap();

                // Fault B: Allow 1st write, block 2nd (final commit) write!
                block_second_disk_write_on_reset.store(true, Ordering::SeqCst);
                let logout_fault_2 = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "logout_account",
                    json!({ "removeSaved": true }),
                    &state_path,
                )
                .await;
                assert!(logout_fault_2.is_err(), "R3-01: final disk write failure must fail logout");
                assert_eq!(
                    engine.state.lock().unwrap().current_user.as_ref().unwrap().username,
                    "charlie",
                    "R3-01: final disk failure must roll back active user to match disk"
                );
                std::fs::remove_dir_all(&tmp_blocker).unwrap();

                // Unblocked retry of logout succeeds AND cold-reloading from disk stays guest with empty `_t`!
                dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "logout_account",
                    json!({ "removeSaved": false }),
                    &state_path,
                )
                .await
                .expect("retry logout after disk unblocked succeeds");
                let disk_logged_out = load_or_migrate_state_from_paths(&state_path, &legacy_path);
                assert!(disk_logged_out.current_user.is_none(), "R3-01: cold reload after logout is guest");
                assert!(!disk_logged_out.raw_cookies.contains("_t="), "R3-01: auth cookie wiped on disk");

                // --- R3-02: Guest draft saved in guest state survives switching into Bob AND preserves Bob's own `new_topic` ---
                let guest_gen = engine.current_session_generation();
                let guest_save = dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "save_local_draft",
                    json!({
                        "key": "new_topic",
                        "expectedGeneration": guest_gen,
                        "requireAnonymous": true,
                        "draft": {
                            "key": "new_topic",
                            "action": "createTopic",
                            "title": "Guest Draft Title",
                            "raw": "Guest Draft Body",
                            "sequence": 1,
                            "updatedAt": 5000
                        }
                    }),
                    &state_path,
                )
                .await
                .unwrap();
                assert_eq!(guest_save["saved"], true);

                // Switch into Bob (who ALSO has his own `new_topic` draft!)
                dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "switch_account",
                    json!({ "username": "bob" }),
                    &state_path,
                )
                .await
                .unwrap();
                let disk_bob_with_guest = load_or_migrate_state_from_paths(&state_path, &legacy_path);
                assert_eq!(
                    disk_bob_with_guest.drafts["new_topic"].raw,
                    "Bob existing body",
                    "R3-02: Bob's own same-key draft must remain intact"
                );
                assert_eq!(
                    disk_bob_with_guest.guest_drafts["new_topic"].raw,
                    "Guest Draft Body",
                    "R3-02: Guest draft must be preserved in guestDrafts on disk"
                );

                // Logging out back to guest restores the guest draft!
                dispatch_ffi_command_with_state_path(
                    &host,
                    &engine,
                    "logout_account",
                    json!({ "removeSaved": false }),
                    &state_path,
                )
                .await
                .unwrap();
                let disk_back_to_guest = load_or_migrate_state_from_paths(&state_path, &legacy_path);
                assert_eq!(
                    disk_back_to_guest.drafts["new_topic"].raw,
                    "Guest Draft Body",
                    "R3-02: logging out restores preserved guest draft"
                );
            })
            .await;

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn reentrant_lindo_core_start_inside_callback_returns_minus4_without_deadlock() {
        extern "C" fn dummy_cb(
            _user_ctx: *mut c_void,
            _call_id: u64,
            _event_or_error: *const c_char,
            _payload_json: *const c_char,
        ) {
        }

        // Simulate being inside an active FFI callback on the current thread.
        IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get() + 1));
        let dir_c = CString::new("/tmp/lindo-reentrant-test").unwrap();
        let ver_c = CString::new("1.1.77-test").unwrap();
        let rc = lindo_core_start(
            dir_c.as_ptr(),
            ver_c.as_ptr(),
            std::ptr::null_mut(),
            Some(dummy_cb),
            None,
        );
        IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get().saturating_sub(1)));
        assert_eq!(rc, -4);
    }

    #[test]
    fn active_call_slot_rejects_duplicate_call_id_and_guards_seq_removal() {
        let mut active: HashMap<u64, (u64, ActiveCallSlot)> = HashMap::new();
        let seq1 = ACTIVE_CALL_SEQ.fetch_add(1, Ordering::Relaxed);
        active.insert(77, (seq1, ActiveCallSlot::Starting));
        assert!(active.contains_key(&77), "duplicate call_id must be detected before spawn");

        // Cancelling before start transitions slot to CancelledBeforeStart so late registration aborts immediately
        if let Some((seq, ActiveCallSlot::Starting)) = active.remove(&77) {
            active.insert(77, (seq, ActiveCallSlot::CancelledBeforeStart));
        }
        assert!(matches!(
            active.get(&77),
            Some((s, ActiveCallSlot::CancelledBeforeStart)) if *s == seq1
        ));
        active.remove(&77);

        // Newer seq on same call_id cannot be removed by an older task's cleanup
        let seq2 = ACTIVE_CALL_SEQ.fetch_add(1, Ordering::Relaxed);
        active.insert(77, (seq2, ActiveCallSlot::Starting));
        if active.get(&77).is_some_and(|(s, _)| *s == seq1) {
            active.remove(&77);
        }
        assert!(active.contains_key(&77), "stale seq cleanup must never remove newer call_id slot");
    }

