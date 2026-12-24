// @contract
// Owned state:    INSTALL_LOCK (delegated via update_manifest caches)
// Inputs/Events:  check_app_update, check_beta_app_update, download_and_install_update
// Forbidden:      installing update artifacts without SHA-256 verification
// Log tag:        [desktop.update]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

pub(crate) fn apply_desktop_system_proxy(mut builder: reqwest::ClientBuilder) -> reqwest::ClientBuilder {
    #[cfg(target_os = "macos")]
    if !["HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy"]
        .iter()
        .any(|key| std::env::var_os(key).is_some())
    {
        // Match WebKit per destination (including macOS per-host proxy exceptions and PAC).
        builder = builder.proxy(
            reqwest::Proxy::custom(macos_attachment_proxy).no_proxy(reqwest::NoProxy::from_env()),
        );
    }
    #[cfg(not(target_os = "macos"))]
    if !["HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy"]
        .iter()
        .any(|key| std::env::var_os(key).is_some())
    {
        // Mirror the detected Windows/Linux system HTTP/SOCKS proxy so downloads and updates
        // never bypass Clash/v2rayN and leak `cf_clearance` over a mismatched direct exit IP.
        let env = ech_desktop::detect_net_env();
        if let Some(addr) = env.http_proxy {
            if let Ok(proxy) = reqwest::Proxy::all(format!("http://{addr}")) {
                builder = builder.proxy(proxy);
            }
        } else if let Some(ref up) = env.upstream_proxy {
            let scheme = match up.scheme {
                lindo_ech::proxy::UpstreamProxyScheme::Http => "http",
                lindo_ech::proxy::UpstreamProxyScheme::Socks5 => "socks5h",
            };
            let url = format!("{scheme}://{}:{}", up.host, up.port);
            if let Ok(proxy) = reqwest::Proxy::all(url) {
                builder = builder.proxy(proxy);
            }
        }
    }
    builder
}

pub(crate) fn build_update_http_client(timeout_secs: u64) -> Result<reqwest::Client, String> {
    let builder = reqwest::Client::builder()
        .user_agent(concat!("Lindo-Desktop/", env!("CARGO_PKG_VERSION")))
        .connect_timeout(std::time::Duration::from_secs(15))
        .timeout(std::time::Duration::from_secs(timeout_secs));
    apply_desktop_system_proxy(builder)
        .build()
        .map_err(|e| format!("初始化网络客户端失败: {e}"))
}

pub(crate) fn valid_sha256(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|c| c.is_ascii_hexdigit())
}

pub(crate) fn require_update_sha256(value: &str) -> Result<&str, String> {
    let value = value.trim();
    valid_sha256(value).then_some(value).ok_or_else(|| "更新包缺少有效的 SHA-256 校验值，请重新检查更新".into())
}

pub(crate) fn is_transient_update_download_status(status: reqwest::StatusCode) -> bool {
    status == reqwest::StatusCode::REQUEST_TIMEOUT
        || status == reqwest::StatusCode::TOO_MANY_REQUESTS
        || status.is_server_error()
}

pub(crate) fn hash_file_sha256(path: &std::path::Path) -> Result<(u64, String), String> {
    let mut file = std::fs::File::open(path)
        .map_err(|e| format!("无法打开已下载安装包进行校验: {e}"))?;
    let mut hasher = Sha256::new();
    let mut total: u64 = 0;
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = std::io::Read::read(&mut file, &mut buf)
            .map_err(|e| format!("读取安装包校验失败: {e}"))?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total += n as u64;
    }
    let digest = hasher.finalize();
    let hex: String = digest.iter().map(|b| format!("{b:02x}")).collect();
    Ok((total, hex))
}

pub(crate) async fn stream_download_once_with_resume(
    client: &reqwest::Client,
    url: &str,
    part_path: &std::path::Path,
    on_progress: &mut impl FnMut(u64, u64),
) -> Result<u64, (String, bool)> {
    let resume_from = std::fs::metadata(part_path).map(|m| m.len()).unwrap_or(0);
    let mut req = client.get(url).header("Cache-Control", "no-cache");
    if resume_from > 0 {
        req = req.header("Range", format!("bytes={resume_from}-"));
    }
    let resp = req
        .send()
        .await
        .map_err(|e| (format!("无法连接安装包下载源: {e}"), true))?;

    let status = resp.status();
    if status == reqwest::StatusCode::RANGE_NOT_SATISFIABLE && resume_from > 0 {
        return Ok(resume_from);
    }
    if status != reqwest::StatusCode::PARTIAL_CONTENT && !status.is_success() {
        return Err((
            format!("安装包下载失败 (HTTP {})", status.as_u16()),
            is_transient_update_download_status(status),
        ));
    }

    let appending = status == reqwest::StatusCode::PARTIAL_CONTENT && resume_from > 0;
    let content_len = resp.content_length().unwrap_or(0);
    let total_bytes = if appending && content_len > 0 {
        resume_from.saturating_add(content_len)
    } else {
        content_len
    };
    let mut downloaded: u64 = if appending { resume_from } else { 0 };
    on_progress(downloaded, total_bytes);

    let mut file = if appending {
        std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(part_path)
            .map_err(|e| (format!("无法续写本地安装包缓存: {e}"), false))?
    } else {
        std::fs::File::create(part_path)
            .map_err(|e| (format!("无法创建本地安装包文件: {e}"), false))?
    };

    let mut last_emit = std::time::Instant::now();
    let mut stream = resp.bytes_stream();
    let chunk_timeout = std::time::Duration::from_secs(35);

    loop {
        let next_chunk = match tokio::time::timeout(chunk_timeout, stream.next()).await {
            Ok(Some(Ok(c))) => c,
            Ok(Some(Err(e))) => {
                let _ = std::io::Write::flush(&mut file);
                return Err((format!("下载数据包中断: {e}"), true));
            }
            Ok(None) => break,
            Err(_) => {
                let _ = std::io::Write::flush(&mut file);
                return Err(("下载数据流超时，正在尝试断点续传".to_string(), true));
            }
        };
        if let Err(e) = std::io::Write::write_all(&mut file, &next_chunk) {
            drop(file);
            let _ = std::fs::remove_file(part_path);
            return Err((format!("写入本地安装包失败: {e}"), false));
        }
        downloaded += next_chunk.len() as u64;

        if last_emit.elapsed() >= std::time::Duration::from_millis(80) {
            on_progress(downloaded, total_bytes);
            last_emit = std::time::Instant::now();
        }
    }
    if let Err(e) = std::io::Write::flush(&mut file) {
        drop(file);
        let _ = std::fs::remove_file(part_path);
        return Err((format!("刷新安装包缓存失败: {e}"), false));
    }
    drop(file);
    on_progress(downloaded, total_bytes.max(downloaded));
    Ok(downloaded)
}

