use crate::ffi::call_sync_str;
use crate::ffi::{lindo_core_notify_ui_activity, lindo_core_set_foreground};
use crate::host_webview_ffi::{
    lindo_core_complete_webview_command, lindo_core_notify_network_changed,
};
use jni::objects::{JClass, JString};
use jni::sys::{jboolean, jlong, jstring, JNI_TRUE};
use jni::JNIEnv;
use std::ffi::CString;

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
    let ptrs: [usize; 28] = [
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
