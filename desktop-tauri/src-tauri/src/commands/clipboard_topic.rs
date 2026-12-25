// @contract
// Owned state:    OS clipboard change counters only
// Inputs/Events:  read_clipboard_topic_url, foreground main webview
// Forbidden:      exposing arbitrary clipboard text to JavaScript, storing or logging it
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked --lib clipboard_topic

use tauri::{Manager, WebviewWindow};

const MAX_BYTES: usize = 4096;

/// Only a complete linux.do topic URL may cross the IPC boundary. Rebuild it
/// from numeric IDs so slugs, query parameters and other fragments stay local.
fn topic_url(text: &str) -> Option<String> {
    fn number(s: &str) -> Option<u64> {
        if !s.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        s.parse()
            .ok()
            .filter(|n| (1..=9_007_199_254_740_991).contains(n))
    }
    if text.len() > MAX_BYTES {
        return None;
    }
    let text = text.trim();
    if text.chars().any(|ch| {
        ch.is_control() || ch.is_whitespace() || matches!(ch, '\\' | '<' | '>' | '"' | '\'')
    }) {
        return None;
    }
    let (scheme, rest) = text.split_once("://")?;
    let (authority, path) = rest.split_once('/')?;
    if !(scheme.eq_ignore_ascii_case("https") || scheme.eq_ignore_ascii_case("http"))
        || !authority.eq_ignore_ascii_case("linux.do")
    {
        return None;
    }
    let (path, fragment) = path.split_once('#').unwrap_or((path, ""));
    let path = path.split('?').next()?;
    let path = path.strip_suffix('/').unwrap_or(path);
    let mut pieces = path.split('/');
    if !pieces.next()?.eq_ignore_ascii_case("t") {
        return None;
    }
    let first = pieces.next()?;
    let id = if first.bytes().all(|b| b.is_ascii_digit()) {
        number(first)?
    } else {
        if matches!(
            first.to_ascii_lowercase().replace("%2e", ".").as_str(),
            "." | ".."
        ) {
            return None;
        }
        number(pieces.next()?)?
    };
    let floor = match pieces.next() {
        Some(last) if last.eq_ignore_ascii_case("last") => "/last".to_owned(),
        Some(n) => format!("/{}", number(n)?),
        None => fragment
            .to_ascii_lowercase()
            .strip_prefix("post_")
            .and_then(number)
            .map(|n| format!("/{n}"))
            .unwrap_or_default(),
    };
    if pieces.next().is_some() {
        return None;
    }
    Some(format!("https://linux.do/t/{id}{floor}"))
}

fn allowed(window: &WebviewWindow) -> bool {
    if window.label() != "main"
        || !window.is_focused().unwrap_or(false)
        || !window.is_visible().unwrap_or(false)
        || window.is_minimized().unwrap_or(true)
    {
        return false;
    }
    let Ok(url) = window.url() else {
        return false;
    };
    matches!(
        (url.scheme(), url.host_str(), url.port()),
        ("tauri", Some("localhost"), None) | ("http" | "https", Some("tauri.localhost"), None)
    ) || (cfg!(debug_assertions)
        && tauri::is_dev()
        && window
            .config()
            .build
            .dev_url
            .as_ref()
            .is_some_and(|dev| dev.origin() == url.origin()))
}

/// None means unavailable or unchanged. An empty string denotes a *new*
/// non-topic selection and clears the renderer's previous-link deduplication.
#[tauri::command]
pub async fn read_clipboard_topic_url(
    window: WebviewWindow,
    changes_only: Option<bool>,
) -> Option<String> {
    if !allowed(&window) {
        return None;
    }
    let candidate = read_candidate(&window, changes_only.unwrap_or(false)).await?;
    let result = topic_url(&candidate).unwrap_or_default();
    allowed(&window).then_some(result)
}

#[cfg(any(target_os = "macos", target_os = "linux"))]
async fn read_candidate(window: &WebviewWindow, changes_only: bool) -> Option<String> {
    let (send, receive) = tokio::sync::oneshot::channel();
    let caller = window.clone();
    window
        .run_on_main_thread(move || {
            if send.is_closed() || !caller.is_focused().unwrap_or(false) {
                return;
            }
            #[cfg(target_os = "macos")]
            {
                extern "C" {
                    fn lindo_macos_clipboard_topic_candidate(
                        changes_only: bool,
                        out: *mut u8,
                        capacity: usize,
                    ) -> isize;
                }
                let mut bytes = [0; MAX_BYTES];
                // The bridge copies at most capacity bytes and never retains out.
                let len = unsafe {
                    lindo_macos_clipboard_topic_candidate(
                        changes_only,
                        bytes.as_mut_ptr(),
                        bytes.len(),
                    )
                };
                if let Some(data) = bytes.get(..len as usize) {
                    let _ = send.send(String::from_utf8_lossy(data).into_owned());
                }
            }
            #[cfg(target_os = "linux")]
            {
                use glib::prelude::ObjectExt;
                use std::sync::{
                    atomic::{AtomicBool, Ordering},
                    Once,
                };
                static SUBSCRIBE: Once = Once::new();
                static CHANGED: AtomicBool = AtomicBool::new(true);
                let Some(display) = gtk::gdk::Display::default() else {
                    return;
                };
                let Some(clipboard) = gtk::Clipboard::default(&display) else {
                    return;
                };
                SUBSCRIBE.call_once(|| {
                    // Track changes without requesting text from the selection owner in the background.
                    clipboard.connect_local("owner-change", false, |_| {
                        CHANGED.store(true, Ordering::Relaxed);
                        None
                    });
                });
                if !CHANGED.swap(false, Ordering::Relaxed) && changes_only {
                    return;
                }
                clipboard.request_text(move |_, text| {
                    let _ = send.send(
                        text.filter(|s| s.len() <= MAX_BYTES)
                            .unwrap_or_default()
                            .to_owned(),
                    );
                });
            }
        })
        .ok()?;
    tokio::time::timeout(std::time::Duration::from_secs(2), receive)
        .await
        .ok()?
        .ok()
}

