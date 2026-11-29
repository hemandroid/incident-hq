import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
typealias PlatformView = UIView
#elseif canImport(AppKit)
import AppKit
typealias PlatformView = NSView
#endif

/// Views painted as opaque blocks in every screenshot. Weak, so masking never keeps a view alive.
enum MaskRegistry {
    private static let lock = NSLock()
    private static let views = NSHashTable<AnyObject>.weakObjects()

    static func add(_ view: AnyObject) {
        lock.lock(); defer { lock.unlock() }
        views.add(view)
    }

    static func contains(_ view: AnyObject) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return views.contains(view)
    }
}

extension IncidentSDK {
    #if canImport(UIKit)
    /// Paints `view` as an opaque block in every screenshot. Safe to call before `start`.
    public static func mask(_ view: UIView) { MaskRegistry.add(view) }
    #elseif canImport(AppKit)
    /// Paints `view` as an opaque block in every screenshot. Safe to call before `start`.
    public static func mask(_ view: NSView) { MaskRegistry.add(view) }
    #endif
}

/// Renders the key window as a masked image at point size. Main thread only.
enum ScreenCapture {
    enum Render {
        case image(CGImage, CGSize)
        case refused
        case unavailable
    }

    static func capture() -> ExactFrame {
        switch render() {
        case .image(let image, let size): return Screenshot.fitPng(image, pointSize: size).map(ExactFrame.png) ?? .failed
        case .refused: return .refused
        case .unavailable: return .failed
        }
    }

    static func render() -> Render {
        #if canImport(UIKit)
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        return window.map(render) ?? .unavailable
        #elseif canImport(AppKit)
        return (NSApp?.keyWindow ?? NSApp?.mainWindow)?.contentView.map(render) ?? .unavailable
        #endif
    }

    #if canImport(UIKit)
    static func render(_ window: UIWindow) -> Render {
        let size = window.bounds.size
        guard size.width > 0, size.height > 0 else { return .unavailable }
        var masks: [CGRect] = []
        guard collect(window, root: window, shown: true, into: &masks) else { return .refused }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            // false: never force a layout pass, which may be unsafe while the app is failing.
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard let cg = image.cgImage, let masked = Screenshot.masked(cg, pointSize: size, masks: masks) else { return .unavailable }
        return .image(masked, size)
    }

    /// Masks registered and secure views even when hidden or transparent: the model can say hidden while an
    /// animation still draws the view, and a block over an invisible view reveals nothing.
    private static func collect(_ view: UIView, root: UIView, shown: Bool, into masks: inout [CGRect]) -> Bool {
        // The root is what gets rendered, even when it is not shown yet.
        let shown = shown && (view === root || mayShow(view))
        if isFlutter(view) { return !shown }
        if MaskRegistry.contains(view) || (view as? UITextField)?.isSecureTextEntry == true {
            masks.append(view.convert(view.bounds, to: root))
            // drawHierarchy draws the animated (presentation) state, which may sit elsewhere mid-transition.
            if let layer = view.layer.presentation(), let rootLayer = root.layer.presentation() {
                masks.append(layer.convert(layer.bounds, to: rootLayer))
            }
            return true
        }
        for sub in view.subviews where !collect(sub, root: root, shown: shown, into: &masks) { return false }
        return true
    }

    /// False only when both the model and any in-flight animation hide the view.
    private static func mayShow(_ view: UIView) -> Bool {
        let p = view.layer.presentation()
        let hidden = view.isHidden && (p?.isHidden ?? true)
        let clear = view.alpha < 0.01 && (p.map { $0.opacity < 0.01 } ?? true)
        return !hidden && !clear
    }
    #elseif canImport(AppKit)
    /// `cacheDisplay` reads the view's own drawing: no Screen Recording permission is involved.
    static func render(_ view: NSView) -> Render {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return .unavailable }
        var masks: [CGRect] = []
        guard collect(view, root: view, shown: true, into: &masks) else { return .refused }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return .unavailable }
        view.cacheDisplay(in: bounds, to: rep)
        guard let cg = rep.cgImage, let masked = Screenshot.masked(cg, pointSize: bounds.size, masks: masks) else { return .unavailable }
        return .image(masked, bounds.size)
    }

    /// Masks registered and secure views even when hidden or transparent: a block over an invisible view reveals nothing.
    private static func collect(_ view: NSView, root: NSView, shown: Bool, into masks: inout [CGRect]) -> Bool {
        let shown = shown && (view === root || (!view.isHidden && view.alphaValue >= 0.01))
        if isFlutter(view) { return !shown }
        if MaskRegistry.contains(view) || view is NSSecureTextField {
            var rect = view.convert(view.bounds, to: root)
            // Masks are top-left; an unflipped root counts y from the bottom.
            if !root.isFlipped { rect.origin.y = root.bounds.height - rect.maxY }
            masks.append(rect)
            return true
        }
        for sub in view.subviews where !collect(sub, root: root, shown: shown, into: &masks) { return false }
        return true
    }
    #endif

    /// The Dart SDK owns Flutter UI: a native capture would bypass IncidentMask.
    private static func isFlutter(_ view: PlatformView) -> Bool { NSStringFromClass(type(of: view)) == "FlutterView" }
}
