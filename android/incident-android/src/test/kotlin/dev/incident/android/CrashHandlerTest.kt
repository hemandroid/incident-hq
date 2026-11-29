package dev.incident.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

class CrashHandlerTest {
    private val error = IllegalStateException("boom")

    @Test fun previousHandlerGetsSameThreadAndError() {
        val seen = mutableListOf<Pair<Thread, Throwable>>()
        val recorded = mutableListOf<Throwable>()
        val t = Thread.currentThread()
        CrashHandler({ th, e -> seen += th to e }) { _, e -> recorded += e }.uncaughtException(t, error)
        assertEquals(1, seen.size)
        assertSame(t, seen[0].first)
        assertSame(error, seen[0].second)
        assertEquals(listOf<Throwable>(error), recorded)
    }

    @Test fun previousHandlerStillRunsWhenRecordThrows() {
        var called = false
        CrashHandler({ _, _ -> called = true }) { _, _ -> throw RuntimeException("disk full") }
            .uncaughtException(Thread.currentThread(), error)
        assertEquals(true, called)
    }

    @Test fun nullPreviousDoesNotThrow() {
        var recorded = false
        CrashHandler(null) { _, _ -> recorded = true }.uncaughtException(Thread.currentThread(), error)
        assertEquals(true, recorded)
    }

    @Test fun recordRunsBeforePreviousHandler() {
        val order = mutableListOf<String>()
        CrashHandler({ _, _ -> order += "previous" }) { _, _ -> order += "record" }
            .uncaughtException(Thread.currentThread(), error)
        assertEquals(listOf("record", "previous"), order)
    }
}
