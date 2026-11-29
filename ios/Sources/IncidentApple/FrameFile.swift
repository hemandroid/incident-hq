import Foundation

/// One masked frame, sealed with the queue's cipher. The modification date is when the screen last
/// looked like this, so unchanged pixels only move the date and never rewrite the file.
final class FrameFile {
    struct Frame {
        let png: Data
        let capturedAt: Date
    }

    private let url: URL
    private let cipher: PayloadCipher
    private let lock = NSLock()

    init(url: URL, cipher: PayloadCipher) {
        self.url = url
        self.cipher = cipher
    }

    func write(_ png: Data, at date: Date) throws {
        lock.lock(); defer { lock.unlock() }
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        try cipher.seal(png).write(to: url, options: options)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    func touch(at date: Date) {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    func read() -> Frame? {
        lock.lock(); defer { lock.unlock() }
        return readUnlocked()
    }

    func take() -> Frame? {
        lock.lock(); defer { lock.unlock() }
        defer { try? FileManager.default.removeItem(at: url) }
        return readUnlocked()
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: url)
    }

    private func readUnlocked() -> Frame? {
        guard let sealed = try? Data(contentsOf: url) else { return nil }
        guard let png = try? cipher.open(sealed),
              let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        else {
            // Unreadable (corrupt or key lost): it can never be shown, so drop it.
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return Frame(png: png, capturedAt: date)
    }
}

/// Picks the screenshot for one incident. Never throws: a screenshot problem never costs the incident.
final class Screenshots {
    /// Refreshed on the main thread while the app is active.
    let last: FrameFile
    /// Written by the NSException handler just before PLCrashReporter records the crash.
    let crash: FrameFile

    init(directory: URL, cipher: PayloadCipher) {
        last = FrameFile(url: directory.appendingPathComponent("last-frame.bin"), cipher: cipher)
        crash = FrameFile(url: directory.appendingPathComponent("crash-frame.bin"), cipher: cipher)
    }

    /// Handled reports: the exact frame, else a recent last frame. A refused screen also deletes the last frame.
    func exactOrLast(_ exact: ExactFrame, failureAt: Date) -> [String: Any]? {
        switch exact {
        case .png(let png): return Screenshot.entry(png)
        case .refused: last.clear(); return nil
        case .failed: return lastFrame(failureAt: failureAt)
        }
    }

    /// The last frame, if it is recent enough.
    func lastFrame(failureAt: Date) -> [String: Any]? { stale(last.read(), failureAt: failureAt) }

    /// Last launch's crash report: the crash frame if one was written, else the last frame. Consumes both.
    func forPendingCrash(crashedAt: Date) -> [String: Any]? {
        let exact = crash.take(), previous = last.take()
        if let exact { return Screenshot.entry(exact.png) }
        return stale(previous, failureAt: crashedAt)
    }

    func clearAll() {
        last.clear()
        crash.clear()
    }

    /// `frame` as a last-frame entry, if it is recent enough for a failure at `failureAt`.
    func stale(_ frame: FrameFile.Frame?, failureAt: Date) -> [String: Any]? {
        guard let frame, Screenshot.usable(frame.capturedAt, failureAt: failureAt) else { return nil }
        return Screenshot.entry(frame.png, staleCapturedAt: frame.capturedAt)
    }
}
