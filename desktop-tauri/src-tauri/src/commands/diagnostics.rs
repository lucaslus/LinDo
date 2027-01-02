// @contract
// Owned state:    none (read-only memory/ECH diagnostics & native save dialogs)
// Inputs/Events:  get_diag_runtime_snapshot, get_ech_status, recheck_ech_status, export_diagnostic_log, save_binary_file, print_main_webview
// Forbidden:      mutating network policy from diagnostic snapshot calls
// Log tag:        [desktop.diagnostics]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

#[cfg_attr(target_os = "windows", allow(dead_code))]
pub(crate) fn format_native_process_memory_diag(
    platform: &str,
    pid: u32,
    rss_bytes: u64,
    peak_rss_bytes: Option<u64>,
    footprint_bytes: Option<u64>,
) -> String {
    let to_mb = |b: u64| (b as f64) / (1024.0 * 1024.0);
    let mut parts = vec![format!(
        "{platform} host pid={pid} rss={:.1}MB",
        to_mb(rss_bytes)
    )];
    if let Some(peak) = peak_rss_bytes.filter(|&v| v > 0) {
        parts.push(format!("peak={:.1}MB", to_mb(peak)));
    }
    if let Some(fp) = footprint_bytes.filter(|&v| v > 0) {
        parts.push(format!("footprint={:.1}MB", to_mb(fp)));
    }
    parts.join(" ")
}

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) fn parse_linux_proc_status_kb(raw: &str) -> (Option<u64>, Option<u64>) {
    let mut rss = None;
    let mut hwm = None;
    for line in raw.lines() {
        if let Some(rest) = line.strip_prefix("VmRSS:") {
            if let Some(kb) = rest.split_whitespace().next().and_then(|s| s.parse::<u64>().ok()) {
                rss = Some(kb.saturating_mul(1024));
            }
        } else if let Some(rest) = line.strip_prefix("VmHWM:") {
            if let Some(kb) = rest.split_whitespace().next().and_then(|s| s.parse::<u64>().ok()) {
                hwm = Some(kb.saturating_mul(1024));
            }
        }
    }
    (rss, hwm)
}

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) fn parse_linux_proc_statm_rss_bytes(raw: &str, page_size_bytes: u64) -> Option<u64> {
    let rss_pages = raw.split_whitespace().nth(1)?.parse::<u64>().ok()?;
    if rss_pages == 0 || page_size_bytes == 0 {
        return None;
    }
    Some(rss_pages.saturating_mul(page_size_bytes))
}

#[cfg(target_os = "macos")]
pub(crate) fn collect_macos_memory_diag() -> Option<String> {
    extern "C" {
        fn lindo_macos_process_memory(
            rss_bytes: *mut u64,
            peak_rss_bytes: *mut u64,
            footprint_bytes: *mut u64,
        ) -> std::os::raw::c_int;
        fn lindo_macos_process_cpu_ms(
            user_ms: *mut u64,
            sys_ms: *mut u64,
        ) -> std::os::raw::c_int;
    }
    let mut rss = 0u64;
    let mut peak = 0u64;
    let mut footprint = 0u64;
    let rc = unsafe { lindo_macos_process_memory(&mut rss, &mut peak, &mut footprint) };
    if rc != 0 && rss == 0 {
        return None;
    }
    let mut summary = format_native_process_memory_diag(
        "macOS",
        std::process::id(),
        rss,
        (peak > 0).then_some(peak),
        (footprint > 0).then_some(footprint),
    );
    let mut user_ms = 0u64;
    let mut sys_ms = 0u64;
    if unsafe { lindo_macos_process_cpu_ms(&mut user_ms, &mut sys_ms) } == 0 {
        summary.push_str(&format!(
            " cpu={:.1}s(user={:.1}s,sys={:.1}s)",
            (user_ms.saturating_add(sys_ms)) as f64 / 1000.0,
            user_ms as f64 / 1000.0,
            sys_ms as f64 / 1000.0
        ));
    }
    Some(summary)
}

