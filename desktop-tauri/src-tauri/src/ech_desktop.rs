use crate::legacy;
use lindo_ech::proxy::{
    parse_proxy_bypass_list, parse_upstream_proxy, redact_proxy_string, GatewayRouteMode,
    SystemProxySpec, UpstreamProxy,
};
#[cfg(not(target_os = "macos"))]
use lindo_ech::proxy::UpstreamProxyScheme;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::ffi::{c_char, CStr};
use std::fs;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, TcpStream, ToSocketAddrs, UdpSocket};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EchRoutingMode {
    SmartAuto,
    EchPriority,
    SystemDefault,
}

impl EchRoutingMode {
    pub fn as_str(&self) -> &'static str {
        match self {
            EchRoutingMode::SmartAuto => "smart_auto",
            EchRoutingMode::EchPriority => "ech_priority",
            EchRoutingMode::SystemDefault => "system_default",
        }
    }

    pub fn from_pref(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "ech_priority" | "direct_only" => EchRoutingMode::EchPriority,
            "system_default" => EchRoutingMode::SystemDefault,
            "smart_auto" | "smart_bypass" | "" => EchRoutingMode::SmartAuto,
            _ => EchRoutingMode::SmartAuto,
        }
    }
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EchDesktopSnapshot {
    pub supported: bool,
    pub active: bool,
    pub mode: String,
    pub listen_port: u16,
    pub sticky_ip: String,
    pub proxy_or_vpn_active: bool,
    pub tun_active: bool,
    #[serde(default)]
    pub fake_ip_detected: bool,
    #[serde(default)]
    pub auto_fallback_active: bool,
    #[serde(default)]
    pub custom_doh_url: String,
    #[serde(default)]
    pub last_error: String,
    pub http_proxy: String,
    pub route_iface: String,
    pub vpn_yielded: bool,
    pub ech_handshake_count: u64,
    pub last_ech_accepted: bool,
    pub status_subtitle: String,
    pub diag_line: String,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct NetEnv {
    pub local_ip: String,
    pub sys_proxy: bool,
    pub http_proxy: Option<SocketAddr>,
    pub upstream_proxy: Option<UpstreamProxy>,
    pub pac_url: Option<String>,
    pub proxy_bypass: String,
    pub raw_proxy_server: String,
    pub tun_active: bool,
    pub fake_ip_detected: bool,
    pub route_iface: String,
}

impl NetEnv {
    pub fn signature(&self) -> String {
        let proxy_str = self
            .upstream_proxy
            .as_ref()
            .map(|p| p.display_redacted())
            .or_else(|| self.http_proxy.map(|a| a.to_string()))
            .unwrap_or_default();
        let pac_str = self.pac_url.as_deref().unwrap_or("");
        format!(
            "{}|{}|{}|{}|{}|{}|{}|{}|{}",
            self.sys_proxy,
            proxy_str,
            pac_str,
            self.proxy_bypass,
            self.raw_proxy_server,
            self.tun_active,
            self.fake_ip_detected,
            self.local_ip,
            self.route_iface
        )
    }

    pub fn has_proxy_or_vpn(&self) -> bool {
        self.sys_proxy || self.tun_active || self.fake_ip_detected
    }

    pub fn display_proxy(&self) -> String {
        if let Some(p) = &self.upstream_proxy {
            p.display_redacted()
        } else if let Some(addr) = self.http_proxy {
            addr.to_string()
        } else if let Some(pac) = &self.pac_url {
            format!("pac:{}", redact_proxy_string(pac))
        } else if self.sys_proxy && !self.raw_proxy_server.is_empty() {
            format!("raw:{}", redact_proxy_string(&self.raw_proxy_server))
        } else {
            String::new()
        }
    }
}

pub fn build_system_route_for_env(env: &NetEnv) -> GatewayRouteMode {
    let bypass = parse_proxy_bypass_list(&env.proxy_bypass);
    let static_proxy = env
        .upstream_proxy
        .clone()
        .or_else(|| env.http_proxy.map(UpstreamProxy::from_socket_addr));
    if let Some(pac_url) = env
        .pac_url
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        // Match WinINET/Chromium precedence: evaluate AutoConfigURL (PAC) first,
        // falling back to manual ProxyServer (with ProxyOverride bypass) if PAC fails.
        return GatewayRouteMode::SystemPassThroughSpec {
            spec: SystemProxySpec::WindowsPac {
                pac_url: pac_url.to_string(),
                fallback_proxy: static_proxy,
                bypass,
            },
        };
    }
    if let Some(proxy) = static_proxy {
        return GatewayRouteMode::SystemPassThroughSpec {
            spec: SystemProxySpec::Proxy { proxy, bypass },
        };
    }
    if env.sys_proxy && !env.raw_proxy_server.trim().is_empty() {
        return GatewayRouteMode::SystemPassThroughSpec {
            spec: SystemProxySpec::Unresolvable(format!(
                "unparseable proxy server: {}",
                redact_proxy_string(&env.raw_proxy_server)
            )),
        };
    }
    GatewayRouteMode::SystemPassThrough { http_proxy: None }
}

#[no_mangle]
pub extern "C" fn lindo_ech_verify_leaf_der(
    der_ptr: *const u8,
    der_len: usize,
    host_utf8: *const c_char,
) -> i32 {
    if der_ptr.is_null() || der_len == 0 || der_len > 65_536 || host_utf8.is_null() {
        return 0;
    }
    let der = unsafe { std::slice::from_raw_parts(der_ptr, der_len) };
    let Ok(host_str) = (unsafe { CStr::from_ptr(host_utf8) }).to_str() else {
        return 0;
    };
    if lindo_ech::verify_leaf_der(der, host_str) {
        1
    } else {
        0
    }
}

#[cfg(target_os = "macos")]
extern "C" {
    fn lindo_macos_supports_wk_proxy() -> i32;
    fn lindo_macos_set_webkit_proxy(port: u16);
    fn lindo_macos_detect_proxy_json(local_ip_utf8: *const c_char, buf: *mut u8, buf_len: usize);
}

static STOP_SEQ: AtomicU64 = AtomicU64::new(0);
static DESIRED_ECH: AtomicBool = AtomicBool::new(false);
static PROXY_TUNNEL_UNREACHABLE: AtomicBool = AtomicBool::new(false);
static ECH_BOOTSTRAP_FALLBACK_SYSTEM: AtomicBool = AtomicBool::new(false);
static LAST_FALLBACK_REASON: OnceLock<Mutex<String>> = OnceLock::new();
static FAKE_IP_PROBE_CACHE: OnceLock<Mutex<Option<(Instant, bool)>>> = OnceLock::new();
static LAST_ENV_SIGNATURE: OnceLock<Mutex<String>> = OnceLock::new();
static LAST_SNAPSHOT: OnceLock<Mutex<EchDesktopSnapshot>> = OnceLock::new();
static CA_MATERIAL_CACHE: OnceLock<Mutex<Option<(String, String)>>> = OnceLock::new();
static RECONCILE_LOCK: OnceLock<Mutex<()>> = OnceLock::new();

