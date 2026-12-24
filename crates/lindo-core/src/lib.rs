pub mod bridge;
pub mod crypto_rsa;
pub mod coordinators;
pub mod deeplink;
pub mod discourse;
pub mod domain_coordinators;
pub mod domains;
pub mod ech_desktop;
pub mod ffi;
pub mod forum_recovery;
pub mod host;
pub mod host_webview_ffi;
#[cfg(not(any(target_os = "ios", all(target_os = "linux", target_env = "ohos"))))]
pub mod jni_android;
pub mod legacy;
pub mod net;
pub mod net_policy;
pub mod stores;
pub mod network_memory;
pub mod platform_bridge;
pub mod sync;
pub mod unified_net_guard;

pub use lindo_ech;

/// Anchors every pure C-ABI (`lindo_ech_*` and `lindo_core_*`) symbol across all targets
/// (Android, HarmonyOS NEXT, iOS 15.0+, Desktop) so link-time GC under LTO never strips them.
#[no_mangle]
pub extern "C" fn lindo_core_c_abi_symbol_anchor() -> usize {
    let ptrs: [usize; 26] = [
        lindo_ech::lindo_ech_free_string as *const () as usize,
        lindo_ech::lindo_ech_generate_ca_json as *const () as usize,
        lindo_ech::lindo_ech_start_gateway as *const () as usize,
        lindo_ech::lindo_ech_start_gateway_with_mode as *const () as usize,
        lindo_ech::lindo_ech_set_route_mode as *const () as usize,
        lindo_ech::lindo_ech_update_network as *const () as usize,
        lindo_ech::lindo_ech_can_bind_network as *const () as usize,
        lindo_ech::lindo_ech_set_browser_major_version as *const () as usize,
        lindo_ech::lindo_ech_notify_network_changed as *const () as usize,
        lindo_ech::lindo_ech_get_route_mode as *const () as usize,
        lindo_ech::lindo_ech_stop_gateway as *const () as usize,
        lindo_ech::lindo_ech_verify_leaf_der as *const () as usize,
        lindo_ech::lindo_ech_should_mitm_host as *const () as usize,
        lindo_ech::lindo_ech_rotate_sticky_ip as *const () as usize,
        lindo_ech::lindo_ech_rotate_sticky_ip_for_challenge as *const () as usize,
        lindo_ech::lindo_ech_get_status_json as *const () as usize,
        ffi::lindo_core_start as *const () as usize,
        ffi::lindo_core_invoke as *const () as usize,
        ffi::lindo_core_cancel as *const () as usize,
        ffi::lindo_core_set_foreground as *const () as usize,
        ffi::lindo_core_notify_ui_activity as *const () as usize,
        ffi::lindo_core_call_sync as *const () as usize,
        ffi::lindo_core_free_string as *const () as usize,
        host_webview_ffi::lindo_core_register_webview_executor as *const () as usize,
        host_webview_ffi::lindo_core_complete_webview_command as *const () as usize,
        host_webview_ffi::lindo_core_notify_network_changed as *const () as usize,
    ];
    let mut sum = 0usize;
    for addr in ptrs {
        sum ^= std::hint::black_box(addr);
    }
    sum
}

pub fn is_linux_do_host(host: &str) -> bool {
    let h = host.trim().trim_end_matches('.').to_ascii_lowercase();
    h == "linux.do" || h == "www.linux.do"
}

pub fn is_ldstatic_host(host: &str) -> bool {
    let h = host.trim().trim_end_matches('.').to_ascii_lowercase();
    h == "ldstatic.com" || h.ends_with(".ldstatic.com")
}

pub fn extract_lowercase_path_ext(path: &str) -> Option<String> {
    let base = path.rsplit('/').next().unwrap_or("");
    let (stem, ext) = base.rsplit_once('.')?;
    if stem.is_empty() {
        return None;
    }
    let clean = ext.trim().to_ascii_lowercase();
    if !clean.is_empty() && clean.len() <= 16 && clean.bytes().all(|b| b.is_ascii_alphanumeric()) {
        Some(clean)
    } else {
        None
    }
}

