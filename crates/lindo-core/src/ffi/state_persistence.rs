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
    #[serde(default, alias = "expected_session")]
    pub(super) expected_session: Option<ExpectedSession>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct SiteUploadArgs {
    pub(super) filename: String,
    pub(super) mime: String,
    #[serde(alias = "data_base64")]
    pub(super) data_base64: String,
    #[serde(default, alias = "expected_session")]
    pub(super) expected_session: Option<ExpectedSession>,
    #[serde(default, alias = "upload_type")]
    pub(super) upload_type: Option<String>,
    #[serde(default, alias = "upload_id")]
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn site_upload_args_accepts_camel_case_and_legacy_snake_case_aliases() {
        let camel: SiteUploadArgs = serde_json::from_value(json!({
            "filename": "diag.txt",
            "mime": "text/plain",
            "dataBase64": "aGVsbG8=",
            "uploadType": "chat-composer",
            "uploadId": "up_1",
            "expectedSession": { "username": "jedilus", "generation": 1 }
        }))
        .expect("camelCase SiteUploadArgs must parse");
        assert_eq!(camel.data_base64, "aGVsbG8=");
        assert_eq!(camel.upload_type.as_deref(), Some("chat-composer"));
        assert_eq!(camel.upload_id.as_deref(), Some("up_1"));
        assert_eq!(
            camel.expected_session.as_ref().map(|s| s.username.as_str()),
            Some("jedilus")
        );

        let snake: SiteUploadArgs = serde_json::from_value(json!({
            "filename": "diag.txt",
            "mime": "text/plain",
            "data_base64": "aGVsbG8=",
            "upload_type": "chat-composer",
            "upload_id": "up_2",
            "expected_session": { "username": "jedilus", "generation": 2 }
        }))
        .expect("snake_case alias SiteUploadArgs must also parse");
        assert_eq!(snake.data_base64, "aGVsbG8=");
        assert_eq!(snake.upload_type.as_deref(), Some("chat-composer"));
        assert_eq!(snake.upload_id.as_deref(), Some("up_2"));
        assert_eq!(
            snake.expected_session.as_ref().map(|s| s.username.as_str()),
            Some("jedilus")
        );
    }
}
