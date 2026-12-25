// @contract
// Owned state:    none (operates on BridgeEngine.inner cookie authority & browser snapshots)
// Inputs/Events:  sync_cookies_from_webkit*, select_preferred_t_from_cookies
// Forbidden:      logging out user solely because browser _t cookie is absent
// Log tag:        [bridge.cookie_jar]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test auth_bdd

use super::*;

impl BridgeEngine {
    pub(super) fn parse_cookie_map(raw: &str) -> HashMap<String, String> {
        let mut out = HashMap::new();
        for seg in raw.split(';') {
            let trimmed = seg.trim();
            if let Some((k, v)) = trimmed.split_once('=') {
                let name = k.trim();
                let val = v.trim();
                if !name.is_empty() && !val.is_empty() {
                    out.insert(name.to_string(), val.to_string());
                }
            }
        }
        out
    }

    pub(super) fn account_cookies_to_restore(saved: &HashMap<String, String>, has_forum_session: bool) -> Vec<Value> {
        // Runtime cookies belong to the browser profile that received them.
        ["_t", "_forum_session"].into_iter()
            .filter(|name| *name != "_forum_session" || !has_forum_session)
            .filter_map(|name| {
                let value = saved.get(name)?;
                if value.is_empty() || value == "demo_session_token" {
                    return None;
                }
                Some(json!({ "name": name, "value": value }))
            })
            .collect()
    }


    pub async fn sync_cookies_from_webkit(&self, expect_auth: bool) -> Result<bool, String> {
        self.sync_cookies_from_webkit_verified(expect_auth, false)
            .await
    }

    pub async fn sync_cookies_from_webkit_verified(
        &self,
        expect_auth: bool,
        verified: bool,
    ) -> Result<bool, String> {
        Ok(self
            .sync_cookies_from_webkit_verified_with_snapshot(expect_auth, verified)
            .await?
            .0)
    }

    pub(super) async fn sync_cookies_from_webkit_verified_with_snapshot(
        &self,
        expect_auth: bool,
        verified: bool,
    ) -> Result<(bool, Value), String> {
        self.sync_cookies_from_webkit_verified_with_preferred(expect_auth, verified, None)
            .await
    }

    pub(super) async fn sync_cookies_from_webkit_verified_with_preferred(
        &self,
        expect_auth: bool,
        verified: bool,
        preferred_fresh_cf: Option<&str>,
    ) -> Result<(bool, Value), String> {
        self.sync_cookies_from_webkit_with_options(expect_auth, verified, preferred_fresh_cf, true)
            .await
    }

    pub(super) async fn sync_cookies_from_webkit_with_options(
        &self,
        expect_auth: bool,
        verified: bool,
        preferred_fresh_cf: Option<&str>,
        clear_challenged_on_win: bool,
    ) -> Result<(bool, Value), String> {
        self.sync_cookies_from_webkit_with_emit(
            expect_auth,
            verified,
            preferred_fresh_cf,
            clear_challenged_on_win,
            true,
        )
        .await
    }

    pub(super) async fn sync_cookies_from_webkit_with_emit(
        &self,
        expect_auth: bool,
        verified: bool,
        preferred_fresh_cf: Option<&str>,
        clear_challenged_on_win: bool,
        emit_persist_event: bool,
    ) -> Result<(bool, Value), String> {
        self.sync_cookies_from_webkit_with_emit_and_snap(
            expect_auth,
            verified,
            preferred_fresh_cf,
            clear_challenged_on_win,
            emit_persist_event,
            None,
        )
        .await
    }

    pub(super) async fn sync_cookies_from_webkit_with_emit_and_snap(
        &self,
        expect_auth: bool,
        verified: bool,
        preferred_fresh_cf: Option<&str>,
        clear_challenged_on_win: bool,
        emit_persist_event: bool,
        expected_snap: Option<SessionSyncSnapshot>,
    ) -> Result<(bool, Value), String> {
        let _cookie_guard = self.cookie_lock.lock().await;
        if self.state.lock().unwrap().account_change_pending {
            return Ok((false, Value::Null));
        }
        self.sync_cookies_from_webkit_inner(
            expect_auth,
            verified,
            preferred_fresh_cf,
            clear_challenged_on_win,
            emit_persist_event,
            expected_snap,
        )
        .await
    }

    pub(super) fn capture_session_sync_snapshot_locked(&self, st: &PersistedState) -> SessionSyncSnapshot {
        SessionSyncSnapshot {
            rust_gen: self.session_generation.load(Ordering::Acquire),
            host_gen: st.host_session_generation,
            is_logged_in: st.current_user.is_some(),
            username_lower: st
                .current_user
                .as_ref()
                .map(|u| u.username.to_ascii_lowercase()),
        }
    }

