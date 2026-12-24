// @contract
// Owned state:    none (safe site attachment validation, inspection & streaming download)
// Inputs/Events:  download_and_open_site_attachment, ensure_healthy_linux_tmpdir_before_gtk
// Forbidden:      opening unsafe executable/HTML/active-SVG attachments or following blocked IP redirects
// Log tag:        [desktop.attachments]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;


#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SiteAttachmentDownloadResult {
    pub ok: bool,
    pub status: u16,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error_kind: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error_message: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub file_name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub saved_path: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub content_type: Option<String>,
    pub bytes: u64,
    pub opened: bool,
}

impl SiteAttachmentDownloadResult {
    fn success(
        status: u16,
        file_name: String,
        saved_path: PathBuf,
        content_type: String,
        bytes: u64,
        opened: bool,
    ) -> Self {
        Self {
            ok: true,
            status,
            error_kind: None,
            error_message: None,
            file_name: Some(file_name),
            saved_path: Some(saved_path.to_string_lossy().to_string()),
            content_type: Some(content_type),
            bytes,
            opened,
        }
    }

    pub(crate) fn err(status: u16, kind: impl Into<String>, message: impl Into<String>) -> Self {
        Self {
            ok: false,
            status,
            error_kind: Some(kind.into()),
            error_message: Some(message.into()),
            file_name: None,
            saved_path: None,
            content_type: None,
            bytes: 0,
            opened: false,
        }
    }
}

pub(crate) fn is_linux_do_host(host: &str) -> bool {
    let h = host.trim().trim_end_matches('.').to_ascii_lowercase();
    h == "linux.do" || h == "www.linux.do"
}

#[cfg(test)]
pub(crate) fn has_download_query_flag(parsed: &url::Url) -> bool {
    parsed.query_pairs().any(|(k, v)| {
        let kl = k.to_ascii_lowercase();
        (kl == "dl" || kl == "download") && matches!(v.trim().to_ascii_lowercase().as_str(), "1" | "true")
    })
}

