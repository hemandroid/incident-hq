package dev.incident.android

import org.json.JSONArray
import java.net.URL
import java.util.concurrent.Executor

/** Sends queued incidents in batches of up to 20, oldest first. */
class Uploader(
    private val store: IncidentStore,
    endpoint: String,
    private val appToken: String,
    private val executor: Executor,
    private val log: (String) -> Unit = {},
) {
    private val url = URL(endpoint)

    init {
        requireSafeEndpoint(url, appToken)
    }

    /** Schedules one drain on the executor. Never throws. */
    fun drain() {
        try {
            executor.execute { drainNow() }
        } catch (e: Exception) {
            log("incident upload not scheduled: ${e.message}")
        }
    }

    private fun drainNow() {
        try {
            for (batch in store.readAll().chunked(BATCH)) {
                val code = post(JSONArray(batch.map { it.second }).toString()) ?: return
                when {
                    code in 200..299 -> store.delete(batch.map { it.first })
                    code in REJECTED -> {
                        log("incident upload rejected: HTTP $code")
                        store.delete(batch.map { it.first })
                    }
                    else -> return
                }
            }
        } catch (e: Exception) {
            log("incident upload failed: ${e.message}")
        }
    }

    /** Returns the HTTP status, or null on an I/O failure. */
    private fun post(body: String): Int? = try {
        postBytes(url, appToken, "application/json", body.toByteArray(Charsets.UTF_8)).code
    } catch (e: java.io.IOException) {
        // Class name only: the message can carry the endpoint host.
        log("incident upload failed: ${e.javaClass.simpleName}")
        null
    }

    private companion object {
        const val BATCH = 20
    }
}
