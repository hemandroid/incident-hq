#include "internal.h"

#include <cstdio>
#include <filesystem>
#include <fstream>

namespace incident_native::internal {
namespace {

bool IsLowerHex(char c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'); }

}  // namespace

std::string JsonEscape(const std::string& s) {
  std::string out;
  for (unsigned char c : s) {
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (c < 0x20) {
          char buf[7];
          std::snprintf(buf, sizeof buf, "\\u%04x", c);
          out += buf;
        } else {
          out += static_cast<char>(c);
        }
    }
  }
  return out;
}

std::string IsoUtc(int64_t ms) {
  int64_t secs = ms / 1000, rem = ms % 1000;
  if (rem < 0) { rem += 1000; --secs; }
  int64_t days = secs / 86400, tod = secs % 86400;
  if (tod < 0) { tod += 86400; --days; }
  // Days to civil date (Howard Hinnant's algorithm): no timegm, so it ports to Windows.
  days += 719468;
  const int64_t era = (days >= 0 ? days : days - 146096) / 146097;
  const int64_t doe = days - era * 146097;
  const int64_t yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
  const int64_t doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
  const int64_t mp = (5 * doy + 2) / 153;
  const int64_t day = doy - (153 * mp + 2) / 5 + 1;
  const int64_t month = mp < 10 ? mp + 3 : mp - 9;
  const int64_t year = yoe + era * 400 + (month <= 2);
  char buf[64];  // Sized for any int64 input, so the compiler sees no truncation.
  std::snprintf(buf, sizeof buf, "%04lld-%02lld-%02lldT%02lld:%02lld:%02lld.%03lldZ",
                static_cast<long long>(year), static_cast<long long>(month),
                static_cast<long long>(day), static_cast<long long>(tod / 3600),
                static_cast<long long>(tod % 3600 / 60), static_cast<long long>(tod % 60),
                static_cast<long long>(rem));
  return buf;
}

bool SafeEndpoint(const std::string& url) {
  const auto scheme_end = url.find("://");
  if (scheme_end == std::string::npos) return false;
  const std::string scheme = url.substr(0, scheme_end);
  const auto host_start = scheme_end + 3;
  const auto auth_end = url.find_first_of("/?#", host_start);
  const std::string authority = url.substr(host_start, auth_end - host_start);
  if (authority.empty() || authority.find('@') != std::string::npos) return false;
  if (!SafeToken(url) || url.find_first_of(" \t") != std::string::npos) return false;
  if (scheme == "https") return true;
  if (scheme != "http") return false;
  const std::string host = authority.substr(0, authority.find(':'));
  return host == "127.0.0.1" || host == "localhost" || host == "10.0.2.2";
}

bool SafeToken(const std::string& s) {
  return s.find_first_not_of(" \t\r\n") != std::string::npos &&
         s.find_first_of("\r\n") == std::string::npos;
}

std::string SiblingUrl(const std::string& endpoint, const std::string& name) {
  const auto scheme_end = endpoint.find("://");
  const auto path_start =
      scheme_end == std::string::npos ? std::string::npos : endpoint.find('/', scheme_end + 3);
  if (path_start == std::string::npos) return endpoint + "/" + name;
  return endpoint.substr(0, endpoint.rfind('/') + 1) + name;
}

std::string ParseMinidumpId(const std::string& body) {
  static const std::string key = "\"minidump\"";
  auto pos = body.find(key);
  if (pos == std::string::npos) return "";
  pos += key.size();
  auto skip_space = [&] { while (pos < body.size() && (body[pos] == ' ' || body[pos] == '\t' ||
                                                       body[pos] == '\n' || body[pos] == '\r')) ++pos; };
  skip_space();
  if (pos >= body.size() || body[pos++] != ':') return "";
  skip_space();
  if (pos >= body.size() || body[pos++] != '"') return "";
  const std::string id = body.substr(pos, 32);
  if (id.size() != 32 || pos + 32 >= body.size() || body[pos + 32] != '"') return "";
  for (char c : id) if (!IsLowerHex(c)) return "";
  return id;
}

std::string IncidentJson(const PendingReport& report, const std::string& minidump_id,
                         const std::string& platform) {
  return "[{\"schema\":2,\"runtime\":\"native\",\"id\":\"" + JsonEscape(report.uuid) +
         "\",\"captured_at\":\"" + IsoUtc(report.created_at_ms) +
         "\",\"source\":\"nativeCrash\",\"error\":\"Native crash\",\"stack_trace\":\"\"" +
         ",\"app_version\":\"" + JsonEscape(report.build.app_version) +
         "\",\"commit_sha\":\"" + JsonEscape(report.build.commit_sha) +
         "\",\"platform\":\"" + JsonEscape(platform) +
         "\",\"context\":{\"minidump\":\"" + JsonEscape(minidump_id) + "\"}}]";
}

BuildInfo ReadLastBuild(const std::string& path) {
  BuildInfo build;
  std::ifstream in(path);
  if (!std::getline(in, build.app_version) || !std::getline(in, build.commit_sha)) return {};
  return build;
}

bool StageLastBuild(const std::string& path, const BuildInfo& build) {
  std::ofstream out(path + ".tmp", std::ios::trunc);
  out << build.app_version << '\n' << build.commit_sha << '\n';
  return static_cast<bool>(out.flush());
}

bool CommitLastBuild(const std::string& path) {
  std::error_code ec;
  std::filesystem::rename(path + ".tmp", path, ec);
  return !ec;
}

}  // namespace incident_native::internal
