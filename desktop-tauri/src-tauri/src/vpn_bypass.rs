use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

const MANAGED_YAML_TAG: &str = "# [Lindo-Bypass-Managed]";
const MANAGED_CONF_TAG: &str = "// [Lindo-Bypass-Managed]";
const FLCLASH_ORDER_PREFIX: &str = "!lindo_";

const GENERIC_CLASH_SNIPPET: &str = "\
prepend-rules:
  - PROCESS-NAME,lindo-desktop.exe,DIRECT
  - PROCESS-NAME,lindo-desktop,DIRECT
  - PROCESS-NAME,do.linux.lindo,DIRECT";

const GENERIC_SINGBOX_SNIPPET: &str = "\
{
  \"process_name\": [\"lindo-desktop.exe\", \"lindo-desktop\"],
  \"outbound\": \"direct\"
}";

const GENERIC_V2RAYN_SNIPPET: &str = "\
[
  {
    \"port\": \"\",
    \"outboundTag\": \"direct\",
    \"process\": [\"lindo-desktop.exe\", \"lindo-desktop\"],
    \"enabled\": true,
    \"remarks\": \"Lindo-Direct-Bypass\"
  }
]";

const MIHOMO_PARTY_SNIPPET: &str = "\
+rules:
  - PROCESS-NAME,lindo-desktop.exe,DIRECT
  - PROCESS-NAME,lindo-desktop,DIRECT
  - PROCESS-NAME,do.linux.lindo,DIRECT";

const SURGE_SNIPPET: &str = "\
PROCESS-NAME,lindo-desktop,DIRECT
PROCESS-NAME,do.linux.lindo,DIRECT";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct VpnClientEntry {
    pub id: String,
    pub name: String,
    pub detected: bool,
    pub running: bool,
    pub support_mode: String, // "auto_patch" | "clipboard_guide"
    pub bypass_applied: bool,
    pub has_backup: bool,
    pub config_path: String,
    pub restart_required: bool,
    pub rule_format: String,
    pub rule_snippet: String,
    pub guide_steps: Vec<String>,
    pub status_note: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct VpnBypassScanReport {
    pub platform: String,
    pub process_name: String,
    pub bundle_id: String,
    pub tun_active: bool,
    pub sys_proxy_active: bool,
    pub clients: Vec<VpnClientEntry>,
    pub generic_clash_snippet: String,
    pub generic_singbox_snippet: String,
    pub generic_v2rayn_snippet: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct VpnBypassMutationResult {
    pub ok: bool,
    pub client_id: String,
    pub applied: bool,
    pub restarted: bool,
    pub needs_manual_action: bool,
    pub message: String,
    pub report: VpnBypassScanReport,
}

#[derive(Debug, Clone)]
struct RunningProc {
    #[allow(dead_code)]
    pid: u32,
    comm: String,
    args: String,
}

#[derive(Debug, Clone)]
struct DetectedTarget {
    entry: VpnClientEntry,
    primary_files: Vec<PathBuf>,
    config_dir: Option<PathBuf>,
    app_bundle_id: Option<String>,
    exe_names: Vec<String>,
    launch_target: Option<PathBuf>,
}

fn new_cmd(program: &str) -> Command {
    let mut cmd = Command::new(program);
    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    cmd
}

fn new_cmd_path(program: &Path) -> Command {
    let mut cmd = Command::new(program);
    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    cmd
}

fn platform_name() -> &'static str {
    if cfg!(target_os = "macos") {
        "macos"
    } else if cfg!(target_os = "windows") {
        "windows"
    } else {
        "linux"
    }
}

fn lindo_process_name() -> &'static str {
    if cfg!(target_os = "windows") {
        "lindo-desktop.exe"
    } else {
        "lindo-desktop"
    }
}

fn tilde_path(path: &Path) -> String {
    let raw = path.to_string_lossy().to_string();
    if let Some(home) = dirs::home_dir() {
        let h = home.to_string_lossy().to_string();
        if !h.is_empty() && raw.starts_with(&h) {
            return format!("~{}", &raw[h.len()..]);
        }
    }
    raw
}

fn backup_root_for(client_id: &str) -> PathBuf {
    crate::legacy::lindo_home_dir()
        .join("vpn-bypass-backups")
        .join(client_id)
}

fn has_backup_for(client_id: &str) -> bool {
    let root = backup_root_for(client_id);
    root.join("initial").is_dir() || root.join("last").is_dir()
}

fn backup_files_in(client_id: &str, files: &[PathBuf], already_applied: bool) -> Result<(), String> {
    if files.is_empty() {
        return Ok(());
    }
    let root = backup_root_for(client_id);
    if !already_applied {
        let initial = root.join("initial");
        if !initial.exists() {
            copy_files_to_dir(files, &initial)?;
        }
    }
    let last = root.join("last");
    if last.exists() {
        let _ = fs::remove_dir_all(&last);
    }
    copy_files_to_dir(files, &last)?;
    Ok(())
}

fn copy_files_to_dir(files: &[PathBuf], dest_dir: &Path) -> Result<(), String> {
    fs::create_dir_all(dest_dir).map_err(|e| format!("创建备份目录失败：{e}"))?;
    for (idx, file) in files.iter().enumerate() {
        if !file.is_file() {
            continue;
        }
        let name = file
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("config");
        let target = dest_dir.join(format!("{idx:02}_{name}"));
        fs::copy(file, &target).map_err(|e| format!("备份配置文件失败：{e}"))?;
    }
    Ok(())
}

fn write_file_atomic(path: &Path, content: &str) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("创建配置目录失败：{e}"))?;
    }
    let file_name = path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("config");
    let tmp = path.with_file_name(format!(".{file_name}.lindo-tmp"));
    fs::write(&tmp, content.as_bytes()).map_err(|e| format!("写入临时文件失败：{e}"))?;
    if let Err(e) = fs::rename(&tmp, path) {
        let _ = fs::remove_file(&tmp);
        return Err(format!("替换配置文件失败：{e}"));
    }
    Ok(())
}

fn normalize_newlines(raw: &str) -> (String, &'static str) {
    if raw.contains("\r\n") {
        (raw.replace("\r\n", "\n"), "\r\n")
    } else {
        (raw.to_string(), "\n")
    }
}

fn restore_newlines(text: &str, nl: &str) -> String {
    if nl == "\r\n" {
        text.replace('\n', "\r\n")
    } else {
        text.to_string()
    }
}

fn list_running_processes() -> Vec<RunningProc> {
    #[cfg(any(target_os = "macos", target_os = "linux"))]
    {
        let out = match new_cmd("ps").args(["-axo", "pid=,comm=,args="]).output() {
            Ok(o) if o.status.success() => o,
            _ => return Vec::new(),
        };
        let text = String::from_utf8_lossy(&out.stdout);
        text.lines()
            .filter_map(|line| {
                let trimmed = line.trim();
                let mut parts = trimmed.split_whitespace();
                let pid = parts.next()?.parse::<u32>().ok()?;
                let comm = parts.next()?.to_string();
                let args = parts.collect::<Vec<_>>().join(" ");
                Some(RunningProc { pid, comm, args })
            })
            .collect()
    }
    #[cfg(target_os = "windows")]
    {
        let out = match new_cmd("tasklist").args(["/FO", "CSV", "/NH"]).output() {
            Ok(o) if o.status.success() => o,
            _ => return Vec::new(),
        };
        let text = String::from_utf8_lossy(&out.stdout);
        text.lines()
            .filter_map(|line| {
                let cols = parse_csv_row(line.trim());
                let name = cols.first()?.trim().to_string();
                let pid = cols.get(1)?.trim().parse::<u32>().ok()?;
                Some(RunningProc {
                    pid,
                    comm: name.clone(),
                    args: name,
                })
            })
            .collect()
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
    {
        Vec::new()
    }
}

#[cfg(target_os = "windows")]
fn parse_csv_row(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut in_quotes = false;
    let mut chars = line.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '"' => {
                if in_quotes && chars.peek() == Some(&'"') {
                    cur.push('"');
                    let _ = chars.next();
                } else {
                    in_quotes = !in_quotes;
                }
            }
            ',' if !in_quotes => {
                out.push(cur.clone());
                cur.clear();
            }
            _ => cur.push(c),
        }
    }
    out.push(cur);
    out
}

fn find_matching_procs(procs: &[RunningProc], patterns: &[&str]) -> Vec<RunningProc> {
    procs
        .iter()
        .filter(|p| {
            let comm_low = p.comm.to_ascii_lowercase();
            let args_low = p.args.to_ascii_lowercase();
            let base = Path::new(&p.comm)
                .file_name()
                .and_then(|s| s.to_str())
                .unwrap_or(&p.comm)
                .to_ascii_lowercase();
            patterns.iter().any(|pat| {
                let pl = pat.to_ascii_lowercase();
                base == pl || comm_low == pl || args_low.contains(&format!("/{pl}.app/")) || args_low.contains(&format!("\\{pl}"))
            })
        })
        .cloned()
        .collect()
}

