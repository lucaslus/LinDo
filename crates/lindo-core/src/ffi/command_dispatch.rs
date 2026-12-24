// @contract
// Owned state:    none (stateless FFI command router)
// Inputs/Events:  dispatch_ffi_command_json, dispatch_ffi_command_with_state_path, call_sync_str
// Forbidden:      bypassing verify_account_mutation_guard on mutating ops
// Log tag:        [ffi.dispatch]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib ffi::tests

use super::*;

pub(super) async fn dispatch_ffi_command_json(
    host: &CoreHostHandle,
    engine: &Arc<BridgeEngine>,
    cmd: &str,
    args: Value,
) -> Result<String, String> {
    // Fast-path large response payloads directly to JSON strings without allocating an intermediate
    // `serde_json::Value` DOM tree.
    match cmd {
        "discourse_call" => {
            let op = args
                .get("op")
                .and_then(Value::as_str)
                .ok_or_else(|| "missing discourse_call op".to_string())?;
            let params = args.get("params").cloned().unwrap_or_else(|| json!({}));
            let val = engine.discourse_call(host, op, params).await?;
            serde_json::to_string(&val).map_err(|e| e.to_string())
        }
        "sync_host_ech_snapshot" => {
            let snap = crate::ech_desktop::parse_host_managed_ech_snapshot(&args)
                .map_err(|e| format!("invalid sync_host_ech_snapshot args: {e}"))?;
            let synced = crate::ech_desktop::sync_host_managed_ech_snapshot(snap);
            if !synced.mode.trim().is_empty() {
                let mut st = engine.state.lock().unwrap();
                st.preferences.ech_routing_mode = synced.mode.clone();
            }
            serde_json::to_string(&synced).map_err(|e| e.to_string())
        }
        "sync_host_session_auth" => {
            let sync_args: crate::bridge::HostSessionAuthSync = serde_json::from_value(args)
                .map_err(|e| format!("invalid sync_host_session_auth args: {e}"))?;
            let generation = engine.sync_host_session_auth(sync_args);
            Ok(json!({ "ok": true, "sessionGeneration": generation }).to_string())
        }
        "site_request" => {
            let parsed: SiteRequestArgs = serde_json::from_value(args)
                .map_err(|e| format!("invalid site_request args: {e}"))?;
            let resp = engine
                .request_for_session(
                    host,
                    &parsed.url,
                    &parsed.method,
                    parsed.form,
                    parsed.headers,
                    parsed.expected_session.as_ref(),
                )
                .await?;
            serde_json::to_string(&resp).map_err(|e| e.to_string())
        }
        "site_upload" => {
            let parsed: SiteUploadArgs = serde_json::from_value(args)
                .map_err(|e| format!("invalid site_upload args: {e}"))?;
            let resp = engine
                .upload(
                    host,
                    &parsed.filename,
                    &parsed.mime,
                    &parsed.data_base64,
                    parsed.expected_session.as_ref(),
                    parsed.upload_type.as_deref(),
                    parsed.upload_id.as_deref(),
                )
                .await?;
            serde_json::to_string(&resp).map_err(|e| e.to_string())
        }
        "site_fetch_media" => {
            let url = args.get("url").and_then(Value::as_str).unwrap_or_default();
            let media = engine.fetch_media(url).await?;
            serde_json::to_string(&media).map_err(|e| e.to_string())
        }
        _ => {
            let val = dispatch_ffi_command_with_state_path(
                host,
                engine,
                cmd,
                args,
                &tauri_state_path(),
            )
            .await?;
            serde_json::to_string(&val).map_err(|e| e.to_string())
        }
    }
}


