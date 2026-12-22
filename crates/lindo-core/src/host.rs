use crate::bridge::BridgeEngine;
use serde::Serialize;
use serde_json::Value;
use std::future::Future;
use std::pin::Pin;
use std::sync::{Arc, OnceLock};

pub type BoxHostFuture<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;

/// Thin platform host boundary bridging `lindo-core` to Desktop Tauri (`AppHandle`),
/// native iOS (`UIKit` / `Swift`), Android (`JNI`), or HarmonyOS (`N-API`) without
/// leaking any GUI framework dependencies into the shared network & verification engine.
pub trait CoreHostBackend: Send + Sync + 'static {
    fn emit_json(&self, event: &str, payload: Value);

    fn open_external_url(&self, url: &str) -> Result<(), String>;

    fn focus_main_window(&self) {}

    fn is_main_window_visible(&self) -> bool {
        true
    }

    fn app_version(&self) -> Option<String> {
        None
    }

    fn bridge_engine(&self) -> Option<Arc<BridgeEngine>>;

    fn native_webview_call(
        &self,
        _method: &str,
        _params: Value,
        _timeout_secs: u64,
    ) -> BoxHostFuture<'static, Result<Value, String>> {
        Box::pin(async { Err("Tauri AppHandle 尚未就绪".to_string()) })
    }

    fn ensure_host_cert_pinned_for_url(&self, _url: &str) -> BoxHostFuture<'static, ()> {
        Box::pin(async {})
    }
}

#[derive(Clone)]
pub struct CoreHostHandle(Arc<dyn CoreHostBackend>);

impl CoreHostHandle {
    pub fn new<B: CoreHostBackend>(backend: B) -> Self {
        Self(Arc::new(backend))
    }

    pub fn from_arc(backend: Arc<dyn CoreHostBackend>) -> Self {
        Self(backend)
    }

    pub fn emit<S: Serialize>(&self, event: &str, payload: S) -> Result<(), String> {
        let value = serde_json::to_value(payload).unwrap_or(Value::Null);
        self.0.emit_json(event, value);
        Ok(())
    }

    pub fn emit_json(&self, event: &str, payload: Value) {
        self.0.emit_json(event, payload);
    }

    pub fn open_external_url(&self, url: &str) -> Result<(), String> {
        self.0.open_external_url(url)
    }

    pub fn focus_main_window(&self) {
        self.0.focus_main_window();
    }

    pub fn is_main_window_visible(&self) -> bool {
        self.0.is_main_window_visible()
    }

    pub fn app_version(&self) -> Option<String> {
        self.0.app_version()
    }

    pub fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
        self.0.bridge_engine()
    }

    pub fn native_webview_call(
        &self,
        method: &str,
        params: Value,
        timeout_secs: u64,
    ) -> BoxHostFuture<'static, Result<Value, String>> {
        self.0.native_webview_call(method, params, timeout_secs)
    }

    pub fn ensure_host_cert_pinned_for_url(&self, url: &str) -> BoxHostFuture<'static, ()> {
        self.0.ensure_host_cert_pinned_for_url(url)
    }
}

static GLOBAL_CORE_HOST: OnceLock<CoreHostHandle> = OnceLock::new();
static GLOBAL_TOKIO_HANDLE: OnceLock<tokio::runtime::Handle> = OnceLock::new();
static FALLBACK_RUNTIME: OnceLock<tokio::runtime::Runtime> = OnceLock::new();

#[cfg(all(target_os = "linux", not(target_env = "ohos")))]
static LINUX_WEBKIT_PROXY_HOOK: OnceLock<fn(u16)> = OnceLock::new();

pub fn register_global_core_host(host: CoreHostHandle) -> bool {
    GLOBAL_CORE_HOST.set(host).is_ok()
}

pub fn global_core_host() -> Option<&'static CoreHostHandle> {
    GLOBAL_CORE_HOST.get()
}

pub fn register_tokio_handle(handle: tokio::runtime::Handle) {
    let _ = GLOBAL_TOKIO_HANDLE.set(handle);
}

pub fn ensure_tokio_runtime_handle() -> tokio::runtime::Handle {
    if let Ok(current) = tokio::runtime::Handle::try_current() {
        return current;
    }
    if let Some(handle) = GLOBAL_TOKIO_HANDLE.get() {
        return handle.clone();
    }
    let rt = FALLBACK_RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .thread_name("lindo-core-rt")
            .enable_all()
            .build()
            .or_else(|err| {
                log::error!("lindo-core multi-thread runtime init failed ({err}); falling back to current-thread runtime");
                tokio::runtime::Builder::new_current_thread()
                    .enable_all()
                    .build()
            })
            .expect("failed to initialize fallback tokio runtime")
    });
    rt.handle().clone()
}

pub fn spawn_async<F>(future: F) -> tokio::task::JoinHandle<F::Output>
where
    F: Future + Send + 'static,
    F::Output: Send + 'static,
{
    ensure_tokio_runtime_handle().spawn(future)
}

#[cfg(all(target_os = "linux", not(target_env = "ohos")))]
pub fn register_linux_webkit_proxy_hook(hook: fn(u16)) {
    let _ = LINUX_WEBKIT_PROXY_HOOK.set(hook);
}

#[cfg(all(target_os = "linux", not(target_env = "ohos")))]
pub(crate) fn set_linux_webkit_proxy_port(port: u16) {
    if let Some(hook) = LINUX_WEBKIT_PROXY_HOOK.get() {
        hook(port);
    }
}
