// @contract
// Owned state:    UPDATE_ETAG_CACHE, LAST_CHECKED_UPDATE_CACHE
// Inputs/Events:  semver comparison, release note extraction, Windows install-kind detection, GitHub/static manifest parsing
// Forbidden:      installing binaries or bypassing SHA-256 checksum validation
// Log tag:        [desktop.update_manifest]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

pub(crate) static INSTALL_LOCK: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

pub(crate) const GITHUB_LATEST_RELEASE_API: &str =
    "https://api.github.com/repos/lucaslus/LinDo/releases/latest";
pub(crate) const GITHUB_RELEASES_LIST_API: &str =
    "https://api.github.com/repos/lucaslus/LinDo/releases";
pub(crate) const GITHUB_RELEASES_PAGE: &str = "https://github.com/lucaslus/LinDo/releases";
pub(crate) const PAGES_STATIC_UPDATE_MANIFEST_URL: &str =
    "https://lucaslus.github.io/LinDo/update-manifest.json";
pub(crate) const RELEASE_ASSET_STATIC_UPDATE_MANIFEST_URL: &str =
    "https://github.com/lucaslus/LinDo/releases/latest/download/update-manifest.json";
pub(crate) const GITHUB_LATEST_RELEASE_REDIRECT_URL: &str =
    "https://github.com/lucaslus/LinDo/releases/latest";

pub(crate) static UPDATE_ETAG_CACHE: std::sync::OnceLock<std::sync::Mutex<HashMap<String, (String, String)>>> =
    std::sync::OnceLock::new();
pub(crate) static LAST_CHECKED_UPDATE_CACHE: std::sync::OnceLock<
    std::sync::Mutex<(Option<(std::time::Instant, DesktopUpdateInfo)>, Option<(std::time::Instant, DesktopUpdateInfo)>)>,
> = std::sync::OnceLock::new();

pub(crate) fn update_etag_cache() -> &'static std::sync::Mutex<HashMap<String, (String, String)>> {
    UPDATE_ETAG_CACHE.get_or_init(|| std::sync::Mutex::new(HashMap::new()))
}

pub(crate) fn last_checked_update_cache() -> &'static std::sync::Mutex<(
    Option<(std::time::Instant, DesktopUpdateInfo)>,
    Option<(std::time::Instant, DesktopUpdateInfo)>,
)> {
    LAST_CHECKED_UPDATE_CACHE.get_or_init(|| std::sync::Mutex::new((None, None)))
}

pub(crate) fn remember_checked_update(channel: UpdateChannel, info: &DesktopUpdateInfo) {
    if let Ok(mut guard) = last_checked_update_cache().lock() {
        let entry = Some((std::time::Instant::now(), info.clone()));
        match channel {
            UpdateChannel::Stable => guard.0 = entry,
            UpdateChannel::Beta => guard.1 = entry,
        }
    }
}

pub(crate) fn take_recent_checked_update(channel: UpdateChannel, expected_version: &str) -> Option<DesktopUpdateInfo> {
    let guard = last_checked_update_cache().lock().ok()?;
    let slot = match channel {
        UpdateChannel::Stable => &guard.0,
        UpdateChannel::Beta => &guard.1,
    };
    let (at, info) = slot.as_ref()?;
    if at.elapsed() > std::time::Duration::from_secs(900) {
        return None;
    }
    if info.latest_version.trim() == expected_version.trim() && valid_sha256(info.sha256.trim()) {
        Some(info.clone())
    } else {
        None
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum UpdateChannel {
    Stable,
    Beta,
}

impl UpdateChannel {
    pub(crate) fn from_opt(raw: Option<&str>) -> Result<Self, String> {
        match raw.map(|s| s.trim().to_ascii_lowercase()).as_deref() {
            None | Some("") | Some("stable") => Ok(Self::Stable),
            Some("beta") => Ok(Self::Beta),
            Some(other) => Err(format!("不支持的更新通道: {other}")),
        }
    }
}

#[derive(Serialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct DesktopUpdateInfo {
    pub current_version: String,
    pub latest_version: String,
    pub has_update: bool,
    pub arch: String,
    pub zip_url: String,
    pub dmg_url: String,
    pub sha256: String,
    pub updated_at: String,
    pub notes: Vec<String>,
}

#[derive(Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub(crate) struct UpdateProgressEvent {
    pub(crate) stage: String,
    pub(crate) downloaded_bytes: u64,
    pub(crate) total_bytes: u64,
    pub(crate) percent: u8,
    pub(crate) message: String,
}

