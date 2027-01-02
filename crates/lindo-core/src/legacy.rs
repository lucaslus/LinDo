use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

static HOST_MANAGED_ENCRYPTED_STORAGE: AtomicBool = AtomicBool::new(false);

#[cfg(test)]
std::thread_local! {
    static TEST_HOST_MANAGED_OVERRIDE: std::cell::Cell<Option<bool>> = const { std::cell::Cell::new(None) };
}

/// When enabled (Android Keystore `CookieSentinel` / HarmonyOS HUKS `SessionStore` / iOS Keychain),
/// `crates/lindo-core` NEVER reads or writes plaintext `<filesDir>/state.json` on disk; instead
/// session cookies & identity are hydrated from and pushed back to the host's hardware-encrypted vault.
pub fn set_host_managed_encrypted_storage(enabled: bool) {
    HOST_MANAGED_ENCRYPTED_STORAGE.store(enabled, Ordering::Release);
}

pub fn is_host_managed_encrypted_storage() -> bool {
    #[cfg(test)]
    if let Some(v) = TEST_HOST_MANAGED_OVERRIDE.with(|c| c.get()) {
        return v;
    }
    HOST_MANAGED_ENCRYPTED_STORAGE.load(Ordering::Acquire)
}

#[cfg(test)]
pub fn with_host_managed_encrypted_storage_for_test<T>(enabled: bool, f: impl FnOnce() -> T) -> T {
    struct Guard(Option<bool>);
    impl Drop for Guard {
        fn drop(&mut self) {
            TEST_HOST_MANAGED_OVERRIDE.with(|c| c.set(self.0));
        }
    }
    let prev = TEST_HOST_MANAGED_OVERRIDE.with(|c| {
        let old = c.get();
        c.set(Some(enabled));
        old
    });
    let _guard = Guard(prev);
    f()
}

pub fn purge_plaintext_state_files() {
    let state_path = tauri_state_path();
    let _ = fs::remove_file(&state_path);
    let _ = fs::remove_file(state_path.with_extension("json.tmp"));
    let _ = fs::remove_file(pending_rsa_path());
}

pub fn purge_plaintext_state_files_at(dir: &Path) {
    for name in [
        "state.json",
        "state.json.tmp",
        "tauri_state.json",
        "tauri_state.json.tmp",
        "pending_rsa.json",
    ] {
        let _ = fs::remove_file(dir.join(name));
    }
    purge_plaintext_state_files();
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UserProfile {
    pub user_id: i64,
    pub username: String,
    pub display_name: String,
    pub avatar_template: String,
    #[serde(default)]
    pub animated_avatar: Option<String>,
    #[serde(default = "default_trust_level")]
    pub trust_level: i32,
    #[serde(default)]
    pub user_title: Option<String>,
    #[serde(default)]
    pub can_use_templates: Option<bool>,
    #[serde(default)]
    pub admin: bool,
    #[serde(default)]
    pub moderator: bool,
}

fn default_trust_level() -> i32 {
    1
}

fn is_false(value: &bool) -> bool {
    !*value
}

#[derive(Debug, Default, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PinnedTopicRecord {
    pub topic_id: i64,
    pub title: String,
    #[serde(default)]
    pub slug: String,
    #[serde(default)]
    pub category_name: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub category_color_hex: String,
    #[serde(default, skip_serializing_if = "is_false")]
    pub category_restricted: bool,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub tags: Vec<String>,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub author_username: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub author_avatar_template: String,
    #[serde(default, skip_serializing_if = "is_false")]
    pub op_verified: bool,
    #[serde(default)]
    pub pinned_at: i64,
}

pub const MAX_PINNED_TOPICS: usize = 20;

fn sanitize_pinned_text(raw: &str, max_chars: usize) -> String {
    let mut out = String::with_capacity(raw.len().min(max_chars * 4));
    let mut prev_space = true;
    let mut count = 0usize;
    for ch in raw.chars() {
        if ch == '\r' || ch == '\n' || ch == '\t' || ch == ' ' {
            if !prev_space && count < max_chars {
                out.push(' ');
                count += 1;
                prev_space = true;
            }
            continue;
        }
        if ch.is_control() {
            continue;
        }
        if count >= max_chars {
            break;
        }
        out.push(ch);
        count += 1;
        prev_space = false;
    }
    out.trim().to_string()
}

pub fn normalize_pinned_topics(raw: Vec<PinnedTopicRecord>) -> Vec<PinnedTopicRecord> {
    let mut out = Vec::with_capacity(raw.len().min(MAX_PINNED_TOPICS));
    for item in raw {
        if item.topic_id <= 0 {
            continue;
        }
        if out.iter().any(|existing: &PinnedTopicRecord| existing.topic_id == item.topic_id) {
            continue;
        }
        let clean_title = sanitize_pinned_text(&item.title, 180);
        let title = if clean_title.is_empty() {
            format!("话题 #{}", item.topic_id)
        } else {
            clean_title
        };
        let slug = sanitize_pinned_text(&item.slug, 160);
        let category_name = sanitize_pinned_text(&item.category_name, 64);
        let category_color_hex = sanitize_pinned_text(&item.category_color_hex, 16);
        let author_username = sanitize_pinned_text(&item.author_username, 64);
        let author_avatar_template = sanitize_pinned_text(&item.author_avatar_template, 300);
        let mut tags = Vec::with_capacity(item.tags.len().min(5));
        for raw_tag in item.tags {
            let clean_tag = sanitize_pinned_text(&raw_tag, 36);
            if clean_tag.is_empty() {
                continue;
            }
            if tags.iter().any(|t: &String| t.eq_ignore_ascii_case(&clean_tag)) {
                continue;
            }
            tags.push(clean_tag);
            if tags.len() >= 5 {
                break;
            }
        }
        let op_verified = item.op_verified && !author_username.is_empty();
        out.push(PinnedTopicRecord {
            topic_id: item.topic_id,
            title,
            slug,
            category_name,
            category_color_hex,
            category_restricted: item.category_restricted,
            tags,
            author_username,
            author_avatar_template,
            op_verified,
            pinned_at: item.pinned_at.max(0),
        });
        if out.len() >= MAX_PINNED_TOPICS {
            break;
        }
    }
    out
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavedAccountEntry {
    pub profile: UserProfile,
    #[serde(default)]
    pub cookies: String,
    #[serde(default)]
    pub needs_login: bool,
    #[serde(default)]
    pub unread_notifications: i32,
    #[serde(default)]
    pub read_floors: HashMap<String, i32>,
    #[serde(default)]
    pub drafts: HashMap<String, LocalDraftRecord>,
    #[serde(default)]
    pub pinned_topics: Vec<PinnedTopicRecord>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UserPreferences {
    /// "system" | "light" | "dark"
    #[serde(default = "default_appearance")]
    pub appearance: String,
    /// "WARM_ORANGE" | "OFFICIAL_GOLD" | "GEEK_BLUE" | "BAMBOO_GREEN" | "IDEAL_RED" | "SOFT_PURPLE" | "CLEAR_TEAL"
    #[serde(default = "default_theme_option")]
    pub theme_option: String,
    /// "standard" | "lightweight"
    #[serde(default = "default_theme_style")]
    pub theme_style: String,
    /// "lindo_default" | "linuxdo_web" | "soft_charcoal"
    #[serde(default = "default_color_scheme_preset")]
    pub color_scheme_preset: String,
    #[serde(default = "default_font_scale")]
    pub font_scale: f32,
    #[serde(default = "default_split_fraction")]
    pub split_fraction: f32,
    #[serde(default = "default_true")]
    pub compact_feed: bool,
    #[serde(default = "default_true")]
    pub default_search_expanded: bool,
    #[serde(default)]
    pub enable_animations: bool,
    #[serde(default)]
    pub show_home_motto: bool,
    #[serde(default)]
    pub auto_open_first_topic: bool,
    #[serde(default)]
    pub keep_open_topics: bool,
    #[serde(default = "default_true")]
    pub remember_reading_floor: bool,
    #[serde(default)]
    pub hide_mascot: bool,
    #[serde(default)]
    pub expand_floor_replies_by_default: bool,
    #[serde(default)]
    pub show_exact_post_time: bool,
    #[serde(default)]
    pub show_feed_created_time: bool,
    #[serde(default)]
    pub show_feed_bookmark_badge: bool,
    #[serde(default)]
    pub show_feed_topic_excerpt: bool,
    #[serde(default)]
    pub hide_avatars: bool,
    #[serde(default)]
    pub focus_scroll_auto_hide: bool,
    #[serde(default = "default_true")]
    pub enable_message_notifications: bool,
    #[serde(default = "default_true")]
    pub compact_adjacent_reply_quote: bool,
    #[serde(default)]
    pub flat_post_stream_layout: bool,
    #[serde(default)]
    pub quick_silent_bookmark: bool,
    #[serde(default = "default_true")]
    pub show_post_signatures: bool,
    #[serde(default = "default_true")]
    pub play_animated_signatures: bool,
    #[serde(default)]
    pub mouse_side_button_toggle_feed: bool,
    #[serde(default)]
    pub multi_tab_browser_click_mode: bool,
    #[serde(default)]
    pub open_external_links_in_app_window: bool,
    #[serde(default)]
    pub pending_feed_new_topics_only: bool,
    #[serde(default = "default_feed_sort")]
    pub default_feed_sort: String,
    #[serde(default)]
    pub enhance_reading: bool,
    #[serde(default = "default_reader_font_family")]
    pub reader_font_family: String,
    #[serde(default)]
    pub reader_font_step: i32,
    #[serde(default = "default_reader_width_mode")]
    pub reader_width_mode: String,
    #[serde(default = "default_reader_paper_mode")]
    pub reader_paper_mode: String,
    #[serde(default)]
    pub floating_refresh_button: bool,
    #[serde(default)]
    pub vertical_floor_scrubber: bool,
    #[serde(default = "default_true")]
    pub quick_immersive_reader: bool,
    #[serde(default)]
    pub default_immersive_reader: bool,
    #[serde(default)]
    pub show_sidebar_toggle_button: bool,
    #[serde(default)]
    pub show_top_header_toggle_button: bool,
    #[serde(default = "default_floating_refresh_edge")]
    pub floating_refresh_edge: String,
    #[serde(default = "default_floating_refresh_y_ratio")]
    pub floating_refresh_y_ratio: f32,
    #[serde(default)]
    pub nav_order: Vec<String>,
    #[serde(default = "default_discover_section_order")]
    pub discover_section_order: Vec<String>,
    /// "smart_auto" (default), "ech_force_direct", or "system_default".
    #[serde(default = "default_ech_routing_mode")]
    pub ech_routing_mode: String,
    #[serde(default)]
    pub ech_default_direct_v71_migrated: bool,
    #[serde(default)]
    pub ech_proxy_first_v126_migrated: bool,
    #[serde(default = "default_app_icon")]
    pub app_icon: String,
    #[serde(default)]
    pub app_icon_v4_migrated: bool,
    #[serde(default)]
    pub app_icon_v5_migrated: bool,
    #[serde(default)]
    pub app_icon_v5_full_reset_migrated: bool,
}

fn default_appearance() -> String {
    "dark".to_string()
}
fn default_theme_option() -> String {
    "WARM_ORANGE".to_string()
}
fn default_theme_style() -> String {
    "standard".to_string()
}
pub fn normalize_theme_style(raw: &str) -> String {
    if raw.trim().eq_ignore_ascii_case("lightweight") {
        "lightweight".to_string()
    } else {
        "standard".to_string()
    }
}
pub fn default_feed_sort() -> String {
    "latest".to_string()
}
pub fn normalize_default_feed_sort(raw: &str) -> String {
    match raw.trim().to_ascii_lowercase().as_str() {
        "hot" => "hot".to_string(),
        "new" => "new".to_string(),
        "unread" => "unread".to_string(),
        "follow" => "follow".to_string(),
        _ => "latest".to_string(),
    }
}
pub const VALID_APP_ICONS: [&str; 43] = [
    "emblem_auto", "emblem_amber", "emblem_ceramic", "emblem_sunset", "emblem_champagne",
    "lin_auto", "lin_amber", "lin_ceramic", "lin_sunset", "lin_champagne",
    "happy_system", "happy_white", "happy_black",
    "classic_system", "classic_white", "classic_black", "classic_amber",
    "wink_system", "wink_white", "wink_black",
    "surprised_system", "surprised_white", "surprised_black",
    "sleepy_system", "sleepy_white", "sleepy_black",
    "official_system", "official_white", "official_black",
    "code_system", "code_white", "code_black",
    "feather_system", "feather_white", "feather_black",
    "bolt_blue", "bolt_system", "bolt_white", "bolt_black",
    "chat_green", "chat_system", "chat_white", "chat_black",
];
pub fn default_app_icon() -> String {
    "emblem_auto".to_string()
}
pub fn normalize_app_icon(raw: &str) -> String {
    let clean = raw.trim().to_ascii_lowercase();
    if let Some(found) = VALID_APP_ICONS.iter().find(|&&v| v == clean) {
        (*found).to_string()
    } else {
        default_app_icon()
    }
}
pub fn desktop_app_icon_cache_path(key: &str) -> PathBuf {
    let normalized = normalize_app_icon(key);
    lindo_home_dir()
        .join("app-icons")
        .join(format!("{normalized}.png"))
}
pub fn save_desktop_app_icon_cache(key: &str, png_bytes: &[u8]) -> Result<(), String> {
    if png_bytes.len() < 8 || &png_bytes[..8] != b"\x89PNG\r\n\x1a\n" {
        return Err("无效的 PNG 图标数据".to_string());
    }
    let path = desktop_app_icon_cache_path(key);
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("创建图标缓存目录失败: {e}"))?;
    }
    let tmp = path.with_extension("png.tmp");
    fs::write(&tmp, png_bytes).map_err(|e| format!("写入图标缓存失败: {e}"))?;
    enforce_private_file_permissions(&tmp);
    fs::rename(&tmp, &path).map_err(|e| format!("保存图标缓存失败: {e}"))?;
    enforce_private_file_permissions(&path);
    Ok(())
}
pub fn read_desktop_app_icon_cache(key: &str) -> Option<Vec<u8>> {
    let bytes = fs::read(desktop_app_icon_cache_path(key)).ok()?;
    if bytes.len() >= 8 && &bytes[..8] == b"\x89PNG\r\n\x1a\n" {
        Some(bytes)
    } else {
        None
    }
}
pub fn remove_desktop_app_icon_cache(key: &str) {
    let png_path = desktop_app_icon_cache_path(key);
    let _ = fs::remove_file(&png_path);
    let _ = fs::remove_file(png_path.with_extension("ico"));
}
pub fn clear_desktop_app_icon_cache_in_dir(cache_dir: &Path) {
    let Ok(entries) = fs::read_dir(cache_dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let is_icon_artifact = path
            .extension()
            .and_then(|e| e.to_str())
            .is_some_and(|ext| {
                ext.eq_ignore_ascii_case("png")
                    || ext.eq_ignore_ascii_case("ico")
                    || ext.eq_ignore_ascii_case("tmp")
            });
        if is_icon_artifact {
            let _ = fs::remove_file(path);
        }
    }
}
pub fn clear_all_desktop_app_icon_cache() {
    clear_desktop_app_icon_cache_in_dir(&lindo_home_dir().join("app-icons"));
}
fn default_font_scale() -> f32 {
    1.0
}
fn default_split_fraction() -> f32 {
    0.39
}
fn default_true() -> bool {
    true
}
pub const DEFAULT_DISCOVER_SECTION_ORDER: [&str; 4] = [
    "hot-topics",
    "categories",
    "tags",
    "ecosystem",
];

