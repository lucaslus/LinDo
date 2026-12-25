// @contract
// Owned state:    none (delegates account/verify state transitions to BridgeEngine)
// Inputs/Events:  site_verify, start_browser_auth, update_current_user, switch_account, logout_account, qr/manual auth commands
// Forbidden:      mutating session_generation outside BridgeEngine
// Log tag:        [desktop.account]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

#[tauri::command]
pub async fn site_verify(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    login: bool,
    is_dark: bool,
    manual: Option<bool>,
    force_refresh: Option<bool>,
) -> Result<bool, String> {
    let host = tauri_host(&app);
    engine
        .verify_or_login_with_options(
            &host,
            login,
            is_dark,
            manual.unwrap_or(true),
            force_refresh.unwrap_or(false),
        )
        .await
}

#[tauri::command]
pub async fn start_browser_auth(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
) -> Result<String, String> {
    engine.start_browser_one_click_auth(&tauri_host(&app))
}

#[tauri::command]
pub async fn update_current_user(
    engine: State<'_, Arc<BridgeEngine>>,
    profile: UserProfile,
) -> Result<(), String> {
    engine.refresh_active_profile(profile).await
}

#[tauri::command]
pub async fn clear_expired_notice(engine: State<'_, Arc<BridgeEngine>>) -> Result<(), String> {
    let mut st = engine.state.lock().unwrap();
    st.expired_username = None;
    save_state(&st);
    Ok(())
}

#[tauri::command]
pub async fn switch_account(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    username: String,
) -> Result<bool, String> {
    engine.switch_saved_account(&tauri_host(&app), &username).await
}

#[tauri::command]
pub async fn logout_account(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    remove_saved: bool,
) -> Result<(), String> {
    engine.logout(&tauri_host(&app), remove_saved).await
}

#[tauri::command]
pub async fn remove_saved_account(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    username: String,
) -> Result<(), String> {
    engine.remove_saved_account(&tauri_host(&app), &username).await
}

#[tauri::command]
pub async fn add_account_web_login(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    is_dark: bool,
) -> Result<bool, String> {
    engine.add_account_via_web(&tauri_host(&app), is_dark).await
}

#[tauri::command]
pub async fn import_manual_credential(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    raw_input: String,
    is_dark: bool,
) -> Result<bool, String> {
    engine
        .import_manual_credential(&tauri_host(&app), &raw_input, is_dark)
        .await
}

#[tauri::command]
pub async fn open_in_app_forum_panel(
    engine: State<'_, Arc<BridgeEngine>>,
    url: String,
    is_dark: bool,
    compact: Option<bool>,
) -> Result<(), String> {
    engine
        .open_forum_web_panel(&url, is_dark, compact.unwrap_or(false))
        .await
}

#[tauri::command]
pub async fn switch_to_force_direct_and_retry_site_window(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
) -> Result<ech_desktop::EchDesktopSnapshot, String> {
    Ok(engine.switch_site_window_to_force_direct(&tauri_host(&app)).await)
}

#[tauri::command]
pub async fn switch_network_mode_and_retry_site_window(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    target_mode: String,
) -> Result<ech_desktop::EchDesktopSnapshot, String> {
    Ok(engine
        .switch_site_window_network_mode(&tauri_host(&app), &target_mode)
        .await)
}