pub(crate) fn extract_lowercase_path_ext(path: &str) -> Option<String> {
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

#[cfg(test)]
pub(crate) fn is_image_attachment_ext(ext: &str) -> bool {
    matches!(
        ext,
        "png"
            | "jpg"
            | "jpeg"
            | "gif"
            | "webp"
            | "avif"
            | "bmp"
            | "svg"
            | "ico"
            | "heic"
            | "heif"
            | "tif"
            | "tiff"
    )
}

pub(crate) fn is_web_page_ext(ext: &str) -> bool {
    matches!(ext, "html" | "htm" | "xhtml" | "php" | "asp" | "aspx" | "jsp")
}

/// Strict allowlist of passive, viewable document/image/media extensions that are safe to
/// auto-open in the OS default viewer after download.
/// Explicitly EXCLUDES `svg`, `html`/`htm`, all Office/macro formats, all archives
/// (`.zip`/`.7z`/`.rar`/`.tar.*`), and all executables/scripts/installers/shortcuts so a
/// malicious forum attachment can NEVER achieve 1-click code execution.
pub(crate) fn is_safe_auto_open_attachment_ext(ext: &str) -> bool {
    matches!(
        ext,
        "pdf"
            | "txt"
            | "md"
            | "csv"
            | "json"
            | "xml"
            | "log"
            | "png"
            | "jpg"
            | "jpeg"
            | "gif"
            | "webp"
            | "bmp"
            | "ico"
            | "heic"
            | "heif"
            | "tif"
            | "tiff"
            | "mp3"
            | "wav"
            | "ogg"
            | "flac"
            | "m4a"
            | "mp4"
            | "mov"
            | "webm"
            | "mkv"
            | "epub"
    )
}

pub(crate) fn is_safe_auto_open_path(path: &Path) -> bool {
    path.file_name()
        .and_then(|s| s.to_str())
        .and_then(extract_lowercase_path_ext)
        .as_deref()
        .is_some_and(is_safe_auto_open_attachment_ext)
}

pub(crate) fn validate_site_attachment_url(raw_url: &str) -> Result<url::Url, String> {
    lindo_core::validate_site_attachment_url(raw_url)
}

#[cfg(test)]
pub(crate) fn is_allowed_site_attachment_url(raw_url: &str) -> bool {
    validate_site_attachment_url(raw_url).is_ok()
}

/// Classifies whether clicking a URL should automatically download & open via the authenticated
/// site-attachment flow (NEVER hijacking normal topics, `/chat`, Connect, mini-apps, or images).
#[cfg(test)]
pub(crate) fn is_auto_download_site_attachment_url(raw_url: &str) -> bool {
    let Ok(parsed) = validate_site_attachment_url(raw_url) else {
        return false;
    };
    let lower_path = parsed.path().to_ascii_lowercase();
    if has_download_query_flag(&parsed) {
        return true;
    }
    match extract_lowercase_path_ext(&lower_path) {
        Some(ext) => !is_image_attachment_ext(&ext) && !is_web_page_ext(&ext),
        None => lower_path.starts_with("/uploads/short-url/"),
    }
}

pub(crate) fn extract_short_upload_key(parsed: &url::Url) -> Option<String> {
    if !parsed.host_str().is_some_and(is_linux_do_host) {
        return None;
    }
    let rest = parsed.path().strip_prefix("/uploads/short-url/")?;
    let key = rest.split('/').next().unwrap_or("").trim();
    if key.is_empty() {
        None
    } else {
        Some(key.to_string())
    }
}

pub(crate) fn is_blocked_ipv4(ip: std::net::Ipv4Addr) -> bool {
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

pub(crate) fn validate_attachment_redirect_url(next_url: &url::Url) -> Result<(), String> {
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
            // 6to4 2002::/16, Teredo 2001:0000::/32) as well as discard/documentation ranges to prevent
            // SSRF bypasses to internal IPv4 endpoints.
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

pub(crate) fn percent_decode_utf8(raw: &str) -> String {
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex_str) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex_str, 16) {
                    out.push(val);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

pub(crate) fn parse_content_disposition_filename(header: &str) -> Option<String> {
    let mut ext_star_name: Option<String> = None;
    let mut plain_name: Option<String> = None;

    for raw_part in header.split(';') {
        let part = raw_part.trim();
        let Some((key_raw, val_raw)) = part.split_once('=') else {
            continue;
        };
        let key = key_raw.trim().to_ascii_lowercase();
        let val = val_raw.trim();
        if key == "filename*" {
            let unquoted = val.trim_matches('"').trim_matches('\'');
            let encoded = if let Some((_, rest)) = unquoted.split_once("''") {
                rest
            } else {
                unquoted
            };
            let decoded = percent_decode_utf8(encoded).trim().to_string();
            if !decoded.is_empty() {
                ext_star_name = Some(decoded);
            }
        } else if key == "filename" && plain_name.is_none() {
            let unquoted = val
                .strip_prefix('"')
                .and_then(|s| s.strip_suffix('"'))
                .or_else(|| val.strip_prefix('\'').and_then(|s| s.strip_suffix('\'')))
                .unwrap_or(val)
                .replace("\\\"", "\"")
                .replace("\\\\", "\\");
            let decoded = if unquoted.contains('%') {
                percent_decode_utf8(&unquoted)
            } else {
                unquoted
            };
            let trimmed = decoded.trim().to_string();
            if !trimmed.is_empty() {
                plain_name = Some(trimmed);
            }
        }
    }

    ext_star_name.or(plain_name)
}

pub(crate) fn extension_from_content_type(content_type: &str) -> Option<&'static str> {
    let mime = content_type
        .split(';')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();
    match mime.as_str() {
        "application/pdf" => Some("pdf"),
        "application/zip" | "application/x-zip-compressed" => Some("zip"),
        "application/x-7z-compressed" => Some("7z"),
        "application/vnd.rar" | "application/x-rar-compressed" => Some("rar"),
        "application/gzip" | "application/x-gzip" => Some("gz"),
        "application/msword" => Some("doc"),
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document" => Some("docx"),
        "application/vnd.ms-excel" => Some("xls"),
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" => Some("xlsx"),
        "application/vnd.ms-powerpoint" => Some("ppt"),
        "application/vnd.openxmlformats-officedocument.presentationml.presentation" => Some("pptx"),
        "application/epub+zip" => Some("epub"),
        "text/plain" => Some("txt"),
        "text/markdown" => Some("md"),
        "text/csv" => Some("csv"),
        "application/json" => Some("json"),
        "image/png" => Some("png"),
        "image/jpeg" => Some("jpg"),
        "image/webp" => Some("webp"),
        "image/gif" => Some("gif"),
        "audio/mpeg" => Some("mp3"),
        "video/mp4" => Some("mp4"),
        _ => None,
    }
}

pub(crate) fn split_filename_stem_and_ext(name: &str) -> (&str, &str) {
    let lower = name.to_ascii_lowercase();
    for compound in [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".pkg.tar.zst"] {
        if lower.ends_with(compound) && name.len() > compound.len() {
            let split_at = name.len() - compound.len();
            return (&name[..split_at], &name[split_at..]);
        }
    }
    if let Some(dot) = name.rfind('.') {
        let ext = &name[dot + 1..];
        if dot > 0
            && !ext.is_empty()
            && ext.len() <= 16
            && ext.bytes().all(|b| b.is_ascii_alphanumeric())
        {
            return (&name[..dot], &name[dot..]);
        }
    }
    (name, "")
}

pub(crate) fn is_windows_reserved_device_name(stem: &str) -> bool {
    let base = stem
        .split('.')
        .next()
        .unwrap_or(stem)
        .trim()
        .to_ascii_uppercase();
    matches!(
        base.as_str(),
        "CON"
            | "PRN"
            | "AUX"
            | "NUL"
            | "COM1"
            | "COM2"
            | "COM3"
            | "COM4"
            | "COM5"
            | "COM6"
            | "COM7"
            | "COM8"
            | "COM9"
            | "LPT1"
            | "LPT2"
            | "LPT3"
            | "LPT4"
            | "LPT5"
            | "LPT6"
            | "LPT7"
            | "LPT8"
            | "LPT9"
    )
}

pub(crate) fn sanitize_attachment_filename(raw: &str, fallback_ext: Option<&str>) -> String {
    let last_segment = raw
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or("")
        .trim();
    let cleaned: String = last_segment
        .chars()
        .filter(|c| !c.is_control())
        .map(|c| {
            if matches!(c, '<' | '>' | ':' | '"' | '/' | '\\' | '|' | '?' | '*') {
                '_'
            } else {
                c
            }
        })
        .collect();
    let trimmed = cleaned.trim().trim_end_matches(['.', ' ']).trim();
    let base_name = if trimmed.is_empty() || trimmed == "." || trimmed == ".." {
        "attachment".to_string()
    } else {
        trimmed.to_string()
    };

    let (raw_stem, raw_ext) = split_filename_stem_and_ext(&base_name);
    let truncated_stem: String = raw_stem.trim().chars().take(120).collect();
    let mut stem = truncated_stem.trim().trim_end_matches(['.', ' ']).trim().to_string();
    if stem.is_empty() || stem == "." || stem == ".." {
        stem = "attachment".to_string();
    }
    if is_windows_reserved_device_name(&stem) {
        stem = format!("_{stem}");
    }

    let ext = if !raw_ext.is_empty() {
        raw_ext.to_string()
    } else if let Some(fb) = fallback_ext
        .map(|s| s.trim().trim_start_matches('.').to_ascii_lowercase())
        .filter(|s| !s.is_empty() && s.len() <= 16 && s.bytes().all(|b| b.is_ascii_alphanumeric()))
    {
        format!(".{fb}")
    } else {
        String::new()
    };

    format!("{stem}{ext}")
}

pub(crate) fn derive_attachment_filename(
    content_disposition: Option<&str>,
    final_url: &url::Url,
    original_url: &url::Url,
    content_type: Option<&str>,
) -> String {
    let cd_name = content_disposition
        .and_then(parse_content_disposition_filename)
        .or_else(|| {
            final_url
                .query_pairs()
                .find(|(k, _)| k.eq_ignore_ascii_case("response-content-disposition"))
                .and_then(|(_, v)| parse_content_disposition_filename(&v))
        });

    let orig_base = original_url
        .path_segments()
        .and_then(|segs| segs.filter(|s| !s.is_empty()).next_back())
        .map(percent_decode_utf8)
        .filter(|s| !s.trim().is_empty());
    let final_base = final_url
        .path_segments()
        .and_then(|segs| segs.filter(|s| !s.is_empty()).next_back())
        .map(percent_decode_utf8)
        .filter(|s| !s.trim().is_empty());

    let fallback_ext = orig_base
        .as_deref()
        .and_then(extract_lowercase_path_ext)
        .or_else(|| final_base.as_deref().and_then(extract_lowercase_path_ext))
        .or_else(|| content_type.and_then(extension_from_content_type).map(str::to_string));

    let chosen = cd_name
        .or(orig_base)
        .or(final_base)
        .unwrap_or_else(|| "attachment".to_string());

    sanitize_attachment_filename(&chosen, fallback_ext.as_deref())
}

#[cfg(test)]
pub(crate) fn deduplicate_download_path(dir: &Path, filename: &str) -> PathBuf {
    let direct = dir.join(filename);
    if !direct.exists() {
        return direct;
    }
    let (stem, ext) = split_filename_stem_and_ext(filename);
    for idx in 1..=999 {
        let candidate = dir.join(format!("{stem} ({idx}){ext}"));
        if !candidate.exists() {
            return candidate;
        }
    }
    let ts = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    dir.join(format!("{stem}-{ts}{ext}"))
}

pub(crate) fn create_unique_download_file(dir: &Path, filename: &str) -> Result<(PathBuf, std::fs::File), String> {
    std::fs::create_dir_all(dir).map_err(|e| format!("无法创建下载目录: {e}"))?;
    let (stem, ext) = split_filename_stem_and_ext(filename);
    for idx in 0..=999 {
        let candidate = if idx == 0 {
            dir.join(filename)
        } else {
            dir.join(format!("{stem} ({idx}){ext}"))
        };
        match std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&candidate)
        {
            Ok(file) => return Ok((candidate, file)),
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(format!("无法创建下载文件: {e}")),
        }
    }
    let ts = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    let fallback = dir.join(format!("{stem}-{ts}{ext}"));
    let file = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&fallback)
        .map_err(|e| format!("无法创建下载文件: {e}"))?;
    Ok((fallback, file))
}