fn default_discover_section_order() -> Vec<String> {
    DEFAULT_DISCOVER_SECTION_ORDER
        .iter()
        .map(|s| (*s).to_string())
        .collect()
}

pub fn normalize_discover_section_order(saved: &[String]) -> Vec<String> {
    let mut normalized = Vec::with_capacity(DEFAULT_DISCOVER_SECTION_ORDER.len());
    for raw in saved {
        if DEFAULT_DISCOVER_SECTION_ORDER.contains(&raw.as_str())
            && !normalized.iter().any(|existing: &String| existing == raw)
        {
            normalized.push(raw.clone());
        }
    }
    for &fallback in &DEFAULT_DISCOVER_SECTION_ORDER {
        if !normalized.iter().any(|existing| existing == fallback) {
            normalized.push(fallback.to_string());
        }
    }
    normalized
}

fn default_floating_refresh_edge() -> String {
    "right".to_string()
}
fn default_floating_refresh_y_ratio() -> f32 {
    0.82
}
fn default_ech_routing_mode() -> String {
    "smart_auto".to_string()
}

/// One-time full network-mode override (`v1.2.6`) resetting ALL upgrading users (regardless of
/// whether they previously persisted `ech_force_direct` or `system_default`) onto `smart_auto`
/// ("代理优先") once, while preserving manual choices saved after the reset.
pub fn migrate_default_direct_preference(prefs: &mut UserPreferences) -> bool {
    if !prefs.ech_proxy_first_v126_migrated {
        prefs.ech_routing_mode = default_ech_routing_mode();
        prefs.ech_default_direct_v71_migrated = true;
        prefs.ech_proxy_first_v126_migrated = true;
        return true;
    }
    if !prefs.ech_default_direct_v71_migrated {
        prefs.ech_default_direct_v71_migrated = true;
        return true;
    }
    false
}

/// One-time full brand reset moving ALL upgrading users (including those who previously
/// customized their app icon or ran earlier v5 beta builds) onto the new Brand v5 `emblem_auto`
/// default once, while preserving any subsequent icon choice made after the reset.
pub fn migrate_default_app_icon_v4_preference(prefs: &mut UserPreferences) -> bool {
    let mut changed = false;
    if !prefs.app_icon_v5_full_reset_migrated {
        prefs.app_icon = default_app_icon();
        prefs.app_icon_v4_migrated = true;
        prefs.app_icon_v5_migrated = true;
        prefs.app_icon_v5_full_reset_migrated = true;
        return true;
    }
    if !prefs.app_icon_v4_migrated {
        prefs.app_icon_v4_migrated = true;
        changed = true;
    }
    if !prefs.app_icon_v5_migrated {
        prefs.app_icon_v5_migrated = true;
        changed = true;
    }
    changed
}
fn default_reader_font_family() -> String {
    "sans".to_string()
}
fn default_reader_width_mode() -> String {
    "standard".to_string()
}
fn default_reader_paper_mode() -> String {
    "theme".to_string()
}
fn default_color_scheme_preset() -> String {
    "lindo_default".to_string()
}

impl Default for UserPreferences {
    fn default() -> Self {
        Self {
            appearance: default_appearance(),
            theme_option: default_theme_option(),
            theme_style: default_theme_style(),
            color_scheme_preset: default_color_scheme_preset(),
            font_scale: default_font_scale(),
            split_fraction: default_split_fraction(),
            compact_feed: true,
            default_search_expanded: true,
            enable_animations: false,
            show_home_motto: false,
            auto_open_first_topic: false,
            keep_open_topics: false,
            remember_reading_floor: true,
            hide_mascot: false,
            expand_floor_replies_by_default: false,
            show_exact_post_time: false,
            show_feed_created_time: false,
            show_feed_bookmark_badge: false,
            show_feed_topic_excerpt: false,
            hide_avatars: false,
            focus_scroll_auto_hide: false,
            enable_message_notifications: true,
            compact_adjacent_reply_quote: true,
            flat_post_stream_layout: false,
            quick_silent_bookmark: false,
            show_post_signatures: true,
            play_animated_signatures: true,
            mouse_side_button_toggle_feed: false,
            multi_tab_browser_click_mode: false,
            open_external_links_in_app_window: false,
            pending_feed_new_topics_only: false,
            default_feed_sort: default_feed_sort(),
            enhance_reading: false,
            reader_font_family: default_reader_font_family(),
            reader_font_step: 0,
            reader_width_mode: default_reader_width_mode(),
            reader_paper_mode: default_reader_paper_mode(),
            floating_refresh_button: false,
            vertical_floor_scrubber: false,
            quick_immersive_reader: true,
            default_immersive_reader: false,
            show_sidebar_toggle_button: false,
            show_top_header_toggle_button: false,
            floating_refresh_edge: default_floating_refresh_edge(),
            floating_refresh_y_ratio: default_floating_refresh_y_ratio(),
            nav_order: Vec::new(),
            discover_section_order: default_discover_section_order(),
            ech_routing_mode: default_ech_routing_mode(),
            ech_default_direct_v71_migrated: true,
            ech_proxy_first_v126_migrated: true,
            app_icon: default_app_icon(),
            app_icon_v4_migrated: true,
            app_icon_v5_migrated: true,
            app_icon_v5_full_reset_migrated: true,
        }
    }
}

