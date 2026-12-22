use serde_json::Value;
use std::collections::HashMap;
use std::ffi::{c_char, c_void, CStr, CString};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;
use tokio::sync::oneshot;

/// Platform WebView command callback invoked by `lindo-core` when an asynchronous `BridgeEngine`
/// flow needs the host WebView (Android `android.webkit.WebView`, HarmonyOS `ArkWeb`, iOS
/// `WKWebView`) to execute JavaScript or read/mutate cookies on the host UI thread.
pub type LindoCoreWebViewCommandCallback = extern "C" fn(
    user_ctx: *mut c_void,
    req_id: u64,
    method_utf8: *const c_char,
    params_json_utf8: *const c_char,
    timeout_ms: u64,
);

#[derive(Clone, Copy)]
struct RegisteredExecutor {
    user_ctx: usize,
    cmd_cb: LindoCoreWebViewCommandCallback,
}

static WEBVIEW_EXECUTOR: OnceLock<Mutex<Option<RegisteredExecutor>>> = OnceLock::new();
static PENDING_WEBVIEW_CALLS: OnceLock<Mutex<HashMap<u64, oneshot::Sender<Result<Value, String>>>>> =
    OnceLock::new();
static NEXT_WEBVIEW_REQ_ID: AtomicU64 = AtomicU64::new(1);

fn executor_slot() -> &'static Mutex<Option<RegisteredExecutor>> {
    WEBVIEW_EXECUTOR.get_or_init(|| Mutex::new(None))
}

fn pending_calls_map() -> &'static Mutex<HashMap<u64, oneshot::Sender<Result<Value, String>>>> {
    PENDING_WEBVIEW_CALLS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn to_sanitized_cstring(raw: &str) -> CString {
    if !raw.as_bytes().contains(&0) {
        if let Ok(cs) = CString::new(raw) {
            return cs;
        }
    }
    let clean = raw.replace('\0', "");
    CString::new(clean).unwrap_or_else(|_| CString::new("").unwrap())
}

fn optional_cstr_to_string(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .ok()
        .map(ToOwned::to_owned)
}

pub fn has_webview_executor() -> bool {
    executor_slot()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .is_some()
}

/// Registers (or clears when `cmd_cb` is `None`) the host WebView command callback used by FFI hosts.
/// Returns `0` on success.
#[no_mangle]
pub extern "C" fn lindo_core_register_webview_executor(
    user_ctx: *mut c_void,
    cmd_cb: Option<LindoCoreWebViewCommandCallback>,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let mut guard = executor_slot()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        *guard = cmd_cb.map(|cb| RegisteredExecutor {
            user_ctx: user_ctx as usize,
            cmd_cb: cb,
        });
        0
    }))
    .unwrap_or(-1)
}

/// Completes a pending WebView command previously dispatched via [`LindoCoreWebViewCommandCallback`].
/// Unknown, duplicate, or already-timed-out `req_id` values are silently ignored so late host
/// callbacks during WebView teardown or timeout races remain idempotent and crash-free.
#[no_mangle]
pub extern "C" fn lindo_core_complete_webview_command(
    req_id: u64,
    ok: i32,
    result_or_err_json_utf8: *const c_char,
) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let tx_opt = {
            let mut map = pending_calls_map()
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            map.remove(&req_id)
        };
        let Some(tx) = tx_opt else {
            return;
        };

        let raw_payload = optional_cstr_to_string(result_or_err_json_utf8);
        let outcome = if ok != 0 {
            match raw_payload {
                None => Ok(Value::Null),
                Some(text) => {
                    let trimmed = text.trim();
                    if trimmed.is_empty() {
                        Ok(Value::Null)
                    } else {
                        serde_json::from_str::<Value>(trimmed)
                            .map_err(|e| format!("Invalid WebView result JSON: {e}"))
                    }
                }
            }
        } else {
            let err_msg = raw_payload
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .and_then(|s| {
                    serde_json::from_str::<Value>(s).ok().and_then(|val| {
                        val.as_str()
                            .map(ToOwned::to_owned)
                            .or_else(|| {
                                val.get("error")
                                    .and_then(Value::as_str)
                                    .map(ToOwned::to_owned)
                            })
                            .or_else(|| {
                                val.get("message")
                                    .and_then(Value::as_str)
                                    .map(ToOwned::to_owned)
                            })
                    })
                })
                .or_else(|| {
                    raw_payload
                        .as_deref()
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(ToOwned::to_owned)
                })
                .unwrap_or_else(|| "Native WebView command failed".to_string());
            Err(err_msg)
        };

        let _ = tx.send(outcome);
    }));
}

