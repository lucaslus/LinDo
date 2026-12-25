use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

/// Pure Light-DDD decision for reconciling browser CookieStore `_t` snapshots with persisted account state.
///
/// Core Invariant: A missing `_t` in a platform WebView CookieStore NEVER authorizes logging the user out;
/// it only preserves the persisted `_t` (so cold-start or WebKit XPC churn can re-seed it), whereas a
/// single cleanly rotated non-empty `_t` updates the persisted session token in-place without dropping login.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum SessionTokenSyncDecision {
    /// Multiple `_t` entries or a legacy `.linux.do` domain-cookie variant exist -> sweep duplicates and re-read.
    SweepDuplicatesAndReRead,
    /// Browser jar transiently lacks `_t` while an account is logged in -> keep persisted `_t`, never expire!
    PreservePersistedToken,
    /// Browser jar carries the same `_t` -> no mutation needed.
    Unchanged,
    /// Browser jar rotated `_t` within the same authenticated session -> persist rotated `_t` seamlessly.
    RotateTokenInSameSession(String),
    /// Guest state (no logged-in user and no login commit in progress).
    GuestNoOp,
}

/// Pure Light-DDD decision for evaluating whether an HTTP response constitutes authoritative server logout.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ServerSessionExpiryDecision {
    /// Confirm session expired on server (200 clean unchallenged guest evidence after `_t` was verified-seeded
    /// and outside the post-login settle protection window).
    ConfirmServerExpired,
    /// Ignore: either transient network/CF challenge/429/5xx, account switch in progress, `_t` not yet seeded,
    /// or inside post-login settle grace window.
    IgnoreNonAuthoritative,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SessionAuthStateMachine {
    pub login_confirmed_at_ms: Option<i64>,
    pub consecutive_post_login_unauth_hits: u32,
    #[serde(default)]
    pub last_post_login_unauth_at_ms: Option<i64>,
    #[serde(default)]
    pub revoked_token_digests: Vec<[u8; 32]>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PostLoginSettleDecision {
    Continue,
    AbortSessionChanged,
    Complete(&'static str),
}

/// Canonical single-track decision for cold-start fallback cookie rescue when
/// `GET /session/current.json` returns `authRequired` (401/404).
///
/// Key invariant (H5 P0): If an earlier public read (such as `GET /latest.json`) carried an
/// unflushed stale SQLite `_t` and Discourse replied `Set-Cookie: _t=; Max-Age=0`, the browser
/// jar's `initial_token` is now empty `""` — rescue MUST STILL run whenever a persisted fallback
/// candidate exists for `preferred_owner` (using `last_persisted_runtime_token` as the failed token
/// exclusion key so we never re-inject the same dead token).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ColdStartRescueDecision {
    pub should_attempt: bool,
    pub preferred_owner: String,
    pub failed_token_for_rescue: String,
    pub reason: String,
}

/// LD-187: Structured root-cause attribution recorded whenever a confirmed session expiry fires.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SessionExpiryAttribution {
    pub attribution: String,
    pub ech_mode: String,
    pub proxy_or_vpn_active: bool,
    pub vpn_yielded: bool,
    pub recommended_mode: Option<String>,
    pub summary: String,
}

