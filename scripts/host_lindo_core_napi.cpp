#define NAPI_VERSION 8
#include <node_api.h>

#include <string>

#include "lindo_core.h"

namespace {

std::string ReadStringArg(napi_env env, napi_value val) {
    if (val == nullptr) {
        return "";
    }
    napi_valuetype val_type = napi_undefined;
    if (napi_typeof(env, val, &val_type) != napi_ok || val_type != napi_string) {
        return "";
    }
    size_t len = 0;
    if (napi_get_value_string_utf8(env, val, nullptr, 0, &len) != napi_ok) {
        return "";
    }
    std::string out(len, '\0');
    if (len > 0) {
        size_t copied = 0;
        if (napi_get_value_string_utf8(env, val, &out[0], len + 1, &copied) != napi_ok) {
            return "";
        }
        out.resize(copied);
    }
    return out;
}

napi_value MakeCoreJsStringAndFree(napi_env env, char* ptr) {
    napi_value out = nullptr;
    if (ptr == nullptr) {
        napi_create_string_utf8(env, "", 0, &out);
        return out;
    }
    napi_create_string_utf8(env, ptr, NAPI_AUTO_LENGTH, &out);
    lindo_core_free_string(ptr);
    return out;
}

napi_value CallCoreSync(napi_env env, napi_callback_info info) {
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

} // namespace

NAPI_MODULE_INIT() {
    napi_property_descriptor desc[] = {
        { "callCoreSync", nullptr, CallCoreSync, nullptr, nullptr, nullptr, napi_default, nullptr },
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
