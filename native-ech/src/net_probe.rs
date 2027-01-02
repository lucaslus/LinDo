//! Privacy-safe two-path network environment probe (`direct_ech` vs `system_route`).
//!
//! Uses only Cloudflare `/cdn-cgi/trace` (zero cookies, zero Discourse application traffic,
//! zero Turnstile trigger) and a TLS-only handshake to `github.com:443`.
//!
//! Invariants:
//! - Never mutates global `net_bind` (`BYPASS_VPN` / `PHYSICAL_NET_HANDLE`), `DohResolver` caches,
//!   `stickyIp`, or pooled HTTP/2 sessions.
//! - Compares `forum.ip` and `challenge.ip` strictly in memory to compute `egress_ip_match` and
//!   `dual_stack_mismatch`; raw IP addresses are NEVER stored in the returned report or logs.
//! - Hard total budget capped at `<= 4.5s`.

use std::net::{IpAddr, SocketAddr};
use std::pin::Pin;
use std::sync::Arc;
use std::time::{Duration, Instant};

use boring2::ssl::{SslConnector, SslMethod, SslVerifyMode, SslVersion};
use boring2::x509::store::X509StoreBuilder;
use boring2::x509::X509;
use serde::{Deserialize, Serialize};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::time::timeout;
use tokio_boring2::SslStream;

use crate::doh::{self, CURATED_CF_IPS, QTYPE_A, QTYPE_HTTPS};
use crate::net_bind;
use crate::proxy::{self, SystemProxySpec};

const PROBE_TOTAL_BUDGET: Duration = Duration::from_millis(5200);
const PROBE_STEP_TIMEOUT: Duration = Duration::from_millis(2200);
const PROBE_IO_TIMEOUT: Duration = Duration::from_millis(2000);

#[derive(Debug, Clone)]
pub struct NetProbeOptions {
    pub phys_handle: u64,
    pub tun_active: bool,
    pub can_bind_phys: bool,
    pub system_proxy_spec: SystemProxySpec,
    pub third_party_proxy_spec: SystemProxySpec,
    pub listen_port: u16,
    pub allow_co_route_heal: bool,
    pub escalate_same_colo_dual_stack: bool,
}

