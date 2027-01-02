// DO NOT ADD LOGIC: Tauri builder & command registration root assembly.
// @contract
// Owned state:    EXPLICIT_QUIT_REQUESTED (startup/panic logger & Tauri lifecycle assembly)
// Inputs/Events:  run(), quit_app, clear_startup_log, OS tray/focus/deep-link events
// Forbidden:      adding domain business logic directly in lib.rs
// Log tag:        [desktop.root]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

pub use lindo_core::{
    bridge, crypto_rsa, ech_desktop, forum_recovery, host, legacy, lindo_ech, net_policy,
    network_memory, platform_bridge,
};
mod tauri_host;
#[cfg(target_os = "linux")]
pub(crate) use tauri_host::global_tauri_app;
pub(crate) use tauri_host::{bind_tauri_app, tauri_host};
#[cfg(target_os = "macos")]
mod macos_update;
#[cfg(target_os = "linux")]
pub mod linux_webview_bridge;
pub mod vpn_bypass;
#[cfg(target_os = "windows")]
pub mod win_webview_bridge;

use base64::{engine::general_purpose::STANDARD as BASE64_STD, Engine as _};
use bridge::{
    BridgeEngine, ClearLocalCachesResult, ClipboardMediaItem, ClipboardMediaResult,
    DiagRuntimeSnapshot, ForumMediaPayload, QrLoginGrantDto, SiteHttpResponse,
};
use futures_util::StreamExt;
use legacy::{
    load_or_migrate_state, normalize_app_icon, normalize_default_feed_sort,
    normalize_discover_section_order, normalize_pinned_topics, normalize_theme_style,
    prune_read_floors_map, read_desktop_app_icon_cache, remove_desktop_app_icon_cache, save_desktop_app_icon_cache, save_state,
    snapshot_active_account_state, LocalDraftRecord, PersistedState, PinnedTopicRecord,
    UserPreferences, UserProfile, MAX_PERSISTED_READ_FLOORS,
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, DragDropEvent, Emitter, Manager, RunEvent, State, Theme, WindowEvent};
use tauri_plugin_opener::OpenerExt;

#[cfg(target_os = "macos")]
extern "C" {
    fn lindo_macos_protect_main_webview(webview: *mut std::ffi::c_void);
    fn lindo_macos_set_application_icon_png(bytes: *const u8, len: usize) -> bool;
    fn lindo_macos_reset_application_icon();
}

pub(crate) static EXPLICIT_QUIT_REQUESTED: AtomicBool = AtomicBool::new(false);
static MAIN_WINDOW_MINIMIZED: AtomicBool = AtomicBool::new(false);

pub mod attachments;
pub mod commands;
pub mod deeplink;
pub mod pc_only;
#[cfg(any(target_os = "windows", target_os = "linux", test))]
pub mod platform_bridge_state;
#[cfg(test)]
mod tests;

pub use self::attachments::*;
pub use self::commands::*;

fn terminate_app_cleanly(app: &AppHandle) {
    EXPLICIT_QUIT_REQUESTED.store(true, Ordering::SeqCst);
    flush_dirty_read_floors_sync(app);
    lindo_ech::stop_gateway();
    app.exit(0);
    #[cfg(target_os = "linux")]
    std::process::exit(0);
}

#[tauri::command]
fn quit_app(app: AppHandle) {
    terminate_app_cleanly(&app);
}

fn focus_main_window(app: &AppHandle) {
    bridge::set_main_window_active(true);
    #[cfg(target_os = "macos")]
    {
        let _ = app.show();
    }
    #[cfg(target_os = "windows")]
    win_webview_bridge::set_main_window_memory_low(app, false);
    if let Some(w) = app.get_webview_window("main") {
        let _ = w.unminimize();
        let _ = w.show();
        let _ = w.set_focus();
        let _ = w.emit("lindo://window-focus", true);
    }
}

fn record_startup(stage: &str) {
    use std::io::Write;
    let path = legacy::lindo_home_dir().join("startup.log");
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    // A second launch can be forwarded to the existing window. Append so both PIDs are identifiable.
    let rotate = std::fs::metadata(&path).is_ok_and(|m| m.len() > 64 * 1024);
    let safe_stage = bridge::redact_native_diag_fragment(stage);
    if let Ok(mut file) = std::fs::OpenOptions::new().create(true).write(true)
        .truncate(rotate).append(!rotate).open(path)
    {
        let _ = writeln!(file, "{} pid={} v{} {}", chrono::Utc::now().to_rfc3339(),
            std::process::id(), env!("CARGO_PKG_VERSION"), safe_stage);
        let _ = file.flush();
    }
}

