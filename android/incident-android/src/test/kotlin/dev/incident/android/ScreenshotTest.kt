package dev.incident.android

import org.json.JSONArray
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.Base64

class ScreenshotTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun fitPngTakesTheFirstScaleUnderTheCap() {
        val tried = mutableListOf<Float>()
        val png = Screenshot.fitPng(maxBytes = 10) { scale -> tried += scale; ByteArray(if (scale == 1f) 11 else 10) }
        assertEquals(listOf(1f, 0.5f), tried)
        assertEquals(10, png!!.size)
    }

    @Test fun fitPngDropsRatherThanTruncates() {
        assertNull(Screenshot.fitPng(maxBytes = 10) { ByteArray(11) })
    }

    @Test fun fitPngSkipsAScaleThatThrows() {
        val png = Screenshot.fitPng(maxBytes = 10) { scale -> if (scale == 1f) error("boom") else ByteArray(3) }
        assertEquals(3, png!!.size)
    }

    @Test fun exactEntryHasTheDartShape() {
        val e = Screenshot.entry(byteArrayOf(1, 2, 3))
        assertEquals(setOf("format", "bytes", "image_base64"), e.keys)
        assertEquals("png", e["format"]); assertEquals(3, e["bytes"])
        assertArrayEquals(byteArrayOf(1, 2, 3), Base64.getDecoder().decode(e["image_base64"] as String))
    }

    @Test fun staleEntryAddsStaleAndCapturedAt() {
        val e = Screenshot.entry(byteArrayOf(1), staleCapturedAtMs = 1_764_000_000_000)
        assertEquals(true, e["stale"]); assertEquals(1_764_000_000_000L, e["captured_at"])
    }

    @Test fun usableWindowIsTenSecondsBeforeAndOneSecondAfter() {
        val failure = 1_764_000_010_000
        assertTrue(Screenshot.usable(failure - 10_000, failure))
        assertFalse(Screenshot.usable(failure - 10_001, failure))
        assertTrue(Screenshot.usable(failure + 1_000, failure))
        assertFalse(Screenshot.usable(failure + 1_001, failure))
    }

    @Test fun pickerUsesExactThenLastThenNothing() {
        val frames = LastFrameStore(tmp.newFolder(), XorCipher)
        frames.write(byteArrayOf(9), nowMs = 1_764_000_000_000)
        assertEquals(1, Screenshots(frames) { Exact.Png(byteArrayOf(7)) }.exactOrLast(1_764_000_001_000)!!["bytes"])
        val stale = Screenshots(frames) { Exact.Failed }.exactOrLast(1_764_000_001_000)!!
        assertEquals(true, stale["stale"]); assertEquals(1_764_000_000_000L, stale["captured_at"])
        assertNull(Screenshots(frames) { Exact.Failed }.exactOrLast(1_764_000_011_000))
        assertNull(Screenshots(frames) { error("boom") }.exactOrLast(1_764_000_001_000))
    }

    @Test fun refusedScreenClearsTheLastFrame() {
        val frames = LastFrameStore(tmp.newFolder(), XorCipher)
        frames.write(byteArrayOf(9), nowMs = 1_764_000_000_000)
        assertNull(Screenshots(frames) { Exact.Refused }.exactOrLast(1_764_000_001_000))
        assertNull(frames.read())
    }

    @Test fun twentyFullSizeScreenshotsStayUnderTheIngestLimit() {
        val config = IncidentConfig("https://example.com/ingest", "fake-token", "1.0", "abc1234")
        val shot = Screenshot.entry(ByteArray(Screenshot.MAX_BYTES) { it.toByte() })
        val batch = JSONArray((1..20).map {
            NativeIncident.build(RuntimeException("x"), "manual", config, mapOf("device" to mapOf("model" to "x"), "screenshot" to shot))
        })
        assertTrue(batch.toString().toByteArray().size < 8 * 1024 * 1024)
    }
}
