// @contract
// Owned state:    session auth state inside BridgeEngine.inner (via domains::session_auth)
// Inputs/Events:  sync_host_session_auth, probe_current_session_logged_in, switch_saved_account, logout
// Forbidden:      clearing current_user on transient challenge/5xx or post-login immunity window
// Log tag:        [bridge.session]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test auth_bdd

use super::*;

pub(super) struct ConfirmedGuestSession {
    pub(super) generation: u64,
    pub(super) navigation: u64,
    pub(super) identity: (String, Option<String>),
    // Non-empty SHA-256 digests of `_t` cookies verified to exist in the browser store when expiry was observed.
    // A missing/empty `_t` in the browser cookie store can NEVER prove official server-side session expiry.
    pub(super) browser_token: Vec<Vec<u8>>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum SessionProbeOutcome {
    Authenticated { username: String, user_id: Option<i64> },
    ConfirmedGuest,
    Unknown(&'static str),
}


#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ExpectedSession {
    pub username: String,
    #[serde(default)]
    pub generation: u64,
    #[serde(default, rename = "hostGeneration")]
    pub host_generation: Option<u64>,
}

impl ExpectedSession {
    pub(super) fn has_auth_cookie(raw_cookies: &str) -> bool {
        BridgeEngine::parse_cookie_map(raw_cookies)
            .get("_t")
            .is_some_and(|v| !v.trim().is_empty() && v.trim() != "demo_session_token")
    }

    pub(crate) fn check(&self, state: &PersistedState, generation: u64) -> Result<(), String> {
        let has_auth_cookie = Self::has_auth_cookie(&state.raw_cookies);
        let host_gen_matched = match (self.host_generation, state.host_session_generation) {
            (Some(expected_host_gen), Some(cur_host_gen)) => cur_host_gen == expected_host_gen,
            // Strict fail-closed when host_session_generation has not synced yet.
            (Some(_), None) => false,
            (None, _) => false,
        };
        let gen_ok = match self.host_generation {
            Some(_) => host_gen_matched,
            // generation == 0 is the unspecified sentinel used by username-only callers
            // (e.g. Desktop `{ username: owner }`).
            None => self.generation == 0 || self.generation == generation,
        };
        let expected_user = self.username.trim();
        let state_user = state
            .current_user
            .as_ref()
            .map(|u| u.username.trim())
            .filter(|s| !s.is_empty());
        let has_unresolved_host_session =
            host_gen_matched && (state.current_user.is_some() || has_auth_cookie);
        let user_ok = match (expected_user.is_empty(), state_user) {
            (false, Some(cur)) => cur.eq_ignore_ascii_case(expected_user),
            // Host-managed sessions (e.g. Harmony cold-start / post-web-login) may hold a valid
            // session before `/session/current.json` hydrates the username; pin by hostGeneration
            // without falsely killing writes during that unresolved-owner window.
            (false, None) => has_unresolved_host_session,
            (true, Some(_)) => host_gen_matched,
            (true, None) => has_unresolved_host_session,
        };
        if state.account_change_pending || !gen_ok || !user_ok {
            return Err("账号已切换，发送已取消".into());
        }
        Ok(())
    }
}


#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct SessionSyncSnapshot {
    pub(super) rust_gen: u64,
    pub(super) host_gen: Option<u64>,
    pub(super) is_logged_in: bool,
    pub(super) username_lower: Option<String>,
}

/// Host session auth snapshot pushed by mobile hosts (Android `UserApiKeyAuthManager` /
/// HarmonyOS `SessionStore`) when driving `BridgeEngine` with platform-encrypted credential vaults.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostSessionAuthSync {
    #[serde(default)]
    pub scope: Option<String>,
    #[serde(default)]
    pub username: Option<String>,
    #[serde(default)]
    pub user_id: Option<i64>,
    #[serde(default)]
    pub is_logged_in: bool,
    #[serde(default)]
    pub session_generation: Option<u64>,
    #[serde(default)]
    pub raw_cookies: Option<String>,
    #[serde(default)]
    pub user_api_key: Option<String>,
    #[serde(default)]
    pub user_api_client_id: Option<String>,
    #[serde(default)]
    pub cf_clearance_updated_at_ms: Option<u64>,
    #[serde(default)]
    pub defer_browser_t_sweep: bool,
}


impl BridgeEngine {
    pub(super) async fn seed_session_verified(&self, verify_browser_store: bool) -> Result<(), String> {
        let _cookie_guard = self.cookie_lock.lock().await;
        let interrupted = {
            let st = self.state.lock().unwrap();
            st.account_change_pending.then(|| st.current_user.as_ref().map(|_| st.raw_cookies.clone()).unwrap_or_default())
        };
        if let Some(previous) = interrupted {
            self.restore_login_account(&previous).await?;
        }
        let (saved_raw, fallback_acct_cookies, has_current_user) = {
            let st = self.state.lock().unwrap();
            let fb = st.current_user.as_ref().and_then(|u| {
                st.saved_accounts
                    .iter()
                    .find(|a| !a.needs_login && a.profile.username.eq_ignore_ascii_case(&u.username))
                    .map(|a| a.cookies.clone())
            });
            (st.raw_cookies.clone(), fb, st.current_user.is_some())
        };
        let mut saved_map = Self::parse_cookie_map(&saved_raw);
        if !saved_map.contains_key("_t") {
            if let Some(ref fb_raw) = fallback_acct_cookies {
                for (k, v) in Self::parse_cookie_map(fb_raw) {
                    saved_map.entry(k).or_insert(v);
                }
            }
        }
        let app_token = if has_current_user {
            saved_map
                .get("_t")
                .cloned()
                .filter(|v| !v.is_empty() && v != "demo_session_token")
        } else {
            None
        };

        if !verify_browser_store {
            let rt = self.inner.lock().unwrap();
            if rt.last_seeded_token == app_token.as_deref().unwrap_or("") {
                return Ok(());
            }
        }

        let inspect_auth = |val: &Value| -> (bool, usize, bool, usize, bool) {
            let arr = val.get("cookies").and_then(|c| c.as_array());
            let has_cf = arr
                .map(|items| {
                    items.iter().any(|item| {
                        Self::is_forum_clearance(item)
                            && !item
                                .get("value")
                                .and_then(|v| v.as_str())
                                .unwrap_or("")
                                .is_empty()
                    })
                })
                .unwrap_or(false);
            let (t_cnt, t_dot, f_cnt, f_dot) = arr
                .map(|items| {
                    let mut tc = 0usize;
                    let mut td = false;
                    let mut fc = 0usize;
                    let mut fd = false;
                    for item in items {
                        if !Self::is_forum_root_cookie_domain(item) {
                            continue;
                        }
                        let val_non_empty = !item
                            .get("value")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .is_empty();
                        if !val_non_empty {
                            continue;
                        }
                        let host_only = item.get("hostOnly").and_then(|h| h.as_bool()).unwrap_or(true);
                        match item.get("name").and_then(|n| n.as_str()) {
                            Some("_t") => {
                                tc += 1;
                                if !host_only {
                                    td = true;
                                }
                            }
                            Some("_forum_session") => {
                                fc += 1;
                                if !host_only {
                                    fd = true;
                                }
                            }
                            _ => {}
                        }
                    }
                    (tc, td, fc, fd)
                })
                .unwrap_or((0, false, 0, false));
            (has_cf, t_cnt, t_dot, f_cnt, f_dot)
        };

        let mut current = native_call("cookies", json!({}), 10).await?;
        let (mut browser_has_cf, mut t_count, mut has_dot_domain_t, mut fs_count, mut has_dot_domain_fs) =
            inspect_auth(&current);

        // macOS WKHTTPCookieStore can transiently omit `_t` during cold-start XPC wake-up or rotation:
        // re-check once after 120ms before ever falling back to disk `_t`.
        // Skip the 120ms sleep in pure `User-Api-Key` mode (no `_t` expected in browser cookies).
        let pure_api_key_mode = app_token.is_none() && self.inner.lock().unwrap().host_user_api_key.is_some();
        if has_current_user && t_count == 0 && verify_browser_store && !pure_api_key_mode {
            tokio::time::sleep(Duration::from_millis(120)).await;
            current = native_call("cookies", json!({}), 10).await?;
            let snap = inspect_auth(&current);
            browser_has_cf = snap.0;
            t_count = snap.1;
            has_dot_domain_t = snap.2;
            fs_count = snap.3;
            has_dot_domain_fs = snap.4;
        }

        if !has_current_user {
            let defer_sweep = self.inner.lock().unwrap().defer_browser_t_sweep;
            if t_count > 0 && !defer_sweep {
                self.sweep_auth_cookies(true, None).await;
            } else if fs_count > 1 || has_dot_domain_fs {
                self.sweep_auth_cookies(false, None).await;
            }
            if !defer_sweep {
                self.inner.lock().unwrap().last_seeded_token = String::new();
            }
            return Ok(());
        }

        if t_count > 1 || has_dot_domain_t || fs_count > 1 || has_dot_domain_fs {
            // Pass the newest host-only (or latest RFC 6265 §5.4) `_t` as preferred so mobile hosts
            // never keep an older `.linux.do` duplicate over a freshly rotated Host-Only `_t`.
            let preferred_t = Self::select_preferred_t_from_cookies(&current);
            self.sweep_auth_cookies(false, preferred_t.as_deref()).await;
            current = native_call("cookies", json!({}), 10).await?;
            let snap = inspect_auth(&current);
            browser_has_cf = snap.0;
            fs_count = snap.3;
        }

        let cookies_arr = current.get("cookies").and_then(|c| c.as_array());
        let browser_token = Self::select_preferred_t_from_cookies(&current);

        let browser_has_rt = cookies_arr
            .map(|arr| {
                arr.iter().any(|item| {
                    Self::is_forum_root_cookie_domain(item)
                        && item.get("name").and_then(|n| n.as_str()) == Some("_rt")
                        && !item.get("value").and_then(|v| v.as_str()).unwrap_or("").is_empty()
                })
            })
            .unwrap_or(false);
        self.inner.lock().unwrap().has_browser_rt_cookie = browser_has_rt;

        // Preserve WebKit/WebView2's live rotated `_t` when present; otherwise reliably restore `_t` from persisted session!
        if let Some(bt) = browser_token {
            {
                let mut rt = self.inner.lock().unwrap();
                rt.last_seeded_token = bt.clone();
                if let Some(ref persisted_t) = app_token {
                    if persisted_t != &bt {
                        let gen = self.session_generation.load(Ordering::Acquire);
                        rt.fallback_t_token = Some((gen, persisted_t.clone()));
                    }
                }
            }
            if app_token.as_deref() != Some(bt.as_str()) || browser_has_cf {
                let _ = self
                    .sync_cookies_from_webkit_inner(false, false, None, true, true, None)
                    .await;
            }
            return Ok(());
        }

        let to_set = Self::account_cookies_to_restore(&saved_map, fs_count > 0);
        if !to_set.is_empty() {
            native_call("setCookies", json!({ "cookies": to_set }), 10).await?;
            if verify_browser_store && app_token.is_some() {
                for _ in 0..2 {
                    if Self::browser_session_token()
                        .await
                        .is_some_and(|opt| opt.is_some_and(|v| !v.is_empty()))
                    {
                        break;
                    }
                    tokio::time::sleep(Duration::from_millis(100)).await;
                }
            }
        }
        self.inner.lock().unwrap().last_seeded_token = app_token.unwrap_or_default();
        Ok(())
    }


