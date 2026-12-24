// @contract
// Owned state:    NATIVE_FFI_HOST, START_INIT_LOCK, ACTIVE_CALL_SEQ, IN_FFI_HOST_CALLBACK
// Inputs/Events:  NativeFfiHost, InFlightFfiCallbackGuard, C-string & JSON argument helpers
// Forbidden:      taking START_INIT_LOCK before checking TLS re-entrancy guard
// Log tag:        [ffi.guard]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib ffi::tests

use super::*;

pub(super) fn sanitize_cstring(s: &str) -> CString {
    if s.as_bytes().contains(&0) {
        CString::new(s.replace('\0', "")).unwrap_or_else(|_| CString::new("").unwrap())
    } else {
        CString::new(s).unwrap_or_else(|_| CString::new("").unwrap())
    }
}

pub(super) fn sanitize_cstring_owned(mut s: String) -> CString {
    if s.as_bytes().contains(&0) {
        s = s.replace('\0', "");
    }
    CString::new(s).unwrap_or_else(|_| CString::new("").unwrap())
}

#[inline]
pub(super) fn arg_i32_clamped(args: &Value, key: &str, default: i32) -> i32 {
    args.get(key)
        .and_then(Value::as_i64)
        .map(|v| v.clamp(i32::MIN as i64, i32::MAX as i64) as i32)
        .unwrap_or(default)
}

pub type LindoCoreEventCallback = extern "C" fn(
    user_ctx: *mut c_void,
    call_id: u64,
    event_or_error_utf8: *const c_char,
    payload_json_utf8: *const c_char,
);

pub type LindoCoreOpenUrlCallback =
    extern "C" fn(user_ctx: *mut c_void, url_utf8: *const c_char) -> i32;

pub(super) struct SendUserCtx(pub(super) *mut c_void);
unsafe impl Send for SendUserCtx {}
unsafe impl Sync for SendUserCtx {}

thread_local! {
    pub(super) static IN_FFI_HOST_CALLBACK: Cell<usize> = const { Cell::new(0) };
}

pub(crate) fn is_in_ffi_host_callback() -> bool {
    IN_FFI_HOST_CALLBACK.with(|d| d.get() > 0)
}

pub(super) struct FfiCallbacks {
    pub(super) user_ctx: SendUserCtx,
    pub(super) event_cb: LindoCoreEventCallback,
    pub(super) open_url_cb: Option<LindoCoreOpenUrlCallback>,
    pub(super) generation: u64,
    pub(super) in_flight_by_gen: HashMap<u64, usize>,
}

pub(super) enum ActiveCallSlot {
    Starting,
    CancelledBeforeStart,
    Running(tokio::task::AbortHandle),
}

pub(super) static ACTIVE_CALL_SEQ: AtomicU64 = AtomicU64::new(1);

pub(super) struct NativeFfiHost {
    pub(super) callbacks: Mutex<FfiCallbacks>,
    pub(super) callbacks_cvar: Condvar,
    pub(super) active_calls: SafeMutex<HashMap<u64, (u64, ActiveCallSlot)>>,
    pub(super) app_version: Option<String>,
    pub(super) foreground_visible: AtomicBool,
    pub(super) engine: Arc<BridgeEngine>,
}

pub(super) struct InFlightFfiCallbackGuard<'a> {
    pub(super) host: &'a NativeFfiHost,
    pub(super) generation: u64,
}

impl Drop for InFlightFfiCallbackGuard<'_> {
    fn drop(&mut self) {
        IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get().saturating_sub(1)));
        let mut guard = self
            .host
            .callbacks
            .lock()
            .unwrap_or_else(|p| p.into_inner());
        if let Some(cnt) = guard.in_flight_by_gen.get_mut(&self.generation) {
            *cnt = cnt.saturating_sub(1);
            if *cnt == 0 {
                guard.in_flight_by_gen.remove(&self.generation);
                self.host.callbacks_cvar.notify_all();
            }
        }
    }
}

impl NativeFfiHost {
    pub(super) fn invoke_callback_owned(
        &self,
        call_id: u64,
        event_or_error: Option<&str>,
        payload_json: String,
    ) {
        let evt_c = event_or_error.map(sanitize_cstring);
        let payload_c = sanitize_cstring_owned(payload_json);
        let evt_ptr = evt_c.as_ref().map_or(ptr::null(), |c| c.as_ptr());
        let (cb, ctx, _guard) = {
            let mut guard = self.callbacks.lock().unwrap_or_else(|p| p.into_inner());
            let gen = guard.generation;
            *guard.in_flight_by_gen.entry(gen).or_insert(0) += 1;
            IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get().saturating_add(1)));
            (
                guard.event_cb,
                guard.user_ctx.0,
                InFlightFfiCallbackGuard {
                    host: self,
                    generation: gen,
                },
            )
        };
        cb(ctx, call_id, evt_ptr, payload_c.as_ptr());
    }
}

impl CoreHostBackend for NativeFfiHost {
    fn emit_json(&self, event: &str, payload: Value) {
        let text = serde_json::to_string(&payload).unwrap_or_else(|_| "null".to_string());
        self.invoke_callback_owned(0, Some(event), text);
    }

    fn open_external_url(&self, url: &str) -> Result<(), String> {
        let (open_url_cb, ctx, _guard) = {
            let mut guard = self.callbacks.lock().unwrap_or_else(|p| p.into_inner());
            let Some(cb) = guard.open_url_cb else {
                return Err("未配置系统浏览器打开回调".to_string());
            };
            let gen = guard.generation;
            *guard.in_flight_by_gen.entry(gen).or_insert(0) += 1;
            IN_FFI_HOST_CALLBACK.with(|d| d.set(d.get().saturating_add(1)));
            (
                cb,
                guard.user_ctx.0,
                InFlightFfiCallbackGuard {
                    host: self,
                    generation: gen,
                },
            )
        };
        let url_c = CString::new(url).map_err(|_| "无效的授权链接".to_string())?;
        let rc = open_url_cb(ctx, url_c.as_ptr());
        if rc == 0 {
            Ok(())
        } else {
            Err("无法打开系统浏览器，请使用站内登录或跨端扫码登录".to_string())
        }
    }

    fn is_main_window_visible(&self) -> bool {
        self.foreground_visible.load(Ordering::Acquire)
    }

    fn app_version(&self) -> Option<String> {
        self.app_version.clone()
    }

    fn bridge_engine(&self) -> Option<Arc<BridgeEngine>> {
        Some(Arc::clone(&self.engine))
    }

    fn native_webview_call(
        &self,
        method: &str,
        params: Value,
        timeout_secs: u64,
    ) -> BoxHostFuture<'static, Result<Value, String>> {
        let method = method.to_owned();
        Box::pin(async move {
            crate::host_webview_ffi::dispatch_webview_command(&method, params, timeout_secs).await
        })
    }
}

pub(super) static NATIVE_FFI_HOST: OnceLock<Arc<NativeFfiHost>> = OnceLock::new();
pub(super) static START_INIT_LOCK: SafeMutex<()> = SafeMutex::new(());

pub(super) fn cstr_to_string(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .ok()
        .map(|s| s.to_string())
}

pub(super) fn optional_cstr_checked(ptr: *const c_char) -> Result<Option<String>, ()> {
    if ptr.is_null() {
        return Ok(None);
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map(|s| Some(s.to_string()))
        .map_err(|_| ())
}