fn deserialize_nullable_i64<'de, D>(deserializer: D) -> Result<i64, D::Error>
where
    D: serde::Deserializer<'de>,
{
    Ok(Option::<i64>::deserialize(deserializer)?.unwrap_or(0))
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalDraftRecord {
    pub key: String,
    pub action: String,
    #[serde(default)]
    pub topic_id: Option<i64>,
    #[serde(default)]
    pub post_id: Option<i64>,
    #[serde(default)]
    pub reply_to_post_number: Option<i32>,
    #[serde(default)]
    pub category_id: Option<i32>,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub raw: String,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default, deserialize_with = "deserialize_nullable_i64")]
    pub sequence: i64,
    #[serde(default)]
    pub updated_at: i64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PersistedState {
    // A crash before identity confirmation must restore the last committed account on startup.
    #[serde(default)]
    pub account_change_pending: bool,
    pub current_user: Option<UserProfile>,
    #[serde(default)]
    pub raw_cookies: String,
    #[serde(default)]
    pub cf_clearance_updated_at_ms: u64,
    #[serde(default)]
    pub last_clearance_version: String,
    #[serde(default)]
    pub last_bridge_ua: String,
    #[serde(default)]
    pub client_id: String,
    #[serde(default)]
    pub qr_client_id: String,
    #[serde(default)]
    pub expired_username: Option<String>,
    #[serde(default)]
    pub unread_notifications: i32,
    // Transient, account-scoped dock contribution. Never restored as a forum notification.
    #[serde(skip)]
    pub chat_badge: Option<(i64, i32)>,
    // Host-managed monotonic session generation (Android/HarmonyOS), kept inside `self.state`
    // so `SessionSyncSnapshot` captures `(rust_gen, host_gen, is_logged_in, username)` atomically.
    #[serde(skip)]
    pub host_session_generation: Option<u64>,
    #[serde(default)]
    pub saved_accounts: Vec<SavedAccountEntry>,
    #[serde(default)]
    pub preferences: UserPreferences,
    #[serde(default)]
    pub read_floors: HashMap<String, i32>,
    #[serde(default)]
    pub last_viewed_floors_by_owner: HashMap<String, String>,
    #[serde(default)]
    pub drafts: HashMap<String, LocalDraftRecord>,
    #[serde(default)]
    pub guest_drafts: HashMap<String, LocalDraftRecord>,
    #[serde(default)]
    pub pinned_topics: Vec<PinnedTopicRecord>,
    #[serde(default)]
    pub dismissed_announcement_ids: Vec<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PendingRsaDiskRecord {
    pub private_base64: String,
    pub nonce: String,
    pub created_at_ms: u64,
}

pub fn pending_rsa_path() -> PathBuf {
    lindo_home_dir().join("pending_rsa.json")
}

pub fn save_pending_rsa(record: &PendingRsaDiskRecord) {
    if is_host_managed_encrypted_storage() {
        clear_pending_rsa();
        return;
    }
    let path = pending_rsa_path();
    if let Ok(raw) = serde_json::to_string(record) {
        let _ = fs::write(&path, raw);
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
        }
    }
}

pub fn load_pending_rsa() -> Option<PendingRsaDiskRecord> {
    if is_host_managed_encrypted_storage() {
        return None;
    }
    let raw = fs::read_to_string(pending_rsa_path()).ok()?;
    serde_json::from_str::<PendingRsaDiskRecord>(&raw).ok()
}

pub fn clear_pending_rsa() {
    let _ = fs::remove_file(pending_rsa_path());
}

static CUSTOM_LINDO_HOME_DIR: std::sync::OnceLock<PathBuf> = std::sync::OnceLock::new();

pub fn set_lindo_home_dir(dir: PathBuf) {
    let _ = fs::create_dir_all(&dir);
    let _ = CUSTOM_LINDO_HOME_DIR.set(dir);
}

pub fn has_portable_mode_marker(exe_path: Option<&Path>) -> bool {
    let Some(dir) = exe_path.and_then(|p| p.parent()) else {
        return false;
    };
    if dir
        .to_string_lossy()
        .split(['\\', '/'])
        .any(|seg| seg.eq_ignore_ascii_case("Program Files") || seg.eq_ignore_ascii_case("Program Files (x86)"))
    {
        return false;
    }
    dir.join("portable.txt").is_file() || dir.join(".portable").is_file()
}

pub fn resolve_lindo_home_dir_for_exe(exe_path: Option<&Path>, fallback_home: Option<&Path>) -> PathBuf {
    if has_portable_mode_marker(exe_path) {
        if let Some(dir) = exe_path.and_then(|p| p.parent()) {
            let portable_data = dir.join("data");
            if fs::create_dir_all(&portable_data).is_ok() {
                return portable_data;
            }
        }
    }
    let base = fallback_home
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("."));
    let dir = base.join(".lindo");
    let _ = fs::create_dir_all(&dir);
    dir
}

fn is_cargo_test_binary(exe_path: Option<&Path>) -> bool {
    let Some(exe) = exe_path else {
        return false;
    };
    let parent_is_deps = exe
        .parent()
        .and_then(|p| p.file_name())
        .and_then(|n| n.to_str())
        .is_some_and(|n| n == "deps");
    if !parent_is_deps {
        return false;
    }
    let grandparent_is_profile = exe
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.file_name())
        .and_then(|n| n.to_str())
        .is_some_and(|n| matches!(n, "debug" | "release"));
    if !grandparent_is_profile {
        return false;
    }
    let stem = exe.file_stem().and_then(|s| s.to_str()).unwrap_or("");
    stem.rsplit_once('-')
        .is_some_and(|(_, hash)| hash.len() == 16 && hash.bytes().all(|b| b.is_ascii_hexdigit()))
}

pub fn lindo_home_dir() -> PathBuf {
    if let Some(custom) = CUSTOM_LINDO_HOME_DIR.get() {
        let _ = fs::create_dir_all(custom);
        return custom.clone();
    }
    let exe_path = std::env::current_exe().ok();
    if cfg!(test) || is_cargo_test_binary(exe_path.as_deref()) {
        let dir = std::env::temp_dir().join(format!("lindo-cargo-test-{}", std::process::id()));
        let _ = fs::create_dir_all(&dir);
        return dir;
    }
    let home = dirs::home_dir();
    resolve_lindo_home_dir_for_exe(exe_path.as_deref(), home.as_deref())
}

pub fn tauri_state_path() -> PathBuf {
    lindo_home_dir().join("tauri_state.json")
}

pub fn legacy_properties_path() -> PathBuf {
    lindo_home_dir().join("session.properties")
}

fn unescape_java_property(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let chars: Vec<char> = raw.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\\' && i + 1 < chars.len() {
            match chars[i + 1] {
                'n' => {
                    out.push('\n');
                    i += 2;
                }
                'r' => {
                    out.push('\r');
                    i += 2;
                }
                't' => {
                    out.push('\t');
                    i += 2;
                }
                'u' if i + 5 < chars.len() => {
                    let hex: String = chars[i + 2..i + 6].iter().collect();
                    if let Ok(code) = u32::from_str_radix(&hex, 16) {
                        if let Some(ch) = char::from_u32(code) {
                            out.push(ch);
                            i += 6;
                            continue;
                        }
                    }
                    out.push(chars[i + 1]);
                    i += 2;
                }
                other => {
                    out.push(other);
                    i += 2;
                }
            }
        } else {
            out.push(chars[i]);
            i += 1;
        }
    }
    out
}

fn parse_java_properties(content: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    for line in content.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') || trimmed.starts_with('!') {
            continue;
        }
        // Find first unescaped '=' or ':'
        let bytes = trimmed.as_bytes();
        let mut sep = None;
        let mut idx = 0;
        while idx < bytes.len() {
            if bytes[idx] == b'\\' {
                idx += 2;
                continue;
            }
            if bytes[idx] == b'=' || bytes[idx] == b':' {
                sep = Some(idx);
                break;
            }
            idx += 1;
        }
        if let Some(pos) = sep {
            let key = unescape_java_property(trimmed[..pos].trim());
            let val = unescape_java_property(trimmed[pos + 1..].trim());
            map.insert(key, val);
        }
    }
    map
}

#[derive(Deserialize)]
struct LegacySavedAccountsStore {
    #[serde(default)]
    sessions: Vec<LegacySavedSession>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct LegacySavedSession {
    profile: UserProfile,
    #[serde(default)]
    cookies: String,
    #[serde(default)]
    needs_login: bool,
}

pub fn load_or_migrate_state() -> PersistedState {
    if is_host_managed_encrypted_storage() {
        purge_plaintext_state_files();
        return PersistedState {
            client_id: format!("lindo-mobile-{}", uuid::Uuid::new_v4().simple()),
            qr_client_id: format!("lindo-qr-{}", uuid::Uuid::new_v4()),
            ..Default::default()
        };
    }
    load_or_migrate_state_from_paths(&tauri_state_path(), &legacy_properties_path())
}

pub fn load_or_migrate_state_from_paths(state_file: &Path, legacy_file: &Path) -> PersistedState {
    let mut state: Option<PersistedState> = fs::read_to_string(state_file)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok());

    let legacy_props = fs::read_to_string(legacy_file)
        .ok()
        .map(|s| parse_java_properties(&s));

    if state.is_none() {
        let mut fresh = PersistedState {
            client_id: format!("lindo-desktop-{}", uuid::Uuid::new_v4().simple()),
            qr_client_id: format!("lindo-qr-{}", uuid::Uuid::new_v4()),
            ..Default::default()
        };
        if let Some(ref props) = legacy_props {
            apply_legacy_props(&mut fresh, props);
            if let Some(parent) = state_file.parent() {
                clear_desktop_app_icon_cache_in_dir(&parent.join("app-icons"));
            }
            let _ = fs::rename(legacy_file, legacy_file.with_extension("properties.migrated"));
        }
        save_state_to_path(&fresh, state_file);
        return fresh;
    }

    let mut existing = state.take().unwrap();
    if existing.client_id.is_empty() {
        existing.client_id = legacy_props
            .as_ref()
            .and_then(|p| p.get("client_id").cloned())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("lindo-desktop-{}", uuid::Uuid::new_v4().simple()));
    }
    if existing.qr_client_id.trim().is_empty() {
        existing.qr_client_id = format!("lindo-qr-{}", uuid::Uuid::new_v4());
    }
    // Retire stale legacy session.properties once tauri_state.json already exists so expired sessions are NEVER resurrected on restart!
    if legacy_file.exists() {
        let _ = fs::rename(legacy_file, legacy_file.with_extension("properties.migrated"));
    }
    existing.preferences.theme_style =
        normalize_theme_style(&existing.preferences.theme_style);
    existing.preferences.app_icon =
        normalize_app_icon(&existing.preferences.app_icon);
    existing.preferences.discover_section_order =
        normalize_discover_section_order(&existing.preferences.discover_section_order);
    existing.preferences.default_feed_sort =
        normalize_default_feed_sort(&existing.preferences.default_feed_sort);
    existing.pinned_topics = normalize_pinned_topics(existing.pinned_topics);
    for acct in &mut existing.saved_accounts {
        acct.pinned_topics = normalize_pinned_topics(std::mem::take(&mut acct.pinned_topics));
    }
    let migrated_default_direct = migrate_default_direct_preference(&mut existing.preferences);
    let needs_v5_full_reset = !existing.preferences.app_icon_v5_full_reset_migrated;
    let migrated_default_icon = migrate_default_app_icon_v4_preference(&mut existing.preferences);
    if needs_v5_full_reset {
        if let Some(parent) = state_file.parent() {
            clear_desktop_app_icon_cache_in_dir(&parent.join("app-icons"));
        }
    }
    prune_read_floors_map(&mut existing.read_floors, MAX_PERSISTED_READ_FLOORS);
    if migrated_default_direct || migrated_default_icon {
        save_state_to_path(&existing, state_file);
    } else {
        enforce_private_file_permissions(state_file);
    }
    existing
}

