use serde::{Deserialize, Serialize};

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
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PostLoginSettleDecision {
    Continue,
    AbortSessionChanged,
    Complete(&'static str),
}

impl SessionAuthStateMachine {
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