/// Parses and compares two SemVer 2.0.0 version strings (ignoring leading `v`/`V` and `+build` metadata).
/// Per SemVer 2.0.0 §11, a normal release has higher precedence than any pre-release with the same
/// `(major, minor, patch)` (e.g., `1.1.58 > 1.1.58-beta.1`), and dot-separated pre-release identifiers
/// compare numeric segments as integers (`1.1.58-beta.10 > 1.1.58-beta.2`, `1.1.58-rc.1 > 1.1.58-beta.9`).
pub(crate) fn compare_semver(a: &str, b: &str) -> std::cmp::Ordering {
    fn parse_parts(v: &str) -> ((u32, u32, u32), Option<Vec<&str>>) {
        let trimmed = v.trim().trim_start_matches(['v', 'V']);
        let without_build = trimmed.split('+').next().unwrap_or(trimmed);
        let (core, pre) = match without_build.split_once('-') {
            Some((c, p)) if !p.is_empty() => (c, Some(p.split('.').collect::<Vec<_>>())),
            Some((c, _)) => (c, None),
            None => (without_build, None),
        };
        let mut nums = core.split('.').map(|s| {
            s.chars()
                .take_while(|c| c.is_ascii_digit())
                .collect::<String>()
                .parse::<u32>()
                .unwrap_or(0)
        });
        let tuple = (
            nums.next().unwrap_or(0),
            nums.next().unwrap_or(0),
            nums.next().unwrap_or(0),
        );
        (tuple, pre)
    }

    let (core_a, pre_a) = parse_parts(a);
    let (core_b, pre_b) = parse_parts(b);
    match core_a.cmp(&core_b) {
        std::cmp::Ordering::Equal => {}
        ord => return ord,
    }
    match (pre_a, pre_b) {
        (None, None) => std::cmp::Ordering::Equal,
        (None, Some(_)) => std::cmp::Ordering::Greater,
        (Some(_), None) => std::cmp::Ordering::Less,
        (Some(ids_a), Some(ids_b)) => {
            for (ia, ib) in ids_a.iter().zip(ids_b.iter()) {
                let na = ia.parse::<u64>().ok();
                let nb = ib.parse::<u64>().ok();
                let ord = match (na, nb) {
                    (Some(x), Some(y)) => x.cmp(&y),
                    (Some(_), None) => std::cmp::Ordering::Less,
                    (None, Some(_)) => std::cmp::Ordering::Greater,
                    (None, None) => ia.cmp(ib),
                };
                if ord != std::cmp::Ordering::Equal {
                    return ord;
                }
            }
            ids_a.len().cmp(&ids_b.len())
        }
    }
}