pub(crate) fn looks_like_auth_required_html(head: &str) -> bool {
    let lower = head.to_ascii_lowercase();
    lower.contains("not_logged_in")
        || lower.contains("need to be logged in")
        || lower.contains("login-required")
        || lower.contains("action=\"/login\"")
        || lower.contains("href=\"/login\"")
        || head.contains("请先登录")
        || head.contains("不公开页面")
}

pub(crate) fn looks_like_not_found_html(head: &str) -> bool {
    let lower = head.to_ascii_lowercase();
    head.contains("该页面不存在")
        || head.contains("糟糕！")
        || lower.contains("page doesn't exist")
        || lower.contains("page not found")
        || lower.contains("404")
}

pub(crate) fn contains_active_svg_script(head_lower: &str) -> bool {
    if head_lower.contains("<script")
        || head_lower.contains("javascript:")
        || head_lower.contains("<foreignobject")
    {
        return true;
    }
    // Check inline SVG/HTML event attributes like `onload=`, `onerror=`, `onclick=`, `onbegin=`
    let bytes = head_lower.as_bytes();
    let mut i = 0;
    while i + 4 < bytes.len() {
        let preceded_by_boundary = i == 0 || bytes[i - 1].is_ascii_whitespace() || bytes[i - 1] == b'<';
        if preceded_by_boundary && bytes[i] == b'o' && bytes[i + 1] == b'n' {
            let mut j = i + 2;
            while j < bytes.len() && bytes[j].is_ascii_alphabetic() {
                j += 1;
            }
            let attr_len = j - (i + 2);
            while j < bytes.len() && bytes[j].is_ascii_whitespace() {
                j += 1;
            }
            if attr_len >= 3 && j < bytes.len() && bytes[j] == b'=' {
                return true;
            }
        }
        i += 1;
    }
    false
}

