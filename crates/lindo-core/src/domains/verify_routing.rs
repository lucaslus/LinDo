use serde::{Deserialize, Serialize};

/// HTTP statuses Cloudflare uses for interstitial challenge responses.
pub const CLOUDFLARE_CHALLENGE_STATUSES: [i32; 3] = [403, 429, 503];
pub use crate::unified_net_guard::CF_MITIGATED_CHALLENGE_PREFIX;

/// Canonical check for `https://linux.do/challenge` (with optional query/fragment or trailing slash).
/// Explicitly excludes `/challenge-extra` or non-forum hosts.
pub fn is_challenge_route_url(raw_url: &str) -> bool {
    let trimmed = raw_url.trim();
    let Ok(parsed) = url::Url::parse(trimmed) else {
        return false;
    };
    if parsed.scheme() != "https" {
        return false;
    }
    let Some(host) = parsed.host_str() else {
        return false;
    };
    if !crate::is_linux_do_host(host) {
        return false;
    }
    let path = parsed.path().trim_end_matches('/');
    path.eq_ignore_ascii_case("/challenge")
}

pub fn is_forum_root_url(raw_url: &str) -> bool {
    let trimmed = raw_url.trim();
    let Ok(parsed) = url::Url::parse(trimmed) else {
        return false;
    };
    if parsed.scheme() != "https" {
        return false;
    }
    let Some(host) = parsed.host_str() else {
        return false;
    };
    crate::is_linux_do_host(host) && parsed.path().trim_matches('/').is_empty()
}

