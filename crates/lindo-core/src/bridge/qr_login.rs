// @contract
// Owned state:    PendingRsaGrant / pending_qr_deeplink (via BridgeEngine.inner)
// Inputs/Events:  encode/parse_qr_login_uri, create_qr_login, redeem_otp_session, handle_auth_redirect
// Forbidden:      accepting QR URIs without expiry or logging OTP/API keys
// Log tag:        [bridge.qr_login]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test auth_bdd

use super::*;

#[doc(hidden)]
#[derive(Clone, Default)]
pub struct PendingRsaGrant {
    pub private_base64: String,
    pub nonce: String,
    pub created_at_ms: u64,
}


pub const QR_LOGIN_CURRENT_VERSION: u32 = 2;
pub const QR_LOGIN_APPLICATION_NAME: &str = "Lindo QR Login";
/// Default short TTL for freshly generated cross-device QR login URIs (5 minutes).
pub const QR_LOGIN_DEFAULT_TTL_MS: u64 = 5 * 60 * 1_000;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QrLoginPayload {
    pub version: u32,
    pub api_key: String,
    pub otp: String,
    pub username: String,
    pub expires_at_epoch_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QrLoginGrantDto {
    pub uri: String,
    pub username: String,
    pub expires_at_epoch_ms: u64,
}

#[doc(hidden)]
pub fn percent_encode_component(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for b in raw.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

pub(super) fn percent_decode_query_val(raw: &str) -> Option<String> {
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
        } else if bytes[i] == b'%' {
            if i + 2 >= bytes.len() {
                return None;
            }
            let hex_str = std::str::from_utf8(&bytes[i + 1..i + 3]).ok()?;
            let val = u8::from_str_radix(hex_str, 16).ok()?;
            out.push(val);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

pub fn encode_qr_login_uri(
    api_key: &str,
    otp: &str,
    username: &str,
    expires_at_epoch_ms: u64,
) -> String {
    format!(
        "lindo://qr-login?v={}&k={}&o={}&u={}&exp={}",
        QR_LOGIN_CURRENT_VERSION,
        percent_encode_component(api_key),
        percent_encode_component(otp),
        percent_encode_component(username),
        expires_at_epoch_ms
    )
}

pub(super) fn extract_qr_scheme_and_action(uri: &url::Url) -> (String, String) {
    let scheme = uri.scheme().to_ascii_lowercase();
    let host = uri.host_str().unwrap_or("").to_ascii_lowercase();
    let action = if !host.is_empty() {
        host
    } else {
        uri.path()
            .trim_matches('/')
            .split('/')
            .next()
            .unwrap_or("")
            .to_ascii_lowercase()
    };
    (scheme, action)
}

pub fn is_qr_login_uri(raw: &str) -> bool {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return false;
    }
    let Ok(uri) = url::Url::parse(trimmed) else {
        return false;
    };
    let (scheme, action) = extract_qr_scheme_and_action(&uri);
    scheme == "lindo" && action == "qr-login"
}

pub fn parse_qr_login_uri(raw: &str, now_ms: u64) -> Result<QrLoginPayload, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("无效的登录二维码".to_string());
    }
    let Ok(uri) = url::Url::parse(trimmed) else {
        return Err("无效的登录二维码".to_string());
    };
    let (scheme, action) = extract_qr_scheme_and_action(&uri);
    if scheme != "lindo" || action != "qr-login" {
        return Err("不是 Lindo 登录二维码".to_string());
    }
    if uri.cannot_be_a_base() {
        return Err("无效的登录二维码".to_string());
    }
    let mut params = HashMap::new();
    if let Some(raw_query) = uri.query() {
        for part in raw_query.split('&') {
            if let Some((k, v)) = part.split_once('=') {
                if !k.is_empty() {
                    let dk = percent_decode_query_val(k)
                        .ok_or_else(|| "无效的登录二维码".to_string())?;
                    let dv = percent_decode_query_val(v)
                        .ok_or_else(|| "无效的登录二维码".to_string())?;
                    params.insert(dk, dv);
                }
            }
        }
    }
    let Some(version_i64) = params
        .get("v")
        .and_then(|s| s.trim().parse::<i64>().ok())
    else {
        return Err("无效的登录二维码".to_string());
    };
    if version_i64 != QR_LOGIN_CURRENT_VERSION as i64 {
        return Err("二维码版本不受支持，请升级客户端".to_string());
    }
    let version = QR_LOGIN_CURRENT_VERSION;
    let api_key = params
        .get("k")
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    let otp = params
        .get("o")
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    let username = params
        .get("u")
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    let Some(raw_exp_param) = params.get("exp") else {
        return Err("无效的登录二维码".to_string());
    };
    let trimmed_exp = raw_exp_param.trim();
    let exp_val = if trimmed_exp.is_empty() {
        0i64
    } else {
        let Some(v) = trimmed_exp.parse::<i64>().ok().filter(|&v| v >= 0) else {
            return Err("无效的登录二维码".to_string());
        };
        v
    };
    if api_key.is_empty() || otp.is_empty() {
        return Err("无效的登录二维码".to_string());
    }
    let exp_ms = exp_val as u64;
    if exp_ms > 0 && now_ms > exp_ms {
        return Err("登录二维码已过期，请重新生成".to_string());
    }
    Ok(QrLoginPayload {
        version,
        api_key,
        otp,
        username,
        expires_at_epoch_ms: exp_ms,
    })
}