    pub(super) async fn log_reply_session(&self, app: &CoreHostHandle, generation: u64) -> Option<bool> {
        let (baseline, has_host_api_key) = {
            let rt = self.inner.lock().unwrap();
            (rt.last_user_window.clone(), rt.host_user_api_key.is_some())
        };
        let Some(baseline) = baseline.filter(|s| s.generation == generation) else {
            emit_diag(app, "INFO", "AUTH", "ReplySession", "回复即将发送，本账号还没有验证窗口记录", None);
            let has_t = Self::browser_session_token().await.map(|tokens| tokens.is_some());
            if has_t == Some(false) && has_host_api_key {
                return Some(true);
            }
            return has_t;
        };
        let marker = native_call("evaluate", json!({"isolated":true,
            "script":"(() => {try { return sessionStorage.getItem('__lindoUserWindow'); } catch (_) { return null; }})()"}), 4).await;
        let tab = match marker {
            Ok(Value::String(id)) if id == baseline.window => "same",
            Ok(Value::String(_)) => "different",
            _ => "unknown",
        };
        let current = native_call("cookies", json!({}), 5).await.ok().and_then(|v| reply_cookie_digests(&v));
        let state = |name: &str| match (&baseline.cookies, &current) {
            (Some(before), Some(after)) => match (before.get(name), after.get(name)) {
                (Some(a), Some(b)) if a == b => "same",
                (Some(_), Some(_)) => "changed",
                (Some(_), None) => "missing",
                (None, Some(_)) => "appeared",
                (None, None) => "absent",
            },
            _ => "unknown",
        };
        emit_diag(app, "INFO", "AUTH", "ReplySession", "回复发送前的浏览器会话",
            Some(&format!("window={} tab={tab} accountGen={generation} _t={} _forum_session={} _rt={} cf_clearance={}",
            baseline.window, state("_t"), state("_forum_session"), state("_rt"), state("cf_clearance"))));
        current.as_ref().map(|cookies| cookies.contains_key("_t") || has_host_api_key)
    }

    pub(super) fn upsert_saved_account(
        st: &mut PersistedState,
        profile: UserProfile,
        cookies: String,
        needs_login: bool,
    ) {
        if profile.username.is_empty() || profile.username == "linuxdo_user" {
            return;
        }
        let cookies = crate::legacy::account_cookie_snapshot(&cookies);
        if let Some(existing) = st
            .saved_accounts
            .iter_mut()
            .find(|a| a.profile.username.eq_ignore_ascii_case(&profile.username))
        {
            existing.profile = profile;
            if !cookies.is_empty() || needs_login {
                existing.cookies = cookies;
            }
            existing.needs_login = needs_login;
        } else {
            st.saved_accounts.push(SavedAccountEntry {
                profile,
                cookies,
                needs_login,
                unread_notifications: 0,
                read_floors: HashMap::new(),
                drafts: HashMap::new(),
                pinned_topics: Vec::new(),
            });
        }
    }

