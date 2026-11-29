#include "incident_native.h"

#include <filesystem>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <system_error>
#include <vector>

#include "base/files/file_path.h"
#include "client/crash_report_database.h"
#include "client/crashpad_client.h"
#include "client/prune_crash_reports.h"
#include "client/settings.h"
#include "internal.h"
#include "util/misc/uuid.h"
#if !defined(__ANDROID__)
#include "util/misc/paths.h"
#endif

namespace {

using incident_native::internal::BuildInfo;
using incident_native::internal::SafeEndpoint;
using incident_native::internal::SafeToken;

constexpr int kMaxReportAgeDays = 7;

struct State {
  std::mutex mutex;
  bool started = false;
  std::unique_ptr<crashpad::CrashReportDatabase> database;
  crashpad::CrashpadClient client;  // Must outlive start: it owns the handler connection.
  BuildInfo pending_build;          // The build that wrote the reports now pending.
};

State& GetState() {
  static State* state = new State;  // Never destroyed: crash handling may outlive static teardown.
  return *state;
}

bool Valid(const char* s) { return s != nullptr && SafeToken(s); }

#if defined(__ANDROID__)
constexpr bool kDesktop = false;
#else
constexpr bool kDesktop = true;
#endif

}  // namespace

extern "C" int incident_native_start(const incident_native_config* config) {
  if (config == nullptr || !Valid(config->app_version) || !Valid(config->commit_sha) ||
      !Valid(config->platform) || !Valid(config->database_dir)) {
    return INCIDENT_NATIVE_EINVAL;
  }
  if (kDesktop && (config->endpoint == nullptr || !SafeEndpoint(config->endpoint) ||
                   !Valid(config->app_token))) {
    return INCIDENT_NATIVE_EINVAL;
  }
  // Android has no executable dir to find the handler in, so the path is required there.
  if (config->handler_path == nullptr ? !kDesktop : !Valid(config->handler_path)) {
    return INCIDENT_NATIVE_EINVAL;
  }

  State& state = GetState();
  std::lock_guard<std::mutex> lock(state.mutex);
  if (state.started) return INCIDENT_NATIVE_ESTATE;

  const base::FilePath db_path(config->database_dir);
  auto database = crashpad::CrashReportDatabase::Initialize(db_path);
  if (!database || !database->GetSettings()->SetUploadsEnabled(false)) {
    return INCIDENT_NATIVE_EHANDLER;
  }
  crashpad::AgePruneCondition prune_condition(kMaxReportAgeDays);
  crashpad::PruneCrashReportDatabase(database.get(), &prune_condition);

#if !defined(__ANDROID__)
  // Resolved before staging, so every failure after StageLastBuild is the handler start itself.
  base::FilePath handler;
  if (config->handler_path != nullptr) {
    handler = base::FilePath(config->handler_path);
  } else {
    base::FilePath exe;
    if (!crashpad::Paths::Executable(&exe)) return INCIDENT_NATIVE_EHANDLER;
    handler = exe.DirName().Append("crashpad_handler");
  }
#endif

  const std::string last_build_path = db_path.Append("last-build").value();
  const BuildInfo current{config->app_version, config->commit_sha};
  const std::string staged_path = last_build_path + ".tmp";
  // last-build.tmp is the in-flight marker: it outlives only a start whose handler went live,
  // so its build owns the pending dumps even when the rename never landed. An absent or partial
  // marker reads as empty fields, so no existence check (which could throw) is needed.
  // ponytail: a kill between staging and the handler going live still mislabels one run; closing
  // that needs a handler-side acknowledgement.
  BuildInfo previous = incident_native::internal::ReadLastBuild(staged_path);
  if (previous.app_version.empty() || previous.commit_sha.empty()) {
    previous = incident_native::internal::ReadLastBuild(last_build_path);
  }
  if (previous.app_version.empty() || previous.commit_sha.empty()) previous = current;
  std::error_code ec;
  // Staged before the handler starts, so an unwritable directory fails with no side effects.
  // A failed write can leave a partial marker, which is dropped like any other failure's.
  if (!incident_native::internal::StageLastBuild(last_build_path, current)) {
    std::filesystem::remove(staged_path, ec);
    return INCIDENT_NATIVE_EHANDLER;
  }

  // The app token and endpoint never reach the handler: it gets an empty URL, so it cannot upload.
  const std::map<std::string, std::string> annotations = {
      {"app_version", config->app_version},
      {"commit_sha", config->commit_sha},
      {"platform", config->platform},
  };
  const std::vector<std::string> arguments = {"--no-rate-limit"};
  bool ok;
#if defined(__ANDROID__)
  // The trampoline loads libcrashpad_handler.so from the directory in LD_LIBRARY_PATH.
  const std::string trampoline = config->handler_path;
  const std::vector<std::string> env = {
      "LD_LIBRARY_PATH=" + trampoline.substr(0, trampoline.rfind('/'))};
  ok = state.client.StartHandlerWithLinkerAtCrash(trampoline, "libcrashpad_handler.so",
                                                  /*is_64_bit=*/true, &env, db_path, db_path, "",
                                                  annotations, arguments);
#else
  // Linux forks before it execs, so StartHandler reports success for a missing handler.
  ok = std::filesystem::is_regular_file(handler.value(), ec) &&
       state.client.StartHandler(handler, db_path, db_path, "", annotations, arguments,
                                 /*restartable=*/true, /*asynchronous_start=*/false);
#endif
  // A failed start must drop the marker, or a retry would read this build as the previous one.
  if (!ok) {
    std::filesystem::remove(staged_path, ec);
    return INCIDENT_NATIVE_EHANDLER;
  }
  // The handler is live, so start has succeeded even if the commit fails: a retry would start a
  // second handler on the same client. The surviving .tmp is read as the previous build next start.
  incident_native::internal::CommitLastBuild(last_build_path);

  state.database = std::move(database);
  state.pending_build = previous;
  state.started = true;
#if !defined(__ANDROID__)
  incident_native::internal::StartUpload(config->endpoint, config->app_token, config->platform);
#endif
  return INCIDENT_NATIVE_OK;
}