fn find_sqlite3_binary() -> Option<PathBuf> {
    let candidates: &[&str] = if cfg!(target_os = "windows") {
        &[]
    } else {
        &[
            "/usr/bin/sqlite3",
            "/opt/homebrew/bin/sqlite3",
            "/usr/local/bin/sqlite3",
        ]
    };
    for c in candidates {
        let p = Path::new(c);
        if p.is_file() {
            return Some(p.to_path_buf());
        }
    }
    let probe = new_cmd(if cfg!(target_os = "windows") {
        "sqlite3.exe"
    } else {
        "sqlite3"
    })
    .arg("--version")
    .stdout(Stdio::null())
    .stderr(Stdio::null())
    .status();
    if probe.map(|s| s.success()).unwrap_or(false) {
        return Some(PathBuf::from(if cfg!(target_os = "windows") {
            "sqlite3.exe"
        } else {
            "sqlite3"
        }));
    }
    None
}

fn run_sqlite3(sqlite3: &Path, db_path: &Path, sql: &str, read_only: bool) -> Result<String, String> {
    let mut cmd = new_cmd_path(sqlite3);
    cmd.arg("-batch").arg("-noheader").arg("-cmd").arg(".timeout 1500");
    if read_only {
        cmd.arg("-readonly");
    }
    cmd.arg(db_path).arg(sql);
    let out = cmd
        .output()
        .map_err(|e| format!("调用 sqlite3 失败：{e}"))?;
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        return Err(if err.is_empty() {
            "sqlite3 执行失败".to_string()
        } else {
            format!("sqlite3 错误：{err}")
        });
    }
    Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
}

fn flclash_has_rules_table(sqlite3: &Path, db_path: &Path) -> bool {
    let sql = "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='rules';";
    run_sqlite3(sqlite3, db_path, sql, true)
        .ok()
        .and_then(|s| s.trim().parse::<u64>().ok())
        .map(|n| n > 0)
        .unwrap_or(false)
}

fn flclash_bypass_applied(sqlite3: &Path, db_path: &Path) -> bool {
    let sql = "SELECT COUNT(*) FROM rules WHERE profile_id IS NULL AND rule_action = 'PROCESS_NAME' AND rule_target = 'DIRECT' AND content IN ('lindo-desktop', 'lindo-desktop.exe');";
    run_sqlite3(sqlite3, db_path, sql, true)
        .ok()
        .and_then(|s| s.trim().parse::<u64>().ok())
        .map(|n| n > 0)
        .unwrap_or(false)
}

fn apply_flclash_sqlite(sqlite3: &Path, db_path: &Path) -> Result<(), String> {
    let sql = format!(
        "BEGIN IMMEDIATE; \
         DELETE FROM disabled_rules WHERE rule_id IN (SELECT id FROM rules WHERE profile_id IS NULL AND (\"order\" LIKE '{FLCLASH_ORDER_PREFIX}%' OR (rule_action = 'PROCESS_NAME' AND rule_target = 'DIRECT' AND content IN ('lindo-desktop', 'lindo-desktop.exe', 'do.linux.lindo')))); \
         DELETE FROM rules WHERE profile_id IS NULL AND (\"order\" LIKE '{FLCLASH_ORDER_PREFIX}%' OR (rule_action = 'PROCESS_NAME' AND rule_target = 'DIRECT' AND content IN ('lindo-desktop', 'lindo-desktop.exe', 'do.linux.lindo'))); \
         INSERT INTO rules (id, profile_id, rule_action, content, rule_target, rule_provider, sub_rule, no_resolve, src, \"order\", custom_exit) \
         VALUES (COALESCE((SELECT MAX(id) FROM rules), 0) + 1, NULL, 'PROCESS_NAME', 'lindo-desktop', 'DIRECT', NULL, NULL, 0, 0, '{FLCLASH_ORDER_PREFIX}01', 0); \
         INSERT INTO rules (id, profile_id, rule_action, content, rule_target, rule_provider, sub_rule, no_resolve, src, \"order\", custom_exit) \
         VALUES (COALESCE((SELECT MAX(id) FROM rules), 0) + 1, NULL, 'PROCESS_NAME', 'lindo-desktop.exe', 'DIRECT', NULL, NULL, 0, 0, '{FLCLASH_ORDER_PREFIX}02', 0); \
         INSERT INTO rules (id, profile_id, rule_action, content, rule_target, rule_provider, sub_rule, no_resolve, src, \"order\", custom_exit) \
         VALUES (COALESCE((SELECT MAX(id) FROM rules), 0) + 1, NULL, 'PROCESS_NAME', 'do.linux.lindo', 'DIRECT', NULL, NULL, 0, 0, '{FLCLASH_ORDER_PREFIX}03', 0); \
         COMMIT;"
    );
    let _ = run_sqlite3(sqlite3, db_path, &sql, false)?;
    Ok(())
}

fn restore_flclash_sqlite(sqlite3: &Path, db_path: &Path) -> Result<(), String> {
    let sql = format!(
        "BEGIN IMMEDIATE; \
         DELETE FROM disabled_rules WHERE rule_id IN (SELECT id FROM rules WHERE profile_id IS NULL AND (\"order\" LIKE '{FLCLASH_ORDER_PREFIX}%' OR (rule_action = 'PROCESS_NAME' AND rule_target = 'DIRECT' AND content IN ('lindo-desktop', 'lindo-desktop.exe', 'do.linux.lindo')))); \
         DELETE FROM rules WHERE profile_id IS NULL AND (\"order\" LIKE '{FLCLASH_ORDER_PREFIX}%' OR (rule_action = 'PROCESS_NAME' AND rule_target = 'DIRECT' AND content IN ('lindo-desktop', 'lindo-desktop.exe', 'do.linux.lindo'))); \
         COMMIT;"
    );
    let _ = run_sqlite3(sqlite3, db_path, &sql, false)?;
    Ok(())
}

/// Find the global Merge profile `(uid, filename)` inside a Clash Verge Rev / Nyanpasu `profiles.yaml`.
fn parse_clash_verge_merge_entry(profiles_yaml: &str) -> (String, String) {
    let (norm, _) = normalize_newlines(profiles_yaml);
    let mut in_items = false;
    let mut cur_uid: Option<String> = None;
    let mut cur_type: Option<String> = None;
    let mut cur_file: Option<String> = None;

    let flush = |uid: &mut Option<String>,
                 typ: &mut Option<String>,
                 file: &mut Option<String>|
     -> Option<(String, String)> {
        let out = if typ.as_deref() == Some("merge") {
            let u = uid.clone().unwrap_or_else(|| "Merge".to_string());
            let f = file.clone().unwrap_or_else(|| format!("{u}.yaml"));
            Some((u, f))
        } else {
            None
        };
        *uid = None;
        *typ = None;
        *file = None;
        out
    };

    for line in norm.lines() {
        let trimmed = line.trim();
        if trimmed == "items:" {
            in_items = true;
            continue;
        }
        if !in_items {
            continue;
        }
        if !line.starts_with(' ') && !line.starts_with('\t') && !trimmed.is_empty() && !trimmed.starts_with('#') {
            if let Some(hit) = flush(&mut cur_uid, &mut cur_type, &mut cur_file) {
                return hit;
            }
            break;
        }
        if trimmed.starts_with("- ") {
            if let Some(hit) = flush(&mut cur_uid, &mut cur_type, &mut cur_file) {
                return hit;
            }
            if let Some(rest) = trimmed.strip_prefix("- uid:") {
                cur_uid = Some(unquote_yaml(rest.trim()));
            } else if let Some(rest) = trimmed.strip_prefix("- type:") {
                cur_type = Some(unquote_yaml(rest.trim()).to_ascii_lowercase());
            } else if let Some(rest) = trimmed.strip_prefix("- file:") {
                cur_file = Some(unquote_yaml(rest.trim()));
            }
            continue;
        }
        if let Some(rest) = trimmed.strip_prefix("uid:") {
            cur_uid = Some(unquote_yaml(rest.trim()));
        } else if let Some(rest) = trimmed.strip_prefix("type:") {
            cur_type = Some(unquote_yaml(rest.trim()).to_ascii_lowercase());
        } else if let Some(rest) = trimmed.strip_prefix("file:") {
            cur_file = Some(unquote_yaml(rest.trim()));
        }
    }
    if let Some(hit) = flush(&mut cur_uid, &mut cur_type, &mut cur_file) {
        return hit;
    }
    ("Merge".to_string(), "Merge.yaml".to_string())
}

fn unquote_yaml(s: &str) -> String {
    let t = s.trim();
    if t.len() >= 2 && ((t.starts_with('"') && t.ends_with('"')) || (t.starts_with('\'') && t.ends_with('\''))) {
        t[1..t.len() - 1].to_string()
    } else {
        t.to_string()
    }
}

fn inject_yaml_list_items(raw: &str, key: &str, entries: &[String]) -> String {
    let (norm, nl) = normalize_newlines(raw);
    let cleaned = remove_managed_yaml_lines(&norm, Some(key));
    let mut lines: Vec<String> = cleaned.lines().map(|s| s.to_string()).collect();

    if let Some(pos) = lines.iter().position(|l| {
        let t = l.trim();
        t == format!("{key}:") || t == format!("{key}: []") || t == format!("{key}:[]")
    }) {
        lines[pos] = format!("{key}:");
        for (i, entry) in entries.iter().enumerate() {
            lines.insert(pos + 1 + i, entry.clone());
        }
    } else {
        let mut head = vec![format!("{key}:")];
        head.extend(entries.iter().cloned());
        if !lines.is_empty() && !lines[0].trim().is_empty() {
            head.push(String::new());
        }
        head.extend(lines);
        lines = head;
    }
    let mut joined = lines.join("\n");
    if !joined.ends_with('\n') {
        joined.push('\n');
    }
    restore_newlines(&joined, nl)
}

