#ifndef INCIDENT_NATIVE_INTERNAL_H_
#define INCIDENT_NATIVE_INTERNAL_H_
#include <stdint.h>

#include <string>

namespace incident_native::internal {

struct BuildInfo {
  std::string app_version, commit_sha;
};

struct PendingReport {
  std::string uuid;
  int64_t created_at_ms;
  BuildInfo build;
};

std::string JsonEscape(const std::string& s);
std::string IsoUtc(int64_t ms);

// https, or http only for loopback and the Android emulator host; no userinfo.
bool SafeEndpoint(const std::string& url);
// Non-blank and one line: also guards the last-build file and HTTP headers.
bool SafeToken(const std::string& s);
std::string SiblingUrl(const std::string& endpoint, const std::string& name);
// The "minidump" value of the server's reply, only when it is 32 lowercase hex.
std::string ParseMinidumpId(const std::string& body);
// One-element JSON array in incident format v2.
std::string IncidentJson(const PendingReport& report, const std::string& minidump_id,
                         const std::string& platform);

// An absent or malformed file reads as empty fields.
BuildInfo ReadLastBuild(const std::string& path);
// Writes `path`.tmp; CommitLastBuild renames it over `path`. Two steps so a caller can
// fail before any side effect and commit only once that side effect has happened.
bool StageLastBuild(const std::string& path, const BuildInfo& build);
bool CommitLastBuild(const std::string& path);

// Desktop only. Uploads every pending report on a background thread, using the public C API.
void StartUpload(std::string endpoint, std::string token, std::string platform);
// True when the upload finished (or never started) within the timeout.
bool WaitUpload(int timeout_ms);

}  // namespace incident_native::internal
#endif
