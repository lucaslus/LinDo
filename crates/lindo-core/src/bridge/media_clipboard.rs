// @contract
// Owned state:    MediaCacheState (accessed via BridgeEngine.inner)
// Inputs/Events:  fetch_media*, read_clipboard_media, fetch_site_attachment_via_webview
// Forbidden:      mutating session auth state or clearing cf_clearance
// Log tag:        [cache.media]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib bridge::tests::media_cache

use super::*;

pub(super) const MAX_MEDIA_CACHE_ITEMS: usize = 192;
pub(super) const MAX_MEDIA_CACHE_SINGLE_BYTES: usize = 4 * 1024 * 1024;
pub(super) const MAX_MEDIA_CACHE_TOTAL_BYTES: usize = 36 * 1024 * 1024;
/// Hard ceiling on single binary asset pulled through the JS->Base64->IPC media bridge (12 MB).
/// Prevents huge uploaded videos/GIFs from multiplying 6-8x across WebView2 + Rust IPC heaps.
pub(crate) const MAX_MEDIA_BRIDGE_FETCH_BYTES: usize = 12 * 1024 * 1024;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ForumMediaPayload {
    pub status: u16,
    pub content_type: String,
    pub data_base64: String,
}

pub(super) struct MediaCacheState {
    pub(super) entries: HashMap<String, (ForumMediaPayload, usize)>,
    pub(super) order: VecDeque<String>,
    pub(super) total_bytes: usize,
}

impl Default for MediaCacheState {
    fn default() -> Self {
        Self {
            entries: HashMap::new(),
            order: VecDeque::new(),
            total_bytes: 0,
        }
    }
}

impl MediaCacheState {
    pub(super) fn clear(&mut self) -> (usize, usize) {
        let count = self.entries.len();
        let bytes = self.total_bytes;
        self.entries.clear();
        self.order.clear();
        self.total_bytes = 0;
        (count, bytes)
    }

    pub(super) fn get(&mut self, url: &str) -> Option<ForumMediaPayload> {
        let payload = self.entries.get(url)?.0.clone();
        if let Some(pos) = self.order.iter().position(|k| k == url) {
            self.order.remove(pos);
            self.order.push_back(url.to_string());
        }
        Some(payload)
    }

    pub(super) fn insert(&mut self, url: String, payload: ForumMediaPayload) {
        let approx_bytes = payload.data_base64.len();
        if approx_bytes == 0 || approx_bytes > MAX_MEDIA_CACHE_SINGLE_BYTES {
            return;
        }
        if let Some((_, old_len)) = self.entries.remove(&url) {
            self.total_bytes = self.total_bytes.saturating_sub(old_len);
            if let Some(pos) = self.order.iter().position(|k| k == &url) {
                self.order.remove(pos);
            }
        }
        self.total_bytes += approx_bytes;
        self.order.push_back(url.clone());
        self.entries.insert(url, (payload, approx_bytes));

        while self.entries.len() > MAX_MEDIA_CACHE_ITEMS
            || self.total_bytes > MAX_MEDIA_CACHE_TOTAL_BYTES
        {
            let Some(oldest) = self.order.pop_front() else {
                break;
            };
            if let Some((_, len)) = self.entries.remove(&oldest) {
                self.total_bytes = self.total_bytes.saturating_sub(len);
            }
        }
    }
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
extern "C" {
    pub(super) fn lindo_bridge_command(
        request: i64,
        raw: *const c_char,
        callback: extern "C" fn(i64, *const c_char),
    );
    pub(super) fn lindo_bridge_set_event_callback(callback: extern "C" fn(i64, *const c_char));
    pub(super) fn lindo_bridge_enable_high_refresh();
}


#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClipboardMediaItem {
    pub filename: String,
    pub mime: String,
    pub data_base64: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClipboardMediaResult {
    pub source: String,
    pub items: Vec<ClipboardMediaItem>,
}


impl BridgeEngine {
    pub async fn read_clipboard_media(
        &self,
        only_file_urls: bool,
    ) -> Result<ClipboardMediaResult, String> {
        #[cfg(any(target_os = "macos", target_os = "ios"))]
        {
            let val = native_call(
                "readClipboardMedia",
                json!({ "onlyFileUrls": only_file_urls }),
                6,
            )
            .await?;
            let parsed: ClipboardMediaResult = serde_json::from_value(val).unwrap_or_default();
            Ok(parsed)
        }
        #[cfg(not(any(target_os = "macos", target_os = "ios")))]
        {
            let _ = only_file_urls;
            Ok(ClipboardMediaResult {
                source: "none".to_string(),
                items: Vec::new(),
            })
        }
    }

