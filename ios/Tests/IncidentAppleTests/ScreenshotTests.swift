import CoreGraphics
import ImageIO
import XCTest
@testable import IncidentApple

/// Solid or noisy test images and a pixel reader with a top-left origin.
enum Pixels {
    static func image(width: Int, height: Int, noise: Bool = false, rgb: (UInt8, UInt8, UInt8) = (255, 0, 0)) -> CGImage {
        var seed: UInt32 = 1
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            if noise {
                for c in 0..<3 { seed = seed &* 1_664_525 &+ 1_013_904_223; bytes[i + c] = UInt8(seed >> 24) }
            } else {
                (bytes[i], bytes[i + 1], bytes[i + 2]) = rgb
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    static func rgb(_ image: CGImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        let w = image.width, h = image.height
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &buffer, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let i = (y * w + x) * 4
        return (buffer[i], buffer[i + 1], buffer[i + 2])
    }

    static func decode(_ png: Data) -> CGImage {
        CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(png as CFData, nil)!, 0, nil)!
    }
}

final class ScreenshotTests: XCTestCase {
    func testMaskIsOpaqueAndGrownByOnePixel() throws {
        let image = Pixels.image(width: 100, height: 100)
        let masked = try XCTUnwrap(Screenshot.masked(image, pointSize: CGSize(width: 100, height: 100),
                                                     masks: [CGRect(x: 10, y: 10, width: 20, height: 20)]))
        XCTAssertTrue(Pixels.rgb(masked, x: 20, y: 20) == (0x1A, 0x1A, 0x1A))
        XCTAssertTrue(Pixels.rgb(masked, x: 9, y: 20) == (0x1A, 0x1A, 0x1A))
        XCTAssertTrue(Pixels.rgb(masked, x: 7, y: 20) == (255, 0, 0))
    }

    func testMaskUsesPointsOnAHighDensityImage() throws {
        let image = Pixels.image(width: 200, height: 200)
        let masked = try XCTUnwrap(Screenshot.masked(image, pointSize: CGSize(width: 100, height: 100),
                                                     masks: [CGRect(x: 50, y: 0, width: 50, height: 50)]))
        XCTAssertTrue(Pixels.rgb(masked, x: 150, y: 50) == (0x1A, 0x1A, 0x1A))
        XCTAssertTrue(Pixels.rgb(masked, x: 150, y: 150) == (255, 0, 0))
    }

    func testFitPngStepsDownAndDropsWhenNothingFits() throws {
        let image = Pixels.image(width: 400, height: 400, noise: true)
        let size = CGSize(width: 400, height: 400)
        let half = try XCTUnwrap(Screenshot.png(image, width: 200, height: 200))
        let quarter = try XCTUnwrap(Screenshot.png(image, width: 100, height: 100))
        XCTAssertEqual(Pixels.decode(try XCTUnwrap(Screenshot.fitPng(image, pointSize: size, maxBytes: half.count))).width, 200)
        XCTAssertNil(Screenshot.fitPng(image, pointSize: size, maxBytes: quarter.count - 1))
    }

    func testEntryShapes() {
        let exact = Screenshot.entry(Data([1, 2, 3]))
        XCTAssertEqual(Set(exact.keys), ["format", "bytes", "image_base64"])
        XCTAssertEqual(exact["bytes"] as? Int, 3)
        let stale = Screenshot.entry(Data([1]), staleCapturedAt: Date(timeIntervalSince1970: 1_764_000_000.25))
        XCTAssertEqual(stale["stale"] as? Bool, true)
        XCTAssertEqual(stale["captured_at"] as? Int64, 1_764_000_000_250)
        XCTAssertTrue(JSONSerialization.isValidJSONObject(stale))
    }

    func testUsableWindow() {
        let failure = Date(timeIntervalSince1970: 1_764_000_010)
        XCTAssertTrue(Screenshot.usable(failure.addingTimeInterval(-10), failureAt: failure))
        XCTAssertFalse(Screenshot.usable(failure.addingTimeInterval(-10.001), failureAt: failure))
        XCTAssertTrue(Screenshot.usable(failure.addingTimeInterval(1), failureAt: failure))
        XCTAssertFalse(Screenshot.usable(failure.addingTimeInterval(1.001), failureAt: failure))
    }

    func testTwentyFullSizeScreenshotsStayUnderTheIngestLimit() throws {
        let shot = Screenshot.entry(Data(count: Screenshot.maxBytes))
        let batch = (0..<20).map { _ in
            AppleIncident.build(error: "x", stackTrace: "", source: "manual", appVersion: "1", commitSha: "abc1234",
                                context: ["screenshot": shot], capturedAt: Date())
        }
        XCTAssertLessThan(try JSONSerialization.data(withJSONObject: batch).count, 8 * 1024 * 1024)
    }
}
