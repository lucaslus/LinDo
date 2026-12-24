use serde_json::Value;
use std::cell::Cell;
use std::collections::HashMap;
use std::ffi::{c_char, c_void, CStr, CString};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Condvar, Mutex, OnceLock};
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

struct ExecutorState {
    active: Option<RegisteredExecutor>,
    generation: u64,
    in_flight_by_gen: HashMap<u64, usize>,
}

static WEBVIEW_EXECUTOR: OnceLock<(Mutex<ExecutorState>, Condvar)> = OnceLock::new();
static PENDING_WEBVIEW_CALLS: OnceLock<Mutex<HashMap<u64, oneshot::Sender<Result<Value, String>>>>> =
    OnceLock::new();
static NEXT_WEBVIEW_REQ_ID: AtomicU64 = AtomicU64::new(1);

thread_local! {
    static IN_WEBVIEW_DISPATCH_CALLBACK: Cell<usize> = const { Cell::new(0) };
}

pub(crate) fn is_in_webview_dispatch_callback() -> bool {
    IN_WEBVIEW_DISPATCH_CALLBACK.with(|d| d.get() > 0)
}

fn executor_slot() -> &'static (Mutex<ExecutorState>, Condvar) {
    WEBVIEW_EXECUTOR.get_or_init(|| {
        (
            Mutex::new(ExecutorState {
                active: None,
                generation: 1,
                in_flight_by_gen: HashMap::new(),
            }),
            Condvar::new(),
        )
    })
}

struct InFlightDispatchGuard {
    generation: u64,
}

impl Drop for InFlightDispatchGuard {
    fn drop(&mut self) {
        IN_WEBVIEW_DISPATCH_CALLBACK.with(|d| d.set(d.get().saturating_sub(1)));
        let (lock, cvar) = executor_slot();
        let mut guard = lock.lock().unwrap_or_else(|p| p.into_inner());
        if let Some(cnt) = guard.in_flight_by_gen.get_mut(&self.generation) {
            *cnt = cnt.saturating_sub(1);
            if *cnt == 0 {
                guard.in_flight_by_gen.remove(&self.generation);
                cvar.notify_all();
            }
        }
    }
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
        .0
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .active
        .is_some()
}

/// Registers (or clears when `cmd_cb` is `None`) the host WebView command callback used by FFI hosts.
/// When clearing or replacing, waits for any in-flight `cmd_cb` invocation on other threads to return
/// before returning so the host may safely free the previous `user_ctx`. Returns `0` on success.
#[no_mangle]
pub extern "C" fn lindo_core_register_webview_executor(
    user_ctx: *mut c_void,
    cmd_cb: Option<LindoCoreWebViewCommandCallback>,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        // Reject re-entrant register/unregister from inside ANY active WebView or FFI host callback
        // BEFORE locking so cross-domain quiesce never deadlocks.
        if is_in_webview_dispatch_callback() || crate::ffi::is_in_ffi_host_callback() {
            return -4;
        }
        let clearing = cmd_cb.is_none();
        let (lock, cvar) = executor_slot();
        {
            let mut guard = lock.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
            let prev_gen = guard.generation;
            guard.active = cmd_cb.map(|cb| RegisteredExecutor {
                user_ctx: user_ctx as usize,
                cmd_cb: cb,
            });
            guard.generation = prev_gen.saturating_add(1);
            while guard
                .in_flight_by_gen
                .iter()
                .any(|(&g, &cnt)| g <= prev_gen && cnt > 0)
            {
                guard = cvar
                    .wait(guard)
                    .unwrap_or_else(|poisoned| poisoned.into_inner());
            }
        }
        if clearing {
            let drained: Vec<_> = {
                let mut map = pending_calls_map()
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner());
                map.drain().map(|(_, tx)| tx).collect()
            };
            for tx in drained {
                let _ = tx.send(Err("Native WebView executor unregistered".to_string()));
            }
        }
        0
    }))
    .unwrap_or(-99)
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
        let snapshot = optional_cstr_to_string(network_snapshot_json_utf8);
        lindo_ech::notify_network_changed();
        crate::ffi::notify_ffi_host_network_changed(snapshot);
    }));
}

struct PendingWebViewCallGuard {
    req_id: u64,
}

impl Drop for PendingWebViewCallGuard {
    fn drop(&mut self) {
        let mut map = pending_calls_map()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        map.remove(&self.req_id);
    }
}

