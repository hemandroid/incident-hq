import XCTest
@testable import IncidentApple

final class FrameFileTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("frames-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func shots() -> Screenshots { Screenshots(directory: dir, cipher: XorCipher()) }

    func testWriteSealsAndReadReturnsPngAndTime() throws {
        let file = FrameFile(url: dir.appendingPathComponent("f.bin"), cipher: XorCipher())
        try file.write(Data([1, 2, 3]), at: Date(timeIntervalSince1970: 1_764_000_000))
        XCTAssertNotEqual(try Data(contentsOf: dir.appendingPathComponent("f.bin")), Data([1, 2, 3]))
        let frame = try XCTUnwrap(file.read())
        XCTAssertEqual(frame.png, Data([1, 2, 3]))
        XCTAssertEqual(frame.capturedAt.timeIntervalSince1970, 1_764_000_000, accuracy: 0.001)
    }

    func testTouchMovesTheTimeWithoutRewriting() throws {
        let url = dir.appendingPathComponent("f.bin")
        let file = FrameFile(url: url, cipher: XorCipher())
        try file.write(Data([1]), at: Date(timeIntervalSince1970: 1_764_000_000))
        let sealed = try Data(contentsOf: url)
        file.touch(at: Date(timeIntervalSince1970: 1_764_000_004))
        XCTAssertEqual(try Data(contentsOf: url), sealed)
        XCTAssertEqual(try XCTUnwrap(file.read()).capturedAt.timeIntervalSince1970, 1_764_000_004, accuracy: 0.001)
    }

    func testUnreadableFrameIsDeleted() throws {
        let url = dir.appendingPathComponent("f.bin")
        try Data([1]).write(to: url)
        XCTAssertNil(FrameFile(url: url, cipher: FailingCipher()).read())
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testExactOrLast() throws {
        let s = shots()
        let at = Date(timeIntervalSince1970: 1_764_000_000)
        try s.last.write(Data([9]), at: at)
        XCTAssertEqual(s.exactOrLast(.png(Data([7])), failureAt: at)?["stale"] as? Bool, nil)
        XCTAssertEqual(s.exactOrLast(.failed, failureAt: at.addingTimeInterval(1))?["stale"] as? Bool, true)
        XCTAssertNil(s.exactOrLast(.failed, failureAt: at.addingTimeInterval(11)))
        XCTAssertNil(s.exactOrLast(.refused, failureAt: at))
        XCTAssertNil(s.last.read())
    }

    func testPendingCrashPrefersTheCrashFrameAndConsumesBoth() throws {
        let s = shots()
        let at = Date(timeIntervalSince1970: 1_764_000_000)
        try s.last.write(Data([1]), at: at)
        try s.crash.write(Data([2]), at: at)
        let entry = try XCTUnwrap(s.forPendingCrash(crashedAt: at))
        XCTAssertNil(entry["stale"])
        XCTAssertNil(s.last.read())
        XCTAssertNil(s.crash.read())
    }
}
