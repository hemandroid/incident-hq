import Foundation

extension IncidentSDK {
    /// The exact masked frame. Off the main thread it hops with `async` and waits at most `timeout`:
    /// `main.sync` deadlocks while main waits on this caller, and a busy main must not hold the report.
    static func exactFrame(timeout: DispatchTimeInterval = .milliseconds(200),
                           capture: @escaping () -> ExactFrame = ScreenCapture.capture) -> ExactFrame {
        if Thread.isMainThread { return capture() }
        let box = FrameBox()
        DispatchQueue.main.async { box.fill(capture) }
        return box.wait(timeout) ?? .failed
    }
}

/// Hands one frame from the main thread to a waiting caller; after a timeout, main skips the work.
final class FrameBox {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var value: ExactFrame?
    private var abandoned = false

    func fill(_ make: () -> ExactFrame) {
        lock.lock()
        let skip = abandoned
        lock.unlock()
        if skip { return }
        let frame = make()
        lock.lock()
        value = frame
        lock.unlock()
        done.signal()
    }

    func wait(_ timeout: DispatchTimeInterval) -> ExactFrame? {
        let arrived = done.wait(timeout: .now() + timeout) == .success
        lock.lock(); defer { lock.unlock() }
        if !arrived { abandoned = true }
        return value
    }
}

/// Saves the masked frame for an uncaught NSException on the main thread, then hands the exception to the
/// handler installed before it (PLCrashReporter's), which records the crash. Install after `enable()`.
enum ExceptionFrame {
    private static var previous: NSUncaughtExceptionHandler?
    private static var save: (() -> Void)?

    static func install(save: @escaping () -> Void) {
        self.save = save
        previous = NSGetUncaughtExceptionHandler()
        NSSetUncaughtExceptionHandler { exception in
            if Thread.isMainThread { ExceptionFrame.save?() }
            ExceptionFrame.previous?(exception)
        }
    }
}
