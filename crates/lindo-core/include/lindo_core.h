#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Asynchronous event & command completion callback invoked by `lindo-core`:
 * - `call_id > 0`: reply to `lindo_core_invoke(call_id, ...)`.
 *   - `event_or_error_utf8 == NULL`: success; `payload_json_utf8` holds the JSON return value.
 *   - `event_or_error_utf8 != NULL`: error message; `payload_json_utf8` is `"null"`.
 * - `call_id == 0`: push event emitted by `BridgeEngine` / `ech_desktop`
 *   (e.g. `"lindo://state-updated"`, `"lindo://ech-updated"`, `"lindo://cf-attention-needed"`,
 *   `"lindo://verify-pill"`, `"lindo://diag-event"`, `"lindo://auth-notice"`).
 */
typedef void (*LindoCoreEventCallback)(
    void *user_ctx,
    uint64_t call_id,
    const char *event_or_error_utf8,
    const char *payload_json_utf8
);

/**
 * Optional platform opener callback so mobile/native hosts can open external HTTPS authorization URLs
 * (e.g. `UIApplication.shared.open`) without coupling `lindo-core` to UIKit directly in Rust.
 * Return 0 on success, non-zero on failure.
 */
typedef int32_t (*LindoCoreOpenUrlCallback)(
    void *user_ctx,
    const char *url_utf8
);

/**
 * Bootstraps the singleton `lindo-core` Tokio runtime, state directory (`app_data_dir_utf8`),
 * `BridgeEngine`, and Apple WebKit event bridge. Safe to call once at application launch, or
 * again to rebind `(user_ctx, event_cb, open_url_cb)`.
 *
 * Lifetime & quiesce contract:
 * - Fresh initialization requires a non-NULL, non-empty UTF-8 `app_data_dir_utf8` (`-2` if NULL/empty,
 *   `-3` if invalid UTF-8). Returns `-1` if `event_cb == NULL`, `-4` if called re-entrantly from
 *   inside an active FFI callback, `-99` on internal FFI panic.
 * - `user_ctx` MUST remain valid for as long as it is registered. When re-calling `lindo_core_start`
 *   to swap `user_ctx`, this function blocks until all in-flight callbacks on prior generations have
 *   returned (without being starved by new-generation callbacks), after which the host may safely
 *   free the old `user_ctx`. Re-entrant calls from inside a callback are rejected with `-4`.
 */
int32_t lindo_core_start(
    const char *app_data_dir_utf8,
    const char *app_version_utf8,
    void *user_ctx,
    LindoCoreEventCallback event_cb,
    LindoCoreOpenUrlCallback open_url_cb
);

/**
 * Non-blocking asynchronous command dispatcher mirroring all Layer-1 `BridgeEngine` capabilities:
 * `bootstrap_state`, `discourse_call`, `site_request`, `site_upload`, `cancel_site_upload`,
 * `site_fetch_media`, `site_verify`, `start_browser_auth`, `handle_auth_redirect`,
 * `update_current_user`, `clear_expired_notice`, `switch_account`, `logout_account`,
 * `remove_saved_account`, `add_account_web_login`, `import_manual_credential`, `generate_qr_login`,
 * `open_in_app_forum_panel`, `save_preferences`, `get_ech_status`, `get_diag_runtime_snapshot`,
 * `clear_local_caches`, `clear_network_memory`, `dismiss_reading_sync_verify_hint`,
 * `record_read_floor`, `clear_read_history`, `save_local_draft`, `delete_local_draft`,
 * `save_pinned_topics`, `set_unread_badge`, `sync_host_ech_snapshot`, `sync_host_session_auth`,
 * `switch_site_window_to_force_direct`, `clear_pending_qr_deeplink`.
 *
 * Return codes and callback contract:
 * - `0`: accepted; `event_cb` is GUARANTEED to be invoked asynchronously exactly once with `call_id`
 *        (even if the async task panics, in which case `event_or_error_utf8` carries the error).
 * - `-1`: core not started (`lindo_core_start` has not succeeded yet).
 * - `-2`: `cmd_utf8` is `NULL` or invalid UTF-8.
 * - `-3`: `args_json_utf8` is invalid UTF-8 or malformed JSON.
 * - `-4`: `call_id == 0` (reserved for push events).
 * - `-5`: duplicate active `call_id` (an invocation with the same `call_id` is still in flight).
 * - `-99`: internal panic at FFI entry.
 * For ANY non-zero return code, `event_cb` is NEVER invoked.
 */
int32_t lindo_core_invoke(
    uint64_t call_id,
    const char *cmd_utf8,
    const char *args_json_utf8
);

