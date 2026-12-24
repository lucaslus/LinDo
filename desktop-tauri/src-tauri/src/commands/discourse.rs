// @contract
// Owned state:    DROPPED_FILE_ALLOWLIST (30s OS drag-and-drop path allowlist)
// Inputs/Events:  discourse_call, site_request, site_upload, cancel_site_upload, read_clipboard_media, read_dropped_files, site_fetch_media
// Forbidden:      reading arbitrary non-dropped local paths
// Log tag:        [desktop.discourse]
// Targeted test:  cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked

use crate::*;

pub(crate) static DROPPED_FILE_ALLOWLIST: OnceLock<Mutex<HashMap<PathBuf, Instant>>> = OnceLock::new();

pub(crate) fn dropped_allowlist() -> &'static Mutex<HashMap<PathBuf, Instant>> {
    DROPPED_FILE_ALLOWLIST.get_or_init(|| Mutex::new(HashMap::new()))
}

pub(crate) fn record_os_dropped_paths(paths: &[PathBuf]) {
    let Ok(mut map) = dropped_allowlist().lock() else {
        return;
    };
    let now = Instant::now();
    map.retain(|_, exp| *exp > now);
    let exp = now + Duration::from_secs(30);
    for p in paths.iter().take(20) {
        map.insert(p.clone(), exp);
        if let Ok(canon) = std::fs::canonicalize(p) {
            map.insert(canon, exp);
        }
    }
    while map.len() > 64 {
        if let Some(oldest) = map
            .iter()
            .min_by_key(|(_, v)| **v)
            .map(|(k, _)| k.clone())
        {
            map.remove(&oldest);
        } else {
            break;
        }
    }
}

pub(crate) fn is_path_os_dropped(path: &Path) -> bool {
    let Ok(mut map) = dropped_allowlist().lock() else {
        return false;
    };
    let now = Instant::now();
    map.retain(|_, exp| *exp > now);
    if map.contains_key(path) {
        return true;
    }
    if let Ok(canon) = std::fs::canonicalize(path) {
        if map.contains_key(&canon) {
            return true;
        }
    }
    false
}

pub(crate) fn guess_mime_from_ext(ext: &str) -> &'static str {
    match ext {
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "svg" => "image/svg+xml",
        "avif" => "image/avif",
        "bmp" => "image/bmp",
        "tif" | "tiff" => "image/tiff",
        "heic" => "image/heic",
        "heif" => "image/heif",
        "pdf" => "application/pdf",
        "txt" => "text/plain",
        "md" => "text/markdown",
        "json" => "application/json",
        "zip" => "application/zip",
        "mp4" => "video/mp4",
        "webm" => "video/webm",
        "mov" => "video/quicktime",
        _ => "application/octet-stream",
    }
}



#[tauri::command]
pub async fn discourse_call(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    op: String,
    params: serde_json::Value,
) -> Result<serde_json::Value, String> {
    let host = tauri_host(&app);
    engine.discourse_call(&host, &op, params).await
}

#[tauri::command]
pub async fn site_request(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    url: String,
    method: String,
    form: Option<HashMap<String, String>>,
    headers: Option<HashMap<String, String>>,
    expected_session: Option<bridge::ExpectedSession>,
) -> Result<SiteHttpResponse, String> {
    let host = tauri_host(&app);
    engine.request_for_session(&host, &url, &method, form, headers, expected_session.as_ref()).await
}

#[tauri::command]
pub async fn site_upload(
    app: AppHandle,
    engine: State<'_, Arc<BridgeEngine>>,
    filename: String,
    mime: String,
    data_base64: String,
    expected_session: Option<bridge::ExpectedSession>,
    upload_type: Option<String>,
    upload_id: Option<String>,
) -> Result<SiteHttpResponse, String> {
    let host = tauri_host(&app);
    engine
        .upload(
            &host,
            &filename,
            &mime,
            &data_base64,
            expected_session.as_ref(),
            upload_type.as_deref(),
            upload_id.as_deref(),
        )
        .await
}

#[tauri::command]
pub async fn cancel_site_upload(
    engine: State<'_, Arc<BridgeEngine>>,
    upload_id: String,
) -> Result<(), String> {
    engine.cancel_upload(&upload_id).await;
    Ok(())
}

#[tauri::command]
pub async fn read_clipboard_media(
    engine: State<'_, Arc<BridgeEngine>>,
    only_file_urls: Option<bool>,
) -> Result<ClipboardMediaResult, String> {
    engine
        .read_clipboard_media(only_file_urls.unwrap_or(false))
        .await
}

#[tauri::command]
pub async fn read_dropped_files(
    engine: State<'_, Arc<BridgeEngine>>,
    paths: Vec<String>,
) -> Result<Vec<ClipboardMediaItem>, String> {
    const MAX_FILES: usize = 10;
    const MAX_BYTES: usize = 20 * 1024 * 1024;
    let mut out = Vec::new();
    for raw_path in paths.into_iter().take(MAX_FILES) {
        let p = PathBuf::from(&raw_path);
        if !is_path_os_dropped(&p) {
            continue;
        }
        let Ok(meta) = tokio::fs::metadata(&p).await else {
            continue;
        };
        if !meta.is_file() || meta.len() == 0 || meta.len() as usize > MAX_BYTES * 2 {
            continue;
        }
        let orig_name = p
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("attachment")
            .to_string();
        let ext = p
            .extension()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();

        if matches!(ext.as_str(), "heic" | "heif" | "tif" | "tiff" | "bmp") {
            if let Ok(Some(png_b64)) = engine.convert_local_image_to_png(&raw_path).await {
                let stem = p
                    .file_stem()
                    .and_then(|s| s.to_str())
                    .filter(|s| !s.is_empty())
                    .unwrap_or("image");
                out.push(ClipboardMediaItem {
                    filename: format!("{stem}.png"),
                    mime: "image/png".to_string(),
                    data_base64: png_b64,
                });
                continue;
            }
        }
        if meta.len() as usize > MAX_BYTES {
            continue;
        }
        let Ok(bytes) = tokio::fs::read(&p).await else {
            continue;
        };
        if bytes.is_empty() || bytes.len() > MAX_BYTES {
            continue;
        }
        out.push(ClipboardMediaItem {
            filename: orig_name,
            mime: guess_mime_from_ext(&ext).to_string(),
            data_base64: BASE64_STD.encode(&bytes),
        });
    }
    Ok(out)
}

#[tauri::command]
pub async fn site_fetch_media(
    engine: State<'_, Arc<BridgeEngine>>,
    url: String,
) -> Result<ForumMediaPayload, String> {
    engine.fetch_media(&url).await
}

