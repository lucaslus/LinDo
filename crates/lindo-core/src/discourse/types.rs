use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

pub const LINUX_DO_ORIGIN: &str = "https://linux.do";
pub const CONNECT_ORIGIN: &str = "https://connect.linux.do";

/// Unified HTTP request specification emitted by the stateless Sans-IO Discourse step engine.
/// Executed natively by `BridgeEngine::request_for_session` on Desktop/iOS (and mobile once
/// `LindoWebViewHost` is active) or by any host transport during incremental migration.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct HttpRequestSpec {
    pub method: String,
    pub url: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub form: Option<BTreeMap<String, String>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub json_body: Option<String>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub headers: BTreeMap<String, String>,
    #[serde(default)]
    pub is_background: bool,
    #[serde(default)]
    pub is_write: bool,
    #[serde(default)]
    pub allow_unauthenticated: bool,
    #[serde(default)]
    pub preserve_failure: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub referer: Option<String>,
    #[serde(default)]
    pub operation_tag: String,
}

impl HttpRequestSpec {
    pub fn get(url: impl Into<String>, operation_tag: impl Into<String>) -> Self {
        Self {
            method: "GET".to_string(),
            url: url.into(),
            form: None,
            json_body: None,
            headers: BTreeMap::new(),
            is_background: false,
            is_write: false,
            allow_unauthenticated: false,
            preserve_failure: true,
            referer: None,
            operation_tag: operation_tag.into(),
        }
    }

    pub fn post_form(
        url: impl Into<String>,
        form: BTreeMap<String, String>,
        operation_tag: impl Into<String>,
    ) -> Self {
        Self {
            method: "POST".to_string(),
            url: url.into(),
            form: Some(form),
            json_body: None,
            headers: BTreeMap::new(),
            is_background: false,
            is_write: true,
            allow_unauthenticated: false,
            preserve_failure: true,
            referer: None,
            operation_tag: operation_tag.into(),
        }
    }

    pub fn put_form(
        url: impl Into<String>,
        form: BTreeMap<String, String>,
        operation_tag: impl Into<String>,
    ) -> Self {
        Self {
            method: "PUT".to_string(),
            url: url.into(),
            form: Some(form),
            json_body: None,
            headers: BTreeMap::new(),
            is_background: false,
            is_write: true,
            allow_unauthenticated: false,
            preserve_failure: true,
            referer: None,
            operation_tag: operation_tag.into(),
        }
    }

    pub fn delete(url: impl Into<String>, operation_tag: impl Into<String>) -> Self {
        Self {
            method: "DELETE".to_string(),
            url: url.into(),
            form: None,
            json_body: None,
            headers: BTreeMap::new(),
            is_background: false,
            is_write: true,
            allow_unauthenticated: false,
            preserve_failure: true,
            referer: None,
            operation_tag: operation_tag.into(),
        }
    }

    pub fn delete_form(
        url: impl Into<String>,
        form: BTreeMap<String, String>,
        operation_tag: impl Into<String>,
    ) -> Self {
        Self {
            method: "DELETE".to_string(),
            url: url.into(),
            form: Some(form),
            json_body: None,
            headers: BTreeMap::new(),
            is_background: false,
            is_write: true,
            allow_unauthenticated: false,
            preserve_failure: true,
            referer: None,
            operation_tag: operation_tag.into(),
        }
    }

    pub fn with_background(mut self, bg: bool) -> Self {
        self.is_background = bg;
        if bg {
            self.headers
                .insert("Discourse-Background".to_string(), "true".to_string());
        }
        self
    }

    pub fn with_header(mut self, k: impl Into<String>, v: impl Into<String>) -> Self {
        self.headers.insert(k.into(), v.into());
        self
    }

    pub fn with_referer(mut self, referer: impl Into<String>) -> Self {
        let r = referer.into();
        self.headers.insert("X-LinDo-Referer".to_string(), r.clone());
        self.referer = Some(r);
        self
    }
}