extern "C" int incident_native_for_each_pending(incident_native_report_fn fn, void* user) {
  State& state = GetState();
  std::vector<crashpad::CrashReportDatabase::Report> reports;
  BuildInfo build;
  {
    std::lock_guard<std::mutex> lock(state.mutex);
    if (!state.started) return INCIDENT_NATIVE_ESTATE;
    if (state.database->GetPendingReports(&reports) !=
        crashpad::CrashReportDatabase::kNoError) {
      return INCIDENT_NATIVE_EHANDLER;
    }
    build = state.pending_build;
  }
  if (fn == nullptr) return INCIDENT_NATIVE_EINVAL;
  // The lock is released first so a callback may call incident_native_delete.
  for (const auto& report : reports) {
    fn(user, report.uuid.ToString().c_str(), report.file_path.value().c_str(),
       static_cast<int64_t>(report.creation_time) * 1000, build.app_version.c_str(),
       build.commit_sha.c_str());
  }
  return static_cast<int>(reports.size());
}

extern "C" int incident_native_delete(const char* uuid) {
  crashpad::UUID id;
  if (uuid == nullptr || !id.InitializeFromString(uuid)) return INCIDENT_NATIVE_EINVAL;
  State& state = GetState();
  std::lock_guard<std::mutex> lock(state.mutex);
  if (!state.started) return INCIDENT_NATIVE_ESTATE;
  switch (state.database->DeleteReport(id)) {
    case crashpad::CrashReportDatabase::kNoError:
    case crashpad::CrashReportDatabase::kReportNotFound:  // Already gone: deleting twice is fine.
      return INCIDENT_NATIVE_OK;
    default:
      return INCIDENT_NATIVE_EHANDLER;
  }
}

extern "C" int incident_native_flush(int timeout_ms) {
  State& state = GetState();
  {
    std::lock_guard<std::mutex> lock(state.mutex);
    if (!state.started) return INCIDENT_NATIVE_ESTATE;
  }
#if defined(__ANDROID__)
  (void)timeout_ms;  // No upload thread on Android: the Kotlin side uploads.
  return INCIDENT_NATIVE_OK;
#else
  // The lock is released first: the upload thread takes it to list and delete reports.
  return incident_native::internal::WaitUpload(timeout_ms) ? INCIDENT_NATIVE_OK
                                                           : INCIDENT_NATIVE_ESTATE;
#endif
}
