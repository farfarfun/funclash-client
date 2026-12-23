#include <napi/native_api.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

extern bool funclash_open(const char *path, const uint8_t *key, int32_t fd, const char *network, char *link);
extern bool funclash_settings(const char *path, int32_t api, const char *request, char *out, size_t capacity);
extern void funclash_close(const char *link);
extern bool funclash_vpn_panel(const char *path, char *link);
extern bool funclash_alive(void);
extern void funclash_network_changed(void);

static napi_value open_host(napi_env env, napi_callback_info info) {
    size_t count = 4, length, offset;
    int32_t fd;
    napi_value args[4], buffer, result;
    napi_typedarray_type type;
    void *key;
    char path[4096], link[128], network[256];
    if (napi_get_cb_info(env, info, &count, args, NULL, NULL) != napi_ok || count != 4 ||
        napi_get_value_string_utf8(env, args[3], network, sizeof(network), &length) != napi_ok ||
        length >= sizeof(network) - 1 || strlen(network) != length ||
        napi_get_value_int32(env, args[2], &fd) != napi_ok ||
        napi_get_value_string_utf8(env, args[0], path, sizeof(path), &length) != napi_ok ||
        length >= sizeof(path) - 1 || path[0] != '/' || strlen(path) != length ||
        napi_get_typedarray_info(env, args[1], &type, &length, &key, &buffer, &offset) != napi_ok ||
        type != napi_uint8_array || length != 32 || !key || !funclash_open(path, key, fd, network, link)) {
        napi_throw_error(env, NULL, "Local service unavailable");
        return NULL;
    }
    if (napi_create_string_utf8(env, link, NAPI_AUTO_LENGTH, &result) != napi_ok) {
        funclash_close(link);
        napi_throw_error(env, NULL, "Local panel unavailable");
        return NULL;
    }
    return result;
}

static napi_value settings(napi_env env, napi_callback_info info) {
    size_t count = 3, length;
    int32_t api;
    napi_value args[3], result;
    char path[4096];
    const size_t capacity = 192 * 1024;
    char *request = NULL, *out = NULL;
    if (napi_get_cb_info(env, info, &count, args, NULL, NULL) != napi_ok || count != 3 ||
        napi_get_value_string_utf8(env, args[0], path, sizeof(path), &length) != napi_ok ||
        length >= sizeof(path) - 1 || path[0] != '/' || strlen(path) != length ||
        napi_get_value_int32(env, args[1], &api) != napi_ok ||
        napi_get_value_string_utf8(env, args[2], NULL, 0, &length) != napi_ok || length >= capacity ||
        !(request = malloc(length + 1)) || !(out = malloc(capacity)) ||
        napi_get_value_string_utf8(env, args[2], request, length + 1, &length) != napi_ok ||
        strlen(request) != length || !funclash_settings(path, api, request, out, capacity) ||
        napi_create_string_utf8(env, out, NAPI_AUTO_LENGTH, &result) != napi_ok) {
        napi_throw_error(env, NULL, "Settings unavailable");
        result = NULL;
    }
    free(out);
    free(request);
    return result;
}

static napi_value close_host(napi_env env, napi_callback_info info) {
    size_t count = 1, length;
    napi_value arg;
    char link[128];
    if (napi_get_cb_info(env, info, &count, &arg, NULL, NULL) != napi_ok || count != 1 ||
        napi_get_value_string_utf8(env, arg, link, sizeof(link), &length) != napi_ok ||
        length == 0 || length >= sizeof(link) - 1 || strlen(link) != length) {
        napi_throw_error(env, NULL, "Invalid local session");
        return NULL;
    }
    funclash_close(link);
    napi_value value;
    napi_get_undefined(env, &value);
    return value;
}

static napi_value vpn_panel(napi_env env, napi_callback_info info) {
    size_t count = 1, length;
    napi_value arg, result;
    char path[4096], link[128];
    if (napi_get_cb_info(env, info, &count, &arg, NULL, NULL) != napi_ok || count != 1 ||
        napi_get_value_string_utf8(env, arg, path, sizeof(path), &length) != napi_ok ||
        length >= sizeof(path) - 1 || path[0] != '/' || strlen(path) != length ||
        !funclash_vpn_panel(path, link)) {
        link[0] = 0;
    }
    napi_create_string_utf8(env, link, NAPI_AUTO_LENGTH, &result);
    return result;
}

static napi_value network_changed(napi_env env, napi_callback_info info) {
    funclash_network_changed();
    napi_value result;
    napi_get_undefined(env, &result);
    return result;
}

static napi_value alive(napi_env env, napi_callback_info info) {
    napi_value result;
    napi_get_boolean(env, funclash_alive(), &result);
    return result;
}

static napi_value init(napi_env env, napi_value exports) {
    napi_property_descriptor properties[] = {
        {.utf8name = "settings", .method = settings},
        {.utf8name = "open", .method = open_host},
        {.utf8name = "close", .method = close_host},
        {.utf8name = "vpnPanel", .method = vpn_panel},
        {.utf8name = "networkChanged", .method = network_changed},
        {.utf8name = "alive", .method = alive},
    };
    return napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties) == napi_ok ? exports : NULL;
}

static napi_module module = {.nm_version = 1, .nm_register_func = init, .nm_modname = "funclash"};
__attribute__((constructor)) static void register_host(void) {
    napi_module_register(&module);
}
