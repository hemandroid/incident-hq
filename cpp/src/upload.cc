#include <algorithm>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <future>
#include <iterator>
#include <memory>
#include <string>
#include <system_error>
#include <vector>

#include "incident_native.h"
#include "internal.h"
#include "util/net/http_body.h"
#include "util/net/http_transport.h"

namespace incident_native::internal {
namespace {

constexpr uintmax_t kMaxDumpBytes = 10 * 1024 * 1024;  // The server refuses more.
constexpr double kTimeoutSeconds = 20.0;

struct Pending {
  PendingReport report;
  std::string path;
};

void Collect(void* user, const char* uuid, const char* path, int64_t created_at_ms,
             const char* app_version, const char* commit_sha) {
  static_cast<std::vector<Pending>*>(user)->push_back(
      {{uuid, created_at_ms, {app_version, commit_sha}}, path});
}

// HTTPTransport succeeds only on 200-203 and gives no status, so callers cannot tell a refused
// dump from a network error.
bool Post(const std::string& url, const std::string& token, const char* content_type,
          const std::string& body, std::string* reply) {
  auto transport = crashpad::HTTPTransport::Create();
  transport->SetURL(url);
  transport->SetMethod("POST");
  transport->SetHeader("Content-Type", content_type);
  transport->SetHeader("Authorization", "Bearer " + token);
  transport->SetBodyStream(std::make_unique<crashpad::StringHTTPBodyStream>(body));
  transport->SetTimeout(kTimeoutSeconds);
  return transport->ExecuteSynchronously(reply);
}

// Oldest first; the first failure ends the run so the remaining reports retry next launch.
// ponytail: HTTPTransport reports only 200 vs not-200, so a permanently rejected dump retries each
// launch until the 7-day prune.
void UploadAll(const std::string& endpoint, const std::string& token,
               const std::string& platform) {
  std::vector<Pending> pending;
  if (incident_native_for_each_pending(Collect, &pending) <= 0) return;
  std::sort(pending.begin(), pending.end(), [](const Pending& a, const Pending& b) {
    return a.report.created_at_ms < b.report.created_at_ms;
  });
  const std::string dump_url = SiblingUrl(endpoint, "minidump");
  for (const Pending& p : pending) {
    std::error_code ec;
    const uintmax_t size = std::filesystem::file_size(p.path, ec);
    if (ec) return;
    if (size > kMaxDumpBytes) {
      incident_native_delete(p.report.uuid.c_str());
      continue;
    }
    std::ifstream file(p.path, std::ios::binary);
    const std::string dump((std::istreambuf_iterator<char>(file)), {});
    if (dump.size() != size) return;

    std::string reply;
    if (!Post(dump_url, token, "application/octet-stream", dump, &reply)) return;
    const std::string id = ParseMinidumpId(reply);
    if (id.empty()) return;
    // Never null: the libcurl transport (Linux) clears the reply without a null check.
    std::string ignored;
    if (!Post(endpoint, token, "application/json", IncidentJson(p.report, id, platform), &ignored)) {
      return;
    }
    incident_native_delete(p.report.uuid.c_str());
  }
}

// Leaked: a std::async future joins in its destructor, which must not block process exit.
std::future<void>& Upload() {
  static auto* upload = new std::future<void>;
  return *upload;
}

}  // namespace

void StartUpload(std::string endpoint, std::string token, std::string platform) {
  Upload() = std::async(std::launch::async, [endpoint, token, platform] {
    UploadAll(endpoint, token, platform);
  });
}

bool WaitUpload(int timeout_ms) {
  auto& upload = Upload();
  return !upload.valid() ||
         upload.wait_for(std::chrono::milliseconds(timeout_ms)) == std::future_status::ready;
}

}  // namespace incident_native::internal
