import XCTest
@_spi(Testing) @testable import IncidentApple

final class HangWatchdogTests: XCTestCase {
    /// Fake time: every sleep advances the clock; `onStep` lets a test run the tick or stop the loop at a given step.
    private final class Harness {
        var now: UInt64 = 0
        var steps = 0
        var pendingTick: (() -> Void)?
        var hangs: [Int] = []
        var stillBlocked: [Bool] = []
        var detections: [Int] = []
        let alive = HangWatchdog.Flag(true)
        var onStep: (Harness) -> Void = { _ in }
        var autoTick = false
        var capMs = 10_000

        func watchdog() -> HangWatchdog {
            HangWatchdog(
                thresholdMs: 2_000, capMs: capMs,
                postToMain: { tick in if self.autoTick { tick() } else { self.pendingTick = tick } },
                clock: { self.now },
                sleep: { ms in self.now += UInt64(ms); self.steps += 1; self.onStep(self) },
                onDetect: { self.detections.append(Int(self.now)) },
                onHang: { self.hangs.append($0); self.stillBlocked.append($1) })
        }
    }

    func testTickThatRunsImmediatelyIsNotAHang() {
        let h = Harness()
        h.autoTick = true
        h.watchdog().cycle(h.alive)
        XCTAssertEqual(h.hangs, [])
    }

    func testHangReportsRealBlockedTimeWhenMainThreadRecovers() {
        let h = Harness()
        h.onStep = { harness in
            if harness.steps == 5 { XCTAssertEqual(harness.detections, [2_000], "detected at the threshold") }
            if harness.steps < 9 { XCTAssertEqual(harness.hangs, [], "nothing filed while still blocked") }
            if harness.steps == 9 {
                harness.now -= 400 // the main thread answers 100 ms into step 9, before the watchdog wakes
                harness.pendingTick?()
                harness.now += 400
            }
        }
        h.watchdog().cycle(h.alive)
        XCTAssertEqual(h.hangs, [4_100], "the time the main thread answered, not the 4.5 s poll nor the 2 s threshold")
        XCTAssertEqual(h.stillBlocked, [false])
        XCTAssertEqual(h.detections.count, 1)
    }

    func testHangThatNeverEndsIsReportedOnceAtTheCap() {
        let h = Harness()
        h.onStep = { harness in if harness.steps == 30 { harness.alive.value = false } }
        h.watchdog().cycle(h.alive)
        XCTAssertEqual(h.hangs, [10_000], "one report at the cap, none after, even past 3x the cap")
        XCTAssertEqual(h.stillBlocked, [true])
    }

    func testRecoveryAfterTheCapFilesNothingMore() {
        let h = Harness()
        h.onStep = { harness in if harness.steps == 25 { harness.pendingTick?() } }
        h.watchdog().cycle(h.alive)
        XCTAssertEqual(h.hangs, [10_000])
    }

    func testStallEndingBeforeTheThresholdIsNotAHang() {
        let h = Harness()
        h.onStep = { harness in if harness.steps == 3 { harness.pendingTick?() } }
        h.watchdog().cycle(h.alive)
        XCTAssertEqual(h.hangs, [])
        XCTAssertEqual(h.detections, [])
    }

    func testHangThenRecoveryThenSecondHangReportsAgain() {
        let h = Harness()
        let watchdog = h.watchdog()
        h.onStep = { harness in if harness.steps == 6 { harness.pendingTick?() } }
        watchdog.cycle(h.alive)
        XCTAssertEqual(h.hangs.count, 1)
        h.onStep = { harness in if harness.steps == 12 { harness.pendingTick?() } }
        watchdog.cycle(h.alive)
        XCTAssertEqual(h.hangs.count, 2)
    }

    func testStopDuringAHangFilesNothing() {
        let h = Harness()
        h.onStep = { harness in if harness.steps == 6 { harness.alive.value = false } }
        h.watchdog().cycle(h.alive)
        XCTAssertEqual(h.detections.count, 1)
        XCTAssertEqual(h.hangs, [])
    }

    func testHeadlineSaysStillBlockedWhenCapped() {
        XCTAssertEqual(HangWatchdog.headline(blockedMs: 4_500, stillBlocked: false), "Hang: main thread blocked for 4500 ms")
        XCTAssertEqual(HangWatchdog.headline(blockedMs: 30_000, stillBlocked: true), "Hang: main thread still blocked after 30 s")
    }

    func testStopEndsAnUnansweredCycleWithoutReporting() {
        let h = Harness()
        h.onStep = { $0.alive.value = false }
        h.watchdog().cycle(h.alive)
        XCTAssertEqual(h.hangs, [])
    }

    #if os(macOS)
    func testLiveReportOfThisThreadHasFramesAndTheTestBundleImage() throws {
        let capture = try CrashCapture(basePath: FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString)"))
        let report = try XCTUnwrap(capture.liveReport(thread: mach_thread_self()))
        XCTAssertGreaterThanOrEqual(report.frames.count, 3)
        let bundleImage = (Bundle(for: Self.self).executablePath! as NSString).lastPathComponent
        XCTAssertNotNil(report.images.first { $0.name == bundleImage }?.uuid)
    }
    #endif
}