/// HTTP response fed back into `ug_discourse_step` after the transport executes an `HttpRequestSpec`.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HttpResponseInput {
    pub status: u16,
    #[serde(default)]
    pub body: String,
    #[serde(default)]
    pub headers: BTreeMap<String, String>,
    #[serde(default)]
    pub is_challenge: bool,
    #[serde(default)]
    pub is_challenge_429: bool,
    #[serde(default)]
    pub is_unauthenticated: bool,
    #[serde(default)]
    pub local_cooldown: bool,
    #[serde(default)]
    pub rate_limited_ms: Option<u64>,
    #[serde(default)]
    pub pre_send_abort: bool,
    #[serde(default)]
    pub target_dispatched: Option<bool>,
}

/// Canonical error emitted by any Discourse business operation across all 4 platforms.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DiscourseError {
    pub code: String,
    pub message_zh: String,
    pub status: u16,
    pub retryable: bool,
    pub is_challenge: bool,
    #[serde(default)]
    pub is_challenge_429: bool,
    pub is_unauthenticated: bool,
    #[serde(default)]
    pub local_cooldown: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rate_limited_ms: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub raw_error: Option<String>,
}

impl DiscourseError {
    pub fn invalid_params(msg: impl Into<String>) -> Self {
        Self {
            code: "invalid_params".to_string(),
            message_zh: msg.into(),
            status: 400,
            retryable: false,
            is_challenge: false,
            is_challenge_429: false,
            is_unauthenticated: false,
            local_cooldown: false,
            rate_limited_ms: None,
            raw_error: None,
        }
    }

    pub fn invalid_payload(msg: impl Into<String>) -> Self {
        Self {
            code: "invalid_payload".to_string(),
            message_zh: msg.into(),
            status: 200,
            retryable: false,
            is_challenge: false,
            is_challenge_429: false,
            is_unauthenticated: false,
            local_cooldown: false,
            rate_limited_ms: None,
            raw_error: None,
        }
    }

    pub fn from_http(
        status: u16,
        body: &str,
        is_challenge: bool,
        is_unauthenticated: bool,
        fallback_zh: &str,
    ) -> Self {
        Self::from_http_inner(status, body, is_challenge, is_unauthenticated, fallback_zh, false)
    }

    /// HTTP error constructor for non-idempotent write mutations (POST/PUT/DELETE).
    /// Only edge-rejected challenges and 429s are safe to mark retryable; 5xx / status 0
    /// may already have committed on the server and must never auto-retry.
    pub fn from_http_write(
        status: u16,
        body: &str,
        is_challenge: bool,
        is_unauthenticated: bool,
        fallback_zh: &str,
    ) -> Self {
        Self::from_http_inner(status, body, is_challenge, is_unauthenticated, fallback_zh, true)
    }

    /// Canonical write-response error validator shared across all Discourse write domains:
    /// uniformly checks challenge / 429-challenge (propagating `is_challenge_429` & header
    /// `rate_limited_ms`), Discourse unauthenticated envelopes, non-2xx HTTP status, and
    /// optional 2xx JSON business-error envelopes (`{"success": false}` / `{"errors": [...]}`).
    pub fn check_write_http_response(
        resp: &HttpResponseInput,
        fallback_zh: &str,
        check_2xx_envelope: bool,
    ) -> Option<Self> {
        let unauth = resp.is_unauthenticated
            || crate::discourse::error_codec::is_discourse_unauthenticated(
                resp.status,
                &resp.body,
                resp.is_challenge,
            );
        if resp.is_challenge || resp.is_challenge_429 {
            let mut err = Self::from_http_write(resp.status, &resp.body, true, false, fallback_zh);
            if resp.is_challenge_429 {
                err.is_challenge_429 = true;
            }
            err.rate_limited_ms = err.rate_limited_ms.or(resp.rate_limited_ms);
            return Some(err);
        }
        if !(200..300).contains(&resp.status) {
            let mut err = Self::from_http_write(resp.status, &resp.body, false, unauth, fallback_zh);
            err.rate_limited_ms = err.rate_limited_ms.or(resp.rate_limited_ms);
            return Some(err);
        }
        if check_2xx_envelope {
            if let Some(err) =
                Self::check_2xx_business_error(resp.status, &resp.body, unauth, fallback_zh)
            {
                return Some(err);
            }
        }
        None
    }