impl SessionAuthStateMachine {
    pub fn classify_session_expiry_attribution(
        ech_mode: &str,
        proxy_or_vpn_active: bool,
        vpn_yielded: bool,
        recent_429_count: u32,
        recent_connect_failures: u32,
        recent_pop_hops: u32,
    ) -> SessionExpiryAttribution {
        let mode_clean = if ech_mode.eq_ignore_ascii_case("smart_auto") {
            "smart_auto"
        } else if ech_mode.eq_ignore_ascii_case("system_default") {
            "system_default"
        } else {
            "ech_force_direct"
        };
        if mode_clean == "ech_force_direct" && (proxy_or_vpn_active || vpn_yielded) {
            return SessionExpiryAttribution {
                attribution: "dual_egress_force_direct_under_vpn".to_string(),
                ech_mode: mode_clean.to_string(),
                proxy_or_vpn_active,
                vpn_yielded,
                recommended_mode: Some("smart_auto".to_string()),
                summary: "force_direct + active proxy/VPN dual-egress conflict; recommend smart_auto"
                    .to_string(),
            };
        }
        if recent_pop_hops >= 2 {
            return SessionExpiryAttribution {
                attribution: "pop_drift_or_egress_churn".to_string(),
                ech_mode: mode_clean.to_string(),
                proxy_or_vpn_active,
                vpn_yielded,
                recommended_mode: None,
                summary: format!(
                    "multiple Cloudflare PoP/egress switches observed (hops={recent_pop_hops})"
                ),
            };
        }
        if recent_429_count >= 5 || (recent_429_count >= 2 && recent_connect_failures >= 2) {
            return SessionExpiryAttribution {
                attribution: "burst_rate_limit_risk_control".to_string(),
                ech_mode: mode_clean.to_string(),
                proxy_or_vpn_active,
                vpn_yielded,
                recommended_mode: None,
                summary: format!(
                    "elevated 429/connect churn before expiry (r429={recent_429_count}, connFail={recent_connect_failures})"
                ),
            };
        }
        SessionExpiryAttribution {
            attribution: "server_revoked_or_expired".to_string(),
            ech_mode: mode_clean.to_string(),
            proxy_or_vpn_active,
            vpn_yielded,
            recommended_mode: None,
            summary: "server confirmed guest session without local egress mismatch".to_string(),
        }
    }

    pub fn evaluate_cold_start_session_rescue(
        auth_required: bool,
        signing_in: bool,
        generation_matches: bool,
        initial_token: &str,
        last_persisted_runtime_token: &str,
        active_owner: &str,
        last_username: &str,
        has_fallback_candidate: bool,
    ) -> ColdStartRescueDecision {
        let active_clean = active_owner.trim();
        let preferred_owner = if !active_clean.is_empty() && !active_clean.eq_ignore_ascii_case("guest") {
            active_clean.to_string()
        } else {
            last_username.trim().to_string()
        };
        if !auth_required {
            return ColdStartRescueDecision {
                should_attempt: false,
                preferred_owner,
                failed_token_for_rescue: String::new(),
                reason: "not_auth_required".to_string(),
            };
        }
        if signing_in {
            return ColdStartRescueDecision {
                should_attempt: false,
                preferred_owner,
                failed_token_for_rescue: String::new(),
                reason: "signing_in".to_string(),
            };
        }
        if !generation_matches {
            return ColdStartRescueDecision {
                should_attempt: false,
                preferred_owner,
                failed_token_for_rescue: String::new(),
                reason: "session_generation_changed".to_string(),
            };
        }
        let init_clean = initial_token.trim();
        if init_clean.is_empty() && !has_fallback_candidate {
            return ColdStartRescueDecision {
                should_attempt: false,
                preferred_owner,
                failed_token_for_rescue: String::new(),
                reason: "no_token_or_fallback_candidate".to_string(),
            };
        }
        let failed_token_for_rescue = if !init_clean.is_empty() {
            init_clean.to_string()
        } else {
            last_persisted_runtime_token.trim().to_string()
        };
        let reason = if init_clean.is_empty() {
            "empty_browser_t_with_fallback_candidate"
        } else {
            "stale_browser_t_rescue"
        };
        ColdStartRescueDecision {
            should_attempt: true,
            preferred_owner,
            failed_token_for_rescue,
            reason: reason.to_string(),
        }
    }
    pub const POST_LOGIN_HARD_IMMUNITY_MS: i64 = 750;
    pub const POST_LOGIN_MIN_STRIKE_SPACING_MS: i64 = 1_500;
    pub const POST_LOGIN_TRANSIENT_TOLERANCE_MS: i64 = 3_000;
    pub const POST_LOGIN_EXTENDED_SETTLE_MS: i64 = 6_500;
    pub const POST_LOGIN_MAX_WINDOW_MS: i64 = 18_000;

