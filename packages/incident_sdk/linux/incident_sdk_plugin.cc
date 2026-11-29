#include "include/incident_sdk/incident_sdk_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <glib/gstdio.h>

#include <cstring>

#ifdef INCIDENT_NATIVE_CAPTURE
#include "incident_native.h"
#endif

#define INCIDENT_SDK_PLUGIN(obj) \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), incident_sdk_plugin_get_type(), IncidentSdkPlugin))

struct _IncidentSdkPlugin {
  GObject parent_instance;
};

G_DEFINE_TYPE(IncidentSdkPlugin, incident_sdk_plugin, g_object_get_type())

#ifdef INCIDENT_NATIVE_CAPTURE
static FlMethodResponse* error_response(const char* code, const char* message) {
  return FL_METHOD_RESPONSE(fl_method_error_response_new(code, message, nullptr));
}

static const char* string_arg(FlValue* args, const char* key) {
  FlValue* value = fl_value_lookup_string(args, key);
  return value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_STRING
             ? fl_value_get_string(value)
             : "";
}

static FlMethodResponse* start_native(FlValue* args) {
  if (fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return error_response("invalid_config", "init expects a map of arguments");
  }
  // Per user and per app, never world-readable: minidumps hold process memory.
  g_autofree gchar* database_dir = g_build_filename(
      g_get_user_data_dir(), g_get_prgname() != nullptr ? g_get_prgname() : "app", "incident",
      "crashpad", nullptr);
  if (g_mkdir_with_parents(database_dir, 0700) != 0) {
    return error_response("init_failed", "cannot create the crash database directory");
  }

  incident_native_config config = {};
  config.endpoint = string_arg(args, "endpoint");
  config.app_token = string_arg(args, "appToken");
  config.app_version = string_arg(args, "appVersion");
  config.commit_sha = string_arg(args, "commitSha");
  config.platform = "linux";
  config.database_dir = database_dir;
  config.handler_path = nullptr;  // crashpad_handler sits next to the runner executable

  // ESTATE: already started (Dart hot restart, or the host app started it): not a failure.
  const int status = incident_native_start(&config);
  if (status == INCIDENT_NATIVE_OK || status == INCIDENT_NATIVE_ESTATE) {
    return FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_bool(TRUE)));
  }
  g_autofree gchar* message = g_strdup_printf("incident_native_start returned %d", status);
  return error_response(status == INCIDENT_NATIVE_EINVAL ? "invalid_config" : "init_failed",
                        message);
}
#endif

static void incident_sdk_plugin_handle_method_call(IncidentSdkPlugin* self,
                                                   FlMethodCall* method_call) {
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(fl_method_call_get_name(method_call), "init") != 0) {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  } else {
#ifdef INCIDENT_NATIVE_CAPTURE
    response = start_native(fl_method_call_get_args(method_call));
#else
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_bool(TRUE)));
#endif
  }
  fl_method_call_respond(method_call, response, nullptr);
}

static void incident_sdk_plugin_class_init(IncidentSdkPluginClass* klass) {}

static void incident_sdk_plugin_init(IncidentSdkPlugin* self) {}

static void method_call_cb(FlMethodChannel* channel, FlMethodCall* method_call, gpointer user_data) {
  incident_sdk_plugin_handle_method_call(INCIDENT_SDK_PLUGIN(user_data), method_call);
}

void incident_sdk_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  IncidentSdkPlugin* plugin =
      INCIDENT_SDK_PLUGIN(g_object_new(incident_sdk_plugin_get_type(), nullptr));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel =
      fl_method_channel_new(fl_plugin_registrar_get_messenger(registrar), "dev.incident/native",
                            FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, method_call_cb, g_object_ref(plugin),
                                            g_object_unref);
  g_object_unref(plugin);
}
