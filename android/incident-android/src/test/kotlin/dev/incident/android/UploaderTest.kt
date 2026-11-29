package dev.incident.android

import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONArray
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.concurrent.Executor

class UploaderTest {
    @get:Rule val tmp = TemporaryFolder()
    private val server = MockWebServer()
    private val logs = mutableListOf<String>()

    @After fun stop() { try { server.shutdown() } catch (_: Exception) {} }

    private fun store(n: Int): IncidentStore {
        val s = IncidentStore(tmp.newFolder(), XorCipher, maxFiles = 100)
        for (i in 0 until n) s.write(incidentJson("id-$i", 1764000000000L + i))
        return s
    }

    private fun uploader(s: IncidentStore, url: String = server.url("/v1/incidents").toString()) =
        Uploader(s, url, "fake-token", Executor { it.run() }) { logs += it }

    @Test fun sendsHeadersAndJsonArray() {
        server.enqueue(MockResponse().setResponseCode(200))
        val s = store(2)
        uploader(s).drain()
        val req = server.takeRequest()
        assertEquals("Bearer fake-token", req.getHeader("Authorization"))
        assertTrue(req.getHeader("Content-Type")!!.startsWith("application/json"))
        val arr = JSONArray(req.body.readUtf8())
        assertEquals(listOf("id-0", "id-1"), (0 until arr.length()).map { arr.getJSONObject(it).getString("id") })
        assertEquals(0, s.readAll().size)
    }

    @Test fun serverErrorKeepsQueue() {
        server.enqueue(MockResponse().setResponseCode(503))
        val s = store(3)
        uploader(s).drain()
        assertEquals(3, s.readAll().size)
        assertEquals(1, server.requestCount)
    }

    @Test fun rejectedDropsAndLogs() {
        server.enqueue(MockResponse().setResponseCode(401))
        val s = store(2)
        uploader(s).drain()
        assertEquals(0, s.readAll().size)
        assertEquals(listOf("incident upload rejected: HTTP 401"), logs)
    }

    @Test fun batchesOfTwenty() {
        repeat(3) { server.enqueue(MockResponse().setResponseCode(200)) }
        val s = store(45)
        uploader(s).drain()
        val sizes = (0 until 3).map { JSONArray(server.takeRequest().body.readUtf8()).length() }
        assertEquals(listOf(20, 20, 5), sizes)
        assertEquals(0, s.readAll().size)
    }

    @Test fun connectionRefusedKeepsQueue() {
        val url = server.url("/v1/incidents").toString()
        server.shutdown()
        val s = store(2)
        uploader(s, url).drain()
        assertEquals(2, s.readAll().size)
        assertEquals(listOf("incident upload failed: ConnectException"), logs)
    }

    @Test fun redirectNotFollowedKeepsQueue() {
        server.enqueue(MockResponse().setResponseCode(302).setHeader("Location", server.url("/elsewhere")))
        val s = store(2)
        uploader(s).drain()
        assertEquals(1, server.requestCount)
        assertEquals(2, s.readAll().size)
    }

    @Test fun rejectsBlankTokenWithoutLeakingIt() {
        val e = assertThrows(IllegalArgumentException::class.java) {
            Uploader(store(0), "https://example.atlassian.net/v1/incidents", " ", Executor { it.run() })
        }
        assertEquals("appToken must not be blank", e.message)
    }

    @Test fun rejectsTokenWithLineBreak() {
        val e = assertThrows(IllegalArgumentException::class.java) {
            Uploader(store(0), "https://example.atlassian.net/v1/incidents", "fake-token\r\nX-Evil: 1", Executor { it.run() })
        }
        assertEquals("appToken must not contain line breaks", e.message)
    }

    @Test fun rejectsCleartextToNonLoopbackHost() {
        val e = assertThrows(IllegalArgumentException::class.java) {
            Uploader(store(0), "http://example.atlassian.net/v1/incidents", "fake-token", Executor { it.run() })
        }
        assertTrue(e.message!!.startsWith("endpoint must use https"))
        assertTrue(!e.message!!.contains("fake-token"))
    }

    @Test fun acceptsHttpsAndLoopbackHttp() {
        for (url in listOf("https://example.atlassian.net/x", "http://127.0.0.1:8080/x", "http://localhost/x", "http://10.0.2.2:9/x")) {
            Uploader(store(0), url, "fake-token", Executor { it.run() })
        }
    }
}
