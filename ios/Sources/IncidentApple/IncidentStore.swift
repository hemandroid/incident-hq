import Foundation

/// Encrypted file queue: one sealed JSON file per incident, names sort in write order.
final class IncidentStore {
    private let directory: URL
    private let cipher: PayloadCipher
    private let maxFiles: Int
    private let lock = NSLock()
    private var lastMillis: Int64 = 0

    init(directory: URL, cipher: PayloadCipher, maxFiles: Int = 50) throws {
        self.directory = directory
        self.cipher = cipher
        self.maxFiles = maxFiles
        try Self.prepareDirectory(directory)
    }

    /// Creates `url` and keeps it out of iCloud and device backups: queued incidents are device-local.
    static func prepareDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var excluded = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try excluded.setResourceValues(values)
    }

    func write(_ incident: [String: Any]) throws {
        // JSONSerialization raises an Objective-C exception (uncatchable in Swift) on invalid input.
        guard JSONSerialization.isValidJSONObject(incident) else { throw CocoaError(.coderInvalidValue) }
        let sealed = try cipher.seal(JSONSerialization.data(withJSONObject: incident))
        let millis = nextMillis()
        let name = String(format: "%013lld", millis) + "-" + UUID().uuidString.lowercased() + ".inc"
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        try sealed.write(to: directory.appendingPathComponent(name), options: options)
        delete(Array(incidentFiles().dropLast(maxFiles)))
    }

    /// Strictly increasing, so two writes in one millisecond still sort in write order.
    private func nextMillis() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        lastMillis = max(Int64(Date().timeIntervalSince1970 * 1000), lastMillis + 1)
        return lastMillis
    }

    func readAll() -> [(URL, [String: Any])] {
        incidentFiles().compactMap { url in
            // A failed read can be temporary (file protection while locked): keep the file.
            guard let sealed = try? Data(contentsOf: url) else { return nil }
            guard let plain = try? cipher.open(sealed),
                  let json = try? JSONSerialization.jsonObject(with: plain) as? [String: Any]
            else {
                // Unreadable (corrupt or key lost): it can never upload, so drop it rather than retry forever.
                try? FileManager.default.removeItem(at: url)
                return nil
            }
            return (url, json)
        }
    }

    func delete(_ files: [URL]) {
        for file in files { try? FileManager.default.removeItem(at: file) }
    }

    private func incidentFiles() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "inc" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