    /// Stricter write-submission validator for content publishing (`create_topic`, `create_reply`,
    /// `update_post`, `delete_post`, etc.): distinguishes pre-send aborts (`pre_send_abort`) and
    /// ambiguous network/5xx timeouts (`unconfirmed`, draft preserved) before delegating to
    /// [`Self::check_write_http_response`].
    pub fn check_write_submission_response(
        resp: &HttpResponseInput,
        default_fail_zh: &str,
    ) -> Option<Self> {
        if resp.pre_send_abort {
            let mut err = Self::from_http_write(
                resp.status,
                &resp.body,
                false,
                false,
                "网络连接或会话尚未就绪，本次内容尚未发出，请直接重试",
            );
            err.code = "pre_send_abort".to_string();
            let trimmed = resp.body.trim();
            if !trimmed.is_empty() && err.raw_error.is_none() {
                err.raw_error = Some(trimmed.to_string());
            }
            return Some(err);
        }
        let unauth = resp.is_unauthenticated
            || crate::discourse::error_codec::is_discourse_unauthenticated(
                resp.status,
                &resp.body,
                resp.is_challenge,
            );
        if resp.is_challenge || resp.is_challenge_429 {
            return Self::check_write_http_response(resp, default_fail_zh, false);
        }
        if unauth {
            return Some(Self::from_http_write(
                resp.status,
                &resp.body,
                false,
                true,
                default_fail_zh,
            ));
        }
        if resp.status == 0 || resp.status == 408 || resp.status >= 500 {
            let mut err = Self::from_http_write(
                resp.status,
                &resp.body,
                false,
                false,
                "未能确认提交结果，草稿已保留。请先核对站内记录，避免重复发送",
            );
            err.code = "unconfirmed".to_string();
            return Some(err);
        }
        Self::check_write_http_response(resp, default_fail_zh, true)
    }

    pub fn transport_error(msg: impl Into<String>, is_write: bool) -> Self {
        let raw = msg.into();
        let is_stale_session = raw.contains("账号已切换") || raw.contains("会话已切换");
        let is_challenge = !is_stale_session && (raw.contains("站点验证") || raw.contains("安全验证"));
        let is_unauthenticated = !is_stale_session
            && raw.contains("登录")
            && (raw.contains("失效") || raw.contains("已丢失") || raw.contains("重新登录"));
        Self {
            code: if is_stale_session {
                "stale_session"
            } else if is_challenge {
                "challenge"
            } else if is_unauthenticated {
                "unauthenticated"
            } else {
                "transport_error"
            }
            .to_string(),
            message_zh: if is_stale_session && is_write && !raw.contains("未发送") {
                "账号已切换，提交结果暂未确认，请先刷新核对后再操作".to_string()
            } else if is_write
                && !is_stale_session
                && !is_challenge
                && !is_unauthenticated
                && !raw.contains("未发送")
                && !raw.contains("发送已取消")
                && !raw.contains("登录账号")
                && !raw.contains("请先完成")
            {
                "请求超时或中断，提交结果暂未确认，请先刷新核对后再操作".to_string()
            } else if raw.trim().is_empty() {
                "网络请求失败，请稍后重试".to_string()
            } else {
                raw.clone()
            },
            status: 0,
            retryable: if is_stale_session {
                false
            } else if is_write {
                is_challenge
            } else {
                true
            },
            is_challenge,
            is_challenge_429: false,
            is_unauthenticated,
            local_cooldown: false,
            rate_limited_ms: None,
            raw_error: Some(raw),
        }
    }

