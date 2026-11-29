import XCTest
@_spi(Testing) @testable import IncidentApple

enum CouponError: Error { case unavailable }

struct FailingCipher: PayloadCipher {
    func seal(_ plain: Data) throws -> Data { throw CocoaError(.fileWriteOutOfSpace) }
    func open(_ sealed: Data) throws -> Data { throw CocoaError(.fileReadCorruptFile) }
}

extension XCTestCase {
    func fakeConfig() throws -> IncidentConfig {
        try IncidentConfig(endpoint: "http://127.0.0.1/ingest", appToken: "fake-token", appVersion: "1.0.0", commitSha: "abc1234")
    }

    /// Starts the SDK with a recording `send`, runs `trigger`, and returns the single incident of the first
    /// non-empty upload together with its request.
    func firstUpload(_ trigger: () -> Void) throws -> (incident: [String: Any], request: URLRequest) {
        let storeDir = FileManager.default.temporaryDirectory.appendingPathComponent("sdk-\(UUID().uuidString)")
        defer {
            IncidentSDK.resetForTest()
            try? FileManager.default.removeItem(at: storeDir)
        }
        let sent = expectation(description: "upload")
        sent.assertForOverFulfill = false
        var batch: [[String: Any]] = []
        var sentRequest: URLRequest?
        try IncidentSDK.start(config: fakeConfig(), directory: storeDir, cipher: XorCipher(), send: { request in
            guard let data = request.httpBody,
                  let sentBatch = try JSONSerialization.jsonObject(with: data) as? [[String: Any]], !sentBatch.isEmpty
            else { return 200 }  // the start-up drain finds an empty queue
            batch = sentBatch
            sentRequest = request
            sent.fulfill()
            return 200
        })
        trigger()
        wait(for: [sent], timeout: 10)
        XCTAssertEqual(batch.count, 1)
        return (try XCTUnwrap(batch.first), try XCTUnwrap(sentRequest))
    }
}