pub(crate) async fn stream_download_and_verify_sha256(
    url: &str,
    dest_path: &std::path::Path,
    expected_sha256: &str,
    mut on_progress: impl FnMut(u64, u64),
) -> Result<(u64, String), String> {
    let expected = require_update_sha256(expected_sha256)?;
    let client = build_update_http_client(600)?;
    let part_path = dest_path.with_extension(
        dest_path
            .extension()
            .and_then(|e| e.to_str())
            .map(|e| format!("{e}.part"))
            .unwrap_or_else(|| "part".to_string()),
    );

    const MAX_ATTEMPTS: usize = 3;
    let mut attempt = 0;
    loop {
        attempt += 1;
        match stream_download_once_with_resume(&client, url, &part_path, &mut on_progress).await {
            Ok(_) => break,
            Err((err, retryable)) if retryable && attempt < MAX_ATTEMPTS => {
                tokio::time::sleep(std::time::Duration::from_millis(700 * (attempt as u64))).await;
                let _ = err;
            }
            Err((err, _)) => return Err(err),
        }
    }

    let (downloaded, actual_hex) = hash_file_sha256(&part_path)?;
    if !actual_hex.eq_ignore_ascii_case(expected) {
        let _ = std::fs::remove_file(&part_path);
        let _ = std::fs::remove_file(dest_path);
        return Err("安装包 SHA-256 完整性校验不一致，已安全拦截安装".to_string());
    }

    if dest_path.exists() {
        let _ = std::fs::remove_file(dest_path);
    }
    std::fs::rename(&part_path, dest_path).or_else(|_| {
        std::fs::copy(&part_path, dest_path)
            .map(|_| {
                let _ = std::fs::remove_file(&part_path);
            })
            .map_err(|e| format!("无法保存已校验安装包: {e}"))
    })?;

    Ok((downloaded, actual_hex))
}

pub(crate) fn current_desktop_target() -> (&'static str, &'static str, String) {
    let target_os = if cfg!(target_os = "windows") {
        "windows"
    } else if cfg!(target_os = "linux") {
        "linux"
    } else {
        "macos"
    };
    let arch = if cfg!(target_arch = "x86_64") {
        "x64"
    } else {
        "arm64"
    };
    let arch_tag = if target_os == "windows" {
        format!("windows-{arch}")
    } else if target_os == "linux" {
        format!("linux-{arch}")
    } else {
        arch.to_string()
    };
    (target_os, arch, arch_tag)
}

pub(crate) fn empty_update_info(current_version: String, arch_tag: String) -> DesktopUpdateInfo {
    DesktopUpdateInfo {
        current_version: current_version.clone(),
        latest_version: current_version,
        has_update: false,
        arch: arch_tag,
        zip_url: String::new(),
        dmg_url: GITHUB_RELEASES_PAGE.to_string(),
        sha256: String::new(),
        updated_at: String::new(),
        notes: Vec::new(),
    }
}

pub(crate) async fn hydrate_and_parse_github_release(
    client: &reqwest::Client,
    release: &serde_json::Value,
    current_version: &str,
    target_os: &str,
    arch: &str,
    allow_prerelease: bool,
) -> DesktopUpdateInfo {
    // Check if an optional `latest.json` asset is attached to the GitHub Release
    let mut manifest_json: Option<serde_json::Value> = None;
    if let Some(assets) = release.get("assets").and_then(|v| v.as_array()) {
        if let Some(manifest_asset) = assets.iter().find(|a| {
            a.get("name")
                .and_then(|n| n.as_str())
                .map(|n| n.eq_ignore_ascii_case("latest.json"))
                .unwrap_or(false)
        }) {
            if let Some(dl_url) = manifest_asset
                .get("browser_download_url")
                .and_then(|u| u.as_str())
                .filter(|url| {
                    official_asset_url(
                        release["tag_name"].as_str().unwrap_or(""),
                        "latest.json",
                        url,
                    )
                })
            {
                if let Ok(m_resp) = client
                    .get(dl_url)
                    .header("Cache-Control", "no-cache")
                    .send()
                    .await
                {
                    if m_resp.status().is_success() {
                        manifest_json = m_resp.json::<serde_json::Value>().await.ok();
                    }
                }
            }
        }
    }

    let windows_install_kind = detect_windows_install_kind();
    let mut parsed = parse_github_release_for_desktop_channel(
        release,
        manifest_json.as_ref(),
        None,
        current_version,
        target_os,
        arch,
        windows_install_kind,
        allow_prerelease,
    );

    if parsed.sha256.is_empty() && (!parsed.zip_url.is_empty() || !parsed.dmg_url.is_empty()) {
        if let Some(assets) = release.get("assets").and_then(|v| v.as_array()) {
            if let Some(sums_asset) = assets.iter().find(|a| {
                a.get("name")
                    .and_then(|n| n.as_str())
                    .map(|n| n.eq_ignore_ascii_case("SHA256SUMS.txt"))
                    .unwrap_or(false)
            }) {
                if let Some(dl_url) = sums_asset
                    .get("browser_download_url")
                    .and_then(|u| u.as_str())
                    .filter(|url| {
                        official_asset_url(
                            release["tag_name"].as_str().unwrap_or(""),
                            "SHA256SUMS.txt",
                            url,
                        )
                    })
                {
                    if let Ok(s_resp) = client
                        .get(dl_url)
                        .header("Cache-Control", "no-cache")
                        .send()
                        .await
                    {
                        if s_resp.status().is_success() {
                            if let Ok(sums_raw) = s_resp.text().await {
                                parsed = parse_github_release_for_desktop_channel(
                                    release,
                                    manifest_json.as_ref(),
                                    Some(&sums_raw),
                                    current_version,
                                    target_os,
                                    arch,
                                    windows_install_kind,
                                    allow_prerelease,
                                );
                            }
                        }
                    }
                }
            }
        }
    }

    parsed
}