impl Default for NetProbeOptions {
    fn default() -> Self {
        Self {
            phys_handle: 0,
            tun_active: false,
            can_bind_phys: false,
            system_proxy_spec: SystemProxySpec::Direct,
            third_party_proxy_spec: SystemProxySpec::Direct,
            listen_port: 0,
            allow_co_route_heal: false,
            escalate_same_colo_dual_stack: false,
        }
    }
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PathProbeSummary {
    pub forum_ok: bool,
    pub forum_rtt_ms: Option<u64>,
    pub forum_colo: Option<String>,
    pub forum_loc: Option<String>,
    pub forum_err: Option<String>,
    pub forum_tls_reset: bool,
    pub ech_accepted: bool,
    pub challenge_ok: bool,
    pub challenge_rtt_ms: Option<u64>,
    pub challenge_colo: Option<String>,
    #[serde(default)]
    pub challenge_loc: Option<String>,
    pub challenge_err: Option<String>,
    pub challenge_tls_reset: bool,
    pub github_ok: bool,
    pub github_rtt_ms: Option<u64>,
    pub egress_ip_match: Option<bool>,
    pub dual_stack_mismatch: bool,
    pub colo_match: Option<bool>,
    #[serde(default)]
    pub same_colo_dual_stack: bool,
    #[serde(default)]
    pub raw_egress_split_or_blocked: bool,
    #[serde(default)]
    pub co_route_healed: bool,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct NetProbeReport {
    pub elapsed_ms: u64,
    pub direct_ech: PathProbeSummary,
    pub system_route: PathProbeSummary,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub(crate) struct ParsedTrace {
    pub ip: Option<String>,
    pub colo: Option<String>,
    pub loc: Option<String>,
    pub tls: Option<String>,
}

pub(crate) fn parse_cdn_cgi_trace(body: &str) -> ParsedTrace {
    let mut out = ParsedTrace::default();
    for line in body.lines() {
        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        let key = k.trim();
        let val = v.trim();
        if val.is_empty() {
            continue;
        }
        match key {
            "ip" => out.ip = Some(val.to_string()),
            "colo" => out.colo = Some(val.to_ascii_uppercase()),
            "loc" => out.loc = Some(val.to_ascii_uppercase()),
            "tls" => out.tls = Some(val.to_string()),
            _ => {}
        }
    }
    out
}

pub(crate) fn is_tls_reset_error(msg: &str) -> bool {
    let low = msg.to_ascii_lowercase();
    low.contains("os error 104")
        || low.contains("connection reset")
        || low.contains("econnreset")
        || low.contains("unexpected eof")
        || low.contains("broken pipe")
}

pub(crate) fn classify_probe_error(msg: &str) -> &'static str {
    let low = msg.to_ascii_lowercase();
    if is_tls_reset_error(&low) {
        "tls_reset"
    } else if low.contains("dns_nxdomain") {
        "dns_nxdomain"
    } else if low.contains("timeout") || low.contains("timed out") {
        "timeout"
    } else if low.contains("upstream proxy rejected") {
        "proxy_rejected"
    } else if low.contains("bind") || low.contains("eperm") || low.contains("permission denied") {
        "bind_denied"
    } else {
        "connect_failed"
    }
}

/// Computes privacy-safe egress comparison flags in memory without retaining IP addresses.
pub(crate) fn compare_egress_ips(
    forum_ip: Option<&str>,
    challenge_ip: Option<&str>,
) -> (Option<bool>, bool) {
    let (Some(a), Some(b)) = (forum_ip, challenge_ip) else {
        return (None, false);
    };
    let parsed_a = a.trim().parse::<IpAddr>().ok();
    let parsed_b = b.trim().parse::<IpAddr>().ok();
    match (parsed_a, parsed_b) {
        (Some(ia), Some(ib)) => {
            let dual_stack_mismatch = ia.is_ipv4() != ib.is_ipv4();
            (Some(ia == ib), dual_stack_mismatch)
        }
        _ => (Some(a.trim().eq_ignore_ascii_case(b.trim())), false),
    }
}

/// Identifies a benign single-node dual-stack egress (`linux.do` IPv4-only `A` record +
/// `challenges.cloudflare.com` dual-stack `AAAA` record terminating at the exact same Cloudflare
/// data center `colo` and identical non-empty GeoIP `loc`).
///
/// Fail-closed: if either `forum_loc` or `challenge_loc` is missing/empty or differs (e.g. a
/// domestic `CN` leak or cross-country tunnel sharing an Anycast PoP), returns `false` so
/// co-routing probes immediately.
pub fn is_benign_same_colo_dual_stack(summary: &PathProbeSummary) -> bool {
    if !summary.forum_ok
        || !summary.challenge_ok
        || !summary.dual_stack_mismatch
        || summary.colo_match != Some(true)
    {
        return false;
    }
    let Some(f_loc) = summary
        .forum_loc
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    else {
        return false;
    };
    let Some(c_loc) = summary
        .challenge_loc
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    else {
        return false;
    };
    f_loc.eq_ignore_ascii_case(c_loc)
}

fn build_probe_tls_connector() -> Result<Arc<SslConnector>, String> {
    build_probe_tls_connector_with_extra_roots(&[])
}

fn build_probe_tls_connector_with_extra_roots(
    extra_roots: &[X509],
) -> Result<Arc<SslConnector>, String> {
    let mut builder = SslConnector::builder(SslMethod::tls_client())
        .map_err(|e| format!("probe ssl builder: {e}"))?;
    builder.set_verify(SslVerifyMode::PEER);
    let mut store = X509StoreBuilder::new().map_err(|e| format!("probe store: {e}"))?;
    for der in webpki_root_certs::TLS_SERVER_ROOT_CERTS {
        if let Ok(cert) = X509::from_der(der) {
            let _ = store.add_cert(cert);
        }
    }
    for cert in extra_roots {
        let _ = store.add_cert(cert.clone());
    }
    builder
        .set_verify_cert_store(store.build())
        .map_err(|e| format!("probe set verify store: {e}"))?;
    let _ = builder.set_min_proto_version(Some(SslVersion::TLS1_2));
    let _ = builder.set_max_proto_version(Some(SslVersion::TLS1_3));
    let _ = builder.set_alpn_protos(b"\x08http/1.1");
    Ok(Arc::new(builder.build()))
}

struct TraceAttemptResult {
    ok: bool,
    rtt_ms: Option<u64>,
    trace: ParsedTrace,
    ech_accepted: bool,
    err_kind: Option<String>,
    tls_reset: bool,
}

async fn fetch_trace_over_stream(
    connector: &SslConnector,
    tcp: TcpStream,
    host: &str,
    ech_config_list: Option<&[u8]>,
    allow_head_fallback: bool,
    started: Instant,
) -> TraceAttemptResult {
    let mut cfg = match connector.configure() {
        Ok(c) => c,
        Err(e) => {
            let msg = e.to_string();
            return TraceAttemptResult {
                ok: false,
                rtt_ms: None,
                trace: ParsedTrace::default(),
                ech_accepted: false,
                err_kind: Some(classify_probe_error(&msg).to_string()),
                tls_reset: is_tls_reset_error(&msg),
            };
        }
    };
    cfg.set_verify_hostname(true);
    if let Some(ech) = ech_config_list.filter(|b| !b.is_empty()) {
        if let Err(e) = cfg.set_ech_config_list(ech) {
            let msg = e.to_string();
            return TraceAttemptResult {
                ok: false,
                rtt_ms: None,
                trace: ParsedTrace::default(),
                ech_accepted: false,
                err_kind: Some(classify_probe_error(&msg).to_string()),
                tls_reset: false,
            };
        }
    }
    let ssl = match cfg.into_ssl(host) {
        Ok(s) => s,
        Err(e) => {
            let msg = e.to_string();
            return TraceAttemptResult {
                ok: false,
                rtt_ms: None,
                trace: ParsedTrace::default(),
                ech_accepted: false,
                err_kind: Some(classify_probe_error(&msg).to_string()),
                tls_reset: false,
            };
        }
    };
    let mut tls = match SslStream::new(ssl, tcp) {
        Ok(s) => s,
        Err(e) => {
            let msg = e.to_string();
            return TraceAttemptResult {
                ok: false,
                rtt_ms: None,
                trace: ParsedTrace::default(),
                ech_accepted: false,
                err_kind: Some(classify_probe_error(&msg).to_string()),
                tls_reset: false,
            };
        }
    };
    match timeout(PROBE_STEP_TIMEOUT, Pin::new(&mut tls).connect()).await {
        Ok(Ok(())) => {}
        Ok(Err(e)) => {
            let msg = e.to_string();
            return TraceAttemptResult {
                ok: false,
                rtt_ms: None,
                trace: ParsedTrace::default(),
                ech_accepted: false,
                err_kind: Some(classify_probe_error(&msg).to_string()),
                tls_reset: is_tls_reset_error(&msg),
            };
        }
        Err(_) => {
            return TraceAttemptResult {
                ok: false,
                rtt_ms: None,
                trace: ParsedTrace::default(),
                ech_accepted: false,
                err_kind: Some("timeout".to_string()),
                tls_reset: false,
            };
        }
    }
    let ech_accepted = tls.ssl().ech_accepted();
    let req = format!(
        "GET /cdn-cgi/trace HTTP/1.1\r\nHost: {host}\r\nUser-Agent: Mozilla/5.0\r\nAccept: text/plain\r\nConnection: close\r\n\r\n"
    );
    if let Err(e) = timeout(PROBE_IO_TIMEOUT, async {
        tls.write_all(req.as_bytes()).await?;
        tls.flush().await
    })
    .await
    .unwrap_or_else(|_| Err(std::io::Error::new(std::io::ErrorKind::TimedOut, "write timeout")))
    {
        let msg = e.to_string();
        return TraceAttemptResult {
            ok: false,
            rtt_ms: None,
            trace: ParsedTrace::default(),
            ech_accepted,
            err_kind: Some(classify_probe_error(&msg).to_string()),
            tls_reset: is_tls_reset_error(&msg),
        };
    }

    let mut raw = Vec::with_capacity(2048);
    let read_res = timeout(PROBE_IO_TIMEOUT, async {
        let mut tmp = [0u8; 2048];
        loop {
            match tls.read(&mut tmp).await {
                Ok(0) => break Ok(()),
                Ok(n) => {
                    raw.extend_from_slice(&tmp[..n]);
                    if raw.len() > 16_384 {
                        break Ok(());
                    }
                }
                Err(e) => break Err(e),
            }
        }
    })
    .await;
    if raw.is_empty() {
        let msg = match read_res {
            Ok(Err(e)) => e.to_string(),
            Err(_) => "read timeout".to_string(),
            Ok(Ok(())) => "unexpected eof".to_string(),
        };
        return TraceAttemptResult {
            ok: false,
            rtt_ms: None,
            trace: ParsedTrace::default(),
            ech_accepted,
            err_kind: Some(classify_probe_error(&msg).to_string()),
            tls_reset: is_tls_reset_error(&msg),
        };
    }
    let rtt_ms = Some(started.elapsed().as_millis() as u64);
    if let Ok(body_bytes) = doh::extract_http1_body(&raw) {
        let body = String::from_utf8_lossy(&body_bytes);
        let trace = parse_cdn_cgi_trace(&body);
        if trace.ip.is_some() || trace.colo.is_some() {
            return TraceAttemptResult {
                ok: true,
                rtt_ms,
                trace,
                ech_accepted,
                err_kind: None,
                tls_reset: false,
            };
        }
    }
    // Fallback for Cloudflare edge hosts where `/cdn-cgi/trace` may return non-200:
    // extract `cf-ray` colo suffix (`<hex>-<COLO>`) from HTTP headers if present.
    if allow_head_fallback {
        if let Some(hdr_end) = raw.windows(4).position(|w| w == b"\r\n\r\n") {
            let head = String::from_utf8_lossy(&raw[..hdr_end]);
            let status_line = head.lines().next().unwrap_or("");
            if status_line.starts_with("HTTP/1.") {
                let mut trace = ParsedTrace::default();
                for line in head.lines().skip(1) {
                    if let Some((k, v)) = line.split_once(':') {
                        if k.trim().eq_ignore_ascii_case("cf-ray") {
                            if let Some((_, colo)) = v.trim().rsplit_once('-') {
                                if !colo.is_empty() {
                                    trace.colo = Some(colo.trim().to_ascii_uppercase());
                                }
                            }
                        }
                    }
                }
                return TraceAttemptResult {
                    ok: true,
                    rtt_ms,
                    trace,
                    ech_accepted,
                    err_kind: None,
                    tls_reset: false,
                };
            }
        }
    }
    TraceAttemptResult {
        ok: false,
        rtt_ms,
        trace: ParsedTrace::default(),
        ech_accepted,
        err_kind: Some("http_invalid".to_string()),
        tls_reset: false,
    }
}

async fn probe_tls_handshake_only(
    connector: &SslConnector,
    tcp: TcpStream,
    host: &str,
    started: Instant,
) -> (bool, Option<u64>) {
    let Ok(cfg) = connector.configure() else {
        return (false, None);
    };
    let Ok(ssl) = cfg.into_ssl(host) else {
        return (false, None);
    };
    let Ok(mut tls) = SslStream::new(ssl, tcp) else {
        return (false, None);
    };
    match timeout(PROBE_STEP_TIMEOUT, Pin::new(&mut tls).connect()).await {
        Ok(Ok(())) => (true, Some(started.elapsed().as_millis() as u64)),
        _ => (false, None),
    }
}

async fn probe_direct_ech_path(
    connector: Arc<SslConnector>,
    opts: &NetProbeOptions,
) -> PathProbeSummary {
    let bind_handle = if opts.tun_active && opts.phys_handle > 0 && opts.can_bind_phys {
        Some(opts.phys_handle)
    } else {
        None
    };

    if opts.tun_active && bind_handle.is_none() {
        return PathProbeSummary {
            forum_err: Some("bind_denied".to_string()),
            challenge_err: Some("bind_denied".to_string()),
            ..PathProbeSummary::default()
        };
    }

    let forum_fut = {
        let connector = Arc::clone(&connector);
        async move {
            let started = Instant::now();
            let (ech_list, mut ips) = match doh::probe_doh_query_isolated(
                "linux.do",
                QTYPE_HTTPS,
                bind_handle,
                Duration::from_millis(1800),
            )
            .await
            {
                Ok(parsed) => {
                    let ech = parsed.ech_configs.into_iter().next().unwrap_or_default();
                    let mut cands = parsed.ipv4_hints;
                    for &ip in CURATED_CF_IPS {
                        if !cands.contains(&ip) {
                            cands.push(ip);
                        }
                    }
                    (ech, cands)
                }
                Err(e) => {
                    return TraceAttemptResult {
                        ok: false,
                        rtt_ms: None,
                        trace: ParsedTrace::default(),
                        ech_accepted: false,
                        err_kind: Some(classify_probe_error(&e).to_string()),
                        tls_reset: is_tls_reset_error(&e),
                    };
                }
            };
            if ips.is_empty() {
                ips.extend_from_slice(CURATED_CF_IPS);
            }
            let mut last_res = TraceAttemptResult {
                ok: false,
                rtt_ms: None,
                trace: ParsedTrace::default(),
                ech_accepted: false,
                err_kind: Some("connect_failed".to_string()),
                tls_reset: false,
            };
            for &ip in ips.iter().take(2) {
                let addr = SocketAddr::new(IpAddr::V4(ip), 443);
                match net_bind::connect_tcp_explicit(addr, PROBE_STEP_TIMEOUT, bind_handle).await {
                    Ok((tcp, _)) => {
                        let res = fetch_trace_over_stream(
                            &connector,
                            tcp,
                            "linux.do",
                            if ech_list.is_empty() {
                                None
                            } else {
                                Some(ech_list.as_slice())
                            },
                            false,
                            started,
                        )
                        .await;
                        if res.ok {
                            return res;
                        }
                        last_res = res;
                    }
                    Err(e) => {
                        let msg = e.to_string();
                        last_res = TraceAttemptResult {
                            ok: false,
                            rtt_ms: None,
                            trace: ParsedTrace::default(),
                            ech_accepted: false,
                            err_kind: Some(classify_probe_error(&msg).to_string()),
                            tls_reset: is_tls_reset_error(&msg),
                        };
                    }
                }
            }
            last_res
        }
    };

    let challenge_fut = {
        let connector = Arc::clone(&connector);
        async move {
            let started = Instant::now();
            let ips = match doh::probe_doh_query_isolated(
                "challenges.cloudflare.com",
                QTYPE_A,
                bind_handle,
                Duration::from_millis(1800),
            )
            .await
            {
                Ok(parsed) => parsed.ipv4,
                Err(e) => {
                    return TraceAttemptResult {
                        ok: false,
                        rtt_ms: None,
                        trace: ParsedTrace::default(),
                        ech_accepted: false,
                        err_kind: Some(classify_probe_error(&e).to_string()),
                        tls_reset: is_tls_reset_error(&e),
                    };
                }
            };
            let mut last_res = TraceAttemptResult {
                ok: false,
                rtt_ms: None,
                trace: ParsedTrace::default(),
                ech_accepted: false,
                err_kind: Some("connect_failed".to_string()),
                tls_reset: false,
            };
            for &ip in ips.iter().take(2) {
                let addr = SocketAddr::new(IpAddr::V4(ip), 443);
                match net_bind::connect_tcp_explicit(addr, PROBE_STEP_TIMEOUT, bind_handle).await {
                    Ok((tcp, _)) => {
                        let res = fetch_trace_over_stream(
                            &connector,
                            tcp,
                            "challenges.cloudflare.com",
                            None,
                            true,
                            started,
                        )
                        .await;
                        if res.ok {
                            return res;
                        }
                        last_res = res;
                    }
                    Err(e) => {
                        let msg = e.to_string();
                        last_res = TraceAttemptResult {
                            ok: false,
                            rtt_ms: None,
                            trace: ParsedTrace::default(),
                            ech_accepted: false,
                            err_kind: Some(classify_probe_error(&msg).to_string()),
                            tls_reset: is_tls_reset_error(&msg),
                        };
                    }
                }
            }
            last_res
        }
    };

    let github_fut = {
        let connector = Arc::clone(&connector);
        let third_party_spec = opts.third_party_proxy_spec.clone();
        let listen_port = opts.listen_port;
        async move {
            let started = Instant::now();
            let tcp_res = if bind_handle.is_none()
                && !matches!(third_party_spec, SystemProxySpec::Direct)
            {
                proxy::connect_passthrough_with_spec_raw(
                    "github.com",
                    443,
                    &third_party_spec,
                    listen_port,
                )
                .await
            } else {
                proxy::connect_direct_tcp("github.com", 443).await
            };
            match tcp_res {
                Ok(tcp) => probe_tls_handshake_only(&connector, tcp, "github.com", started).await,
                Err(_) => (false, None),
            }
        }
    };

    let (forum, challenge, (github_ok, github_rtt_ms)) =
        tokio::join!(forum_fut, challenge_fut, github_fut);
    summarize_path(forum, challenge, github_ok, github_rtt_ms)
}

async fn probe_system_route_core(
    connector: Arc<SslConnector>,
    spec: SystemProxySpec,
    listen_port: u16,
    include_github: bool,
    allow_co_route_heal: bool,
    escalate_same_colo_dual_stack: bool,
) -> PathProbeSummary {
    let forum_fut = {
        let connector = Arc::clone(&connector);
        let spec = spec.clone();
        async move {
            let started = Instant::now();
            match proxy::connect_passthrough_with_spec_raw("linux.do", 443, &spec, listen_port)
                .await
            {
                Ok(tcp) => {
                    fetch_trace_over_stream(&connector, tcp, "linux.do", None, false, started).await
                }
                Err(e) => TraceAttemptResult {
                    ok: false,
                    rtt_ms: None,
                    trace: ParsedTrace::default(),
                    ech_accepted: false,
                    err_kind: Some(classify_probe_error(&e).to_string()),
                    tls_reset: is_tls_reset_error(&e),
                },
            }
        }
    };

    let challenge_fut = {
        let connector = Arc::clone(&connector);
        let spec = spec.clone();
        async move {
            let started = Instant::now();
            match proxy::connect_passthrough_with_spec_raw(
                "challenges.cloudflare.com",
                443,
                &spec,
                listen_port,
            )
            .await
            {
                Ok(tcp) => {
                    fetch_trace_over_stream(
                        &connector,
                        tcp,
                        "challenges.cloudflare.com",
                        None,
                        true,
                        started,
                    )
                    .await
                }
                Err(e) => TraceAttemptResult {
                    ok: false,
                    rtt_ms: None,
                    trace: ParsedTrace::default(),
                    ech_accepted: false,
                    err_kind: Some(classify_probe_error(&e).to_string()),
                    tls_reset: is_tls_reset_error(&e),
                },
            }
        }
    };

    let github_fut = {
        let connector = Arc::clone(&connector);
        let spec = spec.clone();
        async move {
            if !include_github {
                return (false, None);
            }
            let started = Instant::now();
            match proxy::connect_passthrough_with_spec_raw("github.com", 443, &spec, listen_port)
                .await
            {
                Ok(tcp) => probe_tls_handshake_only(&connector, tcp, "github.com", started).await,
                Err(_) => (false, None),
            }
        }
    };

    let (forum, challenge, (github_ok, github_rtt_ms)) =
        tokio::join!(forum_fut, challenge_fut, github_fut);
    let initial_forum_ip = forum.trace.ip.clone();
    let mut summary = summarize_path(forum, challenge, github_ok, github_rtt_ms);

    // Self-verifying Challenge Egress Co-Routing probe:
    // - By default (`escalate_same_colo_dual_stack == false`), benign single-node dual-stack
    //   (`linux.do` IPv4 + `challenges.cloudflare.com` IPv6 terminating at the same Cloudflare
    //   `colo` without a `CN` vs non-`CN` leak) is left 100% untouched on the native browser
    //   stack, matching official Chrome/Safari behavior.
    // - True cross-route splits (`!challenge_ok`, same-family multi-IP mismatch, cross-colo
    //   dual-stack, or domestic IPv6 leak) immediately probe co-routing.
    // - When a real verification loop is observed (`escalate_same_colo_dual_stack == true`),
    //   same-colo dual-stack is also probed to unify IPv6 onto the proxy's IPv4 exit if possible.
    let same_colo_dual_stack = is_benign_same_colo_dual_stack(&summary);
    summary.same_colo_dual_stack = same_colo_dual_stack;
    let raw_split_or_blocked = summary.forum_ok
        && (!summary.challenge_ok
            || (!summary.dual_stack_mismatch && summary.egress_ip_match == Some(false))
            || (summary.dual_stack_mismatch && !same_colo_dual_stack));
    summary.raw_egress_split_or_blocked = raw_split_or_blocked;
    let should_attempt_co_route =
        raw_split_or_blocked || (escalate_same_colo_dual_stack && same_colo_dual_stack);

    if allow_co_route_heal
        && should_attempt_co_route
        && !matches!(spec, SystemProxySpec::Unresolvable(_))
    {
        // Re-verify 3-way parsed IP equality (`initial_forum_ip == f_res.ip == c_res.ip`) in memory
        // (without ever persisting raw IPs) AND strict WebPKI certificate hostname validation for
        // `challenges.cloudflare.com` over the `linux.do:443` tunnel.
        let forum_verify_fut = {
            let connector = Arc::clone(&connector);
            let spec = spec.clone();
            async move {
                let started = Instant::now();
                let tcp =
                    proxy::connect_passthrough_with_spec_raw("linux.do", 443, &spec, listen_port)
                        .await
                        .ok()?;
                let res =
                    fetch_trace_over_stream(&connector, tcp, "linux.do", None, false, started)
                        .await;
                res.ok.then_some(res)
            }
        };
        let co_route_fut = {
            let connector = Arc::clone(&connector);
            let spec = spec.clone();
            async move {
                let started = Instant::now();
                let tcp =
                    proxy::connect_passthrough_with_spec_raw("linux.do", 443, &spec, listen_port)
                        .await
                        .ok()?;
                let res = fetch_trace_over_stream(
                    &connector,
                    tcp,
                    "challenges.cloudflare.com",
                    None,
                    false,
                    started,
                )
                .await;
                res.ok.then_some(res)
            }
        };
        let (forum_ref, co_res) = tokio::join!(forum_verify_fut, co_route_fut);
        if let (Some(f_res), Some(c_res)) = (forum_ref, co_res) {
            let valid_parsed_ip = f_res
                .trace
                .ip
                .as_deref()
                .and_then(|s| s.trim().parse::<IpAddr>().ok())
                .is_some();
            let initial_matches_ref = match initial_forum_ip.as_deref() {
                Some(init_ip) => {
                    init_ip.trim().parse::<IpAddr>().is_ok()
                        && compare_egress_ips(Some(init_ip), f_res.trace.ip.as_deref())
                            == (Some(true), false)
                }
                None => true,
            };
            let (co_ip_match, co_dual_stack) =
                compare_egress_ips(f_res.trace.ip.as_deref(), c_res.trace.ip.as_deref());
            if valid_parsed_ip
                && initial_matches_ref
                && co_ip_match == Some(true)
                && !co_dual_stack
            {
                summary.co_route_healed = true;
                summary.challenge_ok = true;
                summary.challenge_rtt_ms = c_res.rtt_ms;
                summary.challenge_colo = c_res.trace.colo.clone();
                summary.challenge_loc = c_res.trace.loc.clone();
                summary.challenge_err = None;
                summary.challenge_tls_reset = false;
                summary.egress_ip_match = Some(true);
                summary.dual_stack_mismatch = false;
                summary.colo_match = match (&summary.forum_colo, &c_res.trace.colo) {
                    (Some(a), Some(b)) => Some(a.eq_ignore_ascii_case(b)),
                    _ => summary.colo_match,
                };
            }
        }
    }

    summary
}

async fn probe_system_route_path(
    connector: Arc<SslConnector>,
    opts: &NetProbeOptions,
) -> PathProbeSummary {
    probe_system_route_core(
        connector,
        opts.system_proxy_spec.clone(),
        opts.listen_port,
        true,
        opts.allow_co_route_heal,
        opts.escalate_same_colo_dual_stack,
    )
    .await
}

/// Lightweight background probe for system/proxy route egress consistency & co-route healing only
/// (skips `direct_ech` DoH/ECH and `github.com` probes so startup / route-change checks add zero
/// direct-NIC traffic).
pub async fn probe_system_co_route_only(
    system_proxy_spec: SystemProxySpec,
    listen_port: u16,
) -> Result<PathProbeSummary, String> {
    probe_system_co_route_with_options(system_proxy_spec, listen_port, false).await
}

pub async fn probe_system_co_route_with_options(
    system_proxy_spec: SystemProxySpec,
    listen_port: u16,
    escalate_same_colo_dual_stack: bool,
) -> Result<PathProbeSummary, String> {
    let connector = build_probe_tls_connector()?;
    match timeout(
        Duration::from_millis(4500),
        probe_system_route_core(
            connector,
            system_proxy_spec,
            listen_port,
            false,
            true,
            escalate_same_colo_dual_stack,
        ),
    )
    .await
    {
        Ok(summary) => Ok(summary),
        Err(_) => Ok(PathProbeSummary {
            forum_err: Some("timeout".to_string()),
            challenge_err: Some("timeout".to_string()),
            ..PathProbeSummary::default()
        }),
    }
}

/// Strictly read-only 2-connection `/cdn-cgi/trace` egress check (`allow_co_route_heal = false`)
/// for mobile/host-managed WebViews (Android `WebView` & HarmonyOS `ArkWeb`) that do not route
/// through the desktop `co_route_via_forum` gateway. Preserves raw `egress_ip_match` and
/// `dual_stack_mismatch` without opening extra co-route sockets.
pub async fn probe_system_egress_readonly(
    system_proxy_spec: SystemProxySpec,
    listen_port: u16,
) -> Result<PathProbeSummary, String> {
    let connector = build_probe_tls_connector()?;
    match timeout(
        Duration::from_millis(4500),
        probe_system_route_core(
            connector,
            system_proxy_spec,
            listen_port,
            false,
            false,
            false,
        ),
    )
    .await
    {
        Ok(summary) => Ok(summary),
        Err(_) => Ok(PathProbeSummary {
            forum_err: Some("timeout".to_string()),
            challenge_err: Some("timeout".to_string()),
            ..PathProbeSummary::default()
        }),
    }
}

fn summarize_path(
    forum: TraceAttemptResult,
    challenge: TraceAttemptResult,
    github_ok: bool,
    github_rtt_ms: Option<u64>,
) -> PathProbeSummary {
    let (egress_ip_match, dual_stack_mismatch) =
        compare_egress_ips(forum.trace.ip.as_deref(), challenge.trace.ip.as_deref());
    let colo_match = match (&forum.trace.colo, &challenge.trace.colo) {
        (Some(a), Some(b)) => Some(a.eq_ignore_ascii_case(b)),
        _ => None,
    };
    PathProbeSummary {
        forum_ok: forum.ok,
        forum_rtt_ms: forum.rtt_ms,
        forum_colo: forum.trace.colo,
        forum_loc: forum.trace.loc,
        forum_err: forum.err_kind,
        forum_tls_reset: forum.tls_reset,
        ech_accepted: forum.ech_accepted,
        challenge_ok: challenge.ok,
        challenge_rtt_ms: challenge.rtt_ms,
        challenge_colo: challenge.trace.colo,
        challenge_loc: challenge.trace.loc,
        challenge_err: challenge.err_kind,
        challenge_tls_reset: challenge.tls_reset,
        github_ok,
        github_rtt_ms,
        egress_ip_match,
        dual_stack_mismatch,
        colo_match,
        same_colo_dual_stack: false,
        raw_egress_split_or_blocked: false,
        co_route_healed: false,
    }
}

pub async fn probe_network_environment(opts: NetProbeOptions) -> Result<NetProbeReport, String> {
    let connector = build_probe_tls_connector()?;
    let started = Instant::now();
    let run = async {
        let (direct_ech, system_route) = tokio::join!(
            probe_direct_ech_path(Arc::clone(&connector), &opts),
            probe_system_route_path(Arc::clone(&connector), &opts)
        );
        NetProbeReport {
            elapsed_ms: started.elapsed().as_millis() as u64,
            direct_ech,
            system_route,
        }
    };
    match timeout(PROBE_TOTAL_BUDGET, run).await {
        Ok(report) => Ok(report),
        Err(_) => Ok(NetProbeReport {
            elapsed_ms: started.elapsed().as_millis() as u64,
            direct_ech: PathProbeSummary {
                forum_err: Some("timeout".to_string()),
                challenge_err: Some("timeout".to_string()),
                ..PathProbeSummary::default()
            },
            system_route: PathProbeSummary {
                forum_err: Some("timeout".to_string()),
                challenge_err: Some("timeout".to_string()),
                ..PathProbeSummary::default()
            },
        }),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_cloudflare_trace_and_never_serializes_raw_ip() {
        let sample = "fl=512f12\nh=linux.do\nip=203.0.113.42\nts=1735000000.123\nvisit_scheme=https\ncolo=hkg\nloc=hk\ntls=TLSv1.3\n";
        let parsed = parse_cdn_cgi_trace(sample);
        assert_eq!(parsed.ip.as_deref(), Some("203.0.113.42"));
        assert_eq!(parsed.colo.as_deref(), Some("HKG"));
        assert_eq!(parsed.loc.as_deref(), Some("HK"));
        assert_eq!(parsed.tls.as_deref(), Some("TLSv1.3"));

        let summary = summarize_path(
            TraceAttemptResult {
                ok: true,
                rtt_ms: Some(45),
                trace: parsed.clone(),
                ech_accepted: true,
                err_kind: None,
                tls_reset: false,
            },
            TraceAttemptResult {
                ok: true,
                rtt_ms: Some(50),
                trace: ParsedTrace {
                    ip: Some("203.0.113.42".to_string()),
                    colo: Some("HKG".to_string()),
                    loc: Some("HK".to_string()),
                    tls: Some("TLSv1.3".to_string()),
                },
                ech_accepted: false,
                err_kind: None,
                tls_reset: false,
            },
            true,
            Some(90),
        );
        assert_eq!(summary.egress_ip_match, Some(true));
        assert!(!summary.dual_stack_mismatch);
        assert_eq!(summary.colo_match, Some(true));
        let serialized = serde_json::to_string(&summary).unwrap();
        assert!(
            !serialized.contains("203.0.113.42"),
            "probe summary must NEVER serialize raw client IP addresses"
        );
    }

    #[test]
    fn detects_egress_split_dual_stack_and_tls_reset() {
        assert_eq!(
            compare_egress_ips(Some("198.51.100.1"), Some("198.51.100.2")),
            (Some(false), false)
        );
        assert_eq!(
            compare_egress_ips(Some("198.51.100.1"), Some("2001:db8::1")),
            (Some(false), true)
        );
        assert_eq!(compare_egress_ips(Some("198.51.100.1"), None), (None, false));

        assert!(is_tls_reset_error("Connection reset by peer (os error 104)"));
        assert_eq!(
            classify_probe_error("upstream boringssl connect: unexpected eof"),
            "tls_reset"
        );
        assert_eq!(
            classify_probe_error("upstream proxy rejected CONNECT: 407"),
            "proxy_rejected"
        );
    }

    #[derive(Clone, Copy)]
    enum MockProxyBehavior {
        HealthySameIp,
        SplitHealableAnycast,
        BlockedChallengeHealableAnycast,
        CorporateMitmForgesConnectHostCert,
        SnifferOverridesSniToDifferentIp,
        SameColoDualStackHealableAnycast,
        SameColoDualStackSniSniffer,
        DomesticIpv6LeakSameColo,
        CrossColoDualStackSplit,
    }

    async fn spawn_mock_tls_connect_proxy(
        ca: Arc<crate::ca::CaAuthority>,
        behavior: MockProxyBehavior,
    ) -> (SocketAddr, Arc<std::sync::atomic::AtomicUsize>, tokio::task::JoinHandle<()>) {
        use boring2::ssl::{NameType, Ssl, SslAcceptor};
        use std::sync::atomic::{AtomicUsize, Ordering};
        use tokio::io::{AsyncBufReadExt, BufReader};
        use tokio::net::TcpListener;

        let count = Arc::new(AtomicUsize::new(0));
        let count_srv = Arc::clone(&count);
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();

        let handle = tokio::spawn(async move {
            while let Ok((stream, _)) = listener.accept().await {
                let ca = Arc::clone(&ca);
                let cnt = Arc::clone(&count_srv);
                tokio::spawn(async move {
                    let mut reader = BufReader::new(stream);
                    let mut req_line = String::new();
                    if reader.read_line(&mut req_line).await.unwrap_or(0) == 0 {
                        return;
                    }
                    cnt.fetch_add(1, Ordering::AcqRel);
                    let connect_target = req_line
                        .split_whitespace()
                        .nth(1)
                        .unwrap_or("")
                        .split(':')
                        .next()
                        .unwrap_or("")
                        .to_string();
                    loop {
                        let mut hdr = String::new();
                        if reader.read_line(&mut hdr).await.unwrap_or(0) == 0 || hdr == "\r\n" {
                            break;
                        }
                    }
                    let mut sock = reader.into_inner();
                    if matches!(behavior, MockProxyBehavior::BlockedChallengeHealableAnycast)
                        && connect_target == "challenges.cloudflare.com"
                    {
                        let _ = sock
                            .write_all(b"HTTP/1.1 200 Connection Established\r\n\r\n")
                            .await;
                        // Simulate domestic GFW SNI drop (`closed_before_reply`) right after CONNECT!
                        return;
                    }
                    if sock
                        .write_all(b"HTTP/1.1 200 Connection Established\r\n\r\n")
                        .await
                        .is_err()
                    {
                        return;
                    }

                    // Build base acceptor; select certificate either by CONNECT host (corporate MITM)
                    // or by TLS ClientHello SNI (real Cloudflare Anycast edge).
                    let default_leaf = ca.leaf_for_host(&connect_target).unwrap();
                    let mut builder =
                        SslAcceptor::mozilla_intermediate_v5(SslMethod::tls_server()).unwrap();
                    builder.set_certificate(&default_leaf.cert).unwrap();
                    builder.set_private_key(&default_leaf.key).unwrap();
                    let _ = builder.add_extra_chain_cert(ca.root_cert().clone());

                    let sni_seen = Arc::new(parking_lot::Mutex::new(String::new()));
                    let sni_cb = Arc::clone(&sni_seen);
                    let ca_cb = Arc::clone(&ca);
                    builder.set_servername_callback(move |ssl_ref, _| {
                        let sni = ssl_ref
                            .servername(NameType::HOST_NAME)
                            .unwrap_or("")
                            .to_string();
                        *sni_cb.lock() = sni.clone();
                        if !matches!(behavior, MockProxyBehavior::CorporateMitmForgesConnectHostCert)
                            && !sni.is_empty()
                        {
                            if let Ok(leaf) = ca_cb.leaf_for_host(&sni) {
                                let mut ctx_b =
                                    SslAcceptor::mozilla_intermediate_v5(SslMethod::tls_server())
                                        .unwrap();
                                let _ = ctx_b.set_certificate(&leaf.cert);
                                let _ = ctx_b.set_private_key(&leaf.key);
                                let _ = ctx_b.add_extra_chain_cert(ca_cb.root_cert().clone());
                                let _ = ssl_ref.set_ssl_context(ctx_b.build().context());
                            }
                        }
                        Ok(())
                    });

                    let acceptor = builder.build();
                    let ssl = Ssl::new(acceptor.context()).unwrap();
                    let Ok(mut tls) = SslStream::new(ssl, sock) else {
                        return;
                    };
                    if Pin::new(&mut tls).accept().await.is_err() {
                        return;
                    }
                    let mut http_buf = [0u8; 1024];
                    let _ = tls.read(&mut http_buf).await;
                    let sni = sni_seen.lock().clone();
                    let effective_host = if sni.is_empty() {
                        connect_target.as_str()
                    } else {
                        sni.as_str()
                    };
                    let (ip, colo, loc) = match behavior {
                        MockProxyBehavior::HealthySameIp => ("203.0.113.88", "NRT", "JP"),
                        MockProxyBehavior::SplitHealableAnycast => {
                            if connect_target == "linux.do" {
                                ("203.0.113.88", "NRT", "JP")
                            } else {
                                ("198.51.100.42", "SHA", "CN")
                            }
                        }
                        MockProxyBehavior::BlockedChallengeHealableAnycast => {
                            ("203.0.113.88", "NRT", "JP")
                        }
                        MockProxyBehavior::CorporateMitmForgesConnectHostCert => {
                            if connect_target == "linux.do" {
                                ("203.0.113.88", "NRT", "JP")
                            } else {
                                ("198.51.100.42", "SHA", "CN")
                            }
                        }
                        MockProxyBehavior::SnifferOverridesSniToDifferentIp => {
                            if effective_host == "linux.do" {
                                ("203.0.113.88", "NRT", "JP")
                            } else {
                                ("198.51.100.42", "SHA", "CN")
                            }
                        }
                        MockProxyBehavior::SameColoDualStackHealableAnycast => {
                            if connect_target == "linux.do" {
                                ("203.0.113.88", "NRT", "JP")
                            } else {
                                ("2001:db8:85a3::88", "NRT", "JP")
                            }
                        }
                        MockProxyBehavior::SameColoDualStackSniSniffer => {
                            if effective_host == "linux.do" {
                                ("203.0.113.88", "NRT", "JP")
                            } else {
                                ("2001:db8:85a3::88", "NRT", "JP")
                            }
                        }
                        MockProxyBehavior::DomesticIpv6LeakSameColo => {
                            if connect_target == "linux.do" {
                                ("203.0.113.88", "HKG", "HK")
                            } else {
                                ("2001:db8:4400::88", "HKG", "CN")
                            }
                        }
                        MockProxyBehavior::CrossColoDualStackSplit => {
                            if connect_target == "linux.do" {
                                ("203.0.113.88", "NRT", "JP")
                            } else {
                                ("2001:db8:9999::1", "LAX", "US")
                            }
                        }
                    };
                    let body = format!(
                        "h={effective_host}\nip={ip}\ncolo={colo}\nloc={loc}\ntls=TLSv1.3\n"
                    );
                    let resp = format!(
                        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                        body.len()
                    );
                    let _ = tls.write_all(resp.as_bytes()).await;
                    let _ = tls.shutdown().await;
                });
            }
        });

        (addr, count, handle)
    }

    #[tokio::test]
    async fn co_route_probe_heals_split_proxy_blocks_corporate_mitm_and_skips_healthy_proxy() {
        let (cert_pem, key_pem) = crate::ca::generate_root_ca_pem().unwrap();
        let ca = Arc::new(crate::ca::CaAuthority::from_pem(&cert_pem, &key_pem).unwrap());
        let connector =
            build_probe_tls_connector_with_extra_roots(std::slice::from_ref(ca.root_cert()))
                .unwrap();

        // A. Healthy consistent proxy: 0 extra co-route probes, stays untouched (`co_route_healed = false`)
        let (addr_ok, cnt_ok, task_ok) =
            spawn_mock_tls_connect_proxy(Arc::clone(&ca), MockProxyBehavior::HealthySameIp).await;
        let spec_ok = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_ok),
            bypass: Vec::new(),
        };
        let sum_ok =
            probe_system_route_core(Arc::clone(&connector), spec_ok, 0, false, true, false).await;
        assert!(sum_ok.forum_ok && sum_ok.challenge_ok);
        assert_eq!(sum_ok.egress_ip_match, Some(true));
        assert!(!sum_ok.raw_egress_split_or_blocked);
        assert!(!sum_ok.co_route_healed);
        assert_eq!(
            cnt_ok.load(std::sync::atomic::Ordering::Acquire),
            2,
            "healthy consistent proxy must not fire extra co-route connections"
        );
        task_ok.abort();

        // B1. Clash Rule split (`linux.do -> NRT`, `challenges.cloudflare.com -> domestic DIRECT`):
        // verified & healed (`co_route_healed = true`, `egress_ip_match = Some(true)`, `colo = NRT`)
        let (addr_split, _, task_split) = spawn_mock_tls_connect_proxy(
            Arc::clone(&ca),
            MockProxyBehavior::SplitHealableAnycast,
        )
        .await;
        let spec_split = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_split),
            bypass: Vec::new(),
        };
        let sum_split =
            probe_system_route_core(Arc::clone(&connector), spec_split, 0, false, true, false)
                .await;
        assert!(sum_split.forum_ok && sum_split.challenge_ok);
        assert!(sum_split.raw_egress_split_or_blocked);
        assert!(sum_split.co_route_healed);
        assert_eq!(sum_split.egress_ip_match, Some(true));
        assert_eq!(sum_split.challenge_colo.as_deref(), Some("NRT"));
        task_split.abort();