pub fn is_web_page_ext(ext: &str) -> bool {
    matches!(ext, "html" | "htm" | "xhtml" | "php" | "asp" | "aspx" | "jsp")
}

pub fn is_blocked_ipv4(ip: std::net::Ipv4Addr) -> bool {
    let octets = ip.octets();
    let is_this_network = octets[0] == 0;
    let is_cgnat = octets[0] == 100 && (octets[1] & 0b1100_0000) == 64;
    ip.is_loopback()
        || ip.is_private()
        || ip.is_link_local()
        || ip.is_unspecified()
        || ip.is_broadcast()
        || ip.is_multicast()
        || ip.is_documentation()
        || is_this_network
        || is_cgnat
}

pub fn validate_attachment_redirect_url(next_url: &url::Url) -> Result<(), String> {
    if next_url.scheme() != "https" || next_url.port().is_some() {
        return Err("附件仅支持标准 HTTPS 端口".to_string());
    }
    if !next_url.username().is_empty() || next_url.password().is_some() {
        return Err("已拦截包含凭据段的附件重定向".to_string());
    }
    match next_url.host() {
        Some(url::Host::Domain(domain)) => {
            let d = domain.trim_end_matches('.').to_ascii_lowercase();
            if d.is_empty()
                || d == "localhost"
                || d.ends_with(".localhost")
                || d.ends_with(".local")
                || d.ends_with(".internal")
            {
                return Err("已拦截指向本地地址的附件重定向".to_string());
            }
            Ok(())
        }
        Some(url::Host::Ipv4(ip)) => {
            if is_blocked_ipv4(ip) {
                return Err("已拦截指向内网 IP 的附件重定向".to_string());
            }
            Ok(())
        }
        Some(url::Host::Ipv6(ip)) => {
            if let Some(mapped_v4) = ip.to_ipv4_mapped() {
                if is_blocked_ipv4(mapped_v4) {
                    return Err("已拦截指向内网 IPv4 映射地址的附件重定向".to_string());
                }
            }
            let segs = ip.segments();
            if segs[..6] == [0, 0, 0, 0, 0, 0] && !ip.is_unspecified() && !ip.is_loopback() {
                let compat_v4 = std::net::Ipv4Addr::new(
                    (segs[6] >> 8) as u8,
                    (segs[6] & 0xff) as u8,
                    (segs[7] >> 8) as u8,
                    (segs[7] & 0xff) as u8,
                );
                if is_blocked_ipv4(compat_v4) {
                    return Err("已拦截指向内网 IPv6 兼容地址的附件重定向".to_string());
                }
            }
            // Block IPv6-to-IPv4 transition/translation prefixes (NAT64 64:ff9b::/96 & 64:ff9b:1::/48,
            // 6to4 2002::/16, Teredo 2001:0000::/32) as well as discard/benchmarking/documentation
            // ranges to prevent SSRF bypasses to internal endpoints.
            let is_nat64_well_known =
                segs[0] == 0x0064 && segs[1] == 0xff9b && segs[2..6] == [0, 0, 0, 0];
            let is_nat64_local = segs[0] == 0x0064 && segs[1] == 0xff9b && segs[2] == 0x0001;
            let is_6to4 = segs[0] == 0x2002;
            let is_teredo = segs[0] == 0x2001 && segs[1] == 0x0000;
            let is_discard = segs[0] == 0x0100 && segs[1] == 0 && segs[2] == 0 && segs[3] == 0;
            let is_benchmarking = segs[0] == 0x2001 && segs[1] == 0x0002 && segs[2] == 0x0000;
            let is_doc_v6 = segs[0] == 0x2001 && segs[1] == 0x0db8;
            let seg0 = segs[0];
            let is_unique_local = (seg0 & 0xfe00) == 0xfc00;
            let is_unicast_link_local = (seg0 & 0xffc0) == 0xfe80;
            if ip.is_loopback()
                || ip.is_unspecified()
                || ip.is_multicast()
                || is_unique_local
                || is_unicast_link_local
                || is_nat64_well_known
                || is_nat64_local
                || is_6to4
                || is_teredo
                || is_discard
                || is_benchmarking
                || is_doc_v6
            {
                return Err("已拦截指向内网 IPv6 的附件重定向".to_string());
            }
            Ok(())
        }
        None => Err("附件重定向缺少目标主机".to_string()),
    }
}

