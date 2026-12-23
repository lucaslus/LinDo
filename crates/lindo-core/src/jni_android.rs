use crate::ffi::{
    call_sync_str, lindo_core_cancel, lindo_core_invoke, lindo_core_notify_ui_activity,
    lindo_core_set_foreground, lindo_core_start,
};
use crate::host_webview_ffi::{
    lindo_core_complete_webview_command, lindo_core_notify_network_changed,
    lindo_core_register_webview_executor,
};
use crate::sync::SafeMutex;
use jni::objects::{GlobalRef, JClass, JObject, JString, JValue};
use jni::sys::{jboolean, jint, jlong, jstring, JNI_TRUE};
use jni::{JNIEnv, JavaVM};
use std::ffi::{c_char, c_void, CStr, CString};
use std::sync::OnceLock;

static JNI_VM: OnceLock<JavaVM> = OnceLock::new();
static JNI_CORE_CALLBACK: OnceLock<SafeMutex<Option<GlobalRef>>> = OnceLock::new();
static JNI_WEBVIEW_EXECUTOR: OnceLock<SafeMutex<Option<GlobalRef>>> = OnceLock::new();

fn core_callback_slot() -> &'static SafeMutex<Option<GlobalRef>> {
    JNI_CORE_CALLBACK.get_or_init(|| SafeMutex::new(None))
}

fn webview_executor_slot() -> &'static SafeMutex<Option<GlobalRef>> {
    JNI_WEBVIEW_EXECUTOR.get_or_init(|| SafeMutex::new(None))
}

fn cstr_lossy(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    Some(unsafe { CStr::from_ptr(ptr) }.to_string_lossy().into_owned())
}

extern "C" fn jni_on_core_event(
    _ctx: *mut c_void,
    call_id: u64,
    event_or_error_utf8: *const c_char,
    payload_json_utf8: *const c_char,
) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let Some(vm) = JNI_VM.get() else {
            return;
        };
        let cb_ref = { core_callback_slot().lock().unwrap().clone() };
        let Some(cb_ref) = cb_ref else {
            return;
        };
        let Ok(mut env) = vm.attach_current_thread_permanently() else {
            return;
        };
        let evt_opt = cstr_lossy(event_or_error_utf8);
        let payload = cstr_lossy(payload_json_utf8).unwrap_or_else(|| "null".to_string());
        let _ = env.with_local_frame(16, |env| -> jni::errors::Result<()> {
            let evt_obj: JObject<'_> = match evt_opt {
                Some(s) => env
                    .new_string(&s)
                    .map(JObject::from)
                    .unwrap_or_else(|_| JObject::null()),
                None => JObject::null(),
            };
            let payload_str = env.new_string(&payload)?;
            let _ = env.call_method(
                cb_ref.as_obj(),
                "onCoreEvent",
                "(JLjava/lang/String;Ljava/lang/String;)V",
                &[
                    JValue::Long(call_id as jlong),
                    JValue::Object(&evt_obj),
                    JValue::Object(&JObject::from(payload_str)),
                ],
            );
            if env.exception_check().unwrap_or(false) {
                let _ = env.exception_clear();
            }
            Ok(())
        });
    }));
}

extern "C" fn jni_on_open_url(_ctx: *mut c_void, url_utf8: *const c_char) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let Some(vm) = JNI_VM.get() else {
            return -1;
        };
        let cb_ref = { core_callback_slot().lock().unwrap().clone() };
        let Some(cb_ref) = cb_ref else {
            return -1;
        };
        let Some(url) = cstr_lossy(url_utf8) else {
            return -1;
        };
        let Ok(mut env) = vm.attach_current_thread_permanently() else {
            return -1;
        };
        env.with_local_frame(16, |env| -> jni::errors::Result<i32> {
            let url_str = env.new_string(&url)?;
            let res = env.call_method(
                cb_ref.as_obj(),
                "onOpenUrl",
                "(Ljava/lang/String;)Z",
                &[JValue::Object(&JObject::from(url_str))],
            );
            if env.exception_check().unwrap_or(false) {
                let _ = env.exception_clear();
                return Ok(-1);
            }
            Ok(match res.and_then(|v| v.z()) {
                Ok(true) => 0,
                _ => -1,
            })
        })
        .unwrap_or(-1)
    }))
    .unwrap_or(-1)
}

extern "C" fn jni_on_webview_command(
    _ctx: *mut c_void,
    req_id: u64,
    method_utf8: *const c_char,
    params_json_utf8: *const c_char,
    timeout_ms: u64,
) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let Some(vm) = JNI_VM.get() else {
            return;
        };
        let exec_ref = { webview_executor_slot().lock().unwrap().clone() };
        let Some(exec_ref) = exec_ref else {
            return;
        };
        let Ok(mut env) = vm.attach_current_thread_permanently() else {
            return;
        };
        let method = cstr_lossy(method_utf8).unwrap_or_default();
        let params = cstr_lossy(params_json_utf8).unwrap_or_else(|| "{}".to_string());
        let _ = env.with_local_frame(16, |env| -> jni::errors::Result<()> {
            let method_str = env.new_string(&method)?;
            let params_str = env.new_string(&params)?;
            let _ = env.call_method(
                exec_ref.as_obj(),
                "onWebViewCommand",
                "(JLjava/lang/String;Ljava/lang/String;J)V",
                &[
                    JValue::Long(req_id as jlong),
                    JValue::Object(&JObject::from(method_str)),
                    JValue::Object(&JObject::from(params_str)),
                    JValue::Long(timeout_ms as jlong),
                ],
            );
            if env.exception_check().unwrap_or(false) {
                let _ = env.exception_clear();
            }
            Ok(())
        });
    }));
}

