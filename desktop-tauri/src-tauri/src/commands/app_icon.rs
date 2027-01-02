// @contract
// Owned state:    none (native Dock / Win32 HICON & AUMID icon application)
// Inputs/Events:  apply_native_desktop_icon, set_desktop_app_icon
// Forbidden:      blocking async executor with unbounded image resizing
// Log tag:        [desktop.app_icon]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

pub(crate) fn scale_rgba_icon_bgra(
    rgba: &[u8],
    src_w: u32,
    src_h: u32,
    dst_w: u32,
    dst_h: u32,
) -> Option<Vec<u8>> {
    if src_w == 0 || src_h == 0 || dst_w == 0 || dst_h == 0 {
        return None;
    }
    let sw = src_w as usize;
    let sh = src_h as usize;
    let dw = dst_w as usize;
    let dh = dst_h as usize;
    let expected_len = sw.checked_mul(sh)?.checked_mul(4)?;
    if rgba.len() != expected_len {
        return None;
    }
    let out_len = dw.checked_mul(dh)?.checked_mul(4)?;
    let mut out = vec![0u8; out_len];
    if sw == dw && sh == dh {
        for (src, dst) in rgba.chunks_exact(4).zip(out.chunks_exact_mut(4)) {
            dst[0] = src[2]; // B
            dst[1] = src[1]; // G
            dst[2] = src[0]; // R
            dst[3] = src[3]; // A
        }
        return Some(out);
    }
    for dy in 0..dh {
        let y0 = (dy * sh) / dh;
        let y1 = (((dy + 1) * sh + dh - 1) / dh).max(y0 + 1).min(sh);
        for dx in 0..dw {
            let x0 = (dx * sw) / dw;
            let x1 = (((dx + 1) * sw + dw - 1) / dw).max(x0 + 1).min(sw);
            let mut sum_r = 0.0f64;
            let mut sum_g = 0.0f64;
            let mut sum_b = 0.0f64;
            let mut sum_a = 0.0f64;
            let mut count = 0.0f64;
            for sy in y0..y1 {
                for sx in x0..x1 {
                    let i = (sy * sw + sx) * 4;
                    let a = rgba[i + 3] as f64 / 255.0;
                    sum_r += rgba[i] as f64 * a;
                    sum_g += rgba[i + 1] as f64 * a;
                    sum_b += rgba[i + 2] as f64 * a;
                    sum_a += a;
                    count += 1.0;
                }
            }
            let out_a = (sum_a / count * 255.0).round().clamp(0.0, 255.0) as u8;
            let (out_r, out_g, out_b) = if sum_a > 1e-6 {
                (
                    (sum_r / sum_a).round().clamp(0.0, 255.0) as u8,
                    (sum_g / sum_a).round().clamp(0.0, 255.0) as u8,
                    (sum_b / sum_a).round().clamp(0.0, 255.0) as u8,
                )
            } else {
                (0, 0, 0)
            };
            let di = (dy * dw + dx) * 4;
            out[di] = out_b;
            out[di + 1] = out_g;
            out[di + 2] = out_r;
            out[di + 3] = out_a;
        }
    }
    Some(out)
}

#[cfg(target_os = "windows")]
pub(crate) static WIN_MAIN_CUSTOM_HICONS: std::sync::Mutex<(isize, isize)> = std::sync::Mutex::new((0, 0));