fn append_yaml_list_key_if_missing(raw: &str, key: &str, entries: &[String]) -> String {
    let (norm, nl) = normalize_newlines(raw);
    let cleaned = remove_managed_yaml_lines(&norm, Some(key));
    let mut lines: Vec<String> = cleaned.lines().map(|s| s.to_string()).collect();

    if let Some(pos) = lines.iter().position(|l| {
        let t = l.trim();
        t == format!("{key}:") || t == format!("{key}: []") || t == format!("{key}:[]")
    }) {
        lines[pos] = format!("{key}:");
        let already_has_first = entries.first().map(|e| {
            let core = e.split('#').next().unwrap_or("").trim();
            lines[pos + 1..]
                .iter()
                .take_while(|l| l.starts_with(' ') || l.starts_with('\t') || l.trim().is_empty())
                .any(|l| l.trim() == core)
        }).unwrap_or(false);
        if !already_has_first {
            for (i, entry) in entries.iter().enumerate() {
                lines.insert(pos + 1 + i, entry.clone());
            }
        }
    } else {
        if let Some(last) = lines.last() {
            if !last.trim().is_empty() {
                lines.push(String::new());
            }
        }
        lines.push(format!("{key}:"));
        lines.extend(entries.iter().cloned());
    }
    let mut joined = lines.join("\n");
    if !joined.ends_with('\n') {
        joined.push('\n');
    }
    restore_newlines(&joined, nl)
}

fn remove_managed_yaml_lines(raw: &str, normalize_empty_key: Option<&str>) -> String {
    let (norm, nl) = normalize_newlines(raw);
    let filtered: Vec<String> = norm
        .lines()
        .filter(|l| !l.contains(MANAGED_YAML_TAG))
        .map(|s| s.to_string())
        .collect();
    let mut out = filtered;
    if let Some(key) = normalize_empty_key {
        let target = format!("{key}:");
        for i in 0..out.len() {
            if out[i].trim() == target {
                let next_is_item = out[i + 1..]
                    .iter()
                    .find(|l| !l.trim().is_empty())
                    .map(|l| l.trim_start().starts_with('-') && (l.starts_with(' ') || l.starts_with('\t')))
                    .unwrap_or(false);
                if !next_is_item {
                    out[i] = format!("{key}: []");
                }
            }
        }
    }
    let mut joined = out.join("\n");
    if !joined.is_empty() && !joined.ends_with('\n') {
        joined.push('\n');
    }
    restore_newlines(&joined, nl)
}

fn apply_clash_verge_files(profiles_yaml_path: &Path, merge_path: &Path) -> Result<(), String> {
    let profiles_raw = fs::read_to_string(profiles_yaml_path)
        .map_err(|e| format!("读取 profiles.yaml 失败：{e}"))?;
    let (merge_uid, _) = parse_clash_verge_merge_entry(&profiles_raw);
    let merge_raw = fs::read_to_string(merge_path).unwrap_or_default();

    let rule_lines = vec![
        format!("  - PROCESS-NAME,lindo-desktop.exe,DIRECT {MANAGED_YAML_TAG}"),
        format!("  - PROCESS-NAME,lindo-desktop,DIRECT {MANAGED_YAML_TAG}"),
        format!("  - PROCESS-NAME,do.linux.lindo,DIRECT {MANAGED_YAML_TAG}"),
    ];
    let updated_merge = inject_yaml_list_items(&merge_raw, "prepend-rules", &rule_lines);
    write_file_atomic(merge_path, &updated_merge)?;

    let chain_lines = vec![format!("  - {merge_uid} {MANAGED_YAML_TAG}")];
    let updated_profiles = append_yaml_list_key_if_missing(&profiles_raw, "chain", &chain_lines);
    write_file_atomic(profiles_yaml_path, &updated_profiles)?;
    Ok(())
}

fn restore_clash_verge_files(profiles_yaml_path: &Path, merge_path: &Path) -> Result<(), String> {
    if merge_path.is_file() {
        let merge_raw = fs::read_to_string(merge_path)
            .map_err(|e| format!("读取 Merge 文件失败：{e}"))?;
        let cleaned = remove_managed_yaml_lines(&merge_raw, Some("prepend-rules"));
        write_file_atomic(merge_path, &cleaned)?;
    }
    if profiles_yaml_path.is_file() {
        let profiles_raw = fs::read_to_string(profiles_yaml_path)
            .map_err(|e| format!("读取 profiles.yaml 失败：{e}"))?;
        let cleaned = remove_managed_yaml_lines(&profiles_raw, Some("chain"));
        write_file_atomic(profiles_yaml_path, &cleaned)?;
    }
    Ok(())
}

fn apply_clash_party_files(override_yaml_path: &Path, bypass_file_path: &Path) -> Result<(), String> {
    let bypass_content = format!(
        "{MANAGED_YAML_TAG}\n+rules:\n  - PROCESS-NAME,lindo-desktop.exe,DIRECT\n  - PROCESS-NAME,lindo-desktop,DIRECT\n  - PROCESS-NAME,do.linux.lindo,DIRECT\n"
    );
    write_file_atomic(bypass_file_path, &bypass_content)?;

    let raw = if override_yaml_path.is_file() {
        fs::read_to_string(override_yaml_path).unwrap_or_default()
    } else {
        "items: []\n".to_string()
    };
    let item_lines = vec![
        format!("  - id: lindo-bypass {MANAGED_YAML_TAG}"),
        format!("    name: Lindo Direct Bypass {MANAGED_YAML_TAG}"),
        format!("    ext: yaml {MANAGED_YAML_TAG}"),
        format!("    global: true {MANAGED_YAML_TAG}"),
    ];
    let updated = append_yaml_list_key_if_missing(&raw, "items", &item_lines);
    write_file_atomic(override_yaml_path, &updated)?;
    Ok(())
}

fn restore_clash_party_files(override_yaml_path: &Path, bypass_file_path: &Path) -> Result<(), String> {
    if override_yaml_path.is_file() {
        let raw = fs::read_to_string(override_yaml_path)
            .map_err(|e| format!("读取 override.yaml 失败：{e}"))?;
        let cleaned = remove_managed_yaml_lines(&raw, Some("items"));
        write_file_atomic(override_yaml_path, &cleaned)?;
    }
    if bypass_file_path.exists() {
        fs::remove_file(bypass_file_path)
            .map_err(|e| format!("移除覆写文件失败：{e}"))?;
    }
    Ok(())
}

fn apply_cfw_config(config_path: &Path) -> Result<(), String> {
    let raw = fs::read_to_string(config_path).map_err(|e| format!("读取 CFW 配置失败：{e}"))?;
    let (norm, nl) = normalize_newlines(&raw);
    if norm.contains("parsers:") && !norm.contains(MANAGED_YAML_TAG) {
        return Err("检测到自定义 parsers 配置，已切换为复制规则指引以避免覆盖原有规则".to_string());
    }
    let cleaned = remove_managed_yaml_lines(&norm, None);
    let mut out = cleaned.trim_end().to_string();
    if !out.is_empty() {
        out.push_str("\n\n");
    }
    out.push_str(&format!(
        "parsers: {MANAGED_YAML_TAG}\n  - reg: ^.*$ {MANAGED_YAML_TAG}\n    yaml: {MANAGED_YAML_TAG}\n      prepend-rules: {MANAGED_YAML_TAG}\n        - PROCESS-NAME,lindo-desktop.exe,DIRECT {MANAGED_YAML_TAG}\n        - PROCESS-NAME,lindo-desktop,DIRECT {MANAGED_YAML_TAG}\n        - PROCESS-NAME,do.linux.lindo,DIRECT {MANAGED_YAML_TAG}\n"
    ));
    write_file_atomic(config_path, &restore_newlines(&out, nl))
}

fn restore_cfw_config(config_path: &Path) -> Result<(), String> {
    let raw = fs::read_to_string(config_path).map_err(|e| format!("读取 CFW 配置失败：{e}"))?;
    let cleaned = remove_managed_yaml_lines(&raw, None);
    write_file_atomic(config_path, &cleaned)
}

fn apply_surge_conf(conf_path: &Path) -> Result<(), String> {
    let raw = fs::read_to_string(conf_path).map_err(|e| format!("读取 Surge 配置失败：{e}"))?;
    let (norm, nl) = normalize_newlines(&raw);
    let cleaned: Vec<String> = norm
        .lines()
        .filter(|l| !l.contains(MANAGED_CONF_TAG))
        .map(|s| s.to_string())
        .collect();
    let Some(pos) = cleaned.iter().position(|l| l.trim() == "[Rule]") else {
        return Err("Surge 配置文件缺少 [Rule] 段".to_string());
    };
    let mut lines = cleaned;
    lines.insert(
        pos + 1,
        format!("PROCESS-NAME,lindo-desktop,DIRECT {MANAGED_CONF_TAG}"),
    );
    lines.insert(
        pos + 2,
        format!("PROCESS-NAME,do.linux.lindo,DIRECT {MANAGED_CONF_TAG}"),
    );
    let mut joined = lines.join("\n");
    if !joined.ends_with('\n') {
        joined.push('\n');
    }
    write_file_atomic(conf_path, &restore_newlines(&joined, nl))
}