/// Dispatches an async WebView command through the registered host executor callback without holding
/// any synchronous lock across `.await`.
pub async fn dispatch_webview_command(
    method: &str,
    params: Value,
    timeout_secs: u64,
) -> Result<Value, String> {
    let (executor, dispatch_guard) = {
        let (lock, _) = executor_slot();
        let mut guard = lock.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        let Some(exec) = guard.active else {
            return Err("Native WebView executor is not registered".to_string());
        };
        let gen = guard.generation;
        *guard.in_flight_by_gen.entry(gen).or_insert(0) += 1;
        IN_WEBVIEW_DISPATCH_CALLBACK.with(|d| d.set(d.get().saturating_add(1)));
        (exec, InFlightDispatchGuard { generation: gen })
    };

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
    // Ensures `req_id` is always removed from `PENDING_WEBVIEW_CALLS` on completion, timeout,
    // cancellation, or dropped future.
    let _pending_guard = PendingWebViewCallGuard { req_id };

    let method_c = to_sanitized_cstring(method);
    let params_json = serde_json::to_string(&params).unwrap_or_else(|_| "{}".to_string());
    let params_c = to_sanitized_cstring(&params_json);
    let timeout_ms = timeout_secs.saturating_mul(1_000);

    // Zero locks are held while invoking the host callback so synchronous/re-entrant completions never deadlock.
    // `dispatch_guard` keeps `in_flight > 0` strictly across the synchronous FFI callback and drops immediately after.
    (executor.cmd_cb)(
        executor.user_ctx as *mut c_void,
        req_id,
        method_c.as_ptr(),
        params_c.as_ptr(),
        timeout_ms,
    );
    drop(dispatch_guard);

    let wait_budget = Duration::from_secs(timeout_secs).saturating_add(Duration::from_secs(3));
    match tokio::time::timeout(wait_budget, rx).await {
        Ok(Ok(res)) => res,
        Ok(Err(_)) => Err("Native WebView command channel closed".to_string()),
        Err(_) => Err(format!("Native WebView command timed out: {method}")),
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

    #[tokio::test]
    async fn webview_executor_dropped_future_cleans_pending_map_via_raii_guard() {
        let _guard = test_executor_lock().lock().await;
        LAST_TIMED_OUT_REQ_ID.store(0, Ordering::SeqCst);
        assert_eq!(
            lindo_core_register_webview_executor(std::ptr::null_mut(), Some(mock_ignore_executor)),
            0
        );

        {
            let fut = dispatch_webview_command("evaluate", json!({ "script": "1" }), 30);
            let _ = tokio::time::timeout(Duration::from_millis(25), fut).await;
        }
        let cancelled_req_id = LAST_TIMED_OUT_REQ_ID.load(Ordering::SeqCst);
        assert_ne!(cancelled_req_id, 0);
        assert!(
            !pending_calls_map().lock().unwrap().contains_key(&cancelled_req_id),
            "dropped/cancelled future must immediately remove its req_id from pending map"
        );

        lindo_core_register_webview_executor(std::ptr::null_mut(), None);
    }

    #[tokio::test]
    async fn webview_executor_unregister_drains_pending_calls_cleanly() {
        let _guard = test_executor_lock().lock().await;
        assert_eq!(
            lindo_core_register_webview_executor(std::ptr::null_mut(), Some(mock_ignore_executor)),
            0
        );

        let pending_task = tokio::spawn(async {
            dispatch_webview_command("evaluate", json!({ "script": "1" }), 30).await
        });
        tokio::time::sleep(Duration::from_millis(25)).await;
        assert_eq!(lindo_core_register_webview_executor(std::ptr::null_mut(), None), 0);

        let err = pending_task.await.unwrap().unwrap_err();
        assert!(err.contains("unregistered"), "{err}");
        assert!(pending_calls_map().lock().unwrap().is_empty());
    }

    #[tokio::test]
    async fn webview_executor_reentrant_register_returns_minus4_without_deadlock() {
        use std::sync::atomic::AtomicI32;
        static REENTRANT_RC: AtomicI32 = AtomicI32::new(0);

        extern "C" fn reentrant_register_exec(
            _user_ctx: *mut c_void,
            req_id: u64,
            _method_utf8: *const c_char,
            _params_json_utf8: *const c_char,
            _timeout_ms: u64,
        ) {
            // Attempting to unregister/replace executor from inside `cmd_cb` MUST fail immediately
            // with `-4` instead of deadlocking or letting the host free a live `user_ctx`.
            let rc = lindo_core_register_webview_executor(std::ptr::null_mut(), None);
            REENTRANT_RC.store(rc, Ordering::SeqCst);
            let ok_json = CString::new("{\"ok\":true}").unwrap();
            lindo_core_complete_webview_command(req_id, 1, ok_json.as_ptr());
        }

        let _guard = test_executor_lock().lock().await;
        REENTRANT_RC.store(0, Ordering::SeqCst);
        assert_eq!(
            lindo_core_register_webview_executor(std::ptr::null_mut(), Some(reentrant_register_exec)),
            0
        );
        let res = dispatch_webview_command("status", json!({}), 5).await.unwrap();
        assert_eq!(res["ok"], true);
        assert_eq!(REENTRANT_RC.load(Ordering::SeqCst), -4);
        assert_eq!(lindo_core_register_webview_executor(std::ptr::null_mut(), None), 0);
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