#[cfg(target_os = "windows")]
pub(crate) fn create_win32_hicon_from_rgba(
    rgba: &[u8],
    src_w: u32,
    src_h: u32,
    target_w: u32,
    target_h: u32,
) -> Option<isize> {
    use core::ffi::c_void;

    #[repr(C)]
    #[allow(non_snake_case)]
    struct BitmapInfoHeader {
        biSize: u32,
        biWidth: i32,
        biHeight: i32,
        biPlanes: u16,
        biBitCount: u16,
        biCompression: u32,
        biSizeImage: u32,
        biXPelsPerMeter: i32,
        biYPelsPerMeter: i32,
        biClrUsed: u32,
        biClrImportant: u32,
    }

    #[repr(C)]
    #[allow(non_snake_case)]
    struct IconInfo {
        fIcon: i32,
        xHotspot: u32,
        yHotspot: u32,
        hbmMask: *mut c_void,
        hbmColor: *mut c_void,
    }

    #[link(name = "gdi32")]
    extern "system" {
        fn CreateDIBSection(
            hdc: *mut c_void,
            lpbmi: *const BitmapInfoHeader,
            usage: u32,
            ppvBits: *mut *mut c_void,
            hSection: *mut c_void,
            offset: u32,
        ) -> *mut c_void;
        fn CreateBitmap(
            nWidth: i32,
            nHeight: i32,
            nPlanes: u32,
            nBitCount: u32,
            lpBits: *const c_void,
        ) -> *mut c_void;
        fn DeleteObject(ho: *mut c_void) -> i32;
    }

    #[link(name = "user32")]
    extern "system" {
        fn CreateIconIndirect(piconinfo: *const IconInfo) -> *mut c_void;
    }

    const BI_RGB: u32 = 0;
    const DIB_RGB_COLORS: u32 = 0;

    let bgra = scale_rgba_icon_bgra(rgba, src_w, src_h, target_w, target_h)?;
    let bmi = BitmapInfoHeader {
        biSize: std::mem::size_of::<BitmapInfoHeader>() as u32,
        biWidth: target_w as i32,
        biHeight: -(target_h as i32), // top-down DIB matching row-major BGRA buffer
        biPlanes: 1,
        biBitCount: 32,
        biCompression: BI_RGB,
        biSizeImage: bgra.len() as u32,
        biXPelsPerMeter: 0,
        biYPelsPerMeter: 0,
        biClrUsed: 0,
        biClrImportant: 0,
    };

    unsafe {
        let mut bits_ptr: *mut c_void = std::ptr::null_mut();
        let hbm_color = CreateDIBSection(
            std::ptr::null_mut(),
            &bmi,
            DIB_RGB_COLORS,
            &mut bits_ptr,
            std::ptr::null_mut(),
            0,
        );
        if hbm_color.is_null() || bits_ptr.is_null() {
            if !hbm_color.is_null() {
                DeleteObject(hbm_color);
            }
            return None;
        }
        std::ptr::copy_nonoverlapping(bgra.as_ptr(), bits_ptr as *mut u8, bgra.len());

        let hbm_mask = CreateBitmap(target_w as i32, target_h as i32, 1, 1, std::ptr::null());
        if hbm_mask.is_null() {
            DeleteObject(hbm_color);
            return None;
        }

        let info = IconInfo {
            fIcon: 1,
            xHotspot: 0,
            yHotspot: 0,
            hbmMask: hbm_mask,
            hbmColor: hbm_color,
        };
        let hicon = CreateIconIndirect(&info);
        DeleteObject(hbm_color);
        DeleteObject(hbm_mask);
        if hicon.is_null() {
            None
        } else {
            Some(hicon as isize)
        }
    }
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn build_windows_ico_from_rgba(rgba: &[u8], src_w: u32, src_h: u32) -> Result<Vec<u8>, String> {
    const ICON_DIMS: [u32; 6] = [16, 24, 32, 48, 64, 256];
    let mut frames: Vec<(u32, Vec<u8>)> = Vec::with_capacity(ICON_DIMS.len());
    for &dim in &ICON_DIMS {
        let top_down_bgra = scale_rgba_icon_bgra(rgba, src_w, src_h, dim, dim)
            .ok_or_else(|| format!("缩放 {dim}x{dim} Windows 图标帧失败"))?;
        let row_bytes = (dim as usize) * 4;
        let xor_len = row_bytes * (dim as usize);
        let and_stride = (((dim + 31) / 32) * 4) as usize;
        let and_len = and_stride * (dim as usize);
        let mut frame = Vec::with_capacity(40 + xor_len + and_len);
        // BITMAPINFOHEADER (40 bytes) — height is doubled because ICO DIB includes XOR + AND masks.
        frame.extend_from_slice(&40u32.to_le_bytes());
        frame.extend_from_slice(&(dim as i32).to_le_bytes());
        frame.extend_from_slice(&((dim * 2) as i32).to_le_bytes());
        frame.extend_from_slice(&1u16.to_le_bytes()); // biPlanes
        frame.extend_from_slice(&32u16.to_le_bytes()); // biBitCount
        frame.extend_from_slice(&0u32.to_le_bytes()); // BI_RGB
        frame.extend_from_slice(&((xor_len + and_len) as u32).to_le_bytes());
        frame.extend_from_slice(&0i32.to_le_bytes()); // biXPelsPerMeter
        frame.extend_from_slice(&0i32.to_le_bytes()); // biYPelsPerMeter
        frame.extend_from_slice(&0u32.to_le_bytes()); // biClrUsed
        frame.extend_from_slice(&0u32.to_le_bytes()); // biClrImportant
        // Bottom-up 32-bit BGRA XOR mask.
        for y in (0..dim as usize).rev() {
            let start = y * row_bytes;
            frame.extend_from_slice(&top_down_bgra[start..start + row_bytes]);
        }
        // 1-bpp AND mask (0 = use 32-bit alpha channel directly).
        frame.resize(40 + xor_len + and_len, 0u8);
        frames.push((dim, frame));
    }

    let count = frames.len();
    let header_len = 6 + count * 16;
    let total_len: usize = header_len + frames.iter().map(|(_, f)| f.len()).sum::<usize>();
    let mut ico = Vec::with_capacity(total_len);
    ico.extend_from_slice(&[0u8, 0u8, 1u8, 0u8]); // reserved=0, type=1 (ICO)
    ico.extend_from_slice(&(count as u16).to_le_bytes());

    let mut offset = header_len as u32;
    for (dim, frame) in &frames {
        let byte_dim = if *dim >= 256 { 0u8 } else { *dim as u8 };
        ico.push(byte_dim); // bWidth
        ico.push(byte_dim); // bHeight
        ico.push(0u8); // bColorCount
        ico.push(0u8); // bReserved
        ico.extend_from_slice(&1u16.to_le_bytes()); // wPlanes
        ico.extend_from_slice(&32u16.to_le_bytes()); // wBitCount
        ico.extend_from_slice(&(frame.len() as u32).to_le_bytes()); // dwBytesInRes
        ico.extend_from_slice(&offset.to_le_bytes()); // dwImageOffset
        offset += frame.len() as u32;
    }
    for (_, frame) in &frames {
        ico.extend_from_slice(frame);
    }
    Ok(ico)
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn resolve_windows_taskbar_app_user_model_props(
    normalized_key: &str,
    ico_path: Option<&Path>,
    exe_path: &Path,
) -> (String, String, String, String) {
    let clean_key = normalized_key.trim().to_ascii_lowercase();
    let exe_str = exe_path.display().to_string();
    let relaunch_cmd = format!("\"{exe_str}\"");
    if clean_key.is_empty() || clean_key == "emblem_amber" || (clean_key == "emblem_auto" && ico_path.is_none()) {
        return (
            "do.linux.lindo".to_string(),
            format!("{exe_str},0"),
            relaunch_cmd,
            "Lindo".to_string(),
        );
    }
    let icon_resource = ico_path
        .map(|p| format!("{},0", p.display()))
        .unwrap_or_else(|| format!("{exe_str},0"));
    (
        format!("do.linux.lindo.icon.{clean_key}"),
        icon_resource,
        relaunch_cmd,
        "Lindo".to_string(),
    )
}

#[cfg(target_os = "windows")]
pub(crate) fn write_windows_app_icon_ico(normalized_key: &str, img: &tauri::image::Image<'_>) -> Option<PathBuf> {
    let ico_bytes = build_windows_ico_from_rgba(img.rgba(), img.width(), img.height()).ok()?;
    let path = legacy::lindo_home_dir()
        .join("app-icons")
        .join(format!("{normalized_key}.ico"));
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let tmp = path.with_extension("ico.tmp");
    if std::fs::write(&tmp, &ico_bytes).is_ok() {
        let _ = std::fs::rename(&tmp, &path);
        return Some(path);
    }
    None
}

#[cfg(target_os = "windows")]
pub(crate) fn sync_windows_app_user_model_properties(
    w: &tauri::WebviewWindow,
    normalized_key: &str,
    ico_path: Option<&Path>,
) {
    use core::ffi::c_void;

    #[repr(C)]
    struct Guid {
        data1: u32,
        data2: u16,
        data3: u16,
        data4: [u8; 8],
    }

    #[repr(C)]
    struct PropertyKey {
        fmtid: Guid,
        pid: u32,
    }

    #[repr(C)]
    struct PropVariant {
        vt: u16,
        w_reserved1: u16,
        w_reserved2: u16,
        w_reserved3: u16,
        ptr: *mut c_void,
        pad: usize,
    }

    #[repr(C)]
    struct IPropertyStoreVtbl {
        query_interface: unsafe extern "system" fn(*mut c_void, *const Guid, *mut *mut c_void) -> i32,
        add_ref: unsafe extern "system" fn(*mut c_void) -> u32,
        release: unsafe extern "system" fn(*mut c_void) -> u32,
        get_count: unsafe extern "system" fn(*mut c_void, *mut u32) -> i32,
        get_at: unsafe extern "system" fn(*mut c_void, u32, *mut PropertyKey) -> i32,
        get_value: unsafe extern "system" fn(*mut c_void, *const PropertyKey, *mut PropVariant) -> i32,
        set_value: unsafe extern "system" fn(*mut c_void, *const PropertyKey, *const PropVariant) -> i32,
        commit: unsafe extern "system" fn(*mut c_void) -> i32,
    }

    #[repr(C)]
    struct IPropertyStore {
        vtbl: *const IPropertyStoreVtbl,
    }

    #[link(name = "shell32")]
    extern "system" {
        fn SHGetPropertyStoreForWindow(
            hwnd: *mut c_void,
            riid: *const Guid,
            ppv: *mut *mut c_void,
        ) -> i32;
    }

    const IID_IPROPERTY_STORE: Guid = Guid {
        data1: 0x886D_8EEB,
        data2: 0x8CF2,
        data3: 0x4446,
        data4: [0x8D, 0x02, 0xCD, 0xBA, 0x1D, 0xBD, 0xCF, 0x99],
    };
    const FMTID_APP_USER_MODEL: Guid = Guid {
        data1: 0x9F4C_2855,
        data2: 0x9F79,
        data3: 0x4B39,
        data4: [0xA8, 0xD0, 0xE1, 0xD4, 0x2D, 0xE1, 0xD5, 0xF3],
    };
    const VT_LPWSTR: u16 = 31;

    let Ok(hwnd) = w.hwnd() else {
        return;
    };
    let Ok(exe_path) = std::env::current_exe() else {
        return;
    };
    let (app_id, icon_res, relaunch_cmd, display_name) =
        resolve_windows_taskbar_app_user_model_props(normalized_key, ico_path, &exe_path);

    let set_str = |store: *mut IPropertyStore, pid: u32, val: &str| {
        let mut wide: Vec<u16> = val.encode_utf16().chain(std::iter::once(0)).collect();
        let pv = PropVariant {
            vt: VT_LPWSTR,
            w_reserved1: 0,
            w_reserved2: 0,
            w_reserved3: 0,
            ptr: wide.as_mut_ptr() as *mut c_void,
            pad: 0,
        };
        let key = PropertyKey {
            fmtid: Guid {
                data1: FMTID_APP_USER_MODEL.data1,
                data2: FMTID_APP_USER_MODEL.data2,
                data3: FMTID_APP_USER_MODEL.data3,
                data4: FMTID_APP_USER_MODEL.data4,
            },
            pid,
        };
        unsafe {
            let vtbl = &*(*store).vtbl;
            let _ = (vtbl.set_value)(store as *mut c_void, &key, &pv);
        }
    };

    unsafe {
        let mut raw_store: *mut c_void = std::ptr::null_mut();
        if SHGetPropertyStoreForWindow(hwnd.0 as *mut c_void, &IID_IPROPERTY_STORE, &mut raw_store) != 0
            || raw_store.is_null()
        {
            return;
        }
        let store = raw_store as *mut IPropertyStore;
        set_str(store, 5, &app_id); // PKEY_AppUserModel_ID
        set_str(store, 2, &relaunch_cmd); // PKEY_AppUserModel_RelaunchCommand
        set_str(store, 3, &icon_res); // PKEY_AppUserModel_RelaunchIconResource
        set_str(store, 4, &display_name); // PKEY_AppUserModel_RelaunchDisplayNameResource
        let vtbl = &*(*store).vtbl;
        let _ = (vtbl.commit)(raw_store);
        let _ = (vtbl.release)(raw_store);
    }
}

#[cfg(target_os = "windows")]
pub(crate) fn sync_windows_taskbar_and_small_icon(w: &tauri::WebviewWindow, img: &tauri::image::Image<'_>) {
    use core::ffi::c_void;

    #[link(name = "user32")]
    extern "system" {
        fn GetSystemMetrics(nIndex: i32) -> i32;
        fn SendMessageW(hWnd: *mut c_void, Msg: u32, wParam: usize, lParam: isize) -> isize;
        fn DestroyIcon(hIcon: *mut c_void) -> i32;
    }

    const WM_SETICON: u32 = 0x0080;
    const ICON_SMALL: usize = 0;
    const ICON_BIG: usize = 1;
    const SM_CXICON: i32 = 11;
    const SM_CYICON: i32 = 12;
    const SM_CXSMICON: i32 = 49;
    const SM_CYSMICON: i32 = 50;

    let Ok(hwnd) = w.hwnd() else {
        return;
    };
    let (big_w, big_h, sm_w, sm_h) = unsafe {
        (
            GetSystemMetrics(SM_CXICON).max(32) as u32,
            GetSystemMetrics(SM_CYICON).max(32) as u32,
            GetSystemMetrics(SM_CXSMICON).max(16) as u32,
            GetSystemMetrics(SM_CYSMICON).max(16) as u32,
        )
    };
    let rgba = img.rgba();
    let src_w = img.width();
    let src_h = img.height();
    let new_big = create_win32_hicon_from_rgba(rgba, src_w, src_h, big_w, big_h);
    let new_small = create_win32_hicon_from_rgba(rgba, src_w, src_h, sm_w, sm_h);

    let (old_big, old_small) = {
        let mut guard = WIN_MAIN_CUSTOM_HICONS.lock().unwrap_or_else(|e| e.into_inner());
        let prev_big = if let Some(h) = new_big {
            unsafe {
                SendMessageW(hwnd.0 as *mut c_void, WM_SETICON, ICON_BIG, h);
            }
            std::mem::replace(&mut guard.0, h)
        } else {
            0
        };
        let prev_small = if let Some(h) = new_small {
            unsafe {
                SendMessageW(hwnd.0 as *mut c_void, WM_SETICON, ICON_SMALL, h);
            }
            std::mem::replace(&mut guard.1, h)
        } else {
            0
        };
        (prev_big, prev_small)
    };
    unsafe {
        if old_big != 0 {
            DestroyIcon(old_big as *mut c_void);
        }
        if old_small != 0 {
            DestroyIcon(old_small as *mut c_void);
        }
    }
}

pub(crate) fn apply_native_desktop_icon(app: &AppHandle, key: &str, png_bytes: Option<&[u8]>) -> Result<(), String> {
    let normalized = normalize_app_icon(key);
    let use_bundled_default = normalized == "emblem_amber" || (normalized == "emblem_auto" && png_bytes.is_none());
    if use_bundled_default {
        #[cfg(target_os = "macos")]
        {
            let _ = png_bytes;
            unsafe { lindo_macos_reset_application_icon(); }
            return Ok(());
        }
        #[cfg(not(target_os = "macos"))]
        if png_bytes.is_none() {
            if let Some(default_icon) = app.default_window_icon().cloned() {
                if let Some(w) = app.get_webview_window("main") {
                    let _ = w.set_icon(default_icon.clone());
                    #[cfg(target_os = "windows")]
                    {
                        sync_windows_taskbar_and_small_icon(&w, &default_icon);
                        sync_windows_app_user_model_properties(&w, "emblem_amber", None);
                        crate::pc_only::windows_shortcut_icon::sync_windows_shortcut_icons(None);
                    }
                }
                if let Some(tray) = app.tray_by_id("main_tray") {
                    let _ = tray.set_icon(Some(default_icon));
                }
            }
            return Ok(());
        }
    }
    let Some(bytes) = png_bytes else {
        return Err("缺少图标 PNG 数据".to_string());
    };
    if bytes.is_empty() || bytes.len() > 8 * 1024 * 1024 {
        return Err("图标 PNG 数据大小无效".to_string());
    }
    if bytes.len() < 8 || &bytes[..8] != b"\x89PNG\r\n\x1a\n" {
        return Err("无效的 PNG 文件头".to_string());
    }
    #[cfg(target_os = "macos")]
    {
        let _ = app;
        let ok = unsafe { lindo_macos_set_application_icon_png(bytes.as_ptr(), bytes.len()) };
        if !ok {
            return Err("设置 macOS Dock 图标失败".to_string());
        }
        Ok(())
    }
    #[cfg(not(target_os = "macos"))]
    {
        let img = tauri::image::Image::from_bytes(bytes)
            .map_err(|e| format!("解析桌面图标失败: {e}"))?;
        if let Some(w) = app.get_webview_window("main") {
            let _ = w.set_icon(img.clone());
            #[cfg(target_os = "windows")]
            {
                sync_windows_taskbar_and_small_icon(&w, &img);
                let ico_path = write_windows_app_icon_ico(&normalized, &img);
                sync_windows_app_user_model_properties(&w, &normalized, ico_path.as_deref());
                crate::pc_only::windows_shortcut_icon::sync_windows_shortcut_icons(ico_path.as_deref());
            }
        }
        if let Some(tray) = app.tray_by_id("main_tray") {
            let _ = tray.set_icon(Some(img));
        }
        Ok(())
    }
}

#[tauri::command]
pub async fn set_desktop_app_icon(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    key: String,
    png_base64: String,
) -> Result<String, String> {
    let normalized = normalize_app_icon(&key);
    let trimmed = png_base64.trim();
    let decoded = if trimmed.is_empty() {
        remove_desktop_app_icon_cache(&normalized);
        None
    } else {
        let b64 = trimmed
            .strip_prefix("data:image/png;base64,")
            .unwrap_or(trimmed);
        let bytes = BASE64_STD
            .decode(b64)
            .map_err(|e| format!("解码图标数据失败: {e}"))?;
        save_desktop_app_icon_cache(&normalized, &bytes)?;
        Some(bytes)
    };
    apply_native_desktop_icon(&app, &normalized, decoded.as_deref())?;
    {
        let mut st = engine.state.lock().unwrap();
        st.preferences.app_icon = normalized.clone();
        st.preferences.app_icon_v4_migrated = true;
        st.preferences.app_icon_v5_migrated = true;
        st.preferences.app_icon_v5_full_reset_migrated = true;
        save_state(&st);
    }
    Ok(normalized)
}

