use crate::legacy;
use lindo_ech::proxy::{
    parse_proxy_bypass_list, parse_upstream_proxy, redact_proxy_string, GatewayRouteMode,
    SystemProxySpec, UpstreamProxy,
};
#[cfg(not(any(target_os = "macos", target_os = "ios")))]
use lindo_ech::proxy::UpstreamProxyScheme;
use crate::host::CoreHostHandle;
use serde::{Deserialize, Serialize};
use serde_json::Value;
#[cfg(any(target_os = "macos", target_os = "ios"))]
use std::ffi::c_char;
use std::fs;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, ToSocketAddrs, UdpSocket};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use crate::sync::SafeMutex as Mutex;
use std::sync::{Condvar, OnceLock};
use std::time::{Duration, Instant};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EchRoutingMode {
    SmartAuto,
    ForceDirect,
    SystemDefault,
}

impl EchRoutingMode {
    pub fn as_str(&self) -> &'static str {
        match self {
            EchRoutingMode::SmartAuto => "smart_auto",
            EchRoutingMode::ForceDirect => "ech_force_direct",
            EchRoutingMode::SystemDefault => "system_default",
        }
    }

    pub fn from_pref(raw: &str) -> Self {
        match crate::net::ech_routing::parse_ech_routing_mode(raw) {
            "system_default" => EchRoutingMode::SystemDefault,
            "ech_force_direct" => EchRoutingMode::ForceDirect,
            _ => EchRoutingMode::SmartAuto,
        }
    }
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct EchDesktopSnapshot {
    pub supported: bool,
    pub active: bool,
    pub mode: String,
    pub listen_port: u16,
    pub sticky_ip: String,
    pub proxy_or_vpn_active: bool,
    pub tun_active: bool,
    pub upstream_fake_ip: bool,
    pub http_proxy: String,
    pub route_iface: String,
    pub vpn_yielded: bool,
    pub last_bind_errno: i32,
    pub ech_handshake_count: u64,
    pub last_ech_accepted: bool,
    pub status_subtitle: String,
    pub diag_line: String,
}

/// Parse a host-managed ECH snapshot JSON payload from either full `EchDesktopSnapshot`
/// or the compact mobile snapshot emitted by Android `EchGatewayManager` / HarmonyOS `EchGatewayBridge`.
pub fn parse_host_managed_ech_snapshot(value: &Value) -> Result<EchDesktopSnapshot, String> {
    if !value.is_object() {
        return Err("host ech snapshot must be a JSON object".to_string());
    }
    let mut snap: EchDesktopSnapshot = serde_json::from_value(value.clone())
        .map_err(|e| format!("invalid ech snapshot: {e}"))?;
    if value.get("supported").is_none() {
        snap.supported = true;
    }
    if snap.mode.trim().is_empty() {
        snap.mode = EchRoutingMode::SmartAuto.as_str().to_string();
    }
    if value.get("proxyOrVpnActive").is_none() {
        let sys_proxy = value
            .get("systemProxyDetected")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let vpn_active = value
            .get("vpnActive")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        snap.proxy_or_vpn_active = sys_proxy || vpn_active;
    }
    if value.get("tunActive").is_none() {
        let vpn_active = value
            .get("vpnActive")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let bypass_req = value
            .get("bypassVpnRequested")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let sys_proxy = value
            .get("systemProxyDetected")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        snap.tun_active = vpn_active || (sys_proxy && bypass_req);
    }
    if value.get("upstreamFakeIp").is_none() {
        snap.upstream_fake_ip = value
            .get("upstreamFakeIpDetected")
            .and_then(Value::as_bool)
            .unwrap_or(false);
    }
    if snap.route_iface.is_empty() {
        if let Some(iface) = value.get("physicalIface").and_then(Value::as_str) {
            snap.route_iface = iface.to_string();
        }
    }
    if value.get("vpnYielded").is_none() {
        snap.vpn_yielded = value
            .get("vpnLockdownYielded")
            .and_then(Value::as_bool)
            .unwrap_or(false);
    }
    if snap.diag_line.is_empty() {
        let last_err = value
            .get("lastError")
            .and_then(Value::as_str)
            .unwrap_or_default();
        snap.diag_line = format!(
            "mode={} active={} port={} stickyIp={} proxyOrVpn={} tun={} upstreamFakeIp={} yield={} echCount={} lastEch={}{}",
            snap.mode,
            snap.active,
            snap.listen_port,
            if snap.sticky_ip.is_empty() { "pending" } else { snap.sticky_ip.as_str() },
            snap.proxy_or_vpn_active,
            snap.tun_active,
            snap.upstream_fake_ip,
            snap.vpn_yielded,
            snap.ech_handshake_count,
            snap.last_ech_accepted,
            if last_err.is_empty() { String::new() } else { format!(" err={last_err}") }
        );
    }
    Ok(snap)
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
    pub route_iface: String,
    pub phys_if_index: u32,
    pub phys_iface: String,
    pub ipv4_unavailable: bool,
    pub upstream_fake_ip: bool,
    dns_configuration: String,
    network_identity: String,
}

impl NetEnv {
    /// Change-detection signature (reconcile `env_changed`, `refresh_status_snapshot`,
    /// `windows_route_change_pending`, Fake-IP probe reset).
    /// On Windows/Linux `network_identity` comes from the neighbour table (`GetIpNetEntry2` /
    /// `/proc/net/arp`), which ages out every few minutes. Counting that churn as a network change
    /// aborted in-flight tunnels (including Turnstile) whenever the routing status was refreshed, so
    /// there it matches the watcher's `route_watch_signature()`. The identity still keys network memory.
    /// macOS reports a stable NWPath identity and keeps it in the signature.
    pub fn signature(&self) -> String {
        if cfg!(target_os = "macos") {
            format!("{}|{}", self.route_watch_signature(), self.network_identity)
        } else {
            self.route_watch_signature()
        }
    }

