import Foundation
import os

public enum IncidentStartError: Error {
    case keychain(OSStatus)
    case crashReporter(String)
    case storage(String)
}

public enum IncidentSDK {
    private final class Runtime {
        let config: IncidentConfig
        let store: IncidentStore
        let uploader: Uploader
        let capture: CrashCapture
        let breadcrumbs = TimedRing(capacity: 50, key: "m")
        let screens = TimedRing(capacity: 20, key: "screen")
        private let contextQueue = DispatchQueue(label: "dev.incident.context")
        var watchdog: HangWatchdog?

        init(config: IncidentConfig, store: IncidentStore, uploader: Uploader, capture: CrashCapture) {
            self.config = config
            self.store = store
            self.uploader = uploader
            self.capture = capture
        }

        func context() -> [String: Any] {
            ["device": DeviceInfo.snapshot(), "routes": screens.snapshot(), "breadcrumbs": breadcrumbs.snapshot()]
        }

        /// The crash report carries this blob, so the next launch reads what was true at crash time.
        func publishContext() {
            let blob: [String: Any] = ["app_version": config.appVersion, "commit_sha": config.commitSha, "context": context()]
            guard let data = try? JSONSerialization.data(withJSONObject: blob) else { return }
            capture.setCustomData(data)
        }

        func refreshContext() {
            contextQueue.async { self.publishContext() }
        }

        /// Queues the incident and uploads it.
        func submit(_ incident: [String: Any]) {
            do {
                try store.write(incident)
            } catch {
                IncidentSDK.note("could not queue incident: \(type(of: error))")
                return
            }
            uploader.drain()
        }

        /// Builds the incident from what the caller captured and queues it.
        func file(line: String, section: String, frames: [UInt64], images: [CapturedImage], source: String,
                  thread: String, extra: [String: Any] = [:]) {
            var context = self.context().merging(extra) { _, new in new }
            context["thread"] = thread
            submit(AppleIncident.build(
                error: line,
                stackTrace: CrashReportFormatter.trace(CapturedReport(error: line, section: section, frames: frames, images: images)),
                source: source, appVersion: config.appVersion, commitSha: config.commitSha, context: context, capturedAt: Date()))
        }

        /// Runs on the main thread. pthread_mach_thread_np does not add a port reference, unlike mach_thread_self.
        func watchHangs() {
            let mainThread = pthread_mach_thread_np(pthread_self())
            // Written by onDetect and read by onHang, both on the watchdog thread.
            var detected: CapturedReport?
            let watchdog = HangWatchdog(
                thresholdMs: config.hangThresholdMs, postToMain: { DispatchQueue.main.async(execute: $0) },
                clock: { DispatchTime.now().uptimeNanoseconds / 1_000_000 }, sleep: { usleep(UInt32($0) * 1000) },
                // The stack is only meaningful while the main thread is still stuck, so it is taken at detection.
                onDetect: { detected = self.capture.liveReport(thread: mainThread) },
                onHang: { blockedMs, stillBlocked in
                    // No report means no frames to show; a hang ticket without a stack is not worth filing.
                    guard let live = detected else { return }
                    self.reportHang(live, blockedMs: blockedMs, stillBlocked: stillBlocked)
                })
            self.watchdog = watchdog
            watchdog.start()
        }

        func reportHang(_ live: CapturedReport, blockedMs: Int, stillBlocked: Bool) {
            let hang: [String: Any] = ["blocked_ms": blockedMs, "still_blocked": stillBlocked,
                                       "system_frames_only": live.topFramesAreSystem(Self.hangTopFrames)]
            file(line: HangWatchdog.headline(blockedMs: blockedMs, stillBlocked: stillBlocked), section: "Main Thread Hung",
                 frames: live.frames, images: live.images, source: "hang", thread: "main", extra: ["hang": hang])
        }

        /// How many top frames decide "all system": the innermost frames are where the main thread is stuck.
        private static let hangTopFrames = 8
    }

    private static let lock = NSLock()
    private static var runtime: Runtime?
    private static var warnedNotStarted = false
    private static let logger = OSLog(subsystem: "dev.incident", category: "sdk")