fn last_fallback_reason_lock() -> &'static Mutex<String> {
    LAST_FALLBACK_REASON.get_or_init(|| Mutex::new(String::new()))
}

fn fake_ip_probe_cache_lock() -> &'static Mutex<Option<(Instant, bool)>> {
    FAKE_IP_PROBE_CACHE.get_or_init(|| Mutex::new(None))
}

fn last_env_sig_lock() -> &'static Mutex<String> {
    LAST_ENV_SIGNATURE.get_or_init(|| Mutex::new(String::new()))
}

fn last_snapshot_lock() -> &'static Mutex<EchDesktopSnapshot> {
    LAST_SNAPSHOT.get_or_init(|| Mutex::new(EchDesktopSnapshot::default()))
}

fn ca_cache_lock() -> &'static Mutex<Option<(String, String)>> {
    CA_MATERIAL_CACHE.get_or_init(|| Mutex::new(None))
}

fn reconcile_mutex() -> &'static Mutex<()> {
    RECONCILE_LOCK.get_or_init(|| Mutex::new(()))
}

fn ensure_ca_material() -> Result<(String, String), String> {
    if let Some(pair) = ca_cache_lock().lock().unwrap().clone() {
        return Ok(pair);
    }
    let dir = legacy::lindo_home_dir();
    let cert_path = dir.join("ech_ca_cert.pem");
    let key_path = dir.join("ech_ca_key.pem");
    if cert_path.is_file() && key_path.is_file() {
        if let (Ok(cert), Ok(key)) = (fs::read_to_string(&cert_path), fs::read_to_string(&key_path))
        {
            if cert.contains("BEGIN CERTIFICATE") && key.contains("PRIVATE KEY") {
                let pair = (cert, key);
                *ca_cache_lock().lock().unwrap() = Some(pair.clone());
                return Ok(pair);
            }
        }
    }
    let raw = lindo_ech::generate_ca_json()?;
    let parsed: Value =
        serde_json::from_str(&raw).map_err(|e| format!("parse generated CA json: {e}"))?;
    let cert = parsed
        .get("certPem")
        .and_then(|v| v.as_str())
        .ok_or_else(|| "missing certPem".to_string())?
        .to_string();
    let key = parsed
        .get("keyPem")
        .and_then(|v| v.as_str())
        .ok_or_else(|| "missing keyPem".to_string())?
        .to_string();
    let _ = fs::write(&cert_path, &cert);
    let _ = fs::write(&key_path, &key);
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&key_path, fs::Permissions::from_mode(0o600));
    }
    let pair = (cert, key);
    *ca_cache_lock().lock().unwrap() = Some(pair.clone());
    Ok(pair)
}

fn probe_default_route_ipv4() -> String {
    let Ok(sock) = UdpSocket::bind("0.0.0.0:0") else {
        return String::new();
    };
    if sock.connect("104.18.10.118:443").is_err() {
        return String::new();
    }
    match sock.local_addr() {
        Ok(SocketAddr::V4(addr)) => {
            let ip = *addr.ip();
            if ip.is_unspecified() {
                String::new()
            } else {
                ip.to_string()
            }
        }
        _ => String::new(),
    }
}

pub fn parse_http_proxy_addr(raw: &str) -> Option<SocketAddr> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let mut selected = trimmed;
    if trimmed.contains('=') {
        let mut https_val = None;
        let mut http_val = None;
        for part in trimmed.split(';') {
            let p = part.trim();
            if let Some(rest) = p.strip_prefix("https=").or_else(|| p.strip_prefix("HTTPS=")) {
                https_val = Some(rest.trim());
            } else if let Some(rest) = p.strip_prefix("http=").or_else(|| p.strip_prefix("HTTP=")) {
                http_val = Some(rest.trim());
            }
        }
        selected = https_val.or(http_val).unwrap_or("");
    }
    let clean = selected
        .trim()
        .trim_start_matches("http://")
        .trim_start_matches("https://")
        .split('/')
        .next()
        .unwrap_or("")
        .trim();
    if clean.is_empty() {
        return None;
    }
    if let Ok(addr) = clean.parse::<SocketAddr>() {
        return Some(addr);
    }
    if let Some((host, port_str)) = clean.rsplit_once(':') {
        if let Ok(port) = port_str.parse::<u16>() {
            let h = host.trim().trim_start_matches('[').trim_end_matches(']');
            if h.eq_ignore_ascii_case("localhost") {
                return Some(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port));
            }
            if let Ok(ip) = h.parse::<IpAddr>() {
                return Some(SocketAddr::new(ip, port));
            }
        }
    }
    None
}

fn is_fake_or_tun_ip(ip_str: &str) -> bool {
    let Ok(ip) = ip_str.parse::<Ipv4Addr>() else {
        return false;
    };
    is_fake_or_tun_ipv4(ip)
}

fn is_fake_or_tun_ipv4(ip: Ipv4Addr) -> bool {
    let oct = ip.octets();
    // 198.18.0.0/15 FakeIP/benchmark TUN, 172.19.0.0/16 Clash TUN
    (oct[0] == 198 && (oct[1] == 18 || oct[1] == 19)) || (oct[0] == 172 && oct[1] == 19)
}

/// Probes OS DNS for `linux.do` to detect upstream transparent Fake-IP routers (e.g. OpenWrt/Mihomo/Sing-box
/// returning `198.18.0.0/15` or `172.19.0.0/16` without any local VPN/TUN/system proxy).
/// Confirms TCP:443 reachability within 400ms so stale leftover DNS entries never misclassify direct users.
fn probe_upstream_fake_ip_dns() -> bool {
    if let Ok(guard) = fake_ip_probe_cache_lock().lock() {
        if let Some((at, cached)) = *guard {
            if at.elapsed() < Duration::from_secs(12) {
                return cached;
            }
        }
    }
    let (tx, rx) = std::sync::mpsc::channel();
    let _ = std::thread::Builder::new()
        .name("lindo-fakeip-probe".to_string())
        .spawn(move || {
            let detected = ("linux.do", 443)
                .to_socket_addrs()
                .ok()
                .and_then(|addrs| {
                    addrs.into_iter().find(|addr| match addr.ip() {
                        IpAddr::V4(v4) => is_fake_or_tun_ipv4(v4),
                        IpAddr::V6(_) => false,
                    })
                })
                .map(|fake_addr| {
                    TcpStream::connect_timeout(&fake_addr, Duration::from_millis(400)).is_ok()
                })
                .unwrap_or(false);
            let _ = tx.send(detected);
        });
    let result = rx
        .recv_timeout(Duration::from_millis(550))
        .unwrap_or(false);
    if let Ok(mut guard) = fake_ip_probe_cache_lock().lock() {
        *guard = Some((Instant::now(), result));
    }
    result
}

