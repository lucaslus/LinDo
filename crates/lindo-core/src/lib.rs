pub mod bridge;
pub mod crypto_rsa;
pub mod domain_coordinators;
pub mod domains;
pub mod ech_desktop;
pub mod ffi;
pub mod forum_recovery;
pub mod host;
pub mod host_webview_ffi;
pub mod jni_android;
pub mod legacy;
pub mod net_policy;
pub mod network_memory;
pub mod platform_bridge;
pub mod unified_net_guard;

pub use lindo_ech;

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
            let seg0 = segs[0];
            let is_unique_local = (seg0 & 0xfe00) == 0xfc00;
            let is_unicast_link_local = (seg0 & 0xffc0) == 0xfe80;
            if ip.is_loopback()
                || ip.is_unspecified()
                || ip.is_multicast()
                || is_unique_local
                || is_unicast_link_local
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
    let parsed = url::Url::parse(trimmed).map_err(|_| "附件链接格式无效".to_string())?;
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
