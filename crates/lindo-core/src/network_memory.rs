//! Local routing evidence (thin disk-file persistence adapter over canonical `net::network_history::NetworkHistoryCore`).
//! Never persist a network name, address, account or proxy.
use crate::net::network_history::{NetworkHistoryCore, NetworkHistoryEntryRecord};
use crate::unified_net_guard::NETWORK_HISTORY_MAX_ENTRIES as LIMIT;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{fs, path::PathBuf, time::{SystemTime, UNIX_EPOCH}};

#[cfg(test)]
const TTL: u64 = (crate::unified_net_guard::NETWORK_HISTORY_TTL_MS / 1_000) as u64;

/// Both the route cache and the startup cookie migration must see the same packaged build.
/// The macOS preview pipeline overrides CFBundleVersion even when the short version is unchanged.
pub(super) fn build_id() -> String {
    #[cfg(any(target_os = "macos", target_os = "ios"))]
    {
        extern "C" {
            fn lindo_network_build_id() -> *const std::ffi::c_char;
        }
        // The bridge returns a process-lifetime C string or null for an unbundled executable.
        let id = unsafe { lindo_network_build_id() };
        if !id.is_null() {
            return unsafe { std::ffi::CStr::from_ptr(id) }.to_string_lossy().into_owned();
        }
    }
    crate::host::global_core_host()
        .and_then(|host| host.app_version())
        .unwrap_or_else(|| env!("CARGO_PKG_VERSION").into())
}

pub(super) fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_secs()
}

#[derive(Serialize, Deserialize)]
struct Entry {
    key: String,
    fake: bool,
    observed: u64,
    ech_success: Option<bool>,
}

#[derive(Serialize, Deserialize)]
struct DiskHistory {
    // Required on disk. An unversioned file belongs to the previous routing policy.
    app_version: String,
    salt: [u8; 32],
    entries: Vec<Entry>,
}

pub(super) struct History {
    file: PathBuf,
    app_version: String,
    salt: [u8; 32],
    core: NetworkHistoryCore,
}

impl History {
    #[inline]
    fn secs_to_ms(secs: u64) -> i64 {
        (secs.min((i64::MAX / 1_000) as u64) as i64).saturating_mul(1_000)
    }

    pub fn load(file: PathBuf, at: u64) -> Self {
        Self::load_for_build(file, at, build_id())
    }

    fn load_for_build(file: PathBuf, at: u64, version: String) -> Self {
        let loaded = fs::metadata(&file)
            .ok()
            .filter(|m| m.len() < 16384)
            .and_then(|_| fs::read(&file).ok())
            .and_then(|bytes| serde_json::from_slice::<DiskHistory>(&bytes).ok())
            .filter(|h| h.app_version == version && h.entries.len() <= LIMIT && h.salt != [0; 32]);
        let (app_version, salt, raw_entries) = match loaded {
            Some(h) => (
                h.app_version,
                h.salt,
                h.entries
                    .into_iter()
                    .map(|e| NetworkHistoryEntryRecord {
                        key: e.key.to_ascii_lowercase(),
                        fake: e.fake,
                        observed: Self::secs_to_ms(e.observed),
                        ech_success: e.ech_success,
                    })
                    .collect(),
            ),
            None => (version, rand::random(), Vec::new()),
        };
        let core = NetworkHistoryCore::from_entries(raw_entries, Self::secs_to_ms(at));
        Self {
            file,
            app_version,
            salt,
            core,
        }
    }

    pub fn key(&self, identity: &str) -> String {
        format!("{:x}", Sha256::new().chain_update(self.salt).chain_update(identity).finalize())
    }

    pub fn hint(&self, key: &str, at: u64) -> bool {
        self.core.hint(key, Self::secs_to_ms(at))
    }

    pub fn record(&mut self, key: &str, fake: bool, at: u64) {
        if self.core.record(key, fake, Self::secs_to_ms(at)) {
            self.persist();
        }
    }

    pub fn success(&mut self, key: &str, ech: bool, at: u64) {
        if self.core.success(key, ech, Self::secs_to_ms(at)) {
            self.persist();
        }
    }

    fn to_disk(&self) -> DiskHistory {
        DiskHistory {
            app_version: self.app_version.clone(),
            salt: self.salt,
            entries: self
                .core
                .entries()
                .iter()
                .map(|e| Entry {
                    key: e.key.clone(),
                    fake: e.fake,
                    observed: (e.observed.max(0) / 1_000) as u64,
                    ech_success: e.ech_success,
                })
                .collect(),
        }
    }

    fn persist(&self) {
        let Ok(data) = serde_json::to_vec(&self.to_disk()) else { return };
        let tmp = self.file.with_extension("tmp");
        if fs::write(&tmp, data).is_err() || fs::rename(&tmp, &self.file).is_err() {
            let _ = fs::remove_file(tmp);
        }
    }

    pub fn clear(&mut self) -> std::io::Result<()> {
        self.core.clear();
        self.salt = rand::random();
        match fs::remove_file(&self.file) {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            result => result,
        }
    }
}

#[cfg(target_os = "windows")]
pub(super) fn gateway_identity() -> Option<String> {
    use windows_sys::Win32::{NetworkManagement::IpHelper::*, Networking::WinSock::AF_INET};
    let mut route = MIB_IPFORWARDROW::default();
    let mut row = MIB_IPNET_ROW2::default();
    // Only consult the routing and neighbor tables. Never send an ARP request.
    unsafe {
        if GetBestRoute(u32::from_ne_bytes([104,18,10,118]), 0, &mut route) != 0 ||
            route.dwForwardNextHop == 0 { return None; }
        row.InterfaceIndex = route.dwForwardIfIndex;
        row.Address.Ipv4.sin_family = AF_INET;
        row.Address.Ipv4.sin_addr.S_un.S_addr = route.dwForwardNextHop;
        if GetIpNetEntry2(&mut row) != 0 || row.PhysicalAddressLength != 6 ||
            row.PhysicalAddress[..6] == [0; 6] { return None; }
    }
    Some(format!("{}:{:x?}", row.InterfaceIndex, &row.PhysicalAddress[..6]))
}