#[cfg(target_os = "macos")]
pub fn detect_net_env() -> NetEnv {
    let local_ip = probe_default_route_ipv4();
    let mut env = NetEnv {
        local_ip: local_ip.clone(),
        ..Default::default()
    };
    let Ok(ip_c) = std::ffi::CString::new(local_ip.as_str()) else {
        return env;
    };
    let mut buf = [0u8; 1024];
    unsafe {
        lindo_macos_detect_proxy_json(ip_c.as_ptr(), buf.as_mut_ptr(), buf.len());
    }
    let end = buf.iter().position(|&b| b == 0).unwrap_or(buf.len());
    if let Ok(text) = std::str::from_utf8(&buf[..end]) {
        if let Ok(v) = serde_json::from_str::<Value>(text) {
            env.sys_proxy = v.get("sysProxy").and_then(|x| x.as_bool()).unwrap_or(false);
            let proxy_raw = v.get("httpProxy").and_then(|x| x.as_str()).unwrap_or("");
            env.http_proxy = parse_http_proxy_addr(proxy_raw);
            env.upstream_proxy = parse_upstream_proxy(proxy_raw);
            env.raw_proxy_server = redact_proxy_string(proxy_raw);
            env.route_iface = v
                .get("routeIface")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .to_string();
            env.tun_active = v
                .get("hasTunIface")
                .and_then(|x| x.as_bool())
                .unwrap_or(false)
                || is_fake_or_tun_ip(&env.local_ip);
        }
    }
    if !env.sys_proxy && !env.tun_active {
        env.fake_ip_detected = probe_upstream_fake_ip_dns();
    }
    env
}

#[cfg(target_os = "windows")]
pub fn detect_net_env() -> NetEnv {
    use winreg::enums::HKEY_CURRENT_USER;
    use winreg::RegKey;

    let local_ip = probe_default_route_ipv4();
    let mut sys_proxy = false;
    let mut http_proxy = None;
    let mut upstream_proxy = None;
    let mut pac_url = None;
    let mut proxy_bypass = String::new();
    let mut raw_proxy_server = String::new();
    let hkcu = RegKey::predef(HKEY_CURRENT_USER);
    if let Ok(key) = hkcu.open_subkey("Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings")
    {
        let enable: u32 = key.get_value("ProxyEnable").unwrap_or(0);
        let pac: String = key.get_value("AutoConfigURL").unwrap_or_default();
        let server: String = key.get_value("ProxyServer").unwrap_or_default();
        let bypass: String = key.get_value("ProxyOverride").unwrap_or_default();
        let clean_pac = pac.trim().to_string();
        let clean_server = server.trim().to_string();
        if !clean_pac.is_empty() {
            pac_url = Some(clean_pac);
        }
        sys_proxy = enable != 0 || pac_url.is_some();
        if enable != 0 {
            proxy_bypass = bypass.trim().to_string();
            if !clean_server.is_empty() {
                raw_proxy_server = redact_proxy_string(&clean_server);
                upstream_proxy = parse_upstream_proxy(&clean_server);
                http_proxy = parse_http_proxy_addr(&clean_server).or_else(|| {
                    upstream_proxy
                        .as_ref()
                        .filter(|p| p.scheme == UpstreamProxyScheme::Http)
                        .and_then(|p| p.as_socket_addr())
                });
            }
        }
    }
    let tun_active = is_fake_or_tun_ip(&local_ip);
    let fake_ip_detected = if !sys_proxy && !tun_active {
        probe_upstream_fake_ip_dns()
    } else {
        false
    };
    NetEnv {
        local_ip,
        sys_proxy,
        http_proxy,
        upstream_proxy,
        pac_url,
        proxy_bypass,
        raw_proxy_server,
        tun_active,
        fake_ip_detected,
        route_iface: if tun_active {
            "tun".to_string()
        } else {
            String::new()
        },
    }
}

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) fn parse_proc_net_route_for_ipv4(
    table: &str,
    target_ip: std::net::Ipv4Addr,
) -> Option<String> {
    let target_u32 = u32::from(target_ip);
    let mut best: Option<(u32, u32, String)> = None; // (prefix_len, metric, iface)
    for line in table.lines().skip(1) {
        let mut cols = line.split_whitespace();
        let Some(iface) = cols.next() else { continue };
        let Some(dest_hex) = cols.next() else { continue };
        let Some(_gateway) = cols.next() else { continue };
        let Some(flags_hex) = cols.next() else { continue };
        let Some(_refcnt) = cols.next() else { continue };
        let Some(_use_cnt) = cols.next() else { continue };
        let Some(metric_str) = cols.next() else { continue };
        let Some(mask_hex) = cols.next() else { continue };

        let Ok(flags) = u32::from_str_radix(flags_hex, 16) else {
            continue;
        };
        // RTF_UP = 0x1; skip down routes
        if (flags & 0x1) == 0 {
            continue;
        }
        let Ok(dest_raw) = u32::from_str_radix(dest_hex, 16) else {
            continue;
        };
        let Ok(mask_raw) = u32::from_str_radix(mask_hex, 16) else {
            continue;
        };
        let metric = metric_str.parse::<u32>().unwrap_or(u32::MAX);
        // Linux `/proc/net/route` prints `__be32` values using host-order `%08X`.
        let dest_u32 = u32::from(std::net::Ipv4Addr::from(dest_raw.to_ne_bytes()));
        let mask_u32 = u32::from(std::net::Ipv4Addr::from(mask_raw.to_ne_bytes()));
        if (target_u32 & mask_u32) != (dest_u32 & mask_u32) {
            continue;
        }
        let prefix_len = mask_u32.count_ones();
        let is_better = match &best {
            None => true,
            Some((best_prefix, best_metric, _)) => {
                prefix_len > *best_prefix || (prefix_len == *best_prefix && metric < *best_metric)
            }
        };
        if is_better {
            best = Some((prefix_len, metric, iface.to_string()));
        }
    }
    best.map(|(_, _, iface)| iface)
}

#[cfg(target_os = "linux")]
fn probe_linux_route_iface() -> String {
    // Parse `/proc/net/route` in-process (zero external `ip` subprocess fork!).
    let Ok(table) = std::fs::read_to_string("/proc/net/route") else {
        return String::new();
    };
    parse_proc_net_route_for_ipv4(&table, std::net::Ipv4Addr::new(104, 18, 10, 118))
        .unwrap_or_default()
}

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn is_linux_tun_iface_name(iface: &str) -> bool {
    let lower = iface.trim().to_ascii_lowercase();
    if lower.is_empty() {
        return false;
    }
    lower.starts_with("tun")
        || lower.starts_with("utun")
        || lower.starts_with("flclash")
        || lower.starts_with("mihomo")
        || lower.starts_with("meta")
        || lower.starts_with("clash")
        || lower.starts_with("singtun")
        || lower.starts_with("nekoray")
}

