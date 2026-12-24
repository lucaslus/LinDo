// @contract
// Owned state:    BridgeRuntimeState (shared Win32 WebView2 / Linux WebKitGTK bridge atomics)
// Inputs/Events:  mutated strictly by win_webview_bridge.rs and linux_webview_bridge.rs
// Forbidden:      duplicating static Atomic* mirror flags per desktop OS backend
// Log tag:        [webview.runtime_state]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::platform_bridge::DocumentChallenge;
use std::sync::atomic::{AtomicBool, AtomicU64};
use std::sync::{Mutex, OnceLock};

pub struct BridgeRuntimeState {
    pub verify_cancelled: AtomicBool,
    pub main_status: AtomicU64,
    pub document_pending: AtomicBool,
    pub bridge_loading: AtomicBool,
    pub bridge_process_terminated: AtomicBool,
    pub bridge_origin_404: AtomicBool,
    pub bridge_interactive: AtomicBool,
    pub challenge: DocumentChallenge,
    pub post_challenge_navs: AtomicU64,
    pub eval_seq: AtomicU64,
    pub reload_epoch: AtomicU64,
    pub protocol_registered: OnceLock<()>,
    pub cached_bridge_ua: OnceLock<Mutex<String>>,
}

impl BridgeRuntimeState {
    pub const fn new() -> Self {
        Self {
            verify_cancelled: AtomicBool::new(false),
            main_status: AtomicU64::new(0),
            document_pending: AtomicBool::new(false),
            bridge_loading: AtomicBool::new(false),
            bridge_process_terminated: AtomicBool::new(false),
            bridge_origin_404: AtomicBool::new(false),
            bridge_interactive: AtomicBool::new(false),
            challenge: DocumentChallenge::new(),
            post_challenge_navs: AtomicU64::new(0),
            eval_seq: AtomicU64::new(1),
            reload_epoch: AtomicU64::new(0),
            protocol_registered: OnceLock::new(),
            cached_bridge_ua: OnceLock::new(),
        }
    }
}

pub static BRIDGE_RUNTIME_STATE: BridgeRuntimeState = BridgeRuntimeState::new();
