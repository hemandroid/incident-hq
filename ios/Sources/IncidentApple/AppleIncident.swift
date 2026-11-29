import Foundation

enum AppleIncident {
    #if os(iOS)
    static let platform = "ios"
    #else
    static let platform = "macos"
    #endif

    static func isoUtc(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func build(error: String, stackTrace: String, source: String, appVersion: String,
                      commitSha: String, context: [String: Any], capturedAt: Date,
                      id: String = UUID().uuidString.lowercased()) -> [String: Any] {
        [
            "schema": 2,
            "runtime": "apple",
            "id": id,
            "captured_at": isoUtc(capturedAt),
            "source": source,
            "error": error,
            "stack_trace": stackTrace,
            "app_version": appVersion,
            "commit_sha": commitSha,
            "platform": platform,
            "context": context,
        ]
    }
}