pub(crate) fn starts_like_html_document(bytes: &[u8]) -> bool {
    let stripped = bytes.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(bytes);
    let window = &stripped[..stripped.len().min(4096)];
    let lower = String::from_utf8_lossy(window).to_ascii_lowercase();
    let mut rest = lower.trim_start();

    if rest.starts_with("<!--lindo-cf-challenge-->") {
        return true;
    }

    // Skip one or more leading HTML comments (`<!-- ... -->`) so comment-prefixed HTML/error pages
    // cannot slip past sniffing.
    while rest.starts_with("<!--") {
        if let Some(end_idx) = rest.find("-->") {
            rest = rest[end_idx + 3..].trim_start();
        } else {
            return rest.contains("<!doctype html")
                || rest.contains("<html")
                || rest.contains("<script")
                || rest.contains("<head");
        }
    }

    if rest.starts_with("<!doctype html")
        || rest.starts_with("<html")
        || rest.starts_with("<head")
        || rest.starts_with("<title")
        || rest.starts_with("<meta ")
        || rest.starts_with("<script")
        || rest.starts_with("<body")
        || rest.starts_with("<iframe")
    {
        return true;
    }

    if rest.starts_with("<svg") && contains_active_svg_script(rest) {
        return true;
    }

    false
}

/// Validates an attachment HTTP response & payload prefix BEFORE writing anything to disk.
/// Strictly rejects Cloudflare challenges, login/404 HTML pages, web-page filenames from
/// `Content-Disposition`, script-bearing SVGs, and corrupt non-PDF payloads so error/active HTML
/// is NEVER saved as a `.pdf` or binary attachment.
pub(crate) fn inspect_attachment_payload(
    status: u16,
    content_type: &str,
    cf_mitigated: &str,
    body_prefix: &[u8],
    expected_filename: &str,
    is_logged_in: bool,
) -> Result<(), (String, String)> {
    let head_len = body_prefix.len().min(4096);
    let head_str = String::from_utf8_lossy(&body_prefix[..head_len]);
    let head_lower = head_str.to_ascii_lowercase();
    let ct_lower = content_type.to_ascii_lowercase();
    let expected_ext = extract_lowercase_path_ext(expected_filename);
    let html_mime = ct_lower.contains("text/html") || ct_lower.contains("application/xhtml");
    let html_document = starts_like_html_document(body_prefix);

    // Diagnostic attachments can quote entire challenge pages. Only inspect page markers
    // in an error response or an actual HTML document, even for files named *.txt.
    if cf_mitigated.trim().eq_ignore_ascii_case("challenge")
        || head_lower.trim_start().starts_with("error code: 1034")
        || ((html_mime || html_document || !(200..300).contains(&status))
            && BridgeEngine::looks_like_challenge(&head_str))
    {
        return Err((
            "challenge".to_string(),
            "下载附件需要先完成站点安全验证".to_string(),
        ));
    }

    if status == 401 {
        return Err((
            "auth_required".to_string(),
            "当前附件需要登录后才能下载".to_string(),
        ));
    }
    if status == 403 {
        if !is_logged_in || looks_like_auth_required_html(&head_str) {
            return Err((
                "auth_required".to_string(),
                "当前附件需要登录后才能下载".to_string(),
            ));
        }
        return Err((
            "error".to_string(),
            "当前账号暂无权限下载该附件 (HTTP 403)".to_string(),
        ));
    }
    if status == 404 {
        if !is_logged_in {
            return Err((
                "auth_required".to_string(),
                "该附件不存在或仅对已登录成员开放，请登录后重试".to_string(),
            ));
        }
        return Err((
            "not_found".to_string(),
            "附件不存在，或当前账号暂未获得访问权限 (HTTP 404)".to_string(),
        ));
    }
    if status == 429 {
        return Err((
            "error".to_string(),
            "请求过于频繁，请稍后再试 (HTTP 429)".to_string(),
        ));
    }
    if !(200..300).contains(&status) {
        return Err(("error".to_string(), format!("附件下载失败 (HTTP {status})")));
    }

    if expected_ext.as_deref().is_some_and(is_web_page_ext) {
        return Err((
            "error".to_string(),
            "检测到网页文件响应而非安全附件，已取消保存".to_string(),
        ));
    }

    if html_mime {
        if !is_logged_in || looks_like_auth_required_html(&head_str) {
            return Err((
                "auth_required".to_string(),
                "服务器返回了登录或受限页面而非附件，请确认登录状态后重试".to_string(),
            ));
        }
        if looks_like_not_found_html(&head_str) {
            return Err((
                "not_found".to_string(),
                "附件页面不存在或无法访问，已取消保存".to_string(),
            ));
        }
        return Err((
            "error".to_string(),
            "服务器返回了网页内容而非附件文件，已取消保存".to_string(),
        ));
    }

    if body_prefix.is_empty() {
        return Err(("error".to_string(), "下载的附件内容为空".to_string()));
    }

    if (expected_ext.as_deref() == Some("svg") || ct_lower.contains("image/svg"))
        && contains_active_svg_script(&head_lower)
    {
        return Err((
            "error".to_string(),
            "检测到包含脚本的 SVG 文件，已安全拦截".to_string(),
        ));
    }

    if html_document {
        if !is_logged_in || looks_like_auth_required_html(&head_str) {
            return Err((
                "auth_required".to_string(),
                "检测到登录或受限网页响应而非附件，已取消保存".to_string(),
            ));
        }
        return Err((
            "error".to_string(),
            "检测到网页错误响应而非附件文件，已取消保存".to_string(),
        ));
    }

    if expected_filename.to_ascii_lowercase().ends_with(".pdf") {
        let pdf_window = &body_prefix[..body_prefix.len().min(1024)];
        let has_pdf_magic = pdf_window.windows(5).any(|w| w == b"%PDF-");
        if !has_pdf_magic {
            if ct_lower.contains("application/json") {
                if let Ok(parsed) = serde_json::from_str::<serde_json::Value>(&head_str) {
                    if let Some(first_err) = parsed
                        .get("errors")
                        .and_then(|e| e.as_array())
                        .and_then(|a| a.first())
                        .and_then(|s| s.as_str())
                        .filter(|s| !s.trim().is_empty())
                    {
                        return Err(("error".to_string(), first_err.trim().to_string()));
                    }
                }
            }
            return Err((
                "error".to_string(),
                "服务器返回的内容不是有效的 PDF 文件，已取消保存".to_string(),
            ));
        }
    }

    Ok(())
}

