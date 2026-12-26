// @contract
// Owned state:    READ_FLOOR_SAVE_DIRTY, READ_FLOOR_SAVE_GEN (5s debounced read-floor writer)
// Inputs/Events:  save_preferences, record_read_floor, flush_dirty_read_floors_sync, drafts, pinned_topics, set_unread_badge
// Forbidden:      blocking UI thread with synchronous un-debounced floor writes
// Log tag:        [desktop.preferences]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

#[tauri::command]
pub async fn save_preferences(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    mut preferences: UserPreferences,
) -> Result<(), String> {
    preferences.theme_style = normalize_theme_style(&preferences.theme_style);
    preferences.app_icon = normalize_app_icon(&preferences.app_icon);
    preferences.discover_section_order =
        normalize_discover_section_order(&preferences.discover_section_order);
    preferences.default_feed_sort =
        normalize_default_feed_sort(&preferences.default_feed_sort);
    preferences.ech_default_direct_v71_migrated = true;
    preferences.app_icon_v4_migrated = true;
    let appearance = preferences.appearance.clone();
    let next_ech_mode = preferences.ech_routing_mode.clone();
    let ech_changed = {
        let mut st = engine.state.lock().unwrap();
        let changed = st.preferences.ech_routing_mode != next_ech_mode;
        st.preferences = preferences;
        save_state(&st);
        changed
    };
    let host = tauri_host(&app);
    if ech_changed {
        engine.on_ech_mode_switched(&host).await;
    } else {
        let snap = ech_desktop::refresh_status_snapshot(&next_ech_mode);
        ech_desktop::notify_ui_ech_updated(&host, &snap);
    }
    if let Some(w) = app.get_webview_window("main") {
        let theme_opt = match appearance.as_str() {
            "dark" => Some(Theme::Dark),
            "light" => Some(Theme::Light),
            _ => None,
        };
        let _ = w.set_theme(theme_opt);
    }
    Ok(())
}


pub(crate) static READ_FLOOR_SAVE_DIRTY: AtomicBool = AtomicBool::new(false);
pub(crate) static READ_FLOOR_SAVE_GEN: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
pub(crate) const READ_FLOOR_SAVE_DEBOUNCE: Duration = Duration::from_secs(5);

pub(crate) fn apply_read_floor_update(st: &mut PersistedState, topic_id: i64, floor: i32) -> bool {
    let key = topic_id.to_string();
    let prev = st.read_floors.get(&key).copied().unwrap_or(0);
    if floor <= prev {
        return false;
    }
    st.read_floors.insert(key, floor);
    prune_read_floors_map(&mut st.read_floors, MAX_PERSISTED_READ_FLOORS);
    true
}

pub(crate) fn schedule_debounced_read_floor_save(engine: Arc<BridgeEngine>, delay: Duration) {
    READ_FLOOR_SAVE_DIRTY.store(true, Ordering::Release);
    let gen = READ_FLOOR_SAVE_GEN.fetch_add(1, Ordering::AcqRel) + 1;
    tauri::async_runtime::spawn(async move {
        tokio::time::sleep(delay).await;
        if READ_FLOOR_SAVE_GEN.load(Ordering::Acquire) != gen {
            return;
        }
        if !READ_FLOOR_SAVE_DIRTY.swap(false, Ordering::AcqRel) {
            return;
        }
        let snapshot = { engine.state.lock().unwrap().clone() };
        let _ = tokio::task::spawn_blocking(move || {
            save_state(&snapshot);
        })
        .await;
    });
}

pub(crate) fn flush_dirty_read_floors_sync(app: &AppHandle) {
    if !READ_FLOOR_SAVE_DIRTY.swap(false, Ordering::AcqRel) {
        return;
    }
    if let Some(engine) = app.try_state::<Arc<BridgeEngine>>() {
        let snapshot = { engine.state.lock().unwrap().clone() };
        save_state(&snapshot);
    }
}

#[tauri::command]
pub async fn record_read_floor(
    engine: State<'_, Arc<BridgeEngine>>,
    topic_id: i64,
    floor: i32,
) -> Result<(), String> {
    let mutated = {
        let mut st = engine.state.lock().unwrap();
        apply_read_floor_update(&mut st, topic_id, floor)
    };
    if mutated {
        schedule_debounced_read_floor_save(Arc::clone(engine.inner()), READ_FLOOR_SAVE_DEBOUNCE);
    }
    Ok(())
}

fn normalize_floor_owner(owner: &str) -> String {
    let clean = owner.trim().to_ascii_lowercase();
    if clean.is_empty() {
        "guest".to_string()
    } else {
        clean
    }
}

#[tauri::command]
pub async fn record_viewed_floor(
    engine: State<'_, Arc<BridgeEngine>>,
    owner: String,
    topic_id: i32,
    floor: i32,
    explicit: Option<bool>,
) -> Result<bool, String> {
    let owner_key = normalize_floor_owner(&owner);
    let explicit_top = explicit.unwrap_or(false);
    let mutated = {
        let mut st = engine.state.lock().unwrap();
        let mut store = lindo_core::unified_net_guard::TopicLastViewedFloorStoreState::default();
        store.restore(st.last_viewed_floors_by_owner.get(&owner_key).map(String::as_str));
        let changed = store.record_with_explicit(topic_id, floor, true, explicit_top);
        if changed {
            st.last_viewed_floors_by_owner
                .insert(owner_key, store.export());
        }
        changed
    };
    if mutated {
        schedule_debounced_read_floor_save(Arc::clone(engine.inner()), READ_FLOOR_SAVE_DEBOUNCE);
    }
    Ok(mutated)
}

