import XCTest
@testable import IncidentApple

private var handlerCalls: [String] = []

final class ExactCaptureTests: XCTestCase {
    func testBackgroundCallerGetsTheFrameFromMain() {
        let done = expectation(description: "frame")
        DispatchQueue.global().async {
            let frame = IncidentSDK.exactFrame(capture: {
                XCTAssertTrue(Thread.isMainThread)
                return .png(Data([1]))
            })
            if case .png = frame { done.fulfill() }
        }
        wait(for: [done], timeout: 2)
    }

    func testBusyMainCostsTheCallerAtMostTheTimeout() {
        let done = expectation(description: "timeout")
        DispatchQueue.global().async {
            let start = Date()
            let frame = IncidentSDK.exactFrame(timeout: .milliseconds(200), capture: { usleep(600_000); return .png(Data()) })
            XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
            if case .failed = frame { done.fulfill() }
        }
        wait(for: [done], timeout: 2)
    }

    func testExceptionHandlerSavesThenChainsToThePreviousOne() {
        handlerCalls = []
        NSSetUncaughtExceptionHandler { _ in handlerCalls.append("previous") }
        ExceptionFrame.install { handlerCalls.append("save") }
        NSGetUncaughtExceptionHandler()?(NSException(name: .genericException, reason: "x"))
        XCTAssertEqual(handlerCalls, ["save", "previous"])
        NSSetUncaughtExceptionHandler(nil)
    }
}