/**
 * Best-effort cancellation of an in-flight `lindo_core_invoke(call_id, ...)` task.
 * Aborts the Rust async task immediately, releases priority/concurrency slots and drops pending
 * `PENDING_WEBVIEW_CALLS` entries, and best-effort aborts active JS `site_request` / `site_upload`
 * `AbortController` fetches in the WebView bridge. (`site_fetch_media` and host-side `evaluate`
 * IPC wrappers settle asynchronously on a best-effort basis.)
 * Returns `1` if found & cancelled, `0` if already completed/unknown, `-1` if core not started.
 */
int32_t lindo_core_cancel(uint64_t call_id);

/** Notifies `lindo-core` of UI foreground/scene visibility and active typing/composer guards. */
void lindo_core_set_foreground(int32_t active);
void lindo_core_notify_ui_activity(const char *activity_json_utf8);

/**
 * Synchronous pure-function fast lane (e.g. `parse_qr_login_uri`).
 * Ownership: returns a heap-allocated NUL-terminated UTF-8 string owned by the caller (or `NULL`).
 *
 * Safety contract for `lindo_core_free_string`:
 * - Pass ONLY a pointer returned by `lindo_core_call_sync`, and free each returned pointer at most once.
 * - Passing `NULL` is a safe no-op.
 * - NEVER pass pointers borrowed during `LindoCoreEventCallback` or `LindoCoreOpenUrlCallback`, and
 *   NEVER pass pointers allocated by `malloc` / Swift / Objective-C.
 */
char *lindo_core_call_sync(const char *cmd_utf8, const char *args_json_utf8);
void lindo_core_free_string(char *ptr);

/**
 * Bidirectional asynchronous WebView executor callback for non-Tauri native hosts
 * (Android `android.webkit.WebView`, HarmonyOS `ArkWeb`, or external `WKWebView` hosts).
 * The host must dispatch execution asynchronously onto its UI thread and finish by calling
 * `lindo_core_complete_webview_command(req_id, ok, result_or_err_json_utf8)`.
 */
typedef void (*LindoCoreWebViewCommandCallback)(
    void *user_ctx,
    uint64_t req_id,
    const char *method_utf8,
    const char *params_json_utf8,
    uint64_t timeout_ms
);

/**
 * Registers (or clears when `cmd_cb == NULL`) the host WebView command executor. Returns 0 on success,
 * or `-4` if called re-entrantly from inside an active `cmd_cb` invocation.
 *
 * Lifetime & quiesce contract:
 * - `user_ctx` MUST remain valid until cleared or replaced by another `lindo_core_register_webview_executor` call.
 * - Clearing (`cmd_cb == NULL`) immediately fails all pending `req_id` calls and blocks until any
 *   in-flight `cmd_cb` invocation on prior generations has returned (without starvation from newer
 *   generations). Re-entrant calls from inside `cmd_cb` are rejected with `-4` to prevent UAF/deadlock.
 */
int32_t lindo_core_register_webview_executor(
    void *user_ctx,
    LindoCoreWebViewCommandCallback cmd_cb
);

/** Completes a pending WebView request issued via `LindoCoreWebViewCommandCallback`. Idempotent for unknown/timed-out IDs. */
void lindo_core_complete_webview_command(
    uint64_t req_id,
    int32_t ok,
    const char *result_or_err_json_utf8
);

/** Notifies `lindo-core` and `native-ech` of an OS connectivity / route snapshot update. */
void lindo_core_notify_network_changed(const char *network_snapshot_json_utf8);

/**
 * Low-level BoringSSL ECH gateway C-ABI exports (re-exported from `native-ech` inside `liblindo_core`).
 * Returned `char *` strings must be freed with `lindo_ech_free_string`.
 */
char *lindo_ech_generate_ca_json(void);
int32_t lindo_ech_start_gateway(const char *cert_pem, const char *key_pem);
int32_t lindo_ech_start_gateway_with_mode(
    const char *cert_pem,
    const char *key_pem,
    uint64_t net_handle,
    int32_t bypass_vpn,
    int32_t route_mode,
    const char *proxy_host,
    int32_t proxy_port
);
int32_t lindo_ech_set_route_mode(int32_t route_mode, const char *proxy_host, int32_t proxy_port);
void lindo_ech_update_network(uint64_t net_handle, int32_t bypass_vpn);
int32_t lindo_ech_can_bind_network(uint64_t net_handle);
void lindo_ech_set_browser_major_version(uint32_t major);
void lindo_ech_notify_network_changed(void);
char *lindo_ech_get_route_mode(void);
void lindo_ech_stop_gateway(void);
int32_t lindo_ech_verify_leaf_der(const uint8_t *der_ptr, uintptr_t der_len, const char *host);
int32_t lindo_ech_should_mitm_host(const char *host);
void lindo_ech_rotate_sticky_ip(void);
void lindo_ech_rotate_sticky_ip_for_challenge(void);
char *lindo_ech_get_status_json(void);
void lindo_ech_free_string(char *ptr);

#ifdef __cplusplus
}
#endif
