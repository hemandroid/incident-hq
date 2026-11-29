package dev.incident.android

import org.json.JSONObject
import java.util.UUID

object NativeIncident {
    fun build(
        error: Throwable,
        source: String,
        config: IncidentConfig,
        context: Map<String, Any?>,
        now: Long = System.currentTimeMillis(),
        id: String = UUID.randomUUID().toString(),
        threadName: String = Thread.currentThread().name,
        errorText: String? = null,
    ): JSONObject {
        val name = error::class.java.name
        return envelope(
            runtime = "jvm",
            id = id,
            capturedMs = now,
            source = source,
            error = errorText ?: if (error.message == null) name else "$name: ${error.message}",
            stack = error.stackTraceToString(),
            appVersion = config.appVersion,
            commitSha = config.commitSha,
            context = context,
            extra = "thread" to threadName,
        )
    }

    /** The version fields come from the report: the build that crashed, not the one now running. */
    fun minidump(report: PendingMinidump, minidumpId: String, context: Map<String, Any?>): JSONObject = envelope(
        runtime = "native",
        id = report.uuid,
        capturedMs = report.createdAtMs,
        source = "nativeCrash",
        error = "Native crash",
        stack = "",
        appVersion = report.appVersion,
        commitSha = report.commitSha,
        context = context,
        extra = "minidump" to minidumpId,
    )

    private fun envelope(
        runtime: String,
        id: String,
        capturedMs: Long,
        source: String,
        error: String,
        stack: String,
        appVersion: String,
        commitSha: String,
        context: Map<String, Any?>,
        extra: Pair<String, String>,
    ): JSONObject {
        val ctx = JSONObject()
        for ((k, v) in context) ctx.put(k, toJson(v))
        ctx.put(extra.first, extra.second)
        return JSONObject()
            .put("schema", 2)
            .put("runtime", runtime)
            .put("id", id)
            .put("captured_at", isoUtc(capturedMs))
            .put("source", source)
            .put("error", error)
            .put("stack_trace", stack)
            .put("app_version", appVersion)
            .put("commit_sha", commitSha)
            .put("platform", "android")
            .put("context", ctx)
    }

    private fun toJson(v: Any?): Any? = when (v) {
        null -> JSONObject.NULL
        is Map<*, *> -> JSONObject().also { o -> v.forEach { (k, x) -> o.put(k.toString(), toJson(x)) } }
        is Iterable<*> -> org.json.JSONArray().also { a -> v.forEach { a.put(toJson(it)) } }
        else -> v
    }
}