    /// Stable routing-change signature used by the background network watcher.
    /// Excludes volatile ARP-table `network_identity` (on Windows `GetIpNetEntry2` ages out every
    /// 5–15 minutes and flips `Some <-> None`, which previously triggered phantom `NET/NetworkChanged`
    /// storms, double `sticky_ip` blacklisting, and `/about` reloads with zero real route change).
    pub fn route_watch_signature(&self) -> String {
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
            self.local_ip,
            self.route_iface,
            self.dns_configuration
        )
    }

    pub fn has_proxy_or_vpn(&self) -> bool {
        self.sys_proxy || self.tun_active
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

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum DnsClassification {
    FakeIp,
    Public,
    Unknown,
}

fn classify_system_dns(addresses: &[IpAddr]) -> DnsClassification {
    let as_strings: Vec<String> = addresses.iter().map(ToString::to_string).collect();
    match crate::net::verify_coordinator::classify_system_dns_addresses(&as_strings) {
        "FAKE_IP" => DnsClassification::FakeIp,
        "PUBLIC" => DnsClassification::Public,
        _ => DnsClassification::Unknown,
    }
}

#[derive(Default)]
struct FakeIpProbe {
    signature: String,
    generation: u64,
    detected: bool,
    consecutive_public: u8,
    resolved_at: Option<Instant>,
    in_flight: bool,
    waited_for_startup: bool,
    memory_key: Option<String>,
    provisional: bool,
    confirmed: bool,
}

impl FakeIpProbe {
    fn use_system(&self) -> bool {
        self.detected || self.provisional
    }

    fn record(&mut self, result: DnsClassification) {
        if result != DnsClassification::Unknown {
            self.confirmed = true;
            self.provisional = false;
        }
        match result {
            DnsClassification::FakeIp => {
                self.detected = true;
                self.consecutive_public = 0;
            }
            DnsClassification::Unknown => self.consecutive_public = 0,
            DnsClassification::Public if self.detected => {
                self.consecutive_public += 1;
                if self.consecutive_public >= 2 {
                    self.detected = false;
                    self.consecutive_public = 0;
                }
            }
            DnsClassification::Public => {}
        }
        self.resolved_at = Some(Instant::now());
    }

    fn reset(&mut self, signature: String) {
        *self = Self { signature, generation: self.generation.wrapping_add(1), ..Self::default() };
    }
}

const DNS_PROBE_TTL: Duration = Duration::from_secs(15);
const DNS_STARTUP_WAIT: Duration = Duration::from_millis(250);
const CO_ROUTE_VERIFY_WAIT: Duration = Duration::from_millis(2800);
static SYSTEM_DNS_PROBE: OnceLock<(Mutex<FakeIpProbe>, Condvar)> = OnceLock::new();

#[derive(Default)]
struct CoRouteProbeCache {
    signature: String,
    generation: u64,
    in_flight: bool,
    applied: bool,
    healed: Option<bool>,
    same_colo_dual_stack: bool,
    cross_route_split: bool,
    dual_stack_escalated: bool,
}

impl CoRouteProbeCache {
    fn reset(&mut self, signature: String) {
        *self = Self {
            signature,
            generation: self.generation.wrapping_add(1),
            in_flight: false,
            applied: false,
            healed: None,
            same_colo_dual_stack: false,
            cross_route_split: false,
            dual_stack_escalated: false,
        };
    }

    fn record_summary(
        &mut self,
        summary: &lindo_ech::net_probe::PathProbeSummary,
        escalated_dual_stack: bool,
        can_attach_gateway: bool,
    ) -> bool {
        if !summary.forum_ok {
            // Total proxy/network timeout: inconclusive; never poison `healed` or escalation budget.
            return false;
        }
        let healed_effective = can_attach_gateway && summary.co_route_healed;
        self.same_colo_dual_stack = summary.same_colo_dual_stack && !healed_effective;
        self.cross_route_split = summary.forum_ok
            && summary.challenge_ok
            && !summary.dual_stack_mismatch
            && summary.egress_ip_match == Some(false)
            && !healed_effective;
        if !can_attach_gateway {
            return true;
        }
        self.healed = Some(summary.co_route_healed);
        if escalated_dual_stack && (summary.challenge_ok || summary.co_route_healed) {
            self.dual_stack_escalated = true;
        }
        true
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct VerifyLoopEgressReport {
    pub newly_healed_co_route: bool,
    pub dual_stack_split: bool,
    pub cross_route_split: bool,
}

static SYSTEM_CO_ROUTE_PROBE: OnceLock<(Mutex<CoRouteProbeCache>, Condvar)> = OnceLock::new();

fn co_route_probe_lock() -> &'static (Mutex<CoRouteProbeCache>, Condvar) {
    SYSTEM_CO_ROUTE_PROBE.get_or_init(|| (Mutex::default(), Condvar::new()))
}

fn system_proxy_spec_for_env(env: &NetEnv) -> SystemProxySpec {
    match build_system_route_for_env(env) {
        GatewayRouteMode::SystemPassThroughSpec { spec } => spec,
        GatewayRouteMode::SystemPassThrough {
            http_proxy: Some(addr),
        } => SystemProxySpec::Proxy {
            proxy: UpstreamProxy::from_socket_addr(addr),
            bypass: parse_proxy_bypass_list(&env.proxy_bypass),
        },
        _ => SystemProxySpec::Direct,
    }
}

fn windows_gateway_unpinned() -> bool {
    #[cfg(target_os = "windows")]
    {
        windows_webview_gateway_port() == Some(0)
    }
    #[cfg(not(target_os = "windows"))]
    {
        false
    }
}

fn spawn_background_co_route_probe(
    target_sig: String,
    probe_gen: u64,
    spec: SystemProxySpec,
    listen_port: u16,
) {
    let _ = std::thread::Builder::new()
        .name("lindo-coroute-probe".into())
        .spawn(move || {
            let summary = lindo_ech::probe_system_co_route_only_blocking(spec, listen_port)
                .unwrap_or_default();
            let healed = summary.co_route_healed;
            let cur_mode = EchRoutingMode::from_pref(&last_snapshot_lock().lock().unwrap().mode);
            let should_apply_runtime = healed
                && !HOST_MANAGED_ECH.load(Ordering::Acquire)
                && !DESIRED_ECH.load(Ordering::Acquire)
                && cur_mode == EchRoutingMode::SmartAuto
                && !windows_gateway_unpinned()
                && !lindo_ech::is_challenge_co_route_circuit_broken();
            let mut need_reconcile = false;
            {
                let (lock, cvar) = co_route_probe_lock();
                let mut cache = lock.lock().unwrap();
                if cache.generation == probe_gen && cache.signature == target_sig {
                    let conclusive = cache.record_summary(
                        &summary,
                        false,
                        !windows_gateway_unpinned(),
                    );
                    if should_apply_runtime {
                        lindo_ech::set_challenge_co_route_via_forum(true);
                        need_reconcile = true;
                    } else {
                        cache.applied = conclusive && cache.healed.is_some();
                        cache.in_flight = false;
                        cvar.notify_all();
                    }
                } else {
                    cvar.notify_all();
                }
            }
            if !need_reconcile {
                return;
            }
            crate::bridge::record_native_diag_ring(
                "INFO",
                "NET",
                "CoRoute",
                "检测到代理分流，已自动对齐 challenges.cloudflare.com 与论坛同一代理出口",
                None,
            );
            let _ = reconcile_with_mode(cur_mode);
            let (lock, cvar) = co_route_probe_lock();
            let mut cache = lock.lock().unwrap();
            if cache.generation == probe_gen && cache.signature == target_sig {
                cache.applied = true;
                cache.in_flight = false;
            }
            cvar.notify_all();
        });
}

/// Ensures the self-verifying challenge co-route check has settled before opening a verification
/// or login navigation on a proxied `smart_auto` route. Returns immediately in 0ms once cached &
/// applied for the active network signature or when `ech_force_direct` / `system_default` / unproxied.
pub async fn ensure_co_route_ready_before_verify(app: &CoreHostHandle) {
    ensure_co_route_ready_before_verify_with_loop_hint(app, false).await;
}

pub async fn ensure_co_route_ready_before_verify_with_loop_hint(
    _app: &CoreHostHandle,
    verify_loop_detected: bool,
) {
    if HOST_MANAGED_ECH.load(Ordering::Acquire)
        || !is_platform_supported()
        || DESIRED_ECH.load(Ordering::Acquire)
        || windows_gateway_unpinned()
        || lindo_ech::is_challenge_co_route_circuit_broken()
    {
        return;
    }
    let snap = current_snapshot();
    let mode = EchRoutingMode::from_pref(&snap.mode);
    if mode != EchRoutingMode::SmartAuto
        || snap.active
        || !(snap.proxy_or_vpn_active || snap.upstream_fake_ip)
    {
        return;
    }
    {
        let expected_sig = last_env_sig_lock().lock().unwrap().clone();
        let (lock, _) = co_route_probe_lock();
        let cache = lock.lock().unwrap();
        let needs_dual_stack_escalation = verify_loop_detected
            && cache.healed == Some(false)
            && cache.same_colo_dual_stack
            && !cache.dual_stack_escalated;
        if !expected_sig.is_empty()
            && cache.signature == expected_sig
            && cache.healed.is_some()
            && cache.applied
            && !needs_dual_stack_escalation
        {
            return;
        }
    }
    let _ = tokio::task::spawn_blocking(move || {
        let mut env = detect_net_env();
        env.upstream_fake_ip = system_fake_ip(mode, &env, false);
        if !(env.has_proxy_or_vpn() || env.upstream_fake_ip) {
            return;
        }
        let sig = env.signature();
        let mut cached_reconcile_gen: Option<u64> = None;
        let to_spawn = {
            let (lock, cvar) = co_route_probe_lock();
            let mut cache = lock.lock().unwrap();
            if cache.signature != sig {
                cache.reset(sig.clone());
                lindo_ech::reset_challenge_co_route_circuit_breaker();
            }
            if cache.in_flight {
                let gen = cache.generation;
                let Ok((waited, wait_res)) = cvar.wait_timeout_while(
                    cache,
                    CO_ROUTE_VERIFY_WAIT,
                    |c| c.generation == gen && (c.in_flight || (c.healed == Some(true) && !c.applied)),
                ) else {
                    return;
                };
                if wait_res.timed_out() || waited.in_flight {
                    return;
                }
                cache = waited;
            }
            let needs_dual_stack_escalation = verify_loop_detected
                && cache.healed == Some(false)
                && cache.same_colo_dual_stack
                && !cache.dual_stack_escalated;
            if cache.healed.is_some() && cache.applied && !needs_dual_stack_escalation {
                return;
            }
            if !needs_dual_stack_escalation {
                if let Some(already) = cache.healed {
                    let should_apply_cached = already
                        && !DESIRED_ECH.load(Ordering::Acquire)
                        && !lindo_ech::is_challenge_co_route_circuit_broken();
                    if should_apply_cached {
                        lindo_ech::set_challenge_co_route_via_forum(true);
                        cache.in_flight = true;
                        cached_reconcile_gen = Some(cache.generation);
                    } else {
                        cache.applied = true;
                        cvar.notify_all();
                    }
                    None
                } else {
                    cache.in_flight = true;
                    Some((
                        cache.generation,
                        system_proxy_spec_for_env(&env),
                        lindo_ech::current_gateway_port(),
                        verify_loop_detected,
                    ))
                }
            } else {
                cache.in_flight = true;
                cache.applied = false;
                Some((
                    cache.generation,
                    system_proxy_spec_for_env(&env),
                    lindo_ech::current_gateway_port(),
                    true,
                ))
            }
        };
        if let Some(reconcile_gen) = cached_reconcile_gen {
            let _ = reconcile_with_mode(mode);
            let (lock, cvar) = co_route_probe_lock();
            let mut cache = lock.lock().unwrap();
            if cache.generation == reconcile_gen && cache.signature == sig {
                cache.applied = true;
                cache.in_flight = false;
            }
            cvar.notify_all();
        } else if let Some((probe_gen, spec, listen_port, escalate_dual_stack)) = to_spawn {
            let summary = lindo_ech::probe_system_co_route_with_options_blocking(
                spec,
                listen_port,
                escalate_dual_stack,
            )
            .unwrap_or_default();
            let healed = summary.co_route_healed;
            let should_apply_runtime = healed
                && !DESIRED_ECH.load(Ordering::Acquire)
                && EchRoutingMode::from_pref(&last_snapshot_lock().lock().unwrap().mode)
                    == EchRoutingMode::SmartAuto
                && !lindo_ech::is_challenge_co_route_circuit_broken();
            let mut need_reconcile = false;
            {
                let (lock, cvar) = co_route_probe_lock();
                let mut cache = lock.lock().unwrap();
                if cache.generation == probe_gen && cache.signature == sig {
                    let conclusive = cache.record_summary(&summary, escalate_dual_stack, true);
                    if should_apply_runtime {
                        lindo_ech::set_challenge_co_route_via_forum(true);
                        need_reconcile = true;
                    } else {
                        cache.applied = conclusive && cache.healed.is_some();
                        cache.in_flight = false;
                        cvar.notify_all();
                    }
                } else {
                    cvar.notify_all();
                }
            }
            if need_reconcile {
                crate::bridge::record_native_diag_ring(
                    "INFO",
                    "NET",
                    "CoRoute",
                    if escalate_dual_stack && summary.same_colo_dual_stack {
                        "检测到同节点双栈重复验证，已将 challenges.cloudflare.com 对齐至论坛同一代理出口"
                    } else {
                        "验证前检测到代理分流，已自动对齐 challenges.cloudflare.com 与论坛同一代理出口"
                    },
                    None,
                );
                let _ = reconcile_with_mode(mode);
                let (lock, cvar) = co_route_probe_lock();
                let mut cache = lock.lock().unwrap();
                if cache.generation == probe_gen && cache.signature == sig {
                    cache.applied = true;
                    cache.in_flight = false;
                }
                cvar.notify_all();
            }
        }
    })
    .await;
}

/// Lazily escalates co-routing (or inspects split family) when an active verification window
/// encounters a real challenge loop (`ChallengeLoop`) on a proxied `smart_auto` route.
///
/// - Never runs on healthy sessions (zero background or startup overhead).
/// - Attempts `CONNECT linux.do:443` co-route escalation at most ONCE per network signature for
///   `same_colo_dual_stack` routes; if 3-way `/cdn-cgi/trace` confirms unified IPv4 egress,
///   enables the passthrough gateway and returns `newly_healed_co_route = true` so the caller
///   reloads the verification window once in-place.
/// - When SNI sniffing or unpinned gateway prevents client-side unification, returns
///   `dual_stack_split` / `cross_route_split` so UI surfaces accurate actionable guidance.
pub async fn escalate_or_inspect_verify_loop_egress() -> VerifyLoopEgressReport {
    if HOST_MANAGED_ECH.load(Ordering::Acquire) || DESIRED_ECH.load(Ordering::Acquire) {
        return VerifyLoopEgressReport::default();
    }
    let snap = current_snapshot();
    let mode = EchRoutingMode::from_pref(&snap.mode);
    if snap.active || !(snap.proxy_or_vpn_active || snap.upstream_fake_ip) {
        return VerifyLoopEgressReport::default();
    }
    tokio::task::spawn_blocking(move || {
        let mut env = detect_net_env();
        env.upstream_fake_ip = system_fake_ip(mode, &env, false);
        if !(env.has_proxy_or_vpn() || env.upstream_fake_ip) {
            return VerifyLoopEgressReport::default();
        }
        let sig = env.signature();
        let can_attach_gateway = is_platform_supported()
            && mode == EchRoutingMode::SmartAuto
            && !windows_gateway_unpinned()
            && !lindo_ech::is_challenge_co_route_circuit_broken();
        let to_probe = {
            let (lock, cvar) = co_route_probe_lock();
            let mut cache = lock.lock().unwrap();
            if cache.signature != sig {
                cache.reset(sig.clone());
                lindo_ech::reset_challenge_co_route_circuit_breaker();
            }
            if cache.in_flight {
                let gen = cache.generation;
                let Ok((waited, wait_res)) = cvar.wait_timeout_while(
                    cache,
                    CO_ROUTE_VERIFY_WAIT,
                    |c| c.generation == gen && c.in_flight,
                ) else {
                    return VerifyLoopEgressReport::default();
                };
                if wait_res.timed_out() || waited.in_flight {
                    return VerifyLoopEgressReport::default();
                }
                cache = waited;
            }
            if cache.healed == Some(true) {
                return VerifyLoopEgressReport::default();
            }
            if !can_attach_gateway && (cache.same_colo_dual_stack || cache.cross_route_split) {
                return VerifyLoopEgressReport {
                    newly_healed_co_route: false,
                    dual_stack_split: cache.same_colo_dual_stack,
                    cross_route_split: cache.cross_route_split,
                };
            }
            if cache.healed == Some(false)
                && (cache.dual_stack_escalated || !cache.same_colo_dual_stack || !can_attach_gateway)
            {
                return VerifyLoopEgressReport {
                    newly_healed_co_route: false,
                    dual_stack_split: cache.same_colo_dual_stack,
                    cross_route_split: cache.cross_route_split,
                };
            }
            cache.in_flight = true;
            if can_attach_gateway {
                cache.applied = false;
            }
            (
                cache.generation,
                system_proxy_spec_for_env(&env),
                lindo_ech::current_gateway_port(),
            )
        };
        let (probe_gen, spec, listen_port) = to_probe;
        let summary = if can_attach_gateway {
            lindo_ech::probe_system_co_route_with_options_blocking(spec, listen_port, true)
                .unwrap_or_default()
        } else {
            lindo_ech::probe_system_egress_readonly_blocking(spec, listen_port)
                .unwrap_or_default()
        };
        let cur_mode = EchRoutingMode::from_pref(&last_snapshot_lock().lock().unwrap().mode);
        let healed = can_attach_gateway && summary.co_route_healed;
        let should_apply_runtime = healed
            && !HOST_MANAGED_ECH.load(Ordering::Acquire)
            && !DESIRED_ECH.load(Ordering::Acquire)
            && cur_mode == EchRoutingMode::SmartAuto
            && !lindo_ech::is_challenge_co_route_circuit_broken();
        let dual_stack_split = summary.forum_ok
            && summary.challenge_ok
            && summary.dual_stack_mismatch
            && !should_apply_runtime;
        let cross_route_split = summary.forum_ok
            && summary.challenge_ok
            && !summary.dual_stack_mismatch
            && summary.egress_ip_match == Some(false)
            && !should_apply_runtime;
        let mut need_reconcile = false;
        {
            let (lock, cvar) = co_route_probe_lock();
            let mut cache = lock.lock().unwrap();
            if cache.generation == probe_gen && cache.signature == sig {
                let conclusive =
                    cache.record_summary(&summary, can_attach_gateway, can_attach_gateway);
                if should_apply_runtime {
                    lindo_ech::set_challenge_co_route_via_forum(true);
                    need_reconcile = true;
                } else {
                    if can_attach_gateway {
                        cache.applied = conclusive && cache.healed.is_some();
                    }
                    cache.in_flight = false;
                    cvar.notify_all();
                }
            } else {
                cvar.notify_all();
            }
        }
        if need_reconcile {
            let _ = reconcile_with_mode(cur_mode);
            let (lock, cvar) = co_route_probe_lock();
            let mut cache = lock.lock().unwrap();
            if cache.generation == probe_gen && cache.signature == sig {
                cache.applied = true;
                cache.in_flight = false;
            }
            cvar.notify_all();
            return VerifyLoopEgressReport {
                newly_healed_co_route: true,
                dual_stack_split: false,
                cross_route_split: false,
            };
        }
        VerifyLoopEgressReport {
            newly_healed_co_route: false,
            dual_stack_split,
            cross_route_split,
        }
    })
    .await
    .unwrap_or_default()
}

/// Cross-platform privacy-safe `/cdn-cgi/trace` egress split diagnostic for mobile/host-managed
/// WebViews (Android `WebView` & HarmonyOS `ArkWeb`) when an active verification modal enters a
/// challenge loop (`challengeLooping == true`). Never stores or returns raw IP addresses.
pub fn diagnose_verify_loop_egress_for_host(
    has_sys_proxy: bool,
    proxy_host: Option<&str>,
    proxy_port: Option<u16>,
) -> Value {
    let parsed_proxy = match (
        proxy_host.map(str::trim).filter(|s| !s.is_empty()),
        proxy_port.filter(|&p| p > 0),
    ) {
        (Some(host), Some(port)) => {
            if host.contains("://")
                || host.contains('/')
                || host.contains('?')
                || host.contains('#')
                || (host.starts_with('[') != host.ends_with(']'))
            {
                None
            } else {
                let raw = if host.contains(':') && !host.starts_with('[') {
                    format!("[{host}]:{port}")
                } else {
                    format!("{host}:{port}")
                };
                lindo_ech::proxy::parse_upstream_proxy(&raw)
            }
        }
        _ => None,
    };
    let spec = match parsed_proxy {
        Some(proxy) => SystemProxySpec::Proxy {
            proxy,
            bypass: Vec::new(),
        },
        None if has_sys_proxy => {
            // Fail-closed: an active system HTTP proxy whose endpoint could not be parsed (e.g.
            // PAC-only or authenticated proxy) MUST NOT fall back to `Direct`, which would probe
            // the raw unproxied socket and produce an inaccurate split diagnosis.
            return serde_json::json!({
                "skipped": true,
                "reason": "unresolvable_system_proxy",
                "forumOk": false,
                "challengeOk": false,
                "dualStackSplit": false,
                "crossRouteSplit": false,
                "sameColoDualStack": false,
                "hintZh": Value::Null,
            });
        }
        None => SystemProxySpec::Direct,
    };
    let summary = lindo_ech::probe_system_egress_readonly_blocking(
        spec,
        lindo_ech::current_gateway_port(),
    )
    .unwrap_or_default();
    let dual_stack_split =
        summary.forum_ok && summary.challenge_ok && summary.dual_stack_mismatch;
    let cross_route_split = summary.forum_ok
        && summary.challenge_ok
        && !summary.dual_stack_mismatch
        && summary.egress_ip_match == Some(false);
    let hint_zh = crate::domains::verify_routing::describe_verify_loop_egress_issue(
        dual_stack_split,
        cross_route_split,
    );
    serde_json::json!({
        "forumOk": summary.forum_ok,
        "challengeOk": summary.challenge_ok,
        "dualStackSplit": dual_stack_split,
        "crossRouteSplit": cross_route_split,
        "sameColoDualStack": summary.same_colo_dual_stack,
        "forumColo": summary.forum_colo,
        "challengeColo": summary.challenge_colo,
        "hintZh": hint_zh,
    })
}

fn history() -> &'static Mutex<crate::network_memory::History> {
    static HISTORY: OnceLock<Mutex<crate::network_memory::History>> = OnceLock::new();
    HISTORY.get_or_init(|| Mutex::new(crate::network_memory::History::load(
        legacy::lindo_home_dir().join("routing-history-v1.json"), crate::network_memory::now())))
}

pub fn clear_network_memory() -> Result<(), String> {
    let (state, _) = SYSTEM_DNS_PROBE.get_or_init(|| (Mutex::default(), Condvar::new()));
    let mut probe = state.lock().unwrap();
    history().lock().unwrap().clear().map_err(|_| "网络记忆清除失败".to_owned())?;
    probe.memory_key = None;
    probe.provisional = false;
    drop(probe);
    {
        let (co_lock, co_cvar) = co_route_probe_lock();
        let mut co = co_lock.lock().unwrap();
        co.reset(String::new());
        co_cvar.notify_all();
    }
    lindo_ech::reset_challenge_co_route_circuit_breaker();
    lindo_ech::set_challenge_co_route_via_forum(false);
    crate::bridge::notify_system_dns_changed();
    Ok(())
}

pub fn route_ticket() -> Option<(u64, bool)> {
    let probe = SYSTEM_DNS_PROBE.get()?.0.lock().ok()?;
    probe.memory_key.as_ref()?;
    let snapshot = current_snapshot();
    if snapshot.mode != "smart_auto" || snapshot.proxy_or_vpn_active ||
        snapshot.upstream_fake_ip != probe.use_system() { return None; }
    Some((probe.generation, snapshot.active))
}

pub fn record_route_success(ticket: Option<(u64, bool)>) {
    let Some((generation, ech)) = ticket else { return };
    let Some((state, _)) = SYSTEM_DNS_PROBE.get() else { return };
    let probe = state.lock().unwrap();
    if probe.generation == generation && probe.confirmed && probe.detected != ech {
        if let Some(key) = &probe.memory_key {
            history().lock().unwrap().success(key, ech, crate::network_memory::now());
        }
    }
}

fn system_fake_ip(mode: EchRoutingMode, env: &NetEnv, wait_for_initial: bool) -> bool {
    let (state, settled) = SYSTEM_DNS_PROBE.get_or_init(|| (Mutex::default(), Condvar::new()));
    let mut probe = state.lock().unwrap();
    if mode != EchRoutingMode::SmartAuto || env.has_proxy_or_vpn() || env.ipv4_unavailable {
        if !probe.signature.is_empty() {
            probe.reset(String::new());
            settled.notify_all();
        }
        return false;
    }
    let signature = env.signature();
    if probe.signature != signature {
        probe.reset(signature.clone());
    }
    // The neighbour-table identity is no longer part of the Windows/Linux signature, so it can
    // appear (entry re-learned) or change (different router, same subnet/DNS) without a reset.
    // Re-key network memory whenever a non-empty identity yields a different key; an identity that
    // merely aged out (empty) keeps the current key.
    if !env.network_identity.is_empty() && !env.dns_configuration.is_empty() {
        let memory = history().lock().unwrap();
        let key = memory.key(&format!("{}|{}|{}", env.network_identity, env.route_iface, env.dns_configuration));
        if probe.memory_key.as_deref() != Some(key.as_str()) {
            // A late key never overrides a probe that already confirmed the DNS classification.
            probe.provisional = !probe.confirmed && memory.hint(&key, crate::network_memory::now());
            probe.memory_key = Some(key);
        }
    }
    if probe.provisional {
        probe.provisional = probe.memory_key.as_ref().is_some_and(|key|
            history().lock().unwrap().hint(key, crate::network_memory::now()));
    }
    let generation = probe.generation;
    if !probe.in_flight && probe.resolved_at.is_none_or(|at| at.elapsed() >= DNS_PROBE_TTL) {
        probe.in_flight = true;
        let worker = std::thread::Builder::new().name("lindo-system-dns".into()).spawn(move || {
            let addresses = ("linux.do", 443).to_socket_addrs()
                .map(|answers| answers.map(|address| address.ip()).collect::<Vec<_>>())
                .unwrap_or_default();
            let result = classify_system_dns(&addresses);
            let current_signature = detect_net_env().signature();
            let mut probe = state.lock().unwrap();
            if generation != probe.generation { return; }
            probe.in_flight = false;
            if current_signature != signature {
                settled.notify_all();
                return;
            }
            let was_detected = probe.use_system();
            probe.record(result);
            if result != DnsClassification::Unknown && probe.consecutive_public == 0 {
                if let Some(key) = &probe.memory_key {
                    history().lock().unwrap().record(key, probe.detected, crate::network_memory::now());
                }
            }
            settled.notify_all();
            if was_detected != probe.use_system() {
                crate::bridge::notify_system_dns_changed();
            }
        });
        if worker.is_err() {
            probe.in_flight = false;
            probe.record(DnsClassification::Unknown);
        }
    }
    if wait_for_initial && !probe.waited_for_startup && probe.resolved_at.is_none() && probe.in_flight {
        probe.waited_for_startup = true;
        (probe, _) = settled.wait_timeout_while(probe, DNS_STARTUP_WAIT, |probe| {
            probe.generation == generation && probe.in_flight
        }).unwrap();
    }
    probe.generation == generation && probe.use_system()
}

pub fn needs_dns_route_reconcile(mode: EchRoutingMode) -> bool {
    let env = detect_net_env();
    let snapshot = current_snapshot();
    snapshot.mode == mode.as_str() &&
        system_fake_ip(mode, &env, false) != snapshot.upstream_fake_ip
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
        // Match WinINET/Chromium precedence on Windows: evaluate AutoConfigURL (PAC) via
        // WinHTTP first, falling back to manual ProxyServer (with ProxyOverride bypass) if PAC fails.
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

// Single canonical C-ABI symbol `lindo_ech_verify_leaf_der` lives in `native-ech` (`lindo_ech`).
pub use lindo_ech::lindo_ech_verify_leaf_der;

#[cfg(any(target_os = "macos", target_os = "ios"))]
extern "C" {
    fn lindo_macos_supports_wk_proxy() -> i32;
    fn lindo_macos_set_webkit_proxy(port: u16);
    fn lindo_macos_detect_proxy_json(local_ip_utf8: *const c_char, buf: *mut u8, buf_len: usize);
}

static STOP_SEQ: AtomicU64 = AtomicU64::new(0);
static DESKTOP_KEEPALIVE_RETRY_GEN: AtomicU64 = AtomicU64::new(0);
static DESIRED_ECH: AtomicBool = AtomicBool::new(false);
static PROXY_TUNNEL_UNREACHABLE: AtomicBool = AtomicBool::new(false);
static LAST_ENV_SIGNATURE: OnceLock<Mutex<String>> = OnceLock::new();
static LAST_SNAPSHOT: OnceLock<Mutex<EchDesktopSnapshot>> = OnceLock::new();
static CA_MATERIAL_CACHE: OnceLock<Mutex<Option<(String, String)>>> = OnceLock::new();
static RECONCILE_LOCK: OnceLock<Mutex<()>> = OnceLock::new();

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
    crate::net::verify_coordinator::is_fake_or_tun_ipv4(ip_str)
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
pub fn detect_net_env() -> NetEnv {
    let local_ip = probe_default_route_ipv4();
    let mut env = NetEnv {
        ipv4_unavailable: local_ip.is_empty(),
        local_ip: local_ip.clone(),
        ..Default::default()
    };
    let Ok(ip_c) = std::ffi::CString::new(local_ip.as_str()) else {
        return env;
    };
    let mut buf = vec![0u8; 16384];
    unsafe {
        lindo_macos_detect_proxy_json(ip_c.as_ptr(), buf.as_mut_ptr(), buf.len());
    }
    let end = buf.iter().position(|&b| b == 0).unwrap_or(buf.len());
    if let Ok(text) = std::str::from_utf8(&buf[..end]) {
        if let Ok(v) = serde_json::from_str::<Value>(text) {
            env.sys_proxy = v.get("sysProxy").and_then(|x| x.as_bool()).unwrap_or(false);
            env.network_identity = v.get("networkIdentity").and_then(Value::as_str).unwrap_or_default().into();
            env.dns_configuration = v.get("dnsConfiguration").and_then(Value::as_str).unwrap_or_default().into();
            let proxy_raw = v.get("httpProxy").and_then(|x| x.as_str()).unwrap_or("");
            env.http_proxy = parse_http_proxy_addr(proxy_raw);
            env.upstream_proxy = parse_upstream_proxy(proxy_raw);
            env.raw_proxy_server = redact_proxy_string(proxy_raw);
            // Note: `env.pac_url` is reserved for Windows WinHTTP PAC evaluation (`SystemProxySpec::WindowsPac`).
            // On macOS, incorporate any PAC URL into `network_identity` so PAC switches invalidate cached probes
            // without constructing a `WindowsPac` route on Darwin.
            if let Some(mac_pac) = v
                .get("pacUrl")
                .and_then(|x| x.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
            {
                env.network_identity
                    .push_str(&format!("|pac={}", redact_proxy_string(mac_pac)));
            }
            env.proxy_bypass = v
                .get("proxyBypass")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .to_string();
            env.route_iface = v
                .get("routeIface")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .to_string();
            env.phys_iface = v
                .get("physIface")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .to_string();
            env.phys_if_index = v
                .get("physIfIndex")
                .and_then(|x| x.as_u64())
                .and_then(|n| u32::try_from(n).ok())
                .unwrap_or(0);
            env.tun_active = v
                .get("hasTunIface")
                .and_then(|x| x.as_bool())
                .unwrap_or(false)
                || is_fake_or_tun_ip(&env.local_ip);
        }
    }
    env
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn canonicalize_windows_dns_entries(
    global_ns: &str,
    global_dhcp_ns: &str,
    interface_entries: &[(String, String, String)],
) -> String {
    let mut parts = Vec::new();
    let g_ns = global_ns.trim();
    let g_dhcp = global_dhcp_ns.trim();
    if !g_ns.is_empty() || !g_dhcp.is_empty() {
        parts.push(format!("global:{g_ns}/{g_dhcp}"));
    }
    let mut active_ifaces: Vec<(String, &str, &str)> = interface_entries
        .iter()
        .filter_map(|(id, ns, dhcp)| {
            let ns_trim = ns.trim();
            let dhcp_trim = dhcp.trim();
            if ns_trim.is_empty() && dhcp_trim.is_empty() {
                None
            } else {
                Some((id.trim().to_ascii_lowercase(), ns_trim, dhcp_trim))
            }
        })
        .collect();
    active_ifaces.sort_by(|a, b| a.0.cmp(&b.0));
    for (id, ns, dhcp) in active_ifaces {
        parts.push(format!("{id}:{ns}/{dhcp}"));
    }
    parts.join(";")
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn is_windows_tun_adapter_metadata(if_type: u32, alias: &str, description: &str) -> bool {
    // Win32 IF_TYPE_TUNNEL = 131, IF_TYPE_PROP_VIRTUAL = 53 (Wintun / WireGuard / Sing-box / Clash TUN).
    if if_type == 131 || if_type == 53 {
        return true;
    }
    let combined = format!("{} {}", alias.to_ascii_lowercase(), description.to_ascii_lowercase());
    [
        "wintun",
        "wireguard",
        "tailscale",
        "clash",
        "mihomo",
        "sing-box",
        "singtun",
        "nekoray",
        "v2ray",
        "openvpn",
        "tap-windows",
        "utun",
        "meta",
    ]
    .iter()
    .any(|kw| combined.contains(kw))
}

#[cfg(target_os = "windows")]
struct WindowsDefaultRouteInfo {
    guid_braced: Option<String>,
    is_tun: bool,
    iface_label: String,
}

#[cfg(target_os = "windows")]
fn probe_windows_default_route_info() -> WindowsDefaultRouteInfo {
    use windows_sys::Win32::NetworkManagement::IpHelper::{
        GetBestRoute, GetIfEntry2, MIB_IF_ROW2, MIB_IPFORWARDROW,
    };

    let mut route = MIB_IPFORWARDROW::default();
    let ok_route = unsafe { GetBestRoute(u32::from_ne_bytes([104, 18, 10, 118]), 0, &mut route) == 0 };
    if !ok_route || route.dwForwardIfIndex == 0 {
        return WindowsDefaultRouteInfo {
            guid_braced: None,
            is_tun: false,
            iface_label: String::new(),
        };
    }

    let mut row: MIB_IF_ROW2 = unsafe { std::mem::zeroed() };
    row.InterfaceIndex = route.dwForwardIfIndex;
    if unsafe { GetIfEntry2(&mut row) } != 0 {
        return WindowsDefaultRouteInfo {
            guid_braced: None,
            is_tun: false,
            iface_label: String::new(),
        };
    }

    let utf16_to_string = |buf: &[u16]| -> String {
        let len = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
        String::from_utf16_lossy(&buf[..len]).trim().to_string()
    };
    let alias = utf16_to_string(&row.Alias);
    let description = utf16_to_string(&row.Description);
    let is_tun = is_windows_tun_adapter_metadata(row.Type, &alias, &description);

    let g = row.InterfaceGuid;
    let guid_braced = Some(format!(
        "{{{:08X}-{:04X}-{:04X}-{:02X}{:02X}-{:02X}{:02X}{:02X}{:02X}{:02X}{:02X}}}",
        g.data1,
        g.data2,
        g.data3,
        g.data4[0],
        g.data4[1],
        g.data4[2],
        g.data4[3],
        g.data4[4],
        g.data4[5],
        g.data4[6],
        g.data4[7],
    ));

    WindowsDefaultRouteInfo {
        guid_braced,
        is_tun,
        iface_label: if is_tun {
            "tun".to_string()
        } else {
            String::new()
        },
    }
}

#[cfg(target_os = "windows")]
fn read_windows_dns_configuration(active_iface_guid: Option<&str>) -> String {
    use winreg::enums::HKEY_LOCAL_MACHINE;
    use winreg::RegKey;

    let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
    let mut global_ns = String::new();
    let mut global_dhcp = String::new();
    let mut ifaces = Vec::new();

    // Only inspect IPv4 `Tcpip\Parameters` (and narrow to the active default-route interface GUID
    // when available) so unrelated Hyper-V / WSL2 / Docker / Bluetooth / IPv6 DHCPv6 lease renewals
    // never trigger phantom `NET/NetworkChanged` storms on Windows.
    if let Ok(params) = hklm.open_subkey("SYSTEM\\CurrentControlSet\\Services\\Tcpip\\Parameters") {
        let ns: String = params.get_value("NameServer").unwrap_or_default();
        let dhcp: String = params.get_value("DhcpNameServer").unwrap_or_default();
        if !ns.trim().is_empty() {
            global_ns.push_str(ns.trim());
        }
        if !dhcp.trim().is_empty() {
            global_dhcp.push_str(dhcp.trim());
        }
        if let Ok(ifaces_root) = params.open_subkey("Interfaces") {
            let mut matched_active = false;
            if let Some(target_guid) = active_iface_guid {
                for sub_res in ifaces_root.enum_keys() {
                    let Ok(sub_name) = sub_res else { continue };
                    if !sub_name.eq_ignore_ascii_case(target_guid) {
                        continue;
                    }
                    if let Ok(sub_key) = ifaces_root.open_subkey(&sub_name) {
                        let sub_ns: String = sub_key.get_value("NameServer").unwrap_or_default();
                        let sub_dhcp: String =
                            sub_key.get_value("DhcpNameServer").unwrap_or_default();
                        if !sub_ns.trim().is_empty() || !sub_dhcp.trim().is_empty() {
                            ifaces.push((format!("v4:{sub_name}"), sub_ns, sub_dhcp));
                        }
                        matched_active = true;
                        break;
                    }
                }
            }
            if !matched_active {
                for sub_res in ifaces_root.enum_keys() {
                    let Ok(sub_name) = sub_res else { continue };
                    let Ok(sub_key) = ifaces_root.open_subkey(&sub_name) else {
                        continue;
                    };
                    let sub_ns: String = sub_key.get_value("NameServer").unwrap_or_default();
                    let sub_dhcp: String = sub_key.get_value("DhcpNameServer").unwrap_or_default();
                    if !sub_ns.trim().is_empty() || !sub_dhcp.trim().is_empty() {
                        ifaces.push((format!("v4:{sub_name}"), sub_ns, sub_dhcp));
                    }
                }
            }
        }
    }
    canonicalize_windows_dns_entries(&global_ns, &global_dhcp, &ifaces)
}

#[cfg(target_os = "windows")]
fn probe_windows_physical_default_route() -> (u32, String) {
    use windows_sys::Win32::NetworkManagement::IpHelper::{
        GetIfEntry2, GetIpForwardTable, MIB_IF_ROW2, MIB_IPFORWARDTABLE,
    };

    const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
    const IF_OPER_STATUS_UP: i32 = 1;

    let mut size: u32 = 0;
    let first_rc = unsafe { GetIpForwardTable(std::ptr::null_mut(), &mut size, 0) };
    if first_rc != ERROR_INSUFFICIENT_BUFFER && first_rc != 0 {
        return (0, String::new());
    }
    if size < std::mem::size_of::<MIB_IPFORWARDTABLE>() as u32 {
        return (0, String::new());
    }
    let mut buf = vec![0u8; size as usize];
    let rc = unsafe {
        GetIpForwardTable(
            buf.as_mut_ptr().cast::<MIB_IPFORWARDTABLE>(),
            &mut size,
            0,
        )
    };
    if rc != 0 {
        return (0, String::new());
    }
    let table_ptr = buf.as_ptr().cast::<MIB_IPFORWARDTABLE>();
    let num_entries = unsafe { (*table_ptr).dwNumEntries as usize };
    let rows_ptr = unsafe { (*table_ptr).table.as_ptr() };
    let rows = unsafe { std::slice::from_raw_parts(rows_ptr, num_entries) };

    let utf16_to_string = |slice: &[u16]| -> String {
        let len = slice.iter().position(|&c| c == 0).unwrap_or(slice.len());
        String::from_utf16_lossy(&slice[..len]).trim().to_string()
    };

    let mut best: Option<(u32, u32, String)> = None; // (metric, if_index, alias)
    for route in rows {
        if route.dwForwardDest != 0
            || route.dwForwardMask != 0
            || route.dwForwardNextHop == 0
            || route.dwForwardIfIndex == 0
        {
            continue;
        }
        let mut if_row: MIB_IF_ROW2 = unsafe { std::mem::zeroed() };
        if_row.InterfaceIndex = route.dwForwardIfIndex;
        if unsafe { GetIfEntry2(&mut if_row) } != 0 {
            continue;
        }
        if if_row.OperStatus != IF_OPER_STATUS_UP {
            continue;
        }
        let alias = utf16_to_string(&if_row.Alias);
        let description = utf16_to_string(&if_row.Description);
        if is_windows_tun_adapter_metadata(if_row.Type, &alias, &description) {
            continue;
        }
        let metric = route.dwForwardMetric1;
        if best.as_ref().is_none_or(|(best_m, _, _)| metric < *best_m) {
            best = Some((metric, if_row.InterfaceIndex, alias));
        }
    }
    best.map(|(_, idx, alias)| (idx, alias))
        .unwrap_or_else(|| (0, String::new()))
}

#[cfg(target_os = "windows")]
pub fn detect_net_env() -> NetEnv {
    use winreg::enums::HKEY_CURRENT_USER;
    use winreg::RegKey;

    let local_ip = probe_default_route_ipv4();
    let route_info = probe_windows_default_route_info();
    let (phys_if_index, phys_iface) = probe_windows_physical_default_route();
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
    let tun_active = is_fake_or_tun_ip(&local_ip) || route_info.is_tun;
    let dns_configuration = read_windows_dns_configuration(route_info.guid_braced.as_deref());
    NetEnv {
        ipv4_unavailable: local_ip.is_empty(),
        local_ip,
        sys_proxy,
        http_proxy,
        upstream_proxy,
        pac_url,
        proxy_bypass,
        raw_proxy_server,
        tun_active,
        route_iface: if tun_active {
            if route_info.iface_label.is_empty() {
                "tun".to_string()
            } else {
                route_info.iface_label
            }
        } else {
            String::new()
        },
        phys_if_index,
        phys_iface,
        dns_configuration,
        network_identity: crate::network_memory::gateway_identity().unwrap_or_default(),
        ..Default::default()
    }
}

#[cfg_attr(not(all(target_os = "linux", not(target_env = "ohos"))), allow(dead_code))]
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

#[cfg(all(target_os = "linux", not(target_env = "ohos")))]
fn probe_linux_route_iface() -> String {
    // Parse `/proc/net/route` in-process (zero external `ip` subprocess fork!).
    let Ok(table) = std::fs::read_to_string("/proc/net/route") else {
        return String::new();
    };
    parse_proc_net_route_for_ipv4(&table, std::net::Ipv4Addr::new(104, 18, 10, 118))
        .unwrap_or_default()
}

#[cfg_attr(not(all(target_os = "linux", not(target_env = "ohos"))), allow(dead_code))]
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

#[cfg(not(any(target_os = "macos", target_os = "ios", target_os = "windows")))]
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

    #[cfg(all(target_os = "linux", not(target_env = "ohos")))]
    let route_iface = probe_linux_route_iface();
    #[cfg(not(all(target_os = "linux", not(target_env = "ohos"))))]
    let route_iface = String::new();

    #[cfg(all(target_os = "linux", not(target_env = "ohos")))]
    let iface_is_tun = is_linux_tun_iface_name(&route_iface);
    #[cfg(not(all(target_os = "linux", not(target_env = "ohos"))))]
    let iface_is_tun = false;

    let tun_active = is_fake_or_tun_ip(&local_ip) || iface_is_tun;
    NetEnv {
        ipv4_unavailable: local_ip.is_empty(),
        local_ip,
        sys_proxy,
        http_proxy,
        upstream_proxy,
        pac_url: None,
        proxy_bypass,
        raw_proxy_server: redact_proxy_string(&env_proxy_raw),
        tun_active,
        #[cfg(all(target_os = "linux", not(target_env = "ohos")))]
        network_identity: crate::network_memory::gateway_identity(&route_iface).unwrap_or_default(),
        route_iface,
        dns_configuration: fs::read_to_string("/etc/resolv.conf").unwrap_or_default(),
        ..Default::default()
    }
}

pub fn decide_should_use_ech(mode: EchRoutingMode, env: &NetEnv) -> (bool, bool) {
    decide_should_use_ech_with_fallback(mode, env, false)
}

pub fn decide_desktop_ech_route(
    mode: EchRoutingMode,
    env: &NetEnv,
    can_bind_phys: bool,
) -> (bool, bool) {
    match mode {
        EchRoutingMode::SystemDefault | EchRoutingMode::SmartAuto => {
            // Strict Proxy-First ("代理优先"): NEVER silently fall back to built-in ECH direct when
            // no proxy/VPN is detected. Built-in ECH direct requires manual opt-in via ForceDirect.
            (false, false)
        }
        EchRoutingMode::ForceDirect => {
            if env.ipv4_unavailable {
                (false, false)
            } else if !env.tun_active {
                // System proxy (without TUN) or router Fake-IP: bypass system proxy cleanly via EchDirect.
                (true, false)
            } else if can_bind_phys {
                // Active TUN: run EchDirect ONLY when all outbound sockets can bind to the physical NIC
                // (preserving single-egress parity across `linux.do` and `challenges.cloudflare.com`).
                (true, false)
            } else {
                // Un-bypassable global TUN: yield cleanly rather than creating dual-egress IP split.
                (false, true)
            }
        }
    }
}

pub fn decide_should_use_ech_with_fallback(
    mode: EchRoutingMode,
    env: &NetEnv,
    _proxy_tunnel_unreachable: bool,
) -> (bool, bool) {
    let can_bind_phys = mode == EchRoutingMode::ForceDirect
        && env.tun_active
        && env.phys_if_index > 0
        && lindo_ech::net_bind::can_bind_network(env.phys_if_index as u64);
    decide_desktop_ech_route(mode, env, can_bind_phys)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DesktopEchRouteOutcome {
    pub should_use_ech: bool,
    pub vpn_yielded: bool,
    pub keep_existing_direct: bool,
    pub retry_after_ms: u64,
}

/// Evaluates Desktop ECH routing with the single-track Core `ActiveEchDirectKeepaliveState` grace
/// rule so wake-from-sleep / Wi-Fi roam transient `phys_if_index == 0` (or transient bind failure)
/// under `ForceDirect + tun_active` keeps an already-live `EchDirect` gateway intact across up to
/// 2 probes (+700ms each) instead of tearing down proxy override and leaking requests into TUN.
pub fn decide_desktop_ech_route_with_keepalive(
    mode: EchRoutingMode,
    env: &NetEnv,
    can_bind_phys: bool,
    bind_errno: i32,
    ech_direct_already_active: bool,
    keepalive: &mut crate::net::ech_routing::ActiveEchDirectKeepaliveState,
) -> DesktopEchRouteOutcome {
    let effective_can_bind = env.phys_if_index > 0 && can_bind_phys;
    let grace = keepalive.evaluate(
        mode.as_str(),
        env.tun_active,
        !env.ipv4_unavailable,
        ech_direct_already_active,
        env.phys_if_index as u64,
        effective_can_bind,
        bind_errno,
    );
    if grace.keep_active {
        return DesktopEchRouteOutcome {
            should_use_ech: true,
            vpn_yielded: false,
            keep_existing_direct: true,
            retry_after_ms: grace.retry_after_ms.max(0) as u64,
        };
    }
    let (should_use_ech, vpn_yielded) = decide_desktop_ech_route(mode, env, effective_can_bind);
    DesktopEchRouteOutcome {
        should_use_ech,
        vpn_yielded,
        keep_existing_direct: false,
        retry_after_ms: 0,
    }
}

fn schedule_desktop_keepalive_retry(delay_ms: u64) {
    let retry_gen = DESKTOP_KEEPALIVE_RETRY_GEN.fetch_add(1, Ordering::AcqRel) + 1;
    let wait = Duration::from_millis(delay_ms.max(100));
    let should_fire = move || -> bool {
        DESKTOP_KEEPALIVE_RETRY_GEN.load(Ordering::Acquire) == retry_gen
            && !HOST_MANAGED_ECH.load(Ordering::Acquire)
            && last_snapshot_lock().lock().unwrap().mode == EchRoutingMode::ForceDirect.as_str()
    };
    if let Ok(handle) = tokio::runtime::Handle::try_current() {
        handle.spawn(async move {
            tokio::time::sleep(wait).await;
            if should_fire() {
                let _ = tokio::task::spawn_blocking(move || {
                    if DESKTOP_KEEPALIVE_RETRY_GEN.load(Ordering::Acquire) == retry_gen
                        && last_snapshot_lock().lock().unwrap().mode
                            == EchRoutingMode::ForceDirect.as_str()
                    {
                        let _ = reconcile_with_mode(EchRoutingMode::ForceDirect);
                    }
                })
                .await;
            }
        });
    } else {
        let _ = std::thread::Builder::new()
            .name("lindo-ech-keepalive".into())
            .spawn(move || {
                std::thread::sleep(wait);
                if should_fire() {
                    let _ = reconcile_with_mode(EchRoutingMode::ForceDirect);
                }
            });
    }
}

/// Binary routing policy never overrides an active system proxy/VPN into direct ECH.
pub fn note_proxy_tunnel_unreachable() -> bool {
    false
}

pub fn format_status_subtitle(
    supported: bool,
    mode: EchRoutingMode,
    active: bool,
    env: &NetEnv,
    sticky_ip: &str,
) -> String {
    format_status_subtitle_with_yield(supported, mode, active, env, sticky_ip, false)
}

pub fn format_status_subtitle_with_yield(
    supported: bool,
    mode: EchRoutingMode,
    active: bool,
    env: &NetEnv,
    sticky_ip: &str,
    vpn_yielded: bool,
) -> String {
    if !supported {
        return if cfg!(target_os = "macos") {
            "当前系统低于 macOS 14 · 使用系统默认网络".to_string()
        } else if cfg!(target_os = "ios") {
            "当前系统低于 iOS 17 · 使用系统默认网络".to_string()
        } else {
            "当前平台不支持 · 使用系统默认网络".to_string()
        };
    }
    if mode == EchRoutingMode::SystemDefault {
        return "已关闭 · 使用系统默认网络".to_string();
    }
    if mode == EchRoutingMode::ForceDirect && vpn_yielded && !active {
        return "当前全局 TUN 拦截了物理直连 · 已回退代理通道（可将代理切为全局模式或关闭 TUN）".to_string();
    }
    if env.ipv4_unavailable && !active {
        return "当前没有 IPv4 出站路由 · 跟随系统网络".into();
    }
    if mode == EchRoutingMode::SmartAuto && !active {
        if lindo_ech::is_challenge_co_route_via_forum() {
            return "检测到代理分流 · 已自动对齐验证码与论坛代理出口".to_string();
        }
        if env.has_proxy_or_vpn() {
            return "检测到代理/VPN · 已优先走代理通道".to_string();
        }
        if env.upstream_fake_ip {
            return "检测到软路由/Fake-IP · 已优先走代理通道".into();
        }
        return "代理优先 · 使用系统代理或默认网络（不自动启用内置直连）".to_string();
    }
    if !active {
        return "正在初始化 ECH 通道…".to_string();
    }
    let iface = if mode == EchRoutingMode::ForceDirect && env.has_proxy_or_vpn() {
        if !env.phys_iface.is_empty() {
            format!("内置直连 {}", env.phys_iface)
        } else {
            "内置直连 · 绕过代理".to_string()
        }
    } else if env.route_iface.is_empty() {
        "直连".to_string()
    } else {
        env.route_iface.clone()
    };
    if sticky_ip.is_empty() {
        format!("已开启直连 ({iface})")
    } else {
        format!("已开启直连 ({iface} · 固定边缘 {sticky_ip})")
    }
}

fn is_platform_supported() -> bool {
    #[cfg(any(target_os = "macos", target_os = "ios"))]
    {
        unsafe { lindo_macos_supports_wk_proxy() == 1 }
    }
    #[cfg(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos"))))]
    {
        true
    }
    #[cfg(not(any(target_os = "macos", target_os = "ios", target_os = "windows", all(target_os = "linux", not(target_env = "ohos")))))]
    {
        false
    }
}

#[cfg(all(target_os = "linux", not(target_env = "ohos")))]
pub fn ensure_linux_ech_reconciled(initial_mode: &str) {
    let mode = EchRoutingMode::from_pref(initial_mode);
    let _snap = reconcile_with_mode(mode);
}

#[cfg(target_os = "windows")]
static WINDOWS_WEBVIEW_ARGS_LOCK: OnceLock<(String, std::path::PathBuf)> = OnceLock::new();
/// Gateway port pinned into WebView2's `--proxy-server` at launch (0 = launched without the gateway).
#[cfg(target_os = "windows")]
static WINDOWS_WEBVIEW_GATEWAY_PORT: OnceLock<u16> = OnceLock::new();

/// The route WebView2 was actually launched with: `None` before WebView2 started, `Some(0)` when it
/// was launched on the system route (gateway not up yet), `Some(port)` when it goes through the
/// local ECH gateway. Rust clients that replay WebView2's `cf_clearance` must use the same route.
#[cfg(target_os = "windows")]
pub fn windows_webview_gateway_port() -> Option<u16> {
    WINDOWS_WEBVIEW_GATEWAY_PORT.get().copied()
}

/// Whether a Rust client that replays WebView2's cookies (attachments/media) should go through the
/// local gateway. `webview_launch_port` is [`windows_webview_gateway_port`]: WebView2's
/// `--proxy-server` is pinned at first launch, so when it was launched on the system route
/// (`Some(0)`, gateway not up yet) the Rust client must stay on the system route too, otherwise
/// `cf_clearance` minted by WebView2 is replayed from another exit IP. When WebView2 goes through
/// the gateway, the gateway applies the same upstream route (ECH, proxy or PAC-resolved system
/// route) to both, so always use it while it is running. Pure so it is testable on every OS.
pub fn attachment_route_via_gateway(gateway_port: u16, webview_launch_port: Option<u16>) -> bool {
    gateway_port > 0 && webview_launch_port != Some(0)
}

#[cfg(target_os = "windows")]
pub fn windows_webview_proxy_args(initial_mode: &str) -> Option<(String, std::path::PathBuf)> {
    // WebView2 requires every window sharing the same `data_directory` to pass identical
    // `additional_browser_args` (otherwise secondary windows fail with ERROR_INVALID_STATE).
    // Pin the args once for the process lifetime and always preserve the `webview2-forum` profile dir.
    let pair = WINDOWS_WEBVIEW_ARGS_LOCK.get_or_init(|| {
        let mode = EchRoutingMode::from_pref(initial_mode);
        let _snap = reconcile_with_mode(mode);
        let port = lindo_ech::current_gateway_port();
        let spki = lindo_ech::current_ca_spki_sha256();
        let data_dir = legacy::lindo_home_dir().join("webview2-forum");
        let _ = fs::create_dir_all(&data_dir);
        let pinned_port = if port > 0 && !spki.is_empty() { port } else { 0 };
        let _ = WINDOWS_WEBVIEW_GATEWAY_PORT.set(pinned_port);
        let args = if pinned_port > 0 {
            format!(
                "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection \
                 --renderer-process-limit=2 --process-per-site \
                 --proxy-server=http://127.0.0.1:{port} \
                 --proxy-bypass-list=<-loopback> \
                 --ignore-certificate-errors-spki-list={spki}"
            )
        } else {
            "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection \
             --renderer-process-limit=2 --process-per-site"
                .to_string()
        };
        (args, data_dir)
    });
    Some(pair.clone())
}

#[cfg(not(target_os = "windows"))]
pub fn windows_webview_proxy_args(_initial_mode: &str) -> Option<(String, std::path::PathBuf)> {
    None
}

pub fn reconcile_with_mode(mode: EchRoutingMode) -> EchDesktopSnapshot {
    if HOST_MANAGED_ECH.load(Ordering::Acquire) {
        set_host_managed_mode(mode);
        return refresh_host_managed_snapshot(Some(mode));
    }
    let _guard = reconcile_mutex().lock().unwrap();
    let prev_mode = last_snapshot_lock()
        .lock()
        .unwrap()
        .mode
        .clone();
    let mode_changed = !prev_mode.is_empty() && prev_mode != mode.as_str();
    let prev_gw_route = lindo_ech::current_gateway_route_mode();
    let had_running_gateway = lindo_ech::current_gateway_port() > 0;

    let mut env = detect_net_env();
    // Propagate active system proxy spec for third-party non-forum hosts (e.g. GitHub/Google OAuth)
    // when running in `EchDirect` without VPN/TUN bypass so external auth stays reachable.
    let third_party_spec = match build_system_route_for_env(&env) {
        GatewayRouteMode::SystemPassThroughSpec { spec } => spec,
        GatewayRouteMode::SystemPassThrough {
            http_proxy: Some(addr),
        } => SystemProxySpec::Proxy {
            proxy: UpstreamProxy::from_socket_addr(addr),
            bypass: parse_proxy_bypass_list(&env.proxy_bypass),
        },
        _ => SystemProxySpec::Direct,
    };
    lindo_ech::set_third_party_proxy_spec(third_party_spec);
    let supported = is_platform_supported();
    if supported {
        env.upstream_fake_ip = system_fake_ip(mode, &env, true);
    }
    let cur_sig = env.signature();
    let env_changed = {
        let mut sig_guard = last_env_sig_lock().lock().unwrap();
        let changed = !sig_guard.is_empty() && *sig_guard != cur_sig;
        if *sig_guard != cur_sig || mode_changed {
            *sig_guard = cur_sig.clone();
            PROXY_TUNNEL_UNREACHABLE.store(false, Ordering::Release);
        }
        changed
    };
    let prev_bind = (
        lindo_ech::net_bind::physical_handle(),
        lindo_ech::net_bind::bypass_vpn(),
    );
    let ech_direct_already_active =
        supported && had_running_gateway && prev_gw_route == Some(GatewayRouteMode::EchDirect);
    let desktop_scope = crate::net::engine_registry::registry()
        .scope(&serde_json::json!({ "scope": "desktop" }));
    let route_outcome = if supported {
        let (can_bind_phys, bind_errno) = if mode == EchRoutingMode::ForceDirect
            && env.tun_active
            && !env.ipv4_unavailable
            && env.phys_if_index > 0
        {
            let ok = lindo_ech::net_bind::can_bind_network(env.phys_if_index as u64);
            let err = if ok {
                0
            } else {
                lindo_ech::net_bind::last_bind_errno()
            };
            (ok, err)
        } else {
            (false, 0)
        };
        let mut keepalive = desktop_scope.ech_keepalive.lock().unwrap();
        decide_desktop_ech_route_with_keepalive(
            mode,
            &env,
            can_bind_phys,
            bind_errno,
            ech_direct_already_active,
            &mut keepalive,
        )
    } else {
        desktop_scope.ech_keepalive.lock().unwrap().reset();
        DesktopEchRouteOutcome {
            should_use_ech: false,
            vpn_yielded: false,
            keep_existing_direct: false,
            retry_after_ms: 0,
        }
    };
    if route_outcome.keep_existing_direct {
        schedule_desktop_keepalive_retry(route_outcome.retry_after_ms);
    } else {
        // Cancel any pending transient keepalive retry whenever mode switches, bind recovers, or budget yields.
        DESKTOP_KEEPALIVE_RETRY_GEN.fetch_add(1, Ordering::AcqRel);
    }
    let (mut should_ech, vpn_yielded) =
        (route_outcome.should_use_ech, route_outcome.vpn_yielded);
    let (target_handle, target_bypass) = if route_outcome.keep_existing_direct {
        // Preserve existing physical bind / bypass flag untouched during the transient wake gap
        // so sockets never unbind into TUN before the +700ms re-probe resolves.
        prev_bind
    } else if should_ech
        && mode == EchRoutingMode::ForceDirect
        && env.tun_active
        && env.phys_if_index > 0
    {
        (env.phys_if_index as u64, true)
    } else {
        (0u64, false)
    };
    let bind_changed = prev_bind != (target_handle, target_bypass);

    DESIRED_ECH.store(should_ech, Ordering::SeqCst);
    let mut pending_bg_co_route: Option<(String, u64, SystemProxySpec)> = None;
    let co_route_active = {
        let (co_lock, co_cvar) = co_route_probe_lock();
        let mut co = co_lock.lock().unwrap();
        if co.signature != cur_sig {
            co.reset(cur_sig.clone());
            lindo_ech::reset_challenge_co_route_circuit_breaker();
            co_cvar.notify_all();
        }
        let eligible_for_runtime_co_route = supported
            && !should_ech
            && mode == EchRoutingMode::SmartAuto
            && !windows_gateway_unpinned()
            && !lindo_ech::is_challenge_co_route_circuit_broken()
            && (env.has_proxy_or_vpn() || env.upstream_fake_ip);
        if !eligible_for_runtime_co_route {
            lindo_ech::set_challenge_co_route_via_forum(false);
            false
        } else if let Some(healed) = co.healed {
            lindo_ech::set_challenge_co_route_via_forum(healed);
            healed
        } else {
            lindo_ech::set_challenge_co_route_via_forum(false);
            if !co.in_flight && !cfg!(test) {
                co.in_flight = true;
                pending_bg_co_route = Some((
                    cur_sig.clone(),
                    co.generation,
                    system_proxy_spec_for_env(&env),
                ));
            }
            false
        }
    };

    if should_ech
        || co_route_active
        || cfg!(all(target_os = "linux", not(target_env = "ohos")))
    {
        // Cancel any pending delayed gateway shutdown from a rapid mode toggle.
        STOP_SEQ.fetch_add(1, Ordering::AcqRel);
    }
    let mut last_err = String::new();

    if cfg!(all(target_os = "linux", not(target_env = "ohos"))) && supported {
        let target_route = if should_ech {
            GatewayRouteMode::EchDirect
        } else {
            build_system_route_for_env(&env)
        };
        if lindo_ech::current_gateway_port() == 0 {
            if let Err(e) = ensure_ca_material().and_then(|(cert, key)| {
                lindo_ech::start_gateway_with_mode(
                    &cert,
                    &key,
                    target_handle,
                    target_bypass,
                    target_route.clone(),
                )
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
            if bind_changed {
                lindo_ech::update_network(target_handle, target_bypass);
            }
            lindo_ech::set_gateway_route_mode(effective_route.clone());
            if had_running_gateway
                && (mode_changed || env_changed || bind_changed || prev_gw_route.as_ref() != Some(&effective_route))
            {
                lindo_ech::notify_network_changed();
            }
            #[cfg(all(target_os = "linux", not(target_env = "ohos")))]
            crate::host::set_linux_webkit_proxy_port(
                if should_ech || env.sys_proxy || co_route_active {
                    port
                } else {
                    0
                },
            );
        } else {
            #[cfg(all(target_os = "linux", not(target_env = "ohos")))]
            crate::host::set_linux_webkit_proxy_port(0);
        }
    } else if cfg!(any(target_os = "macos", target_os = "ios")) {
        if supported && should_ech {
            if lindo_ech::current_gateway_port() == 0 {
                match ensure_ca_material().and_then(|(cert, key)| {
                    lindo_ech::start_gateway(&cert, &key, target_handle, target_bypass)
                }) {
                    Ok(_) => {}
                    Err(e) => {
                        last_err = e;
                        should_ech = false;
                    }
                }
            } else if bind_changed {
                lindo_ech::update_network(target_handle, target_bypass);
            }
            if should_ech {
                lindo_ech::set_gateway_route_mode(GatewayRouteMode::EchDirect);
                if had_running_gateway
                    && (mode_changed || bind_changed || prev_gw_route != Some(GatewayRouteMode::EchDirect))
                {
                    lindo_ech::notify_network_changed();
                }
                #[cfg(any(target_os = "macos", target_os = "ios"))]
                unsafe {
                    lindo_macos_set_webkit_proxy(lindo_ech::current_gateway_port());
                }
            } else {
                #[cfg(any(target_os = "macos", target_os = "ios"))]
                unsafe {
                    lindo_macos_set_webkit_proxy(0);
                }
            }
        } else if supported && co_route_active {
            // Positively-compatible pure TCP `SystemPassThroughSpec` gateway on macOS:
            // attached ONLY when an upstream proxy/VPN egress split was detected and verified
            // healable via co-routing (`uses_local_tls_mitm() == false`, 100% native WKWebView TLS).
            let target_route = build_system_route_for_env(&env);
            let mut passthrough_ok = true;
            if lindo_ech::current_gateway_port() == 0 {
                if let Err(e) = ensure_ca_material().and_then(|(cert, key)| {
                    lindo_ech::start_gateway_with_mode(&cert, &key, 0, false, target_route.clone())
                }) {
                    last_err = e;
                    passthrough_ok = false;
                }
            } else if bind_changed {
                lindo_ech::update_network(0, false);
            }
            let gw_port = lindo_ech::current_gateway_port();
            if passthrough_ok && gw_port > 0 {
                lindo_ech::set_gateway_route_mode(target_route.clone());
                if had_running_gateway
                    && (mode_changed
                        || env_changed
                        || bind_changed
                        || prev_gw_route.as_ref() != Some(&target_route))
                {
                    lindo_ech::notify_network_changed();
                }
                #[cfg(any(target_os = "macos", target_os = "ios"))]
                unsafe {
                    lindo_macos_set_webkit_proxy(gw_port);
                }
            } else {
                #[cfg(any(target_os = "macos", target_os = "ios"))]
                unsafe {
                    lindo_macos_set_webkit_proxy(0);
                }
            }
        } else if supported {
            if lindo_ech::current_gateway_port() > 0 {
                if bind_changed {
                    lindo_ech::update_network(0, false);
                }
                lindo_ech::set_gateway_route_mode(build_system_route_for_env(&env));
                lindo_ech::notify_network_changed();
            }
            #[cfg(any(target_os = "macos", target_os = "ios"))]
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
                            && !lindo_ech::is_challenge_co_route_via_forum()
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
                lindo_ech::start_gateway_with_mode(
                    &cert,
                    &key,
                    target_handle,
                    target_bypass,
                    target_route.clone(),
                )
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
            if bind_changed {
                lindo_ech::update_network(target_handle, target_bypass);
            }
            lindo_ech::set_gateway_route_mode(effective_route.clone());
            if had_running_gateway
                && (mode_changed || env_changed || bind_changed || prev_gw_route.as_ref() != Some(&effective_route))
            {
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
        format_status_subtitle_with_yield(
            supported,
            mode,
            is_ech_active,
            &env,
            &sticky_ip,
            vpn_yielded,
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
        upstream_fake_ip: env.upstream_fake_ip,
        http_proxy: http_proxy_str,
        route_iface: env.route_iface,
        vpn_yielded,
        last_bind_errno: 0,
        ech_handshake_count,
        last_ech_accepted,
        status_subtitle: subtitle,
        diag_line,
    };
    *last_snapshot_lock().lock().unwrap() = snap.clone();
    if let Some((sig_bg, gen_bg, spec_bg)) = pending_bg_co_route {
        spawn_background_co_route_probe(sig_bg, gen_bg, spec_bg, listen_port);
    }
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
    ech_handshake_count: u64,
    last_ech_accepted: bool,
    last_err: &str,
) -> String {
    format!(
        "mode={} active={} port={} stickyIp={} proxyOrVpn={} tun={} sysProxy={} upstreamFakeIp={} ipv4Available={} httpProxy={} iface={} yield={} echCount={} lastEch={}{}",
        mode.as_str(),
        is_ech_active,
        listen_port,
        if sticky_ip.is_empty() { "pending" } else { sticky_ip },
        env.has_proxy_or_vpn(),
        env.tun_active,
        env.sys_proxy,
        env.upstream_fake_ip,
        !env.ipv4_unavailable,
        if http_proxy_str.is_empty() { "none" } else { http_proxy_str },
        if env.route_iface.is_empty() { "none" } else { env.route_iface.as_str() },
        vpn_yielded,
        ech_handshake_count,
        last_ech_accepted,
        {
            let co_suffix = if lindo_ech::is_challenge_co_route_via_forum() {
                " coRoute=true"
            } else {
                ""
            };
            if last_err.is_empty() {
                co_suffix.to_string()
            } else {
                format!("{co_suffix} err={last_err}")
            }
        }
    )
}

#[cfg(windows)]
pub(crate) fn windows_route_change_pending() -> bool {
    let current = detect_net_env().signature();
    let previous = last_env_sig_lock().lock().unwrap();
    !previous.is_empty() && *previous != current
}

pub fn refresh_status_snapshot(mode_pref: &str) -> EchDesktopSnapshot {
    let mode = EchRoutingMode::from_pref(mode_pref);
    if HOST_MANAGED_ECH.load(Ordering::Acquire) {
        return refresh_host_managed_snapshot(Some(mode));
    }
    let prev = last_snapshot_lock().lock().unwrap().clone();
    if prev.mode == mode.as_str() {
        // Pull fresh live counters/stickyIp/network flags from native gateway if active
        let mut env = detect_net_env();
        env.upstream_fake_ip = prev.upstream_fake_ip;
        if cfg!(any(all(target_os = "linux", not(target_env = "ohos")), target_os = "windows")) {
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
        let subtitle = format_status_subtitle_with_yield(
            prev.supported,
            mode,
            is_ech_active,
            &env,
            &sticky_ip,
            prev.vpn_yielded,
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
            upstream_fake_ip: env.upstream_fake_ip,
            http_proxy: http_proxy_str,
            route_iface: env.route_iface,
            vpn_yielded: prev.vpn_yielded,
            last_bind_errno: prev.last_bind_errno,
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

/// Coarse, point-in-time signals only. No IP, proxy credentials, or host names.
pub(crate) fn diagnostic_route() -> Option<String> {
    let snap = last_snapshot_lock().lock().unwrap();
    if !snap.supported {
        return None;
    }
    Some(format!(
        "mode={},gateway={},proxyOrVpn={},tun={},fakeIp={}",
        snap.mode, snap.active, snap.proxy_or_vpn_active, snap.tun_active, snap.upstream_fake_ip
    ))
}

static HOST_MANAGED_ECH: AtomicBool = AtomicBool::new(cfg!(any(
    target_os = "android",
    all(target_os = "linux", target_env = "ohos")
)));
static HOST_NATIVE_GATEWAY_SEEN_ECH_DIRECT: AtomicBool = AtomicBool::new(false);

fn native_gateway_status_is_ech_direct() -> bool {
    serde_json::from_str::<Value>(&lindo_ech::get_status_json())
        .ok()
        .is_some_and(|v| {
            v.get("active").and_then(|x| x.as_bool()) == Some(true)
                && v.get("routeMode").and_then(|x| x.as_str()) == Some("ech_direct")
        })
}

/// Synchronize a mobile host-managed ECH gateway snapshot (Android `EchGatewayManager` or
/// HarmonyOS `EchGatewayBridge`, which own OS `VpnService` / `OH_NetConn_BindSocket` bindings)
/// into `BridgeEngine` so all 4 platforms share identical ECH routing & rescue-banner decisions.
pub fn sync_host_managed_ech_snapshot(snap: EchDesktopSnapshot) -> EchDesktopSnapshot {
    HOST_MANAGED_ECH.store(true, Ordering::Release);
    HOST_NATIVE_GATEWAY_SEEN_ECH_DIRECT.store(native_gateway_status_is_ech_direct(), Ordering::Release);
    *last_snapshot_lock().lock().unwrap() = snap.clone();
    snap
}

pub fn clear_host_managed_ech_snapshot() {
    HOST_MANAGED_ECH.store(false, Ordering::Release);
    HOST_NATIVE_GATEWAY_SEEN_ECH_DIRECT.store(false, Ordering::Release);
}

pub fn set_host_managed_mode(mode: EchRoutingMode) {
    if HOST_MANAGED_ECH.load(Ordering::Acquire) {
        let mut guard = last_snapshot_lock().lock().unwrap();
        guard.mode = mode.as_str().to_string();
    }
}

fn refresh_host_managed_snapshot(requested_mode: Option<EchRoutingMode>) -> EchDesktopSnapshot {
    let raw_status = lindo_ech::get_status_json();
    let parsed = serde_json::from_str::<Value>(&raw_status).ok();
    let mut guard = last_snapshot_lock().lock().unwrap();
    if let Some(m) = requested_mode {
        if guard.mode.is_empty() {
            guard.mode = m.as_str().to_string();
        }
    }
    if let Some(v) = parsed {
        let native_active = v.get("active").and_then(|x| x.as_bool());
        let route_mode = v.get("routeMode").and_then(|x| x.as_str());
        if native_active == Some(true) && route_mode == Some("ech_direct") {
            HOST_NATIVE_GATEWAY_SEEN_ECH_DIRECT.store(true, Ordering::Release);
            guard.active = true;
            if let Some(port) = v.get("listenPort").and_then(|x| x.as_u64()) {
                guard.listen_port = port as u16;
            }
            if let Some(ip) = v.get("stickyIp").and_then(|x| x.as_str()) {
                guard.sticky_ip = ip.to_string();
            }
            if let Some(cnt) = v.get("echHandshakeCount").and_then(|x| x.as_u64()) {
                guard.ech_handshake_count = cnt;
            }
            if let Some(acc) = v.get("lastEchAccepted").and_then(|x| x.as_bool()) {
                guard.last_ech_accepted = acc;
            }
        } else if native_active == Some(true) {
            // `system_tls_bridge` / `system_passthrough`: proxy listener is alive, but ECH direct
            // is NOT active — NEVER overwrite host-synced `active = false` back to `true`.
            if HOST_NATIVE_GATEWAY_SEEN_ECH_DIRECT.swap(false, Ordering::AcqRel) {
                guard.active = false;
                guard.sticky_ip.clear();
            }
            if let Some(port) = v.get("listenPort").and_then(|x| x.as_u64()) {
                guard.listen_port = port as u16;
            }
            if let Some(cnt) = v.get("echHandshakeCount").and_then(|x| x.as_u64()) {
                guard.ech_handshake_count = cnt;
            }
            if let Some(acc) = v.get("lastEchAccepted").and_then(|x| x.as_bool()) {
                guard.last_ech_accepted = acc;
            }
        } else if (native_active == Some(false) || route_mode == Some("stopped"))
            && HOST_NATIVE_GATEWAY_SEEN_ECH_DIRECT.swap(false, Ordering::AcqRel)
        {
            guard.active = false;
            guard.listen_port = 0;
            guard.sticky_ip.clear();
        }
    }
    guard.clone()
}

pub fn is_host_managed() -> bool {
    HOST_MANAGED_ECH.load(Ordering::Acquire)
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

pub fn notify_ui_ech_updated(app: &CoreHostHandle, snap: &EchDesktopSnapshot) {
    let _ = app.emit("lindo://ech-updated", snap);
}

#[derive(Clone)]
struct CachedNetworkProbeAdvice {
    signature: String,
    mode: String,
    verify_loop_detected: bool,
    fetched_at: Instant,
    advice: Value,
}

static LAST_NETWORK_PROBE_ADVICE: OnceLock<Mutex<Option<CachedNetworkProbeAdvice>>> =
    OnceLock::new();
const NETWORK_PROBE_CACHE_TTL: Duration = Duration::from_secs(15);

/// Runs the privacy-safe parallel two-path `/cdn-cgi/trace` probe (`direct_ech` vs `system_route`)
/// and evaluates the canonical `recommend_network_mode` decision table. Results are cached for 15s
/// per `(network_signature, current_mode, verify_loop_detected)` unless `force == true`.
pub fn probe_and_recommend_desktop_network(
    current_mode_pref: &str,
    force: bool,
) -> Result<Value, String> {
    probe_and_recommend_desktop_network_with_loop_state(current_mode_pref, force, false)
}

pub fn probe_and_recommend_desktop_network_with_loop_state(
    current_mode_pref: &str,
    force: bool,
    verify_loop_detected: bool,
) -> Result<Value, String> {
    let mode = EchRoutingMode::from_pref(current_mode_pref);
    let supported = is_platform_supported();
    let mut env = detect_net_env();
    if supported {
        env.upstream_fake_ip = system_fake_ip(mode, &env, false);
    }
    let sig = env.signature();
    let cache_lock = LAST_NETWORK_PROBE_ADVICE.get_or_init(|| Mutex::new(None));
    if !force {
        if let Some(cached) = cache_lock.lock().unwrap().as_ref() {
            if cached.signature == sig
                && cached.mode == mode.as_str()
                && cached.verify_loop_detected == verify_loop_detected
                && cached.fetched_at.elapsed() < NETWORK_PROBE_CACHE_TTL
            {
                return Ok(cached.advice.clone());
            }
        }
    }

    let system_proxy_spec = match build_system_route_for_env(&env) {
        GatewayRouteMode::SystemPassThroughSpec { spec } => spec,
        GatewayRouteMode::SystemPassThrough {
            http_proxy: Some(addr),
        } => SystemProxySpec::Proxy {
            proxy: UpstreamProxy::from_socket_addr(addr),
            bypass: parse_proxy_bypass_list(&env.proxy_bypass),
        },
        _ => SystemProxySpec::Direct,
    };
    let phys_handle = env.phys_if_index as u64;
    let can_bind_phys = if env.tun_active {
        phys_handle > 0 && lindo_ech::net_bind::can_bind_network(phys_handle)
    } else {
        true
    };
    let listen_port = lindo_ech::current_gateway_port();
    let allow_co_route_heal = supported && (env.has_proxy_or_vpn() || env.upstream_fake_ip);
    let prev_escalated_for_sig = {
        let (co_lock, _) = co_route_probe_lock();
        let co = co_lock.lock().unwrap();
        co.signature == sig && co.dual_stack_escalated && co.healed == Some(true)
    };
    let effective_escalate = verify_loop_detected || prev_escalated_for_sig;
    let report = lindo_ech::probe_network_environment_blocking(
        lindo_ech::net_probe::NetProbeOptions {
            phys_handle,
            tun_active: env.tun_active,
            can_bind_phys,
            system_proxy_spec: system_proxy_spec.clone(),
            third_party_proxy_spec: system_proxy_spec,
            listen_port,
            allow_co_route_heal,
            escalate_same_colo_dual_stack: effective_escalate,
        },
    )?;

    #[cfg(target_os = "windows")]
    let windows_pinned_port = windows_webview_gateway_port().unwrap_or(listen_port) as u64;
    #[cfg(not(target_os = "windows"))]
    let windows_pinned_port = 1u64;
    let can_attach_win = !(cfg!(target_os = "windows") && windows_pinned_port == 0);

    if !HOST_MANAGED_ECH.load(Ordering::Acquire) {
        if force {
            lindo_ech::reset_challenge_co_route_circuit_breaker();
        }
        let healed = allow_co_route_heal && report.system_route.co_route_healed;
        let should_enable = !DESIRED_ECH.load(Ordering::Acquire)
            && mode == EchRoutingMode::SmartAuto
            && can_attach_win
            && !lindo_ech::is_challenge_co_route_circuit_broken()
            && healed;
        let prev_co = lindo_ech::is_challenge_co_route_via_forum();
        lindo_ech::set_challenge_co_route_via_forum(should_enable);
        let need_reconcile = prev_co != should_enable;
        let reconc_gen = {
            let (co_lock, co_cvar) = co_route_probe_lock();
            let mut co = co_lock.lock().unwrap();
            if co.signature != sig {
                co.reset(sig.clone());
            }
            let conclusive = co.record_summary(
                &report.system_route,
                effective_escalate,
                can_attach_win && mode == EchRoutingMode::SmartAuto,
            );
            if need_reconcile {
                co.applied = false;
                co.in_flight = true;
            } else {
                co.applied = conclusive && co.healed.is_some();
                co.in_flight = false;
                co_cvar.notify_all();
            }
            co.generation
        };
        if need_reconcile {
            let _ = reconcile_with_mode(mode);
            let (co_lock, co_cvar) = co_route_probe_lock();
            let mut co = co_lock.lock().unwrap();
            if co.generation == reconc_gen && co.signature == sig {
                co.applied = true;
                co.in_flight = false;
            }
            co_cvar.notify_all();
        }
    }

    let input = serde_json::json!({
        "currentMode": mode.as_str(),
        "hasSysProxy": env.sys_proxy,
        "tunActive": env.tun_active,
        "hasProxyOrVpn": env.has_proxy_or_vpn(),
        "upstreamFakeIp": env.upstream_fake_ip,
        "echSupported": supported,
        "canBindPhys": can_bind_phys,
        "isWindows": cfg!(target_os = "windows"),
        "windowsPinnedPort": windows_pinned_port,
        "verifyLoopDetected": verify_loop_detected,
        "directEch": report.direct_ech,
        "systemRoute": report.system_route,
    });
    let mut advice = crate::net::ech_routing::recommend_network_mode(&input);
    if let Some(obj) = advice.as_object_mut() {
        obj.insert("elapsedMs".to_string(), serde_json::json!(report.elapsed_ms));
    }
    *cache_lock.lock().unwrap() = Some(CachedNetworkProbeAdvice {
        signature: sig,
        mode: mode.as_str().to_string(),
        verify_loop_detected,
        fetched_at: Instant::now(),
        advice: advice.clone(),
    });
    Ok(advice)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fake_ip_dns_classification_and_network_history_match_android() {
        let mut historical = FakeIpProbe { provisional: true, ..Default::default() };
        historical.record(DnsClassification::Unknown);
        assert!(historical.use_system());
        historical.record(DnsClassification::Public);
        assert!(!historical.use_system());
        let fake = "198.18.0.43".parse().unwrap();
        let public = "2606:4700::1111".parse().unwrap();
        for answers in [vec![fake, public], vec![public, fake]] {
            assert_eq!(classify_system_dns(&answers), DnsClassification::FakeIp);
        }
        assert_eq!(classify_system_dns(&[public]), DnsClassification::Public);
        assert_eq!(classify_system_dns(&["172.19.0.1".parse().unwrap(), public]), DnsClassification::Unknown);
        assert_eq!(classify_system_dns(&[]), DnsClassification::Unknown);

        let mut probe = FakeIpProbe::default();
        probe.record(DnsClassification::FakeIp);
        probe.record(DnsClassification::Public);
        probe.record(DnsClassification::Unknown);
        probe.record(DnsClassification::Public);
        assert!(probe.detected);
        probe.record(DnsClassification::Public);
        assert!(!probe.detected);

        assert!(!decide_should_use_ech(EchRoutingMode::SmartAuto, &NetEnv {
            ipv4_unavailable: true, ..Default::default()
        }).0);
        assert!(!decide_should_use_ech(EchRoutingMode::SmartAuto, &NetEnv {
            upstream_fake_ip: true, ..Default::default()
        }).0);
    }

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
            (false, false)
        );
        assert_eq!(
            decide_should_use_ech(EchRoutingMode::SmartAuto, &sys_proxy_env),
            (false, false)
        );
        assert_eq!(
            decide_should_use_ech(EchRoutingMode::SmartAuto, &tun_env),
            (false, false)
        );

        for pref in ["ech_priority", "direct_only", " ECH_PRIORITY "] {
            let mode = EchRoutingMode::from_pref(pref);
            assert_eq!(mode.as_str(), "smart_auto");
            assert_eq!(decide_should_use_ech(mode, &direct_env), (false, false));
            assert_eq!(decide_should_use_ech(mode, &sys_proxy_env), (false, false));
            assert_eq!(decide_should_use_ech(mode, &tun_env), (false, false));
        }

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
            EchRoutingMode::SmartAuto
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
    fn test_force_direct_mode_routing_and_tun_physical_bind_contract() {
        assert_eq!(
            EchRoutingMode::from_pref("ech_force_direct"),
            EchRoutingMode::ForceDirect
        );
        assert_eq!(EchRoutingMode::ForceDirect.as_str(), "ech_force_direct");
        assert_eq!(EchRoutingMode::from_pref("ech_priority"), EchRoutingMode::SmartAuto);
        assert_eq!(EchRoutingMode::from_pref("direct_only"), EchRoutingMode::SmartAuto);

        let direct_env = NetEnv {
            local_ip: "192.168.1.50".to_string(),
            route_iface: "en0".to_string(),
            phys_iface: "en0".to_string(),
            phys_if_index: 4,
            ..Default::default()
        };
        let sys_proxy_env = NetEnv {
            sys_proxy: true,
            http_proxy: parse_http_proxy_addr("127.0.0.1:7897"),
            ..direct_env.clone()
        };
        let tun_env = NetEnv {
            local_ip: "198.18.0.1".to_string(),
            sys_proxy: true,
            tun_active: true,
            route_iface: "utun4".to_string(),
            phys_iface: "en0".to_string(),
            phys_if_index: 4,
            ..direct_env.clone()
        };
        let no_ipv4_env = NetEnv {
            ipv4_unavailable: true,
            ..direct_env.clone()
        };

        assert_eq!(
            decide_desktop_ech_route(EchRoutingMode::ForceDirect, &direct_env, false),
            (true, false)
        );
        assert_eq!(
            decide_desktop_ech_route(EchRoutingMode::ForceDirect, &sys_proxy_env, false),
            (true, false)
        );
        assert_eq!(
            decide_desktop_ech_route(EchRoutingMode::ForceDirect, &tun_env, true),
            (true, false)
        );
        assert_eq!(
            decide_desktop_ech_route(EchRoutingMode::ForceDirect, &tun_env, false),
            (false, true)
        );
        assert_eq!(
            decide_desktop_ech_route(EchRoutingMode::ForceDirect, &no_ipv4_env, true),
            (false, false)
        );

        let yielded_sub = format_status_subtitle_with_yield(
            true,
            EchRoutingMode::ForceDirect,
            false,
            &tun_env,
            "",
            true,
        );
        assert!(yielded_sub.contains("全局模式"));
        let active_sub = format_status_subtitle_with_yield(
            true,
            EchRoutingMode::ForceDirect,
            true,
            &tun_env,
            "104.18.10.118",
            false,
        );
        assert!(active_sub.contains("内置直连 en0"));
        assert_eq!(EchRoutingMode::from_pref(""), EchRoutingMode::SmartAuto);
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
            format_status_subtitle(true, EchRoutingMode::SmartAuto, false, &env, ""),
            "检测到代理/VPN · 已优先走代理通道"
        );
        assert_eq!(
            format_status_subtitle(true, EchRoutingMode::SmartAuto, false, &NetEnv { sys_proxy: false, ..env.clone() }, ""),
            "代理优先 · 使用系统代理或默认网络（不自动启用内置直连）"
        );
        assert_eq!(
            format_status_subtitle(true, EchRoutingMode::ForceDirect, true, &NetEnv { sys_proxy: false, ..env }, "104.16.132.229"),
            "已开启直连 (en0 · 固定边缘 104.16.132.229)"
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

    #[test]
    fn attachment_route_follows_webview2_launch_route() {
        // Gateway down: never through it.
        assert!(!attachment_route_via_gateway(0, None));
        assert!(!attachment_route_via_gateway(0, Some(9000)));
        // WebView2 launched on the system route: stay off the gateway even after it came up later.
        assert!(!attachment_route_via_gateway(9000, Some(0)));
        // WebView2 launched through the gateway (or not launched yet): use the gateway.
        assert!(attachment_route_via_gateway(9000, Some(9000)));
        assert!(attachment_route_via_gateway(9000, None));
    }

    #[test]
    fn test_windows_dns_canonicalization_is_sorted_and_updates_net_env_signature() {
        let entries_a = vec![
            ("v4:{BBBB}".to_string(), "".to_string(), "192.168.1.1".to_string()),
            ("v4:{empty}".to_string(), "  ".to_string(), "".to_string()),
            ("v4:{AAAA}".to_string(), "198.18.0.2".to_string(), "192.168.1.1".to_string()),
        ];
        let entries_b = vec![
            ("v4:{aaaa}".to_string(), "198.18.0.2".to_string(), "192.168.1.1".to_string()),
            ("v4:{bbbb}".to_string(), "".to_string(), "192.168.1.1".to_string()),
        ];
        let c1 = canonicalize_windows_dns_entries("", "", &entries_a);
        let c2 = canonicalize_windows_dns_entries("", "", &entries_b);
        assert_eq!(c1, c2);
        assert_eq!(c1, "v4:{aaaa}:198.18.0.2/192.168.1.1;v4:{bbbb}:/192.168.1.1");

        let changed = canonicalize_windows_dns_entries(
            "",
            "",
            &[("v4:{aaaa}".to_string(), "8.8.8.8".to_string(), "192.168.1.1".to_string())],
        );
        let env1 = NetEnv {
            local_ip: "192.168.1.15".to_string(),
            dns_configuration: c1,
            ..Default::default()
        };
        let env2 = NetEnv {
            local_ip: "192.168.1.15".to_string(),
            dns_configuration: changed,
            ..Default::default()
        };
        assert_ne!(env1.signature(), env2.signature());
        assert_ne!(env1.route_watch_signature(), env2.route_watch_signature());

        // Volatile ARP gateway_identity changes must NOT perturb route_watch_signature (prevents
        // phantom Windows NET/NetworkChanged storms every 5-15 minutes when ARP ages out).
        let env_arp_a = NetEnv {
            local_ip: "192.168.1.15".to_string(),
            network_identity: "7:[aa, bb, cc, dd, ee, ff]".to_string(),
            ..Default::default()
        };
        let env_arp_b = NetEnv {
            local_ip: "192.168.1.15".to_string(),
            network_identity: String::new(),
            ..Default::default()
        };
        assert_eq!(env_arp_a.route_watch_signature(), env_arp_b.route_watch_signature());
        // Windows/Linux change detection (reconcile / refresh_status_snapshot) must ignore the same
        // neighbour-table churn; macOS keeps its stable NWPath identity in the signature.
        if cfg!(target_os = "macos") {
            assert_ne!(env_arp_a.signature(), env_arp_b.signature());
        } else {
            assert_eq!(env_arp_a.signature(), env_arp_b.signature());
        }

        // Windows TUN adapter detection covers Wintun/WireGuard/Tailscale/Sing-box/Clash/OpenVPN
        // without flagging standard Ethernet/Wi-Fi adapters.
        assert!(is_windows_tun_adapter_metadata(131, "Ethernet", "Tunnel"));
        assert!(is_windows_tun_adapter_metadata(53, "Meta", "Wintun Userspace Tunnel"));
        assert!(is_windows_tun_adapter_metadata(6, "WireGuard", "WireGuard Tunnel"));
        assert!(is_windows_tun_adapter_metadata(6, "Tailscale", "Tailscale Tunnel"));
        assert!(is_windows_tun_adapter_metadata(6, "sing-box", "singtun"));
        assert!(!is_windows_tun_adapter_metadata(6, "Ethernet", "Intel(R) Ethernet Controller I225-V"));
        assert!(!is_windows_tun_adapter_metadata(71, "WLAN", "Intel(R) Wi-Fi 6E AX211"));
    }

    #[test]
    fn co_route_cache_preserves_benign_dual_stack_until_verify_loop_escalation() {
        let mut cache = CoRouteProbeCache::default();
        cache.reset("sig-nrt-dual-stack".to_string());

        // 0. Transient network/proxy timeout (`forum_ok == false`) MUST NOT poison `healed` or escalation budget
        let timeout_summary = lindo_ech::net_probe::PathProbeSummary {
            forum_ok: false,
            challenge_ok: false,
            forum_err: Some("timeout".to_string()),
            challenge_err: Some("timeout".to_string()),
            ..Default::default()
        };
        assert!(!cache.record_summary(&timeout_summary, true, true));
        assert_eq!(cache.healed, None);
        assert!(!cache.dual_stack_escalated);

        let benign_summary = lindo_ech::net_probe::PathProbeSummary {
            forum_ok: true,
            forum_colo: Some("NRT".to_string()),
            forum_loc: Some("JP".to_string()),
            challenge_ok: true,
            challenge_colo: Some("NRT".to_string()),
            challenge_loc: Some("JP".to_string()),
            egress_ip_match: Some(false),
            dual_stack_mismatch: true,
            colo_match: Some(true),
            same_colo_dual_stack: true,
            raw_egress_split_or_blocked: false,
            co_route_healed: false,
            ..Default::default()
        };

        // 1. `system_default` / unattachable inspection (`can_attach_gateway == false`) records split
        //    observation without latching `healed = Some(false)` or `dual_stack_escalated = true`,
        //    so switching to `smart_auto` on the same signature can still escalate and heal!
        assert!(cache.record_summary(&benign_summary, false, false));
        assert_eq!(cache.healed, None);
        assert!(cache.same_colo_dual_stack);
        assert!(!cache.dual_stack_escalated);

        // 2. Normal `smart_auto` probe (`escalated_dual_stack == false`): leaves `dual_stack_escalated == false`
        assert!(cache.record_summary(&benign_summary, false, true));
        assert_eq!(cache.healed, Some(false));
        assert!(cache.same_colo_dual_stack);
        assert!(!cache.cross_route_split);
        assert!(!cache.dual_stack_escalated);

        // 3. Escalation on real verify loop when SNI sniffer blocks unification -> latches `dual_stack_escalated`
        assert!(cache.record_summary(&benign_summary, true, true));
        assert_eq!(cache.healed, Some(false));
        assert!(cache.same_colo_dual_stack);
        assert!(cache.dual_stack_escalated);

        // 4. Network change resets escalation latch cleanly and records healed state
        cache.reset("sig-nrt-healable".to_string());
        let healed_summary = lindo_ech::net_probe::PathProbeSummary {
            egress_ip_match: Some(true),
            dual_stack_mismatch: false,
            co_route_healed: true,
            ..benign_summary
        };
        assert!(cache.record_summary(&healed_summary, true, true));
        assert_eq!(cache.healed, Some(true));
        assert!(!cache.same_colo_dual_stack);
        assert!(!cache.cross_route_split);
        assert!(cache.dual_stack_escalated);
    }

    #[test]
    fn diagnose_verify_loop_egress_guards_unresolvable_sys_proxy_and_rejects_malformed_hosts() {
        let skipped_missing = diagnose_verify_loop_egress_for_host(true, None, None);
        assert_eq!(skipped_missing["skipped"], true);
        assert_eq!(skipped_missing["reason"], "unresolvable_system_proxy");
        assert!(skipped_missing["hintZh"].is_null());

        let skipped_malformed_scheme =
            diagnose_verify_loop_egress_for_host(true, Some("http://127.0.0.1"), Some(7890));
        assert_eq!(skipped_malformed_scheme["skipped"], true);

        let skipped_unmatched_bracket =
            diagnose_verify_loop_egress_for_host(true, Some("[2001:db8::1"), Some(7890));
        assert_eq!(skipped_unmatched_bracket["skipped"], true);
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn test_macos_scdynamicstore_plist_digest_handles_binary_date_nan_and_long_payloads() {
        extern "C" {
            fn lindo_macos_test_dns_digest_safety() -> i32;
        }
        assert_eq!(unsafe { lindo_macos_test_dns_digest_safety() }, 0);
    }
}