    /// Inspects an HTTP 2xx JSON body for Discourse business-level failure envelopes
    /// (`{"success": false, ...}`, `{"failed": "FAILED", ...}`, or non-empty `{"errors": [...]}`).
    /// Returns `Some(DiscourseError)` when the server rejected the write despite HTTP 200.
    pub fn check_2xx_business_error(
        status: u16,
        body: &str,
        is_unauthenticated: bool,
        fallback_zh: &str,
    ) -> Option<Self> {
        let trimmed = body.trim();
        if !trimmed.starts_with('{') {
            return None;
        }
        let val: Value = serde_json::from_str(trimmed).ok()?;
        let explicit_false = val.get("success").and_then(Value::as_bool) == Some(false)
            || val.get("ok").and_then(Value::as_bool) == Some(false);
        let explicit_failed = val
            .get("failed")
            .and_then(Value::as_str)
            .is_some_and(|s| s.eq_ignore_ascii_case("failed"));
        let has_errors = val
            .get("errors")
            .and_then(Value::as_array)
            .is_some_and(|arr| {
                arr.iter()
                    .any(|v| v.as_str().map(str::trim).is_some_and(|s| !s.is_empty()))
            });
        let has_error_str = val
            .get("error")
            .and_then(Value::as_str)
            .map(str::trim)
            .is_some_and(|s| !s.is_empty());
        if !(explicit_false || explicit_failed || has_errors || has_error_str) {
            return None;
        }
        let mut err = Self::from_http_inner(status, body, false, is_unauthenticated, fallback_zh, true);
        if !err.is_unauthenticated {
            err.code = "business_error".to_string();
        }
        err.retryable = false;
        Some(err)
    }

    fn from_http_inner(
        status: u16,
        body: &str,
        is_challenge: bool,
        is_unauthenticated: bool,
        fallback_zh: &str,
        is_write: bool,
    ) -> Self {
        let raw = crate::discourse::error_codec::extract_discourse_error(body);
        let is_challenge_429 = status == 429 && is_challenge;
        // Check HTTP 429 BEFORE `is_challenge` so 429 Challenge responses surface `rate_limited`
        // (with `is_challenge_429 = true` + `rate_limited_ms`) instead of mislabeling server
        // `Retry-After` cooldowns as "需要完成站点验证".
        let code = if status == 429 {
            "rate_limited"
        } else if is_challenge {
            "challenge"
        } else if is_unauthenticated || status == 401 {
            "unauthenticated"
        } else if status == 403 {
            "forbidden"
        } else if status == 404 {
            "not_found"
        } else if status == 422 {
            "unprocessable"
        } else if status >= 500 || status == 0 {
            "transient"
        } else {
            "http_error"
        };
        let rate_limited_ms = if status == 429 {
            crate::unified_net_guard::server_retry_after_ms(None, None, Some(body), crate::bridge::now_epoch_ms() as i64)
                .and_then(|ms| u64::try_from(ms).ok())
                .filter(|&ms| ms > 0)
        } else {
            None
        };
        let message_zh = if is_challenge && status != 429 {
            "需要完成站点验证".to_string()
        } else if is_challenge_429 {
            "站点安全检查返回 HTTP 429，请稍后再试".to_string()
        } else if status == 429 && rate_limited_ms.is_some_and(|ms| ms >= 60_000) {
            format_rate_limit_wait_zh(rate_limited_ms.unwrap_or(0), false)
        } else {
            raw.as_deref()
                .map(crate::discourse::error_codec::translate_error_zh)
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| {
                    if status == 429 {
                        if let Some(ms) = rate_limited_ms {
                            format_rate_limit_wait_zh(ms, false)
                        } else {
                            "请求过于频繁，请稍后重试".to_string()
                        }
                    } else if is_unauthenticated || status == 401 {
                        "登录态已失效，请重新登录".to_string()
                    } else {
                        fallback_zh.to_string()
                    }
                })
        };
        let retryable = if is_write {
            is_challenge || status == 429
        } else {
            status == 0 || status == 429 || status >= 500 || is_challenge
        };
        Self {
            code: code.to_string(),
            message_zh,
            status,
            retryable,
            is_challenge,
            is_challenge_429,
            is_unauthenticated: is_unauthenticated || status == 401,
            local_cooldown: false,
            rate_limited_ms,
            raw_error: raw,
        }
    }
}