/// Status-aware Cloudflare challenge detector shared across Desktop, Android, HarmonyOS, and iOS.
///
/// A response tagged with `CF_MITIGATED_CHALLENGE_PREFIX` or carrying `cf-mitigated: challenge`
/// is always treated as a challenge. Otherwise HTML/body text heuristics only apply on HTTP
/// `403`, `429`, or `503`, preventing `200 OK` posts quoting Turnstile snippets (e.g. `/raw/...`)
/// from poisoning a healthy `cf_clearance`.
pub fn is_status_aware_cf_challenge(status: i32, raw_body: &str, cf_mitigated: &str) -> bool {
    if cf_mitigated.to_ascii_lowercase().contains("challenge") {
        return true;
    }
    if raw_body.trim().is_empty() {
        return false;
    }
    if raw_body.starts_with(CF_MITIGATED_CHALLENGE_PREFIX) {
        return true;
    }
    CLOUDFLARE_CHALLENGE_STATUSES.contains(&status)
        && crate::unified_net_guard::looks_like_cloudflare_challenge(raw_body)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum VpnBypassRouteState {
    Bypassed,
    Blocked,
    ProxyMode,
    NoVpn,
}

pub fn resolve_vpn_bypass_route_state(
    vpn_active: bool,
    vpn_lockdown_yielded: bool,
    mode_is_force_direct: bool,
    ech_active: bool,
    ech_supported: bool,
) -> VpnBypassRouteState {
    if vpn_lockdown_yielded
        || (vpn_active && mode_is_force_direct && !ech_active && ech_supported)
    {
        VpnBypassRouteState::Blocked
    } else if vpn_active && mode_is_force_direct && ech_active {
        VpnBypassRouteState::Bypassed
    } else if vpn_active && !mode_is_force_direct {
        VpnBypassRouteState::ProxyMode
    } else {
        VpnBypassRouteState::NoVpn
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RescueReason {
    WidgetBlocked,
    ChallengeLoop,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum RescueBannerDecision {
    /// Suppresses an empty banner when no rescue action or VPN guidance applies.
    SuppressEmptyBanner,
    Emit {
        reason: RescueReason,
        can_force_direct: bool,
        recommended_mode: Option<&'static str>,
        show_native_button: bool,
        vpn_yielded: bool,
    },
}

pub fn decide_rescue_banner(
    reason: RescueReason,
    ech_supported: bool,
    ech_active: bool,
    ech_mode: &str,
    vpn_yielded: bool,
) -> RescueBannerDecision {
    decide_rescue_banner_with_proxy(
        reason,
        ech_supported,
        ech_active,
        ech_mode,
        vpn_yielded,
        !ech_active || vpn_yielded,
    )
}

/// Bidirectional verification rescue arbiter shared across all platforms.
/// - When currently on proxy/system route (`!ech_active && !is_force_direct && !vpn_yielded`): offers
///   one-tap switch to `"ech_force_direct"` (`can_force_direct = true`).
/// - When already on `"ech_force_direct"` or active direct ECH without VPN yield: offers reverse
///   switch to `"smart_auto"` (if proxy/VPN detected) or `"system_default"` (if direct network),
///   eliminating dead-end silent-suppression loops when direct ECH is blocked.
/// - When OS VPN lockdown blocked physical NIC binding (`vpn_yielded`): offers `"smart_auto"` along
///   with proxy global-mode guidance.
pub fn decide_rescue_banner_with_proxy(
    reason: RescueReason,
    ech_supported: bool,
    ech_active: bool,
    ech_mode: &str,
    vpn_yielded: bool,
    proxy_or_vpn_active: bool,
) -> RescueBannerDecision {
    decide_rescue_banner_with_tried_modes(
        reason,
        ech_supported,
        ech_active,
        ech_mode,
        vpn_yielded,
        proxy_or_vpn_active,
        &[],
    )
}

/// Anti-ping-pong bidirectional verification rescue arbiter.
/// Behaves identically to [`decide_rescue_banner_with_proxy`], except it refuses to recommend
/// switching back to a routing mode that was ALREADY tried inside the same verification window
/// (preventing infinite `ech_force_direct <-> smart_auto` ping-pong when `/challenge` itself loops).
pub fn decide_rescue_banner_with_tried_modes(
    reason: RescueReason,
    ech_supported: bool,
    ech_active: bool,
    ech_mode: &str,
    vpn_yielded: bool,
    proxy_or_vpn_active: bool,
    tried_modes: &[String],
) -> RescueBannerDecision {
    let is_force_direct = ech_mode.eq_ignore_ascii_case("ech_force_direct")
        || ech_mode.eq_ignore_ascii_case("FORCE_DIRECT");
    let can_force_direct =
        ech_supported && !ech_active && !vpn_yielded && !is_force_direct;
    let mode_already_tried = |candidate: &str| {
        tried_modes
            .iter()
            .any(|m| normalize_routing_mode_key(m) == candidate)
    };
    let primary_candidate = if !ech_supported {
        None
    } else if can_force_direct {
        Some("ech_force_direct")
    } else if vpn_yielded || proxy_or_vpn_active {
        Some("smart_auto")
    } else if is_force_direct || ech_active {
        Some("system_default")
    } else {
        None
    };
    let current_norm = normalize_routing_mode_key(ech_mode);
    let recommended_mode = primary_candidate.and_then(|cand| {
        if cand != current_norm && !mode_already_tried(cand) {
            return Some(cand);
        }
        // If the primary recommendation matches the active mode or was already tried in this
        // verification window, only fall back to an untried distinct mode (e.g. `system_default`),
        // never ping-pong or recommend a no-op switch to the current mode.
        if cand != "system_default"
            && current_norm != "system_default"
            && !mode_already_tried("system_default")
        {
            Some("system_default")
        } else {
            None
        }
    });
    if recommended_mode.is_none() && !tried_modes.is_empty() && !vpn_yielded {
        return RescueBannerDecision::SuppressEmptyBanner;
    }
    RescueBannerDecision::Emit {
        reason,
        can_force_direct: can_force_direct && recommended_mode == Some("ech_force_direct"),
        recommended_mode,
        show_native_button: recommended_mode.is_some(),
        vpn_yielded,
    }
}

/// LD-186: Canonical single-track arbiter for in-place quick network mode switching on
/// foreground offline / connection failure / short-burst 429 states across Desktop, Android,
/// HarmonyOS, and iOS.
///
/// Key invariants:
/// - Background polls NEVER surface an in-place switcher (`suppress_reason = "background"`).
/// - Long/daily community quota limits (`http_status == 429 && retry_after_secs > 120`) NEVER
///   suggest changing network mode (`suppress_reason = "daily_quota_limit"`).
/// - Auth / permission / 404 errors NEVER suggest changing network mode.
/// - All user-facing copy avoids raw technical jargon (`429`, `Cookie`, `Token`, `ECH`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InPlaceNetworkSwitchDecision {
    pub show: bool,
    pub reason: String,
    pub current_mode: String,
    pub recommended_mode: String,
    pub title: String,
    pub subtitle: String,
    pub primary_action_label: String,
    pub available_modes: Vec<String>,
    pub suppress_reason: String,
}

fn normalize_routing_mode_key(raw: &str) -> &'static str {
    if raw.eq_ignore_ascii_case("smart_auto") {
        "smart_auto"
    } else if raw.eq_ignore_ascii_case("system_default") {
        "system_default"
    } else {
        "ech_force_direct"
    }
}

fn mode_switch_action_label(mode: &str) -> &'static str {
    match mode {
        "smart_auto" => "切至代理优先并重试",
        "system_default" => "切至跟随系统并重试",
        _ => "切至内置直连并重试",
    }
}

fn looks_like_daily_quota_text(lower: &str, raw: &str) -> bool {
    raw.contains("今日")
        || raw.contains("每日")
        || raw.contains("次数已达上限")
        || raw.contains("小时后再")
        || raw.contains("小时后重试")
        || lower.contains("daily limit")
        || lower.contains("too many requests today")
}

fn looks_like_auth_or_missing_text(lower: &str, raw: &str) -> bool {
    raw.contains("请先登录")
        || raw.contains("需要登录")
        || raw.contains("登录后")
        || raw.contains("权限不足")
        || raw.contains("无权")
        || raw.contains("信任等级")
        || raw.contains("不存在")
        || raw.contains("已删除")
        || lower.contains("unauthorized")
        || lower.contains("not found")
}

fn looks_like_burst_rate_limit_text(lower: &str, raw: &str) -> bool {
    raw.contains("频繁")
        || raw.contains("稍后再试")
        || raw.contains("请求较忙")
        || raw.contains("请求受限")
        || raw.contains("限流")
        || lower.contains("rate limit")
        || lower.contains("too many requests")
        || lower.contains("429")
}

fn looks_like_transport_failure_text(lower: &str, raw: &str) -> bool {
    raw.contains("连接")
        || raw.contains("网络")
        || raw.contains("超时")
        || raw.contains("无法访问")
        || raw.contains("中断")
        || raw.contains("失败")
        || raw.contains("重试")
        || raw.contains("离线")
        || raw.contains("断开")
        || raw.contains("代理")
        || lower.contains("timeout")
        || lower.contains("timed out")
        || lower.contains("connect")
        || lower.contains("reset")
        || lower.contains("tls")
        || lower.contains("ssl")
        || lower.contains("dns")
        || lower.contains("offline")
        || lower.contains("unreachable")
        || lower.contains("err_")
        || lower.contains("502")
        || lower.contains("503")
        || lower.contains("504")
}

#[allow(clippy::too_many_arguments)]
pub fn decide_in_place_network_switch(
    is_background: bool,
    is_offline: bool,
    http_status: i32,
    retry_after_secs: i64,
    is_cf_challenge: bool,
    error_text: &str,
    ech_supported: bool,
    ech_mode: &str,
    proxy_or_vpn_active: bool,
    vpn_yielded: bool,
) -> InPlaceNetworkSwitchDecision {
    let current_mode = normalize_routing_mode_key(ech_mode).to_string();
    let available_modes: Vec<String> = if ech_supported {
        vec![
            "ech_force_direct".to_string(),
            "smart_auto".to_string(),
            "system_default".to_string(),
        ]
    } else {
        vec!["smart_auto".to_string(), "system_default".to_string()]
    };

    let suppress = |suppress_reason: &str| InPlaceNetworkSwitchDecision {
        show: false,
        reason: "none".to_string(),
        current_mode: current_mode.clone(),
        recommended_mode: String::new(),
        title: String::new(),
        subtitle: String::new(),
        primary_action_label: String::new(),
        available_modes: available_modes.clone(),
        suppress_reason: suppress_reason.to_string(),
    };

    if is_background {
        return suppress("background");
    }

    let raw = error_text.trim();
    let lower = raw.to_ascii_lowercase();

    if retry_after_secs > 120 || looks_like_daily_quota_text(&lower, raw) {
        return suppress("daily_quota_limit");
    }

    if !is_offline
        && (matches!(http_status, 401 | 404 | 422)
            || (http_status == 403 && !is_cf_challenge)
            || (http_status == 0 && looks_like_auth_or_missing_text(&lower, raw)))
    {
        return suppress("auth_or_business_error");
    }

    let is_burst_429 = (http_status == 429 && retry_after_secs <= 120)
        || (http_status == 0 && looks_like_burst_rate_limit_text(&lower, raw));
    let is_gateway_or_transport = matches!(http_status, 502 | 503 | 504)
        || (http_status == 0 && !raw.is_empty() && looks_like_transport_failure_text(&lower, raw));

    if is_cf_challenge && !is_offline && !is_burst_429 && !is_gateway_or_transport {
        return suppress("cf_verify_primary");
    }

    if !is_offline && !is_burst_429 && !is_gateway_or_transport {
        return suppress("not_network_error");
    }

    let recommended_mode = match current_mode.as_str() {
        "ech_force_direct" => {
            if proxy_or_vpn_active || vpn_yielded {
                "smart_auto"
            } else {
                "system_default"
            }
        }
        "smart_auto" => {
            if ech_supported && !vpn_yielded {
                "ech_force_direct"
            } else {
                "system_default"
            }
        }
        _ => {
            if ech_supported && !vpn_yielded && !proxy_or_vpn_active {
                "ech_force_direct"
            } else if proxy_or_vpn_active || vpn_yielded {
                "smart_auto"
            } else if ech_supported {
                "ech_force_direct"
            } else {
                "smart_auto"
            }
        }
    };

    let (reason, title, subtitle) = if is_offline {
        (
            "offline",
            "当前网络已断开",
            "检查网络连接后重试，或切换接入方式重新连接",
        )
    } else if current_mode == "ech_force_direct" && (proxy_or_vpn_active || vpn_yielded) {
        (
            "vpn_conflict",
            "当前代理或 VPN 可能影响了内置直连",
            "切换到代理优先后通常可以立即恢复连接",
        )
    } else if is_burst_429 {
        (
            "burst_rate_limit",
            "当前线路访问较拥挤",
            "切换接入方式后重新连接，或稍后再试",
        )
    } else {
        (
            "transport_failure",
            "站点连接暂不可用",
            "可就地切换接入方式并立即重试",
        )
    };

    InPlaceNetworkSwitchDecision {
        show: true,
        reason: reason.to_string(),
        current_mode,
        recommended_mode: recommended_mode.to_string(),
        title: title.to_string(),
        subtitle: subtitle.to_string(),
        primary_action_label: mode_switch_action_label(recommended_mode).to_string(),
        available_modes,
        suppress_reason: String::new(),
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum VerifyMainFrameAction {
    /// `saw_challenge == true` and `/challenge` reached Discourse origin non-challenge 404:
    /// weld the mask shut (`challengeOriginReached = YES`), NEVER navigate to `https://linux.do/`,
    /// poll native CookieStore in-place for fresh `cf_clearance`, immediately hide the modal,
    /// and silently restore `/about` in the hidden background WebView.
    HoldMaskAndSettleClearanceInPlace,
    /// `!saw_challenge` and `/challenge` returned non-challenge 404 after escalating from a
    /// path-scoped blocked URL reprobe: arm path-scoped cooldown instead of looping.
    ArmBlockedPathCooldownAndRateLimit,
    /// `!saw_challenge` and `/challenge` returned non-challenge 404 without Turnstile.
    OriginReachedWithoutChallenge,
    /// A non-`/challenge` restricted or deleted sub-path (e.g. `/t/3304843`) returned a
    /// non-challenge 403/404/410: redirect once to `https://linux.do/`.
    RedirectDeletedSubpathToRoot,
    ContinuePolling,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum InPlaceClearanceDecision {
    /// Fresh, unchallenged `cf_clearance` confirmed in native CookieStore -> hide window immediately.
    VerifiedFreshClearance(String),
    /// Origin API `/session/csrf.json` confirmed healthy 2xx without challenge (cookie-less / IP pass).
    VerifiedHealthyOriginWithoutRotation,
    /// CookieStore polling window elapsed without a rotated token -> run one same-origin `/session/csrf.json` check.
    NeedOriginCsrfFallbackProbe,
    KeepPollingCookieStore,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum LiveChallengeClearanceDecision {
    /// Cloudflare already minted a brand-new, unchallenged `cf_clearance` in the native CookieStore
    /// while `/challenge` is still looping/re-challenging: immediately probe `/session/csrf.json`
    /// and complete verification if the real Discourse API accepts it.
    ProbeFreshClearance(String),
    ContinueWaiting,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum BlockedPathReprobeDecision {
    Complete,
    EscalateToChallengeRoute,
    PathScopedRateLimit,
}

/// Pure Light-DDD state machine governing cross-platform verification modal navigation,
/// post-Turnstile `/challenge` 404 in-place settling, rescue banner emission, and close salvage.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VerifySessionStateMachine {
    pub target_url: String,
    pub needs_user: bool,
    pub saw_challenge: bool,
    pub challenge_active: bool,
    pub challenge_route_attempted: bool,
    pub escalated_from_challenged_reprobe: bool,
    pub fallback_to_root_attempted: bool,
    pub settled_subpath_non_forum_ticks: u8,
    pub pre_verify_cf: Option<String>,
}

impl VerifySessionStateMachine {
    pub fn new(
        target_url: impl Into<String>,
        needs_user: bool,
        challenge_route_attempted: bool,
        pre_verify_cf: Option<String>,
    ) -> Self {
        Self {
            target_url: target_url.into(),
            needs_user,
            saw_challenge: false,
            challenge_active: false,
            challenge_route_attempted,
            escalated_from_challenged_reprobe: false,
            fallback_to_root_attempted: false,
            settled_subpath_non_forum_ticks: 0,
            pre_verify_cf: pre_verify_cf
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
        }
    }

    pub fn on_force_direct_reload(&mut self) {
        self.saw_challenge = false;
        self.challenge_active = false;
        self.settled_subpath_non_forum_ticks = 0;
        self.escalated_from_challenged_reprobe = false;
    }

    pub fn on_escalate_to_challenge_route(&mut self, from_challenged_reprobe: bool) {
        self.challenge_route_attempted = true;
        if from_challenged_reprobe {
            self.escalated_from_challenged_reprobe = true;
        }
        self.settled_subpath_non_forum_ticks = 0;
        self.target_url = "https://linux.do/challenge".to_string();
    }

    pub fn step_main_frame_status(
        &mut self,
        main_frame_status: Option<u64>,
        main_frame_challenge: bool,
        observed_main_frame_challenge: bool,
        origin404: bool,
        loading: bool,
    ) -> VerifyMainFrameAction {
        self.saw_challenge |= main_frame_challenge || observed_main_frame_challenge;
        if loading {
            self.challenge_active = false;
            self.settled_subpath_non_forum_ticks = 0;
        }
        if self.needs_user || main_frame_challenge {
            return VerifyMainFrameAction::ContinuePolling;
        }

        let on_challenge_route = is_challenge_route_url(&self.target_url);
        let status_consistent_with_404 = matches!(main_frame_status, None | Some(0) | Some(404));
        let reached_challenge_404 = on_challenge_route
            && status_consistent_with_404
            && (origin404 || main_frame_status == Some(404));

        if reached_challenge_404 {
            if self.saw_challenge {
                return VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace;
            }
            if origin404 && main_frame_status == Some(404) {
                if self.escalated_from_challenged_reprobe {
                    return VerifyMainFrameAction::ArmBlockedPathCooldownAndRateLimit;
                }
                return VerifyMainFrameAction::OriginReachedWithoutChallenge;
            }
        }

        // Sub-paths (deleted/restricted `/t/...`, or `/challenge` when `!saw_challenge` and
        // `origin404` was not header-confirmed / status is 403/410) fall back once to
        // `https://linux.do/` so verification never spins for 300s when status >= 400 skips DOM eval.
        if !self.fallback_to_root_attempted
            && (!on_challenge_route || !self.saw_challenge)
            && !is_forum_root_url(&self.target_url)
        {
            let should_redirect = match main_frame_status {
                Some(404 | 410) => true,
                Some(403) => !loading,
                _ => false,
            };
            if should_redirect {
                self.fallback_to_root_attempted = true;
                self.settled_subpath_non_forum_ticks = 0;
                self.target_url = "https://linux.do/".to_string();
                return VerifyMainFrameAction::RedirectDeletedSubpathToRoot;
            }
        }

        VerifyMainFrameAction::ContinuePolling
    }

    /// Handles settled non-forum documents on platforms (e.g. older WebView2) that do not expose
    /// `mainFrameStatus` for non-`/challenge` sub-paths; never redirects `/challenge` to root,
    /// and never enters in-place settle when `main_frame_status` is a challenge/rate-limit error.
    pub fn step_settled_non_forum_dom(
        &mut self,
        main_frame_status: Option<u16>,
        loading: bool,
        closed: bool,
        is_object: bool,
        is_forum: bool,
        is_challenge: bool,
        dom_origin404: bool,
    ) -> VerifyMainFrameAction {
        if self.needs_user || closed {
            return VerifyMainFrameAction::ContinuePolling;
        }
        if is_challenge {
            self.saw_challenge = true;
            self.challenge_active = true;
            self.settled_subpath_non_forum_ticks = 0;
            return VerifyMainFrameAction::ContinuePolling;
        }
        self.challenge_active = false;
        let status_consistent_with_404 = matches!(main_frame_status, None | Some(0) | Some(404));
        if is_challenge_route_url(&self.target_url) {
            if self.saw_challenge && dom_origin404 && status_consistent_with_404 {
                return VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace;
            }
            if !loading && is_object && !is_forum {
                self.settled_subpath_non_forum_ticks =
                    self.settled_subpath_non_forum_ticks.saturating_add(1);
                if self.settled_subpath_non_forum_ticks >= 3 {
                    self.settled_subpath_non_forum_ticks = 0;
                    if self.saw_challenge && status_consistent_with_404 {
                        return VerifyMainFrameAction::HoldMaskAndSettleClearanceInPlace;
                    }
                    if !self.saw_challenge && !self.fallback_to_root_attempted {
                        self.fallback_to_root_attempted = true;
                        self.target_url = "https://linux.do/".to_string();
                        return VerifyMainFrameAction::RedirectDeletedSubpathToRoot;
                    }
                }
            } else {
                self.settled_subpath_non_forum_ticks = 0;
            }
            return VerifyMainFrameAction::ContinuePolling;
        }
        if !loading
            && !self.fallback_to_root_attempted
            && !is_forum_root_url(&self.target_url)
            && is_object
            && !is_forum
        {
            self.settled_subpath_non_forum_ticks =
                self.settled_subpath_non_forum_ticks.saturating_add(1);
            if self.settled_subpath_non_forum_ticks >= 3 {
                self.fallback_to_root_attempted = true;
                self.settled_subpath_non_forum_ticks = 0;
                self.target_url = "https://linux.do/".to_string();
                return VerifyMainFrameAction::RedirectDeletedSubpathToRoot;
            }
        } else {
            self.settled_subpath_non_forum_ticks = 0;
        }
        VerifyMainFrameAction::ContinuePolling
    }

    pub fn evaluate_in_place_clearance_poll<F>(
        &self,
        cookie_store_clearances: &[String],
        is_challenged: F,
        csrf_probe_healthy: Option<bool>,
        elapsed_ms: u64,
        poll_budget_ms: u64,
    ) -> InPlaceClearanceDecision
    where
        F: Fn(&str) -> bool,
    {
        let pre = self.pre_verify_cf.as_deref();
        for raw in cookie_store_clearances {
            let cf = raw.trim();
            if cf.is_empty() || is_challenged(cf) {
                continue;
            }
            if pre != Some(cf) {
                return InPlaceClearanceDecision::VerifiedFreshClearance(cf.to_string());
            }
        }
        if csrf_probe_healthy == Some(true) {
            return InPlaceClearanceDecision::VerifiedHealthyOriginWithoutRotation;
        }
        if elapsed_ms >= poll_budget_ms {
            return InPlaceClearanceDecision::NeedOriginCsrfFallbackProbe;
        }
        InPlaceClearanceDecision::KeepPollingCookieStore
    }

    pub fn decide_challenged_path_reprobe(
        probe_status: u16,
        probe_challenged: bool,
        challenge_route_attempted: bool,
    ) -> BlockedPathReprobeDecision {
        if probe_status == 429 {
            BlockedPathReprobeDecision::PathScopedRateLimit
        } else if probe_challenged {
            if !challenge_route_attempted {
                BlockedPathReprobeDecision::EscalateToChallengeRoute
            } else {
                BlockedPathReprobeDecision::PathScopedRateLimit
            }
        } else {
            BlockedPathReprobeDecision::Complete
        }
    }

    pub fn evaluate_live_challenge_clearance<F>(
        &self,
        cookie_store_clearances: &[String],
        initial_jar_clearances: &std::collections::HashSet<String>,
        failed_probe_clearances: &std::collections::HashSet<String>,
        is_challenged: F,
    ) -> LiveChallengeClearanceDecision
    where
        F: Fn(&str) -> bool,
    {
        if self.needs_user || !self.saw_challenge {
            return LiveChallengeClearanceDecision::ContinueWaiting;
        }
        let target_is_forum = url::Url::parse(self.target_url.trim())
            .ok()
            .is_some_and(|u| {
                u.scheme() == "https"
                    && u.host_str().is_some_and(crate::is_linux_do_host)
            });
        if !target_is_forum {
            return LiveChallengeClearanceDecision::ContinueWaiting;
        }
        let pre = self.pre_verify_cf.as_deref();
        for raw in cookie_store_clearances.iter().rev() {
            let cf = raw.trim();
            if cf.is_empty()
                || pre == Some(cf)
                || initial_jar_clearances.contains(cf)
                || failed_probe_clearances.contains(cf)
                || is_challenged(cf)
            {
                continue;
            }
            return LiveChallengeClearanceDecision::ProbeFreshClearance(cf.to_string());
        }
        LiveChallengeClearanceDecision::ContinueWaiting
    }

    pub fn should_salvage_closed_clearance(
        outcome_was_closed: bool,
        origin_recovered_ready: bool,
        pre_verify_cf: Option<&str>,
        post_verify_cf: Option<&str>,
        post_cf_challenged: bool,
    ) -> bool {
        if !outcome_was_closed || !origin_recovered_ready || post_cf_challenged {
            return false;
        }
        let Some(post) = post_verify_cf.map(str::trim).filter(|s| !s.is_empty()) else {
            return false;
        };
        let pre = pre_verify_cf.map(str::trim).filter(|s| !s.is_empty());
        pre != Some(post)
    }
}