pub(crate) fn parse_static_manifest_for_desktop_channel(
    manifest: &serde_json::Value,
    current_version: &str,
    target_os: &str,
    arch: &str,
    beta_channel: bool,
) -> Option<DesktopUpdateInfo> {
    let rel_obj = if beta_channel {
        manifest.get("beta").or_else(|| {
            (manifest.get("prerelease").and_then(|v| v.as_bool()) == Some(true)
                && manifest.get("assets").and_then(|v| v.as_array()).is_some())
            .then_some(manifest)
        })?
    } else {
        manifest.get("stable").or_else(|| {
            (manifest.get("prerelease").and_then(|v| v.as_bool()) != Some(true)
                && manifest.get("assets").and_then(|v| v.as_array()).is_some())
            .then_some(manifest)
        })?
    };
    let windows_install_kind = detect_windows_install_kind();
    let parsed = parse_github_release_for_desktop_channel(
        rel_obj,
        None,
        None,
        current_version,
        target_os,
        arch,
        windows_install_kind,
        beta_channel,
    );
    if parsed.latest_version.trim().is_empty() {
        return None;
    }
    if parsed.has_update
        && ((parsed.zip_url.is_empty() && parsed.dmg_url.is_empty())
            || !valid_sha256(parsed.sha256.trim()))
    {
        return None;
    }
    Some(parsed)
}

pub(crate) fn synthesize_release_value_from_sums(tag: &str, sums_raw: &str) -> Option<serde_json::Value> {
    let clean_tag = tag.trim();
    if clean_tag.is_empty()
        || !clean_tag
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
    {
        return None;
    }
    let mut assets = Vec::new();
    for line in sums_raw.lines() {
        let trimmed = line.trim();
        if trimmed.len() < 66 {
            continue;
        }
        let mut parts = trimmed.split_whitespace();
        let Some(sha) = parts.next() else { continue };
        let Some(raw_name) = parts.next() else { continue };
        if !valid_sha256(sha) {
            continue;
        }
        let fname = raw_name
            .trim_start_matches('*')
            .rsplit('/')
            .next()
            .unwrap_or("")
            .trim();
        if fname.is_empty()
            || !fname
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
        {
            continue;
        }
        assets.push(serde_json::json!({
            "name": fname,
            "size": 0,
            "browser_download_url": format!("{GITHUB_RELEASES_PAGE}/download/{clean_tag}/{fname}"),
            "digest": format!("sha256:{}", sha.to_ascii_lowercase()),
        }));
    }
    if assets.is_empty() {
        return None;
    }
    Some(serde_json::json!({
        "tag_name": clean_tag,
        "prerelease": clean_tag.trim_start_matches('v').contains('-'),
        "draft": false,
        "assets": assets,
    }))
}

pub(crate) fn append_cache_buster_with_ts(url: &str, ts_ms: u128) -> String {
    let sep = if url.contains('?') { '&' } else { '?' };
    format!("{url}{sep}_t={ts_ms}")
}

pub(crate) fn append_cache_buster(url: &str) -> String {
    let ts_ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    append_cache_buster_with_ts(url, ts_ms)
}