#[cfg(not(any(target_os = "macos", target_os = "windows")))]
pub fn detect_net_env() -> NetEnv {
    let local_ip = probe_default_route_ipv4();
    let env_proxy_raw = std::env::var("HTTPS_PROXY")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .or_else(|| std::env::var("https_proxy").ok().filter(|s| !s.trim().is_empty()))
        .or_else(|| std::env::var("ALL_PROXY").ok().filter(|s| !s.trim().is_empty()))
        .or_else(|| std::env::var("all_proxy").ok().filter(|s| !s.trim().is_empty()))
        .or_else(|| std::env::var("HTTP_PROXY").ok().filter(|s| !s.trim().is_empty()))
        .or_else(|| std::env::var("http_proxy").ok().filter(|s| !s.trim().is_empty()))
        .unwrap_or_default();
    let proxy_bypass = std::env::var("NO_PROXY")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .or_else(|| std::env::var("no_proxy").ok().filter(|s| !s.trim().is_empty()))
        .unwrap_or_default();
    let upstream_proxy = parse_upstream_proxy(&env_proxy_raw);
    let http_proxy = parse_http_proxy_addr(&env_proxy_raw).or_else(|| {
        upstream_proxy
            .as_ref()
            .filter(|p| p.scheme == UpstreamProxyScheme::Http)
            .and_then(|p| p.as_socket_addr())
    });
    let sys_proxy = upstream_proxy.is_some() || !env_proxy_raw.trim().is_empty();

    #[cfg(target_os = "linux")]
    let route_iface = probe_linux_route_iface();
    #[cfg(not(target_os = "linux"))]
    let route_iface = String::new();

    #[cfg(target_os = "linux")]
    let iface_is_tun = is_linux_tun_iface_name(&route_iface);
    #[cfg(not(target_os = "linux"))]
    let iface_is_tun = false;

    let tun_active = is_fake_or_tun_ip(&local_ip) || iface_is_tun;
    let fake_ip_detected = if !sys_proxy && !tun_active {
        probe_upstream_fake_ip_dns()
    } else {
        false
    };
    NetEnv {
        local_ip,
        sys_proxy,
        http_proxy,
        upstream_proxy,
        pac_url: None,
        proxy_bypass,
        raw_proxy_server: redact_proxy_string(&env_proxy_raw),
        tun_active,
        fake_ip_detected,
        route_iface,
    }
}

pub fn decide_should_use_ech(mode: EchRoutingMode, env: &NetEnv) -> (bool, bool) {
    decide_should_use_ech_with_fallback(mode, env, false)
}

pub fn decide_should_use_ech_with_fallback(
    mode: EchRoutingMode,
    env: &NetEnv,
    _proxy_tunnel_unreachable: bool,
) -> (bool, bool) {
    match mode {
        EchRoutingMode::SystemDefault => (false, false),
        EchRoutingMode::SmartAuto => {
            if !env.has_proxy_or_vpn() {
                (true, false)
            } else {
                // Strict binary routing: whenever a system proxy or VPN/TUN is active,
                // unconditionally route through the system proxy/VPN without silently flipping to direct ECH.
                (false, false)
            }
        }
        EchRoutingMode::EchPriority => {
            if env.tun_active {
                (false, true)
            } else {
                (true, false)
            }
        }
    }
}

/// Binary routing policy never overrides an active system proxy/VPN into direct ECH.
pub fn note_proxy_tunnel_unreachable() -> bool {
    false
}

/// Evaluates whether ECH direct mode should run, accounting for automatic fallback to SystemDefault
/// when `SmartAuto` previously failed bootstrap probing on the current network signature
/// (for instance behind a non-Fake-IP router transparent proxy or DoH-blocking network).
pub fn decide_effective_ech_with_bootstrap_fallback(
    mode: EchRoutingMode,
    env: &NetEnv,
    proxy_tunnel_unreachable: bool,
    bootstrap_fallback_to_system: bool,
) -> (bool, bool, bool) {
    let (should_ech, vpn_yielded) =
        decide_should_use_ech_with_fallback(mode, env, proxy_tunnel_unreachable);
    if mode == EchRoutingMode::SmartAuto && should_ech && bootstrap_fallback_to_system {
        (false, false, true)
    } else {
        (should_ech, vpn_yielded, false)
    }
}

/// Arms automatic fallback from `EchDirect` to `SystemDefault` for the current network signature
/// when `SmartAuto` bootstrap fails (e.g. transparent proxy without Fake-IP or blocked DoH).
/// Returns `true` if fallback was newly activated and reconciled.
pub fn note_ech_bootstrap_failed(mode: EchRoutingMode, reason: &str) -> bool {
    if mode != EchRoutingMode::SmartAuto {
        return false;
    }
    if ECH_BOOTSTRAP_FALLBACK_SYSTEM.swap(true, Ordering::AcqRel) {
        return false;
    }
    if let Ok(mut guard) = last_fallback_reason_lock().lock() {
        *guard = reason.trim().to_string();
    }
    let _ = reconcile_with_mode(mode);
    true
}

pub fn apply_custom_doh_url(raw: &str) -> Result<String, String> {
    lindo_ech::set_custom_doh_url(raw)
}

pub fn format_status_subtitle(
    supported: bool,
    mode: EchRoutingMode,
    active: bool,
    env: &NetEnv,
    vpn_yielded: bool,
    sticky_ip: &str,
) -> String {
    format_status_subtitle_ext(supported, mode, active, env, vpn_yielded, sticky_ip, false)
}

pub fn format_status_subtitle_ext(
    supported: bool,
    mode: EchRoutingMode,
    active: bool,
    env: &NetEnv,
    vpn_yielded: bool,
    sticky_ip: &str,
    auto_fallback: bool,
) -> String {
    if !supported {
        return if cfg!(target_os = "macos") {
            "当前系统低于 macOS 14 · 使用系统默认网络".to_string()
        } else {
            "当前平台不支持 · 使用系统默认网络".to_string()
        };
    }
    if mode == EchRoutingMode::SystemDefault {
        return "已关闭 · 使用系统默认网络".to_string();
    }
    if mode == EchRoutingMode::SmartAuto && auto_fallback && !active {
        return "直连探活未通 · 已自动回退至系统默认网络（透明代理/旁路由环境适用）".to_string();
    }
    if mode == EchRoutingMode::SmartAuto && env.fake_ip_detected && !env.sys_proxy && !env.tun_active && !active {
        return "检测到透明代理 (Fake-IP) · 已自动使用系统网络".to_string();
    }
    if mode == EchRoutingMode::SmartAuto && env.has_proxy_or_vpn() && !active {
        return "检测到代理/VPN · 已自动使用代理通道（关闭代理后自动启用直连）".to_string();
    }
    if mode == EchRoutingMode::EchPriority && vpn_yielded && !active {
        return "当前 TUN/VPN 全局接管 · 已自动回退至 VPN 通道".to_string();
    }
    if !active {
        return "正在初始化 ECH 通道…".to_string();
    }
    let iface = if env.route_iface.is_empty() {
        "直连"
    } else {
        env.route_iface.as_str()
    };
    if sticky_ip.is_empty() {
        format!("已开启直连 ({iface})")
    } else {
        format!("已开启直连 ({iface} · 固定边缘 {sticky_ip})")
    }
}

