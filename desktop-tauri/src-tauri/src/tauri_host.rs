use lindo_core::bridge::{BridgeEngine, UiActivityEventPayload};
use lindo_core::host::{BoxHostFuture, CoreHostBackend, CoreHostHandle};
use serde_json::Value;
use std::sync::{Arc, OnceLock};
use tauri::{AppHandle, Emitter, Listener, Manager};
use tauri_plugin_opener::OpenerExt;

static GLOBAL_TAURI_APP: OnceLock<AppHandle> = OnceLock::new();

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) fn global_tauri_app() -> Option<&'static AppHandle> {
    GLOBAL_TAURI_APP.get()
}

pub struct TauriCoreHost {
    app: AppHandle,
}

impl CoreHostBackend for TauriCoreHost {
    fn emit_json(&self, event: &str, payload: Value) {
        let _ = self.app.emit(event, payload);
    }

    fn open_external_url(&self, url: &str) -> Result<(), String> {
        self.app
            .opener()
            .open_url(url, None::<&str>)
            .map_err(|e| e.to_string())
    }

    fn focus_main_window(&self) {
        crate::focus_main_window(&self.app);
    }

    fn is_main_window_visible(&self) -> bool {
        self.app
            .get_webview_window("main")
            .map(|w| w.is_visible().unwrap_or(true) && !w.is_minimized().unwrap_or(false))
            .unwrap_or(true)
    }

    fn app_version(&self) -> Option<String> {
        self.app
            .config()
            .version
            .clone()
            .or_else(|| Some(env!("CARGO_PKG_VERSION").to_string()))
    }

    fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
        self.app
            .try_state::<Arc<BridgeEngine>>()
            .map(|state| Arc::clone(&*state))
    }

    fn native_webview_call(
        &self,
        method: &str,
        params: Value,
        timeout_secs: u64,
    ) -> BoxHostFuture<'static, Result<Value, String>> {
        #[cfg(target_os = "windows")]
        {
            let app = self.app.clone();
            let method = method.to_owned();
            Box::pin(async move {
                crate::win_webview_bridge::native_call(Some(&app), &method, params, timeout_secs)
                    .await
            })
        }
        #[cfg(target_os = "linux")]
        {
            let app = self.app.clone();
            let method = method.to_owned();
            Box::pin(async move {
                crate::linux_webview_bridge::native_call(Some(&app), &method, params, timeout_secs)
                    .await
            })
        }
        #[cfg(not(any(target_os = "windows", target_os = "linux")))]
        {
            let _ = (method, params, timeout_secs);
            Box::pin(async { Err("native_webview_call unsupported on this target".to_string()) })
        }
    }

    fn ensure_host_cert_pinned_for_url(&self, url: &str) -> BoxHostFuture<'static, ()> {
        #[cfg(target_os = "linux")]
        {
            let url = url.to_owned();
            Box::pin(async move {
                crate::linux_webview_bridge::ensure_host_cert_pinned_for_url(&url).await;
            })
        }
        #[cfg(not(target_os = "linux"))]
        {
            let _ = url;
            Box::pin(async {})
        }
    }
}

pub fn tauri_host(app: &AppHandle) -> CoreHostHandle {
    CoreHostHandle::new(TauriCoreHost { app: app.clone() })
}

pub fn bind_tauri_app(app: &AppHandle) {
    lindo_core::host::register_tokio_handle(tauri::async_runtime::handle().inner().clone());
    #[cfg(target_os = "linux")]
    lindo_core::host::register_linux_webkit_proxy_hook(
        crate::linux_webview_bridge::set_webkit_proxy_port,
    );
    let host = tauri_host(app);
    if GLOBAL_TAURI_APP.set(app.clone()).is_ok() {
        let app_for_evt = app.clone();
        let host_for_evt = host.clone();
        let _ = app.listen("lindo://ui-activity", move |event| {
            if let Ok(payload) = serde_json::from_str::<UiActivityEventPayload>(event.payload()) {
                if let Some(eng) = app_for_evt.try_state::<Arc<BridgeEngine>>() {
                    eng.handle_ui_activity_event(&host_for_evt, payload);
                }
            }
        });
    }
    BridgeEngine::bind_core_host(host);
}
