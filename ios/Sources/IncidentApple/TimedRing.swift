import Foundation

/// Newest-`capacity` ring of timestamped strings; breadcrumbs and screens share the shape Android sends.
final class TimedRing {
    private let capacity: Int
    private let key: String
    private let lock = NSLock()
    private var entries: [[String: String]] = []

    init(capacity: Int, key: String) {
        self.capacity = capacity
        self.key = key
    }

    func add(_ value: String, now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        entries.append(["t": AppleIncident.isoUtc(now), key: value])
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    func snapshot() -> [[String: String]] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }
}