pub(super) async fn dispatch_ffi_command_with_state_path(
    host: &CoreHostHandle,
    engine: &Arc<BridgeEngine>,
    cmd: &str,
    args: Value,
    state_path: &Path,
) -> Result<Value, String> {
    match cmd {
        "bootstrap_state" => {
            engine.spawn_warmup();
            let _acct = engine.account_lock.read().await;
            let recent_browser_login_ms =
                engine.recent_browser_login_ms(std::time::Instant::now());
            let (session_generation, snapshot) = {
                let st = engine.state.lock().unwrap();
                (
                    engine.current_session_generation(),
                    FfiBootstrapState::from(&*st),
                )
            };
            let is_authorized = snapshot.current_user.is_some();
            let platform = if cfg!(target_os = "ios") {
                "ios"
            } else if cfg!(target_os = "macos") {
                "macos"
            } else if cfg!(target_os = "windows") {
                "windows"
            } else if cfg!(target_os = "android") {
                "android"
            } else if cfg!(all(target_os = "linux", target_env = "ohos")) {
                "harmony"
            } else {
                "linux"
            };
            let (pending_qr_deeplink, pending_qr_deeplink_error) =
                engine.take_pending_qr_deeplink();
            Ok(json!({
                "isAuthorized": is_authorized,
                "sessionGeneration": session_generation,
                "recentBrowserLoginMs": recent_browser_login_ms,
                "state": snapshot,
                "platform": platform,
                "pendingQrDeeplink": pending_qr_deeplink,
                "pendingQrDeeplinkError": pending_qr_deeplink_error,
            }))
        }
        "cancel_site_upload" => {
            let upload_id = args
                .get("uploadId")
                .and_then(Value::as_str)
                .unwrap_or_default();
            engine.cancel_upload(upload_id).await;
            Ok(Value::Null)
        }
        "site_verify" => {
            let login = args.get("login").and_then(Value::as_bool).unwrap_or(false);
            let is_dark = args.get("isDark").and_then(Value::as_bool).unwrap_or(true);
            let manual = args.get("manual").and_then(Value::as_bool).unwrap_or(true);
            let force_refresh = args
                .get("forceRefresh")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let preferred_url = args
                .get("url")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let passed = engine
                .verify_or_login_with_url(host, login, is_dark, manual, force_refresh, preferred_url)
                .await?;
            Ok(json!(passed))
        }
        "switch_site_window_to_force_direct" => {
            let snap = engine.switch_site_window_to_force_direct(host).await;
            serde_json::to_value(snap).map_err(|e| e.to_string())
        }
        "clear_pending_qr_deeplink" => {
            engine.clear_pending_qr_deeplink();
            Ok(Value::Null)
        }
        "start_browser_auth" => {
            let url = engine.start_browser_one_click_auth(host)?;
            Ok(json!(url))
        }
        "handle_auth_redirect" => {
            let uri = args.get("uri").and_then(Value::as_str).unwrap_or_default();
            let ok = engine.handle_auth_redirect(host, uri).await?;
            Ok(json!(ok))
        }
        "update_current_user" => {
            let profile: UserProfile = serde_json::from_value(
                args.get("profile").cloned().unwrap_or(Value::Null),
            )
            .map_err(|e| format!("invalid profile: {e}"))?;
            engine.refresh_active_profile(profile).await?;
            Ok(Value::Null)
        }
        "clear_expired_notice" => {
            let _persist = state_persist_lock().lock().await;
            let snapshot_opt = {
                let mut st = engine.state.lock().unwrap();
                if st.expired_username.take().is_some() {
                    Some(st.clone())
                } else {
                    None
                }
            };
            if let Some(snap) = snapshot_opt {
                save_default_state_blocking(snap).await;
            }
            Ok(Value::Null)
        }
        "switch_account" => {
            let username = args
                .get("username")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let ok = engine
                .switch_saved_account_at_path(host, username, state_path)
                .await?;
            Ok(json!(ok))
        }
        "logout_account" => {
            let remove_saved = args
                .get("removeSaved")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            engine.logout_at_path(host, remove_saved, state_path).await?;
            Ok(Value::Null)
        }
        "remove_saved_account" => {
            let username = args
                .get("username")
                .and_then(Value::as_str)
                .unwrap_or_default();
            engine
                .remove_saved_account_at_path(host, username, state_path)
                .await?;
            Ok(Value::Null)
        }
        "add_account_web_login" => {
            let is_dark = args.get("isDark").and_then(Value::as_bool).unwrap_or(true);
            let ok = engine.add_account_via_web(host, is_dark).await?;
            Ok(json!(ok))
        }
        "import_manual_credential" => {
            let raw_input = args
                .get("rawInput")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let is_dark = args.get("isDark").and_then(Value::as_bool).unwrap_or(true);
            let ok = engine
                .import_manual_credential(host, raw_input, is_dark)
                .await?;
            Ok(json!(ok))
        }
        "generate_qr_login" => {
            let grant = engine.create_qr_login(host).await?;
            serde_json::to_value(grant).map_err(|e| e.to_string())
        }
        "open_in_app_forum_panel" => {
            let url = args.get("url").and_then(Value::as_str).unwrap_or_default();
            let is_dark = args.get("isDark").and_then(Value::as_bool).unwrap_or(true);
            let compact = args.get("compact").and_then(Value::as_bool).unwrap_or(false);
            engine.open_forum_web_panel(url, is_dark, compact).await?;
            Ok(Value::Null)
        }
        "save_preferences" => {
            let incoming = args.get("preferences").cloned().unwrap_or(Value::Null);
            let existing = engine.state.lock().unwrap().preferences.clone();
            let mut preferences = merge_preferences_patch(&existing, incoming)?;
            preferences.theme_style = normalize_theme_style(&preferences.theme_style);
            preferences.discover_section_order =
                normalize_discover_section_order(&preferences.discover_section_order);
            let next_ech_mode = preferences.ech_routing_mode.clone();
            let (ech_mode_changed, state_snap) = {
                let _persist = state_persist_lock().lock().await;
                let (changed, snap) = {
                    let mut st = engine.state.lock().unwrap();
                    let changed = st.preferences.ech_routing_mode != next_ech_mode;
                    st.preferences = preferences;
                    (changed, st.clone())
                };
                save_default_state_blocking(snap.clone()).await;
                (changed, snap)
            };
            let _ = state_snap;
            if ech_mode_changed {
                engine.on_ech_mode_switched(host).await;
            } else {
                let mode_clone = next_ech_mode.clone();
                let snap = tokio::task::spawn_blocking(move || {
                    ech_desktop::refresh_status_snapshot(&mode_clone)
                })
                .await
                .unwrap_or_else(|_| ech_desktop::current_snapshot());
                ech_desktop::notify_ui_ech_updated(host, &snap);
            }
            Ok(Value::Null)
        }
        "get_ech_status" => {
            let mode_pref = engine
                .state
                .lock()
                .unwrap()
                .preferences
                .ech_routing_mode
                .clone();
            let snap = tokio::task::spawn_blocking(move || {
                ech_desktop::refresh_status_snapshot(&mode_pref)
            })
            .await
            .unwrap_or_else(|_| ech_desktop::current_snapshot());
            serde_json::to_value(snap).map_err(|e| e.to_string())
        }
        "get_diag_runtime_snapshot" => {
            let eng = Arc::clone(engine);
            let snap = tokio::task::spawn_blocking(move || eng.diag_runtime_snapshot())
                .await
                .map_err(|e| format!("diag runtime snapshot join error: {e}"))?;
            serde_json::to_value(snap).map_err(|e| e.to_string())
        }
        "clear_network_memory" => {
            ech_desktop::clear_network_memory()?;
            Ok(Value::Null)
        }
        "clear_local_caches" => {
            let res = engine.clear_local_caches();
            serde_json::to_value(res).map_err(|e| e.to_string())
        }
        "dismiss_reading_sync_verify_hint" => {
            engine.dismiss_reading_sync_verify_hint(Some(host), None);
            Ok(Value::Null)
        }
        "record_read_floor" => {
            let _acct = engine.account_lock.read().await;
            let topic_id = args.get("topicId").and_then(Value::as_i64).unwrap_or(0);
            let floor = args.get("floor").and_then(Value::as_i64).unwrap_or(0) as i32;
            if topic_id > 0 && floor > 0 {
                let _persist = state_persist_lock().lock().await;
                let snap_opt = {
                    let mut st = engine.state.lock().unwrap();
                    verify_account_mutation_guard(&args, &st, engine.current_session_generation())?;
                    let key = topic_id.to_string();
                    let prev = st.read_floors.get(&key).copied().unwrap_or(0);
                    if floor > prev {
                        st.read_floors.insert(key, floor);
                        if st.read_floors.len() > MAX_PERSISTED_READ_FLOORS {
                            prune_read_floors_map(&mut st.read_floors, MAX_PERSISTED_READ_FLOORS);
                        }
                        snapshot_active_account_state(&mut st);
                        Some(st.clone())
                    } else {
                        None
                    }
                };
                if let Some(snap) = snap_opt {
                    let _ = save_state_blocking(snap, state_path.to_path_buf()).await;
                }
            }
            Ok(Value::Null)
        }
        "clear_read_history" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let candidate = {
                let st = engine.state.lock().unwrap();
                verify_account_mutation_guard(&args, &st, engine.current_session_generation())?;
                let mut candidate = st.clone();
                candidate.read_floors.clear();
                snapshot_active_account_state(&mut candidate);
                candidate
            };
            save_state_blocking(candidate.clone(), state_path.to_path_buf()).await?;
            *engine.state.lock().unwrap() = candidate;
            Ok(Value::Null)
        }
        "save_local_draft" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let mut draft: LocalDraftRecord =
                serde_json::from_value(args.get("draft").cloned().unwrap_or(Value::Null))
                    .map_err(|e| format!("invalid draft: {e}"))?;
            let eff_key = args
                .get("key")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .unwrap_or_else(|| draft.key.trim().to_string());
            if eff_key.is_empty() {
                return Err("draft key cannot be empty".to_string());
            }
            draft.key = eff_key.clone();
            let (candidate, wm_key, assigned_seq) = {
                let st = engine.state.lock().unwrap();
                let current_gen = engine.current_session_generation();
                verify_account_mutation_guard(&args, &st, current_gen)?;
                let owner_scope = draft_owner_scope_key(&st);
                let wm_key = (current_gen, owner_scope, eff_key.clone());
                let existing_seq = st.drafts.get(&eff_key).map(|d| d.sequence).unwrap_or(0);
                let watermark_seq = engine
                    .draft_seq_watermarks
                    .lock()
                    .unwrap()
                    .get(&wm_key)
                    .copied()
                    .unwrap_or(0);
                let high_water_seq = existing_seq.max(watermark_seq);
                if draft.sequence > 0 && draft.sequence <= high_water_seq {
                    let latest = st.drafts.get(&eff_key).cloned();
                    return Ok(json!({
                        "saved": false,
                        "stale": true,
                        "sequence": high_water_seq,
                        "draft": latest,
                    }));
                }
                let assigned_seq = if draft.sequence > high_water_seq {
                    draft.sequence
                } else {
                    high_water_seq.saturating_add(1)
                };
                draft.sequence = assigned_seq;
                let mut candidate = st.clone();
                candidate.drafts.insert(eff_key, draft.clone());
                snapshot_active_account_state(&mut candidate);
                (candidate, wm_key, assigned_seq)
            };
            save_state_blocking(candidate.clone(), state_path.to_path_buf()).await?;
            *engine.state.lock().unwrap() = candidate;
            engine
                .draft_seq_watermarks
                .lock()
                .unwrap()
                .insert(wm_key, assigned_seq);
            Ok(json!({
                "saved": true,
                "stale": false,
                "sequence": assigned_seq,
                "draft": draft,
            }))
        }
        "delete_local_draft" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let key = args
                .get("key")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .trim();
            let max_sequence = args.get("maxSequence").and_then(Value::as_i64);
            if key.is_empty() {
                return Ok(json!({ "deleted": false }));
            }
            let delete_plan = {
                let st = engine.state.lock().unwrap();
                let current_gen = engine.current_session_generation();
                verify_account_mutation_guard(&args, &st, current_gen)?;
                let owner_scope = draft_owner_scope_key(&st);
                let wm_key = (current_gen, owner_scope, key.to_string());
                let prev_wm = engine
                    .draft_seq_watermarks
                    .lock()
                    .unwrap()
                    .get(&wm_key)
                    .copied()
                    .unwrap_or(0);
                if let Some(existing) = st.drafts.get(key) {
                    let existing_seq = existing.sequence;
                    if let Some(max_seq) = max_sequence {
                        if existing_seq > max_seq {
                            return Ok(json!({
                                "deleted": false,
                                "keptNewerSequence": existing_seq,
                            }));
                        }
                    }
                    let mut candidate = st.clone();
                    candidate.drafts.remove(key);
                    snapshot_active_account_state(&mut candidate);
                    let next_wm = prev_wm
                        .max(existing_seq)
                        .max(max_sequence.unwrap_or(existing_seq));
                    Some((candidate, wm_key, next_wm))
                } else {
                    if let Some(max_seq) = max_sequence {
                        if max_seq > prev_wm {
                            engine
                                .draft_seq_watermarks
                                .lock()
                                .unwrap()
                                .insert(wm_key, max_seq);
                        }
                    }
                    None
                }
            };
            if let Some((candidate, wm_key, next_wm)) = delete_plan {
                save_state_blocking(candidate.clone(), state_path.to_path_buf()).await?;
                *engine.state.lock().unwrap() = candidate;
                engine
                    .draft_seq_watermarks
                    .lock()
                    .unwrap()
                    .insert(wm_key, next_wm);
                return Ok(json!({ "deleted": true, "sequence": next_wm }));
            }
            Ok(json!({ "deleted": false }))
        }
        "save_pinned_topics" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let topics: Vec<PinnedTopicRecord> =
                serde_json::from_value(args.get("topics").cloned().unwrap_or(Value::Null))
                    .map_err(|e| format!("invalid pinned topics: {e}"))?;
            let normalized = normalize_pinned_topics(topics);
            let candidate = {
                let st = engine.state.lock().unwrap();
                verify_account_mutation_guard(&args, &st, engine.current_session_generation())?;
                let mut candidate = st.clone();
                candidate.pinned_topics = normalized.clone();
                snapshot_active_account_state(&mut candidate);
                candidate
            };
            save_state_blocking(candidate.clone(), state_path.to_path_buf()).await?;
            *engine.state.lock().unwrap() = candidate;
            serde_json::to_value(normalized).map_err(|e| e.to_string())
        }
        "set_unread_badge" => {
            let _acct = engine.account_lock.read().await;
            let _persist = state_persist_lock().lock().await;
            let count = args.get("count").and_then(Value::as_i64).unwrap_or(0) as i32;
            let chat_unread = args.get("chatUnread").and_then(Value::as_i64).map(|v| v as i32);
            let safe = count.max(0);
            let (total, epoch, snap_opt) = {
                let mut st = engine.state.lock().unwrap();
                verify_account_mutation_guard(&args, &st, engine.current_session_generation())?;
                let changed = st.unread_notifications != safe;
                st.unread_notifications = safe;
                let user_id = st.current_user.as_ref().map(|u| u.user_id);
                if let Some(chat) = chat_unread {
                    st.chat_badge = user_id.map(|id| (id, chat.max(0)));
                } else if st.chat_badge.is_some_and(|(id, _)| Some(id) != user_id) {
                    st.chat_badge = None;
                }
                let chat_count = st
                    .chat_badge
                    .filter(|(id, _)| Some(*id) == user_id)
                    .map_or(0, |(_, c)| c);
                let snap = if changed {
                    snapshot_active_account_state(&mut st);
                    Some(st.clone())
                } else {
                    None
                };
                (safe.saturating_add(chat_count), BridgeEngine::next_dock_badge_epoch(), snap)
            };
            if let Some(snap) = snap_opt {
                let _ = save_state_blocking(snap, state_path.to_path_buf()).await;
            }
            engine.set_dock_badge_with_epoch(total, epoch).await;
            Ok(Value::Null)
        }
        other => Err(format!("unknown lindo_core command: {other}")),
    }
}


