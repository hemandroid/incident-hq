#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>

#include "cart.h"
#include "incident_native.h"

#if defined(__APPLE__)
static constexpr const char* kPlatform = "macos";
#else
static constexpr const char* kPlatform = "linux";
#endif

// Where each OS keeps per-user app data; empty when it cannot be found. Windows is added with
// its port.
static std::string DatabaseDir() {
  const char* home = std::getenv("HOME");
  const bool has_home = home && *home;
#if defined(__APPLE__)
  if (!has_home) return "";
  return std::string(home) + "/Library/Application Support/cpp_nimbus/crashpad";
#else
  const char* xdg = std::getenv("XDG_DATA_HOME");
  // The XDG spec ignores a relative path; HOME is needed only when XDG_DATA_HOME is unusable.
  if (xdg && *xdg == '/') return std::string(xdg) + "/cpp_nimbus/crashpad";
  if (!has_home) return "";
  return std::string(home) + "/.local/share/cpp_nimbus/crashpad";
#endif
}

int main(int argc, char** argv) {
  const char* endpoint = std::getenv("INCIDENT_ENDPOINT");
  const char* token = std::getenv("INCIDENT_APP_TOKEN");
  if (!endpoint || !*endpoint || !token || !*token) {
    std::fprintf(stderr, "Set INCIDENT_ENDPOINT and INCIDENT_APP_TOKEN.\n");
    return 2;
  }
  const std::string db = DatabaseDir();
  if (db.empty()) {
    std::fprintf(stderr, "Set HOME (or XDG_DATA_HOME on Linux).\n");
    return 2;
  }
  // Crashpad creates only the last folder.
  std::error_code ec;
  std::filesystem::create_directories(db, ec);
  if (ec) {
    std::fprintf(stderr, "cannot create %s: %s\n", db.c_str(), ec.message().c_str());
    return 2;
  }
  const incident_native_config config = {endpoint, token, APP_VERSION, COMMIT_SHA, kPlatform, db.c_str(), nullptr};
  const int status = incident_native_start(&config);
  if (status != INCIDENT_NATIVE_OK) {
    std::fprintf(stderr, "crash capture not started: %d\n", status);
  }

  if (argc > 1) {
    if (std::strcmp(argv[1], "checkout") == 0) return nimbus::Cart().checkout();
    if (std::strcmp(argv[1], "sync") == 0) nimbus::Inventory::sync();
    std::fprintf(stderr, "usage: cpp_nimbus [checkout|sync]\n");
    return 2;
  }
  if (incident_native_flush(15000) == INCIDENT_NATIVE_OK) {
    std::puts("Uploaded pending crash reports.");
    return 0;
  }
  std::puts("Upload still running.");
  return 1;
}
