package dev.incident.android

import java.util.concurrent.atomic.AtomicBoolean

/**
 * Detects a blocked main thread: posts a tick to it and reports once per stall when the tick
 * is not run within [thresholdMs]. All platform access is injected so cycles are testable.
 */
class AnrWatchdog(
    private val thresholdMs: Long,
    private val postToMain: (Runnable) -> Unit,
    private val mainStack: () -> Array<StackTraceElement>,
    private val clock: () -> Long,
    private val sleep: (Long) -> Unit,
    private val onAnr: (stack: Array<StackTraceElement>, blockedMs: Long) -> Unit,
) {
    // Guarded by this. Each start gets its own token, so a stop()+start() before the old thread
    // exits cannot revive the old loop and run two watchdogs.
    private var alive: AtomicBoolean? = null
    private var thread: Thread? = null

    @Synchronized
    fun start() {
        if (thread != null) return
        val token = AtomicBoolean(true).also { alive = it }
        thread = Thread({ while (token.get()) cycle(token) }, "incident-anr").apply {
            isDaemon = true
            start()
        }
    }

    @Synchronized
    fun stop() {
        alive?.set(false)
        alive = null
        thread?.interrupt()
        thread = null
    }

    // One tick round-trip. Blocks until the main thread answers (or [token] is cleared), so a long
    // stall is reported once and re-arms only after the main thread recovers. The tick flag is
    // per cycle so a late tick from an earlier cycle or thread cannot mask a new stall.
    internal fun cycle(token: AtomicBoolean) {
        val ticked = AtomicBoolean(false)
        postToMain(Runnable { ticked.set(true) })
        val begin = clock()
        var reported = false
        do {
            try {
                sleep(STEP_MS)
            } catch (_: InterruptedException) {
                return
            }
            val blocked = clock() - begin
            if (!reported && !ticked.get() && blocked >= thresholdMs) {
                reported = true
                onAnr(mainStack(), blocked)
            }
        } while (!ticked.get() && token.get())
    }

    private companion object {
        const val STEP_MS = 500L
    }
}
