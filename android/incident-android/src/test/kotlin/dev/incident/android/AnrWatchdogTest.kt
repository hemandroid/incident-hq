package dev.incident.android

import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AnrWatchdogTest {
    private var now = 0L
    private val pending = ArrayList<Runnable>()
    private val reports = ArrayList<Long>()
    private val stack = arrayOf(StackTraceElement("App", "block", "App.kt", 1))
    private val alive = AtomicBoolean(true)

    // Main thread recovers once the fake clock passes [recoverAt]; Long.MAX_VALUE never ends the
    // cycle on its own, so tests that never recover clear [alive] from [onSleep].
    private fun watchdog(
        recoverAt: () -> Long,
        immediate: Boolean = false,
        onSleep: () -> Unit = {},
    ): AnrWatchdog =
        AnrWatchdog(
            thresholdMs = 1_000,
            postToMain = { if (immediate) it.run() else pending.add(it) },
            mainStack = { stack },
            clock = { now },
            sleep = {
                now += it
                if (now >= recoverAt()) {
                    pending.forEach(Runnable::run)
                    pending.clear()
                }
                onSleep()
            },
            onAnr = { s, ms ->
                assertEquals(stack.toList(), s.toList())
                reports.add(ms)
            },
        )

    @Test
    fun `responsive main thread is never reported`() {
        val w = watchdog({ 0 }, immediate = true)
        repeat(5) { w.cycle(alive) }
        assertTrue(reports.isEmpty())
    }

    @Test
    fun `stall past threshold is reported exactly once with blocked time`() {
        val w = watchdog({ 1_700 })
        w.cycle(alive)
        assertEquals(1, reports.size)
        assertTrue(reports[0] >= 1_000)
    }

    @Test
    fun `stall of three thresholds still reports once`() {
        val w = watchdog({ 3_500 })
        w.cycle(alive)
        assertEquals(1, reports.size)
    }

    @Test
    fun `stall that recovers then stalls again reports twice`() {
        var recoverAt = 1_700L
        val w = watchdog({ recoverAt })
        w.cycle(alive)
        recoverAt = now + 1_700
        w.cycle(alive)
        assertEquals(2, reports.size)
    }

    @Test
    fun `stall shorter than threshold is not reported`() {
        val w = watchdog({ 500 })
        w.cycle(alive)
        assertTrue(reports.isEmpty())
    }

    @Test
    fun `cleared token ends a cycle blocked on a dead main thread`() {
        watchdog({ Long.MAX_VALUE }, onSleep = { alive.set(false) }).cycle(alive)
        assertTrue(reports.isEmpty())
    }

    @Test
    fun `stop then immediate start leaves one watchdog thread`() {
        val sleepers = ConcurrentHashMap.newKeySet<Thread>()
        val w = AnrWatchdog(
            thresholdMs = Long.MAX_VALUE,
            postToMain = { },
            mainStack = { stack },
            clock = { 0 },
            sleep = {
                sleepers.add(Thread.currentThread())
                Thread.sleep(1)
            },
            onAnr = { _, _ -> },
        )
        w.start()
        while (sleepers.isEmpty()) Thread.sleep(1)
        w.stop()
        w.start()
        Thread.sleep(100)
        sleepers.clear()
        Thread.sleep(100)
        w.stop()
        assertEquals(1, sleepers.size)
    }
}