    /// Synchronize host-managed session identity, cookies, and optional `User-Api-Key` credentials
    /// (used by Android `UserApiKeyAuthManager` and HarmonyOS `SessionStore`) into `BridgeEngine`
    /// without overwriting desktop `state.json`.
    pub fn sync_host_session_auth(&self, payload: HostSessionAuthSync) -> u64 {
        let now_mono = self.monotonic_ms();
        let payload_scope = payload.scope.clone();
        let (next_gen, should_clear_cache, auth_identity_or_token_changed, session_switched_or_logged_out, hydrated_cf) = {
            let mut st = self.state.lock().unwrap();
            let prev_user = st.current_user.as_ref().map(|u| u.username.to_ascii_lowercase());
            let prev_t = Self::parse_cookie_map(&st.raw_cookies).remove("_t");
            let next_user = payload
                .username
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let effective_logged_in = payload.is_logged_in;
            let user_changed = prev_user.as_deref()
                != if effective_logged_in {
                    next_user.as_deref().map(|s| s.to_ascii_lowercase())
                } else {
                    None
                }
                .as_deref();
            let raw_cookies_non_empty = payload
                .raw_cookies
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty());
            if let Some(raw) = raw_cookies_non_empty {
                st.raw_cookies = raw.to_string();
            } else if !effective_logged_in && !st.raw_cookies.is_empty() {
                // Preserve non-auth cookies (especially `cf_clearance`) across logout even when
                // the host omits `rawCookies` or sends an empty string.
                let kept: Vec<String> = st
                    .raw_cookies
                    .split(';')
                    .filter_map(|part| {
                        let trimmed = part.trim();
                        let (k, _) = trimmed.split_once('=')?;
                        let name = k.trim();
                        if matches!(name, "_t" | "_forum_session" | "authentication_data" | "_rt") {
                            None
                        } else {
                            Some(trimmed.to_string())
                        }
                    })
                    .collect();
                st.raw_cookies = kept.join("; ");
            } else if let Some(raw) = payload.raw_cookies {
                st.raw_cookies = raw;
            }
            let next_t = Self::parse_cookie_map(&st.raw_cookies).remove("_t");
            let has_api_key_in_payload = payload
                .user_api_key
                .as_deref()
                .map(str::trim)
                .is_some_and(|s| !s.is_empty());
            if effective_logged_in {
                if let Some(uname) = next_user {
                    let uid = payload.user_id.unwrap_or(0);
                    if st.current_user.as_ref().map(|u| u.username.as_str()) != Some(uname.as_str()) {
                        st.current_user = Some(UserProfile {
                            user_id: uid,
                            username: uname,
                            display_name: String::new(),
                            avatar_template: String::new(),
                            animated_avatar: None,
                            trust_level: 1,
                            user_title: None,
                            can_use_templates: None,
                            admin: false,
                            moderator: false,
                        });
                    } else if uid > 0 {
                        if let Some(cur) = st.current_user.as_mut() {
                            cur.user_id = uid;
                        }
                    }
                } else if !has_api_key_in_payload
                    && next_t.as_deref().is_some_and(|t| !t.trim().is_empty())
                {
                    // Cookie-based web login completed before `/session/current.json` resolves username
                    // (e.g. HarmonyOS web modal login): keep `current_user = Some(placeholder)` so
                    // `is_logged_in` stays true and `seed_session_verified` never sweeps the new `_t`.
                    st.current_user = Some(UserProfile {
                        user_id: 0,
                        username: String::new(),
                        display_name: String::new(),
                        avatar_template: String::new(),
                        animated_avatar: None,
                        trust_level: 1,
                        user_title: None,
                        can_use_templates: None,
                        admin: false,
                        moderator: false,
                    });
                } else {
                    // Logged in via User-Api-Key or mid-account-switch before profile fetch:
                    // clear any stale previous user profile instead of retaining the old account.
                    st.current_user = None;
                }
            } else {
                st.current_user = None;
            }
            let token_changed = prev_t != next_t;
            let hydrated_cf: Option<(String, u64)> = payload
                .cf_clearance_updated_at_ms
                .filter(|&ts| ts > 0)
                .and_then(|ts| {
                    let cf = Self::parse_cookie_map(&st.raw_cookies).remove("cf_clearance")?;
                    if cf.trim().is_empty() {
                        None
                    } else {
                        st.cf_clearance_updated_at_ms = ts;
                        Some((cf, ts))
                    }
                });
            let same_token_profile_hydration = prev_user.as_deref() == Some("")
                && effective_logged_in
                && st.current_user.as_ref().is_some_and(|u| !u.username.is_empty())
                && prev_t.is_some()
                && prev_t == next_t;
            // D1 (Round 13): Keep Rust `session_generation` strictly monotonically increasing,
            // while allowing `host_session_generation` to self-heal when the host explicitly resets
            // its epoch (`g == 0` after bridge recreation) or transitions identity/logout to a lower
            // generation (`host_epoch_reset`), bumping Rust `session_generation` to prevent ABA.
            let prev_host_gen = st.host_session_generation;
            let host_epoch_reset = payload.session_generation.is_some_and(|g| {
                prev_host_gen.is_some_and(|prev| {
                    g < prev
                        && (g == 0
                            || (user_changed && !same_token_profile_hydration)
                            || (prev_t.is_some() && !effective_logged_in))
                })
            });
            let host_gen_advanced = payload
                .session_generation
                .is_some_and(|g| prev_host_gen.is_some_and(|prev| g > prev));
            if let Some(g) = payload.session_generation {
                st.host_session_generation = Some(match prev_host_gen {
                    Some(prev) if g < prev && !host_epoch_reset => prev,
                    _ => g,
                });
            }
            let gen = if (user_changed && !same_token_profile_hydration)
                || (prev_t.is_some() && !effective_logged_in)
                || host_gen_advanced
                || host_epoch_reset
            {
                self.session_generation.fetch_add(1, Ordering::AcqRel) + 1
            } else {
                self.session_generation.load(Ordering::Acquire)
            };
            let session_switched_or_logged_out =
                (user_changed && !same_token_profile_hydration)
                    || (prev_t.is_some() && !effective_logged_in);
            (
                gen,
                (user_changed && !same_token_profile_hydration) || !effective_logged_in,
                (user_changed && !same_token_profile_hydration) || token_changed || !effective_logged_in,
                session_switched_or_logged_out,
                hydrated_cf,
            )
        };
        if let Some((cf_val, saved_ts)) = hydrated_cf {
            let mut auth = self.cf_authority.lock().unwrap();
            let prev_incumbent = auth.incumbent.clone();
            auth.hydrate_persisted(&cf_val, saved_ts, now_epoch_ms());
            if prev_incumbent.as_deref() != auth.incumbent.as_deref() {
                self.inner.lock().unwrap().last_near_expiry_refresh_at = None;
            }
        }
        if should_clear_cache {
            self.draft_seq_watermarks
                .lock()
                .unwrap()
                .retain(|(gen, _, _), _| *gen == next_gen);
        }
        {
            let mut rt = self.inner.lock().unwrap();
            rt.defer_browser_t_sweep = payload.defer_browser_t_sweep;
            if auth_identity_or_token_changed {
                rt.last_seeded_token = "__unseeded__".to_string();
                rt.fallback_t_token = None;
                rt.pending_verified_csrf = None;
            }
            rt.host_user_api_key = if payload.is_logged_in {
                payload
                    .user_api_key
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(|k| {
                        let cid = payload
                            .user_api_client_id
                            .as_deref()
                            .map(str::trim)
                            .unwrap_or_default()
                            .to_string();
                        (k.to_string(), cid)
                    })
            } else {
                None
            };
            if payload.is_logged_in {
                rt.session_auth.note_login_committed(now_mono);
            } else {
                rt.session_auth = crate::domains::session_auth::SessionAuthStateMachine::default();
            }
        }
        if session_switched_or_logged_out {
            self.reset_all_reading_sync_on_session_change(
                global_core_host(),
                payload_scope.as_deref(),
            );
        }
        next_gen
    }


    pub(super) async fn probe_current_session_logged_in(&self) -> Option<bool> {
        if self.inner.lock().unwrap().verifying {
            return None;
        }
        let script = r#"(async () => {
            if (location.origin !== 'https://linux.do') return { originLost: true };
            try {
                const r = await fetch('/session/current.json', {
                    method: 'GET',
                    credentials: 'include',
                    cache: 'no-store',
                    referrer: 'https://linux.do/',
                    headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'X-Requested-With': 'XMLHttpRequest', 'Discourse-Background': 'true' },
                    signal: AbortSignal.timeout(8000)
                });
                return {
                    status: r.status,
                    body: await r.text(),
                    challenge: r.headers.get('cf-mitigated') || '',
                    contentType: r.headers.get('content-type') || ''
                };
            } catch (_) {
                return { netErr: true };
            }
        })()"#;
        let val = {
            let _nav = self.nav_lock.read().await;
            native_call("evaluate", json!({ "script": script }), 12)
                .await
                .ok()?
        };
        if val.get("originLost").and_then(|b| b.as_bool()) == Some(true)
            || val.get("netErr").and_then(|b| b.as_bool()) == Some(true)
        {
            return None;
        }
        let st = val.get("status").and_then(|v| v.as_u64())? as u16;
        let body = val.get("body").and_then(|v| v.as_str()).unwrap_or("");
        let cf = val.get("challenge").and_then(|v| v.as_str()).unwrap_or("");
        let ct = val.get("contentType").and_then(|v| v.as_str()).unwrap_or("");
        if Self::is_cf_challenge_response(st, cf, ct, body) || st >= 500 || st == 429 {
            return None;
        }
        let logged_in = (200..300).contains(&st)
            && serde_json::from_str::<Value>(body)
                .ok()
                .and_then(|v| {
                    v.get("current_user")?
                        .get("username")?
                        .as_str()
                        .map(|s| !s.is_empty())
                })
                .unwrap_or(false);
        Some(logged_in)
    }

    // A saved account is not a fresh browser login. Never persist or reuse proof
    // after a credential change. Passive expiry checks deliberately ignore this.
    pub(super) fn browser_login_key(&self) -> Option<[u8; 32]> {
        let generation = self.session_generation.load(Ordering::Acquire);
        let (name, token) = self.passive_identity(generation, self.nav_nonce_seq.load(Ordering::Acquire))?;
        let token = token.filter(|t| !t.is_empty())?;
        Some(Self::identity_digest(generation, 0, name, token))
    }

    pub(super) fn note_browser_login(&self, now: Instant) {
        let proof = self.browser_login_key().map(|key| (key, now));
        self.inner.lock().unwrap().browser_login_proof = proof;
    }

    pub fn recent_browser_login_ms(&self, now: Instant) -> u64 {
        let Some((key, at)) = self.inner.lock().unwrap().browser_login_proof else { return 0 };
        if self.browser_login_key() != Some(key) { return 0; }
        Duration::from_secs(8).saturating_sub(now.saturating_duration_since(at)).as_millis() as u64
    }

    pub(super) fn session_recovery_key(&self, generation: u64, navigation: u64) -> Option<[u8; 32]> {
        let (account, token) = self.passive_identity(generation, navigation)?;
        Some(Self::identity_digest(generation, navigation, account, token.unwrap_or_default()))
    }

    pub(super) fn identity_digest(generation: u64, navigation: u64, account: String, token: String) -> [u8; 32] {
        use sha2::{Digest, Sha256};
        let mut digest = Sha256::new();
        digest.update(generation.to_be_bytes());
        digest.update(navigation.to_be_bytes());
        digest.update(Sha256::digest(account));
        digest.update(token);
        digest.finalize().into()
    }

    // Share the entire seed/probe/confirm sequence, not just the cookie write.
    // Only overlapping callers may use a positive result to replay their own read.
    pub(super) async fn shared_session_recovery(
        &self, generation: u64, navigation: u64, background: bool,
        check: impl std::future::Future<Output = bool>,
    ) -> bool {
        const BACKGROUND_QUIET: Duration = Duration::from_secs(8);
        let started = Instant::now();
        let Some(key) = self.session_recovery_key(generation, navigation) else { return false };
        let mut last = self.session_recovery.lock().await;
        let still_current = || self.session_recovery_key(generation, navigation) == Some(key)
            && !self.inner.lock().unwrap().verifying;
        if !still_current() { return false; }
        if let Some(result) = last.as_ref().filter(|r| r.key == key) {
            if result.finished >= started { return result.recovered; }
            if background && !result.recovered && result.finished.elapsed() < BACKGROUND_QUIET {
                return false;
            }
        }
        let recovered = check.await;
        if !still_current() { return false; }
        *last = Some(SessionRecoveryResult { key, finished: Instant::now(), recovered });
        recovered
    }

    pub(super) async fn recover_session_for_replay(&self) -> bool {
        if self.inner.lock().unwrap().verifying {
            return false;
        }
        if self.state.lock().unwrap().current_user.is_none() {
            return false;
        }
        // Atomically verify/re-seed `_t` into WKHTTPCookieStore (serialized by `cookie_lock` + XPC read-back barrier)
        let _ = self.seed_session_verified(true).await;
        match self.probe_current_session_logged_in().await {
            Some(true) => {
                let _ = native_call(
                    "evaluate",
                    json!({ "script": "(() => { window.__lindoCsrf = null; window.__lindoIgnoreDomCsrf = true; return true; })()" }),
                    4,
                )
                .await;
                true
            }
            Some(false) => {
                // Allow newly-seeded WKHTTPCookieStore cookie a brief 220ms propagation window to Networking XPC and re-check once
                tokio::time::sleep(Duration::from_millis(220)).await;
                if self.probe_current_session_logged_in().await == Some(true) {
                    let _ = native_call(
                        "evaluate",
                        json!({ "script": "(() => { window.__lindoCsrf = null; window.__lindoIgnoreDomCsrf = true; return true; })()" }),
                        4,
                    )
                    .await;
                    true
                } else {
                    false
                }
            }
            None => false,
        }
    }

    pub(super) fn should_emit_relogin_hint_for_session_denial(browser_tokens: Option<&[Vec<u8>]>) -> bool {
        browser_tokens.is_some_and(|tokens| !tokens.is_empty())
    }

    pub(super) fn login_hint_update_from_probe_evidence(
        expected_username: &str,
        browser_tokens: Option<&[Vec<u8>]>,
        evidence: &Value,
    ) -> Option<bool> {
        if !Self::should_emit_relogin_hint_for_session_denial(browser_tokens) {
            return None;
        }
        if evidence["authenticated"] == true {
            let matches_user = evidence
                .get("username")
                .and_then(|u| u.as_str())
                .map(|u| u.eq_ignore_ascii_case(expected_username))
                .unwrap_or(true);
            if matches_user {
                return Some(false);
            }
        }
        if evidence["sessionGuest"] == true && evidence["pageGuest"] != true {
            return Some(true);
        }
        None
    }

    pub(super) fn session_login_hint(response: &Value, username: &str) -> Option<bool> {
        if response["redirected"].as_bool() != Some(false)
            || response["challenge"].as_str().is_some_and(|value| !value.is_empty()) {
            return None;
        }
        let body = response["body"].as_str()?;
        let mime = response["contentType"].as_str()?.split(';').next()?.trim().to_ascii_lowercase();
        match response["status"].as_u64()? {
            404 if body.is_empty() && matches!(mime.as_str(), "text/plain" | "application/json") => Some(true),
            200 if mime == "application/json" => {
                let session: Value = serde_json::from_str(body).ok()?;
                let user = session.get("current_user")?;
                if user.is_null() {
                    Some(true)
                } else if user["username"].as_str()?.eq_ignore_ascii_case(username) {
                    Some(false)
                } else {
                    None
                }
            }
            _ => None,
        }
    }

    pub(super) fn passive_identity(&self, generation: u64, navigation: u64) -> Option<(String, Option<String>)> {
        let st = self.state.lock().unwrap();
        if st.account_change_pending || self.session_generation.load(Ordering::Acquire) != generation ||
            self.nav_nonce_seq.load(Ordering::Acquire) != navigation {
            return None;
        }
        Some((st.current_user.as_ref()?.username.clone(), Self::parse_cookie_map(&st.raw_cookies).remove("_t")))
    }

    pub(super) async fn browser_session_token() -> Option<Option<Vec<Vec<u8>>>> {
        let cookies = native_call("cookies", json!({}), 5).await.ok()?;
        Some(reply_cookie_digests(&cookies)?.remove("_t"))
    }

    pub(super) fn can_confirm_official_session_expiry(
        browser_token_digests: Option<&[Vec<u8>]>,
        session_guest: bool,
        page_guest: Option<bool>,
    ) -> bool {
        let Some(digests) = browser_token_digests else {
            return false;
        };
        if digests.is_empty() {
            return false;
        }
        session_guest && page_guest == Some(true)
    }

    pub(super) fn classify_session_probe_outcome(
        browser_token_digests: Option<&[Vec<u8>]>,
        required_digest: Option<&[u8]>,
        evidence: &Value,
    ) -> SessionProbeOutcome {
        let Some(digests) = browser_token_digests.filter(|d| !d.is_empty()) else {
            return SessionProbeOutcome::Unknown("missing_browser_t");
        };
        if let Some(req) = required_digest {
            if !digests.iter().any(|d| d.as_slice() == req) {
                return SessionProbeOutcome::Unknown("fallback_token_digest_mismatch");
            }
        }
        if evidence["authenticated"].as_bool() == Some(true) {
            if let Some(username) = evidence["username"]
                .as_str()
                .map(str::trim)
                .filter(|s| !s.is_empty())
            {
                return SessionProbeOutcome::Authenticated {
                    username: username.to_string(),
                    user_id: evidence["userId"].as_i64(),
                };
            }
        }
        let session_guest = evidence["sessionGuest"].as_bool() == Some(true);
        let page_guest = evidence["pageGuest"].as_bool();
        if Self::can_confirm_official_session_expiry(Some(digests), session_guest, page_guest) {
            return SessionProbeOutcome::ConfirmedGuest;
        }
        match evidence["status"].as_u64() {
            None => SessionProbeOutcome::Unknown("probe_network_or_timeout"),
            Some(429) => SessionProbeOutcome::Unknown("probe_rate_limited_429"),
            Some(403) => SessionProbeOutcome::Unknown("probe_challenge_or_403"),
            Some(s) if s >= 500 => SessionProbeOutcome::Unknown("probe_server_error_5xx"),
            Some(_) => SessionProbeOutcome::Unknown("probe_inconclusive"),
        }
    }

    pub(super) fn evaluate_fallback_rescue(
        expected_username: &str,
        outcome: SessionProbeOutcome,
        generation_matches: bool,
        sync_ok: bool,
    ) -> FallbackRescueDecision {
        if !generation_matches {
            return FallbackRescueDecision::PreserveAndBackoff("session_generation_changed");
        }
        match outcome {
            SessionProbeOutcome::Authenticated { username, .. } => {
                if !username.eq_ignore_ascii_case(expected_username) {
                    return FallbackRescueDecision::PreserveAndBackoff("authenticated_username_mismatch");
                }
                if !sync_ok {
                    return FallbackRescueDecision::PreserveAndBackoff("cookie_persistence_sync_failed");
                }
                FallbackRescueDecision::Recovered { username }
            }
            SessionProbeOutcome::ConfirmedGuest => FallbackRescueDecision::ConfirmedGuest,
            SessionProbeOutcome::Unknown(reason) => FallbackRescueDecision::PreserveAndBackoff(reason),
        }
    }

    pub(super) fn take_fallback_t_for_generation(&self, generation: u64) -> Option<String> {
        let mut rt = self.inner.lock().unwrap();
        match rt.fallback_t_token.take() {
            Some((gen, tok)) if gen == generation && !tok.is_empty() && tok != "demo_session_token" => Some(tok),
            _ => None,
        }
    }

    pub(super) fn emit_state_updated(&self, app: &CoreHostHandle, expired: bool) {
        let (is_authorized, username, expired_username, host_gen) = {
            let st = self.state.lock().unwrap();
            (
                st.current_user.is_some(),
                st.current_user.as_ref().map(|u| u.username.clone()),
                st.expired_username.clone(),
                st.host_session_generation,
            )
        };
        let rust_gen = self.session_generation.load(Ordering::Acquire);
        let _ = app.emit(
            "lindo://state-updated",
            json!({
                "isAuthorized": is_authorized,
                "username": username,
                "expired": expired,
                "expiredUsername": expired_username,
                "sessionGeneration": host_gen.unwrap_or(rust_gen),
                "rustSessionGeneration": rust_gen,
            }),
        );
    }

    pub(super) fn host_user_api_key_if_no_browser_t(&self, url: &str) -> Option<(String, String)> {
        if !url.starts_with("https://linux.do/") && !url.starts_with("https://www.linux.do/") {
            return None;
        }
        let has_browser_t = {
            let raw = self.state.lock().unwrap().raw_cookies.clone();
            Self::parse_cookie_map(&raw)
                .get("_t")
                .is_some_and(|v| !v.trim().is_empty())
        };
        if has_browser_t {
            return None;
        }
        self.inner.lock().unwrap().host_user_api_key.clone()
    }

    pub(super) async fn observe_guest_session(&self, app: &CoreHostHandle, generation: u64, navigation: u64, visible_page: bool) -> Option<ConfirmedGuestSession> {
        if self.host_user_api_key_if_no_browser_t("https://linux.do/").is_some() {
            // Pure User-Api-Key sessions intentionally operate without a browser `_t` cookie;
            // never treat missing browser `_t` or guest HTML documents as server-side session expiry.
            return None;
        }
        let identity = self.passive_identity(generation, navigation)?;
        let source = if visible_page { "site_window" } else { "background" };
        let key = self.session_recovery_key(generation, navigation)?;
        let Some(browser_token) = Self::browser_session_token().await?.filter(|v| !v.is_empty()) else {
            // Browser cookie store has NO `_t` at all — never mistake a client-side cookie miss for an official logout!
            emit_diag(
                app,
                "WARN",
                "AUTH",
                "SessionCheck",
                "浏览器 Cookie 存储缺少 _t，已拒绝误判掉登录并保留本机会话",
                Some(&format!("source={source} browserHasT=false")),
            );
            return None;
        };
        if !visible_page && !self.passive_probe_allowed() { return None; }
        let confirm = include_str!("../confirm-session-expiry.js");
        // Always pass `false` so confirm-session-expiry fetches BOTH a fresh `/session/current.json` AND a fresh `GET /`
        // document while `_t` is verified in the cookie store, never trusting a stale pre-seed Turnstile document.
        let script = format!("({confirm})({FORUM_DOCUMENT}, false)");
        let evidence = native_call("evaluate", json!({"isolated":true, "script":script}), 20).await.unwrap_or(Value::Null);
        let status = evidence["status"].as_u64().map(|code| code.to_string()).unwrap_or_else(|| "unknown".into());
        let session_guest = evidence["sessionGuest"].as_bool() == Some(true);
        let page_guest = evidence["pageGuest"].as_bool();
        if self.session_recovery_key(generation, navigation) != Some(key) { return None; }
        self.record_probe_outcome(app, key, &evidence);
        let page = match page_guest { Some(true) => "guest", Some(false) => "unconfirmed", None => "unchecked" };
        emit_diag(app, "INFO", "AUTH", "SessionCheck", "核对站点登录状态",
            Some(&format!("source={source} status={status} browserHasT=true sessionGuest={session_guest} page={page}")));
        if let Some(needed) = Self::login_hint_update_from_probe_evidence(&identity.0, Some(&browser_token), &evidence) {
            let _ = app.emit(
                "lindo://session-login-hint",
                json!({ "username": identity.0, "needed": needed }),
            );
        }
        if evidence["authenticated"].as_bool() == Some(true) {
            self.inner.lock().unwrap().session_auth.note_authenticated_evidence();
        }
        if !Self::can_confirm_official_session_expiry(Some(&browser_token), session_guest, page_guest) {
            return None;
        }
        {
            let account_change_pending = self.state.lock().unwrap().account_change_pending;
            let evidence_is_cf_challenge = evidence.get("fault").is_some_and(|f| {
                f["challenge"].as_str().is_some_and(|s| !s.is_empty())
                    || f["htmlChallenge"].as_bool() == Some(true)
            });
            let confirmed_guest_http_status = if page_guest == Some(true)
                && matches!(evidence["status"].as_u64(), Some(200 | 401 | 403 | 404))
            {
                200u16
            } else {
                evidence["status"].as_u64().unwrap_or(0) as u16
            };
            let mut rt = self.inner.lock().unwrap();
            let decision = rt.session_auth.evaluate_server_expiry_evidence(
                true,
                account_change_pending,
                !browser_token.is_empty(),
                confirmed_guest_http_status,
                evidence_is_cf_challenge,
                session_guest && page_guest == Some(true),
                self.monotonic_ms(),
            );
            if decision
                == crate::domains::session_auth::ServerSessionExpiryDecision::IgnoreNonAuthoritative
            {
                return None;
            }
        }

        // Before accepting official expiry, check if we have a distinct persisted fallback `_t`
        // (e.g. WebKit carried an older `_t` from another build while `tauri_state.json` had a valid `_t`).
        if let Some(fallback_t) = self.take_fallback_t_for_generation(generation) {
            use sha2::{Digest, Sha256};
            let fallback_digest = Sha256::digest(fallback_t.as_bytes()).to_vec();
            if !browser_token.iter().any(|d| d == &fallback_digest) {
                let to_set = vec![json!({ "name": "_t", "value": fallback_t })];
                if let Err(err) = native_call("setCookies", json!({ "cookies": to_set }), 10).await {
                    if self.session_generation.load(Ordering::Acquire) == generation {
                        self.inner.lock().unwrap().fallback_t_token = Some((generation, fallback_t));
                    }
                    emit_diag(
                        app,
                        "WARN",
                        "AUTH",
                        "SessionRecovery",
                        "备用 _t 写入浏览器失败，已归还备用凭据并保留本机会话",
                        Some(&format!("source={source} err={err}")),
                    );
                    return None;
                }
                tokio::time::sleep(Duration::from_millis(800)).await;
                let Some(fb_browser_token) = Self::browser_session_token().await?.filter(|v| !v.is_empty()) else {
                    emit_diag(
                        app,
                        "WARN",
                        "AUTH",
                        "SessionRecovery",
                        "备用 _t 写入后未在 Cookie 存储中读回，保留当前登录态并退避",
                        Some(&format!("source={source} reason=missing_browser_t")),
                    );
                    return None;
                };
                let fb_evidence = native_call("evaluate", json!({"isolated":true, "script":script}), 20).await.unwrap_or(Value::Null);
                if let Some(current) = self.session_recovery_key(generation, navigation) {
                    self.record_probe_outcome(app, current, &fb_evidence);
                }
                let fb_status = fb_evidence["status"].as_u64().map(|code| code.to_string()).unwrap_or_else(|| "unknown".into());
                let fb_outcome = Self::classify_session_probe_outcome(
                    Some(&fb_browser_token),
                    Some(&fallback_digest),
                    &fb_evidence,
                );
                let latest_identity = self.passive_identity(generation, navigation);
                let generation_matches = latest_identity
                    .as_ref()
                    .is_some_and(|(u, _)| u.eq_ignore_ascii_case(&identity.0));
                let sync_ok = if generation_matches
                    && matches!(
                        fb_outcome,
                        SessionProbeOutcome::Authenticated { ref username, .. }
                            if username.eq_ignore_ascii_case(&identity.0)
                    )
                {
                    matches!(self.sync_cookies_from_webkit_verified(true, false).await, Ok(true))
                } else {
                    false
                };
                let decision = Self::evaluate_fallback_rescue(
                    &identity.0,
                    fb_outcome,
                    generation_matches,
                    sync_ok,
                );
                emit_diag(
                    app,
                    "INFO",
                    "AUTH",
                    "SessionCheck",
                    "使用持久化备用 _t 复核站点登录状态",
                    Some(&format!("source={source} status={fb_status} decision={decision:?}")),
                );
                match decision {
                    FallbackRescueDecision::Recovered { username } => {
                        self.inner.lock().unwrap().session_auth.note_authenticated_evidence();
                        let _ = app.emit(
                            "lindo://session-login-hint",
                            json!({ "username": username, "needed": false }),
                        );
                        emit_diag(
                            app,
                            "INFO",
                            "AUTH",
                            "SessionRecovery",
                            "已通过持久化备用 _t 核验身份并同步恢复登录态，避免误掉登录",
                            Some(&format!("source={source} status={fb_status} user={username}")),
                        );
                        return None;
                    }
                    FallbackRescueDecision::PreserveAndBackoff(reason) => {
                        emit_diag(
                            app,
                            "WARN",
                            "AUTH",
                            "SessionRecovery",
                            "备用 _t 复核未确认身份或同步未完成，保留当前登录态并退避",
                            Some(&format!("source={source} status={fb_status} reason={reason}")),
                        );
                        return None;
                    }
                    FallbackRescueDecision::ConfirmedGuest => {
                        let Some(confirmed_identity) = latest_identity else {
                            return None;
                        };
                        return Some(ConfirmedGuestSession {
                            generation,
                            navigation,
                            identity: confirmed_identity,
                            browser_token: fb_browser_token,
                        });
                    }
                }
            }
        }

        Some(ConfirmedGuestSession { generation, navigation, identity, browser_token })
    }

    pub(super) fn passive_probe_allowed(&self) -> bool {
        let rt = self.inner.lock().unwrap();
        let now = Instant::now();
        !rt.verifying && rt.request_backoff_for(now, None).is_none() && rt.background_backoff(now).is_none()
    }

    pub(super) fn record_probe_outcome(&self, app: &CoreHostHandle, key: [u8; 32], evidence: &Value) {
        let now = Instant::now();
        let mut rt = self.inner.lock().unwrap();
        if evidence["sessionGuest"] == true && evidence["pageGuest"].is_null() {
            rt.uncertain_session = Some((key, now + Duration::from_secs(30)));
        } else if evidence["authenticated"] == true && rt.writes_paused(Some(key), now) {
            rt.uncertain_session = None;
        }
        if !rt.note_probe_fault(evidence, now) { return; }
        drop(rt);
        let fault = &evidence["fault"];
        let stage = if fault["stage"] == "home" { "home" } else { "session" };
        let status = fault["status"].as_u64().unwrap_or_default();
        if status == 429 { self.api_pacer.lock().unwrap().on_rate_limit(now); }
        let header = fault["challenge"].as_str().is_some_and(|v| v.eq_ignore_ascii_case("challenge"));
        let html = fault["htmlChallenge"] == true;
        let wait = server_wait_hint(fault, (now_epoch_ms() / 1000) as i64);
        emit_diag(app, "WARN", "AUTH", "SessionCheck", "会话检查遇到限制，暂停后台请求",
            Some(&format!("stage={stage} status={status} cfHeader={header} htmlChallenge={html} wait={wait:?}")));
    }

    pub(super) async fn confirm_passive_expiry(
        &self, app: &CoreHostHandle, generation: u64, navigation: u64, key: [u8; 32], restore: bool,
    ) {
        let current = || self.session_recovery_key(generation, navigation) == Some(key)
            && !self.inner.lock().unwrap().verifying;
        if !current() || !self.passive_probe_allowed() { return; }
        let needs_seed = restore
            || Self::browser_session_token()
                .await
                .is_none_or(|opt| opt.is_none_or(|v| v.is_empty()));
        if needs_seed {
            let saved_t_revoked = {
                let raw_cookies = self.state.lock().unwrap().raw_cookies.clone();
                let saved_t = Self::parse_cookie_map(&raw_cookies).remove("_t");
                saved_t.as_deref().is_some_and(|t| {
                    self.inner.lock().unwrap().session_auth.is_token_revoked(t)
                })
            };
            if !saved_t_revoked {
                // Preserve the browser cookie barrier while avoiding a replay of the background read.
                if self.seed_session_verified(true).await.is_err() || !current() { return; }
                // Match Android's confirmation interval, outside all locks.
                tokio::time::sleep(Duration::from_secs(1)).await;
                if !current() || !self.passive_probe_allowed() {
                    return;
                }
            }
        }
        let allow_expiry = self.inner.lock().unwrap().last_login_at
            .is_none_or(|t| t.elapsed() >= Duration::from_secs(20));
        if !allow_expiry && !restore { return; }
        let Some(guest) = self.observe_guest_session(app, generation, navigation, false).await else { return };
        if !allow_expiry || !current() { return; }
        // Give an interactive window priority. It checks its own guest document in the new navigation.
        let Ok(_verify) = self.verify_lock.try_lock() else { return };
        self.expire_confirmed_session(app, guest).await;
    }

    // Called with verify_lock held and without any navigation or account lock.
    pub(super) async fn expire_confirmed_session(&self, app: &CoreHostHandle, guest: ConfirmedGuestSession) {
        let _account = self.account_lock.write().await;
        let _nav = self.nav_lock.write().await;
        let _cookies = self.cookie_lock.lock().await;
        if self.passive_identity(guest.generation, guest.navigation).as_ref() != Some(&guest.identity) {
            return;
        }
        let Some(live_browser_token) = Self::browser_session_token().await else {
            return;
        };
        if !crate::domains::session_auth::SessionAuthStateMachine::should_commit_confirmed_expiry_digests(
            live_browser_token.as_deref(),
            &guest.browser_token,
        ) {
            return;
        }
        {
            let mut rt = self.inner.lock().unwrap();
            for digest in &guest.browser_token {
                rt.session_auth.note_token_revoked_digest(digest);
            }
            if let Some(saved_t) = Self::parse_cookie_map(&self.state.lock().unwrap().raw_cookies).remove("_t") {
                rt.session_auth.note_token_revoked(&saved_t);
            }
        }
        if let Err(error) = native_call("resetAccountBrowser", json!({}), 10).await {
            emit_diag(app, "ERROR", "AUTH", "SessionExpired", "关闭旧账号网页失败", Some(&error));
        }
        let _ = native_call("sweepAuthCookies", json!({"mode": "clear"}), 5).await;
        let _ = native_call(
            "evaluate",
            json!({ "script": "(() => { window.__lindoCsrf = null; window.__lindoCsrfPromise = null; window.__lindoIgnoreDomCsrf = true; return true; })()" }),
            3,
        )
        .await;
        let badge_epoch = {
            let mut st = self.state.lock().unwrap();
            let Some(profile) = st.current_user.clone() else { return };
            apply_logout_state(&mut st, false);
            st.expired_username = Some(profile.username.clone());
            Self::upsert_saved_account(&mut st, profile, String::new(), true);
            save_state(&st);
            Self::next_dock_badge_epoch()
        };
        let new_gen = self.session_generation.fetch_add(1, Ordering::SeqCst) + 1;
        self.draft_seq_watermarks
            .lock()
            .unwrap()
            .retain(|(gen, _, _), _| *gen == new_gen);
        self.verify_coord.lock().unwrap().reset_on_session_change();
        self.reset_all_reading_sync_on_session_change(Some(app), None);
        {
            let mut rt = self.inner.lock().unwrap();
            rt.last_seeded_token.clear();
            rt.fallback_t_token = None;
            rt.last_user_window = None;
            rt.cf_attention_notified = false;
            rt.last_challenge_url = None;
        }
        let _ = app.emit("lindo://cf-attention-needed", false);
        self.set_dock_badge_with_epoch(0, badge_epoch).await;
        let mode_pref = self.state.lock().unwrap().preferences.ech_routing_mode.clone();
        let ech_snap = crate::ech_desktop::refresh_status_snapshot(&mode_pref);
        let attr = crate::domains::session_auth::SessionAuthStateMachine::classify_session_expiry_attribution(
            &mode_pref,
            ech_snap.proxy_or_vpn_active,
            ech_snap.vpn_yielded,
            0,
            0,
            0,
        );
        let attr_detail = format!(
            "attribution={} mode={} proxyOrVpn={} vpnYielded={} recommendedMode={} ({})",
            attr.attribution,
            attr.ech_mode,
            attr.proxy_or_vpn_active,
            attr.vpn_yielded,
            attr.recommended_mode.as_deref().unwrap_or("none"),
            attr.summary
        );
        emit_diag(
            app,
            "INFO",
            "AUTH",
            "SessionExpired",
            "站点会话接口和论坛页面均确认游客身份，已切换至访客模式",
            Some(&attr_detail),
        );
        self.emit_state_updated(app, true);
    }


    #[cfg(test)]
    pub(super) fn extract_current_user(body: &str) -> Option<UserProfile> {
        let root: Value = serde_json::from_str(body).ok()?;
        Self::user_from_json(root.get("current_user")?)
    }

    pub(super) fn user_from_json(u: &Value) -> Option<UserProfile> {
        let username = u.get("username")?.as_str()?.trim().to_string();
        if username.is_empty() {
            return None;
        }
        Some(UserProfile {
            user_id: u.get("id").and_then(|v| v.as_i64()).unwrap_or(0),
            display_name: u
                .get("name")
                .and_then(|v| v.as_str())
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(&username)
                .to_string(),
            username,
            avatar_template: u
                .get("avatar_template")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            animated_avatar: u
                .get("animated_avatar")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(|s| s.to_string()),
            trust_level: u.get("trust_level").and_then(|v| v.as_i64()).unwrap_or(1) as i32,
            user_title: u
                .get("title")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(|s| s.to_string()),
            can_use_templates: u.get("can_use_templates").and_then(|v| v.as_bool()),
            admin: u.get("admin").and_then(|v| v.as_bool()).unwrap_or(false),
            moderator: u.get("moderator").and_then(|v| v.as_bool()).unwrap_or(false),
        })
    }

    pub(super) fn forum_account_cookies(store: &Value) -> Option<String> {
        let cookies = store.get("cookies")?.as_array()?;
        let find = |name: &str| cookies.iter().filter(|c| {
            c["name"] == name && c["path"] == "/" &&
                c["domain"].as_str().is_some_and(|d| d.trim_start_matches('.').eq_ignore_ascii_case("linux.do")) &&
                c["value"].as_str().is_some_and(|v| !v.is_empty())
        }).max_by_key(|c| c["hostOnly"].as_bool().unwrap_or(false))
            .and_then(|c| c["value"].as_str());
        let mut raw = format!("_t={}", find("_t")?);
        if let Some(session) = find("_forum_session") { raw.push_str(&format!("; _forum_session={session}")); }
        Some(raw)
    }

    // Keep this consistent with parseSessionUnreadCount. A missing count must
    // never inherit a badge from a different account.
    pub(super) fn login_unread(user: &Value) -> i32 {
        let count = |field: &str| user[field].as_u64().unwrap_or(0).min(i32::MAX as u64) as i32;
        count("all_unread_notifications_count")
            .max(count("unread_notifications").saturating_add(count("unread_high_priority_notifications")))
            .max(count("unread_private_messages"))
    }

    pub(super) async fn commit_browser_login(
        &self,
        app: &CoreHostHandle,
        profile: UserProfile,
        unread: i32,
    ) -> Result<Option<Value>, String> {
        let store = native_call("cookies", json!({}), 5).await?;
        let Some(cookies) = Self::forum_account_cookies(&store) else {
            return Ok(None);
        };
        self.commit_authenticated_user(app, profile, cookies, unread);
        Ok(Some(store))
    }

    pub(super) fn commit_authenticated_user(&self, app: &CoreHostHandle, profile: UserProfile, cookies: String, unread: i32) {
        let logged_username = profile.username.clone();
        self.session_generation.fetch_add(1, Ordering::SeqCst);
        self.verify_coord.lock().unwrap().reset_on_session_change();
        self.reset_all_reading_sync_on_session_change(Some(app), None);
        {
            let mut rt = self.inner.lock().unwrap();
            rt.last_seeded_token = Self::parse_cookie_map(&cookies).remove("_t").unwrap_or_default();
            rt.fallback_t_token = None;
            rt.last_login_at = Some(Instant::now());
            rt.session_auth.note_login_committed(self.monotonic_ms());
            rt.fg_challenge_until = None;
            rt.bg_challenge_until = None;
            rt.bootstrap_challenged = false;
            rt.pending_verified_csrf = None;
            rt.last_challenge_url = None;
        }
        let (total_badge, badge_epoch) = {
            let mut st = self.state.lock().unwrap();
            Self::apply_authenticated_session(&mut st, profile, cookies);
            st.unread_notifications = unread;
            snapshot_active_account_state(&mut st);
            save_state(&st);
            (Self::effective_badge_total(&st), Self::next_dock_badge_epoch())
        };
        spawn_async(async move {
            Self::apply_dock_badge_with_epoch(total_badge, badge_epoch).await;
        });
        self.note_browser_login(Instant::now());
        emit_diag(
            app,
            "INFO",
            "AUTH",
            "AuthSuccess",
            &format!("登录会话已就绪 · @{}", logged_username),
            None,
        );
    }

    pub async fn refresh_active_profile(&self, profile: UserProfile) -> Result<(), String> {
        let _account = self.account_lock.read().await;
        {
            let mut st = self.state.lock().unwrap();
            let same_user = match st.current_user.as_ref() {
                Some(active) if active.user_id > 0 && profile.user_id > 0 => active.user_id == profile.user_id,
                Some(active) => active.username.eq_ignore_ascii_case(&profile.username),
                None => Self::parse_cookie_map(&st.raw_cookies).get("_t").is_some_and(|t| !t.is_empty()),
            };
            if !same_user { return Err("账号会话已切换，资料更新已取消".into()); }
            st.current_user = Some(profile);
            st.expired_username = None;
            save_state(&st);
        }
        let _ = self.sync_cookies_from_webkit(false).await;
        Ok(())
    }

    pub(super) fn apply_authenticated_session(st: &mut PersistedState, profile: UserProfile, cookies: String) {
        let switched_account = st
            .current_user
            .as_ref()
            .map(|prev| !prev.username.eq_ignore_ascii_case(&profile.username))
            .unwrap_or(true);
        if switched_account {
            snapshot_active_account_state(st);
            if let Some(saved) = st
                .saved_accounts
                .iter()
                .find(|a| a.profile.username.eq_ignore_ascii_case(&profile.username))
                .cloned()
            {
                st.read_floors = saved.read_floors;
                st.drafts = saved.drafts;
                st.pinned_topics = normalize_pinned_topics(saved.pinned_topics);
            } else {
                st.read_floors.clear();
                st.drafts.clear();
                st.pinned_topics.clear();
            }
        }
        st.account_change_pending = false;
        st.raw_cookies = cookies.clone();
        st.current_user = Some(profile.clone());
        st.expired_username = None;
        Self::upsert_saved_account(st, profile, cookies, false);
    }


    pub(super) fn effective_badge_total(st: &PersistedState) -> i32 {
        let user_id = st.current_user.as_ref().map(|u| u.user_id);
        let chat = st
            .chat_badge
            .filter(|(id, _)| Some(*id) == user_id)
            .map_or(0, |(_, c)| c.max(0));
        st.unread_notifications.max(0).saturating_add(chat)
    }

    pub(super) async fn begin_account_change(&self) -> Result<String, String> {
        self.begin_account_change_at_path(&crate::legacy::tauri_state_path())
            .await
    }

    pub(super) async fn begin_account_change_at_path(
        &self,
        state_path: &std::path::Path,
    ) -> Result<String, String> {
        let previous = {
            let st = self.state.lock().unwrap();
            let mut candidate = st.clone();
            candidate.account_change_pending = true;
            crate::legacy::try_save_state_to_path(&candidate, state_path)?;
            st.current_user
                .as_ref()
                .map(|_| st.raw_cookies.clone())
                .unwrap_or_default()
        };
        {
            let mut st = self.state.lock().unwrap();
            st.account_change_pending = true;
        }
        if let Err(err) = native_call("resetAccountBrowser", json!({}), 10).await {
            let mut st = self.state.lock().unwrap();
            st.account_change_pending = false;
            let _ = crate::legacy::try_save_state_to_path(&st, state_path);
            return Err(err);
        }
        self.reset_all_reading_sync_on_session_change(None, None);
        Ok(previous)
    }

    // Rollback leaves the next ordinary request to load its forum document.
    pub(super) async fn restore_login_account(&self, raw: &str) -> Result<(), String> {
        self.restore_login_account_at_path(&crate::legacy::tauri_state_path(), raw)
            .await
    }

    pub(super) async fn restore_login_account_at_path(
        &self,
        state_path: &std::path::Path,
        raw: &str,
    ) -> Result<(), String> {
        {
            let mut rt = self.inner.lock().unwrap();
            rt.origin_ready = false;
            rt.last_seeded_token = "__unseeded__".into();
            rt.fallback_t_token = None;
            rt.pending_verified_csrf = None;
        }
        native_call("navigate", json!({"url":"about:blank"}), 10).await?;
        native_call("sweepAuthCookies", json!({"mode":"clear"}), 8).await?;
        let map = Self::parse_cookie_map(raw);
        let cookies = Self::account_cookies_to_restore(&map, false);
        if !cookies.is_empty() {
            native_call("setCookies", json!({"cookies":cookies}), 10).await?;
        }
        let mut st = self.state.lock().unwrap();
        st.account_change_pending = false;
        let _ = crate::legacy::try_save_state_to_path(&st, state_path);
        Ok(())
    }

    pub(super) async fn replace_account_cookies_locked(&self, raw_cookies: &str) -> Result<(), String> {
        let new_gen = self.session_generation.fetch_add(1, Ordering::SeqCst) + 1;
        self.draft_seq_watermarks
            .lock()
            .unwrap()
            .retain(|(gen, _, _), _| *gen == new_gen);
        self.verify_coord.lock().unwrap().reset_on_session_change();
        self.init_browser().await?;
        {
            let mut rt = self.inner.lock().unwrap();
            rt.origin_ready = false;
            rt.bootstrap_challenged = false;
            rt.has_browser_rt_cookie = false;
            rt.pending_verified_csrf = None;
            rt.last_seeded_token = "__unseeded__".to_string();
            rt.fallback_t_token = None;
        }

        native_call("navigate", json!({ "url": "about:blank" }), 10).await?;
        tokio::time::sleep(Duration::from_millis(120)).await;

        self.sweep_auth_cookies(true, None).await;

        let stored = native_call("cookies", json!({}), 10).await?;
        let cf_names = ["cf_clearance", "__cf_bm", "_cfuvid", "cf_chl_rc_i", "cf_chl_rc_ni"];
        if let Some(arr) = stored.get("cookies").and_then(|c| c.as_array()) {
            for item in arr {
                let name = item.get("name").and_then(|v| v.as_str()).unwrap_or("");
                let domain = item.get("domain").and_then(|v| v.as_str()).unwrap_or("linux.do");
                let path = item.get("path").and_then(|v| v.as_str()).unwrap_or("/");
                if !cf_names.contains(&name) {
                    let _ = native_call(
                        "deleteCookie",
                        json!({ "name": name, "domain": domain, "path": path }),
                        6,
                    )
                    .await;
                }
            }
        }

        let map = Self::parse_cookie_map(raw_cookies);
        let to_set = Self::account_cookies_to_restore(&map, false);
        let installed_t = map.get("_t").filter(|v| *v != "demo_session_token").cloned().unwrap_or_default();
        if !to_set.is_empty() {
            native_call("setCookies", json!({ "cookies": to_set }), 10).await?;
        }
        {
            let mut rt = self.inner.lock().unwrap();
            rt.last_seeded_token = installed_t;
        }
        let nav_nonce = self.next_nav_nonce();
        self.stamp_leaving_nonce(&nav_nonce).await;
        native_call("navigate", json!({ "url": "https://linux.do/about", "backgroundBootstrap": true }), 10).await?;
        let check_js = format!(
            "location.origin === 'https://linux.do' && window.__lindoLeavingNonce !== {} && document.readyState !== 'loading'",
            json!(nav_nonce)
        );
        let deadline = Instant::now() + Duration::from_secs(12);
        let mut settled_origin = false;
        while Instant::now() < deadline {
            let ok = native_call(
                "evaluate",
                json!({ "isolated": true, "script": check_js }),
                6,
            )
            .await
            .ok()
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
            if ok {
                self.inner.lock().unwrap().origin_ready = true;
                settled_origin = true;
                break;
            }
            tokio::time::sleep(Duration::from_millis(60)).await;
        }
        let finalize_switch_js = if settled_origin {
            format!(
                "(() => {{ window.__lindoCsrf = null; window.__lindoIgnoreDomCsrf = true; {neutralize} return true; }})()",
                neutralize = NEUTRALIZE_HIDDEN_BRIDGE_DOCUMENT_JS,
            )
        } else {
            "(() => { window.__lindoCsrf = null; window.__lindoIgnoreDomCsrf = true; return true; })()".to_string()
        };
        let _ = native_call("evaluate", json!({ "script": finalize_switch_js }), 4).await;
        if settled_origin {
            Self::park_hidden_bridge_frame().await;
        }
        Ok(())
    }

    pub fn clear_local_caches(&self) -> ClearLocalCachesResult {
        let (media_entries, media_bytes) = {
            let mut mc = self.media_cache.lock().unwrap();
            mc.clear()
        };
        let mut freed_bytes = media_bytes as u64;
        let mut cleared_entries = media_entries;

        fn dir_size_and_files(dir: &std::path::Path) -> (u64, usize) {
            let mut bytes = 0u64;
            let mut files = 0usize;
            if let Ok(rd) = std::fs::read_dir(dir) {
                for entry in rd.flatten() {
                    let p = entry.path();
                    if let Ok(meta) = entry.metadata() {
                        if meta.is_dir() {
                            let (sub_b, sub_f) = dir_size_and_files(&p);
                            bytes = bytes.saturating_add(sub_b);
                            files = files.saturating_add(sub_f);
                        } else if meta.is_file() {
                            bytes = bytes.saturating_add(meta.len());
                            files = files.saturating_add(1);
                        }
                    }
                }
            }
            (bytes, files)
        }

        // Safely clear ONLY disposable cache/update staging dirs; NEVER touch tauri_state.json or pending_rsa.json
        let home = lindo_home_dir();
        for sub in ["cache", "media_cache", "updates"] {
            let dir = home.join(sub);
            if dir.is_dir() {
                let (b, f) = dir_size_and_files(&dir);
                if std::fs::remove_dir_all(&dir).is_ok() {
                    freed_bytes = freed_bytes.saturating_add(b);
                    cleared_entries = cleared_entries.saturating_add(f);
                }
            }
        }
        ClearLocalCachesResult {
            freed_bytes,
            cleared_entries,
        }
    }

    pub async fn switch_saved_account(&self, app: &CoreHostHandle, username: &str) -> Result<bool, String> {
        self.switch_saved_account_at_path(app, username, &crate::legacy::tauri_state_path())
            .await
    }

    pub async fn switch_saved_account_at_path(
        &self,
        app: &CoreHostHandle,
        username: &str,
        state_path: &std::path::Path,
    ) -> Result<bool, String> {
        let _account = self.account_lock.write().await;
        let _navigation = self.nav_lock.write().await;
        let _cookies = self.cookie_lock.lock().await;
        let target = {
            let st = self.state.lock().unwrap();
            st.saved_accounts
                .iter()
                .find(|a| a.profile.username.eq_ignore_ascii_case(username))
                .cloned()
        };
        let Some(entry) = target else {
            return Ok(false);
        };
        if entry.needs_login || entry.cookies.is_empty() {
            return Ok(false);
        }
        let previous = self.begin_account_change_at_path(state_path).await?;
        if let Err(error) = self.replace_account_cookies_locked(&entry.cookies).await {
            let restore_res = self.restore_login_account_at_path(state_path, &previous).await;
            // R3-03: Always notify host of the bumped `session_generation` after rollback!
            let _ = app.emit("lindo://state-updated", ());
            restore_res?;
            return Err(error);
        }
        let (target_badge, badge_epoch) = {
            let mut candidate = self.state.lock().unwrap().clone();
            apply_switch_saved_account_state(&mut candidate, username);
            candidate.account_change_pending = false;
            if let Err(save_err) = crate::legacy::try_save_state_to_path(&candidate, state_path) {
                let _ = self.restore_login_account_at_path(state_path, &previous).await;
                let _ = app.emit("lindo://state-updated", ());
                return Err(format!("切换账号状态落盘失败: {save_err}"));
            }
            let badge = Self::effective_badge_total(&candidate);
            let mut st = self.state.lock().unwrap();
            *st = candidate;
            (badge, Self::next_dock_badge_epoch())
        };
        {
            let mut rt = self.inner.lock().unwrap();
            rt.last_login_at = Some(Instant::now());
            rt.session_auth.note_login_committed(self.monotonic_ms());
            rt.fg_challenge_until = None;
            rt.bg_challenge_until = None;
            rt.bootstrap_challenged = false;
            rt.last_challenge_url = None;
        }
        // R3-10: Update system app icon / dock badge immediately from target account's persisted count!
        self.set_dock_badge_with_epoch(target_badge, badge_epoch).await;
        let _ = app.emit("lindo://state-updated", ());
        Ok(true)
    }

    pub async fn logout(&self, app: &CoreHostHandle, remove_saved: bool) -> Result<(), String> {
        self.logout_at_path(app, remove_saved, &crate::legacy::tauri_state_path())
            .await
    }

    pub async fn logout_at_path(
        &self,
        app: &CoreHostHandle,
        remove_saved: bool,
        state_path: &std::path::Path,
    ) -> Result<(), String> {
        let _account = self.account_lock.write().await;
        let _navigation = self.nav_lock.write().await;
        let _cookies = self.cookie_lock.lock().await;
        let previous = self.begin_account_change_at_path(state_path).await?;
        if let Err(error) = self.replace_account_cookies_locked("").await {
            let restore_res = self.restore_login_account_at_path(state_path, &previous).await;
            let _ = app.emit("lindo://state-updated", ());
            restore_res?;
            return Err(error);
        }
        let badge_epoch = {
            let mut candidate = self.state.lock().unwrap().clone();
            apply_logout_state(&mut candidate, remove_saved);
            candidate.account_change_pending = false;
            if let Err(save_err) = crate::legacy::try_save_state_to_path(&candidate, state_path) {
                // R3-01 & R3-03: Never report logout success if disk still holds the old account!
                let _ = self.restore_login_account_at_path(state_path, &previous).await;
                let _ = app.emit("lindo://state-updated", ());
                return Err(format!("退出登录状态落盘失败: {save_err}"));
            }
            let mut st = self.state.lock().unwrap();
            *st = candidate;
            Self::next_dock_badge_epoch()
        };
        self.reset_all_reading_sync_on_session_change(Some(app), None);
        {
            let mut rt = self.inner.lock().unwrap();
            rt.session_auth.clear_login_settle();
            rt.last_challenge_url = None;
            rt.bootstrap_challenged = false;
            rt.fallback_t_token = None;
        }
        self.set_dock_badge_with_epoch(0, badge_epoch).await;
        let _ = app.emit("lindo://state-updated", ());
        Ok(())
    }

    pub async fn remove_saved_account(&self, app: &CoreHostHandle, username: &str) -> Result<(), String> {
        self.remove_saved_account_at_path(app, username, &crate::legacy::tauri_state_path())
            .await
    }

    pub async fn remove_saved_account_at_path(
        &self,
        app: &CoreHostHandle,
        username: &str,
        state_path: &std::path::Path,
    ) -> Result<(), String> {
        let _account = self.account_lock.write().await;
        {
            let mut st = self.state.lock().unwrap();
            let mut candidate = st.clone();
            candidate
                .saved_accounts
                .retain(|a| !a.profile.username.eq_ignore_ascii_case(username));
            crate::legacy::try_save_state_to_path(&candidate, state_path)?;
            *st = candidate;
        }
        let _ = app.emit("lindo://state-updated", ());
        Ok(())
    }

    pub async fn add_account_via_web(&self, app: &CoreHostHandle, is_dark: bool) -> Result<bool, String> {
        self.verify_or_login(app, true, is_dark, true).await
    }

    pub async fn import_manual_credential(
        &self,
        app: &CoreHostHandle,
        raw_input: &str,
        is_dark: bool,
    ) -> Result<bool, String> {
        let trimmed = raw_input.trim();
        if trimmed.is_empty() {
            return Err("请输入登录口令、授权回调链接、_t Cookie 或 cURL 命令".to_string());
        }
        let lower_trimmed = trimmed.to_ascii_lowercase();
        if is_qr_login_uri(trimmed)
            || lower_trimmed.starts_with("lindo://qr-login")
            || lower_trimmed.starts_with("lindo:///qr-login")
        {
            return self.redeem_qr_login_uri(app, trimmed, false).await;
        }
        if lower_trimmed.starts_with("discourse://auth_redirect")
            || lower_trimmed.starts_with("lindo://auth_redirect")
        {
            return self.handle_auth_redirect(app, trimmed).await;
        }

        // Extract cookie header from cURL (`-b '...'` / `-H 'cookie: ...'`), `Cookie: ...`, `_t=...`, or bare token
        let mut extracted_t = String::new();
        let mut extracted_fs = String::new();

        for seg in trimmed
            .replace('\n', " ")
            .replace('\r', " ")
            .split(&[';', '\'', '"'][..])
        {
            let s = seg.trim().trim_start_matches("Cookie:").trim_start_matches("cookie:").trim();
            if let Some(rest) = s.strip_prefix("_t=") {
                let clean = rest.split_whitespace().next().unwrap_or("").trim();
                if !clean.is_empty() {
                    extracted_t = clean.to_string();
                }
            } else if let Some(rest) = s.strip_prefix("_forum_session=") {
                let clean = rest.split_whitespace().next().unwrap_or("").trim();
                if !clean.is_empty() {
                    extracted_fs = clean.to_string();
                }
            }
        }

        if extracted_t.is_empty()
            && !trimmed.contains(' ')
            && !trimmed.contains('=')
            && trimmed.len() >= 16
        {
            extracted_t = trimmed.to_string();
        }

        if extracted_t.is_empty() {
            return Err("未检测到有效的 _t 登录会话 Cookie 或回调链接".to_string());
        }

        let mut cookie_str = format!("_t={extracted_t}");
        if !extracted_fs.is_empty() {
            cookie_str.push_str(&format!("; _forum_session={extracted_fs}"));
        }

        self.verify_internal(app, SiteWindow::ImportedAccount(&cookie_str), is_dark, false, None).await
    }

    pub async fn open_forum_web_panel(&self, url: &str, is_dark: bool, compact: bool) -> Result<(), String> {
        let _active_browser_op = self.enter_active_bridge_op();
        let canonical = Self::canonicalize_forum_url(url.trim());
        let generation = self.session_generation.load(Ordering::Acquire);
        let initialized = self.inner.lock().unwrap().initialized;
        if !initialized {
            self.init_browser().await?;
        }
        self.seed_session_verified(true).await?;
        // A queued click must not open a document after the account that requested it has gone.
        let _account = self.account_lock.try_read().map_err(|_| "账号正在切换，请稍后再打开网页")?;
        if generation != self.session_generation.load(Ordering::Acquire) {
            return Err("账号已变更，请重新打开网页".into());
        }
        native_call("openBrowser", json!({ "url": canonical.as_ref(), "dark": is_dark, "compact": compact }), 10).await?;
        Ok(())
    }

}
