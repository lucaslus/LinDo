// @contract
// Owned state:    STATE_PERSIST_LOCK (serialized async state writer)
// Inputs/Events:  save_state_blocking, save_default_state_blocking, verify_account_mutation_guard, merge_preferences_patch
// Forbidden:      performing disk I/O while holding BridgeEngine state lock
// Log tag:        [ffi.persistence]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib ffi::tests

use super::*;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct SiteRequestArgs {
    pub(super) url: String,
    pub(super) method: String,
    #[serde(default)]
    pub(super) form: Option<HashMap<String, String>>,
    #[serde(default)]
    pub(super) headers: Option<HashMap<String, String>>,
    #[serde(default)]
    pub(super) expected_session: Option<ExpectedSession>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct SiteUploadArgs {
    pub(super) filename: String,
    pub(super) mime: String,
    pub(super) data_base64: String,
    #[serde(default)]
    pub(super) expected_session: Option<ExpectedSession>,
    #[serde(default)]
    pub(super) upload_type: Option<String>,
    #[serde(default)]
    pub(super) upload_id: Option<String>,
}

pub(super) fn draft_owner_scope_key(state: &PersistedState) -> String {
    state
        .current_user
        .as_ref()
        .map(|u| u.username.to_ascii_lowercase())
        .unwrap_or_else(|| "__guest__".to_string())
}

pub(super) fn verify_account_mutation_guard(
    args: &Value,
    state: &PersistedState,
    current_generation: u64,
) -> Result<(), String> {
    if state.account_change_pending {
        return Err("账号正在切换中，操作已取消".to_string());
    }
    if let Some(expected_gen) = args.get("expectedGeneration").and_then(Value::as_u64) {
        if expected_gen != current_generation {
            return Err("会话代次已变更，旧请求已丢弃".to_string());
        }
    }
    match args.get("expectedSession") {
        None | Some(Value::Null) => {
            if args.get("requireAnonymous").and_then(Value::as_bool) == Some(true)
                && state.current_user.is_some()
            {
                return Err("账号状态已变更为已登录，旧匿名请求已丢弃".to_string());
            }
        }
        Some(raw) => {
            let expected: ExpectedSession = serde_json::from_value(raw.clone())
                .map_err(|e| format!("invalid expectedSession: {e}"))?;
            expected.check(state, current_generation)?;
        }
    }
    Ok(())
}


pub(super) static STATE_PERSIST_LOCK: OnceLock<tokio::sync::Mutex<()>> = OnceLock::new();

pub(super) fn state_persist_lock() -> &'static tokio::sync::Mutex<()> {
    STATE_PERSIST_LOCK.get_or_init(|| tokio::sync::Mutex::new(()))
}

pub(super) async fn save_state_blocking(candidate: PersistedState, path: PathBuf) -> Result<(), String> {
    tokio::task::spawn_blocking(move || try_save_state_to_path(&candidate, &path))
        .await
        .map_err(|e| format!("state persist task failed: {e}"))?
}

pub(super) async fn save_default_state_blocking(candidate: PersistedState) {
    let _ = tokio::task::spawn_blocking(move || save_state(&candidate)).await;
}


pub(super) fn merge_preferences_patch(
    existing: &UserPreferences,
    patch: Value,
) -> Result<UserPreferences, String> {
    let mut merged = serde_json::to_value(existing).map_err(|e| format!("serialize prefs: {e}"))?;
    match patch {
        Value::Object(map) => {
            if let Some(base_map) = merged.as_object_mut() {
                for (k, v) in map {
                    if !v.is_null() {
                        base_map.insert(k, v);
                    }
                }
            }
            serde_json::from_value(merged).map_err(|e| format!("invalid preferences: {e}"))
        }
        other => serde_json::from_value(other).map_err(|e| format!("invalid preferences: {e}")),
    }
}