pub(crate) fn select_freshest_desktop_update_candidate(
    candidates: Vec<DesktopUpdateInfo>,
) -> Option<DesktopUpdateInfo> {
    candidates.into_iter().max_by(|a, b| {
        a.has_update
            .cmp(&b.has_update)
            .then_with(|| compare_semver(&a.latest_version, &b.latest_version))
    })
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn windows_nsis_update_params() -> &'static str {
    "/P /UPDATE /R"
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
pub(crate) fn windows_msi_update_args(pkg_path: &Path) -> Vec<String> {
    vec![
        "/i".to_string(),
        pkg_path.display().to_string(),
        "/passive".to_string(),
    ]
}

pub(crate) async fn try_fetch_desktop_update_via_static_or_redirect(
    client: &reqwest::Client,
    current_version: &str,
    target_os: &str,
    arch: &str,
    beta_channel: bool,
) -> Option<DesktopUpdateInfo> {
    let manifest_urls: &[&str] = if beta_channel {
        &[PAGES_STATIC_UPDATE_MANIFEST_URL]
    } else {
        // Release asset manifest updates atomically with the published GitHub Release;
        // check it before the GitHub Pages mirror so a stale Pages CDN never hides a new release.
        &[
            RELEASE_ASSET_STATIC_UPDATE_MANIFEST_URL,
            PAGES_STATIC_UPDATE_MANIFEST_URL,
        ]
    };
    let mut stale_candidates: Vec<DesktopUpdateInfo> = Vec::new();
    for &m_url in manifest_urls {
        let req_url = append_cache_buster(m_url);
        if let Ok(resp) = client
            .get(&req_url)
            .header("Cache-Control", "no-cache")
            .send()
            .await
        {
            if resp.status().is_success() {
                if let Ok(val) = resp.json::<serde_json::Value>().await {
                    if let Some(parsed) = parse_static_manifest_for_desktop_channel(
                        &val,
                        current_version,
                        target_os,
                        arch,
                        beta_channel,
                    ) {
                        if parsed.has_update {
                            return Some(parsed);
                        }
                        stale_candidates.push(parsed);
                    }
                }
            }
        }
    }
    if beta_channel {
        // Never short-circuit beta checks on a stale Pages manifest reporting has_update=false;
        // fall through to `/releases?per_page=20` ETag API check.
        return None;
    }
    let no_redir_builder = reqwest::Client::builder()
        .user_agent(concat!("Lindo-Desktop/", env!("CARGO_PKG_VERSION")))
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(std::time::Duration::from_secs(8))
        .timeout(std::time::Duration::from_secs(8));
    let Ok(no_redir_client) = apply_desktop_system_proxy(no_redir_builder).build() else {
        return select_freshest_desktop_update_candidate(stale_candidates);
    };
    let Ok(redir_resp) = no_redir_client
        .get(GITHUB_LATEST_RELEASE_REDIRECT_URL)
        .header("Accept", "text/html")
        .send()
        .await
    else {
        return select_freshest_desktop_update_candidate(stale_candidates);
    };
    if !redir_resp.status().is_redirection() {
        return select_freshest_desktop_update_candidate(stale_candidates);
    }
    let loc = redir_resp
        .headers()
        .get(reqwest::header::LOCATION)?
        .to_str()
        .ok()?;
    let tag = loc
        .split_once("/releases/tag/")?
        .1
        .split(['?', '#'])
        .next()?
        .trim_matches('/');
    if tag.is_empty() {
        return None;
    }
    let clean_tag_ver = tag.trim_start_matches(['v', 'V']).trim();
    if !clean_tag_ver.is_empty()
        && compare_semver(clean_tag_ver, current_version) != std::cmp::Ordering::Greater
    {
        return Some(DesktopUpdateInfo {
            current_version: current_version.to_string(),
            latest_version: clean_tag_ver.to_string(),
            has_update: false,
            arch: format!("{target_os}-{arch}"),
            zip_url: String::new(),
            dmg_url: String::new(),
            sha256: String::new(),
            updated_at: String::new(),
            notes: Vec::new(),
        });
    }
    let sums_url = format!("{GITHUB_RELEASES_PAGE}/download/{tag}/SHA256SUMS.txt");
    let sums_resp = client
        .get(&sums_url)
        .header("Cache-Control", "no-cache")
        .send()
        .await
        .ok()?;
    if !sums_resp.status().is_success() {
        return None;
    }
    let sums_raw = sums_resp.text().await.ok()?;
    let synth_release = synthesize_release_value_from_sums(tag, &sums_raw)?;
    let latest_meta = match client
        .get(format!("{GITHUB_RELEASES_PAGE}/download/{tag}/latest.json"))
        .header("Cache-Control", "no-cache")
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => r.json::<serde_json::Value>().await.ok(),
        _ => None,
    };
    let parsed = parse_github_release_for_desktop_channel(
        &synth_release,
        latest_meta.as_ref(),
        Some(&sums_raw),
        current_version,
        target_os,
        arch,
        detect_windows_install_kind(),
        false,
    );
    if parsed.has_update
        && ((parsed.zip_url.is_empty() && parsed.dmg_url.is_empty())
            || !valid_sha256(parsed.sha256.trim()))
    {
        return None;
    }
    Some(parsed)
}

pub(crate) async fn fetch_github_api_json_with_etag(
    client: &reqwest::Client,
    base_url: &str,
) -> Result<Option<String>, String> {
    let cached = update_etag_cache()
        .lock()
        .ok()
        .and_then(|g| g.get(base_url).cloned());
    let req_url = if cached.is_some() {
        base_url.to_string()
    } else {
        let ts = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or(0);
        let sep = if base_url.contains('?') { '&' } else { '?' };
        format!("{base_url}{sep}_t={ts}")
    };
    let mut req = client
        .get(&req_url)
        .header("Accept", "application/vnd.github+json");
    if let Some((ref etag, _)) = cached {
        req = req.header("If-None-Match", etag);
    } else {
        req = req.header("Cache-Control", "no-cache");
    }
    let resp = req
        .send()
        .await
        .map_err(|e| format!("连接 GitHub Release 失败，请检查网络后重试: {e}"))?;
    let http_code = resp.status().as_u16();
    if http_code == 404 {
        return Ok(None);
    }
    if http_code == 304 {
        if let Some((_, body)) = cached {
            return Ok(Some(body));
        }
    }
    if !(200..300).contains(&http_code) {
        return Err(format!(
            "GitHub Release 接口响应异常 (HTTP {http_code})，请稍后再试"
        ));
    }
    let etag = resp
        .headers()
        .get(reqwest::header::ETAG)
        .and_then(|v| v.to_str().ok())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    let text = resp
        .text()
        .await
        .map_err(|_| "GitHub Release 数据读取失败".to_string())?;
    if let Some(tag_val) = etag {
        if let Ok(mut guard) = update_etag_cache().lock() {
            guard.insert(base_url.to_string(), (tag_val, text.clone()));
        }
    }
    Ok(Some(text))
}

