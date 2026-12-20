#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include "napi/native_api.h"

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
        { "getStatusJson", nullptr, GetStatusJson, nullptr, nullptr, nullptr, napi_default, nullptr }
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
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