#[cfg(target_os = "linux")]
pub(crate) fn collect_linux_memory_diag() -> Option<String> {
    if let Ok(status) = std::fs::read_to_string("/proc/self/status") {
        let (rss, hwm) = parse_linux_proc_status_kb(&status);
        if let Some(rss_bytes) = rss {
            return Some(format_native_process_memory_diag(
                "Linux",
                std::process::id(),
                rss_bytes,
                hwm,
                None,
            ));
        }
    }
    let statm = std::fs::read_to_string("/proc/self/statm").ok()?;
    let rss_bytes = parse_linux_proc_statm_rss_bytes(&statm, 4096)?;
    Some(format_native_process_memory_diag(
        "Linux",
        std::process::id(),
        rss_bytes,
        None,
        None,
    ))
}

#[tauri::command]
pub async fn get_diag_runtime_snapshot(
    #[cfg_attr(not(target_os = "windows"), allow(unused_variables))] app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
) -> Result<DiagRuntimeSnapshot, String> {
    let mut snapshot = engine.diag_runtime_snapshot();
    snapshot.startup_log = std::fs::read_to_string(legacy::lindo_home_dir().join("startup.log")).unwrap_or_default();
    #[cfg(target_os = "windows")]
    {
        snapshot.memory_diag = win_webview_bridge::collect_windows_memory_diag(&app).await;
    }
    #[cfg(target_os = "macos")]
    {
        snapshot.memory_diag = collect_macos_memory_diag();
    }
    #[cfg(target_os = "linux")]
    {
        snapshot.memory_diag = collect_linux_memory_diag();
    }
    Ok(snapshot)
}

#[tauri::command]
pub async fn clear_network_memory() -> Result<(), String> {
    ech_desktop::clear_network_memory()
}

#[tauri::command]
pub async fn get_ech_status(
    engine: State<'_, Arc<BridgeEngine>>,
) -> Result<ech_desktop::EchDesktopSnapshot, String> {
    let mode_pref = {
        let st = engine.state.lock().unwrap();
        st.preferences.ech_routing_mode.clone()
    };
    Ok(ech_desktop::refresh_status_snapshot(&mode_pref))
}

#[tauri::command]
pub async fn scan_vpn_bypass_clients() -> Result<vpn_bypass::VpnBypassScanReport, String> {
    tauri::async_runtime::spawn_blocking(vpn_bypass::scan_clients)
        .await
        .map_err(|e| format!("检测 VPN 客户端失败：{e}"))
}

#[tauri::command]
pub async fn recheck_ech_status(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
) -> Result<ech_desktop::EchDesktopSnapshot, String> {
    let mode_pref = {
        let st = engine.state.lock().unwrap();
        st.preferences.ech_routing_mode.clone()
    };
    let snap = tauri::async_runtime::spawn_blocking(move || {
        ech_desktop::reconcile_with_mode(ech_desktop::EchRoutingMode::from_pref(&mode_pref))
    })
    .await
    .map_err(|e| format!("重新检测网络路由失败：{e}"))?;
    ech_desktop::notify_ui_ech_updated(&tauri_host(&app), &snap);
    Ok(snap)
}

#[tauri::command]
pub async fn probe_and_recommend_network(
    engine: State<'_, Arc<BridgeEngine>>,
    force: Option<bool>,
) -> Result<serde_json::Value, String> {
    let mode_pref = {
        let st = engine.state.lock().unwrap();
        st.preferences.ech_routing_mode.clone()
    };
    let verify_loop_detected = engine
        .verify_coord
        .lock()
        .unwrap()
        .has_unresolved_ineffective_clearance()
        || engine
            .challenge_loop_detector
            .lock()
            .unwrap()
            .is_loop_detected(lindo_core::bridge::now_epoch_ms());
    let force_probe = force.unwrap_or(true);
    tauri::async_runtime::spawn_blocking(move || {
        ech_desktop::probe_and_recommend_desktop_network_with_loop_state(
            &mode_pref,
            force_probe,
            verify_loop_detected,
        )
    })
    .await
    .map_err(|e| format!("网络模式智能检测失败：{e}"))?
}