fn restore_surge_conf(conf_path: &Path) -> Result<(), String> {
    let raw = fs::read_to_string(conf_path).map_err(|e| format!("读取 Surge 配置失败：{e}"))?;
    let (norm, nl) = normalize_newlines(&raw);
    let lines: Vec<&str> = norm
        .lines()
        .filter(|l| !l.contains(MANAGED_CONF_TAG))
        .collect();
    let mut joined = lines.join("\n");
    if !joined.is_empty() && !joined.ends_with('\n') {
        joined.push('\n');
    }
    write_file_atomic(conf_path, &restore_newlines(&joined, nl))
}

fn file_contains_tag(path: &Path, tag: &str) -> bool {
    fs::read_to_string(path)
        .map(|s| s.contains(tag))
        .unwrap_or(false)
}

fn existing_dir(candidates: Vec<PathBuf>) -> Option<PathBuf> {
    candidates.into_iter().find(|p| p.is_dir())
}

fn existing_file(candidates: Vec<PathBuf>) -> Option<PathBuf> {
    candidates.into_iter().find(|p| p.is_file())
}

fn detect_targets() -> Vec<DetectedTarget> {
    let procs = list_running_processes();
    let home = dirs::home_dir();
    let app_data = dirs::data_dir(); // macOS: ~/Library/Application Support, Win: %APPDATA%, Linux: ~/.local/share
    let cfg_dir = dirs::config_dir(); // macOS: ~/Library/Application Support, Win: %APPDATA%, Linux: ~/.config

    let mut targets = Vec::new();

    // 1. FlClash
    {
        let mut db_candidates = Vec::new();
        if let Some(d) = &app_data {
            db_candidates.push(d.join("com.follow.clash").join("database.sqlite"));
            db_candidates.push(d.join("com.follow").join("clash").join("database.sqlite"));
            db_candidates.push(d.join("FlClash").join("database.sqlite"));
        }
        let db = existing_file(db_candidates);
        let mac_app = if cfg!(target_os = "macos") && Path::new("/Applications/FlClash.app").is_dir() {
            Some(PathBuf::from("/Applications/FlClash.app"))
        } else {
            None
        };
        let matched = find_matching_procs(&procs, &["FlClash", "FlClash.exe", "flclash"]);
        let running = !matched.is_empty();
        if db.is_some() || mac_app.is_some() || running {
            let sqlite3 = find_sqlite3_binary();
            let auto_ok = match (&db, &sqlite3) {
                (Some(p), Some(s)) => flclash_has_rules_table(s, p),
                _ => false,
            };
            let applied = match (&db, &sqlite3) {
                (Some(p), Some(s)) if auto_ok => flclash_bypass_applied(s, p),
                _ => false,
            };
            let config_path = db.as_ref().map(|p| tilde_path(p)).unwrap_or_default();
            let note = if auto_ok {
                if applied {
                    "已写入 FlClash 全局直连规则（重启 FlClash 生效）".to_string()
                } else {
                    "支持一键自动备份、写入全局直连规则并恢复".to_string()
                }
            } else {
                "当前环境未检测到 sqlite3 或 rules 表，请复制规则手动添加".to_string()
            };
            let primary_files = db.clone().into_iter().collect();
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "flclash".to_string(),
                    name: "FlClash".to_string(),
                    detected: true,
                    running,
                    support_mode: if auto_ok { "auto_patch" } else { "clipboard_guide" }.to_string(),
                    bypass_applied: applied,
                    has_backup: has_backup_for("flclash"),
                    config_path,
                    restart_required: true,
                    rule_format: "clash_yaml".to_string(),
                    rule_snippet: GENERIC_CLASH_SNIPPET.to_string(),
                    guide_steps: vec![
                        "打开 FlClash → 工具 → 覆写/自定义规则（全局规则）".to_string(),
                        "粘贴上方规则并置顶，确认出站目标为 DIRECT".to_string(),
                        "返回主页重连 TUN / 代理即可生效".to_string(),
                    ],
                    status_note: note,
                },
                primary_files,
                config_dir: db.and_then(|p| p.parent().map(|d| d.to_path_buf())),
                app_bundle_id: if cfg!(target_os = "macos") {
                    Some("com.follow.clash".to_string())
                } else {
                    None
                },
                exe_names: vec!["FlClash.exe".to_string(), "FlClash".to_string()],
                launch_target: mac_app.or_else(|| find_exe_path_from_procs(&matched)),
            });
        }
    }

    // 2. Clash Verge Rev
    {
        let mut dirs_cand = Vec::new();
        if let Some(d) = &app_data {
            dirs_cand.push(d.join("io.github.clash-verge-rev.clash-verge-rev"));
            dirs_cand.push(d.join("io.github.clashverge.clash-verge"));
        }
        let dir = existing_dir(dirs_cand);
        let mac_app = if cfg!(target_os = "macos") && Path::new("/Applications/Clash Verge.app").is_dir() {
            Some(PathBuf::from("/Applications/Clash Verge.app"))
        } else {
            None
        };
        let matched = find_matching_procs(&procs, &["clash-verge", "clash-verge.exe", "Clash Verge"]);
        let running = !matched.is_empty();
        if dir.is_some() || mac_app.is_some() || running {
            let profiles_yaml = dir.as_ref().map(|d| d.join("profiles.yaml")).filter(|p| p.is_file());
            let merge_file = profiles_yaml.as_ref().map(|py| {
                let raw = fs::read_to_string(py).unwrap_or_default();
                let (_, fname) = parse_clash_verge_merge_entry(&raw);
                py.parent().unwrap_or(Path::new(".")).join("profiles").join(fname)
            });
            let auto_ok = profiles_yaml.is_some() && merge_file.is_some();
            let applied = merge_file
                .as_ref()
                .map(|m| file_contains_tag(m, MANAGED_YAML_TAG))
                .unwrap_or(false)
                && profiles_yaml
                    .as_ref()
                    .map(|p| file_contains_tag(p, MANAGED_YAML_TAG))
                    .unwrap_or(false);
            let mut primary_files = Vec::new();
            if let Some(p) = &profiles_yaml {
                primary_files.push(p.clone());
            }
            if let Some(m) = &merge_file {
                primary_files.push(m.clone());
            }
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "clash_verge_rev".to_string(),
                    name: "Clash Verge Rev".to_string(),
                    detected: true,
                    running,
                    support_mode: if auto_ok { "auto_patch" } else { "clipboard_guide" }.to_string(),
                    bypass_applied: applied,
                    has_backup: has_backup_for("clash_verge_rev"),
                    config_path: merge_file.as_ref().map(|p| tilde_path(p)).unwrap_or_default(),
                    restart_required: true,
                    rule_format: "clash_yaml".to_string(),
                    rule_snippet: GENERIC_CLASH_SNIPPET.to_string(),
                    guide_steps: vec![
                        "打开 Clash Verge Rev → 订阅 → 编辑全局扩展覆写（Merge）".to_string(),
                        "将上方 prepend-rules 规则粘贴到顶部并保存".to_string(),
                        "确认已开启 TUN 模式与服务模式（Service Mode）".to_string(),
                    ],
                    status_note: if auto_ok {
                        if applied {
                            "已注入全局 Merge prepend-rules".to_string()
                        } else {
                            "支持自动备份并注入全局 Merge（不改动机场订阅）".to_string()
                        }
                    } else {
                        "未定位到 profiles.yaml，请复制规则到 Merge 扩展配置".to_string()
                    },
                },
                primary_files,
                config_dir: dir,
                app_bundle_id: if cfg!(target_os = "macos") {
                    Some("io.github.clash-verge-rev.clash-verge-rev".to_string())
                } else {
                    None
                },
                exe_names: vec!["clash-verge.exe".to_string(), "clash-verge".to_string()],
                launch_target: mac_app.or_else(|| find_exe_path_from_procs(&matched)),
            });
        }
    }

    // 3. Clash Party / Mihomo Party
    {
        let mut dirs_cand = Vec::new();
        if let Some(d) = &cfg_dir {
            dirs_cand.push(d.join("clash-party"));
            dirs_cand.push(d.join("mihomo-party"));
        }
        if let Some(d) = &app_data {
            dirs_cand.push(d.join("clash-party"));
            dirs_cand.push(d.join("mihomo-party"));
        }
        let dir = existing_dir(dirs_cand);
        let mac_app = if cfg!(target_os = "macos") {
            ["/Applications/Clash Party.app", "/Applications/Mihomo Party.app"]
                .into_iter()
                .map(PathBuf::from)
                .find(|p| p.is_dir())
        } else {
            None
        };
        let matched = find_matching_procs(
            &procs,
            &["Clash Party", "Clash Party.exe", "Mihomo Party", "Mihomo Party.exe"],
        );
        let running = !matched.is_empty();
        if dir.is_some() || mac_app.is_some() || running {
            let override_yaml = dir.as_ref().map(|d| d.join("override.yaml"));
            let bypass_yaml = dir.as_ref().map(|d| d.join("override").join("lindo-bypass.yaml"));
            let auto_ok = override_yaml.is_some() && bypass_yaml.is_some();
            let applied = bypass_yaml
                .as_ref()
                .map(|p| file_contains_tag(p, MANAGED_YAML_TAG))
                .unwrap_or(false)
                && override_yaml
                    .as_ref()
                    .map(|p| file_contains_tag(p, MANAGED_YAML_TAG))
                    .unwrap_or(false);
            let mut primary_files = Vec::new();
            if let Some(p) = &override_yaml {
                primary_files.push(p.clone());
            }
            if let Some(p) = &bypass_yaml {
                primary_files.push(p.clone());
            }
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "clash_party".to_string(),
                    name: "Clash Party / Mihomo Party".to_string(),
                    detected: true,
                    running,
                    support_mode: if auto_ok { "auto_patch" } else { "clipboard_guide" }.to_string(),
                    bypass_applied: applied,
                    has_backup: has_backup_for("clash_party"),
                    config_path: bypass_yaml.as_ref().map(|p| tilde_path(p)).unwrap_or_default(),
                    restart_required: true,
                    rule_format: "mihomo_party_yaml".to_string(),
                    rule_snippet: MIHOMO_PARTY_SNIPPET.to_string(),
                    guide_steps: vec![
                        "打开 Clash Party → 覆写 → 新建 YAML 覆写并设为全局启用".to_string(),
                        "粘贴上方 +rules 规则后保存并重启核心".to_string(),
                    ],
                    status_note: if auto_ok {
                        if applied {
                            "已启用全局覆写 override/lindo-bypass.yaml".to_string()
                        } else {
                            "支持一键创建并启用全局 YAML 覆写".to_string()
                        }
                    } else {
                        "未定位到配置目录，请复制上方规则手动添加".to_string()
                    },
                },
                primary_files,
                config_dir: dir,
                app_bundle_id: None,
                exe_names: vec![
                    "Clash Party.exe".to_string(),
                    "Mihomo Party.exe".to_string(),
                    "Clash Party".to_string(),
                    "Mihomo Party".to_string(),
                ],
                launch_target: mac_app.or_else(|| find_exe_path_from_procs(&matched)),
            });
        }
    }

    // 4. Clash Nyanpasu
    {
        let mut dirs_cand = Vec::new();
        if let Some(d) = &app_data {
            dirs_cand.push(d.join("clash-nyanpasu"));
        }
        if let Some(d) = &cfg_dir {
            dirs_cand.push(d.join("clash-nyanpasu"));
        }
        let dir = existing_dir(dirs_cand);
        let mac_app = if cfg!(target_os = "macos") && Path::new("/Applications/Clash Nyanpasu.app").is_dir() {
            Some(PathBuf::from("/Applications/Clash Nyanpasu.app"))
        } else {
            None
        };
        let matched = find_matching_procs(&procs, &["clash-nyanpasu", "clash-nyanpasu.exe", "Clash Nyanpasu"]);
        let running = !matched.is_empty();
        if dir.is_some() || mac_app.is_some() || running {
            let profiles_yaml = dir.as_ref().map(|d| d.join("profiles.yaml")).filter(|p| p.is_file());
            let merge_file = profiles_yaml.as_ref().map(|py| {
                let raw = fs::read_to_string(py).unwrap_or_default();
                let (_, fname) = parse_clash_verge_merge_entry(&raw);
                py.parent().unwrap_or(Path::new(".")).join("profiles").join(fname)
            });
            let auto_ok = profiles_yaml.is_some() && merge_file.is_some();
            let applied = merge_file
                .as_ref()
                .map(|m| file_contains_tag(m, MANAGED_YAML_TAG))
                .unwrap_or(false)
                && profiles_yaml
                    .as_ref()
                    .map(|p| file_contains_tag(p, MANAGED_YAML_TAG))
                    .unwrap_or(false);
            let mut primary_files = Vec::new();
            if let Some(p) = &profiles_yaml {
                primary_files.push(p.clone());
            }
            if let Some(m) = &merge_file {
                primary_files.push(m.clone());
            }
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "clash_nyanpasu".to_string(),
                    name: "Clash Nyanpasu".to_string(),
                    detected: true,
                    running,
                    support_mode: if auto_ok { "auto_patch" } else { "clipboard_guide" }.to_string(),
                    bypass_applied: applied,
                    has_backup: has_backup_for("clash_nyanpasu"),
                    config_path: merge_file.as_ref().map(|p| tilde_path(p)).unwrap_or_default(),
                    restart_required: true,
                    rule_format: "clash_yaml".to_string(),
                    rule_snippet: GENERIC_CLASH_SNIPPET.to_string(),
                    guide_steps: vec![
                        "打开 Clash Nyanpasu → Profiles → 编辑全局 Merge 配置".to_string(),
                        "粘贴上方 prepend-rules 规则并启用".to_string(),
                    ],
                    status_note: if auto_ok {
                        if applied {
                            "已注入全局 Merge prepend-rules".to_string()
                        } else {
                            "支持自动备份并注入全局 Merge".to_string()
                        }
                    } else {
                        "未定位到 profiles.yaml，请复制规则手动添加".to_string()
                    },
                },
                primary_files,
                config_dir: dir,
                app_bundle_id: None,
                exe_names: vec!["clash-nyanpasu.exe".to_string(), "clash-nyanpasu".to_string()],
                launch_target: mac_app.or_else(|| find_exe_path_from_procs(&matched)),
            });
        }
    }

    // 5. Clash for Windows (legacy CFW)
    if let Some(h) = &home {
        let cfg = h.join(".config").join("clash").join("config.yaml");
        let is_cfw = cfg.is_file()
            && fs::read_to_string(&cfg)
                .map(|s| s.contains("cfw-"))
                .unwrap_or(false);
        let matched = find_matching_procs(&procs, &["Clash for Windows.exe", "Clash for Windows"]);
        let running = !matched.is_empty();
        if is_cfw || running {
            let applied = is_cfw && file_contains_tag(&cfg, MANAGED_YAML_TAG);
            let raw = fs::read_to_string(&cfg).unwrap_or_default();
            let custom_parsers = raw.contains("parsers:") && !applied;
            let auto_ok = is_cfw && !custom_parsers;
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "cfw".to_string(),
                    name: "Clash for Windows".to_string(),
                    detected: true,
                    running,
                    support_mode: if auto_ok { "auto_patch" } else { "clipboard_guide" }.to_string(),
                    bypass_applied: applied,
                    has_backup: has_backup_for("cfw"),
                    config_path: if is_cfw { tilde_path(&cfg) } else { String::new() },
                    restart_required: true,
                    rule_format: "clash_yaml".to_string(),
                    rule_snippet: GENERIC_CLASH_SNIPPET.to_string(),
                    guide_steps: vec![
                        "打开 CFW → Settings → Profiles → Parsers".to_string(),
                        "添加全局 reg: ^.*$ prepend-rules 规则并重启订阅".to_string(),
                    ],
                    status_note: if custom_parsers {
                        "检测到自定义 parsers，请复制规则手动合入以防覆盖".to_string()
                    } else if applied {
                        "已写入 CFW 全局 parsers 直连规则".to_string()
                    } else {
                        "支持自动备份并写入全局 parsers 规则".to_string()
                    },
                },
                primary_files: if is_cfw { vec![cfg.clone()] } else { Vec::new() },
                config_dir: cfg.parent().map(|d| d.to_path_buf()),
                app_bundle_id: None,
                exe_names: vec!["Clash for Windows.exe".to_string(), "Clash for Windows".to_string()],
                launch_target: find_exe_path_from_procs(&matched),
            });
        }
    }

    // 6. Surge for Mac (hot reloads `.conf`, no restart needed)
    #[cfg(target_os = "macos")]
    {
        let profiles_dir = home
            .as_ref()
            .map(|h| h.join("Library").join("Application Support").join("Surge").join("Profiles"));
        let conf_files: Vec<PathBuf> = profiles_dir
            .as_ref()
            .filter(|d| d.is_dir())
            .and_then(|d| fs::read_dir(d).ok())
            .map(|rd| {
                rd.flatten()
                    .map(|e| e.path())
                    .filter(|p| {
                        p.extension().and_then(|s| s.to_str()) == Some("conf")
                            && fs::read_to_string(p).map(|s| s.contains("[Rule]")).unwrap_or(false)
                    })
                    .collect()
            })
            .unwrap_or_default();
        let mac_app = if Path::new("/Applications/Surge.app").is_dir() {
            Some(PathBuf::from("/Applications/Surge.app"))
        } else {
            None
        };
        let matched = find_matching_procs(&procs, &["Surge"]);
        let running = !matched.is_empty();
        if !conf_files.is_empty() || mac_app.is_some() || running {
            let auto_ok = !conf_files.is_empty();
            let applied = auto_ok
                && conf_files.iter().all(|p| file_contains_tag(p, MANAGED_CONF_TAG));
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "surge_mac".to_string(),
                    name: "Surge for Mac".to_string(),
                    detected: true,
                    running,
                    support_mode: if auto_ok { "auto_patch" } else { "clipboard_guide" }.to_string(),
                    bypass_applied: applied,
                    has_backup: has_backup_for("surge_mac"),
                    config_path: profiles_dir.as_ref().map(|p| tilde_path(p)).unwrap_or_default(),
                    restart_required: false,
                    rule_format: "surge_conf".to_string(),
                    rule_snippet: SURGE_SNIPPET.to_string(),
                    guide_steps: vec![
                        "打开 Surge → 增强模式 → 编辑当前配置 [Rule] 段".to_string(),
                        "将上方规则粘贴到 [Rule] 首行，保存即自动热重载".to_string(),
                    ],
                    status_note: if auto_ok {
                        if applied {
                            format!("已写入 {} 个 Surge 配置（免重启热生效）", conf_files.len())
                        } else {
                            format!("检测到 {} 个配置，支持免重启一键写入并热重载", conf_files.len())
                        }
                    } else {
                        "未定位到 Surge Profiles 目录，请复制规则手动添加".to_string()
                    },
                },
                primary_files: conf_files,
                config_dir: profiles_dir,
                app_bundle_id: Some("com.nssurge.surge-mac".to_string()),
                exe_names: vec!["Surge".to_string()],
                launch_target: mac_app,
            });
        }
    }

    // 7. v2rayN (guided clipboard mode — v7 stores rules in SQLite guiNDB.db)
    {
        let matched = find_matching_procs(&procs, &["v2rayN.exe", "v2rayN"]);
        let running = !matched.is_empty();
        let mac_app = if cfg!(target_os = "macos") && Path::new("/Applications/v2rayN.app").is_dir() {
            Some(PathBuf::from("/Applications/v2rayN.app"))
        } else {
            None
        };
        let cfg_hit = app_data
            .as_ref()
            .map(|d| d.join("v2rayN"))
            .filter(|p| p.is_dir());
        if running || mac_app.is_some() || cfg_hit.is_some() {
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "v2rayn".to_string(),
                    name: "v2rayN".to_string(),
                    detected: true,
                    running,
                    support_mode: "clipboard_guide".to_string(),
                    bypass_applied: false,
                    has_backup: false,
                    config_path: cfg_hit.as_ref().map(|p| tilde_path(p)).unwrap_or_default(),
                    restart_required: false,
                    rule_format: "v2rayn_json".to_string(),
                    rule_snippet: GENERIC_V2RAYN_SNIPPET.to_string(),
                    guide_steps: vec![
                        "开启 TUN 时请右键以管理员身份运行 v2rayN".to_string(),
                        "设置 → 路由设置 → 双击当前规则集 → 添加 direct 规则并填入进程名".to_string(),
                        "务必将该规则上移置顶到第 1 条后确定重启核心".to_string(),
                    ],
                    status_note: "v2rayN 路由规则需置顶，请复制下方规则在路由设置中粘贴".to_string(),
                },
                primary_files: Vec::new(),
                config_dir: cfg_hit,
                app_bundle_id: None,
                exe_names: vec!["v2rayN.exe".to_string(), "v2rayN".to_string()],
                launch_target: mac_app,
            });
        }
    }

    // 8. GUI.for.SingBox / sing-box
    {
        let matched = find_matching_procs(&procs, &["GUI.for.SingBox.exe", "GUI.for.SingBox", "sing-box.exe", "sing-box"]);
        let running = !matched.is_empty();
        let cfg_hit = app_data
            .as_ref()
            .map(|d| d.join("GUI.for.SingBox"))
            .filter(|p| p.is_dir());
        if running || cfg_hit.is_some() {
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "singbox_gui".to_string(),
                    name: "sing-box / GUI.for.SingBox".to_string(),
                    detected: true,
                    running,
                    support_mode: "clipboard_guide".to_string(),
                    bypass_applied: false,
                    has_backup: false,
                    config_path: cfg_hit.as_ref().map(|p| tilde_path(p)).unwrap_or_default(),
                    restart_required: false,
                    rule_format: "singbox_json".to_string(),
                    rule_snippet: GENERIC_SINGBOX_SNIPPET.to_string(),
                    guide_steps: vec![
                        "打开配置中的 route.rules 路由规则列表".to_string(),
                        "在最顶部插入上方 JSON 规则并确保 outbound 为 direct".to_string(),
                    ],
                    status_note: "请复制 JSON 规则放到 route.rules 顶部".to_string(),
                },
                primary_files: Vec::new(),
                config_dir: cfg_hit,
                app_bundle_id: None,
                exe_names: vec!["GUI.for.SingBox.exe".to_string(), "sing-box.exe".to_string()],
                launch_target: None,
            });
        }
    }

    // 9. ClashX / ClashX Meta (macOS)
    #[cfg(target_os = "macos")]
    {
        let mac_app = ["/Applications/ClashX Meta.app", "/Applications/ClashX.app"]
            .into_iter()
            .map(PathBuf::from)
            .find(|p| p.is_dir());
        let matched = find_matching_procs(&procs, &["ClashX Meta", "ClashX"]);
        let running = !matched.is_empty();
        if mac_app.is_some() || running {
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "clashx".to_string(),
                    name: "ClashX / ClashX Meta".to_string(),
                    detected: true,
                    running,
                    support_mode: "clipboard_guide".to_string(),
                    bypass_applied: false,
                    has_backup: false,
                    config_path: "~/.config/clash".to_string(),
                    restart_required: false,
                    rule_format: "clash_yaml".to_string(),
                    rule_snippet: GENERIC_CLASH_SNIPPET.to_string(),
                    guide_steps: vec![
                        "开启增强模式，打开当前配置文件 rules 段顶部".to_string(),
                        "添加 PROCESS-NAME,lindo-desktop,DIRECT 并重载配置".to_string(),
                    ],
                    status_note: "请复制规则添加到当前配置 rules 顶部".to_string(),
                },
                primary_files: Vec::new(),
                config_dir: None,
                app_bundle_id: None,
                exe_names: vec!["ClashX Meta".to_string(), "ClashX".to_string()],
                launch_target: mac_app,
            });
        }
    }

    // 10. Mullvad VPN (guided split tunneling)
    {
        let matched = find_matching_procs(&procs, &["Mullvad VPN.exe", "Mullvad VPN"]);
        let running = !matched.is_empty();
        let mac_app = if cfg!(target_os = "macos") && Path::new("/Applications/Mullvad VPN.app").is_dir() {
            Some(PathBuf::from("/Applications/Mullvad VPN.app"))
        } else {
            None
        };
        if running || mac_app.is_some() {
            targets.push(DetectedTarget {
                entry: VpnClientEntry {
                    id: "mullvad".to_string(),
                    name: "Mullvad VPN".to_string(),
                    detected: true,
                    running,
                    support_mode: "clipboard_guide".to_string(),
                    bypass_applied: false,
                    has_backup: false,
                    config_path: String::new(),
                    restart_required: false,
                    rule_format: "split_tunnel_ui".to_string(),
                    rule_snippet: lindo_process_name().to_string(),
                    guide_steps: vec![
                        "打开 Mullvad 设置 → Split tunneling（拆分隧道）".to_string(),
                        format!("添加并排除 {}（macOS 选择 Lindo.app）", lindo_process_name()),
                    ],
                    status_note: "请在客户端 Split tunneling 中直接排除 Lindo".to_string(),
                },
                primary_files: Vec::new(),
                config_dir: None,
                app_bundle_id: None,
                exe_names: vec!["Mullvad VPN.exe".to_string(), "Mullvad VPN".to_string()],
                launch_target: mac_app,
            });
        }
    }

    // Sort: running first, then auto_patch before clipboard_guide, then name.
    targets.sort_by(|a, b| {
        b.entry
            .running
            .cmp(&a.entry.running)
            .then_with(|| {
                let am = if a.entry.support_mode == "auto_patch" { 0 } else { 1 };
                let bm = if b.entry.support_mode == "auto_patch" { 0 } else { 1 };
                am.cmp(&bm)
            })
            .then_with(|| a.entry.name.cmp(&b.entry.name))
    });

    targets
}