struct ReentrancyGuard(&'static std::thread::LocalKey<std::cell::Cell<bool>>);

impl ReentrancyGuard {
    fn enter(flag: &'static std::thread::LocalKey<std::cell::Cell<bool>>) -> Option<Self> {
        let entered = flag.with(|cell| {
            if cell.get() {
                false
            } else {
                cell.set(true);
                true
            }
        });
        entered.then_some(Self(flag))
    }
}

impl Drop for ReentrancyGuard {
    fn drop(&mut self) {
        self.0.with(|cell| cell.set(false));
    }
}

fn format_panic_diag_summary(
    payload: &str,
    location: Option<(&str, u32, u32)>,
    thread_name: Option<&str>,
) -> String {
    let thread = thread_name
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("unnamed");
    let safe_msg = bridge::redact_native_diag_fragment(payload.trim());
    let mut summary = match location {
        Some((file, line, col)) => {
            let safe_file = bridge::redact_native_diag_fragment(file);
            format!("panic thread={thread} at {safe_file}:{line}:{col}: {safe_msg}")
        }
        None => format!("panic thread={thread}: {safe_msg}"),
    };
    if summary.chars().count() > 500 {
        summary = summary.chars().take(500).collect::<String>() + "…";
    }
    summary
}

fn install_panic_hook() {
    thread_local! {
        static IN_PANIC_HOOK: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    }
    static INSTALLED: std::sync::Once = std::sync::Once::new();
    INSTALLED.call_once(|| {
        let prev = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |info| {
            if let Some(_reentrancy) = ReentrancyGuard::enter(&IN_PANIC_HOOK) {
                let payload = if let Some(s) = info.payload().downcast_ref::<&str>() {
                    *s
                } else if let Some(s) = info.payload().downcast_ref::<String>() {
                    s.as_str()
                } else {
                    "<non-string panic payload>"
                };
                let loc = info.location().map(|l| (l.file(), l.line(), l.column()));
                let current = std::thread::current();
                let summary = format_panic_diag_summary(payload, loc, current.name());
                record_startup(&format!("PANIC {summary}"));
                let _ = bridge::try_record_native_diag_ring(
                    "ERROR",
                    "SYSTEM",
                    "RustPanic",
                    &summary,
                    None,
                );
            }
            prev(info);
        }));
    });
}

fn record_rust_log_message(level: log::Level, target: &str, message: &str, persist_startup: bool) {
    if level > log::Level::Warn {
        return;
    }
    let level_str = match level {
        log::Level::Error => "ERROR",
        _ => "WARN",
    };
    let tag = target
        .rsplit("::")
        .next()
        .filter(|s| !s.is_empty())
        .unwrap_or("RustLog");
    let safe_msg = bridge::redact_native_diag_fragment(message);
    let _ = bridge::try_record_native_diag_ring(level_str, "SYSTEM", tag, &safe_msg, None);
    if persist_startup
        && (level == log::Level::Error
            || target.starts_with("lindo_desktop")
            || target.starts_with("lindo_core")
            || target.starts_with("lindo_ech"))
    {
        record_startup(&format!("[{level_str}/{tag}] {safe_msg}"));
    }
}

struct NativeDiagLogger;

impl log::Log for NativeDiagLogger {
    fn enabled(&self, metadata: &log::Metadata<'_>) -> bool {
        metadata.level() <= log::Level::Warn
    }

    fn log(&self, record: &log::Record<'_>) {
        thread_local! {
            static IN_NATIVE_LOG: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
        }
        if !self.enabled(record.metadata()) {
            return;
        }
        let Some(_reentrancy) = ReentrancyGuard::enter(&IN_NATIVE_LOG) else {
            return;
        };
        let msg = format!("{}", record.args());
        record_rust_log_message(record.level(), record.target(), &msg, true);
    }

    fn flush(&self) {}
}

static NATIVE_DIAG_LOGGER: NativeDiagLogger = NativeDiagLogger;