    pub(super) fn capture_session_sync_snapshot(&self) -> SessionSyncSnapshot {
        let st = self.state.lock().unwrap();
        self.capture_session_sync_snapshot_locked(&st)
    }

    pub(super) fn matches_session_sync_snapshot(&self, st: &PersistedState, snap: &SessionSyncSnapshot) -> bool {
        self.session_generation.load(Ordering::Acquire) == snap.rust_gen
            && st.host_session_generation == snap.host_gen
            && st.current_user.is_some() == snap.is_logged_in
            && st
                .current_user
                .as_ref()
                .map(|u| u.username.to_ascii_lowercase())
                == snap.username_lower
    }

    /// Reject sibling subdomain cookies (`connect.linux.do`, `credit.linux.do`, etc.) returned by
    /// macOS/iOS/Linux cookie stores so they never pollute forum `raw_cookies` or cause false `t_count > 1` sweeps.
    pub(super) fn is_forum_root_cookie_domain(item: &Value) -> bool {
        let Some(domain) = item.get("domain").and_then(|d| d.as_str()).map(str::trim) else {
            return true;
        };
        if domain.is_empty() {
            return true;
        }
        domain.trim_start_matches('.').eq_ignore_ascii_case("linux.do")
    }

    pub(super) fn select_preferred_t_from_cookies(val: &Value) -> Option<String> {
        let arr = val.get("cookies").and_then(|c| c.as_array())?;
        arr.iter()
            .rev()
            .find_map(|item| {
                if Self::is_forum_root_cookie_domain(item)
                    && item.get("name")?.as_str()? == "_t"
                    && item.get("hostOnly").and_then(|h| h.as_bool()) == Some(true)
                {
                    let v = item.get("value")?.as_str()?.trim();
                    if !v.is_empty() {
                        return Some(v.to_string());
                    }
                }
                None
            })
            .or_else(|| {
                arr.iter().rev().find_map(|item| {
                    if Self::is_forum_root_cookie_domain(item) && item.get("name")?.as_str()? == "_t" {
                        let v = item.get("value")?.as_str()?.trim();
                        if !v.is_empty() {
                            return Some(v.to_string());
                        }
                    }
                    None
                })
            })
    }