fn apply_legacy_props(target: &mut PersistedState, props: &HashMap<String, String>) {
    if let Some(cid) = props.get("client_id").filter(|s| !s.is_empty()) {
        target.client_id = cid.clone();
    }
    if let Some(raw_cookies) = props.get("raw_cookies").filter(|s| !s.is_empty()) {
        target.raw_cookies = raw_cookies.clone();
    }
    if let Some(uname) = props.get("username").filter(|s| !s.is_empty() && *s != "linuxdo_user") {
        let user_id = props.get("user_id").and_then(|v| v.parse::<i64>().ok()).unwrap_or(0);
        let display_name = props
            .get("display_name")
            .filter(|s| !s.is_empty())
            .cloned()
            .unwrap_or_else(|| uname.clone());
        let avatar_template = props.get("avatar_template").cloned().unwrap_or_default();
        let animated_avatar = props.get("animated_avatar").filter(|s| !s.is_empty()).cloned();
        let trust_level = props.get("trust_level").and_then(|v| v.parse::<i32>().ok()).unwrap_or(1);
        let user_title = props.get("user_title").filter(|s| !s.is_empty()).cloned();
        target.current_user = Some(UserProfile {
            user_id,
            username: uname.clone(),
            display_name,
            avatar_template,
            animated_avatar,
            trust_level,
            user_title,
            can_use_templates: None,
            admin: false,
            moderator: false,
        });
    }
    if let Some(unread) = props.get("unread_notifications").and_then(|v| v.parse::<i32>().ok()) {
        target.unread_notifications = unread;
    }
    if let Some(saved_json) = props.get("saved_accounts").filter(|s| !s.is_empty()) {
        if let Ok(parsed) = serde_json::from_str::<LegacySavedAccountsStore>(saved_json) {
            target.saved_accounts = parsed
                .sessions
                .into_iter()
                .filter(|s| !s.profile.username.is_empty() && s.profile.username != "linuxdo_user")
                .map(|s| SavedAccountEntry {
                    profile: s.profile,
                    cookies: s.cookies,
                    needs_login: s.needs_login,
                    unread_notifications: 0,
                    read_floors: HashMap::new(),
                    drafts: HashMap::new(),
                    pinned_topics: Vec::new(),
                })
                .collect();
        }
    }
    // Preferences
    if let Some(app_mode) = props.get("ui_appearance").or_else(|| props.get("mac_appearance")) {
        let lower = app_mode.to_lowercase();
        if lower == "light" || lower == "dark" || lower == "system" {
            target.preferences.appearance = lower;
        }
    } else if let Some(dark) = props.get("ui_dark_theme") {
        target.preferences.appearance = if dark == "false" { "light".into() } else { "dark".into() };
    }
    if let Some(theme) = props
        .get("ui_theme_accent")
        .or_else(|| props.get("theme_option"))
        .filter(|s| !s.is_empty())
    {
        target.preferences.theme_option = theme.clone();
    }
    if let Some(style) = props.get("ui_theme_style").filter(|s| !s.is_empty()) {
        target.preferences.theme_style = normalize_theme_style(style);
    }
    if let Some(anim) = props
        .get("ui_enable_animations")
        .and_then(|value| value.parse::<bool>().ok())
    {
        target.preferences.enable_animations = anim;
    }
    if let Some(search_exp) = props
        .get("ui_home_search_expanded")
        .and_then(|value| value.parse::<bool>().ok())
    {
        target.preferences.default_search_expanded = search_exp;
    }
    if let Some(hide_mascot) = props.get("ui_hide_mascot").and_then(|value| value.parse::<bool>().ok()) {
        target.preferences.hide_mascot = hide_mascot;
    }
    if let Some(scale) = props
        .get("ui_font_scale_v4")
        .or_else(|| props.get("ui_font_scale_v3"))
        .or_else(|| props.get("ui_font_scale_mac_v3"))
        .or_else(|| props.get("ui_font_scale_v2"))
        .and_then(|v| v.parse::<f32>().ok())
    {
        target.preferences.font_scale = scale.clamp(0.85, 1.35);
    }
    if let Some(split) = props.get("ui_split_fraction").and_then(|v| v.parse::<f32>().ok()) {
        target.preferences.split_fraction = split.clamp(0.28, 0.62);
    }
    if let Some(show_motto) = props.get("ui_show_home_motto").and_then(|value| value.parse::<bool>().ok()) {
        target.preferences.show_home_motto = show_motto;
    }
    if let Some(auto_open) = props.get("ui_auto_open_first_topic").and_then(|value| value.parse::<bool>().ok()) {
        target.preferences.auto_open_first_topic = auto_open;
    }
    if let Some(compact) = props.get("ui_compact_feed").or_else(|| props.get("is_compact_feed")) {
        target.preferences.compact_feed = compact == "true";
    }
    // Legacy Java `ui_app_icon` is intentionally not carried forward so upgraded users start on
    // the Brand v5 default icon once; subsequent desktop selections persist via `tauri_state.json`.
    if let Some(reads) = props.get("read_topic_posts").filter(|s| !s.is_empty()) {
        for pair in reads.split(',') {
            if let Some((tid, floor)) = pair.split_once(':') {
                if let Ok(f) = floor.trim().parse::<i32>() {
                    target.read_floors.insert(tid.trim().to_string(), f);
                }
            }
        }
    }
    if let Some(floors_raw) = props.get("topic_last_viewed_floors").filter(|s| !s.trim().is_empty()) {
        if let Ok(parsed) = serde_json::from_str::<HashMap<String, i32>>(floors_raw) {
            for (tid, floor) in parsed {
                let entry = target.read_floors.entry(tid).or_insert(0);
                if floor > *entry {
                    *entry = floor;
                }
            }
        } else {
            for pair in floors_raw.split(',') {
                if let Some((tid, floor)) = pair.split_once(':') {
                    if let Ok(f) = floor.trim().parse::<i32>() {
                        let entry = target.read_floors.entry(tid.trim().to_string()).or_insert(0);
                        if f > *entry {
                            *entry = f;
                        }
                    }
                }
            }
        }
    }
    if let Some(pinned_raw) = props.get("pinned_topics").filter(|s| !s.trim().is_empty()) {
        if let Ok(items) = serde_json::from_str::<Vec<PinnedTopicRecord>>(pinned_raw) {
            target.pinned_topics = items;
        }
    }
    if let Some(drafts_raw) = props.get("composer_drafts").filter(|s| !s.trim().is_empty()) {
        if let Ok(map) = serde_json::from_str::<HashMap<String, LocalDraftRecord>>(drafts_raw) {
            for (k, v) in map {
                target.drafts.insert(k, v);
            }
        } else if let Ok(list) = serde_json::from_str::<Vec<LocalDraftRecord>>(drafts_raw) {
            for item in list {
                target.drafts.insert(item.key.clone(), item);
            }
        }
    }
}

// Keep this aligned with BridgeEngine::account_cookies_to_restore. The browser
// owns transient cookies, including partitioned clearance and single-use _rt.
pub fn account_cookie_snapshot(raw: &str) -> String {
    crate::net::network_history::account_cookie_snapshot(raw)
}

impl PersistedState {
    pub fn retain_account_cookies(&mut self) {
        self.raw_cookies = account_cookie_snapshot(&self.raw_cookies);
        self.cf_clearance_updated_at_ms = 0;
        for account in &mut self.saved_accounts {
            account.cookies = account_cookie_snapshot(&account.cookies);
        }
    }
}

pub fn snapshot_active_account_state(st: &mut PersistedState) {
    let Some(ref active) = st.current_user else {
        // R3-02: Preserve any drafts saved while unauthenticated in a dedicated guest bucket
        // so switching into or logging into a saved account never evaporates guest input.
        st.guest_drafts = st.drafts.clone();
        return;
    };
    let active_username = active.username.trim();
    if active_username.is_empty() || active_username == "linuxdo_user" {
        return;
    }
    if let Some(entry) = st
        .saved_accounts
        .iter_mut()
        .find(|a| a.profile.username.eq_ignore_ascii_case(active_username))
    {
        entry.profile = active.clone();
        entry.unread_notifications = st.unread_notifications.max(0);
        entry.read_floors = st.read_floors.clone();
        entry.drafts = st.drafts.clone();
        entry.pinned_topics = st.pinned_topics.clone();
    } else {
        st.saved_accounts.push(SavedAccountEntry {
            profile: active.clone(),
            cookies: account_cookie_snapshot(&st.raw_cookies),
            needs_login: false,
            unread_notifications: st.unread_notifications.max(0),
            read_floors: st.read_floors.clone(),
            drafts: st.drafts.clone(),
            pinned_topics: st.pinned_topics.clone(),
        });
    }
}

pub fn apply_switch_saved_account_state(
    st: &mut PersistedState,
    target_username: &str,
) -> Option<SavedAccountEntry> {
    snapshot_active_account_state(st);
    let target = st
        .saved_accounts
        .iter()
        .find(|a| a.profile.username.eq_ignore_ascii_case(target_username))
        .cloned()?;
    if target.needs_login || target.cookies.is_empty() {
        return None;
    }
    st.current_user = Some(target.profile.clone());
    st.raw_cookies = target.cookies.clone();
    st.expired_username = None;
    st.unread_notifications = target.unread_notifications.max(0);
    st.chat_badge = None;
    st.read_floors = target.read_floors.clone();
    st.drafts = target.drafts.clone();
    st.pinned_topics = normalize_pinned_topics(target.pinned_topics.clone());
    Some(target)
}

pub fn apply_logout_state(st: &mut PersistedState, remove_saved: bool) {
    if remove_saved {
        if let Some(ref u) = st.current_user {
            let uname = u.username.clone();
            st.saved_accounts
                .retain(|a| !a.profile.username.eq_ignore_ascii_case(&uname));
        }
    } else {
        snapshot_active_account_state(st);
    }
    st.current_user = None;
    st.expired_username = None;
    st.unread_notifications = 0;
    st.chat_badge = None;
    st.read_floors.clear();
    st.drafts = st.guest_drafts.clone();
    st.pinned_topics.clear();
    let cf_only: Vec<String> = st
        .raw_cookies
        .split(';')
        .map(|s| s.trim())
        .filter(|s| {
            !s.is_empty() && !s.starts_with("_t=") && !s.starts_with("_forum_session=")
        })
        .map(|s| s.to_string())
        .collect();
    st.raw_cookies = cf_only.join("; ");
}