#[tauri::command]
pub async fn check_app_update() -> Result<DesktopUpdateInfo, String> {
    let current_version = env!("CARGO_PKG_VERSION").to_string();
    let (target_os, arch, arch_tag) = current_desktop_target();

    let client = build_update_http_client(12)?;
    let parsed = if let Some(via_static) = try_fetch_desktop_update_via_static_or_redirect(
        &client,
        &current_version,
        target_os,
        arch,
        false,
    )
    .await
    {
        via_static
    } else {
        let Some(raw_body) = fetch_github_api_json_with_etag(&client, GITHUB_LATEST_RELEASE_API).await? else {
            return Ok(empty_update_info(current_version, arch_tag));
        };
        let release: serde_json::Value = serde_json::from_str(&raw_body)
            .map_err(|_| "GitHub Release 数据解析失败".to_string())?;
        hydrate_and_parse_github_release(
            &client,
            &release,
            &current_version,
            target_os,
            arch,
            false,
        )
        .await
    };

    remember_checked_update(UpdateChannel::Stable, &parsed);
    if !parsed.has_update {
        if let (Ok(_idle), Some(home)) = (INSTALL_LOCK.try_lock(), dirs::home_dir().or_else(dirs::cache_dir)) {
            let updates_dir = home.join(".lindo").join("updates");
            clean_stale_update_entries(&updates_dir);
            let _ = std::fs::remove_dir(&updates_dir);
        }
    }
    Ok(parsed)
}

#[tauri::command]
pub async fn check_beta_app_update() -> Result<DesktopUpdateInfo, String> {
    let current_version = env!("CARGO_PKG_VERSION").to_string();
    let (target_os, arch, arch_tag) = current_desktop_target();

    let client = build_update_http_client(12)?;
    if let Some(via_static) = try_fetch_desktop_update_via_static_or_redirect(
        &client,
        &current_version,
        target_os,
        arch,
        true,
    )
    .await
    {
        remember_checked_update(UpdateChannel::Beta, &via_static);
        return Ok(via_static);
    }

    let list_url = format!("{GITHUB_RELEASES_LIST_API}?per_page=20");
    let Some(raw_body) = fetch_github_api_json_with_etag(&client, &list_url).await? else {
        return Ok(empty_update_info(current_version, arch_tag));
    };
    let releases: Vec<serde_json::Value> = serde_json::from_str(&raw_body)
        .map_err(|_| "GitHub Release 数据解析失败".to_string())?;

    let Some(latest_beta) = select_latest_beta_release(&releases) else {
        return Ok(empty_update_info(current_version, arch_tag));
    };

    let parsed = hydrate_and_parse_github_release(
        &client,
        latest_beta,
        &current_version,
        target_os,
        arch,
        true,
    )
    .await;
    remember_checked_update(UpdateChannel::Beta, &parsed);
    Ok(parsed)
}


#[cfg(target_os = "macos")]
pub(crate) fn find_running_macos_app_bundle() -> Option<std::path::PathBuf> {
    let exe = std::env::current_exe().ok()?;
    for anc in exe.ancestors() {
        if anc.extension().and_then(|e| e.to_str()) == Some("app") {
            return Some(anc.to_path_buf());
        }
    }
    None
}

pub(crate) fn install_asset<'a>(release: &'a DesktopUpdateInfo, expected_version: &str) -> Result<(&'a str, &'a str), String> {
    if !release.has_update || release.latest_version != expected_version {
        return Err("可用版本已变化，请重新检查更新".into());
    }
    let url = if release.zip_url.is_empty() { &release.dmg_url } else { &release.zip_url };
    Ok((url, require_update_sha256(&release.sha256)?))
}

pub(crate) fn sanitize_update_version_token(version: &str) -> String {
    let cleaned: String = version
        .trim()
        .trim_start_matches(['v', 'V'])
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_') {
                c
            } else {
                '_'
            }
        })
        .take(32)
        .collect();
    let trimmed = cleaned.trim_matches(['.', '-', '_']);
    if trimmed.is_empty() {
        "latest".to_string()
    } else {
        trimmed.to_string()
    }
}

pub(crate) fn build_unique_update_filename(
    target_url: &str,
    expected_version: &str,
    timestamp_ms: u128,
    pid: u32,
) -> String {
    let lower_url = target_url
        .split(['?', '#'])
        .next()
        .unwrap_or(target_url)
        .to_ascii_lowercase();
    let ver = sanitize_update_version_token(expected_version);
    if lower_url.ends_with(".exe") {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}-setup.exe")
    } else if lower_url.ends_with(".msi") {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}.msi")
    } else if lower_url.ends_with(".pkg.tar.zst") {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}.pkg.tar.zst")
    } else if lower_url.ends_with(".appimage") {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}.AppImage")
    } else if lower_url.ends_with(".deb") {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}.deb")
    } else if lower_url.ends_with(".rpm") {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}.rpm")
    } else if lower_url.ends_with(".tar.gz") {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}.tar.gz")
    } else if lower_url.ends_with(".zip") {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}.zip")
    } else {
        format!("Lindo-update-{ver}-{timestamp_ms}-{pid}.dmg")
    }
}

/// Best-effort cleanup of stale update cache entries: ignores individual locked files
/// (e.g. Windows Defender / antivirus scanners or a previously opened installer handle)
/// so new updates are never blocked by stale locks.
pub(crate) fn clean_stale_update_entries_preserving(base_dir: &Path, preserve_prefix: Option<&str>) {
    let Ok(entries) = std::fs::read_dir(base_dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            let _ = std::fs::remove_dir_all(&path);
        } else {
            if let Some(prefix) = preserve_prefix {
                if let Some(fname) = path.file_name().and_then(|n| n.to_str()) {
                    if fname.starts_with(prefix) && fname.ends_with(".part") {
                        continue;
                    }
                }
            }
            let _ = std::fs::remove_file(&path);
        }
    }
}

pub(crate) fn clean_stale_update_entries(base_dir: &Path) {
    clean_stale_update_entries_preserving(base_dir, None);
}