    pub(super) async fn sync_cookies_from_webkit_inner(
        &self,
        expect_auth: bool,
        verified: bool,
        preferred_fresh_cf: Option<&str>,
        clear_challenged_on_win: bool,
        emit_persist_event: bool,
        expected_snap: Option<SessionSyncSnapshot>,
    ) -> Result<(bool, Value), String> {
        // D2: Snapshot `(rust_gen, host_gen, is_logged_in, username_lower)` BEFORE awaiting IPC
        // (or inherit caller's snapshot from `settle`), and re-verify INSIDE `self.state.lock()`,
        // before emitting persist events, and before reseeding cookies.
        let entry_snap = expected_snap.unwrap_or_else(|| self.capture_session_sync_snapshot());
        let (has_current_user, persisted_t, account_change_pending) = {
            let st = self.state.lock().unwrap();
            if !self.matches_session_sync_snapshot(&st, &entry_snap) {
                return Ok((false, Value::Null));
            }
            (
                st.current_user.is_some(),
                Self::parse_cookie_map(&st.raw_cookies).remove("_t"),
                st.account_change_pending,
            )
        };
        let has_host_user_api_key = self.inner.lock().unwrap().host_user_api_key.is_some();
        let mut cookies_val = native_call("cookies", json!({}), 10).await?;
        let extract_t_entries = |val: &Value| -> Vec<(String, bool)> {
            val.get("cookies")
                .and_then(|c| c.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|i| {
                            if !Self::is_forum_root_cookie_domain(i)
                                || i.get("name").and_then(|n| n.as_str()) != Some("_t")
                            {
                                return None;
                            }
                            let v = i.get("value").and_then(|v| v.as_str()).unwrap_or("").trim();
                            if v.is_empty() {
                                return None;
                            }
                            let host_only = i.get("hostOnly").and_then(|h| h.as_bool()).unwrap_or(true);
                            Some((v.to_string(), host_only))
                        })
                        .collect()
                })
                .unwrap_or_default()
        };
        let mut t_entries = extract_t_entries(&cookies_val);
        let mut t_decision =
            crate::domains::session_auth::SessionAuthStateMachine::evaluate_cookie_jar_t_sync(
                persisted_t.as_deref(),
                &t_entries,
                has_current_user,
                expect_auth,
                account_change_pending,
            );
        // Always retry once after 160ms when a cookie-authenticated user's `_t` is transiently absent
        // from `getAllCookies` (avoids clobbering a live rotated `_t` during WebKit XPC churn!).
        // Skip the 160ms sleep when operating in pure `User-Api-Key` mode with no persisted `_t`.
        let pure_api_key_without_t = persisted_t.is_none() && has_host_user_api_key;
        if !account_change_pending
            && !pure_api_key_without_t
            && matches!(
                t_decision,
                crate::domains::session_auth::SessionTokenSyncDecision::PreservePersistedToken
            )
        {
            tokio::time::sleep(Duration::from_millis(160)).await;
            cookies_val = native_call("cookies", json!({}), 10).await?;
            t_entries = extract_t_entries(&cookies_val);
            t_decision =
                crate::domains::session_auth::SessionAuthStateMachine::evaluate_cookie_jar_t_sync(
                    persisted_t.as_deref(),
                    &t_entries,
                    has_current_user,
                    expect_auth,
                    account_change_pending,
                );
        }
        // Only sweep Discourse `_t` if duplicates or legacy `.linux.do` domain variants actually exist.
        // Always pass the winning newest `_t` as `preferred` so mobile CookieManager never keeps an old `.linux.do` entry.
        if matches!(
            t_decision,
            crate::domains::session_auth::SessionTokenSyncDecision::SweepDuplicatesAndReRead
        ) {
            let preferred_t = Self::select_preferred_t_from_cookies(&cookies_val);
            self.sweep_auth_cookies(false, preferred_t.as_deref()).await;
            cookies_val = native_call("cookies", json!({}), 10).await?;
        }

        let allowed = ["_t", "_forum_session", "cf_clearance", "__cf_bm", "_cfuvid"];
        let mut deduped: HashMap<String, (String, bool)> = HashMap::new();
        let mut cf_candidates: Vec<(String, bool)> = Vec::new();
        let mut found_rt = false;

        if let Some(arr) = cookies_val.get("cookies").and_then(|c| c.as_array()) {
            for item in arr {
                if !Self::is_forum_root_cookie_domain(item) {
                    continue;
                }
                let Some(name) = item.get("name").and_then(|n| n.as_str()) else { continue };
                let Some(value) = item.get("value").and_then(|v| v.as_str()) else { continue };
                if value.is_empty() {
                    continue;
                }
                if name == "_rt" {
                    found_rt = true;
                    continue;
                }
                if !allowed.contains(&name) {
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
                    // Discourse _t / _forum_session prefer host_only=true; Cloudflare __cf_bm / _cfuvid prefer host_only=false (.linux.do)!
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

        let now_ms = now_epoch_ms();
        let mut missing_t_to_reseed: Vec<Value> = Vec::new();
        let mut state_to_save: Option<PersistedState> = None;
        let mut persist_event_payload: Option<Value> = None;
        let found_t: Option<String>;
        {
            // D2 (Round 13): Gate ALL state, `cf_authority`, and `inner` side effects inside a
            // single `state.lock()` snapshot verification critical section (strict lock order:
            // `state` -> `cf_authority` / `inner`).
            let mut st = self.state.lock().unwrap();
            if !self.matches_session_sync_snapshot(&st, &entry_snap) {
                return Ok((false, cookies_val));
            }
            let (winning_cf, cf_ts_ms) = {
                let mut cf_auth = self.cf_authority.lock().unwrap();
                let win = cf_auth.select_winner_preserving_challenged(
                    &cf_candidates,
                    verified,
                    now_ms,
                    preferred_fresh_cf,
                    clear_challenged_on_win,
                );
                (win, cf_auth.updated_at_ms)
            };
            let has_winning_cf = winning_cf.is_some();
            if let Some(cf_val) = winning_cf {
                deduped.insert("cf_clearance".to_string(), (cf_val, false));
            }

            let mut pairs = Vec::new();
            let mut auth_pairs = Vec::new();
            found_t = deduped.get("_t").map(|(v, _)| v.clone());
            for name in allowed {
                if let Some((value, _)) = deduped.get(name) {
                    pairs.push(format!("{name}={value}"));
                    if matches!(name, "_t" | "_forum_session") {
                        auth_pairs.push(format!("{name}={value}"));
                    }
                }
            }

            {
                let mut rt = self.inner.lock().unwrap();
                rt.has_browser_rt_cookie = found_rt;
                if let Some(ref t) = found_t {
                    rt.last_seeded_token = t.clone();
                }
            }

            if !pairs.is_empty() {
                let prev_raw_cookies = st.raw_cookies.clone();
                let prev_cf_ts = st.cf_clearance_updated_at_ms;
                // 严禁在 WKWebView 瞬态仅返回 cf_clearance / __cf_bm 而漏读 _t 时覆盖抹除已登录用户的持久化 _t！
                // 同时禁止把已被服务端权威确认吊销的死 `_t` 重新种回浏览器（防止 404->复种->403 僵尸循环）。
                if found_t.is_none() && st.current_user.is_some() {
                    let prev_map = Self::parse_cookie_map(&st.raw_cookies);
                    let saved_t_revoked = prev_map
                        .get("_t")
                        .is_some_and(|v| self.inner.lock().unwrap().session_auth.is_token_revoked(v));
                    if !saved_t_revoked {
                        for auth_name in ["_t", "_forum_session"] {
                            if deduped.contains_key(auth_name) {
                                continue;
                            }
                            if let Some(saved_val) = prev_map.get(auth_name) {
                                if !saved_val.is_empty() && saved_val != "demo_session_token" {
                                    pairs.push(format!("{auth_name}={saved_val}"));
                                    missing_t_to_reseed.push(json!({ "name": auth_name, "value": saved_val }));
                                }
                            }
                        }
                    }
                }
                // Guest mode & confirmed-expiry guard: only explicit login (`expect_auth`) or an
                // in-progress account switch may adopt `_t` / `_forum_session` from a browser jar.
                if st.current_user.is_none() && !expect_auth && !st.account_change_pending {
                    pairs.retain(|pair| !pair.starts_with("_t=") && !pair.starts_with("_forum_session="));
                }
                let next_raw_cookies = pairs.join("; ");
                let next_cf_ts = if cf_ts_ms > 0 && deduped.contains_key("cf_clearance") {
                    cf_ts_ms
                } else {
                    prev_cf_ts
                };
                let mut saved_account_changed = false;
                if found_t.is_some() {
                    if let Some(user) = st.current_user.clone() {
                        let auth_cookie_str = auth_pairs.join("; ");
                        let next_snapshot = crate::legacy::account_cookie_snapshot(&auth_cookie_str);
                        let already_matches = st.saved_accounts.iter().any(|a| {
                            a.profile.username.eq_ignore_ascii_case(&user.username)
                                && !a.needs_login
                                && a.cookies == next_snapshot
                        });
                        if !already_matches {
                            Self::upsert_saved_account(&mut st, user, auth_cookie_str, false);
                            saved_account_changed = true;
                        }
                    }
                }
                let state_dirty = verified
                    || next_raw_cookies != prev_raw_cookies
                    || next_cf_ts != prev_cf_ts
                    || saved_account_changed;
                st.raw_cookies = next_raw_cookies;
                st.cf_clearance_updated_at_ms = next_cf_ts;
                if state_dirty && emit_persist_event {
                    if crate::legacy::is_host_managed_encrypted_storage() {
                        persist_event_payload = Some(json!({
                            "rawCookies": st.raw_cookies,
                            "hasT": found_t.is_some() && st.current_user.is_some(),
                            "hasCfClearance": deduped.contains_key("cf_clearance"),
                            "verifiedClearance": verified && clear_challenged_on_win && has_winning_cf,
                            "verifiedWithoutRotation": false,
                            "cfClearanceUpdatedAtMs": st.cf_clearance_updated_at_ms,
                            "sessionGeneration": entry_snap.host_gen.unwrap_or(entry_snap.rust_gen),
                            "rustSessionGeneration": entry_snap.rust_gen,
                            "username": st.current_user.as_ref().map(|u| u.username.clone()),
                            "isLoggedIn": st.current_user.is_some(),
                        }));
                    } else {
                        state_to_save = Some(st.clone());
                    }
                }
            }
        }
        if let Some(snapshot_state) = state_to_save {
            let _ = tokio::task::spawn_blocking(move || save_state(&snapshot_state)).await;
        }
        if let Some(payload) = persist_event_payload {
            let still_matches = {
                let st = self.state.lock().unwrap();
                self.matches_session_sync_snapshot(&st, &entry_snap)
            };
            if still_matches {
                if let Some(host) = global_core_host() {
                    let _ = host.emit("lindo://persist-session-cookies", payload);
                }
            }
        }
        if !missing_t_to_reseed.is_empty() {
            let still_matches = {
                let st = self.state.lock().unwrap();
                self.matches_session_sync_snapshot(&st, &entry_snap)
            };
            if still_matches {
                let _ = native_call("setCookies", json!({ "cookies": missing_t_to_reseed }), 8).await;
            }
        }
        Ok((found_t.is_some(), cookies_val))
    }

}