fn new_jstring(env: &JNIEnv<'_>, text: &str) -> jstring {
    match env.new_string(text) {
        Ok(s) => s.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

fn read_jstring(env: &mut JNIEnv<'_>, value: &JString<'_>) -> String {
    if value.is_null() {
        return String::new();
    }
    match env.get_string(value) {
        Ok(s) => s.to_string_lossy().into_owned(),
        Err(_) => {
            if env.exception_check().unwrap_or(false) {
                let _ = env.exception_clear();
            }
            String::new()
        }
    }
}

fn into_sanitized_cstring(raw: &str) -> CString {
    if !raw.as_bytes().contains(&0) {
        if let Ok(cs) = CString::new(raw) {
            return cs;
        }
    }
    CString::new(raw.replace('\0', "")).unwrap_or_else(|_| CString::new("").unwrap())
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCallSync<'local>(
    mut env: JNIEnv<'local>,
    _cls: JClass<'local>,
    cmd: JString<'local>,
    args_json: JString<'local>,
) -> jstring {
    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let cmd_str = read_jstring(&mut env, &cmd);
        let args_str = read_jstring(&mut env, &args_json);
        call_sync_str(&cmd_str, &args_str)
    }))
    .unwrap_or_else(|_| "{\"ok\":false,\"error\":\"rust panic in nativeCallSync\"}".to_string());
    new_jstring(&env, &result)
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeSetForeground<'local>(
    _env: JNIEnv<'local>,
    _cls: JClass<'local>,
    active: jboolean,
) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        lindo_core_set_foreground(if active == JNI_TRUE { 1 } else { 0 });
    }));
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeNotifyUiActivity<
    'local,
>(
    mut env: JNIEnv<'local>,
    _cls: JClass<'local>,
    activity_json: JString<'local>,
) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let raw = read_jstring(&mut env, &activity_json);
        let cs = into_sanitized_cstring(&raw);
        lindo_core_notify_ui_activity(cs.as_ptr());
    }));
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeNotifyNetworkChanged<
    'local,
>(
    mut env: JNIEnv<'local>,
    _cls: JClass<'local>,
    network_snapshot_json: JString<'local>,
) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let raw = read_jstring(&mut env, &network_snapshot_json);
        let cs = into_sanitized_cstring(&raw);
        lindo_core_notify_network_changed(cs.as_ptr());
    }));
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeStartCore<'local>(
    mut env: JNIEnv<'local>,
    _cls: JClass<'local>,
    app_data_dir: JString<'local>,
    app_version: JString<'local>,
    callback_obj: JObject<'local>,
) -> jint {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if callback_obj.is_null() {
            return -1;
        }
        if JNI_VM.get().is_none() {
            if let Ok(vm) = env.get_java_vm() {
                let _ = JNI_VM.set(vm);
            }
        }
        let Ok(new_cb) = env.new_global_ref(&callback_obj) else {
            return -1;
        };
        let data_dir = read_jstring(&mut env, &app_data_dir);
        let version = read_jstring(&mut env, &app_version);
        let data_cs = into_sanitized_cstring(&data_dir);
        let ver_cs = into_sanitized_cstring(&version);
        let old_cb = {
            let mut slot = core_callback_slot().lock().unwrap();
            slot.replace(new_cb)
        };
        let rc = lindo_core_start(
            data_cs.as_ptr(),
            ver_cs.as_ptr(),
            std::ptr::null_mut(),
            Some(jni_on_core_event),
            Some(jni_on_open_url),
        );
        if rc < 0 {
            let mut slot = core_callback_slot().lock().unwrap();
            *slot = old_cb;
        }
        rc
    }))
    .unwrap_or(-1)
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeInvokeCore<'local>(
    mut env: JNIEnv<'local>,
    _cls: JClass<'local>,
    call_id: jlong,
    cmd: JString<'local>,
    args_json: JString<'local>,
) -> jint {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if call_id <= 0 {
            return -1;
        }
        let cmd_str = read_jstring(&mut env, &cmd);
        let args_str = read_jstring(&mut env, &args_json);
        let cmd_cs = into_sanitized_cstring(&cmd_str);
        let args_cs = into_sanitized_cstring(if args_str.trim().is_empty() {
            "{}"
        } else {
            &args_str
        });
        lindo_core_invoke(call_id as u64, cmd_cs.as_ptr(), args_cs.as_ptr())
    }))
    .unwrap_or(-1)
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCancelCore<'local>(
    _env: JNIEnv<'local>,
    _cls: JClass<'local>,
    call_id: jlong,
) -> jint {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if call_id <= 0 {
            return 0;
        }
        lindo_core_cancel(call_id as u64)
    }))
    .unwrap_or(-1)
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeRegisterWebViewExecutor<
    'local,