/// Formats Discourse HTTP 429 wait durations cleanly in Chinese so multi-hour daily action quotas
/// (e.g. `Retry-After: 60998` for bookmark/like daily limits) show hours/minutes instead of raw
/// `60998 秒` or confusing Cloudflare challenge prompts.
pub fn format_rate_limit_wait_zh(wait_ms: u64, is_challenge_429: bool) -> String {
    let total_secs = wait_ms.div_ceil(1000).max(1);
    if is_challenge_429 {
        return if total_secs >= 60 {
            let mins = total_secs.div_ceil(60);
            format!("站点安全检查返回 HTTP 429，请约 {mins} 分钟后再试")
        } else {
            format!("站点安全检查返回 HTTP 429，请在 {total_secs} 秒后再试")
        };
    }
    if total_secs >= 3600 {
        let hours = total_secs / 3600;
        let mins = (total_secs % 3600) / 60;
        if mins > 0 {
            format!("操作已达到社区每日限额，请约 {hours} 小时 {mins} 分钟后再试")
        } else {
            format!("操作已达到社区每日限额，请约 {hours} 小时后再试")
        }
    } else if total_secs >= 60 {
        let mins = total_secs / 60;
        let secs = total_secs % 60;
        if secs > 0 && mins < 10 {
            format!("请求过于频繁，请约 {mins} 分 {secs} 秒后再试")
        } else {
            format!("请求过于频繁，请约 {mins} 分钟后再试")
        }
    } else {
        format!("请求过于频繁，请在 {total_secs} 秒后再试")
    }
}

/// Stateless Sans-IO step result — zero FFI handles allocated per request.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "camelCase")]
pub enum DiscourseStepOutput {
    Http {
        request: HttpRequestSpec,
        #[serde(rename = "nextState")]
        next_state: Value,
    },
    HttpBatch {
        requests: Vec<HttpRequestSpec>,
        #[serde(rename = "nextState")]
        next_state: Value,
    },
    Done {
        data: Value,
    },
    Error {
        error: DiscourseError,
    },
}

// ============================================================================
// Connect & Topic Timings Canonical DTOs
// ============================================================================

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ConnectMetricKind {
    Ring,
    Bar,
    Quota,
    Status,
    Stat,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ConnectMetricItem {
    pub label: String,
    pub current_value: i64,
    pub target_value: i64,
    pub display_current: String,
    pub display_target: String,
    pub is_met: bool,
    #[serde(default)]
    pub progress: f64,
    pub kind: ConnectMetricKind,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sublabel: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ConnectProfileBaselineSummary {
    #[serde(default)]
    pub days_visited: i64,
    #[serde(default)]
    pub topics_entered: i64,
    #[serde(default)]
    pub posts_read_count: i64,
    #[serde(default)]
    pub topic_count: i64,
    #[serde(default)]
    pub post_count: i64,
    #[serde(default)]
    pub likes_given: i64,
    #[serde(default)]
    pub likes_received: i64,
    #[serde(default)]
    pub time_read_seconds: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ConnectTrustLevelReport {
    pub title: String,
    pub subtitle: String,
    pub status_badge_text: String,
    pub is_qualified: bool,
    pub time_period_days: i32,
    pub days_visited: i64,
    pub topics_entered: i64,
    pub posts_read: i64,
    pub topics_replied_to: i64,
    pub likes_given: i64,
    pub likes_received: i64,
    pub likes_received_days: i64,
    pub likes_received_users: i64,
    pub metrics: Vec<ConnectMetricItem>,
    pub is_live_connect_data: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub footer_summary: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct TopicTimingsOutcome {
    pub ok: bool,
    pub status: u16,
    pub is_challenge: bool,
    pub is_rate_limited: bool,
    pub is_unauthenticated: bool,
    #[serde(default)]
    pub local_cooldown: bool,
    #[serde(default)]
    pub locally_deferred: bool,
    #[serde(default)]
    pub transient_error: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub retry_after_ms: Option<u64>,
}
