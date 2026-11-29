import XCTest
@testable import IncidentApple

/// Not secure on purpose: lets tests check the store seals without needing the Keychain.
struct XorCipher: PayloadCipher {
    func seal(_ plain: Data) throws -> Data { Data(plain.map { $0 ^ 0x5A }) }
    func open(_ sealed: Data) throws -> Data { try seal(sealed) }
}

final class IncidentStoreTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeStore(maxFiles: Int = 50) throws -> IncidentStore {
        try IncidentStore(directory: dir, cipher: XorCipher(), maxFiles: maxFiles)
    }

    private func files() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
    }

    func testReadAllReturnsWritesOldestFirst() throws {
        let store = try makeStore()
        for i in 0..<3 { try store.write(["n": i]) }
        XCTAssertEqual(store.readAll().map { $0.1["n"] as? Int }, [0, 1, 2])
    }

    func testKeepsNewestMaxFiles() throws {
        let store = try makeStore()
        for i in 0..<55 { try store.write(["n": i]) }
        let kept = store.readAll().map { $0.1["n"] as! Int }
        XCTAssertEqual(kept, Array(5..<55))
        XCTAssertEqual(try files().count, 50)
    }

    func testGarbageFileIsSkippedAndDeleted() throws {
        let store = try makeStore()
        try store.write(["n": 1])
        let garbage = dir.appendingPathComponent("0000000000000-bad.inc")
        try Data("not sealed json".utf8).write(to: garbage)
        XCTAssertEqual(store.readAll().count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: garbage.path))
    }

    func testStrayTmpFileIsIgnored() throws {
        let store = try makeStore()
        let tmp = dir.appendingPathComponent("half-written.tmp")
        try Data("x".utf8).write(to: tmp)
        XCTAssertTrue(store.readAll().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.path))
    }

    func testBytesOnDiskAreNotPlainJson() throws {
        let store = try makeStore()
        try store.write(["error": "secret message"])
        let raw = try Data(contentsOf: try XCTUnwrap(files().first))
        XCTAssertNil(String(data: raw, encoding: .utf8)?.range(of: "secret message"))
    }

    func testDeleteRemovesOnlyGivenFiles() throws {
        let store = try makeStore()
        for i in 0..<3 { try store.write(["n": i]) }
        let all = store.readAll()
        store.delete([all[0].0])
        XCTAssertEqual(store.readAll().map { $0.1["n"] as? Int }, [1, 2])
    }

    func testNonJsonObjectThrows() throws {
        let store = try makeStore()
        XCTAssertThrowsError(try store.write(["bad": Date()]))
    }

    func testCreatesDirectoryExcludedFromBackup() throws {
        _ = try makeStore()
        let values = try dir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }
}