    pub fn evaluate_post_login_settle_tick(
        parked_elapsed_ms: i64,
        page_finished_elapsed_ms: Option<i64>,
        rt_rotated_while_parked: bool,
        session_still_matches: bool,
    ) -> PostLoginSettleDecision {
        if !session_still_matches {
            return PostLoginSettleDecision::AbortSessionChanged;
        }
        let safe_parked_ms = parked_elapsed_ms.max(0);
        let safe_finished_ms = page_finished_elapsed_ms.map(|v| v.max(0));
        if rt_rotated_while_parked
            && safe_finished_ms.is_some_and(|ms| ms >= Self::POST_LOGIN_TRANSIENT_TOLERANCE_MS)
        {
            return PostLoginSettleDecision::Complete("rt_rotated_and_settled");
        }
        if safe_finished_ms.is_some_and(|ms| ms >= Self::POST_LOGIN_EXTENDED_SETTLE_MS) {
            return PostLoginSettleDecision::Complete("post_finish_settled");
        }
        if safe_parked_ms >= Self::POST_LOGIN_MAX_WINDOW_MS {
            return PostLoginSettleDecision::Complete("hard_cap_reached");
        }
        PostLoginSettleDecision::Continue
    }

    pub fn note_login_committed(&mut self, now_ms: i64) {
        self.login_confirmed_at_ms = Some(now_ms);
        self.consecutive_post_login_unauth_hits = 0;
        self.last_post_login_unauth_at_ms = None;
    }

    pub fn note_authenticated_evidence(&mut self) {
        self.consecutive_post_login_unauth_hits = 0;
        self.last_post_login_unauth_at_ms = None;
    }

    pub fn clear_login_settle(&mut self) {
        self.login_confirmed_at_ms = None;
        self.consecutive_post_login_unauth_hits = 0;
        self.last_post_login_unauth_at_ms = None;
    }

    pub fn token_digest(token: &str) -> Option<[u8; 32]> {
        let trimmed = token.trim();
        if trimmed.is_empty() {
            return None;
        }
        let digest = Sha256::digest(trimmed.as_bytes());
        let mut arr = [0u8; 32];
        arr.copy_from_slice(&digest);
        Some(arr)
    }

    /// Records a server-confirmed revoked `_t` digest (bounded to 8 entries) so routine
    /// reseed / `sync_cookies_from_webkit` never resurrects a dead disk `_t`.
    pub fn note_token_revoked_digest(&mut self, digest: &[u8]) {
        if digest.len() != 32 {
            return;
        }
        let mut arr = [0u8; 32];
        arr.copy_from_slice(digest);
        if self.revoked_token_digests.iter().any(|d| d == &arr) {
            return;
        }
        if self.revoked_token_digests.len() >= 8 {
            self.revoked_token_digests.remove(0);
        }
        self.revoked_token_digests.push(arr);
    }

    pub fn note_token_revoked(&mut self, token: &str) {
        if let Some(d) = Self::token_digest(token) {
            self.note_token_revoked_digest(&d);
        }
    }

    pub fn is_token_revoked(&self, token: &str) -> bool {
        Self::token_digest(token)
            .is_some_and(|d| self.revoked_token_digests.iter().any(|r| r == &d))
    }

    /// Authoritative guard for `expire_confirmed_session`:
    /// - When Discourse `/session/current.json -> 404` clears `_t` via `Set-Cookie: _t; Max-Age=0`,
    ///   `live_browser_token` becomes `None` — expiry MUST proceed instead of silently returning!
    /// - When `live_browser_token` still equals `confirmed_guest_token`, expiry proceeds.
    /// - Only when a NEW, distinct non-empty `_t` appeared in the browser (concurrent login /
    ///   same-session rotation) MUST expiry abort to preserve the fresh session.
    pub fn should_commit_confirmed_expiry(
        live_browser_token: Option<&[u8]>,
        confirmed_guest_token: &[u8],
    ) -> bool {
        match live_browser_token {
            None => true,
            Some(live) => live.is_empty() || live == confirmed_guest_token,
        }
    }

    pub fn should_commit_confirmed_expiry_digests(
        live_browser_tokens: Option<&[Vec<u8>]>,
        confirmed_guest_tokens: &[Vec<u8>],
    ) -> bool {
        match live_browser_tokens {
            None => true,
            Some(live) => live.is_empty() || live == confirmed_guest_tokens,
        }
    }

