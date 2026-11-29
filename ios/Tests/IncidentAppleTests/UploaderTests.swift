import XCTest
@testable import IncidentApple

final class UploaderTests: XCTestCase {
    private var dir: URL!
    private var store: IncidentStore!
    private var requests: [URLRequest] = []
    private var logs: [String] = []

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("uploader-\(UUID().uuidString)")
        store = try IncidentStore(directory: dir, cipher: XorCipher())
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeUploader(_ send: @escaping Uploader.Send) -> Uploader {
        Uploader(
            store: store, endpoint: URL(string: "http://127.0.0.1/ingest")!, appToken: "fake-token",
            execute: { $0() }, send: send, log: { self.logs.append($0) })
    }

    private func respond(_ codes: Int...) -> Uploader.Send {
        var remaining = codes
        return { request in
            self.requests.append(request)
            return remaining.count > 1 ? remaining.removeFirst() : remaining[0]
        }
    }

    private func enqueue(_ count: Int) throws {
        for i in 0..<count { try store.write(["n": i]) }
    }

    func testRequestShapeAndBody() throws {
        try enqueue(2)
        makeUploader(respond(200)).drain()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1/ingest")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fake-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [[String: Int]]
        XCTAssertEqual(body, [["n": 0], ["n": 1]])
    }

    func testSuccessEmptiesQueue() throws {
        try enqueue(2)
        makeUploader(respond(200)).drain()
        XCTAssertTrue(store.readAll().isEmpty)
        XCTAssertTrue(logs.isEmpty)
    }

    func testServerErrorKeepsQueue() throws {
        try enqueue(2)
        makeUploader(respond(503)).drain()
        XCTAssertEqual(store.readAll().count, 2)
    }

    func testRejectedStatusDropsQueueAndLogsOnce() throws {
        try enqueue(2)
        makeUploader(respond(401)).drain()
        XCTAssertTrue(store.readAll().isEmpty)
        XCTAssertEqual(logs, ["incident upload rejected: HTTP 401"])
    }

    func testBatchesOfTwenty() throws {
        try enqueue(45)
        makeUploader(respond(200)).drain()
        let sizes = try requests.map {
            (try JSONSerialization.jsonObject(with: XCTUnwrap($0.httpBody)) as? [Any])?.count
        }
        XCTAssertEqual(sizes, [20, 20, 5])
        XCTAssertTrue(store.readAll().isEmpty)
    }

    func testStopsAtFirstFailedBatch() throws {
        try enqueue(45)
        makeUploader(respond(200, 503)).drain()
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(store.readAll().count, 25)
    }

    func testThrownSendKeepsQueueAndDoesNotEscape() throws {
        try enqueue(2)
        struct Offline: Error {}
        makeUploader { _ in throw Offline() }.drain()
        XCTAssertEqual(store.readAll().count, 2)
        XCTAssertEqual(logs, ["incident upload failed: Offline"])
    }
}