fn install_native_logger() {
    if log::set_logger(&NATIVE_DIAG_LOGGER).is_ok() {
        log::set_max_level(log::LevelFilter::Warn);
    }
}

#[tauri::command]
fn clear_startup_log() -> Result<(), String> {
    bridge::clear_native_diag_ring();
    match std::fs::remove_file(legacy::lindo_home_dir().join("startup.log")) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(e) => Err(e.to_string()),
    }
}

pub fn run() {
    install_native_logger();
    install_panic_hook();
    record_startup("process started");
    let initial_state = load_or_migrate_state();
    record_startup("local state loaded");
    let engine = BridgeEngine::new_for_app(initial_state);

    let builder = tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_single_instance::init(|app, argv, _cwd| {
            focus_main_window(app);
            for arg in argv {
                deeplink::dispatch_deeplink_spawn(app, arg, true, false);
            }
        }))
        .manage(engine)
        .setup(|app| {
            record_startup("native window setup");
            bind_tauri_app(app.handle());
            bridge::enable_high_refresh();
            if let Some(main_win) = app.get_webview_window("main") {
                #[cfg(target_os = "macos")]
                main_win.with_webview(|webview| unsafe {
                    lindo_macos_protect_main_webview(webview.inner());
                })?;
                #[cfg(target_os = "windows")]
                {
                    // Remove the native Win32 caption bar ("大额头") while retaining Windows 10/11
                    // native DWM shadow, rounded corners, resize borders, and Aero Snap via tao's
                    // borderless WM_NCCALCSIZE implementation.
                    let _ = main_win.set_decorations(false);
                    let _ = main_win.set_shadow(true);
                }
                let init_appearance = {
                    app.try_state::<Arc<BridgeEngine>>()
                        .map(|e| e.state.lock().unwrap().preferences.appearance.clone())
                        .unwrap_or_else(|| "dark".to_string())
                };
                let theme_opt = match init_appearance.as_str() {
                    "dark" => Some(Theme::Dark),
                    "light" => Some(Theme::Light),
                    _ => None,
                };
                let _ = main_win.set_theme(theme_opt);
            }

            // Tray menu setup
            let open_item = MenuItem::with_id(app, "open_main", "打开 Lindo", true, None::<&str>)?;
            let new_topic_item =
                MenuItem::with_id(app, "new_topic", "发布新话题", true, None::<&str>)?;
            let refresh_item =
                MenuItem::with_id(app, "refresh_feed", "刷新动态", true, None::<&str>)?;
            let sep = PredefinedMenuItem::separator(app)?;
            let quit_item = MenuItem::with_id(app, "quit_app", "退出 Lindo", true, None::<&str>)?;
            let tray_menu =
                Menu::with_items(app, &[&open_item, &new_topic_item, &refresh_item, &sep, &quit_item])?;

            #[cfg(target_os = "macos")]
            let tray_icon_img = tauri::image::Image::from_bytes(include_bytes!("../icons/tray.png"))
                .ok()
                .or_else(|| app.default_window_icon().cloned());
            #[cfg(not(target_os = "macos"))]
            let tray_icon_img = app.default_window_icon().cloned();

            if let Some(icon) = tray_icon_img {
                let _ = TrayIconBuilder::with_id("main_tray")
                    .icon(icon)
                    .icon_as_template(cfg!(target_os = "macos"))
                    .tooltip("Lindo — Linux.do 社区客户端")
                    .menu(&tray_menu)
                    .show_menu_on_left_click(false)
                    .on_menu_event(|app, event| match event.id.as_ref() {
                        "open_main" => focus_main_window(app),
                        "new_topic" => {
                            focus_main_window(app);
                            let _ = app.emit("lindo://tray-command", "new_topic");
                        }
                        "refresh_feed" => {
                            focus_main_window(app);
                            let _ = app.emit("lindo://tray-command", "refresh");
                        }
                        "quit_app" => {
                            #[cfg(target_os = "linux")]
                            terminate_app_cleanly(app);
                            #[cfg(not(target_os = "linux"))]
                            {
                                EXPLICIT_QUIT_REQUESTED.store(true, Ordering::SeqCst);
                                flush_dirty_read_floors_sync(app);
                                app.exit(0);
                            }
                        }
                        _ => {}
                    })
                    .on_tray_icon_event(|tray, event| match event {
                        TrayIconEvent::Click {
                            button: MouseButton::Left,
                            button_state: MouseButtonState::Up,
                            ..
                        }
                        | TrayIconEvent::DoubleClick {
                            button: MouseButton::Left,
                            ..
                        } => {
                            focus_main_window(tray.app_handle());
                        }
                        _ => {}
                    })
                    .build(app);
            }

            commands::notifications::register_macos_notification_click_handler(app.handle().clone());

            // Check CLI args on cold start + initialize native bundle URL registration early
            let startup_args: Vec<String> = std::env::args().collect();
            let handle = app.handle().clone();
            tauri::async_runtime::spawn(async move {
                if let Some(eng) = handle.try_state::<Arc<BridgeEngine>>() {
                    let (unread, saved_icon, ech_mode_pref) = {
                        let st = eng.state.lock().unwrap();
                        (
                            message_badge(&st),
                            normalize_app_icon(&st.preferences.app_icon),
                            st.preferences.ech_routing_mode.clone(),
                        )
                    };
                    #[cfg(target_os = "macos")]
                    {
                        let mode = ech_desktop::EchRoutingMode::from_pref(&ech_mode_pref);
                        if let Ok(snap) = tauri::async_runtime::spawn_blocking(move || {
                            ech_desktop::reconcile_with_mode(mode)
                        })
                        .await
                        {
                            ech_desktop::notify_ui_ech_updated(&tauri_host(&handle), &snap);
                        }
                    }
                    #[cfg(not(target_os = "macos"))]
                    let _ = ech_mode_pref;
                    if saved_icon == "emblem_amber" || saved_icon == "emblem_auto" {
                        let _ = apply_native_desktop_icon(&handle, &saved_icon, None);
                    } else if let Some(cached_png) = read_desktop_app_icon_cache(&saved_icon) {
                        let _ = apply_native_desktop_icon(&handle, &saved_icon, Some(&cached_png));
                    }
                    eng.set_dock_badge(unread).await;
                    for arg in startup_args {
                        let lower = arg.to_ascii_lowercase();
                        if deeplink::is_supported_deeplink_arg(&lower, false) {
                            deeplink::handle_incoming_deeplink_async(&handle, &eng, &arg, &lower, false).await;
                        }
                    }
                }
            });
            Ok(())
        })
        .on_window_event(|window, event| {
            if window.label() == "main" {
                match event {
                    WindowEvent::DragDrop(DragDropEvent::Drop { paths, .. }) => {
                        record_os_dropped_paths(paths);
                    }
                    WindowEvent::Focused(focused) => {
                        let is_focused = *focused;
                        let is_minimized = window.is_minimized().unwrap_or(false);
                        MAIN_WINDOW_MINIMIZED.store(is_minimized, Ordering::Release);
                        let effective_active = is_focused && !is_minimized;
                        bridge::set_main_window_active(effective_active);
                        let _ = window.emit("lindo://window-focus", effective_active);
                        #[cfg(target_os = "windows")]
                        win_webview_bridge::set_main_window_memory_low(window.app_handle(), is_minimized);
                    }
                    WindowEvent::Resized(_) => {
                        let is_minimized = window.is_minimized().unwrap_or(false);
                        let was_minimized = MAIN_WINDOW_MINIMIZED.swap(is_minimized, Ordering::AcqRel);
                        if is_minimized {
                            bridge::set_main_window_active(false);
                            let _ = window.emit("lindo://window-focus", false);
                            #[cfg(target_os = "windows")]
                            win_webview_bridge::set_main_window_memory_low(window.app_handle(), true);
                        } else if was_minimized {
                            #[cfg(target_os = "windows")]
                            win_webview_bridge::set_main_window_memory_low(window.app_handle(), false);
                            if window.is_focused().unwrap_or(false) {
                                bridge::set_main_window_active(true);
                                let _ = window.emit("lindo://window-focus", true);
                            }
                        }
                    }
                    WindowEvent::CloseRequested { api, .. } => {
                        flush_dirty_read_floors_sync(window.app_handle());
                        if platform_bridge::CAPS.close_main_exits_app {
                            let _ = api;
                            terminate_app_cleanly(window.app_handle());
                        } else if !EXPLICIT_QUIT_REQUESTED.load(Ordering::SeqCst) {
                            // Keep app running in background (Tray / Dock) on macOS & Windows
                            api.prevent_close();
                            bridge::set_main_window_active(false);
                            let _ = window.emit("lindo://window-focus", false);
                            #[cfg(target_os = "macos")]
                            if window.is_fullscreen().unwrap_or(false) {
                                let _ = window.set_fullscreen(false);
                                let win_clone = window.clone();
                                tauri::async_runtime::spawn(async move {
                                    tokio::time::sleep(std::time::Duration::from_millis(620)).await;
                                    let _ = win_clone.hide();
                                });
                                return;
                            }
                            let _ = window.hide();
                            #[cfg(target_os = "windows")]
                            win_webview_bridge::set_main_window_memory_low(window.app_handle(), true);
                        }
                    }
                    _ => {}
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            commands::bootstrap::bootstrap_state,
            commands::qr_login::clear_pending_qr_deeplink,
            commands::discourse::discourse_call,
            commands::discourse::site_request,
            commands::discourse::site_upload,
            commands::discourse::cancel_site_upload,
            commands::discourse::read_clipboard_media,
            commands::discourse::read_dropped_files,
            commands::discourse::site_fetch_media,
            commands::account::site_verify,
            commands::account::start_browser_auth,
            commands::account::update_current_user,
            commands::account::clear_expired_notice,
            commands::account::switch_account,
            commands::account::logout_account,
            commands::account::remove_saved_account,
            commands::account::add_account_web_login,
            commands::account::import_manual_credential,
            commands::qr_login::generate_qr_login,
            commands::account::open_in_app_forum_panel,
            attachments::site_attachment::download_and_open_site_attachment,
            commands::diagnostics::save_binary_file,
            commands::diagnostics::print_main_webview,
            commands::preferences::save_preferences,
            commands::app_icon::set_desktop_app_icon,
            commands::account::switch_to_force_direct_and_retry_site_window,
            commands::account::switch_network_mode_and_retry_site_window,
            commands::preferences::record_read_floor,
            commands::preferences::record_viewed_floor,
            commands::preferences::migrate_viewed_floors,
            commands::preferences::clear_viewed_floors,
            commands::preferences::clear_read_history,
            commands::preferences::clear_local_caches,
            commands::preferences::save_local_draft,
            commands::preferences::delete_local_draft,
            commands::preferences::save_pinned_topics,
            commands::preferences::set_unread_badge,
            commands::notifications::evaluate_and_notify_messages,
            commands::notifications::reset_local_notification_state,
            commands::notifications::take_pending_open_messages_tab,
            commands::update::check_app_update,
            commands::update::check_beta_app_update,
            commands::update::download_and_install_update,
            commands::update::fetch_app_announcement,
            commands::update::dismiss_app_announcement,
            clear_startup_log,
            commands::diagnostics::get_diag_runtime_snapshot,
            commands::diagnostics::get_ech_status,
            commands::diagnostics::recheck_ech_status,
            commands::diagnostics::probe_and_recommend_network,
            commands::diagnostics::decide_in_place_network_switch,
            commands::diagnostics::scan_vpn_bypass_clients,
            commands::diagnostics::clear_network_memory,
            commands::diagnostics::dismiss_reading_sync_verify_hint,
            commands::diagnostics::export_diagnostic_log,
            quit_app
        ]);

    let app = builder
        .build(tauri::generate_context!())
        .expect("error while building Lindo Tauri application");

    app.run(|app_handle, event| match event {
        RunEvent::ExitRequested { api, code, .. } => {
            if code.is_none() && !EXPLICIT_QUIT_REQUESTED.load(Ordering::SeqCst) {
                api.prevent_exit();
            } else {
                flush_dirty_read_floors_sync(app_handle);
            }
        }
        RunEvent::Exit => {
            flush_dirty_read_floors_sync(app_handle);
        }
        #[cfg(target_os = "macos")]
        RunEvent::Reopen { .. } => {
            focus_main_window(app_handle);
        }
        #[cfg(target_os = "macos")]
        RunEvent::Opened { urls } => {
            focus_main_window(app_handle);
            for u in urls {
                deeplink::dispatch_deeplink_spawn(app_handle, u.to_string(), false, true);
            }
        }
        _ => {
            let _ = app_handle;
        }
    });
}

