package dev.incident.android

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONArray
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit

@RunWith(AndroidJUnit4::class)
class CrashCaptureTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val queueDir = File(context.noBackupFilesDir, "incident/queue")
    private val server = MockWebServer()
    private val original = Thread.getDefaultUncaughtExceptionHandler()

    @Before fun clean() { queueDir.deleteRecursively() }

    @After fun restore() {
        Thread.setDefaultUncaughtExceptionHandler(original)
        IncidentSDK.resetForTest()
        server.shutdown()
        queueDir.deleteRecursively()
    }

    @Test fun crashOnBackgroundThreadIsQueuedThenUploaded() {
        // A no-op previous handler keeps the test process alive after the chain runs.
        Thread.setDefaultUncaughtExceptionHandler { _, _ -> }
        server.enqueue(MockResponse().setResponseCode(200))
        val config = IncidentConfig(server.url("/v1/incidents").toString(), "fake-token", "1.0", "abc1234")
        IncidentSDK.init(context, config)

        val t = Thread { throw IllegalStateException("boom") }
        t.start()
        t.join()

        val queued = queueDir.listFiles { f -> f.name.endsWith(".inc") }!!
        assertEquals(1, queued.size)

        val fresh = IncidentStore(queueDir, KeystoreCipher())
        Uploader(fresh, config.endpoint, config.appToken, Executor { it.run() }).drain()
        val req = server.takeRequest(5, TimeUnit.SECONDS)!!
        val incident = JSONArray(req.body.readUtf8()).getJSONObject(0)
        assertEquals("jvmCrash", incident.getString("source"))
        assertEquals("jvm", incident.getString("runtime"))
        assertTrue(incident.getString("error").contains("boom"))
    }
}
