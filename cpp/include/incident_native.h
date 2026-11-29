#ifndef INCIDENT_NATIVE_H_
#define INCIDENT_NATIVE_H_
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

#define INCIDENT_NATIVE_OK 0
#define INCIDENT_NATIVE_EINVAL (-1)   /* bad or missing config field */
#define INCIDENT_NATIVE_EHANDLER (-2) /* Crashpad handler or database failed */
#define INCIDENT_NATIVE_ESTATE (-3)   /* already started, not started, or still busy */

typedef struct incident_native_config {
  const char* endpoint;     /* ingest URL; desktop uploads use its sibling /minidump. Ignored on Android. */
  const char* app_token;    /* Bearer token. Never given to the handler. Ignored on Android. */
  const char* app_version;  /* required */
  const char* commit_sha;   /* required; selects releases/<sha>/ on the server */
  const char* platform;     /* "macos" | "linux" | "windows" | "android" */
  const char* database_dir; /* required; app-private and writable */
  const char* handler_path; /* desktop: crashpad_handler, NULL = next to the running executable.
                               Android: the handler trampoline library, as <apk>!/lib/<abi>/<name>. */
} incident_native_config;

typedef void (*incident_native_report_fn)(void* user, const char* uuid, const char* minidump_path,
                                          int64_t created_at_ms, const char* app_version,
                                          const char* commit_sha);

int incident_native_start(const incident_native_config* config);
int incident_native_for_each_pending(incident_native_report_fn fn, void* user); /* count, or ESTATE */
int incident_native_delete(const char* uuid);                                   /* OK or EINVAL */
int incident_native_flush(int timeout_ms); /* desktop: OK when the startup upload finished, else ESTATE */

#ifdef __cplusplus
}
#endif
#endif
