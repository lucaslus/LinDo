// DO NOT ADD LOGIC: pure re-export facade for ffi/* submodules.
use crate::bridge::{
    encode_qr_login_uri, is_qr_login_uri, now_epoch_ms, parse_qr_login_uri, BridgeEngine,
    ExpectedSession, UiActivityEventPayload,
};
use crate::domain_coordinators::{
    extract_first_shared_in_app_route_url, extract_in_app_route_url,
    global_chat_read_coordinator, global_notification_read_coordinator, resolve_feature_url,
    ChatChannelSnapshotInput, NotificationOverlayItemInput, NotificationReadCoordinatorState,
};
use crate::ech_desktop;
use crate::host::{
    ensure_tokio_runtime_handle, global_core_host, register_tokio_handle, spawn_async,
    BoxHostFuture, CoreHostBackend, CoreHostHandle,
};
use crate::legacy::{
    load_or_migrate_state, normalize_discover_section_order, normalize_pinned_topics,
    normalize_theme_style, prune_read_floors_map, save_state, set_lindo_home_dir,
    snapshot_active_account_state, tauri_state_path, try_save_state_to_path, LocalDraftRecord,
    PersistedState, PinnedTopicRecord, UserPreferences, UserProfile, MAX_PERSISTED_READ_FLOORS,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::cell::Cell;
use std::collections::HashMap;
use crate::sync::SafeMutex;
use std::ffi::{c_char, c_void, CStr, CString};
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};


mod bootstrap;
mod c_abi;
mod command_dispatch;
mod ffi_guard;
mod state_persistence;
#[cfg(test)]
mod tests;
#[cfg(test)]
use self::ffi_guard::IN_FFI_HOST_CALLBACK;

pub use self::bootstrap::lindo_core_start;
pub use self::c_abi::{lindo_core_call_sync, lindo_core_cancel, lindo_core_free_string, lindo_core_invoke, lindo_core_notify_ui_activity, lindo_core_set_foreground};
pub(crate) use self::c_abi::notify_ffi_host_network_changed;
pub use self::command_dispatch::call_sync_str;
pub(crate) use self::ffi_guard::is_in_ffi_host_callback;

use self::bootstrap::*;
use self::command_dispatch::*;
use self::ffi_guard::*;
use self::state_persistence::*;