#[cfg(target_os = "macos")]
pub(crate) fn macos_attachment_proxy(target: &url::Url) -> Option<url::Url> {
    use std::ffi::{c_char, CStr, CString};
    extern "C" {
        fn lindo_macos_attachment_proxy(origin: *const c_char, host: *mut c_char, len: usize) -> i32;
    }
    // Only the origin is needed for manual proxy rules. Never pass signed paths.
    let origin = CString::new(target.origin().ascii_serialization()).ok()?;
    let mut host = [0 as c_char; 1024];
    let port = unsafe { lindo_macos_attachment_proxy(origin.as_ptr(), host.as_mut_ptr(), host.len()) };
    if port <= 0 {
        return None;
    }
    // The bridge returns a positive port only after writing a NUL-terminated name.
    let host = unsafe { CStr::from_ptr(host.as_ptr()) }.to_str().ok()?;
    let host = if let Ok(ip) = host.parse::<std::net::Ipv6Addr>() {
        url::Host::Ipv6(ip)
    } else {
        url::Host::parse(host).ok()?
    };
    url::Url::parse(&format!("http://{host}:{port}")).ok()
}

pub(crate) fn should_resolve_short_attachment(result: &SiteAttachmentDownloadResult) -> bool {
    !result.ok
        && matches!(
            (result.status, result.error_kind.as_deref()),
            (0, Some("error")) | (200..=299 | 403 | 503, Some("challenge"))
        )
}

pub(crate) fn build_attachment_http_client(user_agent: &str, use_ech_proxy: bool) -> Result<reqwest::Client, String> {
    let ua = if user_agent.trim().is_empty() {
        concat!("Lindo-Desktop/", env!("CARGO_PKG_VERSION"))
    } else {
        user_agent.trim()
    };
    let mut builder = reqwest::Client::builder()
        .user_agent(ua)
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(std::time::Duration::from_secs(15))
        .timeout(std::time::Duration::from_secs(180));

    if !use_ech_proxy {
        builder = apply_desktop_system_proxy(builder);
    }
    if use_ech_proxy {
        let port = lindo_ech::current_gateway_port();
        if port > 0 {
            let cert_path = legacy::lindo_home_dir().join("ech_ca_cert.pem");
            if let Ok(pem_bytes) = std::fs::read(&cert_path) {
                if let Ok(cert) = reqwest::Certificate::from_pem(&pem_bytes) {
                    if let Ok(proxy) = reqwest::Proxy::all(format!("http://127.0.0.1:{port}")) {
                        builder = builder.proxy(proxy).add_root_certificate(cert);
                    }
                }
            }
        }
    }

    builder
        .build()
        .map_err(|e| format!("初始化附件下载客户端失败: {e}"))
}

pub(crate) fn resolve_downloads_dir() -> Result<PathBuf, String> {
    dirs::download_dir()
        .or_else(|| dirs::home_dir().map(|h| h.join("Downloads")))
        .ok_or_else(|| "无法定位系统下载目录".to_string())
}

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) fn resolve_healthy_linux_tmpdir_with_probe<F>(
    fallback_base: &Path,
    primary_probe_ok: F,
) -> Option<PathBuf>
where
    F: FnOnce() -> bool,
{
    if primary_probe_ok() {
        return None;
    }
    let fallback_dir = fallback_base.join("runtime-tmp");
    if std::fs::create_dir_all(&fallback_dir).is_ok() {
        Some(fallback_dir)
    } else {
        None
    }
}

pub(crate) fn cleanup_stale_files_in_dir(dir: &Path, max_age: std::time::Duration) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    let now = std::time::SystemTime::now();
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let is_stale = max_age.is_zero()
            || entry
                .metadata()
                .ok()
                .and_then(|m| m.modified().ok())
                .and_then(|t| now.duration_since(t).ok())
                .is_some_and(|age| age >= max_age);
        if is_stale {
            let _ = std::fs::remove_file(path);
        }
    }
}

#[cfg(target_os = "linux")]
pub fn ensure_healthy_linux_tmpdir_before_gtk() {
    let primary = std::env::temp_dir();
    let probe_ok = || {
        let probe_path = primary.join(format!(".lindo-tmp-probe-{}", std::process::id()));
        let res = std::fs::OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .open(&probe_path)
            .and_then(|mut f| {
                use std::io::Write;
                f.write_all(&[0u8; 64])?;
                f.sync_all()
            });
        let _ = std::fs::remove_file(&probe_path);
        res.is_ok()
    };
    let fallback_base = dirs::cache_dir()
        .map(|d| d.join("lindo"))
        .unwrap_or_else(legacy::lindo_home_dir);
    if let Some(healthy_dir) = resolve_healthy_linux_tmpdir_with_probe(&fallback_base, probe_ok) {
        std::env::set_var("TMPDIR", &healthy_dir);
        cleanup_stale_files_in_dir(&healthy_dir, std::time::Duration::from_secs(6 * 3600));
    }
    cleanup_stale_files_in_dir(
        &primary.join("lindo-download-stage"),
        std::time::Duration::from_secs(24 * 3600),
    );
}