pub(crate) fn strip_markdown_links_and_urls(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let chars: Vec<char> = input.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '[' {
            if let Some(close_bracket) = chars[i + 1..].iter().position(|&c| c == ']') {
                let cb = i + 1 + close_bracket;
                if cb + 1 < chars.len() && chars[cb + 1] == '(' {
                    if let Some(close_paren) = chars[cb + 2..].iter().position(|&c| c == ')') {
                        let cp = cb + 2 + close_paren;
                        let url_part: String = chars[cb + 2..cp].iter().collect();
                        if url_part.starts_with("http://") || url_part.starts_with("https://") {
                            for &ch in &chars[i + 1..cb] {
                                out.push(ch);
                            }
                            i = cp + 1;
                            continue;
                        }
                    }
                }
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out.split_whitespace()
        .filter(|tok| !tok.starts_with("http://") && !tok.starts_with("https://"))
        .collect::<Vec<_>>()
        .join(" ")
}

pub(crate) fn extract_release_notes_from_markdown(body: &str) -> Vec<String> {
    let mut notes: Vec<String> = Vec::new();
    for raw_line in body.lines() {
        let trimmed = raw_line.trim();
        let lower = trimmed.to_ascii_lowercase();
        if lower.contains("download based on your os") || trimmed.contains("按系统选择下载") {
            break;
        }
        if trimmed.is_empty()
            || trimmed.starts_with('#')
            || trimmed.starts_with('|')
            || trimmed.starts_with('<')
            || trimmed.starts_with("![")
            || trimmed.starts_with("[![")
            || trimmed.starts_with("```")
            || trimmed.starts_with("---")
            || trimmed.starts_with("***")
            || lower.contains("full changelog")
            || trimmed.contains("完整变更记录")
            || lower.contains("what's changed")
            || lower.contains("new contributors")
            || lower.contains("made their first contribution")
        {
            continue;
        }
        let mut cleaned = trimmed
            .trim_start_matches("- ")
            .trim_start_matches("* ")
            .trim_start_matches("• ")
            .trim()
            .to_string();
        if let Some(dot_idx) = cleaned.find(". ") {
            if cleaned[..dot_idx].chars().all(|c| c.is_ascii_digit()) {
                cleaned = cleaned[dot_idx + 2..].trim().to_string();
            }
        }
        if let Some(by_idx) = cleaned.to_ascii_lowercase().find(" by @") {
            if cleaned[by_idx..].contains("http://") || cleaned[by_idx..].contains("https://") {
                cleaned.truncate(by_idx);
            }
        }
        cleaned = strip_markdown_links_and_urls(&cleaned)
            .replace("**", "")
            .replace("__", "")
            .replace('`', "");
        let final_line = cleaned
            .trim()
            .trim_end_matches([':', '：', '-', '·'])
            .trim()
            .to_string();
        if final_line.is_empty()
            || final_line
                .to_ascii_lowercase()
                .starts_with("chore(release)")
        {
            continue;
        }
        if !notes.contains(&final_line) {
            notes.push(final_line);
            if notes.len() >= 6 {
                break;
            }
        }
    }
    notes
}

pub(crate) fn extract_sha256_from_sums(sums_raw: &str, asset_url_or_name: &str) -> Option<String> {
    let target_raw = asset_url_or_name
        .trim()
        .split('?')
        .next()
        .unwrap_or("")
        .rsplit('/')
        .next()
        .unwrap_or("")
        .trim();
    if target_raw.is_empty() {
        return None;
    }
    for raw_line in sums_raw.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let Some(ws_idx) = line.find(char::is_whitespace) else {
            continue;
        };
        if ws_idx != 64 {
            continue;
        }
        let hash = &line[..64];
        if !hash.chars().all(|c| c.is_ascii_hexdigit()) {
            continue;
        }
        let file_token = line[ws_idx..]
            .trim()
            .trim_start_matches('*')
            .trim_start_matches("./")
            .rsplit('/')
            .next()
            .unwrap_or("");
        if file_token.eq_ignore_ascii_case(target_raw) {
            return Some(hash.to_ascii_lowercase());
        }
    }
    None
}

pub(crate) fn official_asset_url(tag: &str, name: &str, url: &str) -> bool {
    let safe_segment = |s: &str| !s.is_empty() && s != "." && s != ".." &&
        s.bytes().all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b));
    safe_segment(tag) && safe_segment(name) &&
        url == format!("{GITHUB_RELEASES_PAGE}/download/{tag}/{name}")
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum WindowsInstallKind {
    NsisExe,
    Msi,
    PortableZip,
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) const WIX_UPGRADE_CODE: &str = "9a4e7c31-62b8-4d95-b7f2-8c1e3409a520";