#[tauri::command]
pub async fn decide_in_place_network_switch(
    engine: State<'_, Arc<BridgeEngine>>,
    is_background: Option<bool>,
    is_offline: Option<bool>,
    http_status: Option<i32>,
    retry_after_secs: Option<i64>,
    is_cf_challenge: Option<bool>,
    error_text: Option<String>,
    ech_mode: Option<String>,
) -> Result<lindo_core::domains::verify_routing::InPlaceNetworkSwitchDecision, String> {
    let mode_pref = ech_mode.unwrap_or_else(|| {
        let st = engine.state.lock().unwrap();
        st.preferences.ech_routing_mode.clone()
    });
    let snap = ech_desktop::refresh_status_snapshot(&mode_pref);
    let has_ineffective_or_loop = engine
        .verify_coord
        .lock()
        .unwrap()
        .has_unresolved_ineffective_clearance()
        || engine
            .challenge_loop_detector
            .lock()
            .unwrap()
            .is_loop_detected(lindo_core::bridge::now_epoch_ms());
    Ok(
        lindo_core::domains::verify_routing::decide_in_place_network_switch_with_loop_state(
            is_background.unwrap_or(false),
            is_offline.unwrap_or(false),
            http_status.unwrap_or(0),
            retry_after_secs.unwrap_or(0),
            is_cf_challenge.unwrap_or(false),
            error_text.as_deref().unwrap_or(""),
            snap.supported,
            &mode_pref,
            snap.proxy_or_vpn_active,
            snap.vpn_yielded,
            has_ineffective_or_loop,
        ),
    )
}

#[tauri::command]
pub async fn dismiss_reading_sync_verify_hint(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
) -> Result<(), String> {
    engine.dismiss_reading_sync_verify_hint(Some(&tauri_host(&app)), None);
    Ok(())
}

pub(crate) fn sanitize_save_dialog_filename(raw: &str, fallback: &str) -> String {
    let base = Path::new(raw)
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or(fallback);
    let cleaned: String = base
        .chars()
        .map(|c| {
            if matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') || c.is_control() {
                '_'
            } else {
                c
            }
        })
        .collect();
    let trimmed = cleaned.trim().trim_start_matches('.');
    if trimmed.is_empty() {
        fallback.to_string()
    } else {
        trimmed.chars().take(180).collect()
    }
}

pub(crate) async fn reveal_saved_file(app: &AppHandle, saved_path: &Path) {
    let _ = app.opener().reveal_item_in_dir(saved_path);
}

#[cfg(target_os = "macos")]
pub(crate) async fn pick_save_file_path(
    suggested_name: &str,
    initial_dir: &Path,
) -> Result<Option<PathBuf>, String> {
    use std::ffi::{CStr, CString};
    use std::os::raw::{c_char, c_void};

    type SavePanelCb = extern "C" fn(*mut c_void, *const c_char);
    extern "C" {
        fn lindo_macos_pick_save_path(
            suggested_name: *const c_char,
            initial_dir: *const c_char,
            callback: SavePanelCb,
            ctx: *mut c_void,
        );
    }

    extern "C" fn on_panel_result(ctx: *mut c_void, path_ptr: *const c_char) {
        if ctx.is_null() {
            return;
        }
        let sender = unsafe { Box::from_raw(ctx as *mut tokio::sync::oneshot::Sender<Option<PathBuf>>) };
        let picked = if path_ptr.is_null() {
            None
        } else {
            unsafe { CStr::from_ptr(path_ptr) }
                .to_str()
                .ok()
                .filter(|s| !s.is_empty())
                .map(PathBuf::from)
        };
        let _ = sender.send(picked);
    }

    let safe_name = sanitize_save_dialog_filename(suggested_name, "download");
    let c_name = CString::new(safe_name).map_err(|e| format!("文件名无效: {e}"))?;
    let c_dir = CString::new(initial_dir.to_string_lossy().as_ref())
        .map_err(|e| format!("默认目录无效: {e}"))?;
    let (tx, rx) = tokio::sync::oneshot::channel::<Option<PathBuf>>();
    let ctx = Box::into_raw(Box::new(tx)) as *mut c_void;
    unsafe {
        lindo_macos_pick_save_path(c_name.as_ptr(), c_dir.as_ptr(), on_panel_result, ctx);
    }
    rx.await.map_err(|_| "保存文件窗口已关闭".to_string())
}

