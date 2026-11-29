import Foundation

public enum IncidentConfigError: Error, Equatable {
    case blank(String)
    case invalidEndpoint
    case nonPositive(String)
}

public struct IncidentConfig {
    public let endpoint: URL
    public let appToken: String
    public let appVersion: String
    public let commitSha: String
    public let captureHangs: Bool
    public let hangThresholdMs: Int
    /// Attaches a masked PNG of the key window to each incident. Off by default.
    public let captureScreenshots: Bool

    public init(endpoint: String, appToken: String, appVersion: String, commitSha: String,
                captureHangs: Bool = true, hangThresholdMs: Int = 2_000,
                captureScreenshots: Bool = false) throws {
        let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedEndpoint.isEmpty { throw IncidentConfigError.blank("endpoint") }
        if appToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw IncidentConfigError.blank("appToken")
        }
        // Only http(s) with a host: the token is sent as a bearer header, so no other scheme may carry it.
        guard let url = URL(string: trimmedEndpoint),
              ["http", "https"].contains(url.scheme?.lowercased()),
              !(url.host ?? "").isEmpty
        else { throw IncidentConfigError.invalidEndpoint }
        if hangThresholdMs <= 0 { throw IncidentConfigError.nonPositive("hangThresholdMs") }
        self.endpoint = url
        self.appToken = appToken
        self.appVersion = appVersion
        self.commitSha = commitSha
        self.captureHangs = captureHangs
        self.hangThresholdMs = hangThresholdMs
        self.captureScreenshots = captureScreenshots
    }
}