#[cfg_attr(not(test), allow(dead_code))]
pub(crate) fn prepare_update_cache_dir(base_dir: &Path) -> Result<(), String> {
    if base_dir.is_file() {
        let _ = std::fs::remove_file(base_dir);
    } else if base_dir.is_dir() {
        clean_stale_update_entries(base_dir);
    }
    std::fs::create_dir_all(base_dir).map_err(|e| format!("无法创建更新缓存目录: {e}"))
}

pub(crate) fn prepare_update_cache_dir_preserving(base_dir: &Path, preserve_prefix: &str) -> Result<(), String> {
    if base_dir.is_file() {
        let _ = std::fs::remove_file(base_dir);
    } else if base_dir.is_dir() {
        clean_stale_update_entries_preserving(base_dir, Some(preserve_prefix));
    }
    std::fs::create_dir_all(base_dir).map_err(|e| format!("无法创建更新缓存目录: {e}"))
}

#[cfg(target_os = "windows")]
pub(crate) async fn launch_windows_installer(pkg_path: &Path, is_msi: bool) -> Result<(), String> {
    let path_owned = pkg_path.to_path_buf();
    tokio::task::spawn_blocking(move || {
        if is_msi {
            let args = windows_msi_update_args(&path_owned);
            match std::process::Command::new("msiexec").args(&args).spawn() {
                Ok(_) => Ok(()),
                Err(msi_err) => {
                    bridge::record_native_diag_ring(
                        "WARN",
                        "SYSTEM",
                        "Updater",
                        "msiexec 启动失败，回退系统 ShellExecute",
                        Some(&msi_err.to_string()),
                    );
                    match tauri_plugin_opener::open_path(&path_owned, None::<&str>) {
                        Ok(()) => Ok(()),
                        Err(tauri_plugin_opener::Error::Io(io_err))
                            if io_err.raw_os_error() == Some(1223) =>
                        {
                            Err("已取消管理员授权，未启动 MSI 安装程序".to_string())
                        }
                        Err(shell_err) => Err(format!(
                            "启动 MSI 安装程序失败: {msi_err} (回退启动失败: {shell_err})"
                        )),
                    }
                }
            }
        } else {
            // Pass `/P /UPDATE /R` to Tauri's NSIS installer via Win32 ShellExecuteW so in-app
            // upgrades skip the uninstall/reinstall wizard, overwrite cleanly in place, and relaunch.
            use core::ffi::c_void;
            #[link(name = "shell32")]
            extern "system" {
                fn ShellExecuteW(
                    hwnd: *mut c_void,
                    lpOperation: *const u16,
                    lpFile: *const u16,
                    lpParameters: *const u16,
                    lpDirectory: *const u16,
                    nShowCmd: i32,
                ) -> isize;
            }
            const SW_SHOWNORMAL: i32 = 1;
            const SE_ERR_ACCESSDENIED: isize = 5;
            let op_w: Vec<u16> = "open".encode_utf16().chain(std::iter::once(0)).collect();
            let file_w: Vec<u16> = path_owned
                .as_os_str()
                .to_string_lossy()
                .encode_utf16()
                .chain(std::iter::once(0))
                .collect();
            let params_w: Vec<u16> = windows_nsis_update_params()
                .encode_utf16()
                .chain(std::iter::once(0))
                .collect();
            let rc = unsafe {
                ShellExecuteW(
                    std::ptr::null_mut(),
                    op_w.as_ptr(),
                    file_w.as_ptr(),
                    params_w.as_ptr(),
                    std::ptr::null(),
                    SW_SHOWNORMAL,
                )
            };
            if rc > 32 {
                return Ok(());
            }
            if rc == SE_ERR_ACCESSDENIED {
                return Err("已取消管理员授权，未启动 Windows 安装程序".to_string());
            }
            bridge::record_native_diag_ring(
                "WARN",
                "SYSTEM",
                "Updater",
                "ShellExecuteW(/P /UPDATE /R) 启动失败，回退普通启动",
                Some(&format!("rc={rc}")),
            );
            match tauri_plugin_opener::open_path(&path_owned, None::<&str>) {
                Ok(()) => Ok(()),
                Err(tauri_plugin_opener::Error::Io(io_err))
                    if io_err.raw_os_error() == Some(1223) =>
                {
                    Err("已取消管理员授权，未启动 Windows 安装程序".to_string())
                }
                Err(shell_err) => {
                    std::process::Command::new(&path_owned)
                        .args(["/P", "/UPDATE", "/R"])
                        .spawn()
                        .map(|_| ())
                        .map_err(|spawn_err| {
                            format!(
                                "启动 Windows 安装程序失败: {shell_err} (直接启动失败: {spawn_err})"
                            )
                        })
                }
            }
        }
    })
    .await
    .map_err(|e| format!("启动 Windows 安装程序任务异常: {e}"))?
}