/// Notifies `lindo-core` and `native-ech` that OS connectivity / proxy / route changed.
#[no_mangle]
pub extern "C" fn lindo_core_notify_network_changed(network_snapshot_json_utf8: *const c_char) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let _snapshot = optional_cstr_to_string(network_snapshot_json_utf8);
        lindo_ech::notify_network_changed();
    }));
}

/// Dispatches an async WebView command through the registered host executor callback without holding
/// any synchronous lock across `.await`.
pub async fn dispatch_webview_command(
    method: &str,
    params: Value,
    timeout_secs: u64,
) -> Result<Value, String> {
    let executor = {
        let guard = executor_slot()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        *guard
    }
    .ok_or_else(|| "Native WebView executor is not registered".to_string())?;

    let req_id = {
        let mut id = NEXT_WEBVIEW_REQ_ID.fetch_add(1, Ordering::Relaxed);
        if id == 0 {
            id = NEXT_WEBVIEW_REQ_ID.fetch_add(1, Ordering::Relaxed);
        }
        id
    };

    let (tx, rx) = oneshot::channel();
    {
        let mut map = pending_calls_map()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        map.insert(req_id, tx);
    }

    let method_c = to_sanitized_cstring(method);
    let params_json = serde_json::to_string(&params).unwrap_or_else(|_| "{}".to_string());
    let params_c = to_sanitized_cstring(&params_json);
    let timeout_ms = timeout_secs.saturating_mul(1_000);

    // Zero locks are held while invoking the host callback so synchronous/re-entrant completions never deadlock.
    (executor.cmd_cb)(
        executor.user_ctx as *mut c_void,
        req_id,
        method_c.as_ptr(),
        params_c.as_ptr(),
        timeout_ms,
    );

    let wait_budget = Duration::from_secs(timeout_secs).saturating_add(Duration::from_secs(3));
    match tokio::time::timeout(wait_budget, rx).await {
        Ok(Ok(res)) => res,
        Ok(Err(_)) => Err("Native WebView command channel closed".to_string()),
        Err(_) => {
            let mut map = pending_calls_map()
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            map.remove(&req_id);
            Err(format!("Native WebView command timed out: {method}"))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    static TEST_EXECUTOR_LOCK: OnceLock<tokio::sync::Mutex<()>> = OnceLock::new();

    fn test_executor_lock() -> &'static tokio::sync::Mutex<()> {
        TEST_EXECUTOR_LOCK.get_or_init(|| tokio::sync::Mutex::new(()))
    }

    extern "C" fn mock_success_executor(
        user_ctx: *mut c_void,
        req_id: u64,
        method_utf8: *const c_char,
        params_json_utf8: *const c_char,
        timeout_ms: u64,
    ) {
        let method = unsafe { CStr::from_ptr(method_utf8) }.to_str().unwrap().to_owned();
        let params: Value =
            serde_json::from_str(unsafe { CStr::from_ptr(params_json_utf8) }.to_str().unwrap())
                .unwrap();
        let tag = user_ctx as usize;
        std::thread::spawn(move || {
            let payload = CString::new(
                json!({
                    "method": method,
                    "echo": params["echo"],
                    "timeoutMs": timeout_ms,
                    "ctxTag": tag,
                })
                .to_string(),
            )
            .unwrap();
            lindo_core_complete_webview_command(req_id, 1, payload.as_ptr());
        });
    }

    extern "C" fn mock_error_executor(
        _user_ctx: *mut c_void,
        req_id: u64,
        _method_utf8: *const c_char,
        _params_json_utf8: *const c_char,
        _timeout_ms: u64,
    ) {
        let err_json = CString::new(json!({ "error": "ERR_WEBVIEW_RECYCLED" }).to_string()).unwrap();
        lindo_core_complete_webview_command(req_id, 0, err_json.as_ptr());
    }

    static LAST_TIMED_OUT_REQ_ID: AtomicU64 = AtomicU64::new(0);

    extern "C" fn mock_ignore_executor(
        _user_ctx: *mut c_void,
        req_id: u64,
        _method_utf8: *const c_char,
        _params_json_utf8: *const c_char,
        _timeout_ms: u64,
    ) {
        LAST_TIMED_OUT_REQ_ID.store(req_id, Ordering::SeqCst);
    }

    #[tokio::test]
    async fn webview_executor_unregistered_returns_clear_error() {
        let _guard = test_executor_lock().lock().await;
        assert_eq!(lindo_core_register_webview_executor(std::ptr::null_mut(), None), 0);

        let err = dispatch_webview_command("status", json!({}), 2)
            .await
            .unwrap_err();
        assert!(err.contains("not registered"), "{err}");
    }

    #[tokio::test]
    async fn webview_executor_async_roundtrip_delivers_json_without_holding_locks() {
        let _guard = test_executor_lock().lock().await;
        assert_eq!(
            lindo_core_register_webview_executor(42usize as *mut c_void, Some(mock_success_executor)),
            0
        );

        let out = dispatch_webview_command("evaluate", json!({ "echo": "ok-123" }), 5)
            .await
            .unwrap();
        assert_eq!(out["method"], "evaluate");
        assert_eq!(out["echo"], "ok-123");
        assert_eq!(out["timeoutMs"], 5_000);
        assert_eq!(out["ctxTag"], 42);

        lindo_core_register_webview_executor(std::ptr::null_mut(), None);
    }

    #[tokio::test]
    async fn webview_executor_reentrant_error_callback_completes_without_deadlock() {
        let _guard = test_executor_lock().lock().await;
        assert_eq!(
            lindo_core_register_webview_executor(std::ptr::null_mut(), Some(mock_error_executor)),
            0
        );

        let err = dispatch_webview_command("cookies", json!({}), 5)
            .await
            .unwrap_err();
        assert_eq!(err, "ERR_WEBVIEW_RECYCLED");

        lindo_core_register_webview_executor(std::ptr::null_mut(), None);
    }

    #[tokio::test]
    async fn webview_executor_timeout_cleans_pending_map_and_ignores_late_completion() {
        let _guard = test_executor_lock().lock().await;
        LAST_TIMED_OUT_REQ_ID.store(0, Ordering::SeqCst);
        assert_eq!(
            lindo_core_register_webview_executor(std::ptr::null_mut(), Some(mock_ignore_executor)),
            0
        );

        // 0s request timeout -> 3s Rust wait budget. Wait cleanly and verify cleanup + late-completion idempotency.
        let err = dispatch_webview_command("navigate", json!({ "url": "https://linux.do/about" }), 0)
            .await
            .unwrap_err();
        assert!(err.contains("timed out"), "{err}");

        let stale_req_id = LAST_TIMED_OUT_REQ_ID.load(Ordering::SeqCst);
        assert_ne!(stale_req_id, 0);
        assert!(
            !pending_calls_map().lock().unwrap().contains_key(&stale_req_id),
            "timed-out request must be removed from pending map"
        );

        // Late callback + unknown req_id must remain completely harmless no-ops.
        let late_json = CString::new(json!({ "late": true }).to_string()).unwrap();
        lindo_core_complete_webview_command(stale_req_id, 1, late_json.as_ptr());
        lindo_core_complete_webview_command(u64::MAX, 0, std::ptr::null());

        lindo_core_register_webview_executor(std::ptr::null_mut(), None);
    }

    #[test]
    fn notify_network_changed_handles_null_and_json_snapshot_safely() {
        lindo_core_notify_network_changed(std::ptr::null());
        let snap = CString::new(
            json!({
                "network_type": "wifi",
                "net_handle": 100,
                "has_validated_internet": true
            })
            .to_string(),
        )
        .unwrap();
        lindo_core_notify_network_changed(snap.as_ptr());
    }
}