#[tauri::command]
pub async fn migrate_viewed_floors(
    engine: State<'_, Arc<BridgeEngine>>,
    owner: String,
    encoded: String,
) -> Result<String, String> {
    let owner_key = normalize_floor_owner(&owner);
    let (mutated, merged) = {
        let mut st = engine.state.lock().unwrap();
        let mut store = lindo_core::unified_net_guard::TopicLastViewedFloorStoreState::default();
        store.restore(st.last_viewed_floors_by_owner.get(&owner_key).map(String::as_str));
        let changed = store.merge_legacy_encoded(Some(&encoded));
        let exported = store.export();
        if changed {
            st.last_viewed_floors_by_owner
                .insert(owner_key, exported.clone());
        }
        (changed, exported)
    };
    if mutated {
        schedule_debounced_read_floor_save(Arc::clone(engine.inner()), READ_FLOOR_SAVE_DEBOUNCE);
    }
    Ok(merged)
}

#[tauri::command]
pub async fn clear_viewed_floors(
    engine: State<'_, Arc<BridgeEngine>>,
    owner: Option<String>,
) -> Result<(), String> {
    let snapshot = {
        let mut st = engine.state.lock().unwrap();
        match owner {
            Some(o) => {
                st.last_viewed_floors_by_owner
                    .remove(&normalize_floor_owner(&o));
            }
            None => {
                st.last_viewed_floors_by_owner.clear();
            }
        }
        st.clone()
    };
    let _ = tokio::task::spawn_blocking(move || {
        save_state(&snapshot);
    })
    .await;
    Ok(())
}

#[tauri::command]
pub async fn clear_read_history(engine: State<'_, Arc<BridgeEngine>>) -> Result<(), String> {
    READ_FLOOR_SAVE_DIRTY.store(false, Ordering::Release);
    let snapshot = {
        let mut st = engine.state.lock().unwrap();
        st.read_floors.clear();
        st.clone()
    };
    let _ = tokio::task::spawn_blocking(move || {
        save_state(&snapshot);
    })
    .await;
    Ok(())
}

#[tauri::command]
pub async fn clear_local_caches(
    #[cfg_attr(not(target_os = "windows"), allow(unused_variables))] app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
) -> Result<ClearLocalCachesResult, String> {
    let result = engine.clear_local_caches();
    #[cfg(target_os = "windows")]
    win_webview_bridge::trim_webview_memory(&app);
    Ok(result)
}

#[tauri::command]
pub async fn save_local_draft(
    engine: State<'_, Arc<BridgeEngine>>,
    draft: LocalDraftRecord,
) -> Result<(), String> {
    let snapshot = {
        let mut st = engine.state.lock().unwrap();
        st.drafts.insert(draft.key.clone(), draft);
        st.clone()
    };
    let _ = tokio::task::spawn_blocking(move || save_state(&snapshot)).await;
    Ok(())
}

#[tauri::command]
pub async fn delete_local_draft(
    engine: State<'_, Arc<BridgeEngine>>,
    key: String,
) -> Result<(), String> {
    let snapshot = {
        let mut st = engine.state.lock().unwrap();
        if st.drafts.remove(&key).is_some() {
            Some(st.clone())
        } else {
            None
        }
    };
    if let Some(snapshot) = snapshot {
        let _ = tokio::task::spawn_blocking(move || save_state(&snapshot)).await;
    }
    Ok(())
}

#[tauri::command]
pub async fn save_pinned_topics(
    engine: State<'_, Arc<BridgeEngine>>,
    topics: Vec<PinnedTopicRecord>,
) -> Result<Vec<PinnedTopicRecord>, String> {
    let normalized = normalize_pinned_topics(topics);
    let snapshot = {
        let mut st = engine.state.lock().unwrap();
        st.pinned_topics = normalized.clone();
        snapshot_active_account_state(&mut st);
        st.clone()
    };
    let _ = tokio::task::spawn_blocking(move || {
        save_state(&snapshot);
    })
    .await;
    Ok(normalized)
}

pub(crate) fn message_badge(st: &PersistedState) -> i32 {
    let chat = st.chat_badge
        .filter(|(id, _)| st.current_user.as_ref().is_some_and(|user| user.user_id == *id))
        .map_or(0, |(_, count)| count);
    st.unread_notifications.max(0).saturating_add(chat)
}

#[tauri::command]
pub async fn set_unread_badge(
    engine: State<'_, Arc<BridgeEngine>>,
    count: Option<i32>,
    chat_owner: Option<String>,
    chat_count: Option<i32>,
) -> Result<(), String> {
    let (badge, epoch) = {
        let mut st = engine.state.lock().unwrap();
        if let (Some(owner), Some(chat)) = (chat_owner, chat_count) {
            let Some(id) = st.current_user.as_ref()
                .filter(|user| user.username.eq_ignore_ascii_case(&owner))
                .map(|user| user.user_id)
            else { return Ok(()) };
            st.chat_badge = Some((id, chat.max(0)));
        }
        if let Some(value) = count {
            if st.unread_notifications != value {
                st.unread_notifications = value;
                save_state(&st);
            }
        }
        (message_badge(&st), BridgeEngine::next_dock_badge_epoch())
    };
    engine.set_dock_badge_with_epoch(badge, epoch).await;
    Ok(())
}