pub(crate) fn resolve_attachment_stage_dir() -> Result<PathBuf, String> {
    let dir = std::env::temp_dir().join("lindo-download-stage");
    std::fs::create_dir_all(&dir).map_err(|e| format!("无法准备临时下载目录: {e}"))?;
    cleanup_stale_files_in_dir(&dir, std::time::Duration::from_secs(24 * 3600));
    Ok(dir)
}

pub(crate) async fn open_downloaded_attachment(app: &AppHandle, saved_path: &Path) -> bool {
    // Security & UX best practice: NEVER auto-open/execute downloaded community attachments.
    // Always reveal the saved file in the user's chosen directory in Finder/Explorer instead.
    reveal_saved_file(app, saved_path).await;
    false
}

pub(crate) async fn download_attachment_with_lookup<F>(
    client: &reqwest::Client,
    original: &url::Url,
    snapshot: &bridge::AttachmentSessionSnapshot,
    stage: &Path,
    lookup: impl FnOnce(String) -> F,
) -> Result<SiteAttachmentDownloadResult, String>
where
    F: std::future::Future<Output = Option<url::Url>>,
{
    let result = download_attachment_via_http(client, original, original, snapshot, stage).await?;
    // Resolve a failed first hop once. A timeout after redirection would just
    // retry the same unreachable CDN. Never repeat a lookup or show two dialogs.
    if should_resolve_short_attachment(&result) {
        if let Some(key) = extract_short_upload_key(original) {
            if let Some(target) = lookup(key).await {
                return download_attachment_via_http(client, &target, original, snapshot, stage).await;
            }
        }
    }
    Ok(result)
}