    pub async fn convert_local_image_to_png(&self, path: &str) -> Result<Option<String>, String> {
        #[cfg(any(target_os = "macos", target_os = "ios"))]
        {
            let val = native_call("convertLocalImageToPng", json!({ "path": path }), 12).await?;
            Ok(val
                .get("dataBase64")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(|s| s.to_string()))
        }
        #[cfg(not(any(target_os = "macos", target_os = "ios")))]
        {
            let _ = path;
            Ok(None)
        }
    }


    /// Fetches `https://linux.do/...` binary assets (`/uploads/...`, animated `.gif` avatars, custom badges)
    /// exclusively inside the same-origin `gHost.web` / `lindo-bridge-host` WebView so the main UI window
    /// (`tauri://localhost` / `http://tauri.localhost`) NEVER sends cross-site requests without `cf_clearance` / `_t`!
    pub async fn fetch_media(&self, url: &str) -> Result<ForumMediaPayload, String> {
        let trimmed_url = url.trim();
        if !Self::is_allowed_forum_url(trimmed_url) {
            return Err("Blocked non-forum media URL".to_string());
        }
        let canonical_url = Self::canonicalize_forum_url(trimmed_url);
        let clean_url = canonical_url.as_ref();

        if let Some(hit) = self.media_cache.lock().unwrap().get(clean_url) {
            return Ok(hit);
        }

        // Single-flight deduplication across concurrent post / reaction / avatar renders.
        // Uses a watch channel + drop guard so cancelling the leader future never deadlocks waiters,
        // and failures propagate cleanly to waiters instead of triggering a retry stampede.
        struct MediaInflightGuard<'a> {
            map: &'a StdMutex<HashMap<String, Arc<tokio::sync::watch::Sender<Option<Result<ForumMediaPayload, String>>>>>>,
            key: String,
            tx: Arc<tokio::sync::watch::Sender<Option<Result<ForumMediaPayload, String>>>>,
            completed: bool,
        }
        impl Drop for MediaInflightGuard<'_> {
            fn drop(&mut self) {
                self.map.lock().unwrap().remove(&self.key);
                if !self.completed {
                    let _ = self.tx.send(Some(Err("Media request cancelled".to_string())));
                }
            }
        }

        let (leader_tx, existing_rx) = {
            let mut inflight = self.media_inflight.lock().unwrap();
            if let Some(tx) = inflight.get(clean_url) {
                (None, Some(tx.subscribe()))
            } else {
                let (tx, _rx) = tokio::sync::watch::channel(None);
                let tx = Arc::new(tx);
                inflight.insert(clean_url.to_string(), Arc::clone(&tx));
                (Some(tx), None)
            }
        };

        if let Some(mut rx) = existing_rx {
            loop {
                if let Some(res) = rx.borrow().clone() {
                    return res;
                }
                if rx.changed().await.is_err() {
                    if let Some(hit) = self.media_cache.lock().unwrap().get(clean_url) {
                        return Ok(hit);
                    }
                    return Err("Media request aborted".to_string());
                }
            }
        }

        let mut guard = MediaInflightGuard {
            map: &self.media_inflight,
            key: clean_url.to_string(),
            tx: leader_tx.unwrap(),
            completed: false,
        };

        let result = self.fetch_media_uncached(clean_url).await;
        if let Ok(ref payload) = result {
            if (200..300).contains(&payload.status) && !payload.data_base64.is_empty() {
                self.media_cache
                    .lock()
                    .unwrap()
                    .insert(clean_url.to_string(), payload.clone());
            }
        }

