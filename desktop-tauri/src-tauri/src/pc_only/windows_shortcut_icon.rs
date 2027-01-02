// @contract
// Owned state:    none (stateless Windows .lnk shortcut icon synchronization helper)
// Inputs/Events:  sync_windows_shortcut_icons(ico_path) invoked after app icon switch/restore
// Forbidden:      mutating shortcuts that do not target the active lindo-desktop.exe or blocking UI startup
// Log tag:        [desktop.pc_only.win_shortcut]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked windows_shortcut_icon

#![cfg_attr(not(target_os = "windows"), allow(dead_code))]

use std::path::{Path, PathBuf};

/// Candidate user-writable Windows shortcut paths for Lindo (Desktop & Start Menu).
pub(crate) fn candidate_shortcut_paths(
    user_profile: Option<&Path>,
    appdata: Option<&Path>,
) -> Vec<PathBuf> {
    let mut paths = Vec::new();
    if let Some(profile) = user_profile {
        if !profile.as_os_str().is_empty() {
            paths.push(profile.join("Desktop").join("Lindo.lnk"));
        }
    }
    if let Some(roaming) = appdata {
        if !roaming.as_os_str().is_empty() {
            let programs = roaming
                .join("Microsoft")
                .join("Windows")
                .join("Start Menu")
                .join("Programs");
            paths.push(programs.join("Lindo.lnk"));
            paths.push(programs.join("Lindo").join("Lindo.lnk"));
        }
    }
    paths
}

