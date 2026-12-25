// @contract
// Owned state:    none (thin Tauri bootstrap payload command)
// Inputs/Events:  bootstrap_state
// Forbidden:      bypassing BridgeEngine session state
// Log tag:        [desktop.bootstrap]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct AccountSummary {
    profile: UserProfile,
    needs_login: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct BootstrapState {
    pub(crate) current_user: Option<UserProfile>,
    pub(crate) expired_username: Option<String>,
    pub(crate) unread_notifications: i32,
    pub(crate) saved_accounts: Vec<AccountSummary>,
    pub(crate) preferences: UserPreferences,
    pub(crate) read_floors: HashMap<String, i32>,
    pub(crate) last_viewed_floors_by_owner: HashMap<String, String>,
    pub(crate) drafts: HashMap<String, LocalDraftRecord>,
    pub(crate) pinned_topics: Vec<PinnedTopicRecord>,
}

impl From<&PersistedState> for BootstrapState {
    fn from(state: &PersistedState) -> Self {
        Self {
            current_user: state.current_user.clone(),
            expired_username: state.expired_username.clone(),
            unread_notifications: state.unread_notifications,
            saved_accounts: state.saved_accounts.iter().map(|account| AccountSummary {
                profile: account.profile.clone(),
                needs_login: account.needs_login,
            }).collect(),
            preferences: state.preferences.clone(),
            read_floors: state.read_floors.clone(),
            last_viewed_floors_by_owner: state.last_viewed_floors_by_owner.clone(),
            drafts: state.drafts.clone(),
            pinned_topics: state.pinned_topics.clone(),
        }
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BootstrapPayload {
    pub is_authorized: bool,
    pub recent_browser_login_ms: u64,
    pub session_generation: u64,
    state: BootstrapState,
    pub platform: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub pending_qr_deeplink: Option<serde_json::Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub pending_qr_deeplink_error: Option<String>,
}

#[tauri::command]
pub async fn bootstrap_state(engine: State<'_, Arc<BridgeEngine>>) -> Result<BootstrapPayload, String> {
    #[cfg(target_os = "macos")]
    {
        static POST_UPDATE_CLEANUP: std::sync::Once = std::sync::Once::new();
        POST_UPDATE_CLEANUP.call_once(|| {
            if std::env::var_os(macos_update::BACKUP_ENV).is_some() {
                tokio::task::spawn_blocking(|| {
                    if let Some(target) = find_running_macos_app_bundle() {
                        macos_update::cleanup_previous_bundle(&target);
                    }
                });
            }
        });
    }
    engine.spawn_warmup();
    let recent_browser_login_ms = engine.recent_browser_login_ms(std::time::Instant::now());
    let snapshot = BootstrapState::from(&*engine.state.lock().unwrap());
    let is_authorized = snapshot.current_user.is_some();
    let platform = if cfg!(target_os = "macos") {
        "macos"
    } else if cfg!(target_os = "windows") {
        "windows"
    } else {
        "linux"
    }
    .to_string();
    let (pending_qr_deeplink, pending_qr_deeplink_error) = engine.take_pending_qr_deeplink();
    Ok(BootstrapPayload {
        is_authorized,
        recent_browser_login_ms,
        session_generation: engine.current_session_generation(),
        state: snapshot,
        platform,
        pending_qr_deeplink,
        pending_qr_deeplink_error,
    })
}