    public static var isStarted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return runtime != nil
    }

    public static func start(config: IncidentConfig) throws {
        // Checked before the keychain and storage work, so a repeat call cannot throw from them.
        // The internal start re-checks under the lock for concurrent first calls.
        if isStarted {
            note("start called twice; ignoring")
            return
        }
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let cipher: PayloadCipher
        do {
            cipher = try KeychainCipher()
        } catch let error as KeychainError {
            // No plaintext fallback: an unencrypted queue is worse than no reporting.
            throw IncidentStartError.keychain(error.status)
        }
        try start(config: config, directory: support.appendingPathComponent("incident"), cipher: cipher,
                  send: Uploader.urlSessionSend, enableCrashCapture: true)
    }

    /// Test seam: tests pass a fake cipher and `send`, and leave `enableCrashCapture` off because
    /// PLCrashReporter can be enabled once per process and installs signal handlers.
    static func start(config: IncidentConfig, directory: URL, cipher: PayloadCipher, send: @escaping Uploader.Send,
                      enableCrashCapture: Bool = false) throws {
        // Tests leave this off with crash capture: a live watchdog in the XCTest runner would file hangs.
        let watchHangs = enableCrashCapture && config.captureHangs
        lock.lock()
        defer { lock.unlock() }
        if runtime != nil {
            note("start called twice; ignoring")
            return
        }
        let store: IncidentStore
        let capture: CrashCapture
        let crashDirectory = directory.appendingPathComponent("plcrash")
        do {
            store = try IncidentStore(directory: directory.appendingPathComponent("queue"), cipher: cipher)
            try IncidentStore.prepareDirectory(crashDirectory)
            capture = try CrashCapture(basePath: crashDirectory)
        } catch let error as IncidentStartError {
            throw error
        } catch {
            throw IncidentStartError.storage(error.localizedDescription)
        }
        // Queue the last launch's crash before purging it, so a crash in between duplicates rather than loses.
        // On a failed write, keep the report and do not enable capture: the next crash would overwrite it.
        do {
            if let crash = capture.pendingIncident(now: Date()) { try store.write(crash) }
        } catch {
            throw IncidentStartError.storage("could not queue the last crash: \(error.localizedDescription)")
        }
        capture.purgePending()
        if enableCrashCapture { try capture.enable() }
        let uploadQueue = DispatchQueue(label: "dev.incident.upload")
        let uploader = Uploader(store: store, endpoint: config.endpoint, appToken: config.appToken,
                                execute: { uploadQueue.async(execute: $0) }, send: send, log: note)
        let rt = Runtime(config: config, store: store, uploader: uploader, capture: capture)
        rt.publishContext()
        #if canImport(UIKit)
        ScreenTracker.install { screen($0) }
        #endif
        if watchHangs {
            // Only the main thread can read its own port through public API. Hop with async, not sync:
            // a main thread blocked waiting on this caller would deadlock a sync hop.
            // The hop checks liveness under the lock: a reset before it runs must not arm a dead runtime.
            if Thread.isMainThread { rt.watchHangs() } else {
                DispatchQueue.main.async {
                    lock.lock(); defer { lock.unlock() }
                    if runtime === rt { rt.watchHangs() }
                }
            }
        }
        runtime = rt
        uploader.drain()
    }

    public static func report(_ error: Error) {
        guard let rt = ready() else { return }
        let live = rt.capture.liveReport(thread: nil)
        // Dropping the first address leaves out this function's own frame.
        let frames = Thread.callStackReturnAddresses.dropFirst().map { $0.uint64Value }
        let line = "\(String(reflecting: type(of: error))): \(error.localizedDescription)"
        rt.file(line: line, section: "Reported Here", frames: frames, images: live?.images ?? [], source: "manual",
                thread: Thread.isMainThread ? "main" : (Thread.current.name ?? "thread"))
    }

    public static func breadcrumb(_ message: String) {
        guard let rt = ready() else { return }
        rt.breadcrumbs.add(message)
        rt.refreshContext()
    }

    public static func screen(_ name: String) {
        guard let rt = ready() else { return }
        rt.screens.add(name)
        rt.refreshContext()
    }

    static func resetForTest() {
        lock.lock()
        defer { lock.unlock() }
        runtime?.watchdog?.stop()
        runtime = nil
        warnedNotStarted = false
    }

    private static func ready() -> Runtime? {
        lock.lock()
        defer { lock.unlock() }
        if runtime == nil && !warnedNotStarted {
            warnedNotStarted = true
            note("call ignored: IncidentSDK.start has not run")
        }
        return runtime
    }

    private static func note(_ message: String) {
        os_log("%{public}@", log: logger, type: .default, message)
    }
}