#[cfg(target_os = "windows")]
pub(crate) async fn pick_save_file_path(
    suggested_name: &str,
    initial_dir: &Path,
) -> Result<Option<PathBuf>, String> {
    let safe_name = sanitize_save_dialog_filename(suggested_name, "download");
    let dir_str = initial_dir.to_string_lossy().to_string();
    tokio::task::spawn_blocking(move || {
        use std::ffi::OsString;
        use std::os::windows::ffi::{OsStrExt, OsStringExt};

        #[repr(C)]
        struct OpenFileNameW {
            l_struct_size: u32,
            hwnd_owner: *mut std::ffi::c_void,
            h_instance: *mut std::ffi::c_void,
            lpstr_filter: *const u16,
            lpstr_custom_filter: *mut u16,
            n_max_cust_filter: u32,
            n_filter_index: u32,
            lpstr_file: *mut u16,
            n_max_file: u32,
            lpstr_file_title: *mut u16,
            n_max_file_title: u32,
            lpstr_initial_dir: *const u16,
            lpstr_title: *const u16,
            flags: u32,
            n_file_offset: u16,
            n_file_extension: u16,
            lpstr_def_ext: *const u16,
            l_cust_data: isize,
            lpfn_hook: *const std::ffi::c_void,
            lp_template_name: *const u16,
            pv_reserved: *mut std::ffi::c_void,
            dw_reserved: u32,
            flags_ex: u32,
        }

        #[link(name = "comdlg32")]
        extern "system" {
            fn GetSaveFileNameW(lpofn: *mut OpenFileNameW) -> i32;
        }

        const OFN_OVERWRITEPROMPT: u32 = 0x0000_0002;
        const OFN_NOCHANGEDIR: u32 = 0x0000_0008;
        const OFN_PATHMUSTEXIST: u32 = 0x0000_0800;

        let mut file_buf = vec![0u16; 32_768];
        let name_wide: Vec<u16> = std::ffi::OsStr::new(&safe_name).encode_wide().collect();
        let copy_len = name_wide.len().min(file_buf.len().saturating_sub(1));
        file_buf[..copy_len].copy_from_slice(&name_wide[..copy_len]);

        let dir_wide: Vec<u16> = std::ffi::OsStr::new(&dir_str)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect();
        let title_wide: Vec<u16> = std::ffi::OsStr::new("选择保存位置")
            .encode_wide()
            .chain(std::iter::once(0))
            .collect();
        let filter_wide: Vec<u16> = std::ffi::OsStr::new("所有文件 (*.*)\0*.*\0\0")
            .encode_wide()
            .collect();

        let mut ofn = OpenFileNameW {
            l_struct_size: std::mem::size_of::<OpenFileNameW>() as u32,
            hwnd_owner: std::ptr::null_mut(),
            h_instance: std::ptr::null_mut(),
            lpstr_filter: filter_wide.as_ptr(),
            lpstr_custom_filter: std::ptr::null_mut(),
            n_max_cust_filter: 0,
            n_filter_index: 1,
            lpstr_file: file_buf.as_mut_ptr(),
            n_max_file: file_buf.len() as u32,
            lpstr_file_title: std::ptr::null_mut(),
            n_max_file_title: 0,
            lpstr_initial_dir: dir_wide.as_ptr(),
            lpstr_title: title_wide.as_ptr(),
            flags: OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR,
            n_file_offset: 0,
            n_file_extension: 0,
            lpstr_def_ext: std::ptr::null(),
            l_cust_data: 0,
            lpfn_hook: std::ptr::null(),
            lp_template_name: std::ptr::null(),
            pv_reserved: std::ptr::null_mut(),
            dw_reserved: 0,
            flags_ex: 0,
        };

        let ok = unsafe { GetSaveFileNameW(&mut ofn) };
        if ok == 0 {
            return Ok(None);
        }
        let end = file_buf.iter().position(|&c| c == 0).unwrap_or(file_buf.len());
        if end == 0 {
            return Ok(None);
        }
        Ok(Some(PathBuf::from(OsString::from_wide(&file_buf[..end]))))
    })
    .await
    .map_err(|e| format!("保存文件窗口异常: {e}"))?
}

