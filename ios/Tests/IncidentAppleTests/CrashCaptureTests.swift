import XCTest
@_spi(Testing) @testable import IncidentApple

final class CrashCaptureTests: XCTestCase {
    private var base: URL!
    private var storeDir: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("capture-\(UUID().uuidString)")
        storeDir = FileManager.default.temporaryDirectory.appendingPathComponent("sdk-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        IncidentSDK.resetForTest()
        try? FileManager.default.removeItem(at: base)
        try? FileManager.default.removeItem(at: storeDir)
    }

    #if os(macOS)
    /// Runs the probe, which crashes on purpose, and returns a fresh capture reading what it left behind.
    private func crashProbe(_ mode: String) throws -> CrashCapture {
        let probe = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("IncidentCrashProbe")
        let process = Process()
        process.executableURL = probe
        process.arguments = [base.path, mode]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationReason, .uncaughtSignal)
        // PLCrashReporter keys its report directory by app id (bundle id, else process name); this process
        // is not the probe, so move the probe's report to where a reader in this process looks.
        let data = base.appendingPathComponent("com.plausiblelabs.crashreporter.data")
        try FileManager.default.moveItem(at: data.appendingPathComponent("IncidentCrashProbe"), to: reportDirectory)
        return try CrashCapture(basePath: base)
    }

    private var reportDirectory: URL {
        base.appendingPathComponent("com.plausiblelabs.crashreporter.data")
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? String(cString: getprogname()))
    }

    private func assertProbeContext(_ incident: [String: Any], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(incident["source"] as? String, "appleCrash", file: file, line: line)
        XCTAssertEqual(incident["runtime"] as? String, "apple", file: file, line: line)
        XCTAssertEqual(incident["app_version"] as? String, "9.9.9", file: file, line: line)
        XCTAssertEqual(incident["commit_sha"] as? String, "abc1234", file: file, line: line)
        let context = incident["context"] as? [String: Any]
        let crumbs = context?["breadcrumbs"] as? [[String: String]]
        XCTAssertEqual(crumbs?.first?["m"], "probe", file: file, line: line)
        let trace = incident["stack_trace"] as? String ?? ""
        let imageLine = trace.components(separatedBy: "\n").first { $0.contains(" IncidentCrashProbe ") && $0.hasPrefix("0x") }
        XCTAssertNotNil(imageLine?.range(of: #"<[0-9a-f]{32}>$"#, options: .regularExpression), file: file, line: line)
    }

    func testSignalCrashBecomesIncidentOnNextLaunch() throws {
        let capture = try crashProbe("signal")
        let incident = try XCTUnwrap(capture.pendingIncident(now: Date()))
        assertProbeContext(incident)
        XCTAssertTrue((incident["error"] as? String ?? "").hasPrefix("SIGSEGV"))
        XCTAssertEqual((incident["context"] as? [String: Any])?["thread"] as? String, "main")
        XCTAssertTrue((incident["stack_trace"] as? String ?? "").contains("Thread 0 Crashed:"))
        capture.purgePending()
        XCTAssertNil(capture.pendingIncident(now: Date()))
    }

    func testNSExceptionCrashKeepsExceptionBacktrace() throws {
        let capture = try crashProbe("nsexception")
        let incident = try XCTUnwrap(capture.pendingIncident(now: Date()))
        assertProbeContext(incident)
        XCTAssertEqual(incident["error"] as? String,
                       "NSRangeException: *** -[__NSArrayM objectAtIndex:]: index 3 beyond bounds for empty array")
        XCTAssertTrue((incident["stack_trace"] as? String ?? "").contains("Last Exception Backtrace:"))
        XCTAssertNotEqual((incident["context"] as? [String: Any])?["thread"] as? String, "main")
    }

    func testStartKeepsPendingCrashAndThrowsWhenQueueWriteFails() throws {
        base = storeDir.appendingPathComponent("plcrash")  // where start() keeps PLCrashReporter's files
        _ = try crashProbe("signal")
        XCTAssertThrowsError(try IncidentSDK.start(config: fakeConfig(), directory: storeDir, cipher: FailingCipher(),
                                                   send: { _ in 200 })) {
            guard case IncidentStartError.storage = $0 else { return XCTFail("expected storage error, got \($0)") }
        }
        XCTAssertFalse(IncidentSDK.isStarted)
        XCTAssertNotNil(try CrashCapture(basePath: base).pendingIncident(now: Date()), "unqueued crash was purged")
    }

    func testUnparseableReportYieldsNothingAndIsPurged() throws {
        let capture = try CrashCapture(basePath: base)
        try FileManager.default.createDirectory(at: reportDirectory, withIntermediateDirectories: true)
        let report = reportDirectory.appendingPathComponent("live_report.plcrash")
        try Data("garbage".utf8).write(to: report)
        XCTAssertNil(capture.pendingIncident(now: Date()))
        capture.purgePending()
        XCTAssertFalse(FileManager.default.fileExists(atPath: report.path))
    }

    func testPendingCrashCarriesTheScreenshotForItsTime() throws {
        let capture = try crashProbe("signal")
        var askedAt: Date?
        let incident = try XCTUnwrap(capture.pendingIncident(now: Date(), screenshot: { at in
            askedAt = at
            return Screenshot.entry(Data([1]), staleCapturedAt: at.addingTimeInterval(-2))
        }))
        let shot = try XCTUnwrap((incident["context"] as? [String: Any])?["screenshot"] as? [String: Any])
        XCTAssertEqual(shot["stale"] as? Bool, true)
        XCTAssertLessThan(abs(try XCTUnwrap(askedAt).timeIntervalSinceNow), 60)
    }
    #endif

    func testStartTwiceIsNoOpAndRestartAfterResetSucceeds() throws {
        let cipher = XorCipher()
        try IncidentSDK.start(config: fakeConfig(), directory: storeDir, cipher: cipher, send: { _ in 200 })
        XCTAssertTrue(IncidentSDK.isStarted)
        try IncidentSDK.start(config: fakeConfig(), directory: storeDir, cipher: cipher, send: { _ in 200 })
        // The public entry point must return before touching the keychain or Application Support.
        XCTAssertNoThrow(try IncidentSDK.start(config: fakeConfig()))
        IncidentSDK.resetForTest()
        XCTAssertFalse(IncidentSDK.isStarted)
        try IncidentSDK.start(config: fakeConfig(), directory: storeDir, cipher: cipher, send: { _ in 200 })
        XCTAssertTrue(IncidentSDK.isStarted)
    }

    func testReportBeforeStartWritesNothing() throws {
        IncidentSDK.report(NSError(domain: "t", code: 1))
        IncidentSDK.breadcrumb("ignored")
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeDir.path))
        XCTAssertFalse(IncidentSDK.isStarted)
    }

    func testReportUploadsManualIncidentWithTraceAndContext() throws {
        let (incident, request) = try firstUpload {
            IncidentSDK.screen("Catalogue")
            IncidentSDK.breadcrumb("opened cart")
            IncidentSDK.breadcrumb("applied coupon")
            IncidentSDK.report(CouponError.unavailable)
        }
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fake-token")
        XCTAssertEqual(incident["source"] as? String, "manual")
        XCTAssertEqual(incident["app_version"] as? String, "1.0.0")
        XCTAssertTrue((incident["error"] as? String ?? "").hasPrefix("IncidentAppleTests.CouponError: "))
        let trace = (incident["stack_trace"] as? String ?? "").components(separatedBy: "\n")
        XCTAssertEqual(trace.dropFirst().first, "Reported Here:")
        let context = try XCTUnwrap(incident["context"] as? [String: Any])
        XCTAssertEqual((context["routes"] as? [[String: String]])?.map { $0["screen"] }, ["Catalogue"])
        XCTAssertEqual((context["breadcrumbs"] as? [[String: String]])?.map { $0["m"] }, ["opened cart", "applied coupon"])
        XCTAssertFalse(((context["device"] as? [String: Any])?["os"] as? String ?? "").isEmpty)
    }

    func testStartThrowsStorageErrorWhenDirectoryCannotBeCreated() throws {
        let blocker = FileManager.default.temporaryDirectory.appendingPathComponent("blocker-\(UUID().uuidString)")
        try Data().write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }
        XCTAssertThrowsError(try IncidentSDK.start(config: fakeConfig(), directory: blocker, cipher: XorCipher(), send: { _ in 200 })) {
            guard case IncidentStartError.storage = $0 else { return XCTFail("expected storage error, got \($0)") }
        }
        XCTAssertFalse(IncidentSDK.isStarted)
    }
}
