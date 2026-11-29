import Foundation

/// Detects a blocked main thread: posts a tick to it and, when the tick is not run within `thresholdMs`,
/// calls `onDetect` (the moment to capture the stack) and keeps watching. It reports once per stall, when
/// the main thread answers again (the real blocked time) or at `capMs` if it never does.
/// All platform access is injected so cycles are testable.
final class HangWatchdog {
    /// A flag two threads share: the tick (main thread sets it) and the alive token (stop clears it).
    final class Flag {
        private let lock = NSLock()
        private var raised: Bool
        init(_ raised: Bool) { self.raised = raised }
        var value: Bool {
            get { lock.lock(); defer { lock.unlock() }; return raised }
            set { lock.lock(); defer { lock.unlock() }; raised = newValue }
        }
    }

    private static let stepMs = 500

    static let defaultCapMs = 30_000

    private let thresholdMs: Int
    private let capMs: Int
    private let postToMain: (@escaping () -> Void) -> Void
    private let clock: () -> UInt64
    private let sleep: (Int) -> Void
    private let onDetect: () -> Void
    private let onHang: (_ blockedMs: Int, _ stillBlocked: Bool) -> Void
    // Guarded by `lock`. Each start gets its own token, so stop() then start() before the old thread
    // exits cannot revive the old loop and run two watchdogs.
    private let lock = NSLock()
    private var token: Flag?

    init(thresholdMs: Int, capMs: Int = HangWatchdog.defaultCapMs, postToMain: @escaping (@escaping () -> Void) -> Void,
         clock: @escaping () -> UInt64, sleep: @escaping (Int) -> Void, onDetect: @escaping () -> Void,
         onHang: @escaping (_ blockedMs: Int, _ stillBlocked: Bool) -> Void) {
        self.thresholdMs = thresholdMs
        self.capMs = capMs
        self.postToMain = postToMain
        self.clock = clock
        self.sleep = sleep
        self.onDetect = onDetect
        self.onHang = onHang
    }

    /// The incident headline: a capped report is a lower bound, so it says so.
    static func headline(blockedMs: Int, stillBlocked: Bool) -> String {
        stillBlocked ? "Hang: main thread still blocked after \(blockedMs / 1000) s" : "Hang: main thread blocked for \(blockedMs) ms"
    }

    func start() {
        lock.lock()
        defer { lock.unlock() }
        if token != nil { return }
        let alive = Flag(true)
        token = alive
        let thread = Thread { while alive.value { self.cycle(alive) } }
        thread.name = "incident-hang"
        thread.start()
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        token?.value = false
        token = nil
    }

    /// One tick round-trip. Blocks until the main thread answers (or `alive` is cleared), so a long stall is
    /// reported once and re-arms only after the main thread recovers. The tick flag is per cycle, so a late
    /// tick from an earlier cycle cannot mask a new stall. Stopping mid-stall files nothing: the stall's end is unknown.
    func cycle(_ alive: Flag) {
        let ticked = Flag(false)
        // The main thread stamps the moment it answered, so the duration is exact, not rounded up to a step.
        // endedAt is written before the flag is raised and read after it is seen, so the flag's lock orders it.
        // begin is taken before the tick is posted, so endedAt >= begin on a monotonic clock and the
        // subtraction cannot underflow even when the main thread answers before this thread runs again.
        var endedAt: UInt64 = 0
        let begin = clock()
        postToMain { endedAt = self.clock(); ticked.value = true }
        var detected = false
        var capped = false
        while alive.value {
            sleep(Self.stepMs)
            if ticked.value {
                if detected && !capped { onHang(Int(endedAt - begin), false) }
                return
            }
            let blocked = Int(clock() - begin)
            if !detected && blocked >= thresholdMs {
                detected = true
                onDetect()
            }
            if detected && !capped && blocked >= capMs {
                capped = true
                onHang(blocked, true)
            }
        }
    }
}
