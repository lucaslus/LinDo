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
    let mode_already_tried = |candidate: &str| {
        tried_modes
            .iter()
            .any(|m| normalize_routing_mode_key(m) == candidate)
    };
    let current_norm = normalize_routing_mode_key(ech_mode);
    let came_from_force_direct = mode_already_tried("ech_force_direct");

    // v1.2.6 Proxy-First policy: NEVER auto-recommend `ech_force_direct` ("内置直连").
    // - When currently in `ech_force_direct` (or `ech_active` / `vpn_yielded`), recommend
    //   reverting to `"smart_auto"` (if proxy/VPN active) or `"system_default"`.
    // - When the user already switched out of `ech_force_direct` into `smart_auto` inside this
    //   window and still hits an issue, degrade once to `"system_default"`.
    // - When the user started in `"smart_auto"` or `"system_default"` directly, emit text-only
    //   proxy node / rate-limit guidance (`recommended_mode: None, can_force_direct: false`).
    let primary_candidate = if !ech_supported {
        None
    } else if is_force_direct || ech_active || vpn_yielded {
        if vpn_yielded || proxy_or_vpn_active {
            Some("smart_auto")
        } else {
            Some("system_default")
        }
    } else if came_from_force_direct {
        Some("system_default")
    } else {
        None
    };

    let recommended_mode = primary_candidate.and_then(|cand| {
        if cand != current_norm && !mode_already_tried(cand) {
            return Some(cand);
        }
        if cand != "system_default"
            && current_norm != "system_default"
            && !mode_already_tried("system_default")
        {
            Some("system_default")
        } else {
            None
        }
    });
    // Suppress only after an actual multi-mode switch cycle (`tried_modes.len() >= 2` or
    // `came_from_force_direct`) exhausted all alternatives without `vpn_yielded`.
    if recommended_mode.is_none()
        && !vpn_yielded
        && (came_from_force_direct || tried_modes.len() >= 2)
    {
        return RescueBannerDecision::SuppressEmptyBanner;
    }
    RescueBannerDecision::Emit {
        reason,
        can_force_direct: false,
        recommended_mode,
        show_native_button: recommended_mode.is_some(),
        vpn_yielded,
    }
}

