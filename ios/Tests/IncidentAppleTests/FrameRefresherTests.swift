import XCTest
@testable import IncidentApple

final class FrameRefresherTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("refresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testWritesOnChangeTouchesOnSamePixelsAndClearsWhenRefused() throws {
        let file = FrameFile(url: dir.appendingPathComponent("last-frame.bin"), cipher: XorCipher())
        let red = Pixels.image(width: 40, height: 40)
        let blue = Pixels.image(width: 40, height: 40, rgb: (0, 0, 255))
        var renders: [ScreenCapture.Render] = [.image(red, CGSize(width: 40, height: 40)), .image(red, CGSize(width: 40, height: 40)),
                                               .image(blue, CGSize(width: 40, height: 40)), .refused]
        var clock = Date(timeIntervalSince1970: 1_764_000_000)
        let refresher = FrameRefresher(frames: file, render: { renders.removeFirst() }, now: { clock })

        refresher.refresh(); refresher.flush()
        let first = try XCTUnwrap(file.read())
        let sealed = try Data(contentsOf: dir.appendingPathComponent("last-frame.bin"))

        clock += 2
        refresher.refresh(); refresher.flush()
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("last-frame.bin")), sealed)
        XCTAssertEqual(try XCTUnwrap(file.read()).capturedAt.timeIntervalSince(first.capturedAt), 2, accuracy: 0.001)

        clock += 2
        refresher.refresh(); refresher.flush()
        XCTAssertNotEqual(try XCTUnwrap(file.read()).png, first.png)

        refresher.refresh(); refresher.flush()
        XCTAssertNil(file.read())
    }

    func testUnavailableKeepsTheFrame() throws {
        let file = FrameFile(url: dir.appendingPathComponent("last-frame.bin"), cipher: XorCipher())
        try file.write(Data([1]), at: Date())
        let refresher = FrameRefresher(frames: file, render: { .unavailable })
        refresher.refresh(); refresher.flush()
        XCTAssertNotNil(file.read())
    }
}