pub fn call_sync_str(cmd: &str, args_json: &str) -> String {
    let args: Value = if args_json.trim().is_empty() {
        json!({})
    } else {
        match serde_json::from_str(args_json) {
            Ok(v) => v,
            Err(err) => {
                return serde_json::to_string(&json!({
                    "ok": false,
                    "error": format!("invalid args_json: {err}")
                }))
                .unwrap_or_else(|_| "{\"ok\":false,\"error\":\"invalid args_json\"}".to_string());
            }
        }
    };

    let out = match cmd {
        "is_qr_login_uri" => {
            let uri = args.get("uri").and_then(Value::as_str).unwrap_or_default();
            json!({ "ok": true, "value": is_qr_login_uri(uri) })
        }
        "parse_qr_login_uri" => {
            let uri = args.get("uri").and_then(Value::as_str).unwrap_or_default();
            let now = match args.get("nowMs") {
                Some(v) => v
                    .as_i64()
                    .map(|n| n.max(0) as u64)
                    .or_else(|| v.as_u64())
                    .unwrap_or_else(now_epoch_ms),
                None => now_epoch_ms(),
            };
            match parse_qr_login_uri(uri, now) {
                Ok(payload) => json!({ "ok": true, "value": payload }),
                Err(err) => json!({ "ok": false, "error": err }),
            }
        }
        "encode_qr_login_uri" => {
            let api_key = args.get("apiKey").and_then(Value::as_str).unwrap_or_default();
            let otp = args.get("otp").and_then(Value::as_str).unwrap_or_default();
            let username = args
                .get("username")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let exp = args.get("expiresAtEpochMs").and_then(Value::as_u64).unwrap_or(0);
            json!({ "ok": true, "value": encode_qr_login_uri(api_key, otp, username, exp) })
        }
        "extract_in_app_route_url" => {
            let uri = args.get("uri").and_then(Value::as_str);
            json!({ "ok": true, "value": extract_in_app_route_url(uri) })
        }
        "extract_first_shared_in_app_route_url" => {
            let text = args
                .get("sharedText")
                .or_else(|| args.get("text"))
                .and_then(Value::as_str);
            json!({ "ok": true, "value": extract_first_shared_in_app_route_url(text) })
        }
        "resolve_feature_url" => {
            let uri = args.get("uri").and_then(Value::as_str).unwrap_or_default();
            json!({ "ok": true, "value": resolve_feature_url(uri) })
        }
        "chat_read_ensure_owner" => {
            let username = args.get("username").and_then(Value::as_str);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let changed = guard.ensure_owner(username);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "chat_read_ack_local" => {
            let username = args.get("username").and_then(Value::as_str);
            let channel_id = arg_i32_clamped(&args, "channelId", 0);
            let through_message_id = args
                .get("throughMessageId")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let (ack_changed, persist_changed) =
                guard.acknowledge_local_read(username, channel_id, through_message_id);
            let exported = persist_changed.then(|| guard.export());
            json!({
                "ok": true,
                "value": {
                    "ackChanged": ack_changed,
                    "changed": persist_changed,
                    "exported": exported
                }
            })
        }
        "chat_read_confirm_server" => {
            let username = args.get("username").and_then(Value::as_str);
            let channel_id = arg_i32_clamped(&args, "channelId", 0);
            let through_message_id = args
                .get("throughMessageId")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let changed = guard.on_server_mark_read_confirmed(username, channel_id, through_message_id);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "chat_read_discard_pending" => {
            let username = args.get("username").and_then(Value::as_str);
            let channel_id = arg_i32_clamped(&args, "channelId", 0);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let changed = guard.discard_pending_channel(username, channel_id);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "chat_read_reconcile_channels" => {
            let username = args.get("username").and_then(Value::as_str);
            let channels: Vec<ChatChannelSnapshotInput> = args
                .get("channels")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            let changed = guard.reconcile_channel_snapshot(username, &channels);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "chat_read_snapshot" => {
            let username = args.get("username").and_then(Value::as_str);
            let guard = global_chat_read_coordinator().lock().unwrap();
            json!({
                "ok": true,
                "value": {
                    "localReadThrough": guard.snapshot_local_read_through(username),
                    "serverConfirmedThrough": guard.snapshot_server_confirmed_through(username),
                    "pendingReads": guard.snapshot_pending_reads(username),
                }
            })
        }
        "chat_read_export" => {
            let guard = global_chat_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.export() })
        }
        "chat_read_restore" => {
            let encoded = args.get("encoded").and_then(Value::as_str);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            guard.restore(encoded);
            json!({ "ok": true, "value": true })
        }
        "chat_read_clear" => {
            let persist = args.get("persist").and_then(Value::as_bool).unwrap_or(false);
            let mut guard = global_chat_read_coordinator().lock().unwrap();
            guard.clear();
            let exported = persist.then(String::new);
            json!({ "ok": true, "value": { "cleared": true, "exported": exported } })
        }
        "notif_read_ensure_owner" => {
            let username = args.get("username").and_then(Value::as_str);
            let scope = args.get("scope").and_then(Value::as_str);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let changed = guard.ensure_owner(username);
            if changed {
                crate::unified_net_guard::reset_scope_forum_unread(scope);
            }
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "notif_read_ack_single" => {
            let id = arg_i32_clamped(&args, "id", 0);
            let was_unread = args
                .get("wasUnreadOnServer")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let (added, persist_changed) = guard.acknowledge_single_read(id, was_unread);
            let exported = persist_changed.then(|| guard.export());
            json!({
                "ok": true,
                "value": { "added": added, "changed": persist_changed, "exported": exported }
            })
        }
        "notif_read_ack_all" => {
            let known_ids: Vec<i32> = args
                .get("knownIds")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let changed = guard.acknowledge_all_read(&known_ids);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "notif_read_confirm_server" => {
            let id = arg_i32_clamped(&args, "id", 0);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let changed = guard.on_server_mark_read_confirmed(id);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "notif_read_discard_pending" => {
            let id = arg_i32_clamped(&args, "id", 0);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let changed = guard.discard_pending_id(id);
            let exported = changed.then(|| guard.export());
            json!({ "ok": true, "value": { "changed": changed, "exported": exported } })
        }
        "notif_read_overlay" => {
            let items: Vec<NotificationOverlayItemInput> = args
                .get("items")
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok())
                .unwrap_or_default();
            let from_authoritative = args
                .get("fromAuthoritativeServerPayload")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let is_page_zero = args
                .get("isAuthoritativePageZero")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let page_size_limit = args
                .get("pageSizeLimit")
                .and_then(Value::as_u64)
                .unwrap_or(60)
                .max(1) as usize;
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            let (read_flags, changed) = guard.overlay_notifications(
                &items,
                from_authoritative,
                is_page_zero,
                page_size_limit,
            );
            let exported = changed.then(|| guard.export());
            json!({
                "ok": true,
                "value": { "readFlags": read_flags, "changed": changed, "exported": exported }
            })
        }
        "notif_read_adjust_unread" => {
            let server_reported = arg_i32_clamped(&args, "serverReportedUnread", 0);
            let guard = global_notification_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.adjust_external_server_unread_count(server_reported) })
        }
        "notif_read_resolve_unread" => {
            let prev_cached = arg_i32_clamped(&args, "previousCachedCount", 0);
            let page_size_limit = args
                .get("pageSizeLimit")
                .and_then(Value::as_u64)
                .unwrap_or(60)
                .max(1) as usize;
            let pm_flags_opt: Option<Vec<bool>> = args
                .get("isPrivateMessageFlags")
                .or_else(|| args.get("pmFlags"))
                .cloned()
                .and_then(|v| serde_json::from_value(v).ok());
            let resolved = if let Some(items_val) = args.get("items").and_then(Value::as_array) {
                let mut read_flags = Vec::with_capacity(items_val.len());
                let mut pm_flags = Vec::with_capacity(items_val.len());
                for item in items_val {
                    read_flags.push(item.get("read").and_then(Value::as_bool).unwrap_or(false));
                    pm_flags.push(
                        item.get("isPrivateMessage")
                            .and_then(Value::as_bool)
                            .unwrap_or(false),
                    );
                }
                NotificationReadCoordinatorState::resolve_authoritative_unread_count_with_pm(
                    &read_flags,
                    &pm_flags,
                    prev_cached,
                    page_size_limit,
                )
            } else {
                let read_flags: Vec<bool> = args
                    .get("readFlags")
                    .cloned()
                    .and_then(|v| serde_json::from_value(v).ok())
                    .unwrap_or_default();
                if let Some(pm_flags) = pm_flags_opt {
                    NotificationReadCoordinatorState::resolve_authoritative_unread_count_with_pm(
                        &read_flags,
                        &pm_flags,
                        prev_cached,
                        page_size_limit,
                    )
                } else {
                    NotificationReadCoordinatorState::resolve_authoritative_unread_count(
                        &read_flags,
                        prev_cached,
                        page_size_limit,
                    )
                }
            };
            json!({ "ok": true, "value": resolved })
        }
        "notif_read_snapshot_pending" => {
            let guard = global_notification_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.snapshot_pending_ids() })
        }
        "notif_read_is_locally_read" => {
            let id = arg_i32_clamped(&args, "id", 0);
            let guard = global_notification_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.is_locally_read(id) })
        }
        "notif_read_filter_locally_read" => {
            let ids: Vec<i32> = args
                .get("ids")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(|v| {
                            v.as_i64()
                                .map(|n| n.clamp(i32::MIN as i64, i32::MAX as i64) as i32)
                        })
                        .collect()
                })
                .unwrap_or_default();
            let guard = global_notification_read_coordinator().lock().unwrap();
            let matched: Vec<i32> = ids
                .into_iter()
                .filter(|&id| id > 0 && guard.is_locally_read(id))
                .collect();
            json!({ "ok": true, "value": matched })
        }
        "notif_read_export" => {
            let guard = global_notification_read_coordinator().lock().unwrap();
            json!({ "ok": true, "value": guard.export() })
        }
        "notif_read_restore" => {
            let encoded = args.get("encoded").and_then(Value::as_str);
            let scope = args.get("scope").and_then(Value::as_str);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            guard.restore(encoded);
            crate::unified_net_guard::reset_scope_forum_unread(scope);
            json!({ "ok": true, "value": true })
        }
        "notif_read_clear" => {
            let persist = args.get("persist").and_then(Value::as_bool).unwrap_or(false);
            let scope = args.get("scope").and_then(Value::as_str);
            let mut guard = global_notification_read_coordinator().lock().unwrap();
            guard.clear();
            crate::unified_net_guard::reset_scope_forum_unread(scope);
            let exported = persist.then(String::new);
            json!({ "ok": true, "value": { "cleared": true, "exported": exported } })
        }
        "ug_sync_host_ech_snapshot" => {
            match crate::ech_desktop::parse_host_managed_ech_snapshot(&args) {
                Ok(snap) => {
                    let synced = crate::ech_desktop::sync_host_managed_ech_snapshot(snap);
                    if !synced.mode.trim().is_empty() {
                        if let Some(host) = NATIVE_FFI_HOST.get() {
                            let mut st = host.engine.state.lock().unwrap();
                            st.preferences.ech_routing_mode = synced.mode.clone();
                        }
                    }
                    json!({ "ok": true, "value": synced })
                }
                Err(err) => json!({ "ok": false, "error": err }),
            }
        }
        "ug_sync_host_session_auth" => {
            match serde_json::from_value::<crate::bridge::HostSessionAuthSync>(args.clone()) {
                Ok(sync_args) => {
                    if let Some(host) = NATIVE_FFI_HOST.get() {
                        let generation = host.engine.sync_host_session_auth(sync_args);
                        json!({ "ok": true, "value": { "sessionGeneration": generation } })
                    } else {
                        json!({ "ok": false, "error": "lindo-core async engine not started" })
                    }
                }
                Err(err) => json!({ "ok": false, "error": format!("invalid session auth sync: {err}") }),
            }
        }
        "ug_net_dismiss_reading_sync_hint" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                let cf = args
                    .get("carriedCf")
                    .or_else(|| args.get("currentCf"))
                    .or_else(|| args.get("cfClearance"))
                    .and_then(Value::as_str);
                host.engine
                    .dismiss_reading_sync_verify_hint(crate::host::global_core_host(), cf);
            }
            if let Some(val) = crate::unified_net_guard::dispatch_sync_command(cmd, &args) {
                json!({ "ok": true, "value": val })
            } else {
                json!({ "ok": true, "value": true })
            }
        }
        "ug_net_arm_reading_sync_force_verify" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine.arm_reading_sync_force_verify();
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_consume_reading_sync_force_verify" => {
            let engine_armed = NATIVE_FFI_HOST
                .get()
                .is_some_and(|host| host.engine.consume_reading_sync_force_verify());
            let ug_armed = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .and_then(|v| v.as_bool())
                .unwrap_or(false);
            json!({ "ok": true, "value": engine_armed || ug_armed })
        }
        "ug_net_on_verify_finished_without_pass" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine
                    .note_reading_sync_verify_finished_without_pass(crate::host::global_core_host());
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_reset_reading_sync_challenge" => {
            let clear_dismiss = args
                .get("clearDismiss")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine
                    .reset_reading_sync_challenge(crate::host::global_core_host(), clear_dismiss);
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_note_reading_sync_healthy" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine
                    .clear_reading_sync_challenge_state(crate::host::global_core_host());
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_reset_on_network_change" => {
            let reset_reading_sync = args
                .get("resetReadingSync")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            if reset_reading_sync {
                if let Some(host) = NATIVE_FFI_HOST.get() {
                    host.engine
                        .reset_reading_sync_challenge(crate::host::global_core_host(), true);
                    host.engine.reset_reading_timings_backoff();
                }
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            json!({ "ok": true, "value": val })
        }
        "ug_net_reset_reading_timings" => {
            if let Some(host) = NATIVE_FFI_HOST.get() {
                host.engine.reset_reading_timings_backoff();
            }
            let val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!(true));
            json!({ "ok": true, "value": val })
        }
        "ug_net_reading_sync_status" => {
            let ug_val = crate::unified_net_guard::dispatch_sync_command(cmd, &args)
                .unwrap_or_else(|| json!({}));
            if let Some(host) = NATIVE_FFI_HOST.get() {
                let mut merged = ug_val;
                let eng = host.engine.reading_sync_status_json();
                if let (Some(dst), Some(src)) = (merged.as_object_mut(), eng.as_object()) {
                    let needed = dst
                        .get("readingSyncVerifyNeeded")
                        .or_else(|| dst.get("verifyNeeded"))
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                        || src
                            .get("readingSyncVerifyNeeded")
                            .or_else(|| src.get("verifyNeeded"))
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                    let has_unresolved = dst
                        .get("hasUnresolved")
                        .or_else(|| dst.get("hasUnresolvedTimingsChallenge"))
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                        || src
                            .get("hasUnresolved")
                            .or_else(|| src.get("hasUnresolvedTimingsChallenge"))
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                    let force_refresh = dst
                        .get("forceRefreshArmed")
                        .or_else(|| dst.get("forceRefreshClearanceOnNextManualVerify"))
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                        || src
                            .get("forceRefreshArmed")
                            .or_else(|| src.get("forceRefreshClearanceOnNextManualVerify"))
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                    let in_flight = dst
                        .get("verifyArmedInFlight")
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                        || src
                            .get("verifyArmedInFlight")
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                    let consecutive = dst
                        .get("consecutiveChallenges")
                        .or_else(|| dst.get("streak"))
                        .and_then(Value::as_u64)
                        .unwrap_or(0)
                        .max(
                            src.get("consecutiveChallenges")
                                .or_else(|| src.get("streak"))
                                .and_then(Value::as_u64)
                                .unwrap_or(0),
                        );
                    let snoozed_until = dst
                        .get("snoozedUntilMs")
                        .and_then(Value::as_i64)
                        .unwrap_or(0)
                        .max(
                            src.get("snoozedUntilMs")
                                .and_then(Value::as_i64)
                                .unwrap_or(0),
                        );
                    dst.insert("readingSyncVerifyNeeded".to_string(), json!(needed));
                    dst.insert("verifyNeeded".to_string(), json!(needed));
                    dst.insert("hasUnresolved".to_string(), json!(has_unresolved));
                    dst.insert(
                        "hasUnresolvedTimingsChallenge".to_string(),
                        json!(has_unresolved),
                    );
                    dst.insert("forceRefreshArmed".to_string(), json!(force_refresh));
                    dst.insert(
                        "forceRefreshClearanceOnNextManualVerify".to_string(),
                        json!(force_refresh),
                    );
                    dst.insert("verifyArmedInFlight".to_string(), json!(in_flight));
                    dst.insert("consecutiveChallenges".to_string(), json!(consecutive));
                    dst.insert("streak".to_string(), json!(consecutive));
                    dst.insert("snoozedUntilMs".to_string(), json!(snoozed_until));
                }
                json!({ "ok": true, "value": merged })
            } else {
                json!({ "ok": true, "value": ug_val })
            }
        }
        _ => {
            if let Some(res) = crate::discourse::try_dispatch_sync_command(cmd, &args) {
                match res {
                    Ok(val) => json!({ "ok": true, "value": val }),
                    Err(err) => json!({ "ok": false, "error": err }),
                }
            } else if let Some(val) = crate::unified_net_guard::dispatch_sync_command(cmd, &args) {
                json!({ "ok": true, "value": val })
            } else {
                json!({ "ok": false, "error": format!("unknown sync command: {cmd}") })
            }
        }
    };

    serde_json::to_string(&out).unwrap_or_else(|_| "{}".to_string())
}

