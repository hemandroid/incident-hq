package dev.incident.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.assertThrows
import org.junit.Test

class NativeIncidentTest {
    private val config = IncidentConfig("http://127.0.0.1", "fake-token", "1.0.0", "abc123")

    private fun build(e: Throwable) = NativeIncident.build(
        e, "uncaught", config, mapOf("screen" to "home"),
        now = 1764000000000, id = "id-1", threadName = "main",
    )

    @Test fun buildsV2Incident() {
        val j = build(IllegalStateException("boom"))
        assertEquals(2, j.getInt("schema"))
        assertEquals("jvm", j.getString("runtime"))
        assertEquals("id-1", j.getString("id"))
        assertEquals("2025-11-24T16:00:00.000Z", j.getString("captured_at"))
        assertEquals("java.lang.IllegalStateException: boom", j.getString("error"))
        assertTrue(j.getString("stack_trace").startsWith("java.lang.IllegalStateException: boom"))
        assertEquals("android", j.getString("platform"))
        assertEquals("abc123", j.getString("commit_sha"))
        assertEquals("main", j.getJSONObject("context").getString("thread"))
        assertEquals("home", j.getJSONObject("context").getString("screen"))
    }

    @Test fun minidumpIncidentUsesCrashedBuildFields() {
        val report = PendingMinidump("u-1", java.io.File("x.dmp"), 1764000000000, "0.9", "old-sha")
        val j = NativeIncident.minidump(report, "m".repeat(32), mapOf("device" to mapOf("model" to "x")))
        val expected = mapOf(
            "schema" to 2, "runtime" to "native", "id" to "u-1", "captured_at" to "2025-11-24T16:00:00.000Z",
            "source" to "nativeCrash", "error" to "Native crash", "stack_trace" to "", "app_version" to "0.9",
            "commit_sha" to "old-sha", "platform" to "android",
        )
        for ((k, v) in expected) assertEquals(k, v, j.get(k))
        assertEquals(expected.size + 1, j.length())
        val ctx = j.getJSONObject("context")
        assertEquals("m".repeat(32), ctx.getString("minidump"))
        assertEquals("x", ctx.getJSONObject("device").getString("model"))
    }

    @Test fun nullMessageUsesClassName() {
        assertEquals("java.lang.IllegalStateException", build(IllegalStateException()).getString("error"))
    }

    @Test fun causeChainInStackTrace() {
        val j = build(RuntimeException("outer", IllegalArgumentException("inner")))
        assertTrue(j.getString("stack_trace").contains("Caused by: java.lang.IllegalArgumentException: inner"))
    }

    @Test fun blankConfigRejected() {
        assertTrue(assertThrows(IllegalArgumentException::class.java) { IncidentConfig(" ", "t", "1", "s") }.message!!.contains("endpoint"))
        assertTrue(assertThrows(IllegalArgumentException::class.java) { IncidentConfig("e", "", "1", "s") }.message!!.contains("appToken"))
        for (ms in listOf(0L, -1L)) {
            assertTrue(assertThrows(IllegalArgumentException::class.java) { IncidentConfig("e", "t", "1", "s", anrThresholdMs = ms) }.message!!.contains("anrThresholdMs"))
        }
    }
}