fn normalize_windows_path_for_compare(raw: &str) -> String {
    let trimmed = raw.trim().trim_matches('"');
    let without_verbatim = trimmed
        .strip_prefix(r"\\?\")
        .or_else(|| trimmed.strip_prefix("//?/"))
        .unwrap_or(trimmed);
    without_verbatim.replace('/', "\\").to_ascii_lowercase()
}

/// Returns true only when the shortcut's target path points to the current `lindo-desktop.exe`.
pub(crate) fn shortcut_targets_current_exe(target_path: &str, current_exe: &Path) -> bool {
    let norm_target = normalize_windows_path_for_compare(target_path);
    if norm_target.is_empty() {
        return false;
    }
    let norm_exe = normalize_windows_path_for_compare(&current_exe.to_string_lossy());
    if norm_exe.is_empty() {
        return false;
    }
    if norm_target == norm_exe {
        return true;
    }
    // Fallback for symlinks or Windows 8.3 short paths when both paths resolve on disk to the exact same file.
    let trimmed_target = target_path.trim().trim_matches('"');
    if let (Ok(canon_target), Ok(canon_exe)) = (
        std::fs::canonicalize(Path::new(trimmed_target)),
        std::fs::canonicalize(current_exe),
    ) {
        return normalize_windows_path_for_compare(&canon_target.to_string_lossy())
            == normalize_windows_path_for_compare(&canon_exe.to_string_lossy());
    }
    false
}

/// Computes the target `(icon_path, icon_index)` to write into `IShellLinkW::SetIconLocation`.
/// When `ico_path` is `Some`, uses that `.ico` file; when `None`, resets back to the executable's embedded icon.
pub(crate) fn resolve_shortcut_icon_location(
    ico_path: Option<&Path>,
    current_exe: &Path,
) -> (String, i32) {
    match ico_path {
        Some(ico) if !ico.as_os_str().is_empty() => (ico.to_string_lossy().into_owned(), 0),
        _ => (current_exe.to_string_lossy().into_owned(), 0),
    }
}

#[cfg(target_os = "windows")]
mod imp {
    use super::{
        candidate_shortcut_paths, normalize_windows_path_for_compare,
        resolve_shortcut_icon_location, shortcut_targets_current_exe,
    };
    use std::ffi::{c_void, OsStr};
    use std::os::windows::ffi::OsStrExt;
    use std::path::{Path, PathBuf};

    #[repr(C)]
    #[derive(Clone, Copy)]
    struct Guid {
        data1: u32,
        data2: u16,
        data3: u16,
        data4: [u8; 8],
    }

    const CLSID_SHELL_LINK: Guid = Guid {
        data1: 0x0002_1401,
        data2: 0x0000,
        data3: 0x0000,
        data4: [0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46],
    };
    const IID_ISHELL_LINK_W: Guid = Guid {
        data1: 0x0002_14F9,
        data2: 0x0000,
        data3: 0x0000,
        data4: [0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46],
    };
    const IID_IPERSIST_FILE: Guid = Guid {
        data1: 0x0000_010B,
        data2: 0x0000,
        data3: 0x0000,
        data4: [0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46],
    };

    const COINIT_APARTMENTTHREADED: u32 = 0x2;
    const CLSCTX_INPROC_SERVER: u32 = 0x1;
    const STGM_READWRITE: u32 = 0x0000_0002;
    const SHCNE_UPDATEITEM: i32 = 0x0000_2000;
    const SHCNE_ASSOCCHANGED: i32 = 0x0800_0000;
    const SHCNF_IDLIST: u32 = 0x0000;
    const SHCNF_PATHW: u32 = 0x0005;

    #[repr(C)]
    struct IShellLinkWVtbl {
        query_interface: unsafe extern "system" fn(*mut c_void, *const Guid, *mut *mut c_void) -> i32,
        add_ref: unsafe extern "system" fn(*mut c_void) -> u32,
        release: unsafe extern "system" fn(*mut c_void) -> u32,
        get_path: unsafe extern "system" fn(*mut c_void, *mut u16, i32, *mut c_void, u32) -> i32,
        get_id_list: *const c_void,
        set_id_list: *const c_void,
        get_description: *const c_void,
        set_description: *const c_void,
        get_working_directory: *const c_void,
        set_working_directory: *const c_void,
        get_arguments: *const c_void,
        set_arguments: *const c_void,
        get_hotkey: *const c_void,
        set_hotkey: *const c_void,
        get_show_cmd: *const c_void,
        set_show_cmd: *const c_void,
        get_icon_location: unsafe extern "system" fn(*mut c_void, *mut u16, i32, *mut i32) -> i32,
        set_icon_location: unsafe extern "system" fn(*mut c_void, *const u16, i32) -> i32,
    }

    #[repr(C)]
    struct IShellLinkW {
        vtbl: *const IShellLinkWVtbl,
    }

    #[repr(C)]
    struct IPersistFileVtbl {
        query_interface: unsafe extern "system" fn(*mut c_void, *const Guid, *mut *mut c_void) -> i32,
        add_ref: unsafe extern "system" fn(*mut c_void) -> u32,
        release: unsafe extern "system" fn(*mut c_void) -> u32,
        get_class_id: *const c_void,
        is_dirty: *const c_void,
        load: unsafe extern "system" fn(*mut c_void, *const u16, u32) -> i32,
        save: unsafe extern "system" fn(*mut c_void, *const u16, i32) -> i32,
    }

    #[repr(C)]
    struct IPersistFile {
        vtbl: *const IPersistFileVtbl,
    }

    #[link(name = "ole32")]
    extern "system" {
        fn CoInitializeEx(pv_reserved: *mut c_void, dw_co_init: u32) -> i32;
        fn CoUninitialize();
        fn CoCreateInstance(
            rclsid: *const Guid,
            p_unk_outer: *mut c_void,
            dw_cls_context: u32,
            riid: *const Guid,
            ppv: *mut *mut c_void,
        ) -> i32;
    }

    #[link(name = "shell32")]
    extern "system" {
        fn SHChangeNotify(
            w_event_id: i32,
            u_flags: u32,
            dw_item1: *const c_void,
            dw_item2: *const c_void,
        );
    }

    struct ComInitGuard(bool);
    impl Drop for ComInitGuard {
        fn drop(&mut self) {
            if self.0 {
                unsafe { CoUninitialize() };
            }
        }
    }

    struct ShellLinkGuard(*mut IShellLinkW);
    impl Drop for ShellLinkGuard {
        fn drop(&mut self) {
            if !self.0.is_null() {
                unsafe { ((*(*self.0).vtbl).release)(self.0 as *mut c_void) };
            }
        }
    }

    struct PersistFileGuard(*mut IPersistFile);
    impl Drop for PersistFileGuard {
        fn drop(&mut self) {
            if !self.0.is_null() {
                unsafe { ((*(*self.0).vtbl).release)(self.0 as *mut c_void) };
            }
        }
    }

    fn to_wide_nul(s: &OsStr) -> Vec<u16> {
        s.encode_wide().chain(std::iter::once(0)).collect()
    }

    fn wide_buf_to_string(buf: &[u16]) -> String {
        let len = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
        String::from_utf16_lossy(&buf[..len])
    }

    fn update_single_shortcut(
        lnk_path: &Path,
        current_exe: &Path,
        desired_icon_path: &str,
        desired_icon_index: i32,
    ) -> bool {
        if !lnk_path.is_file() {
            return false;
        }
        let mut raw_link: *mut c_void = std::ptr::null_mut();
        let hr_create = unsafe {
            CoCreateInstance(
                &CLSID_SHELL_LINK,
                std::ptr::null_mut(),
                CLSCTX_INPROC_SERVER,
                &IID_ISHELL_LINK_W,
                &mut raw_link,
            )
        };
        if hr_create < 0 || raw_link.is_null() {
            return false;
        }
        let link = ShellLinkGuard(raw_link as *mut IShellLinkW);

        let mut raw_persist: *mut c_void = std::ptr::null_mut();
        let hr_qi = unsafe {
            ((*(*link.0).vtbl).query_interface)(
                link.0 as *mut c_void,
                &IID_IPERSIST_FILE,
                &mut raw_persist,
            )
        };
        if hr_qi < 0 || raw_persist.is_null() {
            return false;
        }
        let persist = PersistFileGuard(raw_persist as *mut IPersistFile);

        let lnk_wide = to_wide_nul(lnk_path.as_os_str());
        let hr_load = unsafe {
            ((*(*persist.0).vtbl).load)(persist.0 as *mut c_void, lnk_wide.as_ptr(), STGM_READWRITE)
        };
        if hr_load < 0 {
            return false;
        }

        let mut target_buf = vec![0u16; 1024];
        let hr_path = unsafe {
            ((*(*link.0).vtbl).get_path)(
                link.0 as *mut c_void,
                target_buf.as_mut_ptr(),
                target_buf.len() as i32,
                std::ptr::null_mut(),
                0,
            )
        };
        if hr_path < 0 {
            return false;
        }
        let target_str = wide_buf_to_string(&target_buf);
        if !shortcut_targets_current_exe(&target_str, current_exe) {
            return false;
        }

        // Skip redundant writes when the shortcut already points to the exact desired icon.
        let mut cur_icon_buf = vec![0u16; 1024];
        let mut cur_icon_index: i32 = 0;
        let hr_get_icon = unsafe {
            ((*(*link.0).vtbl).get_icon_location)(
                link.0 as *mut c_void,
                cur_icon_buf.as_mut_ptr(),
                cur_icon_buf.len() as i32,
                &mut cur_icon_index,
            )
        };
        if hr_get_icon >= 0 {
            let cur_icon_str = wide_buf_to_string(&cur_icon_buf);
            if cur_icon_index == desired_icon_index
                && normalize_windows_path_for_compare(&cur_icon_str)
                    == normalize_windows_path_for_compare(desired_icon_path)
            {
                return false;
            }
        }

        let desired_wide = to_wide_nul(OsStr::new(desired_icon_path));
        let hr_set = unsafe {
            ((*(*link.0).vtbl).set_icon_location)(
                link.0 as *mut c_void,
                desired_wide.as_ptr(),
                desired_icon_index,
            )
        };
        if hr_set < 0 {
            return false;
        }
        let hr_save = unsafe {
            ((*(*persist.0).vtbl).save)(persist.0 as *mut c_void, lnk_wide.as_ptr(), 1)
        };
        if hr_save < 0 {
            return false;
        }

        unsafe {
            SHChangeNotify(
                SHCNE_UPDATEITEM,
                SHCNF_PATHW,
                lnk_wide.as_ptr() as *const c_void,
                std::ptr::null(),
            );
        }
        true
    }

    pub(crate) fn sync_windows_shortcut_icons(ico_path: Option<&Path>) {
        let owned_ico: Option<PathBuf> = ico_path.map(Path::to_path_buf);
        let _ = std::thread::Builder::new()
            .name("lindo-win-shortcut-icon".to_string())
            .spawn(move || {
                let Ok(current_exe) = std::env::current_exe() else {
                    return;
                };
                if lindo_core::legacy::has_portable_mode_marker(Some(&current_exe)) {
                    return;
                }
                let user_profile = std::env::var_os("USERPROFILE").map(PathBuf::from);
                let appdata = std::env::var_os("APPDATA").map(PathBuf::from);
                let candidates =
                    candidate_shortcut_paths(user_profile.as_deref(), appdata.as_deref());
                if candidates.is_empty() {
                    return;
                }
                let (desired_icon_path, desired_icon_index) =
                    resolve_shortcut_icon_location(owned_ico.as_deref(), &current_exe);

                let hr_init = unsafe { CoInitializeEx(std::ptr::null_mut(), COINIT_APARTMENTTHREADED) };
                // S_OK (0) or S_FALSE (1) both require a matching CoUninitialize.
                let _com_guard = ComInitGuard(hr_init == 0 || hr_init == 1);
                if hr_init < 0 && hr_init != -2147417850i32 /* RPC_E_CHANGED_MODE */ {
                    return;
                }

                let mut updated = 0usize;
                for lnk in candidates {
                    if update_single_shortcut(
                        &lnk,
                        &current_exe,
                        &desired_icon_path,
                        desired_icon_index,
                    ) {
                        updated += 1;
                    }
                }
                if updated > 0 {
                    unsafe {
                        SHChangeNotify(
                            SHCNE_ASSOCCHANGED,
                            SHCNF_IDLIST,
                            std::ptr::null(),
                            std::ptr::null(),
                        );
                    }
                }
            });
    }
}

#[cfg(target_os = "windows")]
pub(crate) use imp::sync_windows_shortcut_icons;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn candidate_shortcut_paths_covers_desktop_and_start_menu() {
        let paths = candidate_shortcut_paths(
            Some(Path::new(r"C:\Users\Alice")),
            Some(Path::new(r"C:\Users\Alice\AppData\Roaming")),
        );
        assert_eq!(paths.len(), 3);
        assert!(paths[0].ends_with("Desktop/Lindo.lnk") || paths[0].to_string_lossy().ends_with(r"Desktop\Lindo.lnk"));
        assert!(paths[1].to_string_lossy().contains("Start Menu"));
        assert!(paths[2].to_string_lossy().contains("Lindo"));
    }

    #[test]
    fn shortcut_targets_current_exe_matches_case_insensitively_and_rejects_unrelated() {
        let exe = Path::new(r"C:\Program Files\Lindo\lindo-desktop.exe");
        assert!(shortcut_targets_current_exe(
            r"c:\program files\lindo\lindo-desktop.exe",
            exe
        ));
        assert!(shortcut_targets_current_exe(
            r"\\?\C:\Program Files\Lindo\lindo-desktop.exe",
            exe
        ));
        assert!(!shortcut_targets_current_exe(
            r"C:\Windows\System32\notepad.exe",
            exe
        ));
        assert!(!shortcut_targets_current_exe(
            r"D:\Portable\Lindo\lindo-desktop.exe",
            exe
        ));
        assert!(!shortcut_targets_current_exe("", exe));
    }

    #[test]
    fn resolve_shortcut_icon_location_switches_between_ico_and_default_exe() {
        let exe = Path::new(r"C:\Program Files\Lindo\lindo-desktop.exe");
        let ico = Path::new(r"C:\Users\Alice\.lindo\app-icons\office_doc.ico");
        assert_eq!(
            resolve_shortcut_icon_location(Some(ico), exe),
            (r"C:\Users\Alice\.lindo\app-icons\office_doc.ico".to_string(), 0)
        );
        assert_eq!(
            resolve_shortcut_icon_location(None, exe),
            (r"C:\Program Files\Lindo\lindo-desktop.exe".to_string(), 0)
        );
    }
}