fn find_exe_path_from_procs(procs: &[RunningProc]) -> Option<PathBuf> {
    for p in procs {
        let candidate = Path::new(&p.comm);
        if candidate.is_file() {
            return Some(candidate.to_path_buf());
        }
        let first_arg = p.args.split_whitespace().next().unwrap_or("");
        if !first_arg.is_empty() && Path::new(first_arg).is_file() {
            return Some(PathBuf::from(first_arg));
        }
    }
    None
}

fn build_report(targets: &[DetectedTarget]) -> VpnBypassScanReport {
    let env = crate::ech_desktop::detect_net_env();
    VpnBypassScanReport {
        platform: platform_name().to_string(),
        process_name: lindo_process_name().to_string(),
        bundle_id: "do.linux.lindo".to_string(),
        tun_active: env.tun_active,
        sys_proxy_active: env.sys_proxy,
        clients: targets.iter().map(|t| t.entry.clone()).collect(),
        generic_clash_snippet: GENERIC_CLASH_SNIPPET.to_string(),
        generic_singbox_snippet: GENERIC_SINGBOX_SNIPPET.to_string(),
        generic_v2rayn_snippet: GENERIC_V2RAYN_SNIPPET.to_string(),
    }
}

fn graceful_stop_client(target: &DetectedTarget) -> Result<bool, String> {
    let patterns: Vec<&str> = target.exe_names.iter().map(|s| s.as_str()).collect();
    let initial = find_matching_procs(&list_running_processes(), &patterns);
    if initial.is_empty() {
        return Ok(false);
    }

    #[cfg(target_os = "macos")]
    {
        if let Some(bid) = &target.app_bundle_id {
            let _ = new_cmd("osascript")
                .arg("-e")
                .arg(format!("tell application id \"{bid}\" to quit"))
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
        let deadline = Instant::now() + Duration::from_millis(2500);
        while Instant::now() < deadline {
            if find_matching_procs(&list_running_processes(), &patterns).is_empty() {
                std::thread::sleep(Duration::from_millis(250));
                return Ok(true);
            }
            std::thread::sleep(Duration::from_millis(150));
        }
        for proc in find_matching_procs(&list_running_processes(), &patterns) {
            let _ = new_cmd("kill")
                .args(["-TERM", &proc.pid.to_string()])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
        let deadline2 = Instant::now() + Duration::from_millis(2000);
        while Instant::now() < deadline2 {
            if find_matching_procs(&list_running_processes(), &patterns).is_empty() {
                std::thread::sleep(Duration::from_millis(250));
                return Ok(true);
            }
            std::thread::sleep(Duration::from_millis(150));
        }
        Err("未能优雅退出客户端，请先手动退出后再点击重试".to_string())
    }

    #[cfg(target_os = "linux")]
    {
        for proc in &initial {
            let _ = new_cmd("kill")
                .args(["-TERM", &proc.pid.to_string()])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
        let deadline = Instant::now() + Duration::from_millis(3500);
        while Instant::now() < deadline {
            if find_matching_procs(&list_running_processes(), &patterns).is_empty() {
                std::thread::sleep(Duration::from_millis(250));
                return Ok(true);
            }
            std::thread::sleep(Duration::from_millis(150));
        }
        Err("未能优雅退出客户端，请先手动退出后再点击重试".to_string())
    }

    #[cfg(target_os = "windows")]
    {
        let mut any_failed = false;
        for exe in &target.exe_names {
            if !exe.to_ascii_lowercase().ends_with(".exe") {
                continue;
            }
            let out = new_cmd("taskkill")
                .args(["/IM", exe])
                .stdout(Stdio::piped())
                .stderr(Stdio::piped())
                .output();
            if let Ok(o) = out {
                let err = String::from_utf8_lossy(&o.stderr).to_ascii_lowercase();
                if err.contains("access is denied") || err.contains("拒绝访问") {
                    any_failed = true;
                }
            }
        }
        if any_failed {
            return Err("该客户端正以管理员权限运行，请先手动退出客户端后再点一键操作，或直接点击「复制规则」手动添加".to_string());
        }
        let deadline = Instant::now() + Duration::from_millis(3500);
        while Instant::now() < deadline {
            if find_matching_procs(&list_running_processes(), &patterns).is_empty() {
                std::thread::sleep(Duration::from_millis(250));
                return Ok(true);
            }
            std::thread::sleep(Duration::from_millis(150));
        }
        Err("未能优雅退出客户端（可能正以管理员权限运行），请先手动退出后再点一键操作，或直接点击「复制规则」手动添加".to_string())
    }

    #[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
    {
        Ok(false)
    }
}

fn relaunch_client(target: &DetectedTarget) -> bool {
    let Some(launch) = &target.launch_target else {
        return false;
    };
    #[cfg(target_os = "macos")]
    {
        return new_cmd("open")
            .arg("-a")
            .arg(launch)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
    }
    #[cfg(any(target_os = "windows", target_os = "linux"))]
    {
        if !launch.is_file() {
            return false;
        }
        return new_cmd_path(launch)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .is_ok();
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
    {
        false
    }
}

fn mutate_target(client_id: &str, apply: bool, allow_restart: bool) -> VpnBypassMutationResult {
    let targets = detect_targets();
    let Some(target) = targets.iter().find(|t| t.entry.id == client_id).cloned() else {
        let report = build_report(&targets);
        return VpnBypassMutationResult {
            ok: false,
            client_id: client_id.to_string(),
            applied: false,
            restarted: false,
            needs_manual_action: false,
            message: "未检测到该代理客户端".to_string(),
            report,
        };
    };

    if target.entry.support_mode != "auto_patch" {
        let report = build_report(&targets);
        return VpnBypassMutationResult {
            ok: false,
            client_id: client_id.to_string(),
            applied: target.entry.bypass_applied,
            restarted: false,
            needs_manual_action: true,
            message: "该客户端暂不支持自动写入，请点击「复制规则」按指引添加".to_string(),
            report,
        };
    }

    if target.entry.running && target.entry.restart_required && !allow_restart {
        let report = build_report(&targets);
        return VpnBypassMutationResult {
            ok: false,
            client_id: client_id.to_string(),
            applied: target.entry.bypass_applied,
            restarted: false,
            needs_manual_action: true,
            message: format!(
                "{} 正在运行，需要自动备份并短暂重启（约 2 秒）后才能生效",
                target.entry.name
            ),
            report,
        };
    }

    let was_stopped = if target.entry.running && target.entry.restart_required {
        match graceful_stop_client(&target) {
            Ok(stopped) => stopped,
            Err(msg) => {
                let report = build_report(&detect_targets());
                return VpnBypassMutationResult {
                    ok: false,
                    client_id: client_id.to_string(),
                    applied: target.entry.bypass_applied,
                    restarted: false,
                    needs_manual_action: true,
                    message: msg,
                    report,
                };
            }
        }
    } else {
        false
    };

    if let Err(err) = backup_files_in(client_id, &target.primary_files, target.entry.bypass_applied) {
        let restarted = if was_stopped { relaunch_client(&target) } else { false };
        let report = build_report(&detect_targets());
        return VpnBypassMutationResult {
            ok: false,
            client_id: client_id.to_string(),
            applied: target.entry.bypass_applied,
            restarted,
            needs_manual_action: false,
            message: err,
            report,
        };
    }

    let op_res = match (client_id, apply) {
        ("flclash", true) => {
            let db = target.primary_files.first().ok_or_else(|| "缺少 FlClash 数据库路径".to_string());
            let sq = find_sqlite3_binary().ok_or_else(|| "未找到 sqlite3 工具".to_string());
            db.and_then(|d| sq.and_then(|s| apply_flclash_sqlite(&s, d)))
        }
        ("flclash", false) => {
            let db = target.primary_files.first().ok_or_else(|| "缺少 FlClash 数据库路径".to_string());
            let sq = find_sqlite3_binary().ok_or_else(|| "未找到 sqlite3 工具".to_string());
            db.and_then(|d| sq.and_then(|s| restore_flclash_sqlite(&s, d)))
        }
        ("clash_verge_rev" | "clash_nyanpasu", true) => {
            match (target.primary_files.first(), target.primary_files.get(1)) {
                (Some(py), Some(mf)) => apply_clash_verge_files(py, mf),
                _ => Err("缺少 profiles.yaml 或 Merge 文件路径".to_string()),
            }
        }
        ("clash_verge_rev" | "clash_nyanpasu", false) => {
            match (target.primary_files.first(), target.primary_files.get(1)) {
                (Some(py), Some(mf)) => restore_clash_verge_files(py, mf),
                _ => Err("缺少 profiles.yaml 或 Merge 文件路径".to_string()),
            }
        }
        ("clash_party", true) => {
            match (target.primary_files.first(), target.primary_files.get(1)) {
                (Some(ov), Some(bf)) => apply_clash_party_files(ov, bf),
                _ => Err("缺少 override.yaml 或覆写文件路径".to_string()),
            }
        }
        ("clash_party", false) => {
            match (target.primary_files.first(), target.primary_files.get(1)) {
                (Some(ov), Some(bf)) => restore_clash_party_files(ov, bf),
                _ => Err("缺少 override.yaml 或覆写文件路径".to_string()),
            }
        }
        ("cfw", true) => target
            .primary_files
            .first()
            .ok_or_else(|| "缺少 CFW config.yaml 路径".to_string())
            .and_then(|p| apply_cfw_config(p)),
        ("cfw", false) => target
            .primary_files
            .first()
            .ok_or_else(|| "缺少 CFW config.yaml 路径".to_string())
            .and_then(|p| restore_cfw_config(p)),
        ("surge_mac", true) => {
            let mut errs = Vec::new();
            for p in &target.primary_files {
                if let Err(e) = apply_surge_conf(p) {
                    errs.push(e);
                }
            }
            if errs.is_empty() { Ok(()) } else { Err(errs.join("；")) }
        }
        ("surge_mac", false) => {
            let mut errs = Vec::new();
            for p in &target.primary_files {
                if let Err(e) = restore_surge_conf(p) {
                    errs.push(e);
                }
            }
            if errs.is_empty() { Ok(()) } else { Err(errs.join("；")) }
        }
        _ => Err("不支持的客户端操作".to_string()),
    };

    let restarted = if was_stopped {
        relaunch_client(&target)
    } else {
        false
    };

    let updated_targets = detect_targets();
    let updated_entry = updated_targets.iter().find(|t| t.entry.id == client_id);
    let now_applied = updated_entry.map(|t| t.entry.bypass_applied).unwrap_or(false);
    let report = build_report(&updated_targets);

    match op_res {
        Ok(()) => {
            let action_txt = if apply { "已添加 Lindo 直连绕过规则" } else { "已恢复原配置并移除 Lindo 规则" };
            let restart_txt = if restarted {
                "并已自动重启客户端生效"
            } else if was_stopped {
                "（未能自动拉起客户端，请手动重新打开）"
            } else if !target.entry.restart_required {
                "（配置已热重载生效）"
            } else {
                ""
            };
            VpnBypassMutationResult {
                ok: true,
                client_id: client_id.to_string(),
                applied: now_applied,
                restarted,
                needs_manual_action: was_stopped && !restarted,
                message: format!("{}{restart_txt}", action_txt),
                report,
            }
        }
        Err(msg) => VpnBypassMutationResult {
            ok: false,
            client_id: client_id.to_string(),
            applied: now_applied,
            restarted,
            needs_manual_action: true,
            message: msg,
            report,
        },
    }
}

pub fn scan_clients() -> VpnBypassScanReport {
    let targets = detect_targets();
    build_report(&targets)
}

pub fn apply_bypass(client_id: &str, allow_restart: bool) -> VpnBypassMutationResult {
    mutate_target(client_id, true, allow_restart)
}

pub fn restore_bypass(client_id: &str, allow_restart: bool) -> VpnBypassMutationResult {
    mutate_target(client_id, false, allow_restart)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clash_verge_apply_idempotent_and_restore_empty_chain() {
        let dir = tempfile::tempdir().unwrap();
        let profiles_dir = dir.path().join("profiles");
        fs::create_dir_all(&profiles_dir).unwrap();
        let profiles_yaml = dir.path().join("profiles.yaml");
        let merge_yaml = profiles_dir.join("Merge.yaml");
        fs::write(
            &profiles_yaml,
            "current: sub1\nchain: []\nitems:\n  - uid: Merge\n    type: merge\n    file: Merge.yaml\n",
        )
        .unwrap();
        fs::write(&merge_yaml, "prepend-rules:\n  - DOMAIN-SUFFIX,example.com,DIRECT\n").unwrap();

        apply_clash_verge_files(&profiles_yaml, &merge_yaml).unwrap();
        let m1 = fs::read_to_string(&merge_yaml).unwrap();
        let p1 = fs::read_to_string(&profiles_yaml).unwrap();
        assert!(m1.contains("PROCESS-NAME,lindo-desktop.exe,DIRECT # [Lindo-Bypass-Managed]"));
        assert!(m1.contains("DOMAIN-SUFFIX,example.com,DIRECT"));
        assert!(p1.contains("- Merge # [Lindo-Bypass-Managed]"));

        // Double apply is idempotent.
        apply_clash_verge_files(&profiles_yaml, &merge_yaml).unwrap();
        assert_eq!(m1, fs::read_to_string(&merge_yaml).unwrap());
        assert_eq!(p1, fs::read_to_string(&profiles_yaml).unwrap());

        restore_clash_verge_files(&profiles_yaml, &merge_yaml).unwrap();
        let m2 = fs::read_to_string(&merge_yaml).unwrap();
        let p2 = fs::read_to_string(&profiles_yaml).unwrap();
        assert!(!m2.contains(MANAGED_YAML_TAG));
        assert!(m2.contains("DOMAIN-SUFFIX,example.com,DIRECT"));
        assert!(p2.contains("chain: []"));
        assert!(!p2.contains(MANAGED_YAML_TAG));
    }

    #[test]
    fn clash_verge_preserves_existing_chain_entries() {
        let dir = tempfile::tempdir().unwrap();
        let profiles_dir = dir.path().join("profiles");
        fs::create_dir_all(&profiles_dir).unwrap();
        let profiles_yaml = dir.path().join("profiles.yaml");
        let merge_yaml = profiles_dir.join("m123.yaml");
        fs::write(
            &profiles_yaml,
            "chain:\n  - s999\nitems:\n  - uid: m123\n    type: merge\n    file: m123.yaml\n",
        )
        .unwrap();
        fs::write(&merge_yaml, "profile:\n  store-selected: true\n").unwrap();

        apply_clash_verge_files(&profiles_yaml, &merge_yaml).unwrap();
        let p1 = fs::read_to_string(&profiles_yaml).unwrap();
        assert!(p1.contains("- m123 # [Lindo-Bypass-Managed]"));
        assert!(p1.contains("- s999"));

        restore_clash_verge_files(&profiles_yaml, &merge_yaml).unwrap();
        let p2 = fs::read_to_string(&profiles_yaml).unwrap();
        assert!(!p2.contains(MANAGED_YAML_TAG));
        assert!(p2.contains("- s999"));
        assert!(!p2.contains("chain: []"));
    }

    #[test]
    fn clash_party_apply_idempotent_and_restore() {
        let dir = tempfile::tempdir().unwrap();
        let ov_yaml = dir.path().join("override.yaml");
        let bypass = dir.path().join("override").join("lindo-bypass.yaml");
        fs::write(&ov_yaml, "items: []\n").unwrap();

        apply_clash_party_files(&ov_yaml, &bypass).unwrap();
        let o1 = fs::read_to_string(&ov_yaml).unwrap();
        let b1 = fs::read_to_string(&bypass).unwrap();
        assert!(o1.contains("id: lindo-bypass # [Lindo-Bypass-Managed]"));
        assert!(b1.contains("+rules:"));
        assert!(b1.contains("PROCESS-NAME,lindo-desktop.exe,DIRECT"));

        apply_clash_party_files(&ov_yaml, &bypass).unwrap();
        assert_eq!(o1, fs::read_to_string(&ov_yaml).unwrap());

        restore_clash_party_files(&ov_yaml, &bypass).unwrap();
        assert!(!bypass.exists());
        let o2 = fs::read_to_string(&ov_yaml).unwrap();
        assert!(o2.contains("items: []"));
        assert!(!o2.contains(MANAGED_YAML_TAG));
    }

    #[test]
    fn cfw_config_apply_and_restore() {
        let dir = tempfile::tempdir().unwrap();
        let cfg = dir.path().join("config.yaml");
        fs::write(&cfg, "mixed-port: 7890\ncfw-bypass: []\n").unwrap();

        apply_cfw_config(&cfg).unwrap();
        let c1 = fs::read_to_string(&cfg).unwrap();
        assert!(c1.contains("cfw-bypass: []"));
        assert!(c1.contains("parsers: # [Lindo-Bypass-Managed]"));
        assert!(c1.contains("PROCESS-NAME,lindo-desktop.exe,DIRECT # [Lindo-Bypass-Managed]"));

        apply_cfw_config(&cfg).unwrap();
        assert_eq!(c1, fs::read_to_string(&cfg).unwrap());

        restore_cfw_config(&cfg).unwrap();
        let c2 = fs::read_to_string(&cfg).unwrap();
        assert!(!c2.contains(MANAGED_YAML_TAG));
        assert!(c2.contains("cfw-bypass: []"));
    }

    #[test]
    fn surge_conf_apply_and_restore() {
        let dir = tempfile::tempdir().unwrap();
        let conf = dir.path().join("Default.conf");
        fs::write(&conf, "[General]\nloglevel = notify\n\n[Rule]\nFINAL,DIRECT\n").unwrap();

        apply_surge_conf(&conf).unwrap();
        let c1 = fs::read_to_string(&conf).unwrap();
        assert!(c1.contains("[Rule]\nPROCESS-NAME,lindo-desktop,DIRECT // [Lindo-Bypass-Managed]"));
        assert!(c1.contains("FINAL,DIRECT"));

        apply_surge_conf(&conf).unwrap();
        assert_eq!(c1, fs::read_to_string(&conf).unwrap());

        restore_surge_conf(&conf).unwrap();
        let c2 = fs::read_to_string(&conf).unwrap();
        assert!(!c2.contains(MANAGED_CONF_TAG));
        assert!(c2.contains("[Rule]\nFINAL,DIRECT"));
    }

    #[test]
    fn flclash_sqlite_roundtrip_preserves_user_rules() {
        let Some(sqlite3) = find_sqlite3_binary() else {
            return;
        };
        let dir = tempfile::tempdir().unwrap();
        let db = dir.path().join("database.sqlite");
        let init_sql = "\
            CREATE TABLE profiles (id INTEGER PRIMARY KEY, extend_type TEXT NOT NULL); \
            CREATE TABLE rules (id INTEGER PRIMARY KEY, profile_id INTEGER NULL, rule_action TEXT NOT NULL, content TEXT NULL, rule_target TEXT NULL, rule_provider TEXT NULL, sub_rule TEXT NULL, no_resolve INTEGER NOT NULL DEFAULT 0, src INTEGER NOT NULL DEFAULT 0, \"order\" TEXT NULL, custom_exit INTEGER NOT NULL DEFAULT 0); \
            CREATE TABLE disabled_rules (profile_id INTEGER NOT NULL, rule_id INTEGER NOT NULL, PRIMARY KEY (profile_id, rule_id)); \
            INSERT INTO profiles (id, extend_type) VALUES (1, 'standard'); \
            INSERT INTO rules (id, profile_id, rule_action, content, rule_target, \"order\") VALUES (10, NULL, 'DOMAIN_SUFFIX', 'example.com', 'DIRECT', 'a0');";
        run_sqlite3(&sqlite3, &db, init_sql, false).unwrap();

        assert!(flclash_has_rules_table(&sqlite3, &db));
        assert!(!flclash_bypass_applied(&sqlite3, &db));

        apply_flclash_sqlite(&sqlite3, &db).unwrap();
        assert!(flclash_bypass_applied(&sqlite3, &db));

        // Double apply stays idempotent (3 managed + 1 user = 4).
        apply_flclash_sqlite(&sqlite3, &db).unwrap();
        let total = run_sqlite3(&sqlite3, &db, "SELECT COUNT(*) FROM rules;", true).unwrap();
        assert_eq!(total.trim(), "4");

        // Restore removes only Lindo managed rows.
        restore_flclash_sqlite(&sqlite3, &db).unwrap();
        assert!(!flclash_bypass_applied(&sqlite3, &db));
        let user_left = run_sqlite3(
            &sqlite3,
            &db,
            "SELECT content FROM rules WHERE profile_id IS NULL;",
            true,
        )
        .unwrap();
        assert_eq!(user_left.trim(), "example.com");
    }
}
