#if canImport(UIKit)
import UIKit
import ObjectiveC

/// Records UIKit screens. SwiftUI screens all appear as `UIHostingController<...>`, so SwiftUI apps call
/// `IncidentSDK.screen(_:)` themselves.
enum ScreenTracker {
    private static let lock = NSLock()
    private static var record: ((String) -> Void)?
    /// A `static let` runs its initializer once, so the method is exchanged once however often `install` runs.
    private static let swizzled: Void = {
        let selector = #selector(UIViewController.viewDidAppear(_:))
        guard let method = class_getInstanceMethod(UIViewController.self, selector) else { return }
        typealias Original = @convention(c) (UIViewController, Selector, Bool) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
        let replacement: @convention(block) (UIViewController, Bool) -> Void = { controller, animated in
            original(controller, selector, animated)
            let name = String(describing: type(of: controller))
            // UIKit's own containers (navigation, tab bar, keyboard) are not screens the user sees.
            if name.hasPrefix("UI") || name.hasPrefix("_UI") { return }
            lock.lock()
            let record = ScreenTracker.record
            lock.unlock()
            record?(name)
        }
        method_setImplementation(method, imp_implementationWithBlock(replacement))
    }()

    static func install(_ record: @escaping (String) -> Void) {
        lock.lock()
        self.record = record
        lock.unlock()
        _ = swizzled
    }
}
#endif
