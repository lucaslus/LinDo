// @contract
// Owned state:    TSFN callback queue & native addon bindings
// Inputs/Events:  lindo_ech_* & lindo_core_* N-API exports
// Forbidden:      throwing uncaught C++ exceptions across N-API boundary
// Log tag:        [harmony.napi]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>
#include "napi/native_api.h"
#include "lindo_core.h"

extern "C" {
char* lindo_ech_generate_ca_json(void);
int32_t lindo_ech_start_gateway(const char* cert_pem, const char* key_pem);
int32_t lindo_ech_start_gateway_with_mode(
    const char* cert_pem,
    const char* key_pem,
    uint64_t net_handle,
    int32_t bypass_vpn,
    int32_t route_mode,
    const char* proxy_host,
    int32_t proxy_port);
int32_t lindo_ech_set_route_mode(int32_t route_mode, const char* proxy_host, int32_t proxy_port);
void lindo_ech_update_network(uint64_t net_handle, int32_t bypass_vpn);
int32_t lindo_ech_can_bind_network(uint64_t net_handle);
void lindo_ech_set_browser_major_version(uint32_t major);
void lindo_ech_notify_network_changed(void);
char* lindo_ech_get_route_mode(void);
void lindo_ech_stop_gateway(void);
int32_t lindo_ech_verify_leaf_der(const uint8_t* der_ptr, size_t der_len, const char* host);
int32_t lindo_ech_should_mitm_host(const char* host);
void lindo_ech_rotate_sticky_ip(void);
void lindo_ech_rotate_sticky_ip_for_challenge(void);
char* lindo_ech_get_status_json(void);
void lindo_ech_free_string(char* ptr);
}

static std::string ReadStringArg(napi_env env, napi_value value) {
    if (value == nullptr) {
        return "";
    }
    napi_valuetype val_type = napi_undefined;
    if (napi_typeof(env, value, &val_type) != napi_ok || val_type != napi_string) {
        return "";
    }
    size_t len = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &len) != napi_ok || len == 0) {
        return "";
    }
    std::string out(len, '\0');
    size_t copied = 0;
    if (napi_get_value_string_utf8(env, value, out.data(), len + 1, &copied) != napi_ok) {
        return "";
    }
    out.resize(copied);
    return out;
}

static napi_value MakeJsStringAndFree(napi_env env, char* raw) {
    napi_value result = nullptr;
    if (raw == nullptr) {
        napi_create_string_utf8(env, "", 0, &result);
        return result;
    }
    napi_create_string_utf8(env, raw, NAPI_AUTO_LENGTH, &result);
    lindo_ech_free_string(raw);
    return result;
}

static napi_value GenerateCaJson(napi_env env, napi_callback_info /*info*/) {
    return MakeJsStringAndFree(env, lindo_ech_generate_ca_json());
}

