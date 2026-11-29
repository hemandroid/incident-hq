import XCTest
@testable import IncidentApple

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

private final class Fill: NSView {
    let color: NSColor
    init(_ frame: NSRect, _ color: NSColor) { self.color = color; super.init(frame: frame) }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) { color.setFill(); bounds.fill() }
}

@objc(FlutterView) private final class FakeFlutterView: NSView {}

final class ScreenCaptureTests: XCTestCase {
    func testMaskedViewIsAnOpaqueBlock() throws {
        let root = Fill(NSRect(x: 0, y: 0, width: 100, height: 100), .red)
        let secret = Fill(NSRect(x: 10, y: 10, width: 20, height: 20), .blue)  // unflipped: 10 from the bottom
        root.addSubview(secret)
        IncidentSDK.mask(secret)
        guard case .image(let image, let size) = ScreenCapture.render(root) else { return XCTFail("no image") }
        XCTAssertEqual(size, CGSize(width: 100, height: 100))
        let k = image.width / 100
        XCTAssertTrue(Pixels.rgb(image, x: 20 * k, y: 80 * k) == (0x1A, 0x1A, 0x1A))
        let red = Pixels.rgb(image, x: 70 * k, y: 30 * k)
        XCTAssertGreaterThan(red.0, 200)
        XCTAssertLessThan(red.2, 50)
    }

    func testSecureTextFieldIsMasked() throws {
        let root = Fill(NSRect(x: 0, y: 0, width: 100, height: 100), .red)
        root.addSubview(NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 50, height: 30)))
        guard case .image(let image, _) = ScreenCapture.render(root) else { return XCTFail("no image") }
        let k = image.width / 100
        XCTAssertTrue(Pixels.rgb(image, x: 25 * k, y: 85 * k) == (0x1A, 0x1A, 0x1A))
    }

    func testTransparentOrHiddenMaskedViewIsStillMasked() {
        // An animation can still show a view whose model alpha is 0 or whose ancestor is hidden.
        let root = Fill(NSRect(x: 0, y: 0, width: 100, height: 100), .red)
        let faded = Fill(NSRect(x: 10, y: 10, width: 20, height: 20), .blue)
        faded.alphaValue = 0
        root.addSubview(faded)
        IncidentSDK.mask(faded)
        let parent = NSView(frame: NSRect(x: 60, y: 60, width: 30, height: 30))
        parent.isHidden = true
        let child = Fill(NSRect(x: 0, y: 0, width: 30, height: 30), .blue)
        parent.addSubview(child)
        root.addSubview(parent)
        IncidentSDK.mask(child)
        guard case .image(let image, _) = ScreenCapture.render(root) else { return XCTFail("no image") }
        let k = image.width / 100
        XCTAssertTrue(Pixels.rgb(image, x: 20 * k, y: 80 * k) == (0x1A, 0x1A, 0x1A))
        XCTAssertTrue(Pixels.rgb(image, x: 75 * k, y: 25 * k) == (0x1A, 0x1A, 0x1A))
    }

    func testHiddenFlutterViewDoesNotRefuse() {
        let root = Fill(NSRect(x: 0, y: 0, width: 100, height: 100), .red)
        let flutter = FakeFlutterView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        flutter.isHidden = true
        root.addSubview(flutter)
        guard case .image = ScreenCapture.render(root) else { return XCTFail("no image") }
    }

    func testFlutterViewRefusesTheScreen() {
        let root = Fill(NSRect(x: 0, y: 0, width: 100, height: 100), .red)
        root.addSubview(FakeFlutterView(frame: NSRect(x: 0, y: 0, width: 10, height: 10)))
        guard case .refused = ScreenCapture.render(root) else { return XCTFail("expected refused") }
    }
}
#endif

#if canImport(UIKit)
import UIKit

@objc(FlutterView) private final class FakeFlutterView: UIView {}

final class ScreenCaptureTests: XCTestCase {
    func testWindowRendersAtPointSize() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 200))
        window.backgroundColor = .red
        let secure = UITextField(frame: CGRect(x: 0, y: 0, width: 50, height: 30))
        secure.isSecureTextEntry = true
        window.addSubview(secure)
        guard case .image(let image, let size) = ScreenCapture.render(window) else { return XCTFail("no image") }
        XCTAssertEqual(size, CGSize(width: 100, height: 200))
        XCTAssertEqual(image.width, 100)
        XCTAssertTrue(Pixels.rgb(image, x: 25, y: 15) == (0x1A, 0x1A, 0x1A))
    }

    func testTransparentOrHiddenMaskedViewIsStillMasked() {
        // drawHierarchy shows the animated state: a view fading out has model alpha 0 but is still drawn.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.backgroundColor = .red
        let faded = UIView(frame: CGRect(x: 10, y: 10, width: 20, height: 20))
        faded.alpha = 0
        window.addSubview(faded)
        IncidentSDK.mask(faded)
        let parent = UIView(frame: CGRect(x: 60, y: 60, width: 30, height: 30))
        parent.isHidden = true
        let child = UIView(frame: CGRect(x: 0, y: 0, width: 30, height: 30))
        parent.addSubview(child)
        window.addSubview(parent)
        IncidentSDK.mask(child)
        guard case .image(let image, _) = ScreenCapture.render(window) else { return XCTFail("no image") }
        XCTAssertTrue(Pixels.rgb(image, x: 20, y: 20) == (0x1A, 0x1A, 0x1A))
        XCTAssertTrue(Pixels.rgb(image, x: 75, y: 75) == (0x1A, 0x1A, 0x1A))
    }

    func testFlutterViewRefusesTheScreen() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.addSubview(FakeFlutterView(frame: CGRect(x: 0, y: 0, width: 10, height: 10)))
        guard case .refused = ScreenCapture.render(window) else { return XCTFail("expected refused") }
    }
}
#endif