#[cfg(target_os = "windows")]
async fn read_candidate(window: &WebviewWindow, changes_only: bool) -> Option<String> {
    use std::ffi::c_void;
    use std::sync::atomic::{AtomicU32, Ordering};
    static LAST_CHANGE: AtomicU32 = AtomicU32::new(0);
    const CF_UNICODETEXT: u32 = 13;
    #[link(name = "user32")]
    extern "system" {
        fn GetClipboardSequenceNumber() -> u32;
        fn OpenClipboard(hwnd: *mut c_void) -> i32;
        fn CloseClipboard() -> i32;
        fn GetClipboardData(format: u32) -> *mut c_void;
    }
    #[link(name = "kernel32")]
    extern "system" {
        fn GlobalSize(handle: *mut c_void) -> usize;
        fn GlobalLock(handle: *mut c_void) -> *const u16;
        fn GlobalUnlock(handle: *mut c_void) -> i32;
    }
    let seq = unsafe { GetClipboardSequenceNumber() };
    if changes_only && seq == LAST_CHANGE.load(Ordering::Relaxed) {
        return None;
    }
    // Windows may ask the clipboard owner to render delayed text synchronously.
    let caller = window.clone();
    tokio::task::spawn_blocking(move || {
        if !caller.is_focused().unwrap_or(false) {
            return None;
        }
        unsafe {
            if OpenClipboard(std::ptr::null_mut()) == 0 {
                return None;
            }
            LAST_CHANGE.store(seq, Ordering::Relaxed);
            let data = GetClipboardData(CF_UNICODETEXT);
            let mut text = String::new();
            if !data.is_null() {
                let count = (GlobalSize(data) / 2).min(MAX_BYTES + 1);
                let ptr = GlobalLock(data);
                if !ptr.is_null() {
                    // CF_UNICODETEXT is UTF-16, NUL-terminated, valid until GlobalUnlock.
                    let units = std::slice::from_raw_parts(ptr, count);
                    if let Some(end) = units.iter().position(|u| *u == 0) {
                        text = String::from_utf16(&units[..end]).unwrap_or_default();
                    }
                    GlobalUnlock(data);
                }
            }
            CloseClipboard();
            Some(text)
        }
    })
    .await
    .ok()?
}

#[cfg(not(any(target_os = "macos", target_os = "windows", target_os = "linux")))]
async fn read_candidate(_: &WebviewWindow, _: bool) -> Option<String> {
    None
}

#[cfg(test)]
mod tests {
    use super::topic_url;

    #[test]
    fn clipboard_only_passes_the_topic_and_floor_to_the_reader() {
        for (input, path) in [
            (" https://linux.do/t/3426279\n", "3426279"),
            ("http://linux.do/t/3426279/10?u=user#post_5", "3426279/10"),
            ("https://linux.do/t/中文标题/42/?u=user#post_5", "42/5"),
            ("https://linux.do/t/-/42/last", "42/last"),
            ("https://linux.do/t/topic/42/3#fragment", "42/3"),
        ] {
            assert_eq!(topic_url(input), Some(format!("https://linux.do/t/{path}")));
        }
    }

    #[test]
    fn clipboard_ignores_private_text_and_non_forum_targets() {
        for input in [
            "message https://linux.do/t/42",
            "https://linux.do/t/42\nnotes",
            "https://linux.do/t/42/4/more",
            "https://linux.do/t/42/4/5",
            "https://linux.do/t/%2e%2E/42",
            "https://linux.do/t//42",
            "https://linux.do/t/0",
            "https://linux.do/t/1/0",
            "https://linux.do/t/9007199254740992",
            "https://linux.do/t/42.json",
            "https://user:pass@linux.do/t/42",
            "https://linux.do@elsewhere.org/t/42",
            "https://linux.do.example.org/t/42",
            "https://connect.linux.do/t/42",
            "https://linux.do:8443/t/42",
            "file://linux.do/t/42",
            "https://linux.do/login",
        ] {
            assert_eq!(topic_url(input), None, "{input}");
        }
    }
}
