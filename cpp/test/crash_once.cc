// Test-only: `crash` starts the core and dies; `upload` starts it and waits for the startup upload.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "incident_native.h"

int main(int argc, char** argv) {
  if (argc != 2 || (strcmp(argv[1], "crash") != 0 && strcmp(argv[1], "upload") != 0)) {
    fprintf(stderr, "usage: crash_once crash|upload\n");
    return 2;
  }
  // No default: a test run must never touch a real data folder.
  const char* db = getenv("INCIDENT_DB_DIR");
  if (db == nullptr || *db == '\0') {
    fprintf(stderr, "INCIDENT_DB_DIR is not set\n");
    return 2;
  }
  const incident_native_config config = {getenv("INCIDENT_ENDPOINT"), getenv("INCIDENT_APP_TOKEN"),
                                         "1.0.0", "e2e0sha", "macos", db, nullptr};
  if (incident_native_start(&config) != INCIDENT_NATIVE_OK) {
    fprintf(stderr, "incident_native_start failed\n");
    return 3;
  }
  if (strcmp(argv[1], "crash") == 0) {
    *static_cast<volatile int*>(nullptr) = 1;
    return 0;
  }
  return incident_native_flush(15000) == INCIDENT_NATIVE_OK ? 0 : 1;
}