        // B2. Domestic GFW SNI drop on `challenges.cloudflare.com` (`closed_before_reply`):
        // verified & healed (`co_route_healed = true`, `challenge_ok = true`)
        let (addr_blk, _, task_blk) = spawn_mock_tls_connect_proxy(
            Arc::clone(&ca),
            MockProxyBehavior::BlockedChallengeHealableAnycast,
        )
        .await;
        let spec_blk = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_blk),
            bypass: Vec::new(),
        };
        let sum_blk =
            probe_system_route_core(Arc::clone(&connector), spec_blk, 0, false, true, false).await;
        assert!(sum_blk.forum_ok && sum_blk.challenge_ok);
        assert!(sum_blk.raw_egress_split_or_blocked);
        assert!(sum_blk.co_route_healed);
        assert_eq!(sum_blk.egress_ip_match, Some(true));
        task_blk.abort();

        // C. Corporate TLS-MITM proxy forging `CN=linux.do` based on CONNECT host:
        // X.509 hostname check rejects it -> `co_route_healed = false` (zero WebView cert error!)
        let (addr_mitm, _, task_mitm) = spawn_mock_tls_connect_proxy(
            Arc::clone(&ca),
            MockProxyBehavior::CorporateMitmForgesConnectHostCert,
        )
        .await;
        let spec_mitm = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_mitm),
            bypass: Vec::new(),
        };
        let sum_mitm =
            probe_system_route_core(Arc::clone(&connector), spec_mitm, 0, false, true, false).await;
        assert!(sum_mitm.raw_egress_split_or_blocked);
        assert!(!sum_mitm.co_route_healed);
        assert_eq!(sum_mitm.egress_ip_match, Some(false));
        task_mitm.abort();

        // D. Aggressive SNI-override sniffer (`parse-pure-ip: false`) routing by SNI anyway:
        // IP comparison detects `114.114.114.1 != 203.0.113.88` -> `co_route_healed = false`
        let (addr_sni, _, task_sni) = spawn_mock_tls_connect_proxy(
            Arc::clone(&ca),
            MockProxyBehavior::SnifferOverridesSniToDifferentIp,
        )
        .await;
        let spec_sni = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_sni),
            bypass: Vec::new(),
        };
        let sum_sni = probe_system_route_core(
            Arc::clone(&connector),
            spec_sni.clone(),
            0,
            false,
            true,
            false,
        )
        .await;
        assert!(sum_sni.raw_egress_split_or_blocked);
        assert!(!sum_sni.co_route_healed);
        assert_eq!(sum_sni.egress_ip_match, Some(false));

        // E. Unproxied / ineligible (`allow_co_route_heal = false`): never mutates or runs co-route probe
        let sum_disabled =
            probe_system_route_core(Arc::clone(&connector), spec_sni, 0, false, false, false).await;
        assert!(sum_disabled.raw_egress_split_or_blocked);
        assert!(!sum_disabled.co_route_healed);
        assert_eq!(sum_disabled.egress_ip_match, Some(false));
        task_sni.abort();

        // F1. Benign same-node dual-stack (`linux.do` IPv4 -> NRT/JP, `challenges.cloudflare.com`
        // IPv6 -> NRT/JP):
        // - Normal probe (`escalate_same_colo_dual_stack = false`): fires ONLY 2 connections,
        //   leaves route untouched (`co_route_healed = false`, `raw_egress_split_or_blocked = false`,
        //   `same_colo_dual_stack = true`) so native HTTP/2 + HTTP/3 + HSTS stay intact.
        // - Escalated probe on real verification loop (`escalate_same_colo_dual_stack = true`):
        //   verifies 3-way IPv4 alignment over `CONNECT linux.do:443` and heals cleanly!
        let (addr_ds, cnt_ds, task_ds) = spawn_mock_tls_connect_proxy(
            Arc::clone(&ca),
            MockProxyBehavior::SameColoDualStackHealableAnycast,
        )
        .await;
        let spec_ds = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_ds),
            bypass: Vec::new(),
        };
        let sum_ds_default = probe_system_route_core(
            Arc::clone(&connector),
            spec_ds.clone(),
            0,
            false,
            true,
            false,
        )
        .await;
        assert!(sum_ds_default.forum_ok && sum_ds_default.challenge_ok);
        assert!(sum_ds_default.same_colo_dual_stack);
        assert!(sum_ds_default.dual_stack_mismatch);
        assert_eq!(sum_ds_default.colo_match, Some(true));
        assert!(!sum_ds_default.raw_egress_split_or_blocked);
        assert!(!sum_ds_default.co_route_healed);
        assert_eq!(
            cnt_ds.load(std::sync::atomic::Ordering::Acquire),
            2,
            "benign same-colo dual-stack proxy must NOT fire extra co-route connections by default"
        );
        let serialized_ds = serde_json::to_string(&sum_ds_default).unwrap();
        assert!(
            !serialized_ds.contains("203.0.113.88") && !serialized_ds.contains("2001:db8"),
            "dual-stack probe summary must NEVER leak raw IPv4/IPv6 addresses"
        );

        let sum_ds_escalated =
            probe_system_route_core(Arc::clone(&connector), spec_ds, 0, false, true, true).await;
        assert!(sum_ds_escalated.co_route_healed);
        assert!(sum_ds_escalated.same_colo_dual_stack);
        assert_eq!(sum_ds_escalated.egress_ip_match, Some(true));
        assert!(!sum_ds_escalated.dual_stack_mismatch);
        task_ds.abort();

        // F2. Same-node dual-stack WITH upstream SNI sniffer (`override-destination: true`):
        // - Normal probe: 2 connections, untouched (`same_colo_dual_stack = true`).
        // - Escalated probe on verify loop: attempts co-route, detects SNI sniffer forced IPv6
        //   anyway, refuses false heal (`co_route_healed = false`), retains `same_colo_dual_stack = true`
        //   so Core surfaces accurate IPv6-disable guidance instead of "switch to Global mode".
        let (addr_ds_sni, cnt_ds_sni, task_ds_sni) = spawn_mock_tls_connect_proxy(
            Arc::clone(&ca),
            MockProxyBehavior::SameColoDualStackSniSniffer,
        )
        .await;
        let spec_ds_sni = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_ds_sni),
            bypass: Vec::new(),
        };
        let sum_ds_sni_default = probe_system_route_core(
            Arc::clone(&connector),
            spec_ds_sni.clone(),
            0,
            false,
            true,
            false,
        )
        .await;
        assert!(sum_ds_sni_default.same_colo_dual_stack);
        assert!(!sum_ds_sni_default.co_route_healed);
        assert_eq!(cnt_ds_sni.load(std::sync::atomic::Ordering::Acquire), 2);

        let sum_ds_sni_esc =
            probe_system_route_core(Arc::clone(&connector), spec_ds_sni, 0, false, true, true)
                .await;
        assert!(sum_ds_sni_esc.same_colo_dual_stack);
        assert!(!sum_ds_sni_esc.co_route_healed);
        assert!(sum_ds_sni_esc.dual_stack_mismatch);
        task_ds_sni.abort();

        // F3. Domestic IPv6 leak landing on same `HKG` Anycast PoP (`loc=HK` vs `loc=CN`):
        // NOT benign same-node dual-stack (`same_colo_dual_stack = false`), immediately healed!
        let (addr_leak, _, task_leak) = spawn_mock_tls_connect_proxy(
            Arc::clone(&ca),
            MockProxyBehavior::DomesticIpv6LeakSameColo,
        )
        .await;
        let spec_leak = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_leak),
            bypass: Vec::new(),
        };
        let sum_leak =
            probe_system_route_core(Arc::clone(&connector), spec_leak, 0, false, true, false).await;
        assert!(!sum_leak.same_colo_dual_stack);
        assert!(sum_leak.raw_egress_split_or_blocked);
        assert!(sum_leak.co_route_healed);
        assert_eq!(sum_leak.egress_ip_match, Some(true));
        task_leak.abort();

        // F4. Cross-colo dual-stack (`NRT` IPv4 vs `LAX` IPv6):
        // NOT benign same-node dual-stack (`same_colo_dual_stack = false`), immediately healed!
        let (addr_xcolo, _, task_xcolo) = spawn_mock_tls_connect_proxy(
            Arc::clone(&ca),
            MockProxyBehavior::CrossColoDualStackSplit,
        )
        .await;
        let spec_xcolo = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_xcolo),
            bypass: Vec::new(),
        };
        let sum_xcolo =
            probe_system_route_core(Arc::clone(&connector), spec_xcolo, 0, false, true, false)
                .await;
        assert!(!sum_xcolo.same_colo_dual_stack);
        assert!(sum_xcolo.raw_egress_split_or_blocked);
        assert!(sum_xcolo.co_route_healed);
        assert_eq!(sum_xcolo.egress_ip_match, Some(true));
        task_xcolo.abort();

        // F5. Fail-closed `is_benign_same_colo_dual_stack` on missing/empty or mismatched `loc`
        let missing_chl_loc = PathProbeSummary {
            forum_ok: true,
            forum_colo: Some("HKG".to_string()),
            forum_loc: Some("HK".to_string()),
            challenge_ok: true,
            challenge_colo: Some("HKG".to_string()),
            challenge_loc: None,
            dual_stack_mismatch: true,
            colo_match: Some(true),
            ..Default::default()
        };
        assert!(!is_benign_same_colo_dual_stack(&missing_chl_loc));
        let cross_country_same_colo = PathProbeSummary {
            challenge_loc: Some("TW".to_string()),
            ..missing_chl_loc
        };
        assert!(!is_benign_same_colo_dual_stack(&cross_country_same_colo));

        // F6. Read-only mobile diagnostic probe (`allow_co_route_heal = false`): fires strictly 2
        // connections and never masks a healable cross-route split (`egress_ip_match == Some(false)`).
        let (addr_ro, cnt_ro, task_ro) =
            spawn_mock_tls_connect_proxy(Arc::clone(&ca), MockProxyBehavior::SplitHealableAnycast)
                .await;
        let spec_ro = SystemProxySpec::Proxy {
            proxy: crate::proxy::UpstreamProxy::from_socket_addr(addr_ro),
            bypass: Vec::new(),
        };
        let sum_ro =
            probe_system_route_core(Arc::clone(&connector), spec_ro, 0, false, false, false).await;
        assert_eq!(
            cnt_ro.load(std::sync::atomic::Ordering::Acquire),
            2,
            "read-only mobile egress diagnosis must never fire extra co-route sockets"
        );
        assert!(!sum_ro.co_route_healed);
        assert_eq!(sum_ro.egress_ip_match, Some(false));
        assert!(!sum_ro.dual_stack_mismatch);
        task_ro.abort();
    }
}