fn is_platform_supported() -> bool {
    #[cfg(target_os = "macos")]
    {
        unsafe { lindo_macos_supports_wk_proxy() == 1 }
    }
    #[cfg(any(target_os = "windows", target_os = "linux"))]
    {
        true
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows", target_os = "linux")))]
    {
        false
    }
}

#[cfg(target_os = "linux")]
pub fn ensure_linux_ech_reconciled(initial_mode: &str) {
    let mode = EchRoutingMode::from_pref(initial_mode);
    let _snap = reconcile_with_mode(mode);
}

#[cfg(target_os = "windows")]
static WINDOWS_WEBVIEW_ARGS_LOCK: OnceLock<Mutex<Option<(String, std::path::PathBuf)>>> =
    OnceLock::new();

#[cfg(target_os = "windows")]
pub fn windows_webview_proxy_args(initial_mode: &str) -> Option<(String, std::path::PathBuf)> {
    // WebView2 requires every window sharing the same `data_directory` to pass identical
    // `additional_browser_args` (otherwise secondary windows fail with ERROR_INVALID_STATE).
    // Retry gateway startup once if transient init failed before locking args for the process.
    let lock = WINDOWS_WEBVIEW_ARGS_LOCK.get_or_init(|| Mutex::new(None));
    let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(ref existing) = *guard {
        return Some(existing.clone());
    }
    let mode = EchRoutingMode::from_pref(initial_mode);
    let mut port = 0u16;
    let mut spki = String::new();
    for attempt in 0..2 {
        let _snap = reconcile_with_mode(mode);
        port = lindo_ech::current_gateway_port();
        spki = lindo_ech::current_ca_spki_sha256();
        if port > 0 && !spki.is_empty() {
            break;
        }
        if attempt == 0 {
            std::thread::sleep(Duration::from_millis(120));
        }
    }
    let data_dir = legacy::lindo_home_dir().join("webview2-forum");
    let _ = fs::create_dir_all(&data_dir);
    let args = if port > 0 && !spki.is_empty() {
        format!(
            "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection \
             --proxy-server=http://127.0.0.1:{port} \
             --proxy-bypass-list=<-loopback> \
             --ignore-certificate-errors-spki-list={spki}"
        )
    } else {
        "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection".to_string()
    };
    let pair = (args, data_dir);
    *guard = Some(pair.clone());
    Some(pair)
}

#[cfg(not(target_os = "windows"))]
pub fn windows_webview_proxy_args(_initial_mode: &str) -> Option<(String, std::path::PathBuf)> {
    None
}

pub fn reconcile_with_mode(mode: EchRoutingMode) -> EchDesktopSnapshot {
    let _guard = reconcile_mutex().lock().unwrap_or_else(|e| e.into_inner());
    let prev_mode = last_snapshot_lock()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .mode
        .clone();
    let mode_changed = !prev_mode.is_empty() && prev_mode != mode.as_str();
    let prev_gw_route = lindo_ech::current_gateway_route_mode();
    let had_running_gateway = lindo_ech::current_gateway_port() > 0;

    let env = detect_net_env();
    let cur_sig = env.signature();
    let env_changed = {
        let mut sig_guard = last_env_sig_lock().lock().unwrap();
        let changed = !sig_guard.is_empty() && *sig_guard != cur_sig;
        if *sig_guard != cur_sig || mode_changed {
            *sig_guard = cur_sig;
            PROXY_TUNNEL_UNREACHABLE.store(false, Ordering::Release);
            ECH_BOOTSTRAP_FALLBACK_SYSTEM.store(false, Ordering::Release);
            if let Ok(mut reason) = last_fallback_reason_lock().lock() {
                reason.clear();
            }
        }
        changed
    };
    let supported = is_platform_supported();
    let (mut should_ech, vpn_yielded, auto_fallback_active) = if supported {
        decide_effective_ech_with_bootstrap_fallback(
            mode,
            &env,
            PROXY_TUNNEL_UNREACHABLE.load(Ordering::Acquire),
            ECH_BOOTSTRAP_FALLBACK_SYSTEM.load(Ordering::Acquire),
        )
    } else {
        (false, false, false)
    };

    DESIRED_ECH.store(should_ech, Ordering::SeqCst);
    if should_ech || cfg!(target_os = "linux") {
        // Cancel any pending delayed gateway shutdown from a rapid `ech -> system_default -> ech` toggle.
        STOP_SEQ.fetch_add(1, Ordering::AcqRel);
    }
    let mut last_err = String::new();

    if cfg!(target_os = "linux") && supported {
        let target_route = if should_ech {
            GatewayRouteMode::EchDirect
        } else {
            build_system_route_for_env(&env)
        };
        if lindo_ech::current_gateway_port() == 0 {
            if let Err(e) = ensure_ca_material().and_then(|(cert, key)| {
                lindo_ech::start_gateway_with_mode(&cert, &key, 0, false, target_route.clone())
            }) {
                last_err = e;
                should_ech = false;
            }
        }
        let port = lindo_ech::current_gateway_port();
        if port > 0 {
            let effective_route = if should_ech {
                GatewayRouteMode::EchDirect
            } else {
                build_system_route_for_env(&env)
            };
            lindo_ech::set_gateway_route_mode(effective_route.clone());
            if had_running_gateway
                && (mode_changed || env_changed || prev_gw_route.as_ref() != Some(&effective_route))
            {
                if should_ech {
                    lindo_ech::rotate_sticky_ip();
                }
                lindo_ech::notify_network_changed();
            }
            #[cfg(target_os = "linux")]
            crate::linux_webview_bridge::set_webkit_proxy_port(port);
        } else {
            #[cfg(target_os = "linux")]
            crate::linux_webview_bridge::set_webkit_proxy_port(0);
        }
    } else if cfg!(target_os = "macos") {
        if supported && should_ech {
            if lindo_ech::current_gateway_port() == 0 {
                match ensure_ca_material()
                    .and_then(|(cert, key)| lindo_ech::start_gateway(&cert, &key, 0, false))
                {
                    Ok(_) => {}
                    Err(e) => {
                        last_err = e;
                        should_ech = false;
                    }
                }
            }
            if should_ech {
                lindo_ech::set_gateway_route_mode(GatewayRouteMode::EchDirect);
                if had_running_gateway
                    && (mode_changed || prev_gw_route != Some(GatewayRouteMode::EchDirect))
                {
                    lindo_ech::rotate_sticky_ip();
                    lindo_ech::notify_network_changed();
                }
                #[cfg(target_os = "macos")]
                unsafe {
                    lindo_macos_set_webkit_proxy(lindo_ech::current_gateway_port());
                }
            }
        } else if supported {
            if lindo_ech::current_gateway_port() > 0 {
                lindo_ech::set_gateway_route_mode(build_system_route_for_env(&env));
                lindo_ech::notify_network_changed();
            }
            #[cfg(target_os = "macos")]
            unsafe {
                lindo_macos_set_webkit_proxy(0);
            }
            if lindo_ech::current_gateway_port() > 0 {
                let seq = STOP_SEQ.fetch_add(1, Ordering::AcqRel) + 1;
                if let Ok(handle) = tokio::runtime::Handle::try_current() {
                    handle.spawn(async move {
                        tokio::time::sleep(std::time::Duration::from_millis(350)).await;
                        if STOP_SEQ.load(Ordering::Acquire) == seq
                            && !DESIRED_ECH.load(Ordering::Acquire)
                        {
                            lindo_ech::stop_gateway();
                        }
                    });
                } else {
                    lindo_ech::stop_gateway();
                }
            }
        }
    } else if cfg!(target_os = "windows") && supported {
        let target_route = if should_ech {
            GatewayRouteMode::EchDirect
        } else {
            build_system_route_for_env(&env)
        };
        if lindo_ech::current_gateway_port() == 0 {
            if let Err(e) = ensure_ca_material().and_then(|(cert, key)| {
                lindo_ech::start_gateway_with_mode(&cert, &key, 0, false, target_route.clone())
            }) {
                last_err = e;
                should_ech = false;
            }
        }
        if lindo_ech::current_gateway_port() > 0 {
            let effective_route = if should_ech {
                GatewayRouteMode::EchDirect
            } else {
                build_system_route_for_env(&env)
            };
            lindo_ech::set_gateway_route_mode(effective_route.clone());
            if had_running_gateway
                && (mode_changed || env_changed || prev_gw_route.as_ref() != Some(&effective_route))
            {
                if should_ech {
                    lindo_ech::rotate_sticky_ip();
                }
                lindo_ech::notify_network_changed();
            }
        }
    }

    let raw_status = lindo_ech::get_status_json();
    let v: Value = serde_json::from_str(&raw_status).unwrap_or(Value::Null);
    let listen_port = v.get("listenPort").and_then(|x| x.as_u64()).unwrap_or(0) as u16;
    let sticky_ip = v
        .get("stickyIp")
        .and_then(|x| x.as_str())
        .unwrap_or("")
        .to_string();
    let ech_handshake_count = v
        .get("echHandshakeCount")
        .and_then(|x| x.as_u64())
        .unwrap_or(0);
    let last_ech_accepted = v
        .get("lastEchAccepted")
        .and_then(|x| x.as_bool())
        .unwrap_or(false);
    let gw_err = v
        .get("lastError")
        .and_then(|x| x.as_str())
        .unwrap_or("");
    if last_err.is_empty() && !gw_err.is_empty() {
        last_err = gw_err.to_string();
    }

    let custom_doh_url = lindo_ech::current_custom_doh_url();
    let is_ech_active = supported
        && should_ech
        && listen_port > 0
        && matches!(
            lindo_ech::current_gateway_route_mode(),
            Some(GatewayRouteMode::EchDirect)
        );
    let subtitle = if !last_err.is_empty() && !is_ech_active && should_ech {
        format!("网关异常：{last_err}")
    } else {
        format_status_subtitle_ext(
            supported,
            mode,
            is_ech_active,
            &env,
            vpn_yielded,
            &sticky_ip,
            auto_fallback_active,
        )
    };
    let http_proxy_str = env.display_proxy();
    let diag_line = format_diag_line(
        mode,
        is_ech_active,
        listen_port,
        &sticky_ip,
        &env,
        &http_proxy_str,
        vpn_yielded,
        auto_fallback_active,
        &custom_doh_url,
        ech_handshake_count,
        last_ech_accepted,
        &last_err,
    );

    let snap = EchDesktopSnapshot {
        supported,
        active: is_ech_active,
        mode: mode.as_str().to_string(),
        listen_port,
        sticky_ip,
        proxy_or_vpn_active: env.has_proxy_or_vpn(),
        tun_active: env.tun_active,
        fake_ip_detected: env.fake_ip_detected,
        auto_fallback_active,
        custom_doh_url,
        last_error: last_err,
        http_proxy: http_proxy_str,
        route_iface: env.route_iface,
        vpn_yielded,
        ech_handshake_count,
        last_ech_accepted,
        status_subtitle: subtitle,
        diag_line,
    };
    *last_snapshot_lock().lock().unwrap() = snap.clone();
    snap
}

#[allow(clippy::too_many_arguments)]
fn format_diag_line(
    mode: EchRoutingMode,
    is_ech_active: bool,
    listen_port: u16,
    sticky_ip: &str,
    env: &NetEnv,
    http_proxy_str: &str,
    vpn_yielded: bool,
    auto_fallback: bool,
    custom_doh_url: &str,
    ech_handshake_count: u64,
    last_ech_accepted: bool,
    last_err: &str,
) -> String {
    format!(
        "mode={} active={} port={} stickyIp={} proxyOrVpn={} tun={} fakeIp={} sysProxy={} httpProxy={} iface={} yield={} fallback={} echCount={} lastEch={}{}{}",
        mode.as_str(),
        is_ech_active,
        listen_port,
        if sticky_ip.is_empty() { "pending" } else { sticky_ip },
        env.has_proxy_or_vpn(),
        env.tun_active,
        env.fake_ip_detected,
        env.sys_proxy,
        if http_proxy_str.is_empty() { "none" } else { http_proxy_str },
        if env.route_iface.is_empty() { "none" } else { env.route_iface.as_str() },
        vpn_yielded,
        auto_fallback,
        ech_handshake_count,
        last_ech_accepted,
        if custom_doh_url.is_empty() {
            String::new()
        } else {
            format!(" customDoh={custom_doh_url}")
        },
        if last_err.is_empty() {
            String::new()
        } else {
            format!(" err={last_err}")
        }
    )
}

pub fn refresh_status_snapshot(mode_pref: &str) -> EchDesktopSnapshot {
    let mode = EchRoutingMode::from_pref(mode_pref);
    let prev = last_snapshot_lock().lock().unwrap().clone();
    if prev.mode == mode.as_str() {
        // Pull fresh live counters/stickyIp/network flags from native gateway if active
        let env = detect_net_env();
        if cfg!(any(target_os = "linux", target_os = "windows")) {
            let need_reconcile = lindo_ech::current_gateway_port() == 0
                || *last_env_sig_lock().lock().unwrap() != env.signature();
            if need_reconcile {
                return reconcile_with_mode(mode);
            }
        }
        let raw_status = lindo_ech::get_status_json();
        let v: Value = serde_json::from_str(&raw_status).unwrap_or(Value::Null);
        let listen_port = v
            .get("listenPort")
            .and_then(|x| x.as_u64())
            .map(|p| p as u16)
            .unwrap_or(prev.listen_port);
        let sticky_ip = v
            .get("stickyIp")
            .and_then(|x| x.as_str())
            .unwrap_or(&prev.sticky_ip)
            .to_string();
        let ech_handshake_count = v
            .get("echHandshakeCount")
            .and_then(|x| x.as_u64())
            .unwrap_or(prev.ech_handshake_count);
        let last_ech_accepted = v
            .get("lastEchAccepted")
            .and_then(|x| x.as_bool())
            .unwrap_or(prev.last_ech_accepted);
        let gw_err = v
            .get("lastError")
            .and_then(|x| x.as_str())
            .unwrap_or("");
        let is_ech_active = prev.supported
            && listen_port > 0
            && matches!(
                lindo_ech::current_gateway_route_mode(),
                Some(GatewayRouteMode::EchDirect)
            );
        let auto_fallback =
            mode == EchRoutingMode::SmartAuto && ECH_BOOTSTRAP_FALLBACK_SYSTEM.load(Ordering::Acquire);
        let custom_doh_url = lindo_ech::current_custom_doh_url();
        let subtitle = format_status_subtitle_ext(
            prev.supported,
            mode,
            is_ech_active,
            &env,
            prev.vpn_yielded,
            &sticky_ip,
            auto_fallback,
        );
        let http_proxy_str = env.display_proxy();
        let diag_line = format_diag_line(
            mode,
            is_ech_active,
            listen_port,
            &sticky_ip,
            &env,
            &http_proxy_str,
            prev.vpn_yielded,
            auto_fallback,
            &custom_doh_url,
            ech_handshake_count,
            last_ech_accepted,
            gw_err,
        );
        let updated = EchDesktopSnapshot {
            supported: prev.supported,
            active: is_ech_active,
            mode: prev.mode,
            listen_port,
            sticky_ip,
            proxy_or_vpn_active: env.has_proxy_or_vpn(),
            tun_active: env.tun_active,
            fake_ip_detected: env.fake_ip_detected,
            auto_fallback_active: auto_fallback,
            custom_doh_url,
            last_error: gw_err.to_string(),
            http_proxy: http_proxy_str,
            route_iface: env.route_iface,
            vpn_yielded: prev.vpn_yielded,
            ech_handshake_count,
            last_ech_accepted,
            status_subtitle: subtitle,
            diag_line,
        };
        *last_snapshot_lock().lock().unwrap() = updated.clone();
        updated
    } else {
        reconcile_with_mode(mode)
    }
}

pub fn current_snapshot() -> EchDesktopSnapshot {
    last_snapshot_lock().lock().unwrap().clone()
}

pub fn rotate_sticky_ip() {
    lindo_ech::rotate_sticky_ip();
}

pub fn notify_network_route_changed() {
    lindo_ech::notify_network_changed();
}

pub fn notify_ui_ech_updated(app: &AppHandle, snap: &EchDesktopSnapshot) {
    let _ = app.emit("lindo://ech-updated", snap);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_proxy_server_variants() {
        assert_eq!(
            parse_http_proxy_addr("127.0.0.1:7890"),
            Some(SocketAddr::new(IpAddr::V4(Ipv4Addr::new(127, 0, 0, 1)), 7890))
        );
        assert_eq!(
            parse_http_proxy_addr("http://localhost:8888/"),
            Some(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 8888))
        );
        assert_eq!(
            parse_http_proxy_addr("http=127.0.0.1:7890;https=127.0.0.1:7891"),
            Some(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 7891))
        );
        assert_eq!(parse_http_proxy_addr(""), None);
    }

    #[test]
    fn test_mode_decision_matrix_matches_android() {
        let direct_env = NetEnv {
            local_ip: "192.168.1.50".to_string(),
            sys_proxy: false,
            http_proxy: None,
            tun_active: false,
            route_iface: "en0".to_string(),
            ..Default::default()
        };
        let sys_proxy_env = NetEnv {
            sys_proxy: true,
            http_proxy: parse_http_proxy_addr("127.0.0.1:7890"),
            ..direct_env.clone()
        };
        let tun_env = NetEnv {
            local_ip: "198.18.0.1".to_string(),
            tun_active: true,
            route_iface: "utun4".to_string(),
            ..direct_env.clone()
        };

        assert_eq!(
            decide_should_use_ech(EchRoutingMode::SmartAuto, &direct_env),
            (true, false)
        );
        assert_eq!(
            decide_should_use_ech(EchRoutingMode::SmartAuto, &sys_proxy_env),
            (false, false)
        );
        assert_eq!(
            decide_should_use_ech(EchRoutingMode::SmartAuto, &tun_env),
            (false, false)
        );

        assert_eq!(
            decide_should_use_ech(EchRoutingMode::EchPriority, &direct_env),
            (true, false)
        );
        assert_eq!(
            decide_should_use_ech(EchRoutingMode::EchPriority, &sys_proxy_env),
            (true, false)
        );
        assert_eq!(
            decide_should_use_ech(EchRoutingMode::EchPriority, &tun_env),
            (false, true)
        );

        assert_eq!(
            decide_should_use_ech(EchRoutingMode::SystemDefault, &direct_env),
            (false, false)
        );
        assert_eq!(
            EchRoutingMode::from_pref("smart_bypass"),
            EchRoutingMode::SmartAuto
        );
        assert_eq!(
            EchRoutingMode::from_pref("direct_only"),
            EchRoutingMode::EchPriority
        );

        // Binary SmartAuto strictly respects active system proxy and global TUN without flipping to direct ECH
        assert_eq!(
            decide_should_use_ech_with_fallback(EchRoutingMode::SmartAuto, &sys_proxy_env, true),
            (false, false)
        );
        assert_eq!(
            decide_should_use_ech_with_fallback(EchRoutingMode::SmartAuto, &tun_env, true),
            (false, false)
        );
    }

    #[test]
    fn test_status_subtitle_consistency() {
        let env = NetEnv {
            local_ip: "192.168.1.2".to_string(),
            sys_proxy: true,
            http_proxy: None,
            tun_active: false,
            route_iface: "en0".to_string(),
            ..Default::default()
        };
        assert_eq!(
            format_status_subtitle(true, EchRoutingMode::SmartAuto, false, &env, false, ""),
            "检测到代理/VPN · 已自动使用代理通道（关闭代理后自动启用直连）"
        );
        assert_eq!(
            format_status_subtitle(true, EchRoutingMode::EchPriority, true, &env, false, "104.16.132.229"),
            "已开启直连 (en0 · 固定边缘 104.16.132.229)"
        );

        let fake_ip_env = NetEnv {
            local_ip: "192.168.1.50".to_string(),
            fake_ip_detected: true,
            ..Default::default()
        };
        assert!(fake_ip_env.has_proxy_or_vpn());
        assert_eq!(
            decide_should_use_ech(EchRoutingMode::SmartAuto, &fake_ip_env),
            (false, false)
        );
        assert_eq!(
            format_status_subtitle_ext(true, EchRoutingMode::SmartAuto, false, &fake_ip_env, false, "", false),
            "检测到透明代理 (Fake-IP) · 已自动使用系统网络"
        );

        let direct_env = NetEnv {
            local_ip: "192.168.1.50".to_string(),
            ..Default::default()
        };
        assert_eq!(
            decide_effective_ech_with_bootstrap_fallback(EchRoutingMode::SmartAuto, &direct_env, false, true),
            (false, false, true)
        );
        assert_eq!(
            format_status_subtitle_ext(true, EchRoutingMode::SmartAuto, false, &direct_env, false, "", true),
            "直连探活未通 · 已自动回退至系统默认网络（透明代理/旁路由环境适用）"
        );
    }

    #[test]
    fn test_linux_tun_iface_detection_ignores_split_tunnel_wireguard() {
        assert!(is_linux_tun_iface_name("FlClash"));
        assert!(is_linux_tun_iface_name("mihomo0"));
        assert!(is_linux_tun_iface_name("tun0"));
        assert!(is_linux_tun_iface_name("singtun0"));
        assert!(!is_linux_tun_iface_name("wt0"));
        assert!(!is_linux_tun_iface_name("wlan0"));
        assert!(!is_linux_tun_iface_name("enp8s0"));
        assert!(!is_linux_tun_iface_name(""));
    }

    #[test]
    fn test_parse_proc_net_route_for_ipv4_longest_prefix_and_tun_precedence() {
        let hex_ip = |a: u8, b: u8, c: u8, d: u8| -> String {
            format!("{:08X}", u32::from_ne_bytes([a, b, c, d]))
        };
        let target = std::net::Ipv4Addr::new(104, 18, 10, 118);

        // 1. Default routes: picks lowest metric, skips blank/malformed lines and down routes
        let table_default = format!(
            "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT\n\
             \n\
             broken_line\n\
             dead0\t{exact}\t00000000\t0000\t0\t0\t1\t{mask32}\t0\t0\t0\n\
             wlan0\t00000000\t{gw}\t0003\t0\t0\t600\t00000000\t0\t0\t0\n\
             eth0\t00000000\t{gw}\t0003\t0\t0\t100\t00000000\t0\t0\t0\n",
            exact = hex_ip(104, 18, 10, 118),
            mask32 = hex_ip(255, 255, 255, 255),
            gw = hex_ip(192, 168, 1, 1),
        );
        assert_eq!(
            parse_proc_net_route_for_ipv4(&table_default, target).as_deref(),
            Some("eth0")
        );

        // 2. Split-default 0.0.0.0/1 TUN route beats 0.0.0.0/0 default route regardless of metric
        let table_split_tun = format!(
            "{table_default}\
             mihomo0\t00000000\t00000000\t0001\t0\t0\t500\t{mask1}\t0\t0\t0\n",
            mask1 = hex_ip(128, 0, 0, 0),
        );
        assert_eq!(
            parse_proc_net_route_for_ipv4(&table_split_tun, target).as_deref(),
            Some("mihomo0")
        );
        assert!(is_linux_tun_iface_name("mihomo0"));

        // 3. More-specific /16 route beats /1 split-default route
        let table_specific = format!(
            "{table_split_tun}\
             tun0\t{net16}\t00000000\t0001\t0\t0\t900\t{mask16}\t0\t0\t0\n",
            net16 = hex_ip(104, 18, 0, 0),
            mask16 = hex_ip(255, 255, 0, 0),
        );
        assert_eq!(
            parse_proc_net_route_for_ipv4(&table_specific, target).as_deref(),
            Some("tun0")
        );
    }

    #[test]
    fn test_windows_pac_socks5_and_hostname_proxy_route_building_and_signatures() {
        let pac_env = NetEnv {
            sys_proxy: true,
            pac_url: Some("http://127.0.0.1:7890/pac".to_string()),
            proxy_bypass: "localhost;<local>".to_string(),
            ..Default::default()
        };
        assert_eq!(
            build_system_route_for_env(&pac_env),
            GatewayRouteMode::SystemPassThroughSpec {
                spec: SystemProxySpec::WindowsPac {
                    pac_url: "http://127.0.0.1:7890/pac".to_string(),
                    fallback_proxy: None,
                    bypass: vec!["localhost".to_string(), "<local>".to_string()],
                }
            }
        );

        let pac_env_changed = NetEnv {
            pac_url: Some("http://127.0.0.1:7891/pac".to_string()),
            ..pac_env.clone()
        };
        assert_ne!(pac_env.signature(), pac_env_changed.signature());

        let socks_env = NetEnv {
            sys_proxy: true,
            upstream_proxy: parse_upstream_proxy("socks=127.0.0.1:1080"),
            raw_proxy_server: "socks=127.0.0.1:1080".to_string(),
            ..Default::default()
        };
        assert_eq!(
            build_system_route_for_env(&socks_env),
            GatewayRouteMode::SystemPassThroughSpec {
                spec: SystemProxySpec::Proxy {
                    proxy: UpstreamProxy::socks5("127.0.0.1", 1080),
                    bypass: Vec::new(),
                }
            }
        );

        let hostname_env = NetEnv {
            sys_proxy: true,
            upstream_proxy: parse_upstream_proxy("proxy.corp.local:8080"),
            raw_proxy_server: "proxy.corp.local:8080".to_string(),
            ..Default::default()
        };
        assert_eq!(
            build_system_route_for_env(&hostname_env),
            GatewayRouteMode::SystemPassThroughSpec {
                spec: SystemProxySpec::Proxy {
                    proxy: UpstreamProxy::http("proxy.corp.local", 8080),
                    bypass: Vec::new(),
                }
            }
        );

        let pac_with_fallback = NetEnv {
            sys_proxy: true,
            pac_url: Some("http://127.0.0.1:7890/pac".to_string()),
            upstream_proxy: parse_upstream_proxy("127.0.0.1:7890"),
            proxy_bypass: "localhost;<local>".to_string(),
            ..Default::default()
        };
        assert_eq!(
            build_system_route_for_env(&pac_with_fallback),
            GatewayRouteMode::SystemPassThroughSpec {
                spec: SystemProxySpec::WindowsPac {
                    pac_url: "http://127.0.0.1:7890/pac".to_string(),
                    fallback_proxy: Some(UpstreamProxy::http("127.0.0.1", 7890)),
                    bypass: vec!["localhost".to_string(), "<local>".to_string()],
                }
            }
        );

        let broken_proxy_env = NetEnv {
            sys_proxy: true,
            raw_proxy_server: "ftp://alice:s3cr3t@unsupported.proxy:21".to_string(),
            ..Default::default()
        };
        let shown = broken_proxy_env.display_proxy();
        assert!(shown.contains("ftp://***@unsupported.proxy:21"));
        assert!(!shown.contains("s3cr3t"));
        assert!(!shown.contains("alice"));
        match build_system_route_for_env(&broken_proxy_env) {
            GatewayRouteMode::SystemPassThroughSpec {
                spec: SystemProxySpec::Unresolvable(msg),
            } => {
                assert!(msg.contains("ftp://***@unsupported.proxy:21"));
                assert!(!msg.contains("s3cr3t"));
                assert!(!msg.contains("alice"));
            }
            other => panic!("expected Unresolvable route, got {other:?}"),
        }
    }
}
