package dev.incident.android

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

private val LOOPBACK = setOf("127.0.0.1", "localhost", "10.0.2.2")
private const val MAX_REPLY_BYTES = 4096

/** HTTP statuses after which retrying the same payload is pointless, so the sender drops it. */
internal val REJECTED = setOf(400, 401, 413, 422)

internal class Reply(val code: Int, val body: String)

internal fun requireSafeEndpoint(url: URL, appToken: String) {
    require(appToken.isNotBlank()) { "appToken must not be blank" }
    // A CR or LF would let the token inject extra HTTP headers.
    require(appToken.none { it == '\r' || it == '\n' }) { "appToken must not contain line breaks" }
    // The bearer token and crash data must never travel in cleartext; plain http is only for local test servers.
    require(url.protocol == "https" || (url.protocol == "http" && url.host in LOOPBACK)) {
        "endpoint must use https (http only for 127.0.0.1, localhost, 10.0.2.2)"
    }
}

/** The minidump route is the sibling of the ingest route: `/base/ingest` becomes `/base/minidump`. */
internal fun minidumpUrl(endpoint: String): URL = URL(URL(endpoint), "minidump")

/** One authenticated POST; the body of a 2xx reply is read (capped), other replies carry an empty body. */
@Throws(IOException::class)
internal fun postBytes(url: URL, appToken: String, contentType: String, body: ByteArray): Reply {
    val conn = url.openConnection() as HttpURLConnection
    return try {
        // A followed redirect would replay the bearer token to wherever the 3xx points.
        conn.instanceFollowRedirects = false
        conn.requestMethod = "POST"
        conn.connectTimeout = 10_000
        conn.readTimeout = 20_000
        conn.doOutput = true
        conn.setRequestProperty("Content-Type", contentType)
        conn.setRequestProperty("Authorization", "Bearer $appToken")
        conn.outputStream.use { it.write(body) }
        val code = conn.responseCode
        val text = if (code in 200..299) {
            // A manual loop: InputStream.readNBytes needs API 33 and minSdk is 23.
            conn.inputStream.use {
                val buf = ByteArray(MAX_REPLY_BYTES)
                var n = 0
                while (n < buf.size) {
                    val r = it.read(buf, n, buf.size - n)
                    if (r < 0) break
                    n += r
                }
                String(buf, 0, n, Charsets.UTF_8)
            }
        } else {
            ""
        }
        Reply(code, text)
    } finally {
        conn.disconnect()
    }
}