static napi_value StartGateway(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = { nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t port = -1;
    if (argc >= 2) {
        std::string cert = ReadStringArg(env, args[0]);
        std::string key = ReadStringArg(env, args[1]);
        port = lindo_ech_start_gateway(cert.c_str(), key.c_str());
    }
    napi_value out = nullptr;
    napi_create_int32(env, port, &out);
    return out;
}

static napi_value StartGatewayWithMode(napi_env env, napi_callback_info info) {
    size_t argc = 7;
    napi_value args[7] = { nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t port = -1;
    if (argc >= 5) {
        std::string cert = ReadStringArg(env, args[0]);
        std::string key = ReadStringArg(env, args[1]);
        int32_t route_mode = 0;
        napi_get_value_int32(env, args[2], &route_mode);
        std::string proxy_host = ReadStringArg(env, args[3]);
        int32_t proxy_port = 0;
        napi_get_value_int32(env, args[4], &proxy_port);
        int64_t net_handle_i64 = 0;
        bool bypass_vpn = false;
        if (argc >= 6 && args[5] != nullptr) {
            napi_get_value_int64(env, args[5], &net_handle_i64);
        }
        if (argc >= 7 && args[6] != nullptr) {
            napi_get_value_bool(env, args[6], &bypass_vpn);
        }
        uint64_t net_handle = net_handle_i64 > 0 ? static_cast<uint64_t>(net_handle_i64) : 0ULL;
        port = lindo_ech_start_gateway_with_mode(
            cert.c_str(),
            key.c_str(),
            net_handle,
            bypass_vpn ? 1 : 0,
            route_mode,
            proxy_host.c_str(),
            proxy_port);
    }
    napi_value out = nullptr;
    napi_create_int32(env, port, &out);
    return out;
}

static napi_value SetRouteMode(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = { nullptr, nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool ok = false;
    if (argc >= 3) {
        int32_t route_mode = 0;
        napi_get_value_int32(env, args[0], &route_mode);
        std::string proxy_host = ReadStringArg(env, args[1]);
        int32_t proxy_port = 0;
        napi_get_value_int32(env, args[2], &proxy_port);
        ok = lindo_ech_set_route_mode(route_mode, proxy_host.c_str(), proxy_port) != 0;
    }
    napi_value out = nullptr;
    napi_get_boolean(env, ok, &out);
    return out;
}

static napi_value UpdateNetwork(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = { nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int64_t handle = 0;
    bool bypass_vpn = false;
    if (argc >= 1) {
        napi_get_value_int64(env, args[0], &handle);
    }
    if (argc >= 2) {
        napi_get_value_bool(env, args[1], &bypass_vpn);
    }
    uint64_t handle_u64 = handle > 0 ? static_cast<uint64_t>(handle) : 0ULL;
    lindo_ech_update_network(handle_u64, bypass_vpn ? 1 : 0);
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value CanBindNetwork(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int64_t handle = 0;
    if (argc >= 1 && args[0] != nullptr) {
        napi_get_value_int64(env, args[0], &handle);
    }
    bool ok = handle > 0 && lindo_ech_can_bind_network(static_cast<uint64_t>(handle)) != 0;
    napi_value out = nullptr;
    napi_get_boolean(env, ok, &out);
    return out;
}

static napi_value SetBrowserMajorVersion(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t major = 0;
    if (argc >= 1 && args[0] != nullptr) {
        napi_get_value_int32(env, args[0], &major);
    }
    lindo_ech_set_browser_major_version(major > 0 ? static_cast<uint32_t>(major) : 0U);
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value NotifyNetworkChanged(napi_env env, napi_callback_info /*info*/) {
    lindo_ech_notify_network_changed();
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value GetRouteMode(napi_env env, napi_callback_info /*info*/) {
    return MakeJsStringAndFree(env, lindo_ech_get_route_mode());
}

static napi_value StopGateway(napi_env env, napi_callback_info /*info*/) {
    lindo_ech_stop_gateway();
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value VerifyLeafDer(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = { nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool verified = false;
    if (argc >= 2) {
        napi_typedarray_type array_type;
        size_t length = 0;
        void* data = nullptr;
        napi_value arraybuffer = nullptr;
        size_t byte_offset = 0;
        if (napi_get_typedarray_info(env, args[0], &array_type, &length, &data, &arraybuffer, &byte_offset) == napi_ok &&
            (array_type == napi_uint8_array || array_type == napi_uint8_clamped_array) &&
            data != nullptr && length > 0) {
            std::string host = ReadStringArg(env, args[1]);
            verified = lindo_ech_verify_leaf_der(static_cast<const uint8_t*>(data), length, host.c_str()) != 0;
        }
    }
    napi_value out = nullptr;
    napi_get_boolean(env, verified, &out);
    return out;
}

static napi_value ShouldMitmHost(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool matched = false;
    if (argc >= 1) {
        std::string host = ReadStringArg(env, args[0]);
        matched = lindo_ech_should_mitm_host(host.c_str()) != 0;
    }
    napi_value out = nullptr;
    napi_get_boolean(env, matched, &out);
    return out;
}

static napi_value RotateStickyIp(napi_env env, napi_callback_info /*info*/) {
    lindo_ech_rotate_sticky_ip();
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value RotateStickyIpForChallenge(napi_env env, napi_callback_info /*info*/) {
    lindo_ech_rotate_sticky_ip_for_challenge();
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value GetStatusJson(napi_env env, napi_callback_info /*info*/) {
    return MakeJsStringAndFree(env, lindo_ech_get_status_json());
}

namespace {

std::mutex g_core_tsfn_mutex;
std::atomic<uint64_t> g_core_webview_gen{1};
std::atomic<uint64_t> g_core_host_gen{1};
std::atomic<uint64_t> g_core_active_host_gen{1};
napi_threadsafe_function g_core_event_tsfn = nullptr;
napi_threadsafe_function g_core_open_url_tsfn = nullptr;
uint64_t g_core_staging_host_gen = 0;
napi_threadsafe_function g_core_staging_event_tsfn = nullptr;
napi_threadsafe_function g_core_staging_open_url_tsfn = nullptr;
napi_threadsafe_function g_core_webview_tsfn = nullptr;

struct CoreEventPayload {
    uint64_t gen = 0;
    uint64_t call_id = 0;
    bool has_event = false;
    std::string event_or_error;
    std::string payload_json;
};

struct CoreOpenUrlPayload {
    uint64_t gen = 0;
    std::string url;
};

struct CoreWebViewPayload {
    uint64_t gen = 0;
    uint64_t req_id = 0;
    std::string method;
    std::string params_json;
    uint64_t timeout_ms = 0;
};

napi_value MakeCoreJsStringAndFree(napi_env env, char* raw) {
    napi_value result = nullptr;
    if (raw == nullptr) {
        napi_create_string_utf8(env, "", 0, &result);
        return result;
    }
    napi_create_string_utf8(env, raw, NAPI_AUTO_LENGTH, &result);
    lindo_core_free_string(raw);
    return result;
}

uint64_t ReadUInt64Arg(napi_env env, napi_value value) {
    int64_t signed_val = 0;
    if (napi_get_value_int64(env, value, &signed_val) == napi_ok && signed_val >= 0) {
        return static_cast<uint64_t>(signed_val);
    }
    double dbl_val = 0.0;
    if (napi_get_value_double(env, value, &dbl_val) == napi_ok &&
        std::isfinite(dbl_val) &&
        dbl_val >= 0.0 &&
        dbl_val < 18446744073709551616.0) {
        return static_cast<uint64_t>(dbl_val);
    }
    return 0ULL;
}

void ReleaseTsfnUnlocked(napi_threadsafe_function tsfn) {
    if (tsfn != nullptr) {
        // M3: Use `napi_tsfn_release` instead of `napi_tsfn_abort` so already-queued
        // CallCore*Js items drain cleanly on the JS thread and free their unique_ptr payloads.
        napi_release_threadsafe_function(tsfn, napi_tsfn_release);
    }
}

void CleanupCoreTsfns(void* /*arg*/) {
    // Unregister the WebView executor FIRST so Rust drains pending calls and marks
    // `has_webview_executor() == false` before the N-API TSFNs are released.
    lindo_core_register_webview_executor(nullptr, nullptr);
    napi_threadsafe_function old_event = nullptr;
    napi_threadsafe_function old_open_url = nullptr;
    napi_threadsafe_function old_staging_event = nullptr;
    napi_threadsafe_function old_staging_open_url = nullptr;
    napi_threadsafe_function old_webview = nullptr;
    {
        std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
        old_event = g_core_event_tsfn;
        old_open_url = g_core_open_url_tsfn;
        old_staging_event = g_core_staging_event_tsfn;
        old_staging_open_url = g_core_staging_open_url_tsfn;
        old_webview = g_core_webview_tsfn;
        g_core_event_tsfn = nullptr;
        g_core_open_url_tsfn = nullptr;
        g_core_staging_host_gen = 0;
        g_core_staging_event_tsfn = nullptr;
        g_core_staging_open_url_tsfn = nullptr;
        g_core_webview_tsfn = nullptr;
        uint64_t next_host = g_core_host_gen.fetch_add(1, std::memory_order_acq_rel) + 1;
        g_core_active_host_gen.store(next_host, std::memory_order_release);
        g_core_webview_gen.fetch_add(1, std::memory_order_acq_rel);
    }
    ReleaseTsfnUnlocked(old_event);
    ReleaseTsfnUnlocked(old_open_url);
    ReleaseTsfnUnlocked(old_staging_event);
    ReleaseTsfnUnlocked(old_staging_open_url);
    ReleaseTsfnUnlocked(old_webview);
}

void CallCoreEventJs(napi_env env, napi_value js_cb, void* /*context*/, void* data) {
    std::unique_ptr<CoreEventPayload> item(static_cast<CoreEventPayload*>(data));
    if (env == nullptr || js_cb == nullptr || !item) {
        return;
    }
    // M3: Drop drained stale events from prior host generations after CleanupCoreTsfns / restart.
    if (item->gen != g_core_active_host_gen.load(std::memory_order_acquire)) {
        return;
    }
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);

    napi_value argv[3] = { nullptr, nullptr, nullptr };
    napi_create_double(env, static_cast<double>(item->call_id), &argv[0]);
    if (item->has_event) {
        napi_create_string_utf8(env, item->event_or_error.c_str(), item->event_or_error.size(), &argv[1]);
    } else {
        napi_get_null(env, &argv[1]);
    }
    napi_create_string_utf8(env, item->payload_json.c_str(), item->payload_json.size(), &argv[2]);
    napi_call_function(env, undef, js_cb, 3, argv, nullptr);
}

void CallCoreOpenUrlJs(napi_env env, napi_value js_cb, void* /*context*/, void* data) {
    std::unique_ptr<CoreOpenUrlPayload> item(static_cast<CoreOpenUrlPayload*>(data));
    if (env == nullptr || js_cb == nullptr || !item) {
        return;
    }
    // M3: Drop drained stale open-url callbacks from prior host generations.
    if (item->gen != g_core_active_host_gen.load(std::memory_order_acquire)) {
        return;
    }
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);

    napi_value arg = nullptr;
    napi_create_string_utf8(env, item->url.c_str(), item->url.size(), &arg);
    napi_call_function(env, undef, js_cb, 1, &arg, nullptr);
}

void CallCoreWebViewJs(napi_env env, napi_value js_cb, void* /*context*/, void* data) {
    std::unique_ptr<CoreWebViewPayload> item(static_cast<CoreWebViewPayload*>(data));
    if (env == nullptr || js_cb == nullptr || !item) {
        return;
    }
    // M3: Drop any drained pre-unregister command so a late `show` / `evaluate` never executes
    // against a newer executor generation after `napi_tsfn_release`.
    if (item->gen != g_core_webview_gen.load(std::memory_order_acquire)) {
        return;
    }
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);

    napi_value argv[4] = { nullptr, nullptr, nullptr, nullptr };
    napi_create_double(env, static_cast<double>(item->req_id), &argv[0]);
    napi_create_string_utf8(env, item->method.c_str(), item->method.size(), &argv[1]);
    napi_create_string_utf8(env, item->params_json.c_str(), item->params_json.size(), &argv[2]);
    napi_create_double(env, static_cast<double>(item->timeout_ms), &argv[3]);
    napi_call_function(env, undef, js_cb, 4, argv, nullptr);
}

void OnCoreEvent(
    void* user_ctx,
    uint64_t call_id,
    const char* event_or_error_utf8,
    const char* payload_json_utf8) {
    const uint64_t cb_gen = static_cast<uint64_t>(reinterpret_cast<uintptr_t>(user_ctx));
    std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
    napi_threadsafe_function target_tsfn = nullptr;
    if (cb_gen != 0 && cb_gen == g_core_active_host_gen.load(std::memory_order_acquire)) {
        target_tsfn = g_core_event_tsfn;
    } else if (cb_gen != 0 && cb_gen == g_core_staging_host_gen) {
        target_tsfn = g_core_staging_event_tsfn;
    }
    if (target_tsfn == nullptr) {
        return;
    }
    auto* payload = new CoreEventPayload();
    payload->gen = cb_gen;
    payload->call_id = call_id;
    if (event_or_error_utf8 != nullptr) {
        payload->has_event = true;
        payload->event_or_error = event_or_error_utf8;
    }
    payload->payload_json = payload_json_utf8 != nullptr ? payload_json_utf8 : "null";
    if (napi_call_threadsafe_function(target_tsfn, payload, napi_tsfn_nonblocking) != napi_ok) {
        delete payload;
    }
}

int32_t OnCoreOpenUrl(void* user_ctx, const char* url_utf8) {
    if (url_utf8 == nullptr) {
        return -1;
    }
    const uint64_t cb_gen = static_cast<uint64_t>(reinterpret_cast<uintptr_t>(user_ctx));
    std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
    napi_threadsafe_function target_tsfn = nullptr;
    if (cb_gen != 0 && cb_gen == g_core_active_host_gen.load(std::memory_order_acquire)) {
        target_tsfn = g_core_open_url_tsfn;
    } else if (cb_gen != 0 && cb_gen == g_core_staging_host_gen) {
        target_tsfn = g_core_staging_open_url_tsfn;
    }
    if (target_tsfn == nullptr) {
        return -1;
    }
    auto* payload = new CoreOpenUrlPayload();
    payload->gen = cb_gen;
    payload->url = url_utf8;
    if (napi_call_threadsafe_function(target_tsfn, payload, napi_tsfn_nonblocking) != napi_ok) {
        delete payload;
        return -1;
    }
    return 0;
}

void OnCoreWebViewCommand(
    void* user_ctx,
    uint64_t req_id,
    const char* method_utf8,
    const char* params_json_utf8,
    uint64_t timeout_ms) {
    const uint64_t cb_gen = static_cast<uint64_t>(reinterpret_cast<uintptr_t>(user_ctx));
    std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
    const uint64_t active_gen = g_core_webview_gen.load(std::memory_order_acquire);
    if (g_core_webview_tsfn == nullptr || cb_gen != active_gen) {
        return;
    }
    auto* payload = new CoreWebViewPayload();
    payload->gen = cb_gen;
    payload->req_id = req_id;
    payload->method = method_utf8 != nullptr ? method_utf8 : "";
    payload->params_json = params_json_utf8 != nullptr ? params_json_utf8 : "{}";
    payload->timeout_ms = timeout_ms;
    if (napi_call_threadsafe_function(g_core_webview_tsfn, payload, napi_tsfn_nonblocking) != napi_ok) {
        delete payload;
    }
}

napi_threadsafe_function CreateTsfn(
    napi_env env,
    napi_value js_cb,
    const char* resource_name_utf8,
    napi_threadsafe_function_call_js call_js_cb) {
    napi_valuetype val_type = napi_undefined;
    if (js_cb == nullptr || napi_typeof(env, js_cb, &val_type) != napi_ok || val_type != napi_function) {
        return nullptr;
    }
    napi_value resource_name = nullptr;
    napi_create_string_utf8(env, resource_name_utf8, NAPI_AUTO_LENGTH, &resource_name);
    napi_threadsafe_function tsfn = nullptr;
    if (napi_create_threadsafe_function(
            env,
            js_cb,
            nullptr,
            resource_name,
            0,
            1,
            nullptr,
            nullptr,
            nullptr,
            call_js_cb,
            &tsfn) != napi_ok) {
        return nullptr;
    }
    return tsfn;
}

} // namespace

static napi_value CallCoreSync(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = { nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) {
        napi_value empty = nullptr;
        napi_create_string_utf8(env, "", 0, &empty);
        return empty;
    }
    std::string cmd = ReadStringArg(env, args[0]);
    std::string args_json = argc >= 2 ? ReadStringArg(env, args[1]) : "{}";
    if (args_json.empty()) {
        args_json = "{}";
    }
    return MakeCoreJsStringAndFree(env, lindo_core_call_sync(cmd.c_str(), args_json.c_str()));
}

static napi_value StartCore(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4] = { nullptr, nullptr, nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t rc = -1;
    if (argc >= 3) {
        std::string data_dir = ReadStringArg(env, args[0]);
        std::string version = ReadStringArg(env, args[1]);
        napi_threadsafe_function event_tsfn = CreateTsfn(env, args[2], "lindo_core_event", CallCoreEventJs);
        napi_threadsafe_function open_url_tsfn = argc >= 4
            ? CreateTsfn(env, args[3], "lindo_core_open_url", CallCoreOpenUrlJs)
            : nullptr;
        if (event_tsfn == nullptr) {
            ReleaseTsfnUnlocked(open_url_tsfn);
            rc = -1;
        } else {
            // M3 (Round 13): Allocate a strictly monotonic host generation (never rolled back)
            // and stage the incoming TSFNs without disturbing the live active TSFNs until
            // `lindo_core_start` returns (after Rust has quiesced all prior-gen callbacks).
            const uint64_t next_gen = g_core_host_gen.fetch_add(1, std::memory_order_acq_rel) + 1;
            napi_threadsafe_function displaced_staging_event = nullptr;
            napi_threadsafe_function displaced_staging_open_url = nullptr;
            {
                std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
                displaced_staging_event = g_core_staging_event_tsfn;
                displaced_staging_open_url = g_core_staging_open_url_tsfn;
                g_core_staging_host_gen = next_gen;
                g_core_staging_event_tsfn = event_tsfn;
                g_core_staging_open_url_tsfn = open_url_tsfn;
            }
            ReleaseTsfnUnlocked(displaced_staging_event);
            ReleaseTsfnUnlocked(displaced_staging_open_url);

            rc = lindo_core_start(
                data_dir.c_str(),
                version.c_str(),
                reinterpret_cast<void*>(static_cast<uintptr_t>(next_gen)),
                OnCoreEvent,
                open_url_tsfn != nullptr ? OnCoreOpenUrl : nullptr);
            if (rc < 0) {
                // Active TSFNs & `g_core_active_host_gen` were NEVER disturbed or rolled back.
                napi_threadsafe_function fail_event = nullptr;
                napi_threadsafe_function fail_open_url = nullptr;
                {
                    std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
                    if (g_core_staging_host_gen == next_gen) {
                        fail_event = g_core_staging_event_tsfn;
                        fail_open_url = g_core_staging_open_url_tsfn;
                        g_core_staging_host_gen = 0;
                        g_core_staging_event_tsfn = nullptr;
                        g_core_staging_open_url_tsfn = nullptr;
                    }
                }
                ReleaseTsfnUnlocked(fail_event);
                ReleaseTsfnUnlocked(fail_open_url);
            } else {
                napi_threadsafe_function old_event = nullptr;
                napi_threadsafe_function old_open_url = nullptr;
                {
                    std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
                    if (g_core_staging_host_gen == next_gen) {
                        old_event = g_core_event_tsfn;
                        old_open_url = g_core_open_url_tsfn;
                        g_core_event_tsfn = g_core_staging_event_tsfn;
                        g_core_open_url_tsfn = g_core_staging_open_url_tsfn;
                        g_core_active_host_gen.store(next_gen, std::memory_order_release);
                        g_core_staging_host_gen = 0;
                        g_core_staging_event_tsfn = nullptr;
                        g_core_staging_open_url_tsfn = nullptr;
                    }
                }
                ReleaseTsfnUnlocked(old_event);
                ReleaseTsfnUnlocked(old_open_url);
            }
        }
    }
    napi_value out = nullptr;
    napi_create_int32(env, rc, &out);
    return out;
}

static napi_value InvokeCore(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = { nullptr, nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t rc = -1;
    if (argc >= 2) {
        uint64_t call_id = ReadUInt64Arg(env, args[0]);
        std::string cmd = ReadStringArg(env, args[1]);
        std::string args_json = argc >= 3 ? ReadStringArg(env, args[2]) : "{}";
        if (args_json.empty()) {
            args_json = "{}";
        }
        rc = lindo_core_invoke(call_id, cmd.c_str(), args_json.c_str());
    }
    napi_value out = nullptr;
    napi_create_int32(env, rc, &out);
    return out;
}

static napi_value CancelCore(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t rc = 0;
    if (argc >= 1 && args[0] != nullptr) {
        uint64_t call_id = ReadUInt64Arg(env, args[0]);
        rc = lindo_core_cancel(call_id);
    }
    napi_value out = nullptr;
    napi_create_int32(env, rc, &out);
    return out;
}

static napi_value SetCoreForeground(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool active = false;
    if (argc >= 1) {
        napi_get_value_bool(env, args[0], &active);
    }
    lindo_core_set_foreground(active ? 1 : 0);
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value NotifyCoreUiActivity(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string payload = argc >= 1 ? ReadStringArg(env, args[0]) : "{}";
    if (payload.empty()) {
        payload = "{}";
    }
    lindo_core_notify_ui_activity(payload.c_str());
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value NotifyCoreNetworkChanged(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string snapshot = argc >= 1 ? ReadStringArg(env, args[0]) : "{}";
    if (snapshot.empty()) {
        snapshot = "{}";
    }
    lindo_core_notify_network_changed(snapshot.c_str());
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value RegisterCoreWebViewExecutor(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    napi_threadsafe_function wv_tsfn = argc >= 1
        ? CreateTsfn(env, args[0], "lindo_core_webview", CallCoreWebViewJs)
        : nullptr;
    // M3: Quiesce all prior-generation Rust callbacks FIRST while the old TSFN/gen is still
    // intact so a pre-unregister command can NEVER stamp the incoming generation.
    int32_t quiesce_rc = lindo_core_register_webview_executor(nullptr, nullptr);
    if (quiesce_rc < 0) {
        ReleaseTsfnUnlocked(wv_tsfn);
        napi_value out = nullptr;
        napi_create_int32(env, quiesce_rc, &out);
        return out;
    }
    napi_threadsafe_function old_wv = nullptr;
    uint64_t next_gen = 0;
    {
        std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
        old_wv = g_core_webview_tsfn;
        g_core_webview_tsfn = wv_tsfn;
        next_gen = g_core_webview_gen.fetch_add(1, std::memory_order_acq_rel) + 1;
    }
    int32_t rc = 0;
    if (wv_tsfn != nullptr) {
        rc = lindo_core_register_webview_executor(
            reinterpret_cast<void*>(static_cast<uintptr_t>(next_gen)),
            OnCoreWebViewCommand);
    }
    if (rc < 0) {
        napi_threadsafe_function fail_wv = nullptr;
        {
            std::lock_guard<std::mutex> lock(g_core_tsfn_mutex);
            if (g_core_webview_tsfn == wv_tsfn) {
                fail_wv = g_core_webview_tsfn;
                g_core_webview_tsfn = nullptr;
                // Strictly advance generation forward on failure (never roll back to prev_gen).
                g_core_webview_gen.fetch_add(1, std::memory_order_acq_rel);
            }
        }
        ReleaseTsfnUnlocked(fail_wv);
    }
    ReleaseTsfnUnlocked(old_wv);
    napi_value out = nullptr;
    napi_create_int32(env, rc, &out);
    return out;
}

static napi_value CompleteCoreWebViewCommand(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = { nullptr, nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 2) {
        uint64_t req_id = ReadUInt64Arg(env, args[0]);
        bool ok = false;
        napi_get_value_bool(env, args[1], &ok);
        std::string result = argc >= 3 ? ReadStringArg(env, args[2]) : "null";
        if (result.empty()) {
            result = "null";
        }
        lindo_core_complete_webview_command(req_id, ok ? 1 : 0, result.c_str());
    }
    napi_value undef = nullptr;
    napi_get_undefined(env, &undef);
    return undef;
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        { "generateCaJson", nullptr, GenerateCaJson, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "startGateway", nullptr, StartGateway, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "startGatewayWithMode", nullptr, StartGatewayWithMode, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "setRouteMode", nullptr, SetRouteMode, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "updateNetwork", nullptr, UpdateNetwork, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "canBindNetwork", nullptr, CanBindNetwork, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "setBrowserMajorVersion", nullptr, SetBrowserMajorVersion, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "notifyNetworkChanged", nullptr, NotifyNetworkChanged, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "getRouteMode", nullptr, GetRouteMode, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "stopGateway", nullptr, StopGateway, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "verifyLeafDer", nullptr, VerifyLeafDer, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "shouldMitmHost", nullptr, ShouldMitmHost, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "rotateStickyIp", nullptr, RotateStickyIp, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "rotateStickyIpForChallenge", nullptr, RotateStickyIpForChallenge, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "getStatusJson", nullptr, GetStatusJson, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "callCoreSync", nullptr, CallCoreSync, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "startCore", nullptr, StartCore, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "invokeCore", nullptr, InvokeCore, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "cancelCore", nullptr, CancelCore, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "setCoreForeground", nullptr, SetCoreForeground, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "notifyCoreUiActivity", nullptr, NotifyCoreUiActivity, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "notifyCoreNetworkChanged", nullptr, NotifyCoreNetworkChanged, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "registerCoreWebViewExecutor", nullptr, RegisterCoreWebViewExecutor, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "completeCoreWebViewCommand", nullptr, CompleteCoreWebViewCommand, nullptr, nullptr, nullptr, napi_default, nullptr }
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    napi_add_env_cleanup_hook(env, CleanupCoreTsfns, nullptr);
    return exports;
}
EXTERN_C_END

static napi_module lindoEchModule = {
    1,
    0,
    nullptr,
    Init,
    "lindo_ech_napi",
    nullptr,
    { 0 },
};

extern "C" __attribute__((constructor)) void RegisterLindoEchNapiModule(void) {
    napi_module_register(&lindoEchModule);
}