impl BridgeEngine {
    pub fn start_browser_one_click_auth(&self, app: &CoreHostHandle) -> Result<String, String> {
        let (public_pem, private_b64) = crate::crypto_rsa::generate_rsa_keypair()?;

        let nonce = uuid::Uuid::new_v4().simple().to_string();
        let client_id = { self.state.lock().unwrap().client_id.clone() };
        let now_ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as u64;

        let encode = |s: &str| -> String {
            let mut out = String::new();
            for b in s.bytes() {
                match b {
                    b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                        out.push(b as char)
                    }
                    b' ' => out.push('+'),
                    _ => out.push_str(&format!("%{:02X}", b)),
                }
            }
            out
        };

        let url = format!(
            "https://linux.do/user-api-key/new?application_name={}&client_id={}&scopes=one_time_password&public_key={}&nonce={}&auth_redirect={}&otp=true",
            encode("Lindo"),
            encode(&client_id),
            encode(&public_pem),
            encode(&nonce),
            encode("discourse://auth_redirect")
        );
        {
            let mut rt = self.inner.lock().unwrap();
            save_pending_rsa(&PendingRsaDiskRecord {
                private_base64: private_b64.clone(),
                nonce: nonce.clone(),
                created_at_ms: now_ms,
            });
            rt.pending_rsa = Some(PendingRsaGrant {
                private_base64: private_b64,
                nonce: nonce.clone(),
                created_at_ms: now_ms,
            });
        }
        if app.open_external_url(&url).is_err() {
            let mut rt = self.inner.lock().unwrap();
            if rt.pending_rsa.as_ref().is_some_and(|grant| grant.nonce == nonce) {
                rt.pending_rsa = None;
                clear_pending_rsa();
            }
            return Err("无法打开系统浏览器，请检查默认浏览器设置或使用站内登录".into());
        }
        Ok(url)
    }

    pub(super) fn url_decode(raw: &str) -> String {
        percent_decode_query_val(raw).unwrap_or_else(|| raw.to_string())
    }

    pub async fn revoke_user_api_key_silently(&self, app: &CoreHostHandle, api_key: &str) -> bool {
        let clean = api_key.trim();
        if clean.is_empty() {
            return false;
        }
        let mut headers = HashMap::new();
        headers.insert("User-Api-Key".to_string(), clean.to_string());
        headers.insert("Discourse-Background".to_string(), "true".to_string());
        let res = self
            .request(
                app,
                "https://linux.do/user-api-key/revoke.json",
                "POST",
                Some(HashMap::new()),
                Some(headers),
            )
            .await;
        let ok = matches!(&res, Ok(r) if (200..300).contains(&r.status) && !r.is_challenge);
        if ok {
            emit_diag(
                app,
                "INFO",
                "AUTH",
                "QrLogin",
                "跨设备临时登录 API Key 已自动销毁",
                None,
            );
        } else {
            let status = res.as_ref().map(|r| r.status).unwrap_or(0);
            emit_diag(
                app,
                "WARN",
                "AUTH",
                "QrLogin",
                &format!("跨设备临时登录 API Key 销毁未完成 (HTTP {status})"),
                None,
            );
        }
        ok
    }

    pub(super) fn spawn_ephemeral_api_key_revoke(app: &CoreHostHandle, api_key: Option<&str>) {
        let Some(clean) = api_key.map(|s| s.trim()).filter(|s| !s.is_empty()) else {
            return;
        };
        let key_owned = clean.to_string();
        let app_clone = app.clone();
        spawn_async(async move {
            if let Some(eng) = app_clone.bridge_engine() {
                let _ = eng.revoke_user_api_key_silently(&app_clone, &key_owned).await;
            }
        });
    }

    pub async fn create_qr_login(&self, app: &CoreHostHandle) -> Result<QrLoginGrantDto, String> {
        let (qr_client_id, current_username) = {
            let mut st = self.state.lock().unwrap();
            let uname = match st.current_user.as_ref() {
                Some(user) => {
                    if user.username.trim().is_empty() || user.username == "linuxdo_user" {
                        String::new()
                    } else {
                        user.username.trim().to_string()
                    }
                }
                None => return Err("当前未登录，请先登录账号后再生成登录二维码".to_string()),
            };
            if st.qr_client_id.trim().is_empty() {
                st.qr_client_id = format!("lindo-qr-{}", uuid::Uuid::new_v4());
                save_state(&st);
            }
            (st.qr_client_id.clone(), uname)
        };

        let (public_pem, private_b64) = crate::crypto_rsa::generate_rsa_keypair()?;
        let nonce = uuid::Uuid::new_v4().simple().to_string();

        let mut form = HashMap::new();
        form.insert(
            "application_name".to_string(),
            QR_LOGIN_APPLICATION_NAME.to_string(),
        );
        form.insert("client_id".to_string(), qr_client_id);
        form.insert("scopes".to_string(), "one_time_password".to_string());
        form.insert("public_key".to_string(), public_pem);
        form.insert("nonce".to_string(), nonce.clone());
        form.insert(
            "auth_redirect".to_string(),
            "discourse://auth_redirect".to_string(),
        );

        let res = self
            .request(
                app,
                "https://linux.do/user-api-key.json",
                "POST",
                Some(form),
                None,
            )
            .await?;

        if res.is_challenge {
            return Err("需要先完成站点安全确认后才能生成登录二维码".to_string());
        }
        if res.rate_limited_ms.is_some() || res.status == 429 {
            return Err("生成过于频繁，请稍后再试".to_string());
        }
        if res.is_unauthenticated || res.status == 401 || res.status == 403 {
            if let Ok(err_json) = serde_json::from_str::<Value>(&res.body) {
                if let Some(first_err) = err_json
                    .get("errors")
                    .and_then(|v| v.as_array())
                    .and_then(|arr| arr.first())
                    .and_then(|v| v.as_str())
                    .filter(|s| !s.trim().is_empty())
                {
                    if !first_err.to_ascii_lowercase().contains("logged in") {
                        return Err(first_err.trim().to_string());
                    }
                }
            }
            return Err("登录状态已失效，请重新登录后再试".to_string());
        }
        if !(200..300).contains(&res.status) {
            if let Ok(err_json) = serde_json::from_str::<Value>(&res.body) {
                if let Some(first_err) = err_json
                    .get("errors")
                    .and_then(|v| v.as_array())
                    .and_then(|arr| arr.first())
                    .and_then(|v| v.as_str())
                    .filter(|s| !s.trim().is_empty())
                {
                    return Err(first_err.trim().to_string());
                }
            }
            return Err(format!("生成登录二维码失败 (HTTP {})", res.status));
        }

        let root: Value = serde_json::from_str(&res.body)
            .map_err(|_| "服务端授权响应格式异常，请稍后重试".to_string())?;
        let redirect_url = root
            .get("redirect_url")
            .and_then(|v| v.as_str())
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .ok_or_else(|| "服务端未返回授权结果，请先确认登录状态".to_string())?;

        let (_, query) = redirect_url
            .split_once('?')
            .ok_or_else(|| "授权响应缺少查询载荷".to_string())?;
        let mut params = HashMap::new();
        for pair in query.split('&') {
            if let Some((k, v)) = pair.split_once('=') {
                params.insert(k.to_string(), Self::url_decode(v));
            }
        }

        let normalize_b64 = |s: &str| -> String {
            s.trim()
                .replace(' ', "+")
                .replace('-', "+")
                .replace('_', "/")
        };

        let raw_payload = params
            .get("payload")
            .filter(|s| !s.trim().is_empty())
            .ok_or_else(|| "授权响应缺少加密载荷".to_string())?;
        let plain_payload = crate::crypto_rsa::decrypt_rsa_pkcs1v15(
            &private_b64,
            &normalize_b64(raw_payload),
        )
        .map_err(|_| "授权载荷解密失败".to_string())?;
        let payload_obj: Value = serde_json::from_str(&plain_payload)
            .map_err(|_| "授权载荷解析失败".to_string())?;

        let returned_nonce = payload_obj
            .get("nonce")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if returned_nonce != nonce {
            return Err("授权校验随机数不匹配".to_string());
        }

        let api_key = payload_obj
            .get("key")
            .and_then(|v| v.as_str())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .ok_or_else(|| "授权响应缺少 API Key".to_string())?;

        let otp = if let Some(enc_otp) = params
            .get("oneTimePassword")
            .or_else(|| params.get("one_time_password"))
            .filter(|s| !s.trim().is_empty())
        {
            crate::crypto_rsa::decrypt_rsa_pkcs1v15(&private_b64, &normalize_b64(enc_otp))
                .ok()
                .map(|s| s.trim().to_string())
        } else {
            payload_obj
                .get("one_time_password")
                .and_then(|v| v.as_str())
                .map(|s| s.trim().to_string())
        }
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "一次性登录令牌解密失败".to_string())?;

        let expires_at = now_epoch_ms().saturating_add(QR_LOGIN_DEFAULT_TTL_MS);
        let uri = encode_qr_login_uri(&api_key, &otp, &current_username, expires_at);
        emit_diag(
            app,
            "INFO",
            "AUTH",
            "QrLogin",
            "已生成跨设备一次性登录二维码（5 分钟内有效）",
            None,
        );

        Ok(QrLoginGrantDto {
            uri,
            username: current_username,
            expires_at_epoch_ms: expires_at,
        })
    }

    pub(super) async fn redeem_otp_session(
        &self,
        app: &CoreHostHandle,
        otp_token: &str,
        revoke_api_key: Option<&str>,
        source_tag: &str,
        emit_ui_notice: bool,
    ) -> Result<bool, String> {
        let _ = app.emit("lindo://auth-completing", true);
        let result = self.verify_with_otp(app, otp_token, self.current_is_dark()).await;
        let _ = app.emit("lindo://auth-completing", false);
        match &result {
            Ok(true) => Self::spawn_ephemeral_api_key_revoke(app, revoke_api_key),
            Err(error) => {
                emit_diag(app, "WARN", "AUTH", source_tag, "站点登录确认未完成", None);
                if emit_ui_notice { let _ = app.emit("lindo://auth-notice", error); }
            }
            Ok(false) => {}
        }
        result
    }

    pub async fn redeem_qr_login_uri(
        &self,
        app: &CoreHostHandle,
        raw_uri: &str,
        emit_ui_notice: bool,
    ) -> Result<bool, String> {
        let now_ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as u64;
        let payload = match parse_qr_login_uri(raw_uri, now_ms) {
            Ok(p) => p,
            Err(msg) => {
                if emit_ui_notice {
                    let _ = app.emit("lindo://auth-notice", &msg);
                }
                return Err(msg);
            }
        };

        let dedup_key = format!("qr:{}", payload.otp);
        {
            let rt = self.inner.lock().unwrap();
            if rt.consumed_nonces.contains(&dedup_key) {
                return Ok(true);
            }
        }

        emit_diag(
            app,
            "INFO",
            "AUTH",
            "QrLogin",
            "收到跨设备登录凭证，正在兑换会话",
            None,
        );

        let ok = self
            .redeem_otp_session(
                app,
                &payload.otp,
                Some(&payload.api_key),
                "QrLogin",
                emit_ui_notice,
            )
            .await?;

        if ok {
            let mut rt = self.inner.lock().unwrap();
            if !rt.consumed_nonces.contains(&dedup_key) {
                rt.consumed_nonces.push(dedup_key);
                if rt.consumed_nonces.len() > 16 {
                    rt.consumed_nonces.remove(0);
                }
            }
            return Ok(true);
        }

        if !emit_ui_notice {
            return Err("本次登录确认未完成".to_string());
        }
        Ok(false)
    }

    pub async fn handle_window_redirect(&self, app: &CoreHostHandle, uri: &str, left_site_window: bool) -> Result<bool, String> {
        // The native host has dismissed this panel. Finish its rollback before consuming the callback.
        if left_site_window { drop(self.verify_lock.lock().await); }
        self.handle_auth_redirect(app, uri).await
    }

    pub fn take_pending_qr_deeplink(&self) -> (Option<Value>, Option<String>) {
        let mut rt = self.inner.lock().unwrap();
        (
            rt.pending_qr_deeplink.take(),
            rt.pending_qr_deeplink_error.take(),
        )
    }

    pub fn clear_pending_qr_deeplink(&self) {
        let mut rt = self.inner.lock().unwrap();
        rt.pending_qr_deeplink = None;
        rt.pending_qr_deeplink_error = None;
    }

    pub async fn handle_auth_redirect(&self, app: &CoreHostHandle, uri_str: &str) -> Result<bool, String> {
        let trimmed_uri = uri_str.trim();
        if is_qr_login_uri(trimmed_uri) {
            // Security: NEVER silently auto-redeem an external `lindo://qr-login?...` deep link
            // without explicit user confirmation (prevents login-CSRF / forced account takeover).
            app.focus_main_window();
            match parse_qr_login_uri(trimmed_uri, now_epoch_ms()) {
                Ok(parsed) => {
                    let payload = json!({
                        "uri": trimmed_uri,
                        "username": parsed.username,
                        "expiresAtEpochMs": parsed.expires_at_epoch_ms,
                    });
                    {
                        let mut rt = self.inner.lock().unwrap();
                        rt.pending_qr_deeplink = Some(payload.clone());
                        rt.pending_qr_deeplink_error = None;
                    }
                    let _ = app.emit("lindo://qr-login-deeplink", payload);
                    emit_diag(
                        app,
                        "INFO",
                        "AUTH",
                        "QrLoginDeepLink",
                        "收到外部 QR 登录链接，已交由用户确认",
                        None,
                    );
                    return Ok(false);
                }
                Err(err) => {
                    {
                        let mut rt = self.inner.lock().unwrap();
                        rt.pending_qr_deeplink = None;
                        rt.pending_qr_deeplink_error = Some(err.clone());
                    }
                    let _ = app.emit("lindo://qr-login-deeplink-error", json!({ "error": err }));
                    emit_diag(
                        app,
                        "WARN",
                        "AUTH",
                        "QrLoginDeepLink",
                        "外部 QR 登录链接校验失败",
                        Some(&err),
                    );
                    return Err(err);
                }
            }
        }

        let Some((prefix, query)) = trimmed_uri.split_once('?') else {
            return Ok(false);
        };
        let prefix_lower = prefix.to_ascii_lowercase();
        if !prefix_lower.starts_with("discourse://auth_redirect")
            && !prefix_lower.starts_with("lindo://auth_redirect")
        {
            return Ok(false);
        }

        app.focus_main_window();
        emit_diag(
            app,
            "INFO",
            "AUTH",
            "AuthPending",
            "收到默认浏览器授权回调，正在校验并兑换登录会话",
            None,
        );

        // Peek pending RSA grant without destroying it until payload & nonce pass verification
        let grant = { self.inner.lock().unwrap().pending_rsa.clone() }.or_else(|| {
            load_pending_rsa().map(|d| PendingRsaGrant {
                private_base64: d.private_base64,
                nonce: d.nonce,
                created_at_ms: d.created_at_ms,
            })
        });
        let Some(grant) = grant else {
            emit_diag(
                app,
                "WARN",
                "AUTH",
                "BrowserAuth",
                "未找到待确认的浏览器授权会话（可能已完成或已重置）",
                None,
            );
            return Ok(false);
        };

        let now_ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as u64;
        if now_ms.saturating_sub(grant.created_at_ms) > 900_000 {
            {
                let mut rt = self.inner.lock().unwrap();
                if rt.pending_rsa.as_ref().is_some_and(|pending| pending.nonce != grant.nonce) {
                    return Ok(false);
                }
                rt.pending_rsa = None;
                clear_pending_rsa();
            }
            emit_diag(
                app,
                "WARN",
                "AUTH",
                "BrowserAuth",
                "浏览器授权链接已超过 15 分钟有效期",
                None,
            );
            let _ = app.emit(
                "lindo://auth-notice",
                "授权链接已超过 15 分钟有效期，请重新发起浏览器授权",
            );
            return Ok(false);
        }

        let mut params = HashMap::new();
        for pair in query.split('&') {
            if let Some((k, v)) = pair.split_once('=') {
                params.insert(k.to_string(), Self::url_decode(v));
            }
        }

        let normalize_b64 = |s: &str| -> String {
            s.trim()
                .replace(' ', "+")
                .replace('-', "+")
                .replace('_', "/")
        };

        let Some(payload_cipher) = params.get("payload").filter(|s| !s.trim().is_empty()) else {
            emit_diag(
                app,
                "ERROR",
                "AUTH",
                "BrowserAuth",
                "浏览器授权回调缺少 payload 参数",
                None,
            );
            let _ = app.emit("lindo://auth-notice", "授权回调缺少 payload 参数，请重试");
            return Ok(false);
        };
        let plain_payload = match crate::crypto_rsa::decrypt_rsa_pkcs1v15(
            &grant.private_base64,
            &normalize_b64(payload_cipher),
        ) {
            Ok(plain) => plain,
            Err(dec_err) => {
                emit_diag(
                    app,
                    "WARN",
                    "AUTH",
                    "BrowserAuth",
                    "回调密钥不匹配（可能点击了旧的浏览器授权标签页）",
                    Some(&dec_err),
                );
                let _ = app.emit(
                    "lindo://auth-notice",
                    "收到的是旧授权页回调，请在最新打开的浏览器授权页点击「授权」",
                );
                return Ok(false);
            }
        };
        let Ok(payload_json) = serde_json::from_str::<Value>(&plain_payload) else {
            emit_diag(
                app,
                "ERROR",
                "AUTH",
                "BrowserAuth",
                "浏览器授权回调载荷 JSON 解析失败",
                None,
            );
            let _ = app.emit("lindo://auth-notice", "授权载荷解析失败，请重试");
            return Ok(false);
        };
        let returned_nonce = payload_json
            .get("nonce")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if returned_nonce != grant.nonce {
            emit_diag(
                app,
                "WARN",
                "AUTH",
                "BrowserAuth",
                "浏览器授权回调 nonce 不匹配，请使用最新打开的授权页",
                None,
            );
            let _ = app.emit(
                "lindo://auth-notice",
                "收到的是较早一次授权页的回调，请使用最新打开的授权页",
            );
            return Ok(false);
        }

        let otp = if let Some(enc_otp) = params
            .get("oneTimePassword")
            .or_else(|| params.get("one_time_password"))
            .filter(|s| !s.trim().is_empty())
        {
            crate::crypto_rsa::decrypt_rsa_pkcs1v15(&grant.private_base64, &normalize_b64(enc_otp))
                .ok()
                .map(|s| s.trim().to_string())
        } else {
            payload_json
                .get("one_time_password")
                .and_then(|v| v.as_str())
                .map(|s| s.trim().to_string())
        };

        let Some(otp_token) = otp.filter(|s| !s.is_empty()) else {
            emit_diag(
                app,
                "ERROR",
                "AUTH",
                "BrowserAuth",
                "授权回调未包含有效的一次性登录令牌 (OTP)",
                None,
            );
            let _ = app.emit("lindo://auth-notice", "未获取到一次性登录令牌，请重试");
            return Ok(false);
        };

        // Only the validated grant can consume this slot. A newer browser attempt may already own it.
        {
            let mut rt = self.inner.lock().unwrap();
            if rt.consumed_nonces.contains(&grant.nonce) {
                return Ok(true);
            }
            if rt.pending_rsa.as_ref().is_some_and(|pending| pending.nonce != grant.nonce) {
                return Ok(false);
            }
            rt.consumed_nonces.push(grant.nonce.clone());
            if rt.consumed_nonces.len() > 16 {
                rt.consumed_nonces.remove(0);
            }
            rt.pending_rsa = None;
            clear_pending_rsa();
        }

        self.redeem_otp_session(app, &otp_token, None, "BrowserAuth", true)
            .await
    }

}
