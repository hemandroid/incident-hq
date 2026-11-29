package dev.incident.android

import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.URL

/** Uploads native crash dumps and turns each stored one into a queued incident. */
class MinidumpUploader(
    endpoint: String,
    private val appToken: String,
    private val log: (String) -> Unit = {},
) {
    sealed interface Outcome {
        data class Stored(val id: String) : Outcome
        data object Rejected : Outcome
        data object Retry : Outcome
    }

    private val url: URL = minidumpUrl(endpoint)

    init {
        requireSafeEndpoint(url, appToken)
    }

    fun upload(file: File): Outcome {
        // A missing, empty, oversized or unreadable dump never gets better, so it is dropped rather
        // than retried: a Retry would stall every newer dump behind it on every launch.
        val bytes = try {
            file.takeIf { it.isFile && it.length() in 1..MAX_BYTES }?.readBytes()
        } catch (_: IOException) {
            null
        }
        // Checked again on the bytes read, in case the file grew after the length check.
        if (bytes == null || bytes.isEmpty() || bytes.size > MAX_BYTES) {
            log("minidump upload rejected: dump missing, empty, unreadable or over $MAX_BYTES bytes")
            return Outcome.Rejected
        }
        return try {
            val reply = postBytes(url, appToken, "application/octet-stream", bytes)
            when {
                reply.code == 200 -> parseId(reply.body)?.let { Outcome.Stored(it) } ?: Outcome.Retry
                reply.code in MINIDUMP_REJECTED -> {
                    log("minidump upload rejected: HTTP ${reply.code}")
                    Outcome.Rejected
                }
                else -> Outcome.Retry
            }
        } catch (e: IOException) {
            // Class name only: the message can carry the endpoint host.
            log("minidump upload failed: ${e.javaClass.simpleName}")
            Outcome.Retry
        }
    }

    /**
     * Oldest first; stops at the first retryable failure so the next launch resumes in order. Never throws.
     * [screenshot] gives the screenshot, if any, for a crash at the given time.
     */
    fun uploadPending(
        native: NativeCrashes,
        store: IncidentStore,
        device: Map<String, Any?>,
        screenshot: (createdAtMs: Long) -> Map<String, Any>? = { null },
    ) {
        try {
            for (p in native.pending().sortedBy { it.createdAtMs }) {
                when (val outcome = upload(p.file)) {
                    is Outcome.Stored -> {
                        // Delete only after the incident is queued, so a crash in between loses nothing.
                        val context = buildMap<String, Any?> {
                            put("device", device)
                            screenshot(p.createdAtMs)?.let { put("screenshot", it) }
                        }
                        store.write(NativeIncident.minidump(p, outcome.id, context))
                        native.delete(p.uuid)
                    }
                    Outcome.Rejected -> native.delete(p.uuid)
                    Outcome.Retry -> return
                }
            }
        } catch (e: Exception) {
            log("minidump upload failed: ${e.javaClass.simpleName}")
        }
    }

    private fun parseId(body: String): String? = try {
        JSONObject(body).getString("minidump").takeIf { ID.matches(it) }
    } catch (_: JSONException) {
        null
    }

    private companion object {
        const val MAX_BYTES = 10L * 1024 * 1024
        val ID = Regex("[0-9a-f]{32}")
        // 415 only on this route: the engine refuses a non-octet-stream dump, and resending it cannot help.
        val MINIDUMP_REJECTED = REJECTED + 415
    }
}
