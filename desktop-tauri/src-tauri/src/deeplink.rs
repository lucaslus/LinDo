// @contract
// Owned state:    none (stateless dispatcher for lindo:// and discourse:// deep links)
// Inputs/Events:  single-instance argv, startup args, macOS RunEvent::Opened
// Forbidden:      emitting auth-notice for lindo://qr-login errors (handled via pending state)
// Log tag:        [desktop.deeplink]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

pub(crate) fn is_supported_deeplink_arg(lower: &str, strict_single_instance: bool) -> bool {
    if strict_single_instance {
        lower.starts_with("discourse://auth_redirect")
            || lower.starts_with("lindo://auth_redirect")
            || lower.starts_with("lindo://qr-login")
    } else {
        lower.starts_with("discourse://") || lower.starts_with("lindo://")
    }
}

pub(crate) async fn handle_incoming_deeplink_async(
    app: &AppHandle,
    eng: &BridgeEngine,
    raw: &str,
    lower: &str,
    emit_completing_false: bool,
) {
    let host = tauri_host(app);
    if let Err(err) = eng.handle_auth_redirect(&host, raw).await {
        if emit_completing_false {
            let _ = app.emit("lindo://auth-completing", false);
        }
        if !lower.starts_with("lindo://qr-login") {
            let _ = app.emit("lindo://auth-notice", err);
        }
    }
}

pub(crate) fn dispatch_deeplink_spawn(
    app: &AppHandle,
    raw: String,
    strict_single_instance: bool,
    emit_err_on_non_linux: bool,
) {
    let lower = raw.to_ascii_lowercase();
    if !is_supported_deeplink_arg(&lower, strict_single_instance) {
        return;
    }
    let app_clone = app.clone();
    tauri::async_runtime::spawn(async move {
        if let Some(eng) = app_clone.try_state::<Arc<BridgeEngine>>() {
            if emit_err_on_non_linux || cfg!(target_os = "linux") {
                handle_incoming_deeplink_async(&app_clone, &eng, &raw, &lower, true).await;
            } else {
                let host = tauri_host(&app_clone);
                let _ = eng.handle_auth_redirect(&host, &raw).await;
            }
        }
    });
}
