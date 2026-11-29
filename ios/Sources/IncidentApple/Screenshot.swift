import CoreGraphics
import Foundation
import ImageIO

/// Screenshot rules shared by every capture path; parity with the Flutter ScreenshotCollector.
enum Screenshot {
    /// Raw PNG cap: 20 of them in base64 keep an upload batch far under the 8 MB ingest limit.
    static let maxBytes = 128 * 1024
    /// Relative to the point size, the same meaning as Flutter's pixelRatio.
    static let scales: [CGFloat] = [1.0, 0.5, 0.25]
    static let maxAge: TimeInterval = 10
    /// Crash reports keep whole seconds, so a frame this far after the recorded crash time still counts.
    static let clockSlack: TimeInterval = 1
    /// The Dart IncidentMask colour, #1A1A1A.
    private static let maskGray: CGFloat = 0x1A / 255

    /// Paints `masks` (points, origin top-left) as opaque blocks over `image`, which shows `pointSize`
    /// points. Each block is grown by one pixel and rounded outward. Runs before any downscale.
    static func masked(_ image: CGImage, pointSize: CGSize, masks: [CGRect]) -> CGImage? {
        if masks.isEmpty { return image }
        let width = image.width, height = image.height
        guard pointSize.width > 0, pointSize.height > 0, let ctx = context(width: width, height: height) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let sx = CGFloat(width) / pointSize.width, sy = CGFloat(height) / pointSize.height
        ctx.setFillColor(red: maskGray, green: maskGray, blue: maskGray, alpha: 1)
        for mask in masks {
            // CoreGraphics counts y from the bottom.
            let rect = CGRect(x: mask.minX * sx, y: CGFloat(height) - mask.maxY * sy, width: mask.width * sx, height: mask.height * sy)
            ctx.fill(rect.insetBy(dx: -1, dy: -1).integral)
        }
        return ctx.makeImage()
    }

    /// The first PNG at or under `maxBytes`, largest scale first. Never truncates: nil when none fits.
    static func fitPng(_ masked: CGImage, pointSize: CGSize, maxBytes: Int = maxBytes) -> Data? {
        for scale in scales {
            let width = max(1, Int((pointSize.width * scale).rounded()))
            let height = max(1, Int((pointSize.height * scale).rounded()))
            if let png = png(masked, width: width, height: height), png.count <= maxBytes { return png }
        }
        return nil
    }

    static func png(_ image: CGImage, width: Int, height: Int) -> Data? {
        guard let ctx = context(width: width, height: height) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        // "public.png" rather than UTType, which needs macOS 11.
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, scaled, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    static func entry(_ png: Data, staleCapturedAt: Date? = nil) -> [String: Any] {
        var entry: [String: Any] = ["format": "png", "bytes": png.count, "image_base64": png.base64EncodedString()]
        if let at = staleCapturedAt {
            entry["stale"] = true
            entry["captured_at"] = Int64((at.timeIntervalSince1970 * 1000).rounded())
        }
        return entry
    }

    static func usable(_ frameAt: Date, failureAt: Date) -> Bool {
        let age = failureAt.timeIntervalSince(frameAt)
        return age >= -clockSlack && age <= maxAge
    }

    private static func context(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}

/// What the main thread could do for an exact frame.
enum ExactFrame {
    case png(Data)
    /// A Flutter view is on screen: never captured.
    case refused
    /// No window, a timeout or an error: fall back to the last masked frame.
    case failed
}
