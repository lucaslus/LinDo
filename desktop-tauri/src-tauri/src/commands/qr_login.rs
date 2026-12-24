// @contract
// Owned state:    none (delegates QR grant generation & pending deeplink ack to BridgeEngine)
// Inputs/Events:  generate_qr_login, clear_pending_qr_deeplink
// Forbidden:      persisting OTP tokens in plain desktop logs
// Log tag:        [desktop.qr_login]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

#[tauri::command]
pub fn clear_pending_qr_deeplink(engine: State<'_, Arc<BridgeEngine>>) {
    engine.clear_pending_qr_deeplink();
}

#[tauri::command]
pub async fn generate_qr_login(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
) -> Result<QrLoginGrantDto, String> {
    engine.create_qr_login(&tauri_host(&app)).await
}