        let _ = guard.tx.send(Some(result.clone()));
        guard.completed = true;
        drop(guard);
        result
    }

    pub(super) async fn fetch_media_uncached(&self, clean_url: &str) -> Result<ForumMediaPayload, String> {
        {
            let rt = self.inner.lock().unwrap();
            if rt.verifying || rt.bootstrap_challenged || rt.login_window_open {
                return Err("Site verification in progress".to_string());
            }
            let now = Instant::now();
            if let Some(until) = rt.media_cooldown_until {
                if now < until {
                    return Err("Media cooldown active".to_string());
                }
            }
            if let Some(until) = rt.rate_limit_until {
                if now < until {
                    return Err("Rate limit cooldown active".to_string());
                }
            }
            if let Some(until) = rt.fg_challenge_until {
                if now < until {
                    return Err("Foreground challenge cooldown active".to_string());
                }
            }
            if let Some(until) = rt.bg_challenge_until {
                if now < until {
                    return Err("Challenge cooldown active".to_string());
                }
            }
        }
        // Yield politely while foreground JSON API calls are active so subresource image `fetch()` never spikes Cloudflare burst counters
        let mut waited_ms = 0u64;
        while waited_ms < 560 && self.active_fg_requests.load(Ordering::Relaxed) > 0 {
            tokio::time::sleep(Duration::from_millis(80)).await;
            waited_ms += 80;
        }
        // 3-lane image concurrency gate + smooth media pacer (emojis also pace uncached network fetches while still using force-cache)
        let lower_url = clean_url.to_ascii_lowercase();
        let is_emoji = lower_url.contains("/images/emoji/") || lower_url.contains("/svg-sprite/");
        let is_avatar = lower_url.contains("/user_avatar/") || lower_url.contains("/letter_avatar");
        let sem = if is_emoji {
            &self.emoji_sem
        } else if is_avatar {
            &self.avatar_sem
        } else {
            &self.media_sem
        };
        let _permit = sem.acquire().await.ok();
        let _total_permit = self.total_media_sem.acquire().await.ok();
        let pace_wait = {
            let floor = if self.active_fg_requests.load(Ordering::Relaxed) > 0 {
                1.0
            } else {
                0.0
            };
            self.media_pacer.lock().unwrap().reserve(Instant::now(), floor)
        };
        if !pace_wait.is_zero() {
            tokio::time::sleep(pace_wait).await;
        }
        {
            let rt = self.inner.lock().unwrap();
            let now = Instant::now();
            if rt.verifying || rt.bootstrap_challenged || rt.login_window_open
                || rt.media_cooldown_until.is_some_and(|u| now < u)
                || rt.rate_limit_until.is_some_and(|u| now < u)
                || rt.fg_challenge_until.is_some_and(|u| now < u)
                || rt.bg_challenge_until.is_some_and(|u| now < u)
            {
                return Err("Site verification required".to_string());
            }
        }
        let _active_media_op = self.enter_active_bridge_op();
        self.ensure_ready(false).await?;
        {
            let rt = self.inner.lock().unwrap();
            if rt.verifying || rt.bootstrap_challenged || rt.login_window_open {
                return Err("Site verification required".to_string());
            }
        }
        #[cfg(all(target_os = "linux", not(target_env = "ohos")))]
        if let Some(app) = global_core_host() {
            app.ensure_host_cert_pinned_for_url(clean_url).await;
        }
        let cache_mode = if is_emoji || is_avatar { "force-cache" } else { "default" };
        let mut media_headers = serde_json::Map::new();
        media_headers.insert(
            "Accept".to_string(),
            json!("image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8"),
        );
        if let Some((api_key, client_id)) = self.host_user_api_key_if_no_browser_t(clean_url) {
            media_headers.insert("User-Api-Key".to_string(), json!(api_key));
            if !client_id.is_empty() {
                media_headers.insert("User-Api-Client-Id".to_string(), json!(client_id));
            }
        }
        let cfg = json!({
            "url": clean_url,
            "cacheMode": cache_mode,
            "maxBytes": MAX_MEDIA_BRIDGE_FETCH_BYTES,
            "headers": Value::Object(media_headers),
        });
        let script = format!(
            r#"(async () => {{
                const c = {cfg};
                if (location.origin !== 'https://linux.do') return null;
                const maxBytes = Number(c.maxBytes) || 12582912;
                const r = await fetch(c.url, {{
                    method: 'GET',
                    credentials: 'include',
                    cache: c.cacheMode || 'default',
                    referrer: 'https://linux.do/',
                    referrerPolicy: 'strict-origin-when-cross-origin',
                    headers: c.headers || {{ 'Accept': 'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8' }},
                    signal: AbortSignal.timeout(20000)
                }});
                const cf = r.headers.get('cf-mitigated') || '';
                const ct = r.headers.get('content-type') || 'image/png';
                if (!r.ok || cf === 'challenge' || ct.toLowerCase().includes('text/html')) {{
                    const ra = r.headers.get('retry-after') || '';
                    try {{ await r.body?.cancel(); }} catch (_) {{}}
                    return {{ status: r.status || 502, contentType: ct, dataBase64: '', challenge: cf, retryAfter: ra }};
                }}
                const clRaw = r.headers.get('content-length');
                const clNum = clRaw ? Number(clRaw) : 0;
                if (Number.isFinite(clNum) && clNum > maxBytes) {{
                    try {{ await r.body?.cancel(); }} catch (_) {{}}
                    return {{ status: 413, contentType: ct, dataBase64: '', challenge: '' }};
                }}
                const buf = await r.arrayBuffer();
                const bytes = new Uint8Array(buf);
                if (!bytes.length) return {{ status: 204, contentType: ct, dataBase64: '', challenge: '' }};
                if (bytes.length > maxBytes) {{
                    return {{ status: 413, contentType: ct, dataBase64: '', challenge: '' }};
                }}
                const chunk = 0x8000;
                const parts = [];
                for (let i = 0; i < bytes.length; i += chunk) {{
                    parts.push(String.fromCharCode.apply(null, bytes.subarray(i, i + chunk)));
                }}
                return {{ status: r.status, contentType: ct, dataBase64: btoa(parts.join('')), challenge: '' }};
            }})()"#
        );

        let res = {
            let _nav = self.nav_lock.read().await;
            native_call("evaluate", json!({ "script": script }), 25).await?
        };
        let status = res.get("status").and_then(|v| v.as_u64()).unwrap_or(502) as u16;
        let content_type = res
            .get("contentType")
            .and_then(|v| v.as_str())
            .unwrap_or("image/png")
            .to_string();
        let data_base64 = res
            .get("dataBase64")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let cf_hdr = res.get("challenge").and_then(|v| v.as_str()).unwrap_or("");
        if status == 429 || cf_hdr == "challenge" {
            // Isolate image throttling to `media_cooldown_until` so subresource fetches never lock out foreground API calls,
            // while still honoring server Retry-After hints (clamped to [4s, 60s]).
            let now = Instant::now();
            self.media_pacer.lock().unwrap().on_rate_limit(now);
            let default_secs = if cf_hdr == "challenge" { 8u64 } else { 4u64 };
            let retry_after_secs = res
                .get("retryAfter")
                .and_then(|v| v.as_str())
                .and_then(|s| s.trim().parse::<u64>().ok())
                .map(|s| s.clamp(4, 60));
            let cooldown = retry_after_secs.unwrap_or(default_secs).max(default_secs);
            let until = now + Duration::from_secs(cooldown);
            let mut rt = self.inner.lock().unwrap();
            rt.media_cooldown_until = Some(rt.media_cooldown_until.map_or(until, |old| old.max(until)));
        } else if (200..300).contains(&status) {
            self.media_pacer.lock().unwrap().on_success(Instant::now());
        }
        Ok(ForumMediaPayload {
            status,
            content_type,
            data_base64,
        })
    }

    /// Collects the current read-only attachment cookies (`_t`, `cf_clearance`, `__cf_bm`, `_cfuvid` —
    /// strictly excluding ephemeral `_rt` and mutable `_forum_session` so Rust `reqwest` media downloads
    /// never replay single-use refresh tokens or desync browser session rotation) and exact WebView `User-Agent`.
    pub async fn attachment_session_snapshot(
        &self,
        target: &url::Url,
    ) -> Result<AttachmentSessionSnapshot, String> {
        let canonical_str = Self::canonicalize_forum_url(target.as_str());
        let canonical_url = url::Url::parse(canonical_str.as_ref()).unwrap_or_else(|_| target.clone());
        // CDN links need neither a forum navigation nor a cookie-store read. A pending
        // forum challenge must not turn a direct file download into a verification loop.
        if !crate::platform_bridge::is_verification_origin(&canonical_url) {
            let (user_agent, has_host_api_key) = {
                let rt = self.inner.lock().unwrap();
                (rt.bridge_ua.clone(), rt.host_user_api_key.is_some())
            };
            return Ok(AttachmentSessionSnapshot {
                cookie_header: String::new(),
                user_agent,
                is_logged_in: self.state.lock().unwrap().current_user.is_some() || has_host_api_key,
                bootstrap_challenged: false,
                origin_ready: false,
            });
        }
        let _active_snap_op = self.enter_active_bridge_op();
        self.ensure_ready(false).await?;
        let cookies_val = native_call("cookies", json!({}), 10).await.ok();

        let allowed = ["_t", "cf_clearance", "__cf_bm", "_cfuvid"];
        let mut deduped: HashMap<String, (String, bool)> = HashMap::new();
        let mut cf_candidates: Vec<(String, bool)> = Vec::new();

        if let Some(arr) = cookies_val
            .as_ref()
            .and_then(|v| v.get("cookies"))
            .and_then(|c| c.as_array())
        {
            for item in arr {
                let Some(name) = item.get("name").and_then(|n| n.as_str()) else {
                    continue;
                };
                let Some(value) = item.get("value").and_then(|v| v.as_str()) else {
                    continue;
                };
                if value.is_empty() || !allowed.contains(&name) {
                    continue;
                }
                let host_only = item.get("hostOnly").and_then(|h| h.as_bool()).unwrap_or(true);
                if name == "cf_clearance" {
                    if Self::is_forum_clearance(item) {
                        cf_candidates.push((value.to_string(), host_only));
                    }
                    continue;
                }
                if !Self::is_forum_root_cookie_domain(item) {
                    continue;
                }
                let is_cf_domain_cookie = matches!(name, "__cf_bm" | "_cfuvid");
                let replace = match deduped.get(name) {
                    None => true,
                    Some((_, prev_host_only)) => {
                        if is_cf_domain_cookie {
                            !host_only || *prev_host_only
                        } else {
                            host_only || !*prev_host_only
                        }
                    }
                };
                if replace {
                    deduped.insert(name.to_string(), (value.to_string(), host_only));
                }
            }
        }

        if let Some(cf_val) = self
            .cf_authority
            .lock()
            .unwrap()
            .select_winner(&cf_candidates, false, now_epoch_ms())
        {
            deduped.insert("cf_clearance".to_string(), (cf_val, false));
        }

        let has_host_api_key = self.inner.lock().unwrap().host_user_api_key.is_some();
        let (is_logged_in, persisted_raw_cookies, persisted_ua) = {
            let st = self.state.lock().unwrap();
            (
                st.current_user.is_some() || has_host_api_key,
                st.raw_cookies.clone(),
                st.last_bridge_ua.clone(),
            )
        };

        if is_logged_in {
            let saved_map = Self::parse_cookie_map(&persisted_raw_cookies);
            for auth_name in ["_t"] {
                if !deduped.contains_key(auth_name) {
                    if let Some(saved_val) = saved_map.get(auth_name) {
                        if !saved_val.is_empty() && saved_val != "demo_session_token" {
                            deduped.insert(auth_name.to_string(), (saved_val.clone(), true));
                        }
                    }
                }
            }
        }

        let mut pairs = Vec::new();
        for name in allowed {
            if let Some((value, _)) = deduped.get(name) {
                pairs.push(format!("{name}={value}"));
            }
        }

        let (mut user_agent, origin_ready, bootstrap_challenged) = {
            let rt = self.inner.lock().unwrap();
            (
                rt.bridge_ua.clone(),
                rt.origin_ready,
                rt.bootstrap_challenged,
            )
        };
        if user_agent.is_empty() {
            if let Ok(status_obj) = native_call("status", json!({}), 5).await {
                if let Some(ua) = status_obj
                    .get("bridgeUa")
                    .and_then(|v| v.as_str())
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    user_agent = ua.to_string();
                    self.inner.lock().unwrap().bridge_ua = user_agent.clone();
                }
            }
        }
        if user_agent.is_empty() {
            user_agent = persisted_ua;
        }

        Ok(AttachmentSessionSnapshot {
            cookie_header: pairs.join("; "),
            user_agent,
            is_logged_in,
            bootstrap_challenged,
            origin_ready,
        })
    }

    /// Fetches a same-origin `https://linux.do/...` attachment inside the authenticated bridge WebView.
    /// Uses the browser's exact TLS fingerprint, cookies, `cf_clearance`, and ECH proxy.
    /// If Discourse 302-redirects to a cross-origin CDN lacking CORS headers (e.g. `cdn3.ldstatic.com`)
    /// or the file exceeds `max_bytes`, returns `fallback_to_http = true` so the caller seamlessly
    /// switches to authenticated HTTP streaming + `/uploads/lookup-urls`.
    pub async fn fetch_site_attachment_via_webview(
        &self,
        url: &str,
        max_bytes: usize,
    ) -> Result<WebViewAttachmentFetchResult, String> {
        use base64::{engine::general_purpose::STANDARD as BASE64_STD, Engine as _};
        let _active_att_op = self.enter_active_bridge_op();
        let canonical_url = Self::canonicalize_forum_url(url);
        let url = canonical_url.as_ref();

        #[cfg(all(target_os = "linux", not(target_env = "ohos")))]
        if let Some(app) = global_core_host() {
            app.ensure_host_cert_pinned_for_url(url).await;
        }

        let mut att_headers = serde_json::Map::new();
        att_headers.insert(
            "Accept".to_string(),
            json!("application/pdf,application/octet-stream,*/*;q=0.9"),
        );
        if let Some((api_key, client_id)) = self.host_user_api_key_if_no_browser_t(url) {
            att_headers.insert("User-Api-Key".to_string(), json!(api_key));
            if !client_id.is_empty() {
                att_headers.insert("User-Api-Client-Id".to_string(), json!(client_id));
            }
        }
        let cfg = json!({
            "url": url,
            "maxBytes": max_bytes,
            "headers": Value::Object(att_headers),
        });
        let script = format!(
            r#"(async () => {{
                const c = {cfg};
                if (location.origin !== 'https://linux.do') {{
                    return {{ fallbackToHttp: true, fallbackReason: 'origin_not_ready' }};
                }}
                const maxBytes = Number(c.maxBytes) || 10485760;
                let r;
                try {{
                    r = await fetch(c.url, {{
                        method: 'GET',
                        credentials: 'same-origin',
                        cache: 'no-store',
                        redirect: 'manual',
                        referrer: 'https://linux.do/',
                        referrerPolicy: 'strict-origin-when-cross-origin',
                        headers: c.headers || {{ 'Accept': 'application/pdf,application/octet-stream,*/*;q=0.9' }},
                        signal: AbortSignal.timeout(45000)
                    }});
                }} catch (err) {{
                    return {{
                        fallbackToHttp: true,
                        fallbackReason: String((err && err.message) || err || 'fetch_failed')
                    }};
                }}
                const cf = r.headers.get('cf-mitigated') || '';
                const ct = r.headers.get('content-type') || '';
                if (r.type === 'opaqueredirect' || (r.status >= 300 && r.status < 400)) {{
                    return {{ fallbackToHttp: true, fallbackReason: 'validate_redirect_hops' }};
                }}
                const cd = r.headers.get('content-disposition') || '';
                const finalUrl = r.url || c.url;
                const ctLower = ct.toLowerCase();
                if (!r.ok || cf.toLowerCase() === 'challenge' || ctLower.includes('text/html') || ctLower.includes('application/xhtml')) {{
                    let snippet = '';
                    try {{
                        if (r.body && typeof r.body.getReader === 'function') {{
                            const errReader = r.body.getReader();
                            const dec = new TextDecoder('utf-8', {{ fatal: false }});
                            let readBytes = 0;
                            while (readBytes < 4096) {{
                                const step = await errReader.read();
                                if (step.done) break;
                                if (step.value && step.value.byteLength) {{
                                    const slice = step.value.subarray(0, 4096 - readBytes);
                                    snippet += dec.decode(slice, {{ stream: true }});
                                    readBytes += slice.byteLength;
                                }}
                            }}
                            try {{ await errReader.cancel(); }} catch (_) {{}}
                        }} else {{
                            const text = await r.text();
                            snippet = text.slice(0, 4096);
                        }}
                    }} catch (_) {{}}
                    return {{
                        status: r.status || 502,
                        contentType: ct,
                        contentDisposition: cd,
                        finalUrl,
                        cfMitigated: cf,
                        errorSnippet: snippet,
                        dataBase64: '',
                        fallbackToHttp: false,
                        fallbackReason: ''
                    }};
                }}
                const clRaw = r.headers.get('content-length');
                const clNum = clRaw ? Number(clRaw) : 0;
                if (Number.isFinite(clNum) && clNum > maxBytes) {{
                    try {{ await r.body?.cancel(); }} catch (_) {{}}
                    return {{
                        status: r.status,
                        contentType: ct,
                        contentDisposition: cd,
                        finalUrl,
                        cfMitigated: cf,
                        errorSnippet: '',
                        dataBase64: '',
                        fallbackToHttp: true,
                        fallbackReason: 'too_large_for_webview'
                    }};
                }}
                // Stream chunks with an immediate hard cap so chunked / missing Content-Length
                // responses can NEVER allocate unbounded RAM inside the WebView.
                const chunks = [];
                let totalLen = 0;
                if (r.body && typeof r.body.getReader === 'function') {{
                    const reader = r.body.getReader();
                    try {{
                        while (true) {{
                            const step = await reader.read();
                            if (step.done) break;
                            const val = step.value;
                            if (!val || !val.byteLength) continue;
                            totalLen += val.byteLength;
                            if (totalLen > maxBytes) {{
                                try {{ await reader.cancel(); }} catch (_) {{}}
                                return {{
                                    status: r.status,
                                    contentType: ct,
                                    contentDisposition: cd,
                                    finalUrl,
                                    cfMitigated: cf,
                                    errorSnippet: '',
                                    dataBase64: '',
                                    fallbackToHttp: true,
                                    fallbackReason: 'too_large_for_webview'
                                }};
                            }}
                            chunks.push(val);
                        }}
                    }} catch (streamErr) {{
                        try {{ await reader.cancel(); }} catch (_) {{}}
                        return {{
                            fallbackToHttp: true,
                            fallbackReason: String((streamErr && streamErr.message) || streamErr || 'stream_read_failed')
                        }};
                    }}
                }} else {{
                    const buf = await r.arrayBuffer();
                    const arr = new Uint8Array(buf);
                    if (arr.length > maxBytes) {{
                        return {{
                            status: r.status,
                            contentType: ct,
                            contentDisposition: cd,
                            finalUrl,
                            cfMitigated: cf,
                            errorSnippet: '',
                            dataBase64: '',
                            fallbackToHttp: true,
                            fallbackReason: 'too_large_for_webview'
                        }};
                    }}
                    totalLen = arr.length;
                    if (totalLen > 0) chunks.push(arr);
                }}
                const bytes = new Uint8Array(totalLen);
                let offset = 0;
                for (const part of chunks) {{
                    bytes.set(part, offset);
                    offset += part.byteLength;
                }}
                const chunk = 0x8000;
                const parts = [];
                for (let i = 0; i < bytes.length; i += chunk) {{
                    parts.push(String.fromCharCode.apply(null, bytes.subarray(i, i + chunk)));
                }}
                return {{
                    status: r.status,
                    contentType: ct,
                    contentDisposition: cd,
                    finalUrl,
                    cfMitigated: cf,
                    errorSnippet: '',
                    dataBase64: btoa(parts.join('')),
                    fallbackToHttp: false,
                    fallbackReason: ''
                }};
            }})()"#
        );

        let res = {
            let _nav = self.nav_lock.read().await;
            native_call("evaluate", json!({ "script": script }), 50).await?
        };
        let fallback_to_http = res
            .get("fallbackToHttp")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let fallback_reason = res
            .get("fallbackReason")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let status = res.get("status").and_then(|v| v.as_u64()).unwrap_or(0) as u16;
        let content_type = res
            .get("contentType")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let content_disposition = res
            .get("contentDisposition")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let final_url = res
            .get("finalUrl")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .unwrap_or(url)
            .to_string();
        let cf_mitigated = res
            .get("cfMitigated")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let data_base64 = res
            .get("dataBase64")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        let error_snippet = res
            .get("errorSnippet")
            .and_then(|v| v.as_str())
            .unwrap_or("");

        let bytes = if !data_base64.is_empty() {
            BASE64_STD
                .decode(data_base64)
                .map_err(|e| format!("附件数据解码失败: {e}"))?
        } else if !error_snippet.is_empty() {
            error_snippet.as_bytes().to_vec()
        } else {
            Vec::new()
        };

        Ok(WebViewAttachmentFetchResult {
            status,
            content_type,
            content_disposition,
            final_url,
            cf_mitigated,
            bytes,
            fallback_to_http,
            fallback_reason,
        })
    }

    /// Resolves a Discourse `upload://<short_key>` via the authenticated bridge `POST /uploads/lookup-urls`
    /// so cross-origin CDN attachments (e.g. `cdn3.ldstatic.com`) can be fetched directly when `/uploads/short-url/`
    /// 302-redirects across origins or triggers a Cloudflare non-browser TLS check.
    pub async fn resolve_upload_short_url(
        &self,
        app: &CoreHostHandle,
        short_url_key: &str,
    ) -> Option<url::Url> {
        let key = short_url_key.trim();
        if key.is_empty() {
            return None;
        }
        let upload_uri = if key.starts_with("upload://") {
            key.to_string()
        } else {
            format!("upload://{key}")
        };
        let mut form = HashMap::new();
        form.insert("short_urls[0]".to_string(), upload_uri.clone());
        let mut headers = HashMap::new();
        headers.insert("Discourse-Background".to_string(), "true".to_string());
        let resp = self
            .request(
                app,
                "https://linux.do/uploads/lookup-urls",
                "POST",
                Some(form),
                Some(headers),
            )
            .await
            .ok()?;
        if !(200..300).contains(&resp.status) || resp.is_challenge || resp.is_unauthenticated {
            return None;
        }
        let parsed: Value = serde_json::from_str(&resp.body).ok()?;
        attachment_lookup_target(&parsed, &upload_uri)
    }
}

pub(super) fn attachment_lookup_target(parsed: &Value, upload_uri: &str) -> Option<url::Url> {
    let items = parsed.as_array().or_else(|| parsed.get("uploads")?.as_array())?;
    let item = items.iter().find(|item| match item.get("short_url") {
        Some(key) => key.as_str().map(str::trim) == Some(upload_uri),
        None => items.len() == 1,
    })?;
    let target = item.get("url")?.as_str()?.trim();
    if !target.starts_with("https://") && !target.starts_with('/') {
        return None;
    }
    let target = url::Url::parse("https://linux.do/").ok()?.join(target).ok()?;
    let url = crate::validate_site_attachment_url(target.as_str()).ok()?;
    if url.path().to_ascii_lowercase().starts_with("/uploads/short-url/") {
        return None;
    }
    Some(url)
}