>(
    env: JNIEnv<'local>,
    _cls: JClass<'local>,
    executor_obj: JObject<'local>,
) -> jint {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if JNI_VM.get().is_none() {
            if let Ok(vm) = env.get_java_vm() {
                let _ = JNI_VM.set(vm);
            }
        }
        if executor_obj.is_null() {
            let rc = lindo_core_register_webview_executor(std::ptr::null_mut(), None);
            if rc >= 0 {
                *webview_executor_slot().lock().unwrap() = None;
            }
            return rc;
        }
        let Ok(new_exec) = env.new_global_ref(&executor_obj) else {
            return -1;
        };
        let old_exec = {
            let mut slot = webview_executor_slot().lock().unwrap();
            slot.replace(new_exec)
        };
        let rc = lindo_core_register_webview_executor(
            std::ptr::null_mut(),
            Some(jni_on_webview_command),
        );
        if rc < 0 {
            let mut slot = webview_executor_slot().lock().unwrap();
            *slot = old_exec;
        }
        rc
    }))
    .unwrap_or(-1)
}

#[no_mangle]
pub extern "system" fn Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCompleteWebViewCommand<
    'local,
>(
    mut env: JNIEnv<'local>,
    _cls: JClass<'local>,
    req_id: jlong,
    ok: jboolean,
    result_or_err_json: JString<'local>,
) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if req_id <= 0 {
            return;
        }
        let raw = read_jstring(&mut env, &result_or_err_json);
        let cs = into_sanitized_cstring(&raw);
        lindo_core_complete_webview_command(
            req_id as u64,
            if ok == JNI_TRUE { 1 } else { 0 },
            cs.as_ptr(),
        );
    }));
}

/// Anchors every JNI (`NativeEchBridge`) and pure C-ABI (`lindo_ech_*`) function from `lindo_ech`
/// so linkers retain them inside a single consolidated `cdylib`.
#[no_mangle]
pub extern "C" fn lindo_core_abi_symbol_anchor() -> usize {
    let ptrs: [usize; 37] = [
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCallSync as *const () as usize,
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeSetForeground as *const () as usize,
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeNotifyUiActivity as *const ()
            as usize,
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeNotifyNetworkChanged as *const ()
            as usize,
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeStartCore as *const () as usize,
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeInvokeCore as *const () as usize,
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCancelCore as *const () as usize,
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeRegisterWebViewExecutor as *const ()
            as usize,
        Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCompleteWebViewCommand as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeGenerateCaJson as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeStartGateway as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeStartGatewayWithMode as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeSetRouteMode as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeSetBrowserMajorVersion as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeStopGateway as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeUpdateNetwork as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeCanBindNetwork as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeVerifyLeafDer as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeRotateStickyIp as *const ()
            as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeRotateStickyIpForChallenge
            as *const () as usize,
        lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeGetStatusJson as *const ()
            as usize,
        lindo_ech::lindo_ech_free_string as *const () as usize,
        lindo_ech::lindo_ech_generate_ca_json as *const () as usize,
        lindo_ech::lindo_ech_start_gateway as *const () as usize,
        lindo_ech::lindo_ech_start_gateway_with_mode as *const () as usize,
        lindo_ech::lindo_ech_set_route_mode as *const () as usize,
        lindo_ech::lindo_ech_update_network as *const () as usize,
        lindo_ech::lindo_ech_can_bind_network as *const () as usize,
        lindo_ech::lindo_ech_set_browser_major_version as *const () as usize,
        lindo_ech::lindo_ech_notify_network_changed as *const () as usize,
        lindo_ech::lindo_ech_get_route_mode as *const () as usize,
        lindo_ech::lindo_ech_stop_gateway as *const () as usize,
        lindo_ech::lindo_ech_verify_leaf_der as *const () as usize,
        lindo_ech::lindo_ech_should_mitm_host as *const () as usize,
        lindo_ech::lindo_ech_rotate_sticky_ip as *const () as usize,
        lindo_ech::lindo_ech_rotate_sticky_ip_for_challenge as *const () as usize,
        lindo_ech::lindo_ech_get_status_json as *const () as usize,
    ];
    let mut sum = crate::lindo_core_c_abi_symbol_anchor();
    #[cfg(target_os = "android")]
    {
        sum ^= std::hint::black_box(
            lindo_ech::Java_do_1_linux_lindo_ech_NativeEchBridge_nativeTakeSessionEvidence
                as *const () as usize,
        );
    }
    for addr in ptrs {
        sum ^= std::hint::black_box(addr);
    }
    sum
}

#[cfg(test)]
mod tests {
    use super::lindo_core_abi_symbol_anchor;

    #[test]
    fn symbol_anchor_links_all_ech_jni_and_c_abi_exports() {
        assert_ne!(lindo_core_abi_symbol_anchor(), 0);
    }
}