pub(crate) async fn download_attachment_via_http(
    active_client: &reqwest::Client,
    start_url: &url::Url,
    original_url: &url::Url,
    snapshot: &bridge::AttachmentSessionSnapshot,
    downloads_dir: &Path,
) -> Result<SiteAttachmentDownloadResult, String> {
    let mut current_url = start_url.clone();
    // A cross-origin redirect must never regain the original credentials later in the chain.
    let mut send_session = platform_bridge::is_verification_origin(original_url)
        && start_url.origin() == original_url.origin();

    let (resp, final_url) = {
        let mut hop = 0usize;
        loop {
            let mut req = active_client
                .get(current_url.clone())
                .header("Accept", "application/pdf,application/octet-stream,*/*;q=0.9")
                .header("Referer", "https://linux.do/")
                .header("Cache-Control", "no-cache");

            // Strictly scope Discourse/Cloudflare cookies to `linux.do` origin ONLY;
            // never leak `_t` / `_forum_session` to CDN or third-party redirect hops.
            if send_session && current_url.origin() == original_url.origin()
                && !snapshot.cookie_header.is_empty()
            {
                req = req.header("Cookie", &snapshot.cookie_header);
            }

            let resp = match req.send().await {
                Ok(r) => r,
                Err(e) => {
                    return Ok(SiteAttachmentDownloadResult::err(
                        0,
                        if hop == 0 { "error" } else { "redirect_failed" },
                        if e.is_timeout() {
                            "连接附件服务器超时，请检查网络或代理后重试".to_string()
                        } else {
                            format!("连接附件服务器失败: {}", e.without_url())
                        },
                    ));
                }
            };

            let status = resp.status();
            if status.is_redirection() {
                let Some(loc) = resp
                    .headers()
                    .get(reqwest::header::LOCATION)
                    .and_then(|v| v.to_str().ok())
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                else {
                    return Ok(SiteAttachmentDownloadResult::err(
                        status.as_u16(),
                        "error",
                        "附件重定向响应缺少目标地址",
                    ));
                };
                if hop >= MAX_ATTACHMENT_REDIRECTS {
                    return Ok(SiteAttachmentDownloadResult::err(
                        status.as_u16(),
                        "error",
                        "附件重定向次数过多，已中止下载",
                    ));
                }
                let next_url = current_url
                    .join(loc)
                    .map_err(|_| "附件重定向地址格式无效".to_string())?;
                if let Err(err_msg) = validate_attachment_redirect_url(&next_url) {
                    return Ok(SiteAttachmentDownloadResult::err(
                        status.as_u16(),
                        "invalid_url",
                        err_msg,
                    ));
                }
                send_session &= next_url.origin() == original_url.origin();
                current_url = next_url;
                hop += 1;
                continue;
            }
            break (resp, current_url);
        }
    };

    let status = resp.status().as_u16();
    let content_type = resp
        .headers()
        .get(reqwest::header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_string();
    let content_disposition = resp
        .headers()
        .get(reqwest::header::CONTENT_DISPOSITION)
        .and_then(|v| v.to_str().ok())
        .map(str::to_string);
    let cf_mitigated = resp
        .headers()
        .get("cf-mitigated")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_string();

    if let Some(cl) = resp.content_length() {
        if cl > MAX_ATTACHMENT_DOWNLOAD_BYTES {
            return Ok(SiteAttachmentDownloadResult::err(
                413,
                "too_large",
                "附件体积超过安全上限 (150 MB)，请改用浏览器下载",
            ));
        }
    }

    let derived_name = derive_attachment_filename(
        content_disposition.as_deref(),
        &final_url,
        original_url,
        Some(&content_type),
    );

    let mut stream = resp.bytes_stream();
    let mut sniff_buf: Vec<u8> = Vec::new();
    while sniff_buf.len() < 4096 {
        match stream.next().await {
            Some(Ok(chunk)) => {
                sniff_buf.extend_from_slice(&chunk);
                if sniff_buf.len() as u64 > MAX_ATTACHMENT_DOWNLOAD_BYTES {
                    return Ok(SiteAttachmentDownloadResult::err(
                        413,
                        "too_large",
                        "附件体积超过安全上限 (150 MB)，请改用浏览器下载",
                    ));
                }
                if !(200..300).contains(&status) && sniff_buf.len() >= 1024 {
                    break;
                }
            }
            Some(Err(e)) => {
                return Ok(SiteAttachmentDownloadResult::err(
                    status,
                    "error",
                    format!("下载附件数据中断: {}", e.without_url()),
                ));
            }
            None => break,
        }
    }

    if let Err((kind, msg)) = inspect_attachment_payload(
        status,
        &content_type,
        &cf_mitigated,
        &sniff_buf,
        &derived_name,
        snapshot.is_logged_in,
    ) {
        // Only an unbroken forum-origin chain can be recovered by the forum WebView.
        // The CDN has its own access controls, including after a short URL redirects.
        if !send_session && kind == "challenge" {
            return Ok(SiteAttachmentDownloadResult::err(
                status,
                "cdn_challenge",
                "附件服务器要求单独验证，请在浏览器中打开原链接下载",
            ));
        }
        if !send_session && kind == "auth_required" {
            return Ok(SiteAttachmentDownloadResult::err(
                status,
                "error",
                "附件服务器拒绝访问，请检查附件链接或访问权限",
            ));
        }
        return Ok(SiteAttachmentDownloadResult::err(status, kind, msg));
    }

    let (saved_path, mut file) = create_unique_download_file(downloads_dir, &derived_name)?;
    let final_file_name = saved_path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or(&derived_name)
        .to_string();

    let mut total_written: u64 = 0;
    if let Err(e) = std::io::Write::write_all(&mut file, &sniff_buf) {
        drop(file);
        let _ = std::fs::remove_file(&saved_path);
        return Err(format!("写入下载文件失败: {e}"));
    }
    total_written += sniff_buf.len() as u64;

    while let Some(chunk_res) = stream.next().await {
        let chunk = match chunk_res {
            Ok(c) => c,
            Err(e) => {
                drop(file);
                let _ = std::fs::remove_file(&saved_path);
                return Ok(SiteAttachmentDownloadResult::err(
                    status,
                    "error",
                    format!("下载附件数据中断: {}", e.without_url()),
                ));
            }
        };
        total_written = total_written.saturating_add(chunk.len() as u64);
        if total_written > MAX_ATTACHMENT_DOWNLOAD_BYTES {
            drop(file);
            let _ = std::fs::remove_file(&saved_path);
            return Ok(SiteAttachmentDownloadResult::err(
                413,
                "too_large",
                "附件体积超过安全上限 (150 MB)，请改用浏览器下载",
            ));
        }
        if let Err(e) = std::io::Write::write_all(&mut file, &chunk) {
            drop(file);
            let _ = std::fs::remove_file(&saved_path);
            return Err(format!("写入下载文件失败: {e}"));
        }
    }
    if let Err(e) = std::io::Write::flush(&mut file) {
        drop(file);
        let _ = std::fs::remove_file(&saved_path);
        return Err(format!("保存下载文件失败: {e}"));
    }
    drop(file);

    Ok(SiteAttachmentDownloadResult::success(
        status,
        final_file_name,
        saved_path,
        content_type,
        total_written,
        false,
    ))
}

#[tauri::command]
pub async fn download_and_open_site_attachment(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    url: String,
    suggested_file_name: Option<String>,
) -> Result<SiteAttachmentDownloadResult, String> {
    let parsed_url = match validate_site_attachment_url(&url) {
        Ok(u) => u,
        Err(msg) => return Ok(SiteAttachmentDownloadResult::err(400, "invalid_url", msg)),
    };
    let downloads_dir = resolve_downloads_dir()?;
    let stage_dir = resolve_attachment_stage_dir()?;
    let caller_suggested_name = suggested_file_name
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| sanitize_save_dialog_filename(s, "attachment"));

    let snapshot = match engine.attachment_session_snapshot(&parsed_url).await {
        Ok(snap) => snap,
        Err(err) => {
            if err.contains("论坛连接尚未恢复") {
                return Ok(SiteAttachmentDownloadResult::err(403, "challenge", err));
            }
            return Ok(SiteAttachmentDownloadResult::err(0, "error", err));
        }
    };

    if snapshot.bootstrap_challenged {
        return Ok(SiteAttachmentDownloadResult::err(
            403,
            "challenge",
            "下载附件需要先完成站点安全验证",
        ));
    }

    // Stage 1: For `linux.do` origin URLs, try same-origin WebView fetch first so we leverage
    // the WebView's authentic TLS fingerprint, cookies, `cf_clearance`, and ECH gateway directly.
    if platform_bridge::is_verification_origin(&parsed_url) && snapshot.origin_ready {
        if let Ok(wv_res) = engine
            .fetch_site_attachment_via_webview(parsed_url.as_str(), MAX_WEBVIEW_ATTACHMENT_BYTES)
            .await
        {
            if !wv_res.fallback_to_http {
                let final_url = url::Url::parse(&wv_res.final_url).unwrap_or_else(|_| parsed_url.clone());
                let derived_name = if wv_res.content_disposition.trim().is_empty() {
                    caller_suggested_name.clone().unwrap_or_else(|| {
                        derive_attachment_filename(
                            None,
                            &final_url,
                            &parsed_url,
                            Some(&wv_res.content_type),
                        )
                    })
                } else {
                    derive_attachment_filename(
                        Some(wv_res.content_disposition.as_str()),
                        &final_url,
                        &parsed_url,
                        Some(&wv_res.content_type),
                    )
                };
                if let Err((kind, msg)) = inspect_attachment_payload(
                    wv_res.status,
                    &wv_res.content_type,
                    &wv_res.cf_mitigated,
                    &wv_res.bytes,
                    &derived_name,
                    snapshot.is_logged_in,
                ) {
                    bridge::record_native_diag_ring(
                        "WARN",
                        "NETWORK",
                        "Attachment",
                        &format!("WebView attachment rejected ({kind}, status={})", wv_res.status),
                        Some(&msg),
                    );
                    return Ok(SiteAttachmentDownloadResult::err(wv_res.status, kind, msg));
                }

                let Some(dest_path) = pick_save_file_path(&derived_name, &downloads_dir).await? else {
                    return Ok(SiteAttachmentDownloadResult::err(0, "cancelled", "已取消保存"));
                };
                if let Some(parent) = dest_path.parent() {
                    std::fs::create_dir_all(parent).map_err(|e| format!("无法创建目标目录: {e}"))?;
                }
                if let Err(e) = std::fs::write(&dest_path, &wv_res.bytes) {
                    return Err(format!("写入下载文件失败: {e}"));
                }
                let final_file_name = dest_path
                    .file_name()
                    .and_then(|s| s.to_str())
                    .unwrap_or(&derived_name)
                    .to_string();
                let opened = open_downloaded_attachment(&app, &dest_path).await;
                return Ok(SiteAttachmentDownloadResult::success(
                    wv_res.status,
                    final_file_name,
                    dest_path,
                    wv_res.content_type,
                    wv_res.bytes.len() as u64,
                    opened,
                ));
            }
        }
    }

    // Stage 2: Authenticated streaming HTTP download into a private staging dir first so
    // we validate the payload & derive the real filename BEFORE showing the native Save dialog.
    let ech_active = lindo_ech::current_gateway_port() > 0;
    // macOS detaches WebKit before its gateway finishes draining.
    #[cfg(target_os = "macos")]
    let ech_active = ech_active && ech_desktop::current_snapshot().active;
    // Windows: WebView2's `--proxy-server` is pinned at its first launch. Follow the route it was
    // actually launched with, so `cf_clearance` minted by WebView2 is never replayed from another
    // exit IP (see `ech_desktop::attachment_route_via_gateway`).
    #[cfg(target_os = "windows")]
    let ech_active = ech_desktop::attachment_route_via_gateway(
        lindo_ech::current_gateway_port(),
        ech_desktop::windows_webview_gateway_port(),
    );
    let client = build_attachment_http_client(&snapshot.user_agent, ech_active)?;

    let lookup_host = tauri_host(&app);
    let lookup_app = &lookup_host;
    let mut http_result =
        download_attachment_with_lookup(&client, &parsed_url, &snapshot, &stage_dir, |key| async move {
            engine.resolve_upload_short_url(lookup_app, &key).await
        })
        .await?;

    if http_result.ok {
        if let Some(staged_str) = http_result.saved_path.clone() {
            let staged_path = PathBuf::from(&staged_str);
            let suggested_owned = http_result
                .file_name
                .as_deref()
                .filter(|s| {
                    let trimmed = s.trim();
                    !trimmed.is_empty() && !trimmed.starts_with("attachment.") && trimmed != "attachment"
                })
                .map(|s| s.to_string())
                .or_else(|| caller_suggested_name.clone())
                .or_else(|| {
                    http_result
                        .file_name
                        .as_deref()
                        .filter(|s| !s.trim().is_empty())
                        .map(|s| s.to_string())
                })
                .unwrap_or_else(|| "attachment".to_string());
            let suggested = suggested_owned.as_str();
            match pick_save_file_path(suggested, &downloads_dir).await? {
                Some(dest_path) => {
                    if let Err(err) = move_staged_file_to_destination(&staged_path, &dest_path).await {
                        let _ = std::fs::remove_file(&staged_path);
                        return Err(err);
                    }
                    let final_name = dest_path
                        .file_name()
                        .and_then(|s| s.to_str())
                        .unwrap_or(suggested)
                        .to_string();
                    let opened = open_downloaded_attachment(&app, &dest_path).await;
                    http_result.file_name = Some(final_name);
                    http_result.saved_path = Some(dest_path.to_string_lossy().to_string());
                    http_result.opened = opened;
                }
                None => {
                    let _ = std::fs::remove_file(&staged_path);
                    return Ok(SiteAttachmentDownloadResult::err(0, "cancelled", "已取消保存"));
                }
            }
        }
    } else {
        bridge::record_native_diag_ring(
            "WARN",
            "NETWORK",
            "Attachment",
            &format!(
                "Attachment download failed (kind={}, status={})",
                http_result.error_kind.as_deref().unwrap_or("error"),
                http_result.status
            ),
            http_result.error_message.as_deref(),
        );
    }

    Ok(http_result)
}