    pub fn evaluate_cookie_jar_t_sync(
        persisted_t: Option<&str>,
        jar_t_entries: &[(String, bool)],
        has_current_user: bool,
        expect_auth: bool,
        account_change_pending: bool,
    ) -> SessionTokenSyncDecision {
        if account_change_pending {
            return SessionTokenSyncDecision::PreservePersistedToken;
        }
        let non_empty: Vec<(&str, bool)> = jar_t_entries
            .iter()
            .filter_map(|(val, host_only)| {
                let trimmed = val.trim();
                (!trimmed.is_empty()).then_some((trimmed, *host_only))
            })
            .collect();
        let has_dot_domain = non_empty.iter().any(|(_, host_only)| !*host_only);
        if non_empty.len() > 1 || has_dot_domain {
            return SessionTokenSyncDecision::SweepDuplicatesAndReRead;
        }
        let Some((live_t, _)) = non_empty.first().copied() else {
            return if has_current_user || expect_auth {
                SessionTokenSyncDecision::PreservePersistedToken
            } else {
                SessionTokenSyncDecision::GuestNoOp
            };
        };
        if !has_current_user && !expect_auth {
            return SessionTokenSyncDecision::GuestNoOp;
        }
        let clean_persisted = persisted_t.map(str::trim).filter(|s| !s.is_empty());
        if clean_persisted == Some(live_t) {
            SessionTokenSyncDecision::Unchanged
        } else {
            SessionTokenSyncDecision::RotateTokenInSameSession(live_t.to_string())
        }
    }

    pub fn evaluate_server_expiry_evidence(
        &mut self,
        has_current_user: bool,
        account_change_pending: bool,
        token_verified_seeded: bool,
        http_status: u16,
        is_cf_challenge: bool,
        confirmed_guest_payload: bool,
        now_ms: i64,
    ) -> ServerSessionExpiryDecision {
        if !has_current_user
            || account_change_pending
            || !token_verified_seeded
            || is_cf_challenge
            || http_status != 200
            || !confirmed_guest_payload
        {
            return ServerSessionExpiryDecision::IgnoreNonAuthoritative;
        }
        if let Some(login_at) = self.login_confirmed_at_ms {
            let age_ms = if now_ms < login_at {
                // Defensive re-anchor if a non-monotonic clock ever steps backwards.
                self.login_confirmed_at_ms = Some(now_ms);
                0
            } else {
                now_ms - login_at
            };
            if age_ms < Self::POST_LOGIN_MAX_WINDOW_MS {
                if age_ms < Self::POST_LOGIN_HARD_IMMUNITY_MS {
                    return ServerSessionExpiryDecision::IgnoreNonAuthoritative;
                }
                let spaced_enough = self.last_post_login_unauth_at_ms.is_none_or(|prev| {
                    now_ms.saturating_sub(prev) >= Self::POST_LOGIN_MIN_STRIKE_SPACING_MS
                });
                if spaced_enough {
                    self.consecutive_post_login_unauth_hits =
                        self.consecutive_post_login_unauth_hits.saturating_add(1);
                    self.last_post_login_unauth_at_ms = Some(now_ms);
                }
                // Unconditional 3s time floor: concurrent burst probes immediately after login
                // can never confirm session expiry before cookies finish settling.
                if age_ms < Self::POST_LOGIN_TRANSIENT_TOLERANCE_MS {
                    return ServerSessionExpiryDecision::IgnoreNonAuthoritative;
                }
                if age_ms < Self::POST_LOGIN_EXTENDED_SETTLE_MS
                    && self.consecutive_post_login_unauth_hits < 3
                {
                    return ServerSessionExpiryDecision::IgnoreNonAuthoritative;
                }
                if self.consecutive_post_login_unauth_hits < 2 {
                    return ServerSessionExpiryDecision::IgnoreNonAuthoritative;
                }
            } else {
                self.clear_login_settle();
            }
        }
        ServerSessionExpiryDecision::ConfirmServerExpired
    }
}
