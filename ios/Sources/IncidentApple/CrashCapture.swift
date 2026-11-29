import CrashReporter
import Foundation

/// PLCrashReporter wrapper: writes nothing itself at crash time, and turns last launch's report into an incident.
@_spi(Testing) public final class CrashCapture {
    private let reporter: PLCrashReporter

    public init(basePath: URL) throws {
        let config = PLCrashReporterConfig(
            signalHandlerType: .BSD, symbolicationStrategy: [],
            shouldRegisterUncaughtExceptionHandler: true, basePath: basePath.path)
        guard let reporter = PLCrashReporter(configuration: config) else {
            throw IncidentStartError.crashReporter("unavailable")
        }
        self.reporter = reporter
    }

    /// PLCrashReporter allows one enabled reporter per process; a second call throws.
    public func enable() throws {
        do {
            try reporter.enableAndReturnError()
        } catch {
            throw IncidentStartError.crashReporter(error.localizedDescription)
        }
    }

    public func setCustomData(_ data: Data) {
        reporter.customData = data
    }

    /// Nil when nothing is pending or the report cannot be parsed; the caller purges either way.
    /// `screenshot` gets the crash time and returns the screenshot entry to attach, if any.
    func pendingIncident(now: Date, screenshot: (Date) -> [String: Any]? = { _ in nil }) -> [String: Any]? {
        guard reporter.hasPendingCrashReport(),
              let data = try? reporter.loadPendingCrashReportDataAndReturnError(),
              let report = try? PLCrashReport(data: data)
        else { return nil }
        let images = Self.images(of: report)
        let crashed = Self.crashedThread(of: report)
        let error: String
        let section: String
        let frames: [UInt64]
        if report.hasExceptionInfo, let info = report.exceptionInfo,
           let exceptionFrames = info.stackFrames as? [PLCrashReportStackFrameInfo], !exceptionFrames.isEmpty {
            error = "\(info.exceptionName ?? "NSException"): \(info.exceptionReason ?? "")"
            section = "Last Exception Backtrace"
            frames = exceptionFrames.map { $0.instructionPointer }
        } else {
            let signal = report.signalInfo
            error = "\(signal?.name ?? "SIGNAL") (\(signal?.code ?? "unknown"))" + String(format: " at 0x%016llx", signal?.address ?? 0)
            section = "Thread \(crashed?.threadNumber ?? 0) Crashed"
            frames = Self.frames(of: crashed)
        }
        let saved = (report.customData.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        var context = saved["context"] as? [String: Any] ?? [:]
        context["thread"] = (crashed?.threadNumber ?? 0) == 0 ? "main" : "thread-\(crashed?.threadNumber ?? 0)"
        let crashedAt = report.systemInfo.timestamp ?? now
        if let shot = screenshot(crashedAt) { context["screenshot"] = shot }
        return AppleIncident.build(
            error: error,
            stackTrace: CrashReportFormatter.trace(CapturedReport(error: error, section: section, frames: frames, images: images)),
            source: "appleCrash",
            // From the crashed launch, not this one: the app may have updated since.
            appVersion: saved["app_version"] as? String ?? "",
            commitSha: saved["commit_sha"] as? String ?? "",
            context: context,
            capturedAt: crashedAt)
    }

    func purgePending() {
        try? reporter.purgePendingCrashReportAndReturnError()
    }

    /// Snapshot of `thread` (or the caller's thread) with the process's binary images; `error` and `section`
    /// are left for the caller to fill in.
    func liveReport(thread: thread_t?) -> CapturedReport? {
        let data = thread.map { reporter.generateLiveReport(withThread: $0) } ?? reporter.generateLiveReport()
        guard let data, let report = try? PLCrashReport(data: data) else { return nil }
        let crashed = Self.crashedThread(of: report)
        return CapturedReport(error: "", section: "", frames: Self.frames(of: crashed), images: Self.images(of: report))
    }

    private static func crashedThread(of report: PLCrashReport) -> PLCrashReportThreadInfo? {
        (report.threads as? [PLCrashReportThreadInfo])?.first(where: { $0.crashed })
    }

    private static func frames(of thread: PLCrashReportThreadInfo?) -> [UInt64] {
        (thread?.stackFrames as? [PLCrashReportStackFrameInfo] ?? []).map { $0.instructionPointer }
    }

    private static func images(of report: PLCrashReport) -> [CapturedImage] {
        (report.images as? [PLCrashReportBinaryImageInfo] ?? []).map { image in
            let arch: String
            switch image.codeType.type {
            case 0x0100000C: arch = "arm64"
            case 0x01000007: arch = "x86_64"
            default: arch = "unknown"
            }
            return CapturedImage(
                base: image.imageBaseAddress, size: image.imageSize,
                name: (image.imageName as NSString).lastPathComponent, arch: arch,
                uuid: image.hasImageUUID ? image.imageUUID : nil,
                // The simulator maps its OS under a RuntimeRoot prefix, so match the path segment, not the start.
                isSystem: image.imageName.contains("/System/Library/") || image.imageName.hasPrefix("/usr/lib/")
                    || image.imageName.contains("/RuntimeRoot/usr/lib/"))
        }
    }
}
