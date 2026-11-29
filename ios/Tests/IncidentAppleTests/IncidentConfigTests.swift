import XCTest
@testable import IncidentApple

final class IncidentConfigTests: XCTestCase {
    private func make(endpoint: String = "http://127.0.0.1/ingest", token: String = "fake-token",
                      hangMs: Int = 2_000) throws -> IncidentConfig {
        try IncidentConfig(endpoint: endpoint, appToken: token, appVersion: "1.0", commitSha: "abc1234",
                           hangThresholdMs: hangMs)
    }

    private func assertThrows(_ expected: IncidentConfigError, _ body: () throws -> Void,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try body(), file: file, line: line) {
            XCTAssertEqual($0 as? IncidentConfigError, expected, file: file, line: line)
        }
    }

    func testValidConfigKeepsEveryField() throws {
        let config = try IncidentConfig(endpoint: "https://example.com/ingest", appToken: "fake-token",
                                        appVersion: "1.0", commitSha: "abc1234",
                                        captureHangs: false, hangThresholdMs: 500)
        XCTAssertEqual(config.endpoint.absoluteString, "https://example.com/ingest")
        XCTAssertEqual(config.appToken, "fake-token")
        XCTAssertEqual(config.appVersion, "1.0")
        XCTAssertEqual(config.commitSha, "abc1234")
        XCTAssertFalse(config.captureHangs)
        XCTAssertEqual(config.hangThresholdMs, 500)
    }

    func testDefaultsCaptureHangsAtTwoSeconds() throws {
        let config = try make()
        XCTAssertTrue(config.captureHangs)
        XCTAssertEqual(config.hangThresholdMs, 2_000)
    }

    func testScreenshotsAreOffByDefault() throws {
        XCTAssertFalse(try fakeConfig().captureScreenshots)
    }

    func testBlankEndpointAndToken() {
        assertThrows(.blank("endpoint")) { _ = try make(endpoint: "") }
        assertThrows(.blank("endpoint")) { _ = try make(endpoint: "  ") }
        assertThrows(.blank("appToken")) { _ = try make(token: "   ") }
    }

    func testRejectsNonHttpOrHostlessEndpoints() {
        for bad in ["ftp://x", "not a url", "http://", "/relative/path", "file:///etc/passwd"] {
            assertThrows(.invalidEndpoint) { _ = try make(endpoint: bad) }
        }
    }

    func testNonPositiveHangThreshold() {
        assertThrows(.nonPositive("hangThresholdMs")) { _ = try make(hangMs: 0) }
        assertThrows(.nonPositive("hangThresholdMs")) { _ = try make(hangMs: -5) }
    }
}