fn enforce_private_file_permissions(path: &Path) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o600));
    }
    #[cfg(not(unix))]
    {
        let _ = path;
    }
}

pub const MAX_PERSISTED_READ_FLOORS: usize = 2000;

/// Bounds `read_floors` so `tauri_state.json` never grows unboundedly across months of browsing.
/// Evicts the smallest numeric Discourse topic IDs first (oldest topics) deterministically.
pub fn prune_read_floors_map(map: &mut HashMap<String, i32>, max_entries: usize) {
    if map.len() <= max_entries {
        return;
    }
    let excess = map.len() - max_entries;
    let mut keys: Vec<(u64, String)> = map
        .keys()
        .map(|k| (k.parse::<u64>().unwrap_or(0), k.clone()))
        .collect();
    keys.sort_unstable_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
    for (_, k) in keys.into_iter().take(excess) {
        map.remove(&k);
    }
}

static STATE_FILE_WRITE_LOCK: std::sync::OnceLock<std::sync::Mutex<()>> = std::sync::OnceLock::new();

pub fn try_save_state_to_path(state: &PersistedState, path: &Path) -> Result<(), String> {
    if is_host_managed_encrypted_storage() {
        let _ = fs::remove_file(path);
        let _ = fs::remove_file(path.with_extension("json.tmp"));
        return Ok(());
    }
    let mut sanitized = state.clone();
    prune_read_floors_map(&mut sanitized.read_floors, MAX_PERSISTED_READ_FLOORS);
    sanitized.pinned_topics = normalize_pinned_topics(sanitized.pinned_topics);
    for acct in &mut sanitized.saved_accounts {
        acct.pinned_topics = normalize_pinned_topics(std::mem::take(&mut acct.pinned_topics));
    }
    sanitized.retain_account_cookies();

    if let Some(parent) = path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("无法创建状态目录 {}: {e}", parent.display()))?;
        }
    }
    let _write_guard = STATE_FILE_WRITE_LOCK
        .get_or_init(|| std::sync::Mutex::new(()))
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let tmp = path.with_extension("json.tmp");
    let serialized = serde_json::to_string_pretty(&sanitized)
        .map_err(|e| format!("序列化本地状态失败: {e}"))?;
    fs::write(&tmp, serialized)
        .map_err(|e| format!("写入临时状态文件 {} 失败: {e}", tmp.display()))?;
    enforce_private_file_permissions(&tmp);
    if let Err(e) = fs::rename(&tmp, path) {
        let _ = fs::remove_file(&tmp);
        return Err(format!("替换本地状态文件 {} 失败: {e}", path.display()));
    }
    enforce_private_file_permissions(path);
    Ok(())
}

pub fn try_save_state(state: &PersistedState) -> Result<(), String> {
    if is_host_managed_encrypted_storage() {
        return Ok(());
    }
    try_save_state_to_path(state, &tauri_state_path())
}

pub fn save_state_to_path(state: &PersistedState, path: &Path) {
    let _ = try_save_state_to_path(state, path);
}

