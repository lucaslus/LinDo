// @contract
// Owned state:    none (PC-only OS integration modules for desktop-tauri)
// Inputs/Events:  desktop-only Windows/macOS/Linux OS helpers
// Forbidden:      business/community/network logic (must stay strictly desktop-OS-only per docs/PC_ONLY_FEATURES.md)
// Log tag:        [desktop.pc_only]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked pc_only

pub mod windows_shortcut_icon;
