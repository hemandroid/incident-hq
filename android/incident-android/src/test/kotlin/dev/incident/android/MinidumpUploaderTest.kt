package dev.incident.android

import android.content.ContextWrapper
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.net.URL

class MinidumpUploaderTest {
    @get:Rule val tmp = TemporaryFolder()
    private val server = MockWebServer()
    private val logs = mutableListOf<String>()
    private val id = "0123456789abcdef0123456789abcdef"

    @After fun stop() { try { server.shutdown() } catch (_: Exception) {} }

    private fun uploader(path: String = "/base/ingest") =
        MinidumpUploader(server.url(path).toString(), "fake-token") { logs += it }

    private fun dump(bytes: ByteArray = "MDMPdata".toByteArray()) = tmp.newFile().also { it.writeBytes(bytes) }

    private fun ok(body: String = """{"minidump":"$id"}""") = MockResponse().setResponseCode(200).setBody(body)

    private class FakeNative(var reports: List<PendingMinidump>) : NativeCrashes {
        val deleted = mutableListOf<String>()
        override fun pending() = reports
        override fun delete(uuid: String) { deleted += uuid }
    }

    private fun report(uuid: String, at: Long, file: File = dump()) = PendingMinidump(uuid, file, at, "0.9", "old-sha")

    @Test fun minidumpUrlIsSiblingOfIngest() {
        assertEquals(URL("https://h/base/minidump"), minidumpUrl("https://h/base/ingest"))
        assertEquals(URL("https://h/minidump"), minidumpUrl("https://h/ingest"))
    }

    @Test fun sendsBytesAndHeadersToMinidumpRoute() {
        server.enqueue(ok())
        assertEquals(MinidumpUploader.Outcome.Stored(id), uploader().upload(dump()))
        val req = server.takeRequest()
        assertEquals("/base/minidump", req.path)
        assertEquals("Bearer fake-token", req.getHeader("Authorization"))
        assertEquals("application/octet-stream", req.getHeader("Content-Type"))
        assertEquals("MDMPdata", req.body.readUtf8())
    }

    @Test fun badIdInOkReplyRetries() {
        for (body in listOf("""{"minidump":"x"}""", """{"minidump":"${id.uppercase()}"}""", "not json", "{}")) {
            server.enqueue(ok(body))
            assertEquals(body, MinidumpUploader.Outcome.Retry, uploader().upload(dump()))
        }
    }

    @Test fun rejectedStatusesAreDroppedAndLogged() {
        for (code in listOf(400, 401, 413, 415, 422)) {
            server.enqueue(MockResponse().setResponseCode(code))
            assertEquals("$code", MinidumpUploader.Outcome.Rejected, uploader().upload(dump()))
        }
        assertTrue(logs.contains("minidump upload rejected: HTTP 415"))
    }

    @Test fun otherStatusesRetry() {
        for (code in listOf(429, 500, 503)) {
            server.enqueue(MockResponse().setResponseCode(code))
            assertEquals("$code", MinidumpUploader.Outcome.Retry, uploader().upload(dump()))
        }
    }

    @Test fun redirectIsNotFollowed() {
        val other = MockWebServer()
        try {
            server.enqueue(MockResponse().setResponseCode(302).setHeader("Location", other.url("/x").toString()))
            assertEquals(MinidumpUploader.Outcome.Retry, uploader().upload(dump()))
            assertEquals(0, other.requestCount)
        } finally {
            other.shutdown()
        }
    }

    @Test fun unreachableServerRetriesWithoutThrowing() {
        val u = uploader()
        server.shutdown()
        assertEquals(MinidumpUploader.Outcome.Retry, u.upload(dump()))
        assertTrue(logs.single().startsWith("minidump upload failed: "))
    }

    @Test fun oversizedDumpIsRejectedWithoutRequest() {
        val big = dump(ByteArray(10 * 1024 * 1024 + 1))
        assertEquals(MinidumpUploader.Outcome.Rejected, uploader().upload(big))
        assertEquals(0, server.requestCount)
    }

    @Test fun missingOrEmptyDumpIsRejectedWithoutRequest() {
        val missing = File(tmp.root, "gone.dmp")
        val dir = tmp.newFolder()
        for (f in listOf(missing, dump(ByteArray(0)), dir)) {
            assertEquals(f.name, MinidumpUploader.Outcome.Rejected, uploader().upload(f))
        }
        assertEquals(0, server.requestCount)
    }