pub fn save_state(state: &PersistedState) {
    let _ = try_save_state(state);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_user(id: i64, username: &str) -> UserProfile {
        UserProfile {
            user_id: id,
            username: username.to_string(),
            display_name: username.to_string(),
            avatar_template: String::new(),
            animated_avatar: None,
            trust_level: 2,
            user_title: None,
            can_use_templates: None,
            admin: false,
            moderator: false,
        }
    }

    fn sample_draft(key: &str, raw: &str) -> LocalDraftRecord {
        LocalDraftRecord {
            key: key.to_string(),
            action: "REPLY".to_string(),
            topic_id: Some(42),
            post_id: None,
            reply_to_post_number: None,
            category_id: None,
            title: "Draft Title".to_string(),
            raw: raw.to_string(),
            tags: vec![],
            sequence: 1,
            updated_at: 1_700_000_000,
        }
    }

    #[test]
    fn reading_position_is_independent_of_tabs_and_can_be_disabled() {
        let mut old: UserPreferences = serde_json::from_str("{}").unwrap();
        assert!(old.remember_reading_floor);
        assert!(old.quick_immersive_reader);
        assert!(!old.default_immersive_reader);
        assert!(!old.keep_open_topics);
        old.remember_reading_floor = false;
        old.quick_immersive_reader = false;
        old.default_immersive_reader = true;
        let serialized = serde_json::to_value(&old).unwrap();
        assert_eq!(serialized["rememberReadingFloor"], false);
        assert_eq!(serialized["quickImmersiveReader"], false);
        assert_eq!(serialized["defaultImmersiveReader"], true);
        let decoded = serde_json::from_value::<UserPreferences>(serialized).unwrap();
        assert!(!decoded.remember_reading_floor);
        assert!(!decoded.quick_immersive_reader);
        assert!(decoded.default_immersive_reader);
    }

    #[test]
    fn auto_open_first_topic_defaults_off_and_preserves_an_explicit_opt_in() {
        let old: UserPreferences = serde_json::from_str("{}").unwrap();
        assert!(!old.auto_open_first_topic);
        let mut state = PersistedState::default();
        assert!(!state.preferences.auto_open_first_topic);
        let prefs = HashMap::from([("ui_auto_open_first_topic".to_owned(), "true".to_owned())]);
        apply_legacy_props(&mut state, &prefs);
        let persisted = serde_json::to_value(&state.preferences).unwrap();
        assert_eq!(persisted["autoOpenFirstTopic"], true);
        assert!(serde_json::from_value::<UserPreferences>(persisted).unwrap().auto_open_first_topic);
    }

    #[test]
    fn show_home_motto_defaults_off_and_preserves_an_explicit_opt_in() {
        let old: UserPreferences = serde_json::from_str("{}").unwrap();
        assert!(!old.show_home_motto);
        let mut state = PersistedState::default();
        assert!(!state.preferences.show_home_motto);
        let prefs = HashMap::from([("ui_show_home_motto".to_owned(), "true".to_owned())]);
        apply_legacy_props(&mut state, &prefs);
        let persisted = serde_json::to_value(&state.preferences).unwrap();
        assert_eq!(persisted["showHomeMotto"], true);
        assert!(serde_json::from_value::<UserPreferences>(persisted).unwrap().show_home_motto);
    }

    #[test]
    fn saved_account_entry_deserializes_legacy_json_without_drafts_field() {
        let legacy_json = r#"{
            "profile": { "userId": 1, "username": "alice", "displayName": "Alice", "avatarTemplate": "" },
            "cookies": "_t=tok_a",
            "needsLogin": false,
            "readFloors": { "100": 5 }
        }"#;
        let parsed: SavedAccountEntry = serde_json::from_str(legacy_json).expect("legacy parse");
        assert_eq!(parsed.profile.username, "alice");
        assert!(!parsed.profile.admin);
        assert!(!parsed.profile.moderator);
        assert_eq!(parsed.read_floors.get("100"), Some(&5));
        assert!(parsed.drafts.is_empty());
    }

    #[test]
    fn switch_and_logout_isolate_read_floors_and_drafts_per_account() {
        let mut st = PersistedState::default();
        st.current_user = Some(sample_user(1, "alice"));
        st.raw_cookies = "_t=tok_alice".to_string();
        st.read_floors.insert("101".to_string(), 12);
        st.drafts
            .insert("topic_101".to_string(), sample_draft("topic_101", "Alice secret draft"));

        let mut bob_floors = HashMap::new();
        bob_floors.insert("202".to_string(), 7);
        let mut bob_drafts = HashMap::new();
        bob_drafts.insert("new_topic".to_string(), sample_draft("new_topic", "Bob draft"));
        st.saved_accounts.push(SavedAccountEntry {
            profile: sample_user(1, "alice"),
            cookies: "_t=tok_alice".to_string(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        st.saved_accounts.push(SavedAccountEntry {
            profile: sample_user(2, "bob"),
            cookies: "_t=tok_bob".to_string(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: bob_floors,
            drafts: bob_drafts,
            pinned_topics: Vec::new(),
        });

        // Switch Alice -> Bob: Alice's floors & drafts snapshotted, Bob's restored
        assert!(apply_switch_saved_account_state(&mut st, "bob").is_some());
        assert_eq!(st.current_user.as_ref().unwrap().username, "bob");
        assert_eq!(st.read_floors.get("202"), Some(&7));
        assert!(!st.read_floors.contains_key("101"));
        assert!(st.drafts.contains_key("new_topic"));
        assert!(!st.drafts.contains_key("topic_101"));

        // Logout Bob (keep saved): active floors/drafts cleared, Bob's saved snapshot intact
        st.read_floors.insert("303".to_string(), 9);
        apply_logout_state(&mut st, false);
        assert!(st.current_user.is_none());
        assert!(st.read_floors.is_empty());
        assert!(st.drafts.is_empty());

        // Switch back to Alice: Alice's original floors & drafts restored with zero Bob leakage
        assert!(apply_switch_saved_account_state(&mut st, "alice").is_some());
        assert_eq!(st.read_floors.get("101"), Some(&12));
        assert_eq!(st.drafts.get("topic_101").unwrap().raw, "Alice secret draft");
        assert!(!st.drafts.contains_key("new_topic"));

        // Switch to Bob: Bob's updated floor 303 preserved
        assert!(apply_switch_saved_account_state(&mut st, "bob").is_some());
        assert_eq!(st.read_floors.get("303"), Some(&9));
    }

    #[test]
    fn legacy_and_new_account_snapshots_only_restore_account_cookies() {
        let dir = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
        let path = dir.join("tauri_state.json");
        let mut state: PersistedState = serde_json::from_str("{}").unwrap();
        assert!(state.last_clearance_version.is_empty());
        state.current_user = Some(sample_user(1, "alice"));
        state.raw_cookies = "_t=alice==; cf_clearance=old; _rt=once; _forum_session=session".into();
        snapshot_active_account_state(&mut state);
        assert_eq!(state.saved_accounts[0].cookies, "_t=alice==; _forum_session=session");
        state.saved_accounts[0].cookies.push_str("; __cf_bm=old; _cfuvid=id; cf_chl_rc_i=1");
        state.last_clearance_version = "test".into();
        save_state_to_path(&state, &path);
        let saved: PersistedState = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
        assert_eq!(saved.last_clearance_version, "test");
        assert!(state.raw_cookies.contains("cf_clearance=old"));
        state.retain_account_cookies();
        for restored in [state, saved] {
            assert_eq!(restored.raw_cookies, "_t=alice==; _forum_session=session");
            assert_eq!(restored.saved_accounts[0].cookies, restored.raw_cookies);
        }
        fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn save_state_to_path_enforces_0600_permissions_even_on_existing_loose_file() {
        use std::os::unix::fs::PermissionsExt;

        let dir = std::env::temp_dir().join(format!(
            "lindo_state_perm_test_{}",
            uuid::Uuid::new_v4().simple()
        ));
        let path = dir.join("tauri_state.json");
        fs::create_dir_all(&dir).unwrap();
        fs::write(&path, "{}").unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(0o644)).unwrap();

        let mut st = PersistedState::default();
        st.raw_cookies = "_t=secret_session_cookie; cf_clearance=drop_me".to_string();
        save_state_to_path(&st, &path);

        let mode = fs::metadata(&path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o600, "tauri_state.json must have 0o600 permissions");
        assert!(
            !path.with_extension("json.tmp").exists(),
            "temporary file must be renamed atomically"
        );
        let saved_text = fs::read_to_string(&path).unwrap();
        assert!(saved_text.contains("_t=secret_session_cookie"));
        assert!(!saved_text.contains("cf_clearance="));

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn prune_read_floors_map_caps_entries_and_evicts_oldest_topic_ids_first() {
        let mut floors = HashMap::new();
        for tid in 1..=2050 {
            floors.insert(tid.to_string(), (tid % 50) as i32 + 1);
        }
        prune_read_floors_map(&mut floors, MAX_PERSISTED_READ_FLOORS);
        assert_eq!(floors.len(), MAX_PERSISTED_READ_FLOORS);
        // Oldest 50 topic IDs (1..=50) evicted, newest 2000 (51..=2050) retained
        assert!(!floors.contains_key("1"));
        assert!(!floors.contains_key("50"));
        assert!(floors.contains_key("51"));
        assert!(floors.contains_key("2050"));
    }

    #[test]
    fn discover_section_order_defaults_on_legacy_json_and_normalizes_invalid_entries() {
        // 1. Legacy tauri_state.json without `discoverSectionOrder` deserializes cleanly to Item 5 default
        let legacy_prefs: UserPreferences = serde_json::from_str(r#"{"appearance":"dark"}"#).unwrap();
        assert_eq!(
            legacy_prefs.discover_section_order,
            vec!["hot-topics", "categories", "tags", "ecosystem"]
        );

        // 2. Partial / duplicate / unknown section IDs self-heal without dropping sections
        let repaired = normalize_discover_section_order(&[
            "ecosystem".to_string(),
            "obsolete".to_string(),
            "ecosystem".to_string(),
            "tags".to_string(),
        ]);
        assert_eq!(repaired, vec!["ecosystem", "tags", "hot-topics", "categories"]);

        // 3. Round-trip camelCase JSON persistence via save_state_to_path
        let dir = std::env::temp_dir().join(format!(
            "lindo_discover_order_test_{}",
            uuid::Uuid::new_v4().simple()
        ));
        let path = dir.join("tauri_state.json");
        let mut st = PersistedState::default();
        st.preferences.discover_section_order =
            vec!["tags".into(), "hot-topics".into(), "ecosystem".into(), "categories".into()];
        save_state_to_path(&st, &path);

        let raw = fs::read_to_string(&path).unwrap();
        assert!(raw.contains("\"discoverSectionOrder\""));
        let reloaded: PersistedState = serde_json::from_str(&raw).unwrap();
        assert_eq!(
            reloaded.preferences.discover_section_order,
            vec!["tags", "hot-topics", "ecosystem", "categories"]
        );
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn theme_style_and_hide_mascot_default_safely_and_roundtrip() {
        // Legacy JSON missing both fields defaults to standard theme + mascot visible
        let legacy_prefs: UserPreferences = serde_json::from_str(r#"{"appearance":"dark"}"#).unwrap();
        assert_eq!(legacy_prefs.theme_style, "standard");
        assert!(!legacy_prefs.hide_mascot);

        assert_eq!(normalize_theme_style("LIGHTWEIGHT"), "lightweight");
        assert_eq!(normalize_theme_style(" lightweight "), "lightweight");
        assert_eq!(normalize_theme_style("unexpected"), "standard");

        let dir = std::env::temp_dir().join(format!(
            "lindo_theme_style_test_{}",
            uuid::Uuid::new_v4().simple()
        ));
        let path = dir.join("tauri_state.json");
        let mut st = PersistedState::default();
        st.preferences.theme_style = "lightweight".into();
        st.preferences.hide_mascot = true;
        save_state_to_path(&st, &path);

        let raw = fs::read_to_string(&path).unwrap();
        assert!(raw.contains("\"themeStyle\""));
        assert!(raw.contains("\"hideMascot\""));
        let reloaded: PersistedState = serde_json::from_str(&raw).unwrap();
        assert_eq!(reloaded.preferences.theme_style, "lightweight");
        assert!(reloaded.preferences.hide_mascot);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn floating_refresh_preferences_default_off_and_roundtrip() {
        let legacy_prefs: UserPreferences = serde_json::from_str(r#"{"appearance":"dark"}"#).unwrap();
        assert!(!legacy_prefs.floating_refresh_button);
        assert!(!legacy_prefs.vertical_floor_scrubber);
        // 旧版状态文件没有 enhanceReading / colorSchemePreset 字段时，必须回退默认。
        assert!(!legacy_prefs.enhance_reading);
        assert_eq!(legacy_prefs.color_scheme_preset, "lindo_default");
        assert!(!legacy_prefs.show_exact_post_time);
        assert!(!legacy_prefs.expand_floor_replies_by_default);
        assert_eq!(legacy_prefs.default_feed_sort, "latest");
        assert!(legacy_prefs.compact_adjacent_reply_quote);
        assert_eq!(legacy_prefs.floating_refresh_edge, "right");
        assert!((legacy_prefs.floating_refresh_y_ratio - 0.82).abs() < 0.001);

        let dir = std::env::temp_dir().join(format!(
            "lindo_floating_refresh_test_{}",
            uuid::Uuid::new_v4().simple()
        ));
        let path = dir.join("tauri_state.json");
        let mut st = PersistedState::default();
        st.preferences.floating_refresh_button = true;
        st.preferences.vertical_floor_scrubber = true;
        st.preferences.enhance_reading = true;
        st.preferences.show_exact_post_time = true;
        st.preferences.expand_floor_replies_by_default = true;
        st.preferences.compact_adjacent_reply_quote = false;
        st.preferences.floating_refresh_edge = "left".into();
        st.preferences.floating_refresh_y_ratio = 0.35;
        save_state_to_path(&st, &path);

        let raw = fs::read_to_string(&path).unwrap();
        assert!(raw.contains("\"floatingRefreshButton\""));
        assert!(raw.contains("\"verticalFloorScrubber\""));
        assert!(raw.contains("\"enhanceReading\""));
        assert!(raw.contains("\"expandFloorRepliesByDefault\""));
        assert!(raw.contains("\"compactAdjacentReplyQuote\""));
        assert!(raw.contains("\"floatingRefreshEdge\""));
        assert!(raw.contains("\"floatingRefreshYRatio\""));
        let reloaded: PersistedState = serde_json::from_str(&raw).unwrap();
        assert!(reloaded.preferences.floating_refresh_button);
        assert!(reloaded.preferences.vertical_floor_scrubber);
        assert!(reloaded.preferences.enhance_reading);
        assert!(raw.contains("\"showExactPostTime\""));
        assert!(reloaded.preferences.show_exact_post_time);
        assert!(reloaded.preferences.expand_floor_replies_by_default);
        assert!(!reloaded.preferences.compact_adjacent_reply_quote);
        assert_eq!(reloaded.preferences.floating_refresh_edge, "left");
        assert!((reloaded.preferences.floating_refresh_y_ratio - 0.35).abs() < 0.001);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn default_feed_sort_defaults_normalizes_and_roundtrips() {
        let legacy_prefs: UserPreferences = serde_json::from_str(r#"{"appearance":"dark"}"#).unwrap();
        assert_eq!(legacy_prefs.default_feed_sort, "latest");
        assert_eq!(normalize_default_feed_sort(" HOT "), "hot");
        assert_eq!(normalize_default_feed_sort("unread"), "unread");
        assert_eq!(normalize_default_feed_sort("invalid"), "latest");

        let dir = std::env::temp_dir().join(format!(
            "lindo_default_feed_sort_test_{}",
            uuid::Uuid::new_v4().simple()
        ));
        let path = dir.join("tauri_state.json");
        let mut st = PersistedState::default();
        st.preferences.default_feed_sort = "hot".into();
        save_state_to_path(&st, &path);

        let raw = fs::read_to_string(&path).unwrap();
        assert!(raw.contains("\"defaultFeedSort\""));
        let reloaded: PersistedState = serde_json::from_str(&raw).unwrap();
        assert_eq!(reloaded.preferences.default_feed_sort, "hot");
        let _ = fs::remove_dir_all(&dir);
    }

    fn sample_pinned(topic_id: i64, title: &str) -> PinnedTopicRecord {
        PinnedTopicRecord {
            topic_id,
            title: title.to_string(),
            slug: format!("topic-{topic_id}"),
            category_name: "开发调优".to_string(),
            category_color_hex: "0088CC".to_string(),
            tags: vec!["Rust".to_string(), "Tauri".to_string()],
            author_username: "alice".to_string(),
            author_avatar_template: "/user_avatar/linux.do/alice/{size}/1.png".to_string(),
            pinned_at: 1_700_000_000 + topic_id,
            ..Default::default()
        }
    }

    #[test]
    fn pinned_topics_deserialize_legacy_json_and_normalize_cap_dedup_and_control_chars() {
        // 1. Legacy JSON without `pinnedTopics` deserializes cleanly to empty Vec
        let legacy_state: PersistedState = serde_json::from_str(r#"{"unreadNotifications": 0}"#).unwrap();
        assert!(legacy_state.pinned_topics.is_empty());

        let legacy_acct: SavedAccountEntry = serde_json::from_str(
            r#"{"profile":{"userId":1,"username":"alice","displayName":"Alice","avatarTemplate":""}}"#,
        )
        .unwrap();
        assert!(legacy_acct.pinned_topics.is_empty());

        // 2. Deduplicates by topic_id, filters invalid <= 0 IDs, strips control chars, trims, caps at 20
        let mut raw = vec![
            sample_pinned(0, "invalid zero"),
            sample_pinned(-5, "invalid negative"),
            PinnedTopicRecord {
                topic_id: 101,
                title: "  \u{0000}Lindo\t\n主贴\x1b指南  ".to_string(),
                slug: "  lindo\x07-main  ".to_string(),
                category_name: " 开发\n调优 ".to_string(),
                category_color_hex: " 0088CC ".to_string(),
                category_restricted: true,
                tags: vec![
                    " 纯水 ".to_string(),
                    "纯水".to_string(),
                    "人工智能".to_string(),
                    "   ".to_string(),
                ],
                author_username: " trader ".to_string(),
                author_avatar_template: "/user_avatar/linux.do/trader/{size}/1.png".to_string(),
                op_verified: true,
                pinned_at: -10,
            },
            sample_pinned(101, "Duplicate 101 must be ignored"),
            PinnedTopicRecord {
                topic_id: 102,
                title: "   \u{0007}   ".to_string(),
                pinned_at: 500,
                ..Default::default()
            },
        ];
        for id in 200..230 {
            raw.push(sample_pinned(id, &format!("Topic {id}")));
        }

        let normalized = normalize_pinned_topics(raw);
        assert_eq!(normalized.len(), MAX_PINNED_TOPICS);
        assert_eq!(normalized[0].topic_id, 101);
        assert_eq!(normalized[0].title, "Lindo 主贴指南");
        assert_eq!(normalized[0].slug, "lindo-main");
        assert_eq!(normalized[0].category_name, "开发 调优");
        assert_eq!(normalized[0].category_color_hex, "0088CC");
        assert!(normalized[0].category_restricted);
        assert_eq!(normalized[0].tags, vec!["纯水".to_string(), "人工智能".to_string()]);
        assert_eq!(normalized[0].author_username, "trader");
        assert_eq!(
            normalized[0].author_avatar_template,
            "/user_avatar/linux.do/trader/{size}/1.png"
        );
        assert_eq!(normalized[0].pinned_at, 0);
        assert_eq!(normalized[1].topic_id, 102);
        assert_eq!(normalized[1].title, "话题 #102");
        assert_eq!(normalized[2].topic_id, 200);
        assert_eq!(normalized.last().unwrap().topic_id, 217);
    }

    #[test]
    fn pinned_topics_are_isolated_per_account_on_switch_logout_and_disk_roundtrip() {
        let mut st = PersistedState::default();
        st.current_user = Some(sample_user(1, "alice"));
        st.raw_cookies = "_t=tok_alice".to_string();
        st.pinned_topics = vec![
            sample_pinned(3328943, "Lindo 官方主贴"),
            sample_pinned(1001, "Alice 专属资料"),
        ];
        st.saved_accounts.push(SavedAccountEntry {
            profile: sample_user(1, "alice"),
            cookies: "_t=tok_alice".to_string(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        st.saved_accounts.push(SavedAccountEntry {
            profile: sample_user(2, "bob"),
            cookies: "_t=tok_bob".to_string(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: vec![sample_pinned(2002, "Bob 固定话题")],
        });

        // Switch Alice -> Bob: Alice's pinned topics snapshotted, Bob's restored
        assert!(apply_switch_saved_account_state(&mut st, "bob").is_some());
        assert_eq!(st.pinned_topics.len(), 1);
        assert_eq!(st.pinned_topics[0].topic_id, 2002);

        // Bob pins another topic, then logs out keeping saved account
        st.pinned_topics.push(sample_pinned(2003, "Bob 第二条"));
        apply_logout_state(&mut st, false);
        assert!(st.pinned_topics.is_empty());

        // Switch back to Alice: Alice's exact 2 pinned topics restored with zero Bob leakage
        assert!(apply_switch_saved_account_state(&mut st, "alice").is_some());
        assert_eq!(st.pinned_topics.len(), 2);
        assert_eq!(st.pinned_topics[0].topic_id, 3328943);
        assert_eq!(st.pinned_topics[1].topic_id, 1001);

        // Disk round-trip preserves camelCase `pinnedTopics`
        let dir = std::env::temp_dir().join(format!(
            "lindo_pinned_topics_test_{}",
            uuid::Uuid::new_v4().simple()
        ));
        let path = dir.join("tauri_state.json");
        save_state_to_path(&st, &path);
        let raw = fs::read_to_string(&path).unwrap();
        assert!(raw.contains("\"pinnedTopics\""));
        let reloaded: PersistedState = serde_json::from_str(&raw).unwrap();
        assert_eq!(reloaded.pinned_topics.len(), 2);
        assert_eq!(reloaded.pinned_topics[0].topic_id, 3328943);

        // Switch to Bob from reloaded state: both Bob pins preserved
        let mut reloaded_mut = reloaded;
        assert!(apply_switch_saved_account_state(&mut reloaded_mut, "bob").is_some());
        assert_eq!(reloaded_mut.pinned_topics.len(), 2);
        assert_eq!(reloaded_mut.pinned_topics[1].topic_id, 2003);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn switch_saved_account_isolates_per_account_unread_notifications_and_clears_chat_badge() {
        let mut st = PersistedState::default();
        st.current_user = Some(sample_user(1, "alice"));
        st.raw_cookies = "_t=tok_alice".to_string();
        st.unread_notifications = 7;
        st.chat_badge = Some((1, 4));
        st.saved_accounts.push(SavedAccountEntry {
            profile: sample_user(1, "alice"),
            cookies: "_t=tok_alice".to_string(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });
        st.saved_accounts.push(SavedAccountEntry {
            profile: sample_user(2, "bob"),
            cookies: "_t=tok_bob".to_string(),
            needs_login: false,
            unread_notifications: 0,
            read_floors: HashMap::new(),
            drafts: HashMap::new(),
            pinned_topics: Vec::new(),
        });

        // R2-07: Switching Alice (unread=7) -> Bob must NOT leak Alice's unread=7 to Bob when offline
        assert!(apply_switch_saved_account_state(&mut st, "bob").is_some());
        assert_eq!(st.current_user.as_ref().unwrap().username, "bob");
        assert_eq!(st.unread_notifications, 0);
        assert_eq!(st.chat_badge, None);

        // Switching back to Alice restores Alice's snapshotted unread=7
        assert!(apply_switch_saved_account_state(&mut st, "alice").is_some());
        assert_eq!(st.current_user.as_ref().unwrap().username, "alice");
        assert_eq!(st.unread_notifications, 7);
    }

    #[test]
    fn try_save_state_to_path_reports_tmp_write_and_atomic_rename_failures() {
        let dir = std::env::temp_dir().join(format!(
            "lindo_save_state_fault_{}",
            uuid::Uuid::new_v4().simple()
        ));
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("tauri_state.json");

        let mut st = PersistedState::default();
        st.current_user = Some(sample_user(1, "alice"));
        st.drafts
            .insert("new_topic".to_string(), sample_draft("new_topic", "v1 on disk"));
        try_save_state_to_path(&st, &path).expect("initial write succeeds");

        // Fault 1: `tauri_state.json.tmp` exists as a directory -> tmp write fails, v1 preserved on disk
        let tmp_dir = path.with_extension("json.tmp");
        fs::create_dir_all(&tmp_dir).unwrap();
        st.drafts
            .insert("new_topic".to_string(), sample_draft("new_topic", "v2 blocked"));
        let err_tmp = try_save_state_to_path(&st, &path).unwrap_err();
        assert!(err_tmp.contains("写入临时状态文件"), "unexpected err: {err_tmp}");
        let on_disk: PersistedState =
            serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert_eq!(on_disk.drafts["new_topic"].raw, "v1 on disk");
        fs::remove_dir_all(&tmp_dir).unwrap();

        // Fault 2: target `tauri_state.json` is a non-empty directory -> atomic rename fails and cleans up tmp file
        fs::remove_file(&path).unwrap();
        fs::create_dir_all(path.join("nested")).unwrap();
        let err_rename = try_save_state_to_path(&st, &path).unwrap_err();
        assert!(err_rename.contains("替换本地状态文件"), "unexpected err: {err_rename}");
        assert!(!tmp_dir.exists(), "failed rename must clean up orphaned .json.tmp file");

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn app_icon_defaults_to_emblem_auto_and_normalizes_all_valid_keys_with_v5_migration() {
        let parsed: UserPreferences = serde_json::from_str("{}").unwrap();
        assert_eq!(parsed.app_icon, "emblem_auto");
        for valid in VALID_APP_ICONS {
            assert_eq!(normalize_app_icon(valid), valid);
        }
        assert_eq!(normalize_app_icon(" EMBLEM_AMBER "), "emblem_amber");
        assert_eq!(normalize_app_icon("emblem_ceramic"), "emblem_ceramic");
        assert_eq!(normalize_app_icon(" LIN_AMBER "), "lin_amber");
        assert_eq!(normalize_app_icon("lin_ceramic"), "lin_ceramic");
        assert_eq!(normalize_app_icon(" CODE_BLACK "), "code_black");
        assert_eq!(normalize_app_icon("BOLT_BLUE"), "bolt_blue");
        assert_eq!(normalize_app_icon("chat_green"), "chat_green");
        assert_eq!(normalize_app_icon("invalid_key"), "emblem_auto");
        assert_eq!(normalize_app_icon("../classic_amber"), "emblem_auto");

        // One-time full reset moves ALL pre-reset users (`classic_amber`, `lin_auto`, custom icons,
        // and earlier `appIconV5Migrated: true` beta users) onto `emblem_auto` once.
        let mut legacy_default: UserPreferences =
            serde_json::from_str(r#"{"appIcon": "classic_amber"}"#).unwrap();
        assert!(!legacy_default.app_icon_v5_full_reset_migrated);
        assert!(migrate_default_app_icon_v4_preference(&mut legacy_default));
        assert_eq!(legacy_default.app_icon, "emblem_auto");
        assert!(legacy_default.app_icon_v5_migrated);
        assert!(legacy_default.app_icon_v5_full_reset_migrated);

        let mut v4_default: UserPreferences =
            serde_json::from_str(r#"{"appIcon": "lin_auto", "appIconV4Migrated": true}"#).unwrap();
        assert!(!v4_default.app_icon_v5_full_reset_migrated);
        assert!(migrate_default_app_icon_v4_preference(&mut v4_default));
        assert_eq!(v4_default.app_icon, "emblem_auto");
        assert!(v4_default.app_icon_v5_full_reset_migrated);

        let mut legacy_custom: UserPreferences = serde_json::from_str(
            r#"{"appIcon": "lin_ceramic", "appIconV4Migrated": true, "appIconV5Migrated": true}"#,
        )
        .unwrap();
        assert!(!legacy_custom.app_icon_v5_full_reset_migrated);
        assert!(migrate_default_app_icon_v4_preference(&mut legacy_custom));
        assert_eq!(legacy_custom.app_icon, "emblem_auto");
        assert!(legacy_custom.app_icon_v5_full_reset_migrated);

        // Post-reset users can freely choose `lin_auto`, `classic_amber`, or any custom icon without being reset again.
        let mut chosen_lin = v4_default.clone();
        chosen_lin.app_icon = "lin_auto".to_string();
        let serialized_lin = serde_json::to_string(&chosen_lin).unwrap();
        let mut reloaded_lin: UserPreferences = serde_json::from_str(&serialized_lin).unwrap();
        assert!(reloaded_lin.app_icon_v5_full_reset_migrated);
        assert!(!migrate_default_app_icon_v4_preference(&mut reloaded_lin));
        assert_eq!(reloaded_lin.app_icon, "lin_auto");

        let mut prefs = UserPreferences::default();
        prefs.app_icon = "feather_system".to_string();
        let serialized = serde_json::to_value(&prefs).unwrap();
        assert_eq!(serialized["appIcon"], "feather_system");
        assert_eq!(
            serde_json::from_value::<UserPreferences>(serialized).unwrap().app_icon,
            "feather_system"
        );
    }

    #[test]
    fn load_or_migrate_state_from_paths_persists_v5_app_icon_migration_once() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!(
            "lindo_app_icon_v5_mig_{}_{}",
            std::process::id(),
            nanos
        ));
        let icon_cache_dir = dir.join("app-icons");
        fs::create_dir_all(&icon_cache_dir).unwrap();
        let state_path = dir.join("tauri_state.json");
        let legacy_path = dir.join("legacy.json");

        // Seed stale icon cache files (.png / .ico) from an earlier version.
        let stale_png = icon_cache_dir.join("bolt_blue.png");
        let stale_ico = icon_cache_dir.join("bolt_blue.ico");
        fs::write(&stale_png, b"\x89PNG\r\n\x1a\nstale").unwrap();
        fs::write(&stale_ico, b"stale-ico").unwrap();

        // 1. Pre-reset user with a custom icon (`bolt_blue`) and even `appIconV5Migrated: true`
        //    is reset once to `emblem_auto` and stale `app-icons/` cache artifacts are wiped.
        fs::write(
            &state_path,
            r#"{"preferences":{"appIcon":"bolt_blue","appIconV4Migrated":true,"appIconV5Migrated":true,"echRoutingMode":"ech_force_direct","echDefaultDirectV71Migrated":true}}"#,
        )
        .unwrap();
        let migrated = load_or_migrate_state_from_paths(&state_path, &legacy_path);
        assert_eq!(migrated.preferences.app_icon, "emblem_auto");
        assert!(migrated.preferences.app_icon_v5_migrated);
        assert!(migrated.preferences.app_icon_v5_full_reset_migrated);
        assert!(!stale_png.exists(), "one-time full reset must clear stale cached PNGs");
        assert!(!stale_ico.exists(), "one-time full reset must clear stale cached ICOs");

        // Persisted JSON on disk now records `appIconV5FullResetMigrated: true`.
        let persisted: PersistedState =
            serde_json::from_str(&fs::read_to_string(&state_path).unwrap()).unwrap();
        assert_eq!(persisted.preferences.app_icon, "emblem_auto");
        assert!(persisted.preferences.app_icon_v5_full_reset_migrated);

        // 2. Switching back to `lin_auto` or a custom icon after the one-time reset survives
        //    reload and preserves freshly written icon cache files.
        let fresh_png = icon_cache_dir.join("lin_auto.png");
        fs::write(&fresh_png, b"\x89PNG\r\n\x1a\nfresh").unwrap();
        let mut reverted = migrated.clone();
        reverted.preferences.app_icon = "lin_auto".to_string();
        fs::write(&state_path, serde_json::to_string(&reverted).unwrap()).unwrap();
        let reloaded = load_or_migrate_state_from_paths(&state_path, &legacy_path);
        assert_eq!(reloaded.preferences.app_icon, "lin_auto");
        assert!(reloaded.preferences.app_icon_v5_full_reset_migrated);
        assert!(fresh_png.exists(), "subsequent reloads must keep user's new cached icon");

        // 3. Subsequent custom icon (`bolt_blue`) also persists once flag is set.
        fs::write(
            &state_path,
            r#"{"preferences":{"appIcon":"bolt_blue","appIconV4Migrated":true,"appIconV5Migrated":true,"appIconV5FullResetMigrated":true,"echRoutingMode":"ech_force_direct","echDefaultDirectV71Migrated":true}}"#,
        )
        .unwrap();
        let kept_custom = load_or_migrate_state_from_paths(&state_path, &legacy_path);
        assert_eq!(kept_custom.preferences.app_icon, "bolt_blue");
        assert!(kept_custom.preferences.app_icon_v5_full_reset_migrated);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn proxy_first_v126_migration_overrides_all_legacy_modes_once_and_remembers_manual_choice() {
        // 1. Fresh defaults use smart_auto and mark v126 migration complete.
        let fresh_deserialized: UserPreferences = serde_json::from_str("{}").unwrap();
        assert_eq!(fresh_deserialized.ech_routing_mode, "smart_auto");
        let default_state = PersistedState::default();
        assert_eq!(default_state.preferences.ech_routing_mode, "smart_auto");
        assert!(default_state.preferences.ech_default_direct_v71_migrated);
        assert!(default_state.preferences.ech_proxy_first_v126_migrated);

        // 2. Upgrading from persisted ech_force_direct (even with v71 migrated=true!) overrides once to smart_auto.
        let mut legacy_direct: UserPreferences = serde_json::from_str(
            r#"{"echRoutingMode": "ech_force_direct", "echDefaultDirectV71Migrated": true}"#,
        )
        .unwrap();
        assert!(!legacy_direct.ech_proxy_first_v126_migrated);
        assert!(migrate_default_direct_preference(&mut legacy_direct));
        assert_eq!(legacy_direct.ech_routing_mode, "smart_auto");
        assert!(legacy_direct.ech_default_direct_v71_migrated);
        assert!(legacy_direct.ech_proxy_first_v126_migrated);

        // 3. Upgrading from persisted system_default without v126 flag also overrides once to smart_auto.
        let mut legacy_system: UserPreferences = serde_json::from_str(
            r#"{"echRoutingMode": "system_default", "echDefaultDirectV71Migrated": true}"#,
        )
        .unwrap();
        assert!(!legacy_system.ech_proxy_first_v126_migrated);
        assert!(migrate_default_direct_preference(&mut legacy_system));
        assert_eq!(legacy_system.ech_routing_mode, "smart_auto");
        assert!(legacy_system.ech_proxy_first_v126_migrated);

        // 4. Subsequent manual choices after v126 migration persist across reload without being overwritten.
        for manual in ["ech_force_direct", "system_default", "smart_auto"] {
            let mut chosen = legacy_direct.clone();
            chosen.ech_routing_mode = manual.to_string();
            let serialized = serde_json::to_string(&chosen).unwrap();
            let mut reloaded: UserPreferences = serde_json::from_str(&serialized).unwrap();
            assert!(reloaded.ech_proxy_first_v126_migrated);
            assert!(!migrate_default_direct_preference(&mut reloaded));
            assert_eq!(reloaded.ech_routing_mode, manual);
        }
    }

    #[test]
    fn resolve_lindo_home_dir_honors_portable_marker_next_to_exe() {
        let base = std::env::temp_dir().join(format!("lindo_portable_home_{}", uuid::Uuid::new_v4().simple()));
        let portable_dir = base.join("portable_app");
        let regular_dir = base.join("regular_app");
        let fake_home = base.join("fake_home");
        fs::create_dir_all(&portable_dir).unwrap();
        fs::create_dir_all(&regular_dir).unwrap();
        fs::create_dir_all(&fake_home).unwrap();

        let portable_exe = portable_dir.join("lindo-desktop.exe");
        fs::write(&portable_exe, b"").unwrap();
        fs::write(portable_dir.join("portable.txt"), b"portable").unwrap();

        let resolved_portable = resolve_lindo_home_dir_for_exe(Some(&portable_exe), Some(&fake_home));
        assert_eq!(resolved_portable, portable_dir.join("data"));
        assert!(resolved_portable.is_dir());

        let regular_exe = regular_dir.join("lindo-desktop.exe");
        fs::write(&regular_exe, b"").unwrap();
        let resolved_regular = resolve_lindo_home_dir_for_exe(Some(&regular_exe), Some(&fake_home));
        assert_eq!(resolved_regular, fake_home.join(".lindo"));

        let pf_exe = PathBuf::from(r"C:\Program Files\Lindo\lindo-desktop.exe");
        let resolved_pf = resolve_lindo_home_dir_for_exe(Some(&pf_exe), Some(&fake_home));
        assert_eq!(resolved_pf, fake_home.join(".lindo"));

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn local_draft_record_treats_null_sequence_as_zero() {
        let json = r#"[
            {"key":"reply_1","action":"reply","title":"","raw":"hi","sequence":null,"updatedAt":123},
            {"key":"reply_2","action":"reply","title":"","raw":"ok","sequence":7,"updatedAt":456}
        ]"#;
        let records: Vec<LocalDraftRecord> = serde_json::from_str(json).unwrap();
        assert_eq!(records.len(), 2);
        assert_eq!(records[0].sequence, 0);
        assert_eq!(records[1].sequence, 7);
    }

    #[test]
    fn cargo_test_binaries_never_write_to_real_user_lindo_home() {
        let resolved = lindo_home_dir();
        if let Some(real_home) = dirs::home_dir() {
            assert_ne!(
                resolved,
                real_home.join(".lindo"),
                "cargo tests must never touch the developer's real ~/.lindo directory"
            );
        }
        assert!(is_cargo_test_binary(Some(Path::new(
            "/repo/target/debug/deps/lindo_core-0123456789abcdef"
        ))));
        assert!(is_cargo_test_binary(Some(Path::new(
            "/repo/target/aarch64-apple-darwin/release/deps/auth_bdd-fedcba9876543210.exe"
        ))));
        assert!(!is_cargo_test_binary(Some(Path::new(
            "/repo/target/debug/lindo-desktop"
        ))));
        assert!(!is_cargo_test_binary(Some(Path::new(
            "/Applications/Lindo.app/Contents/MacOS/lindo-desktop"
        ))));
    }

    #[test]
    fn user_preferences_persists_and_defaults_hide_avatars_and_focus_scroll_auto_hide() {
        let empty_loaded: UserPreferences = serde_json::from_str("{}").unwrap();
        assert!(!empty_loaded.hide_avatars);
        assert!(!empty_loaded.focus_scroll_auto_hide);

        let mut custom = UserPreferences::default();
        assert!(!custom.hide_avatars);
        assert!(!custom.focus_scroll_auto_hide);
        custom.hide_avatars = true;
        custom.focus_scroll_auto_hide = true;

        let json = serde_json::to_string(&custom).unwrap();
        assert!(json.contains("\"hideAvatars\":true"));
        assert!(json.contains("\"focusScrollAutoHide\":true"));

        let round_trip: UserPreferences = serde_json::from_str(&json).unwrap();
        assert!(round_trip.hide_avatars);
        assert!(round_trip.focus_scroll_auto_hide);
    }
}