/// Compresses a standard GUID (`xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`) into the 32-hex
/// Windows Installer packed GUID format used under `Installer\UpgradeCodes`.
#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn compress_msi_guid(guid: &str) -> Option<String> {
    let clean = guid.trim().trim_start_matches('{').trim_end_matches('}');
    let parts: Vec<&str> = clean.split('-').collect();
    if parts.len() != 5
        || parts[0].len() != 8
        || parts[1].len() != 4
        || parts[2].len() != 4
        || parts[3].len() != 4
        || parts[4].len() != 12
        || !parts
            .iter()
            .all(|p| p.bytes().all(|b| b.is_ascii_hexdigit()))
    {
        return None;
    }
    let mut out = String::with_capacity(32);
    for group in &parts[..3] {
        for ch in group.chars().rev() {
            out.push(ch.to_ascii_uppercase());
        }
    }
    for group in &parts[3..] {
        let bytes = group.as_bytes();
        for pair in bytes.chunks_exact(2) {
            out.push((pair[1] as char).to_ascii_uppercase());
            out.push((pair[0] as char).to_ascii_uppercase());
        }
    }
    Some(out)
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn is_program_files_path(path: &Path) -> bool {
    path.to_string_lossy().split(['\\', '/']).any(|seg| {
        seg.eq_ignore_ascii_case("Program Files")
            || seg.eq_ignore_ascii_case("Program Files (x86)")
    })
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn classify_windows_install_kind_with_portable(
    exe_path: Option<&Path>,
    has_portable_marker: bool,
    has_nsis_uninstaller: bool,
    has_msi_registry_match: bool,
) -> WindowsInstallKind {
    if has_portable_marker {
        return WindowsInstallKind::PortableZip;
    }
    // An NSIS installation always places `uninstall.exe` next to the binary; honor that first
    // so an NSIS install running alongside a stale HKLM MSI record still updates via NSIS.
    if has_nsis_uninstaller {
        return WindowsInstallKind::NsisExe;
    }
    if has_msi_registry_match {
        return WindowsInstallKind::Msi;
    }
    if exe_path.is_some_and(is_program_files_path) {
        return WindowsInstallKind::Msi;
    }
    WindowsInstallKind::NsisExe
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn classify_windows_install_kind(
    exe_path: Option<&Path>,
    has_nsis_uninstaller: bool,
    has_msi_registry_match: bool,
) -> WindowsInstallKind {
    classify_windows_install_kind_with_portable(
        exe_path,
        false,
        has_nsis_uninstaller,
        has_msi_registry_match,
    )
}

#[cfg(target_os = "windows")]
pub(crate) fn check_windows_msi_registry(exe_path: Option<&Path>) -> bool {
    use winreg::enums::{HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE};
    use winreg::RegKey;

    let exe_dir_norm = exe_path
        .and_then(|p| p.parent())
        .map(|d| {
            d.to_string_lossy()
                .trim_end_matches(['\\', '/'])
                .to_ascii_lowercase()
        });

    for root_hkey in [HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER] {
        let root = RegKey::predef(root_hkey);
        for sub in [
            r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
            r"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall",
        ] {
            if let Ok(uninstall_key) = root.open_subkey(sub) {
                for name in uninstall_key.enum_keys().flatten() {
                    if let Ok(entry) = uninstall_key.open_subkey(&name) {
                        let win_installer: u32 = entry.get_value("WindowsInstaller").unwrap_or(0);
                        if win_installer != 1 {
                            continue;
                        }
                        let display_name: String = entry.get_value("DisplayName").unwrap_or_default();
                        if !display_name.trim().eq_ignore_ascii_case("Lindo") {
                            continue;
                        }
                        let install_loc: String =
                            entry.get_value("InstallLocation").unwrap_or_default();
                        let clean_loc = install_loc
                            .trim()
                            .trim_end_matches(['\\', '/'])
                            .to_ascii_lowercase();
                        if clean_loc.is_empty()
                            || exe_dir_norm.as_deref() == Some(clean_loc.as_str())
                        {
                            return true;
                        }
                    }
                }
            }
        }
    }

    if let Some(packed) = compress_msi_guid(WIX_UPGRADE_CODE) {
        for hklm_path in [
            format!(r"SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UpgradeCodes\{packed}"),
            format!(r"SOFTWARE\Classes\Installer\UpgradeCodes\{packed}"),
        ] {
            if RegKey::predef(HKEY_LOCAL_MACHINE)
                .open_subkey(&hklm_path)
                .is_ok()
            {
                return true;
            }
        }
        let hkcu_path = format!(r"Software\Microsoft\Installer\UpgradeCodes\{packed}");
        if RegKey::predef(HKEY_CURRENT_USER)
            .open_subkey(&hkcu_path)
            .is_ok()
        {
            return true;
        }
    }
    false
}

pub(crate) fn detect_windows_install_kind() -> WindowsInstallKind {
    #[cfg(target_os = "windows")]
    {
        let exe_path = std::env::current_exe().ok();
        let has_portable_marker = legacy::has_portable_mode_marker(exe_path.as_deref());
        let has_nsis_uninstaller = exe_path
            .as_ref()
            .and_then(|p| p.parent())
            .is_some_and(|dir| dir.join("uninstall.exe").is_file());
        let has_msi_registry_match = check_windows_msi_registry(exe_path.as_deref());
        classify_windows_install_kind_with_portable(
            exe_path.as_deref(),
            has_portable_marker,
            has_nsis_uninstaller,
            has_msi_registry_match,
        )
    }
    #[cfg(not(target_os = "windows"))]
    {
        WindowsInstallKind::NsisExe
    }
}

#[cfg(test)]
pub(crate) fn parse_github_release_for_desktop(
    release: &serde_json::Value,
    manifest_override: Option<&serde_json::Value>,
    current_version: &str,
    target_os: &str,
    arch: &str,
) -> DesktopUpdateInfo {
    parse_github_release_for_desktop_with_sums_and_kind(
        release,
        manifest_override,
        None,
        current_version,
        target_os,
        arch,
        WindowsInstallKind::NsisExe,
    )
}

#[cfg(test)]
pub(crate) fn parse_github_release_for_desktop_with_sums(
    release: &serde_json::Value,
    manifest_override: Option<&serde_json::Value>,
    sha256_sums_raw: Option<&str>,
    current_version: &str,
    target_os: &str,
    arch: &str,
) -> DesktopUpdateInfo {
    parse_github_release_for_desktop_with_sums_and_kind(
        release,
        manifest_override,
        sha256_sums_raw,
        current_version,
        target_os,
        arch,
        WindowsInstallKind::NsisExe,
    )
}

#[cfg_attr(not(any(target_os = "windows", test)), allow(dead_code))]
pub(crate) fn parse_github_release_for_desktop_with_sums_and_kind(
    release: &serde_json::Value,
    manifest_override: Option<&serde_json::Value>,
    sha256_sums_raw: Option<&str>,
    current_version: &str,
    target_os: &str,
    arch: &str,
    windows_install_kind: WindowsInstallKind,
) -> DesktopUpdateInfo {
    parse_github_release_for_desktop_channel(
        release,
        manifest_override,
        sha256_sums_raw,
        current_version,
        target_os,
        arch,
        windows_install_kind,
        false,
    )
}

pub(crate) fn select_latest_beta_release<'a>(releases: &'a [serde_json::Value]) -> Option<&'a serde_json::Value> {
    let mut best: Option<(&'a serde_json::Value, &str, &str)> = None;
    for rel in releases {
        let is_draft = rel.get("draft").and_then(|v| v.as_bool()).unwrap_or(false);
        let is_prerelease = rel.get("prerelease").and_then(|v| v.as_bool()).unwrap_or(false);
        if is_draft || !is_prerelease {
            continue;
        }
        let tag = rel
            .get("tag_name")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .unwrap_or("");
        if tag.is_empty() {
            continue;
        }
        let published = rel
            .get("published_at")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        let is_better = match best {
            None => true,
            Some((_, best_tag, best_pub)) => match compare_semver(tag, best_tag) {
                std::cmp::Ordering::Greater => true,
                std::cmp::Ordering::Equal => published > best_pub,
                std::cmp::Ordering::Less => false,
            },
        };
        if is_better {
            best = Some((rel, tag, published));
        }
    }
    best.map(|(rel, _, _)| rel)
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn parse_github_release_for_desktop_channel(
    release: &serde_json::Value,
    manifest_override: Option<&serde_json::Value>,
    sha256_sums_raw: Option<&str>,
    current_version: &str,
    target_os: &str,
    arch: &str,
    windows_install_kind: WindowsInstallKind,
    allow_prerelease: bool,
) -> DesktopUpdateInfo {
    let tag_name = release
        .get("tag_name")
        .and_then(|v| v.as_str())
        .unwrap_or(current_version)
        .trim();
    let published_at = release
        .get("published_at")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let default_date = published_at.get(0..10).unwrap_or(published_at).to_string();
    let body_md = release.get("body").and_then(|v| v.as_str()).unwrap_or("");

    let latest_version = tag_name.trim_start_matches(['v', 'V']).to_string();
    let mut zip_url = String::new();
    let mut dmg_url = String::new();
    let mut sha256 = String::new();
    let mut fallback_sha256 = String::new();
    let mut updated_at = default_date;
    let mut notes = extract_release_notes_from_markdown(body_md);

    let is_windows = target_os.eq_ignore_ascii_case("windows");
    let is_linux = target_os.eq_ignore_ascii_case("linux");

    if let Some(assets) = release.get("assets").and_then(|v| v.as_array()) {
        for asset in assets {
            let name = asset
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            let dl_url = asset
                .get("browser_download_url")
                .and_then(|v| v.as_str())
                .unwrap_or("");
            let original_name = asset["name"].as_str().unwrap_or("");
            if !official_asset_url(tag_name, original_name, dl_url) {
                continue;
            }
            let digest = asset
                .get("digest")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .strip_prefix("sha256:")
                .filter(|s| valid_sha256(s))
                .unwrap_or("")
                .to_string();

            if is_windows {
                let matches_win_arch = if arch == "arm64" {
                    name.contains("arm64") || name.contains("aarch64")
                } else {
                    !name.contains("arm64") && !name.contains("aarch64")
                };
                if !matches_win_arch {
                    continue;
                }
                match windows_install_kind {
                    WindowsInstallKind::Msi => {
                        // MSI installations MUST upgrade via `.msi` (matching WiX UpgradeCode)
                        // and never auto-install NSIS `.exe` side-by-side.
                        if name.ends_with(".msi") && zip_url.is_empty() {
                            zip_url = dl_url.to_string();
                            dmg_url = dl_url.to_string();
                            if !digest.is_empty() {
                                sha256 = digest;
                            }
                        }
                    }
                    WindowsInstallKind::NsisExe => {
                        // NSIS installations MUST upgrade via `.exe` and never hand users
                        // an `.msi` installer (even in the manual-download fallback).
                        if name.ends_with(".exe") && zip_url.is_empty() {
                            zip_url = dl_url.to_string();
                            dmg_url = dl_url.to_string();
                            if !digest.is_empty() {
                                sha256 = digest;
                            }
                        }
                    }
                    WindowsInstallKind::PortableZip => {
                        if name.contains("windows") && name.ends_with("-portable.zip") && zip_url.is_empty() {
                            zip_url = dl_url.to_string();
                            dmg_url = dl_url.to_string();
                            if !digest.is_empty() {
                                sha256 = digest;
                            }
                        }
                    }
                }
                continue;
            }

            if is_linux {
                let matches_linux_arch = if arch == "arm64" {
                    name.contains("arm64") || name.contains("aarch64")
                } else {
                    name.contains("x86_64") || name.contains("x64") || name.contains("amd64")
                };
                if !matches_linux_arch {
                    continue;
                }
                if (name.ends_with(".pkg.tar.zst") || name.ends_with(".appimage"))
                    && zip_url.is_empty()
                {
                    zip_url = dl_url.to_string();
                    if !digest.is_empty() {
                        sha256 = digest;
                    }
                } else if (name.ends_with(".deb")
                    || name.ends_with(".rpm")
                    || (name.contains("linux") && name.ends_with(".tar.gz")))
                    && dmg_url.is_empty()
                {
                    dmg_url = dl_url.to_string();
                    if !digest.is_empty() {
                        fallback_sha256 = digest;
                    }
                }
                continue;
            }

            // macOS asset matching (exclude Windows/Linux/Android assets)
            if name.contains("windows")
                || name.contains("win-")
                || name.contains("linux")
                || name.ends_with(".exe")
                || name.ends_with(".msi")
                || name.ends_with(".apk")
                || name.ends_with(".deb")
                || name.ends_with(".rpm")
                || name.ends_with(".appimage")
                || name.ends_with(".pkg.tar.zst")
            {
                continue;
            }
            let matches_arch = if arch == "x64" {
                name.contains("x64") || name.contains("x86_64") || name.contains("intel")
            } else {
                name.contains("arm64") || name.contains("aarch64")
            };
            if !matches_arch {
                continue;
            }
            if name.ends_with(".zip") && zip_url.is_empty() {
                zip_url = dl_url.to_string();
                if !digest.is_empty() {
                    sha256 = digest;
                }
            } else if name.ends_with(".dmg") && dmg_url.is_empty() {
                dmg_url = dl_url.to_string();
                if fallback_sha256.is_empty() && !digest.is_empty() {
                    fallback_sha256 = digest;
                }
            }
        }
    }

    if (is_windows || is_linux) && zip_url.is_empty() && !dmg_url.is_empty() {
        // Never cross-promote Windows package formats (`Msi` vs `NsisExe`), because
        // installing `.exe` on top of an `.msi` install (or vice versa) creates two
        // side-by-side Lindo installations. Clear mismatched `dmg_url` so manual link
        // cleanly opens the GitHub Releases page instead.
        if is_windows {
            dmg_url.clear();
            sha256.clear();
        } else {
            zip_url = dmg_url.clone();
            if sha256.is_empty() && !fallback_sha256.is_empty() {
                sha256 = fallback_sha256;
            }
        }
    } else if !(is_windows || is_linux) && zip_url.is_empty() && !fallback_sha256.is_empty() {
        sha256 = fallback_sha256;
    }

    // The optional manifest supplies display metadata only. Install inputs come from release assets.
    if let Some(desk) = manifest_override.and_then(|m| m.get("desktop")) {
        if let Some(arr) = desk.get("notes").and_then(|x| x.as_array()) {
            let parsed: Vec<String> = arr
                .iter()
                .filter_map(|x| x.as_str().map(|s| s.trim().to_string()))
                .filter(|s| !s.is_empty())
                .collect();
            if !parsed.is_empty() {
                notes = parsed;
            }
        }
        if let Some(d) = manifest_override
            .and_then(|m| m.get("updatedAt"))
            .and_then(|x| x.as_str())
        {
            if !d.trim().is_empty() {
                updated_at = d.trim().to_string();
            }
        }
    }

    if sha256.is_empty() {
        if let Some(sums) = sha256_sums_raw {
            let primary_target = if !zip_url.is_empty() {
                zip_url.as_str()
            } else {
                dmg_url.as_str()
            };
            if let Some(found_sha) = extract_sha256_from_sums(sums, primary_target) {
                sha256 = found_sha;
            }
        }
    }

    let is_draft = release
        .get("draft")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let is_prerelease = release
        .get("prerelease")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let channel_ok = if allow_prerelease {
        !is_draft && is_prerelease
    } else {
        !is_draft && !is_prerelease
    };
    let has_pkg = if is_windows {
        !zip_url.is_empty()
    } else {
        !zip_url.is_empty() || !dmg_url.is_empty()
    };
    let has_update = channel_ok
        && has_pkg
        && compare_semver(&latest_version, current_version) == std::cmp::Ordering::Greater;

    if dmg_url.is_empty() {
        dmg_url = if !zip_url.is_empty() {
            zip_url.clone()
        } else {
            GITHUB_RELEASES_PAGE.to_string()
        };
    }

    let arch_tag = if is_windows {
        format!("windows-{arch}")
    } else if is_linux {
        format!("linux-{arch}")
    } else {
        arch.to_string()
    };

    DesktopUpdateInfo {
        current_version: current_version.to_string(),
        latest_version,
        has_update,
        arch: arch_tag,
        zip_url,
        dmg_url,
        sha256,
        updated_at,
        notes,
    }
}