pub fn validate_site_attachment_url(raw_url: &str) -> Result<url::Url, String> {
    let trimmed = raw_url.trim();
    if trimmed.is_empty() {
        return Err("无效的附件链接".to_string());
    }
    let canonical = crate::bridge::BridgeEngine::canonicalize_forum_url(trimmed);
    let parsed = url::Url::parse(canonical.as_ref()).map_err(|_| "附件链接格式无效".to_string())?;
    if parsed.scheme() != "https" {
        return Err("仅支持通过 HTTPS 下载社区附件".to_string());
    }
    validate_attachment_redirect_url(&parsed)?;
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err("附件链接包含非法凭据段".to_string());
    }
    let Some(host) = parsed.host_str() else {
        return Err("附件链接缺少主机名".to_string());
    };
    let path = parsed.path();
    let lower_path = path.to_ascii_lowercase();
    if path.split('/').any(|seg| seg == "..") {
        return Err("附件路径不合法".to_string());
    }
    if extract_lowercase_path_ext(&lower_path)
        .as_deref()
        .is_some_and(is_web_page_ext)
    {
        return Err("不支持将网页路径作为附件下载".to_string());
    }

    if is_linux_do_host(host) {
        if lower_path == "/uploads/lookup-urls" || lower_path.starts_with("/uploads/lookup-urls/") {
            return Err("不支持下载接口路径".to_string());
        }
        let valid_prefix = lower_path
            .strip_prefix("/uploads/short-url/")
            .or_else(|| lower_path.strip_prefix("/uploads/default/"))
            .or_else(|| lower_path.strip_prefix("/secure-uploads/"))
            .or_else(|| lower_path.strip_prefix("/uploads/"));
        let Some(rest) = valid_prefix else {
            return Err("仅支持下载 linux.do 社区上传附件".to_string());
        };
        if rest.trim_matches('/').is_empty() {
            return Err("附件链接缺少文件名".to_string());
        }
        return Ok(parsed);
    }

    if is_ldstatic_host(host) {
        let valid_prefix = lower_path
            .strip_prefix("/original/")
            .or_else(|| lower_path.strip_prefix("/uploads/"))
            .or_else(|| lower_path.strip_prefix("/optimized/"));
        let Some(rest) = valid_prefix else {
            return Err("仅支持下载 ldstatic.com 附件资源".to_string());
        };
        if rest.trim_matches('/').is_empty() {
            return Err("附件链接缺少文件名".to_string());
        }
        return Ok(parsed);
    }

    Err("仅支持下载 linux.do / ldstatic.com 社区附件".to_string())
}

#[cfg(test)]
mod attachment_ssrf_tests {
    use super::validate_attachment_redirect_url;

    #[test]
    fn blocks_ipv6_transition_and_reserved_ssrf_ranges() {
        let blocked = [
            "https://[64:ff9b::127.0.0.1]/a.pdf",
            "https://[64:ff9b:1::10.0.0.1]/a.pdf",
            "https://[2002:7f00:0001::1]/a.pdf",
            "https://[2001:0000:4136:e378::1]/a.pdf",
            "https://[100::1]/a.pdf",
            "https://[2001:2::1]/a.pdf",
            "https://[2001:db8::1]/a.pdf",
            "https://[fc00::1]/a.pdf",
            "https://[fe80::1]/a.pdf",
            "https://[::ffff:127.0.0.1]/a.pdf",
        ];
        for raw in blocked {
            let parsed = url::Url::parse(raw).expect("valid test url");
            assert!(
                validate_attachment_redirect_url(&parsed).is_err(),
                "expected SSRF block for {raw}"
            );
        }
        let public_v6 = url::Url::parse("https://[2606:4700:4700::1111]/a.pdf").unwrap();
        assert!(validate_attachment_redirect_url(&public_v6).is_ok());
    }
}