#[tauri::command]
pub async fn download_and_install_update(
    app: AppHandle,
    expected_version: String,
    channel: Option<String>,
) -> Result<String, String> {
    let parsed_channel = UpdateChannel::from_opt(channel.as_deref())?;
    let _install = INSTALL_LOCK.try_lock().map_err(|_| "更新正在进行中")?;
    let release = if let Some(cached) = take_recent_checked_update(parsed_channel, &expected_version) {
        cached
    } else {
        match parsed_channel {
            UpdateChannel::Stable => check_app_update().await?,
            UpdateChannel::Beta => check_beta_app_update().await?,
        }
    };
    let (target_url, expected_sha256) = install_asset(&release, &expected_version)?;

    let lower_url = target_url
        .split(['?', '#'])
        .next()
        .unwrap_or(target_url)
        .to_ascii_lowercase();
    let pid = std::process::id();
    let pkg_filename = build_unique_update_filename(target_url, &expected_version, 0, pid);
    let preserve_prefix = format!("Lindo-{expected_version}-");

    let base_dir = legacy::lindo_home_dir().join("updates");
    prepare_update_cache_dir_preserving(&base_dir, &preserve_prefix)?;

    let pkg_path = base_dir.join(&pkg_filename);
    bridge::emit_diag(
        &tauri_host(&app),
        "INFO",
        "SYSTEM",
        "Updater",
        &format!("开始下载更新 v{expected_version}"),
        Some(&format!("channel={parsed_channel:?} file={pkg_filename}")),
    );
    record_startup(&format!(
        "update download start v{expected_version} channel={parsed_channel:?} file={pkg_filename}"
    ));

    let app_progress = app.clone();
    #[cfg_attr(not(target_os = "macos"), allow(unused_variables))]
    let (downloaded_bytes, verified_sha) = match stream_download_and_verify_sha256(
        target_url,
        &pkg_path,
        expected_sha256,
        move |downloaded, total| {
            let pct = if total > 0 {
                ((downloaded.saturating_mul(94)) / total).clamp(1, 94) as u8
            } else if downloaded > 0 {
                55
            } else {
                2
            };
            let _ = app_progress.emit(
                "lindo://update-progress",
                UpdateProgressEvent {
                    stage: "downloading".to_string(),
                    downloaded_bytes: downloaded,
                    total_bytes: total,
                    percent: pct,
                    message: "正在下载并校验新版本安装包...".to_string(),
                },
            );
        },
    )
    .await
    {
        Ok(res) => res,
        Err(err) => {
            bridge::emit_diag(
                &tauri_host(&app),
                "ERROR",
                "SYSTEM",
                "Updater",
                &format!("更新下载或 SHA-256 校验失败 v{expected_version}"),
                Some(&err),
            );
            record_startup(&format!("update download/verify failed v{expected_version}: {err}"));
            return Err(err);
        }
    };
    let sha_prefix: String = verified_sha.chars().take(12).collect();
    bridge::emit_diag(
        &tauri_host(&app),
        "INFO",
        "SYSTEM",
        "Updater",
        &format!("更新包下载并校验通过 v{expected_version} ({downloaded_bytes}B)"),
        Some(&format!("file={pkg_filename} sha256={sha_prefix}")),
    );
    record_startup(&format!(
        "update verified v{expected_version} bytes={downloaded_bytes} sha256={sha_prefix}"
    ));

    #[cfg(target_os = "windows")]
    {
        if lower_url.ends_with(".zip") {
            let _ = app.emit(
                "lindo://update-progress",
                UpdateProgressEvent {
                    stage: "installing".to_string(),
                    downloaded_bytes,
                    total_bytes: downloaded_bytes,
                    percent: 100,
                    message: "便携版压缩包校验通过，已在文件管理器中定位，请关闭程序后覆盖解压".to_string(),
                },
            );
            let _ = std::process::Command::new("explorer.exe")
                .arg(format!("/select,{}", pkg_path.display()))
                .spawn();
            bridge::emit_diag(
                &tauri_host(&app),
                "INFO",
                "SYSTEM",
                "Updater",
                "已下载并定位 Windows 便携版更新包",
                Some(&format!("file={pkg_filename}")),
            );
            return Ok("revealed_portable_zip".to_string());
        }
        let _ = app.emit(
            "lindo://update-progress",
            UpdateProgressEvent {
                stage: "installing".to_string(),
                downloaded_bytes,
                total_bytes: downloaded_bytes,
                percent: 100,
                message: "完整性校验通过，正在启动安装向导...".to_string(),
            },
        );
        let is_msi = lower_url.ends_with(".msi");
        if let Err(err) = launch_windows_installer(&pkg_path, is_msi).await {
            bridge::emit_diag(
                &tauri_host(&app),
                "ERROR",
                "SYSTEM",
                "Updater",
                "启动 Windows 安装程序失败",
                Some(&format!("msi={is_msi} err={err}")),
            );
            record_startup(&format!("windows installer launch failed msi={is_msi}: {err}"));
            return Err(err);
        }
        bridge::emit_diag(
            &tauri_host(&app),
            "INFO",
            "SYSTEM",
            "Updater",
            "已启动 Windows 安装程序，准备退出主进程",
            Some(&format!("msi={is_msi} file={pkg_filename}")),
        );
        record_startup(&format!("windows installer launched msi={is_msi} file={pkg_filename}"));
        tokio::time::sleep(std::time::Duration::from_millis(320)).await;
        EXPLICIT_QUIT_REQUESTED.store(true, Ordering::SeqCst);
        app.exit(0);
        return Ok("launched_windows_installer".to_string());
    }

    #[cfg(target_os = "macos")]
    {
        if !lower_url.ends_with(".zip") {
            let status = tokio::process::Command::new("/usr/bin/open").arg(&pkg_path)
                .status().await.map_err(|e| format!("无法打开安装包: {e}"))?;
            if !status.success() {
                bridge::emit_diag(&tauri_host(&app), "ERROR", "SYSTEM", "Updater", "打开 macOS DMG 安装包失败", None);
                return Err("无法打开安装包".into());
            }
            bridge::emit_diag(&tauri_host(&app), "INFO", "SYSTEM", "Updater", "已打开 macOS DMG 安装包", Some(&pkg_filename));
            return Ok("opened_dmg".to_string());
        }

        let _ = app.emit(
            "lindo://update-progress",
            UpdateProgressEvent {
                stage: "installing".to_string(),
                downloaded_bytes,
                total_bytes: downloaded_bytes,
                percent: 98,
                message: "正在解压并安装新版本...".to_string(),
            },
        );

        // On a disk image or a read-only installation, reveal the verified bundle for
        // manual installation instead of modifying a separate copy in /Applications.
        let target = find_running_macos_app_bundle().filter(|path| !path.starts_with("/Volumes"));
        let stage = target.as_deref().and_then(Path::parent)
            .and_then(|parent| macos_update::staging_dir(parent).ok());
        let extract_ts_ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis();
        let extract_dir = stage.as_ref().map(|dir| dir.path().to_owned())
            .unwrap_or_else(|| base_dir.join(format!("extracted-{extract_ts_ms}-{pid}")));
        std::fs::create_dir_all(&extract_dir).map_err(|e| format!("无法创建解压目录: {e}"))?;
        let status = tokio::process::Command::new("/usr/bin/ditto")
            .args(["-x", "-k"]).arg(&pkg_path).arg(&extract_dir).status().await
            .map_err(|e| format!("解压安装包失败: {e}"))?;
        if !status.success() {
            bridge::emit_diag(&tauri_host(&app), "ERROR", "SYSTEM", "Updater", "解压 macOS 更新包失败 (ditto)", None);
            return Err("解压 Lindo.app 失败".into());
        }
        let extracted = extract_dir.join("Lindo.app");
        let signature = tokio::process::Command::new("/usr/bin/codesign")
            .args(["--verify", "--deep", "--strict"]).arg(&extracted).status().await
            .map_err(|e| format!("无法检查应用签名: {e}"))?;
        if !signature.success() {
            bridge::emit_diag(&tauri_host(&app), "ERROR", "SYSTEM", "Updater", "macOS 更新包签名校验未通过 (codesign)", None);
            return Err("更新包的应用签名无效".into());
        }

        if let (Some(stage), Some(target)) = (stage, target) {
            use std::os::unix::process::CommandExt;
            let executable = std::env::current_exe().map_err(|e| e.to_string())?;
            let relative = executable.strip_prefix(&target).map_err(|e| e.to_string())?;
            if !extracted.join(relative).is_file() {
                bridge::emit_diag(&tauri_host(&app), "ERROR", "SYSTEM", "Updater", "macOS 更新包缺少主可执行文件", None);
                return Err("更新包缺少应用程序".into());
            }
            record_startup(&format!(
                "macos update atomic swap+exec v{expected_version} target={}",
                target.display()
            ));
            bridge::emit_diag(
                &tauri_host(&app),
                "INFO",
                "SYSTEM",
                "Updater",
                &format!("正在原子替换应用包并重启 v{expected_version}"),
                None,
            );
            let mut restart = std::process::Command::new(&executable);
            restart.env(macos_update::BACKUP_ENV, stage.path().file_name().unwrap());
            // exec keeps the running process intact on failure. On success its old
            // single-instance listener closes before the replacement initializes.
            let err = macos_update::replace_and_restart(stage, &target, || restart.exec());
            bridge::emit_diag(&tauri_host(&app), "ERROR", "SYSTEM", "Updater", "macOS 更新替换或重启失败", Some(&err));
            record_startup(&format!("macos update swap/exec failed: {err}"));
            return Err(err);
        }

        app.opener().reveal_item_in_dir(&extracted)
            .map_err(|e| format!("无法在访达中显示更新包: {e}"))?;
        bridge::emit_diag(
            &tauri_host(&app),
            "INFO",
            "SYSTEM",
            "Updater",
            "无法就地替换，已在访达中显示解压后的更新包",
            Some(&extracted.display().to_string()),
        );
        let _ = app.emit(
            "lindo://update-progress",
            UpdateProgressEvent {
                stage: "done".to_string(),
                downloaded_bytes,
                total_bytes: downloaded_bytes,
                percent: 100,
                message: "已下载并准备就绪".to_string(),
            },
        );
        return Ok("revealed_in_finder".to_string());
    }

    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        let dest_path = if let Some(dl_dir) = dirs::download_dir()
            .or_else(|| dirs::home_dir().map(|h| h.join("Downloads")))
        {
            let _ = std::fs::create_dir_all(&dl_dir);
            let out_name = target_url
                .split('?')
                .next()
                .unwrap_or(target_url)
                .rsplit('/')
                .next()
                .filter(|s| !s.is_empty())
                .unwrap_or(&pkg_filename);
            let out_path = dl_dir.join(out_name);
            if std::fs::copy(&pkg_path, &out_path).is_ok() {
                out_path
            } else {
                pkg_path.clone()
            }
        } else {
            pkg_path.clone()
        };
        #[cfg(unix)]
        if lower_url.ends_with(".appimage") {
            use std::os::unix::fs::PermissionsExt;
            if let Ok(meta) = std::fs::metadata(&dest_path) {
                let mut perms = meta.permissions();
                perms.set_mode(0o755);
                let _ = std::fs::set_permissions(&dest_path, perms);
            }
        }
        bridge::emit_diag(
            &tauri_host(&app),
            "INFO",
            "SYSTEM",
            "Updater",
            "Linux 更新包已保存到本地目录",
            Some(&dest_path.display().to_string()),
        );
        let _ = app.emit(
            "lindo://update-progress",
            UpdateProgressEvent {
                stage: "done".to_string(),
                downloaded_bytes,
                total_bytes: downloaded_bytes,
                percent: 100,
                message: format!("已下载并校验完成：{}", dest_path.display()),
            },
        );
        let _ = app.opener().reveal_item_in_dir(&dest_path);
        Ok("downloaded_linux_package".to_string())
    }
}

pub(crate) const MAX_ATTACHMENT_REDIRECTS: usize = 5;
pub(crate) const MAX_WEBVIEW_ATTACHMENT_BYTES: usize = 10 * 1024 * 1024;
pub(crate) const MAX_ATTACHMENT_DOWNLOAD_BYTES: u64 = 150 * 1024 * 1024;