#[cfg(all(target_os = "linux", not(target_env = "ohos")))]
pub(super) fn gateway_identity(iface: &str) -> Option<String> {
    let routes = fs::read_to_string("/proc/net/route").ok()?;
    let gateway = routes.lines().filter_map(|line| {
        let mut cols = line.split_whitespace();
        if cols.next()? != iface || cols.next()? != "00000000" { return None; }
        let gw = u32::from_str_radix(cols.next()?, 16).ok()?;
        (gw != 0).then_some(std::net::Ipv4Addr::from(gw.to_ne_bytes()).to_string())
    }).next()?;
    let arp = fs::read_to_string("/proc/net/arp").ok()?;
    for line in arp.lines() {
        let c: Vec<_> = line.split_whitespace().collect();
        if c.len() == 6 && c[0] == gateway && c[5] == iface && c[2] != "0x0" && c[3] != "00:00:00:00:00:00" {
            return Some(c[3].to_owned());
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn consecutive_preview_builds_with_the_same_short_version_do_not_share_routes() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("cache");
        let first = "1.1.65|1165.20261216.1200";
        let next = "1.1.65|1165.20261216.1230";
        let mut history = History::load_for_build(file.clone(), 100, first.into());
        let key = history.key("network");
        history.record(&key, true, 100);
        assert!(History::load_for_build(file.clone(), 101, first.into()).hint(&key, 101));
        assert!(!History::load_for_build(file, 101, next.into()).hint(&key, 101));
    }

    #[test]
    fn upgrade_ignores_old_and_unversioned_hints_before_first_dns_result() {
        let dir = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
        fs::create_dir_all(&dir).unwrap();
        let file = dir.join("cache");
        let mut history = History::load(file.clone(), 100);
        let key = history.key("network");
        history.record(&key, true, 100);
        history.success(&key, true, 101);
        let mut old = serde_json::to_value(&history.to_disk()).unwrap();
        old.as_object_mut().unwrap().remove("app_version");
        let mut previous = old.clone();
        previous["app_version"] = "previous".into();
        for old in [old, previous] {
            fs::write(&file, serde_json::to_vec(&old).unwrap()).unwrap();
            let mut upgraded = History::load(file.clone(), 102);
            assert!(upgraded.core.entries().is_empty());
            assert!(!upgraded.hint(&key, 102));
            upgraded.record(&upgraded.key("network"), true, 103);
            let restarted = History::load(file.clone(), 104);
            assert!(restarted.hint(&restarted.key("network"), 104));
            assert_eq!(restarted.core.entries()[0].ech_success, None);
        }
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn different_process_reads_only_same_network_before_expiration() {
        const CHILD: &str = "LINDO_TEST_NETWORK_HISTORY_DIR";
        if let Some(dir) = std::env::var_os(CHILD) {
            let file = PathBuf::from(dir).join("cache");
            let restored = History::load(file.clone(), 101);
            assert!(restored.hint(&restored.key("home|dns-a"), 101));
            assert!(!restored.hint(&restored.key("office|dns-a"), 101));
            assert!(!restored.hint(&restored.key("home|dns-b"), 101));
            assert!(!restored.hint(&restored.key("home|dns-a"), 100 + TTL));
            return;
        }
        let dir = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
        fs::create_dir_all(&dir).unwrap();
        let mut first = History::load(dir.join("cache"), 100);
        first.record(&first.key("home|dns-a"), true, 100);
        drop(first);
        let result = std::process::Command::new(std::env::current_exe().unwrap())
            .arg("different_process_reads_only_same_network_before_expiration")
            .env(CHILD, &dir)
            .output()
            .unwrap();
        fs::remove_dir_all(dir).unwrap();
        let log = String::from_utf8_lossy(&result.stdout);
        assert!(result.status.success() && log.contains("1 passed"), "{log}");
    }

    #[test]
    fn restart_scopes_history_and_rejects_stale_or_damaged_entries() {
        let dir = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("cache");
        let mut memory = History::load(file.clone(), 100);
        let key = memory.key("fixture-home-dns1");
        memory.record(&key, true, 100);
        memory.success(&key, false, 110);
        let raw = std::fs::read_to_string(&file).unwrap();
        assert!(!raw.contains("fixture-home"));
        let mut restored = History::load(file.clone(), 111);
        assert_eq!(restored.key("fixture-home-dns1"), key);
        assert!(restored.hint(&key, 111));
        assert_eq!(restored.core.entries()[0].ech_success, Some(false));
        assert!(!restored.hint(&restored.key("fixture-home-dns2"), 111));
        assert!(!restored.hint(&key, 99));
        assert!(!restored.hint(&key, 100 + TTL));
        restored.record(&key, false, 112);
        assert!(!restored.hint(&key, 113));
        for i in 0..17 {
            restored.record(&restored.key(&format!("fixture-{i}")), true, 120 + i);
        }
        let mut restarted = History::load(file.clone(), 150);
        assert_eq!(restarted.core.entries().len(), 16);
        assert!(!restarted.hint(&restarted.key("fixture-0"), 150));
        restarted.clear().unwrap();
        assert!(History::load(file.clone(), 151).core.entries().is_empty());
        std::fs::write(&file, "{truncated").unwrap();
        assert!(History::load(file, 151).core.entries().is_empty());
        std::fs::remove_dir_all(dir).unwrap();
    }
}
