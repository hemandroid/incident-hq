import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Keeps the last masked frame fresh while the app is active: on every screen change, every 2 s, and once
/// more as the app resigns active. Rendering runs on the main thread; encoding and file work on `io`.
final class FrameRefresher {
    static let interval: TimeInterval = 2

    private let frames: FrameFile
    private let render: () -> ScreenCapture.Render
    private let now: () -> Date
    private let io = DispatchQueue(label: "dev.incident.frames")
    private var timer: Timer?
    private var previous: Data?
    private var observers: [NSObjectProtocol] = []

    init(frames: FrameFile, render: @escaping () -> ScreenCapture.Render = ScreenCapture.render,
         now: @escaping () -> Date = Date.init) {
        self.frames = frames
        self.render = render
        self.now = now
    }

    /// Main thread.
    func start() {
        let center = NotificationCenter.default
        #if canImport(UIKit)
        let (active, resign) = (UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification)
        let isActive = UIApplication.shared.applicationState == .active
        #elseif canImport(AppKit)
        let (active, resign) = (NSApplication.didBecomeActiveNotification, NSApplication.willResignActiveNotification)
        let isActive = NSApp?.isActive ?? false
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenChanged()
        })
        #endif
        observers.append(center.addObserver(forName: active, object: nil, queue: .main) { [weak self] _ in self?.resume() })
        observers.append(center.addObserver(forName: resign, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()  // still on screen: the frame the user left on
            self?.timer?.invalidate()
            self?.timer = nil
        })
        if isActive { resume() }
    }

    /// Main thread.
    func stop() {
        timer?.invalidate()
        timer = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    /// Main thread. A new screen: refresh now and restart the 2 s clock.
    func screenChanged() {
        if timer != nil { resume() }
    }

    /// Main thread.
    func refresh() {
        let at = now()
        switch render() {
        case .refused:
            previous = nil
            io.async { self.frames.clear() }
        case .unavailable:
            break
        case .image(let image, let size):
            let pixels = image.dataProvider?.data as Data?
            if let pixels, pixels == previous {
                io.async { self.frames.touch(at: at) }
                return
            }
            previous = pixels
            io.async {
                // Too big or unwritable: delete, so a later touch can never re-date an older picture.
                guard let png = Screenshot.fitPng(image, pointSize: size), (try? self.frames.write(png, at: at)) != nil else {
                    return self.frames.clear()
                }
            }
        }
    }

    /// Waits for queued file work. Tests only.
    func flush() { io.sync {} }

    private func resume() {
        timer?.invalidate()
        refresh()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.refresh() }
        // Common modes: keep refreshing while the user scrolls.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
