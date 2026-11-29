package dev.incident.android

import kotlin.io.encoding.Base64
import kotlin.io.encoding.ExperimentalEncodingApi

/** Screenshot rules shared by every capture path; parity with the Flutter ScreenshotCollector. */
internal object Screenshot {
    /** Raw PNG cap: 20 of them in base64 keep an upload batch far under the 8 MB ingest limit. */
    const val MAX_BYTES = 128 * 1024
    /** Relative to the dp size, the same meaning as Flutter's pixelRatio. */
    val SCALES = floatArrayOf(1.0f, 0.5f, 0.25f)
    const val MAX_AGE_MS = 10_000L
    /** Crash reports keep whole seconds, so a frame this far after the recorded crash time still counts. */
    const val CLOCK_SLACK_MS = 1_000L
    /** The Dart IncidentMask colour. */
    const val MASK_COLOR = 0xFF1A1A1A.toInt()

    /** The first PNG at or under [maxBytes], largest scale first. Never truncates: null when none fits. */
    fun fitPng(maxBytes: Int = MAX_BYTES, encodeAt: (Float) -> ByteArray?): ByteArray? {
        for (scale in SCALES) {
            val png = try { encodeAt(scale) } catch (_: Exception) { null } ?: continue
            if (png.size <= maxBytes) return png
        }
        return null
    }

    @OptIn(ExperimentalEncodingApi::class)
    fun entry(png: ByteArray, staleCapturedAtMs: Long? = null): Map<String, Any> = buildMap {
        put("format", "png")
        put("bytes", png.size)
        put("image_base64", Base64.encode(png))
        if (staleCapturedAtMs != null) {
            put("stale", true)
            put("captured_at", staleCapturedAtMs)
        }
    }

    fun usable(frameMs: Long, failureMs: Long): Boolean = failureMs - frameMs in -CLOCK_SLACK_MS..MAX_AGE_MS
}

/** What the main thread could do for an exact frame. */
internal sealed interface Exact {
    class Png(val bytes: ByteArray) : Exact
    /** FLAG_SECURE or a Flutter view: this screen is never captured. */
    data object Refused : Exact
    /** No window, a timeout or an error: fall back to the last masked frame. */
    data object Failed : Exact
}

/** Picks the screenshot for one incident. Never throws: a screenshot problem never costs the incident. */
internal class Screenshots(private val frames: LastFrameStore, private val exact: () -> Exact) {
    /** Crashes and handled reports: the exact frame, else a recent last masked frame. */
    fun exactOrLast(failureMs: Long): Map<String, Any>? = guard {
        when (val e = exact()) {
            is Exact.Png -> Screenshot.entry(e.bytes)
            Exact.Refused -> { frames.clear(); null }
            Exact.Failed -> last(failureMs)
        }
    }

    /** ANRs and last launch's native crashes: the last masked frame, if it is recent enough. */
    fun last(failureMs: Long, frame: LastFrameStore.Frame? = frames.read()): Map<String, Any>? = guard {
        frame?.takeIf { Screenshot.usable(it.capturedAtMs, failureMs) }?.let { Screenshot.entry(it.png, it.capturedAtMs) }
    }

    private inline fun guard(block: () -> Map<String, Any>?): Map<String, Any>? = try {
        block()
    } catch (_: Throwable) {
        null
    }
}