/// Canonical single-track guidance when an active verification window hits a repeated challenge
/// loop (`ChallengeLoop`) on a proxied/VPN route whose egress IP family or exit node is split.
///
/// Distinguishes:
/// - `dual_stack_split`: same proxy node exits `linux.do` over IPv4 (`A`-only) and
///   `challenges.cloudflare.com` over IPv6 (`AAAA`), where switching to Global mode does not help
///   and disabling IPv6 (`ipv6: false` / `ipv4_only`) or picking an IPv4-consistent node fixes it.
/// - `cross_route_split`: `linux.do` and `challenges.cloudflare.com` exit through two different
///   same-family IPs (e.g. rule split or load-balance/auto-test hopping).
pub fn describe_verify_loop_egress_issue(
    dual_stack_split: bool,
    cross_route_split: bool,
) -> Option<&'static str> {
    if dual_stack_split {
        Some("同一节点下论坛走 IPv4、验证码走 IPv6 导致验证循环（切全局模式无效），请在代理中关闭 IPv6 后重试")
    } else if cross_route_split {
        Some("检测到论坛与验证码走不同代理出口，请将二者放入同一固定节点策略组（勿开启自动测速/负载均衡）后重试")
    } else {
        None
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
    if raw.eq_ignore_ascii_case("ech_force_direct") || raw.eq_ignore_ascii_case("force_direct") {
        "ech_force_direct"
    } else if raw.eq_ignore_ascii_case("system_default") {
        "system_default"
    } else {
        "smart_auto"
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

fn looks_like_proxy_multi_exit_challenge_text(lower: &str, raw: &str) -> bool {
    raw.contains("多出口")
        || raw.contains("出口跳变")
        || raw.contains("出口频繁变化")
        || raw.contains("反复触发验证")
        || raw.contains("验证刚通过")
        || lower.contains("ineffective_clearance")
        || lower.contains("multi_exit")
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
    decide_in_place_network_switch_with_loop_state(
        is_background,
        is_offline,
        http_status,
        retry_after_secs,
        is_cf_challenge,
        error_text,
        ech_supported,
        ech_mode,
        proxy_or_vpn_active,
        vpn_yielded,
        false,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn decide_in_place_network_switch_with_loop_state(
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
    has_ineffective_clearance_or_loop: bool,
) -> InPlaceNetworkSwitchDecision {
    let current_mode = normalize_routing_mode_key(ech_mode).to_string();
    let available_modes: Vec<String> = if ech_supported {
        vec![
            "smart_auto".to_string(),
            "ech_force_direct".to_string(),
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
    let is_proxy_multi_exit_challenge = is_cf_challenge
        && current_mode != "ech_force_direct"
        && ech_supported
        && !vpn_yielded
        && (has_ineffective_clearance_or_loop
            || looks_like_proxy_multi_exit_challenge_text(&lower, raw));

    if is_cf_challenge
        && !is_offline
        && !is_burst_429
        && !is_gateway_or_transport
        && !is_proxy_multi_exit_challenge
    {
        return suppress("cf_verify_primary");
    }

    if !is_offline
        && !is_burst_429
        && !is_gateway_or_transport
        && !is_proxy_multi_exit_challenge
    {
        return suppress("not_network_error");
    }

    let recommended_mode = if is_proxy_multi_exit_challenge {
        if current_mode == "smart_auto" {
            "system_default"
        } else {
            "smart_auto"
        }
    } else {
        match current_mode.as_str() {
            "ech_force_direct" => {
                if proxy_or_vpn_active || vpn_yielded {
                    "smart_auto"
                } else {
                    "system_default"
                }
            }
            "smart_auto" => "system_default",
            _ => "smart_auto",
        }
    };

    let (reason, title, subtitle) = if is_offline {
        (
            "offline",
            "当前网络已断开",
            "检查网络连接后重试，或切换接入方式重新连接",
        )
    } else if is_proxy_multi_exit_challenge {
        (
            "proxy_multi_exit",
            "当前代理线路出口变化导致验证失效",
            "请在代理软件将站点与验证域名固定同一节点后重试",
        )
    } else if current_mode == "ech_force_direct" && vpn_yielded {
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
            "可先点重试，或就地切换接入方式重新连接",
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
    /// Reprobe reached Discourse origin cleanly (not a CF challenge), but Discourse rejected the
    /// session (`401` or non-challenge `403 not_logged_in` / `invalid_access`). Never report a
    /// healthy `Complete` back to a broken UI; route into guest-session confirmation/rescue.
    AuthDenied,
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
        Self::decide_challenged_path_reprobe_with_auth(
            probe_status,
            probe_challenged,
            probe_status == 401,
            challenge_route_attempted,
        )
    }

    pub fn decide_challenged_path_reprobe_with_auth(
        probe_status: u16,
        probe_challenged: bool,
        probe_unauthenticated: bool,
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
        } else if probe_unauthenticated || probe_status == 401 {
            BlockedPathReprobeDecision::AuthDenied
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

/// Canonical presentation mode for `SiteWindow::Verification` across manual user clicks
/// and foreground headless-first auto-verify (Pop-On-Demand).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AutoVerifyWindowMode {
    /// Explicit user click ("去验证") or Login / OTP window.
    ManualOrInteractive,
    /// Foreground idempotent read auto-verify: executes invisibly in the persistent background
    /// WebView (`shown = false`, zero focus theft) while non-interactive JS/Managed Challenge runs;
    /// pops up on demand (`0ms`) ONLY when Cloudflare mounts an interactive Turnstile checkbox,
    /// tunnel rescue is needed, or after 12s when the user is not actively typing in IME.
    HeadlessPopOnDemand,
}

/// Pure single-track rule deciding whether `SiteWindow` should reveal its visible container
/// BEFORE calling `navigate` (preventing Turnstile from booting inside a hidden `1x1` / `0.01f`
/// host and being reparented mid-challenge on Android/mobile WebViews).
pub fn should_reveal_verify_window_before_navigate(
    window_mode: AutoVerifyWindowMode,
    needs_user: bool,
    route_directly_to_challenge: bool,
    force_refresh: bool,
) -> bool {
    needs_user
        || (window_mode == AutoVerifyWindowMode::ManualOrInteractive
            && (route_directly_to_challenge || force_refresh))
}

/// Pure single-track rule deciding whether `SiteWindow` should reveal its UI overlay now.
pub fn should_reveal_verify_window(
    window_mode: AutoVerifyWindowMode,
    needs_user: bool,
    interactive: bool,
    challenge: bool,
    force_refresh: bool,
    typing_guard_active: bool,
    elapsed_ms: u64,
) -> bool {
    if needs_user {
        return true;
    }
    match window_mode {
        AutoVerifyWindowMode::ManualOrInteractive => {
            (force_refresh && challenge)
                || interactive
                || elapsed_ms >= if challenge { 1_200 } else { 6_000 }
        }
        AutoVerifyWindowMode::HeadlessPopOnDemand => {
            if typing_guard_active {
                // Never steal IME/keyboard focus while the user is actively typing (e.g. LaTeX in Composer).
                return false;
            }
            interactive || (challenge && elapsed_ms >= 12_000)
        }
    }
}

/// Pure single-track predicate preventing false-positive `"当前代理或 VPN 可能影响了内置直连"` nagging.
///
/// Key invariant:
/// - When `ech_active && !vpn_yielded`, `native-ech` has ALREADY bound directly to the physical NIC
///   (`rmnet_data0` / `wlan0` / `en0` / Win32 `IP_UNICAST_IF` / Linux `SO_BINDTODEVICE`), completely
///   bypassing the user's VPN/TUN. A progressing Turnstile handshake (`None` / `"connecting"` /
///   `"established"` / `"exchanged"`) MUST NEVER blame the bypassed VPN or recommend switching to
///   a potentially multi-exit proxy (`smart_auto`). Genuine direct-tunnel errors (`connect_failed`,
///   `connect_timeout`, `closed_before_reply`, `connect_rejected`, `io_error`) are handled separately
///   in 3.2s by `broken_tunnel_fast`.
#[allow(clippy::too_many_arguments)]
pub fn should_flag_slow_direct_under_vpn_stall(
    is_force_direct: bool,
    proxy_or_vpn_active: bool,
    ech_active: bool,
    vpn_yielded: bool,
    interactive_seen: bool,
    cancelled_or_reloading: bool,
    tunnel_stage: Option<&str>,
    age_ms: u64,
    saw_challenge: bool,
) -> bool {
    if !is_force_direct
        || !proxy_or_vpn_active
        || (ech_active && !vpn_yielded)
        || interactive_seen
        || cancelled_or_reloading
        || !saw_challenge
    {
        return false;
    }
    if matches!(tunnel_stage, Some("exchanged")) {
        return false;
    }
    let min_age_ms = if matches!(tunnel_stage, Some("established")) {
        14_000
    } else {
        8_000
    };
    age_ms >= min_age_ms
}

/// Pure single-track detector for multi-exit / QUIC-vs-TCP split proxies (`smart_auto` / `system_default`):
/// when `!ech_active && proxy_or_vpn_active` re-enters a Cloudflare challenge within `60s` of an
/// already-verified pass (`last_pass_age_secs <= 60`), Cloudflare rejected a freshly minted
/// `cf_clearance` due to proxy exit-IP / protocol drift. Offer `0ms` immediate one-click switch to
/// `ech_force_direct` (single physical exit IP + 100% TCP) instead of waiting 29s through 3 loops.
pub fn should_offer_immediate_proxy_exit_lock_rescue(
    ech_supported: bool,
    ech_active: bool,
    vpn_yielded: bool,
    proxy_or_vpn_active: bool,
    saw_challenge: bool,
    last_pass_age_secs: Option<u64>,
) -> bool {
    ech_supported
        && !ech_active
        && !vpn_yielded
        && proxy_or_vpn_active
        && saw_challenge
        && last_pass_age_secs.is_some_and(|age| age <= 60)
}

/// Pure single-track rule deciding when `SiteWindow::Verification` MUST navigate directly to
/// `https://linux.do/challenge` instead of a `GET` forum HTML URL (`/` or `/t/:id`):
/// 1. Explicit manual/ReadingSync `effective_force_refresh`.
/// 2. Active unresolved `POST`/`PUT`/`DELETE` write challenge (`POST /posts.json`, `/drafts.json`, etc.):
///    `GET /t/:id` and `GET /session/csrf.json` often return HTTP 200 without Turnstile while
///    Cloudflare's write WAF rule still blocks `POST` (and `POST` cannot be replayed by `reprobe_challenged_path`).
/// 3. Re-entering verification within `45s` of an already-completed verification pass.
pub fn should_route_verification_directly_to_challenge(
    effective_force_refresh: bool,
    has_unresolved_write_challenge: bool,
    last_pass_age_secs: Option<u64>,
) -> bool {
    effective_force_refresh
        || has_unresolved_write_challenge
        || last_pass_age_secs.is_some_and(|age| age <= 45)
}

/// Pure single-track rule deciding whether `SiteWindow::Verification` must purge existing
/// `cf_clearance` cookies BEFORE navigating to `https://linux.do/challenge`:
/// - Always purge on explicit manual / ReadingSync force-refresh (`effective_force_refresh`),
///   unresolved write challenges (`has_unresolved_write_challenge`), or unconfirmed sticky-IP
///   rotation (`sticky_unconfirmed`), because the incumbent cookie is known ineffective for the
///   blocked path even if ordinary GET reads still mark it healthy.
/// - Otherwise protect a healthy or freshly-minted (`<= 25s`) incumbent clearance and defer
///   Stage-2 purge strictly to when `/challenge` reaches origin 404 unrotated.
pub fn should_pre_purge_clearance_before_challenge(
    effective_force_refresh: bool,
    has_unresolved_write_challenge: bool,
    has_healthy_incumbent: bool,
    recent_pass: bool,
    sticky_unconfirmed: bool,
) -> bool {
    effective_force_refresh
        || has_unresolved_write_challenge
        || sticky_unconfirmed
        || (!has_healthy_incumbent && !recent_pass)
}

/// Grace window (ms) to let Turnstile finish its own post-clearance navigation/reload on the
/// first challenge pass before `live_clearance_breakout` interrupts the page.
pub const LIVE_CLEARANCE_FIRST_PASS_GRACE_MS: u64 = 4_500;

/// Pure single-track gate deciding whether `SiteWindow::Verification` may run the
/// `evaluate_live_challenge_clearance` breakout while still on a challenge document.
///
/// Key invariant:
/// - Never interrupt a loading/pending document (`loading || document_pending`).
/// - On the FIRST challenge pass (`challenge_responses < 2`), do NOT abort Turnstile the moment
///   a fresh `cf_clearance` appears in an in-process cookie store (e.g. Android `CookieManager`);
///   give Turnstile `LIVE_CLEARANCE_FIRST_PASS_GRACE_MS` to complete its own submission/reload
///   to Discourse origin (HTTP 200 or `/challenge` origin 404).
/// - Once Cloudflare genuinely loops (`challenge_responses >= 2`) or the settled challenge
///   stalls for `>= LIVE_CLEARANCE_FIRST_PASS_GRACE_MS` after minting a fresh `cf_clearance`,
///   allow immediate live breakout.
pub fn should_allow_live_clearance_breakout(
    on_challenge_route: bool,
    loading: bool,
    document_pending: bool,
    main_frame_challenge: bool,
    challenge_active: bool,
    challenge_responses: u64,
    fresh_cf_observed_ms: Option<u64>,
) -> bool {
    if loading || document_pending {
        return false;
    }
    if challenge_responses >= 2 {
        return true;
    }
    let on_settled_challenge = on_challenge_route || main_frame_challenge || challenge_active;
    on_settled_challenge
        && fresh_cf_observed_ms.is_some_and(|ms| ms >= LIVE_CLEARANCE_FIRST_PASS_GRACE_MS)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum LiveClearanceProbeFailureDisposition {
    /// Origin / Cloudflare explicitly rejected this `cf_clearance` (`challenged` or HTTP 403/429/503).
    BlacklistImmediately,
    /// Settled origin returned a non-OK HTTP response (`status >= 200`); blacklist after 2 real responses.
    CountFailureAttempt,
    /// `evaluate` or `fetch('/session/csrf.json')` aborted mid-navigation (`status == 0` or `loading == true`):
    /// NEVER blacklist a freshly minted `cf_clearance` simply because Turnstile started reloading the page!
    TransientNavigationIgnore,
}

pub fn classify_live_clearance_probe_failure(
    eval_succeeded: bool,
    on_origin: bool,
    probe_status: u64,
    probe_challenged: bool,
    loading: bool,
) -> LiveClearanceProbeFailureDisposition {
    if eval_succeeded
        && on_origin
        && (probe_challenged || matches!(probe_status, 403 | 429 | 503))
    {
        LiveClearanceProbeFailureDisposition::BlacklistImmediately
    } else if eval_succeeded && on_origin && probe_status >= 200 && !loading {
        LiveClearanceProbeFailureDisposition::CountFailureAttempt
    } else {
        LiveClearanceProbeFailureDisposition::TransientNavigationIgnore
    }
}

/// Pure single-track rule deciding whether a newly observed `cf_clearance` during
/// live-loop breakout or user-close salvage MUST pass a Tier-2 (`GET https://linux.do/challenge`
/// reaching non-challenge Discourse origin `404` / `2xx..3xx`) probe in addition to Tier-1
/// `GET /session/csrf.json`:
///
/// Why:
/// - Under Linux.do's 2-tier Cloudflare WAF, `GET /session/csrf.json` and `GET /about` are
///   Tier-1 endpoints that return `HTTP 200` on a Tier-1 or intermediate `cf_clearance` even
///   while `/challenge`, `POST /posts.json`, and `POST /topics/timings` still reject that
///   cookie with `HTTP 403 cf-mitigated: challenge`.
/// - Whenever `effective_force_refresh` is requested, an unresolved write challenge is active,
///   or `SiteWindow` routed/escalated to `/challenge`, accepting Tier-1 `GET /session/csrf.json`
///   alone falsely reports `"验证已完成"` while the user's immediate `POST /posts.json` reply
///   retry still fails with `403 challenge`.
pub fn requires_tier2_clearance_confirmation(
    effective_force_refresh: bool,
    has_unresolved_write_challenge: bool,
    challenge_route_active: bool,
) -> bool {
    effective_force_refresh || has_unresolved_write_challenge || challenge_route_active
}

/// Pure single-track validator for the combined Tier-1 (`/session/csrf.json`) + optional
/// Tier-2 (`/challenge` non-challenge Discourse origin `404` / `2xx..3xx`) clearance probe.
pub fn is_tier2_challenge_probe_satisfied(
    requires_tier2: bool,
    csrf_ok: bool,
    tier2_status: Option<u64>,
    tier2_challenged: bool,
) -> bool {
    if !csrf_ok {
        return false;
    }
    if !requires_tier2 {
        return true;
    }
    if tier2_challenged {
        return false;
    }
    matches!(tier2_status, Some(404) | Some(200..=399))
}

// ============================================================================
// Single-Track Login / OTP Tier-2 `/challenge` Pivot Rule
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LoginChallengePivotAction {
    /// Keep current document / normal login flow.
    None,
    /// Login or OTP document hit Cloudflare challenge (Tier-1 trap on `/login` or `/session/otp/*`,
    /// or Tier-2 subresource `/srv/pv` challenge on `/session/otp/*` before OTP consumption):
    /// stop current load, purge any stale/Tier-1 `cf_clearance`, and pivot once to
    /// `https://linux.do/challenge` so Turnstile mints a full Tier-2 read+write `cf_clearance`.
    PivotToTier2Challenge,
    /// `https://linux.do/challenge` finished Turnstile and reached non-challenge Discourse origin
    /// (`HTTP 404` or `200..399`): mask the 404 body with `"正在确认验证结果…"`, flush/commit the
    /// verified Tier-2 `cf_clearance`, and immediately navigate back to the original login/OTP URL.
    ReturnFromTier2ChallengeToLogin,
}

fn linux_do_https_path(raw_url: &str) -> Option<&str> {
    let trimmed = raw_url.trim();
    let without_frag = trimmed.split('#').next().unwrap_or("");
    let without_query = without_frag.split('?').next().unwrap_or("");
    let rest = if without_query.len() >= 8 && without_query[..8].eq_ignore_ascii_case("https://") {
        &without_query[8..]
    } else {
        return None;
    };
    let (authority, path) = match rest.find('/') {
        Some(idx) => (&rest[..idx], &rest[idx..]),
        None => (rest, "/"),
    };
    if authority.contains('@') {
        return None;
    }
    if authority.eq_ignore_ascii_case("linux.do") || authority.eq_ignore_ascii_case("linux.do:443") {
        Some(path)
    } else {
        None
    }
}

fn is_linux_do_interactive_login_path(path: &str) -> bool {
    let lower = path.to_ascii_lowercase();
    lower == "/session/otp"
        || lower.starts_with("/session/otp/")
        || lower == "/login"
        || lower.starts_with("/login/")
}

/// Pure single-track rule deciding when an interactive Login (`/login`) or BrowserAuth/QR OTP
/// (`/session/otp/*`) WebView must pivot in-place to `https://linux.do/challenge` to mint a
/// Tier-2 (`POST`-capable) `cf_clearance`, and when `/challenge` origin 404 returns back to the
/// original login/OTP URL.
///
/// Why this is required:
/// - Under Linux.do's 2-tier Cloudflare WAF, solving Turnstile on `GET /session/otp/<token>` or
///   `GET /login` only mints a Tier-1 `cf_clearance`. That Tier-1 cookie passes `GET` HTML, but
///   is immediately rejected with `HTTP 403 cf-mitigated: challenge` on `POST /srv/pv`,
///   `POST /session/otp/<token>`, and `POST /session` — trapping Turnstile in `"Stuck looping?"`
///   because the browser keeps replaying the rejected Tier-1 `cf_clearance`.
/// - Pivoting once (`!already_pivoted_to_challenge`) to `https://linux.do/challenge` after purging
///   any stale/Tier-1 `cf_clearance` mints a Tier-2 `cf_clearance` in 1 click, masks `/challenge`'s
///   Discourse `404`, and returns cleanly to the unconsumed OTP or login page.
pub fn decide_login_challenge_pivot(
    current_url: &str,
    request_url: &str,
    is_main_frame: bool,
    status_code: u16,
    is_cf_challenge: bool,
    already_pivoted_to_challenge: bool,
) -> LoginChallengePivotAction {
    let Some(req_path) = linux_do_https_path(request_url) else {
        return LoginChallengePivotAction::None;
    };
    if is_challenge_route_url(request_url) {
        if is_main_frame
            && !is_cf_challenge
            && (status_code == 404 || (200..400).contains(&status_code))
            && already_pivoted_to_challenge
        {
            return LoginChallengePivotAction::ReturnFromTier2ChallengeToLogin;
        }
        return LoginChallengePivotAction::None;
    }
    if !is_cf_challenge
        || !matches!(status_code, 403 | 429 | 503)
        || already_pivoted_to_challenge
    {
        return LoginChallengePivotAction::None;
    }
    if is_main_frame {
        if !is_challenge_route_url(current_url) {
            return LoginChallengePivotAction::PivotToTier2Challenge;
        }
        return LoginChallengePivotAction::None;
    }
    // Subresource challenge on `https://linux.do/*` (e.g. Discourse `POST /srv/pv` firing right
    // after `GET /session/otp/<token>` or `GET /login` loaded under a Tier-1 `cf_clearance`, or
    // `POST /session` / `POST /u/email-login` XHR login submission): pivot immediately so login
    // writes succeed. Note: anonymous credential-less subresources like Chromium's Compression
    // Dictionary (`/optimize-dict/*.dict`) are intentionally excluded because browsers omit
    // `cf_clearance` on them even after Tier-2 verification succeeds.
    if let Some(cur_path) = linux_do_https_path(current_url) {
        let req_lower = req_path.to_ascii_lowercase();
        if is_linux_do_interactive_login_path(cur_path)
            && (req_lower == "/srv/pv"
                || req_lower == "/session"
                || req_lower.starts_with("/session/")
                || req_lower == "/u/email-login")
        {
            return LoginChallengePivotAction::PivotToTier2Challenge;
        }
    }
    LoginChallengePivotAction::None
}

// ============================================================================
// Single-Track Modal Ecosystem & Post-Challenge Return URL Rules
// ============================================================================

fn normalize_bare_hostname_lower(raw_host: &str) -> Option<String> {
    let trimmed = raw_host.trim().trim_end_matches('.');
    if trimmed.is_empty()
        || trimmed.contains('@')
        || trimmed.contains(':')
        || trimmed.contains('/')
        || trimmed.contains('?')
        || trimmed.contains('#')
        || trimmed.chars().any(char::is_whitespace)
    {
        return None;
    }
    let lower = trimmed.to_ascii_lowercase();
    let bare = lower.strip_prefix("www.").unwrap_or(&lower);
    if bare.is_empty() {
        None
    } else {
        Some(bare.to_string())
    }
}

fn is_linux_do_ecosystem_bare_host(bare: &str) -> bool {
    bare == "linux.do" || bare.ends_with(".linux.do")
}

fn is_cloudflare_challenge_bare_host(bare: &str) -> bool {
    bare == "cloudflare.com" || bare.ends_with(".cloudflare.com")
}

/// Returns `true` when `raw_host` is an authoritative `linux.do` / `*.linux.do` ecosystem host
/// or a `*.cloudflare.com` challenge widget host (rejecting RFC 3986 userinfo `@`, ports, or paths).
pub fn is_linux_do_ecosystem_or_challenge_host(raw_host: &str) -> bool {
    let Some(bare) = normalize_bare_hostname_lower(raw_host) else {
        return false;
    };
    is_linux_do_ecosystem_bare_host(&bare) || is_cloudflare_challenge_bare_host(&bare)
}

fn parse_credential_free_https_url(raw_url: &str) -> Option<url::Url> {
    let trimmed = raw_url.trim();
    if trimmed.is_empty() {
        return None;
    }
    let parsed = url::Url::parse(trimmed).ok()?;
    if parsed.scheme() != "https" || !parsed.username().is_empty() || parsed.password().is_some() {
        return None;
    }
    if let Some(port) = parsed.port() {
        if port != 443 {
            return None;
        }
    }
    Some(parsed)
}

/// Returns `true` when `raw_url` is a credential-free `https://` URL on `linux.do`, `*.linux.do`
/// (Connect, Credit red envelopes, CDK, Mini-Apps), or `*.cloudflare.com`.
/// Rejects RFC 3986 authority userinfo (`https://x.linux.do:80@evil.com/...`), non-HTTPS schemes,
/// and non-standard ports.
pub fn is_linux_do_ecosystem_or_challenge_url(raw_url: &str) -> bool {
    let Some(parsed) = parse_credential_free_https_url(raw_url) else {
        return false;
    };
    parsed
        .host_str()
        .is_some_and(is_linux_do_ecosystem_or_challenge_host)
}

/// Single-track predicate deciding whether an in-app WebView modal (`LOGIN`, `VERIFICATION`, or
/// `BROWSE` for LDC red envelopes / CDK / Connect / Mini-Apps) participates in Cloudflare 403
/// clearance hygiene, Tier-2 `/challenge` pivot recovery, and inline rescue banners.
pub fn should_enable_modal_linux_do_challenge_protection(
    is_login_or_verify: bool,
    initial_url: &str,
    current_url: &str,
) -> bool {
    is_login_or_verify
        || is_linux_do_ecosystem_or_challenge_url(initial_url)
        || is_linux_do_ecosystem_or_challenge_url(current_url)
}

fn is_ephemeral_modal_auth_or_challenge_path(path_lower: &str) -> bool {
    path_lower == "/challenge"
        || path_lower.starts_with("/challenge/")
        || path_lower == "/login"
        || path_lower.starts_with("/login/")
        || path_lower == "/session"
        || path_lower.starts_with("/session/")
        || path_lower == "/oauth2"
        || path_lower.starts_with("/oauth2/")
        || path_lower == "/auth"
        || path_lower.starts_with("/auth/")
        || path_lower == "/u/email-login"
        || path_lower.starts_with("/u/email-login/")
}

/// Resolves the authoritative target URL to reload after `https://linux.do/challenge` completes
/// Tier-2 clearance (or after a challenge-loop toolbar refresh / route switch):
/// - `is_login == true`: always returns `start_url.trim()`.
/// - `is_login == false` (`BROWSE`): if `pre_pivot_url` is a credential-free `https://*.linux.do`
///   non-ephemeral page (e.g. `https://linux.do/apps/019a2a58?tab=claim#gift` tapped from `/apps`),
///   preserves it verbatim (including query & fragment); if `pre_pivot_url` is empty, untrusted, on
///   `cloudflare.com`, or an intermediate OAuth/SSO/challenge hop (`/session/sso_provider`,
///   `/oauth2/authorize`, `/login`, `/challenge`, `/u/email-login`), restarts cleanly from
///   `start_url.trim()` (e.g. `https://credit.linux.do/redenvelope/123` so a fresh OAuth state/nonce
///   is minted).
pub fn resolve_modal_post_challenge_return_url(
    is_login: bool,
    start_url: &str,
    pre_pivot_url: &str,
) -> String {
    let clean_start = start_url.trim();
    if is_login {
        return clean_start.to_string();
    }
    let candidate = pre_pivot_url.trim();
    let Some(parsed) = parse_credential_free_https_url(candidate) else {
        return clean_start.to_string();
    };
    let Some(bare_host) = parsed.host_str().and_then(normalize_bare_hostname_lower) else {
        return clean_start.to_string();
    };
    if !is_linux_do_ecosystem_bare_host(&bare_host) {
        return clean_start.to_string();
    }
    let path_lower = parsed.path().to_ascii_lowercase();
    if is_ephemeral_modal_auth_or_challenge_path(&path_lower) {
        clean_start.to_string()
    } else {
        candidate.to_string()
    }
}

/// Single-track back-navigation guard for both system Back and visible top-bar Back buttons in
/// `LOGIN` and `BROWSE` modals:
/// - Never navigates backward when `!can_go_back` or while currently on `https://linux.do/challenge`
///   (dismissing the modal instead of popping back into an aborted 403/SSO challenge loop).
/// - In `LOGIN` mode, blocks backward navigation on `linux.do` / `*.linux.do` while allowing
///   third-party OAuth hosts (e.g. `accounts.google.com`) to step back.
/// - In `BROWSE` mode, allows normal multi-page backward navigation on all non-`/challenge` pages.
pub fn should_navigate_back_inside_modal(
    is_login: bool,
    can_go_back: bool,
    current_url: &str,
) -> bool {
    if !can_go_back {
        return false;
    }
    if is_challenge_route_url(current_url) {
        return false;
    }
    if !is_login {
        return true;
    }
    let trimmed = current_url.trim();
    let Ok(parsed) = url::Url::parse(trimmed) else {
        return false;
    };
    if !matches!(parsed.scheme(), "https" | "http")
        || !parsed.username().is_empty()
        || parsed.password().is_some()
    {
        return false;
    }
    let Some(bare_host) = parsed.host_str().and_then(normalize_bare_hostname_lower) else {
        return false;
    };
    !is_linux_do_ecosystem_bare_host(&bare_host)
}
