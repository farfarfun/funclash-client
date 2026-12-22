#include <napi/native_api.h>
#include <napi/native_node_api.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

extern bool funclash_open(const char *path, const uint8_t *key, char *link);
extern void funclash_close(void);

static napi_value open_host(napi_env env, napi_callback_info info) {
    size_t count = 2, length, offset;
    napi_value args[2], buffer, result;
    napi_typedarray_type type;
    void *key;
    char path[4096], link[128];
    if (napi_get_cb_info(env, info, &count, args, NULL, NULL) != napi_ok || count != 2 ||
        napi_get_value_string_utf8(env, args[0], path, sizeof(path), &length) != napi_ok ||
        length >= sizeof(path) - 1 || path[0] != '/' || strlen(path) != length ||
        napi_get_typedarray_info(env, args[1], &type, &length, &key, &buffer, &offset) != napi_ok ||
        type != napi_uint8_array || length != 32 || !key || !funclash_open(path, key, link)) {
        napi_throw_error(env, NULL, "Local service unavailable");
        return NULL;
    }
    if (napi_create_string_utf8(env, link, NAPI_AUTO_LENGTH, &result) != napi_ok) {
        funclash_close();
        napi_throw_error(env, NULL, "Local panel unavailable");
        return NULL;
    }
    return result;
}

static napi_value close_host(napi_env env, napi_callback_info info) {
    funclash_close();
    napi_value value;
    napi_get_undefined(env, &value);
    return value;
}

static napi_value init(napi_env env, napi_value exports) {
    napi_property_descriptor properties[] = {
        {.utf8name = "open", .method = open_host},
        {.utf8name = "close", .method = close_host},
    };
    return napi_define_properties(env, exports, 2, properties) == napi_ok ? exports : NULL;
}

static napi_module module = {.nm_version = 1, .nm_register_func = init, .nm_modname = "funclash"};
__attribute__((constructor)) static void register_host(void) {
    napi_module_register(&module);
}