#[cfg(not(any(target_os = "macos", target_os = "windows")))]
pub(crate) async fn pick_save_file_path(
    suggested_name: &str,
    initial_dir: &Path,
) -> Result<Option<PathBuf>, String> {
    let safe_name = sanitize_save_dialog_filename(suggested_name, "download");
    let default_target = initial_dir.join(&safe_name);
    let default_str = default_target.to_string_lossy().to_string();
    tokio::task::spawn_blocking(move || {
        for (bin, args) in [
            (
                "zenity",
                vec![
                    "--file-selection".to_string(),
                    "--save".to_string(),
                    "--confirm-overwrite".to_string(),
                    format!("--filename={default_str}"),
                ],
            ),
            (
                "kdialog",
                vec!["--getsavefilename".to_string(), default_str.clone()],
            ),
        ] {
            if let Ok(output) = std::process::Command::new(bin).args(&args).output() {
                if output.status.success() {
                    let chosen = String::from_utf8_lossy(&output.stdout).trim().to_string();
                    return Ok((!chosen.is_empty()).then(|| PathBuf::from(chosen)));
                }
                // User cancelled in dialog (non-zero exit while binary exists)
                return Ok(None);
            }
        }
        Err("系统未安装文件保存对话框组件 (zenity / kdialog)，无法选择保存位置".to_string())
    })
    .await
    .map_err(|e| format!("保存文件窗口异常: {e}"))?
}

pub(crate) async fn move_staged_file_to_destination(staged_path: &Path, destination: &Path) -> Result<(), String> {
    let staged = staged_path.to_path_buf();
    let dest = destination.to_path_buf();
    tokio::task::spawn_blocking(move || {
        if let Some(parent) = dest.parent() {
            std::fs::create_dir_all(parent).map_err(|e| format!("无法创建目标目录: {e}"))?;
        }
        if std::fs::rename(&staged, &dest).is_err() {
            std::fs::copy(&staged, &dest).map_err(|e| format!("保存文件到目标位置失败: {e}"))?;
            let _ = std::fs::remove_file(&staged);
        }
        Ok(())
    })
    .await
    .map_err(|e| format!("保存文件任务异常: {e}"))?
}

#[tauri::command]
pub async fn export_diagnostic_log(
    app: AppHandle,
    file_name: String,
    content: String,
) -> Result<String, String> {
    let safe_name: String = file_name
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.') {
                c
            } else {
                '_'
            }
        })
        .collect();
    let final_name = if safe_name.ends_with(".log") || safe_name.ends_with(".txt") {
        safe_name
    } else {
        format!("{safe_name}.log")
    };
    let downloads_dir = resolve_downloads_dir()?;
    let Some(target_path) = pick_save_file_path(&final_name, &downloads_dir).await? else {
        return Err("CANCELLED".to_string());
    };
    if let Some(parent) = target_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| format!("无法创建导出目录: {e}"))?;
    }
    std::fs::write(&target_path, content.as_bytes())
        .map_err(|e| format!("写入诊断日志失败: {e}"))?;
    reveal_saved_file(&app, &target_path).await;
    Ok(target_path.to_string_lossy().to_string())
}

#[tauri::command]
pub async fn save_binary_file(
    app: AppHandle,
    file_name: String,
    data_base64: String,
) -> Result<Option<String>, String> {
    use base64::Engine as _;
    let bytes = base64::engine::general_purpose::STANDARD
        .decode(data_base64.trim())
        .map_err(|e| format!("文件数据解析失败: {e}"))?;
    let safe_name = sanitize_save_dialog_filename(&file_name, "image.png");
    let downloads_dir = resolve_downloads_dir()?;
    let Some(target_path) = pick_save_file_path(&safe_name, &downloads_dir).await? else {
        return Ok(None);
    };
    if let Some(parent) = target_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| format!("无法创建目标目录: {e}"))?;
    }
    std::fs::write(&target_path, &bytes).map_err(|e| format!("保存文件失败: {e}"))?;
    reveal_saved_file(&app, &target_path).await;
    Ok(Some(target_path.to_string_lossy().to_string()))
}

#[tauri::command]
pub fn print_main_webview(app: AppHandle) -> Result<(), String> {
    let win = app
        .get_webview_window("main")
        .ok_or_else(|| "主窗口未就绪".to_string())?;
    win.print()
        .map_err(|e| format!("无法调起系统打印面板: {e}"))
}