    @Test fun missingDumpDoesNotBlockNewerOnes() {
        server.enqueue(ok())
        val store = IncidentStore(tmp.newFolder(), XorCipher, maxFiles = 100)
        val native = FakeNative(listOf(report("a", 1, File(tmp.root, "gone.dmp")), report("b", 2)))
        uploader().uploadPending(native, store, emptyMap())
        assertEquals(listOf("a", "b"), native.deleted)
        assertEquals(listOf("b"), store.readAll().map { it.second.getString("id") })
    }

    @Test fun unsafeEndpointOrTokenRejected() {
        assertThrows(IllegalArgumentException::class.java) { MinidumpUploader("http://example.com/ingest", "fake-token") }
        assertThrows(IllegalArgumentException::class.java) { MinidumpUploader("https://example.com/ingest", "a\nb") }
    }

    @Test fun uploadPendingStoresIncidentsThenDeletesOldestFirst() {
        server.enqueue(ok()); server.enqueue(ok("""{"minidump":"${"f".repeat(32)}"}"""))
        val store = IncidentStore(tmp.newFolder(), XorCipher, maxFiles = 100)
        val native = FakeNative(listOf(report("b", 2000), report("a", 1000)))
        uploader().uploadPending(native, store, mapOf("model" to "x"))
        assertEquals(listOf("a", "b"), native.deleted)
        val stored = store.readAll().map { it.second }
        assertEquals(setOf("a", "b"), stored.map { it.getString("id") }.toSet())
        val a = stored.first { it.getString("id") == "a" }
        assertEquals(id, a.getJSONObject("context").getString("minidump"))
        assertEquals("x", a.getJSONObject("context").getJSONObject("device").getString("model"))
        assertEquals("old-sha", a.getString("commit_sha"))
    }

    @Test fun retryStopsAndKeepsRemaining() {
        server.enqueue(ok()); server.enqueue(MockResponse().setResponseCode(503))
        val store = IncidentStore(tmp.newFolder(), XorCipher, maxFiles = 100)
        val native = FakeNative(listOf(report("a", 1), report("b", 2), report("c", 3)))
        uploader().uploadPending(native, store, emptyMap())
        assertEquals(listOf("a"), native.deleted)
        assertEquals(1, store.readAll().size)
        assertEquals(2, server.requestCount)
    }

    @Test fun rejectedDumpIsDeletedAndNotStored() {
        server.enqueue(MockResponse().setResponseCode(401))
        val store = IncidentStore(tmp.newFolder(), XorCipher, maxFiles = 100)
        val native = FakeNative(listOf(report("a", 1)))
        uploader().uploadPending(native, store, emptyMap())
        assertEquals(listOf("a"), native.deleted)
        assertEquals(0, store.readAll().size)
    }

    @Test fun uploadPendingNeverThrows() {
        val broken = object : NativeCrashes {
            override fun pending(): List<PendingMinidump> = throw IllegalStateException("db gone")
            override fun delete(uuid: String) = Unit
        }
        uploader().uploadPending(broken, IncidentStore(tmp.newFolder(), XorCipher, maxFiles = 100), emptyMap())
        assertEquals(listOf("minidump upload failed: IllegalStateException"), logs)
    }

    @Test fun nativeHookIsNullWithoutNdkModule() {
        assertNull(NativeHook.start(ContextWrapper(null), IncidentConfig("http://127.0.0.1", "fake-token", "1", "s")))
    }

    @Test fun uploadPendingAttachesTheScreenshotForEachDumpTime() {
        server.enqueue(ok())
        val store = IncidentStore(tmp.newFolder(), XorCipher, maxFiles = 100)
        val asked = mutableListOf<Long>()
        uploader().uploadPending(FakeNative(listOf(report("a", 5_000))), store, emptyMap()) { at ->
            asked += at
            Screenshot.entry(byteArrayOf(1), staleCapturedAtMs = at - 2_000)
        }
        assertEquals(listOf(5_000L), asked)
        val shot = store.readAll().single().second.getJSONObject("context").getJSONObject("screenshot")
        assertEquals(true, shot.getBoolean("stale"))
        assertEquals(3_000L, shot.getLong("captured_at"))
    }
}
