package dev.incident.android

import android.content.Intent
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONArray
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit

private object XorCipherForTest : PayloadCipher {
    override fun encrypt(plain: ByteArray) = ByteArray(plain.size) { (plain[it].toInt() xor 0x5a).toByte() }
    override fun decrypt(sealed: ByteArray) = encrypt(sealed)
}

@RunWith(AndroidJUnit4::class)
class FrameRefresherTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val frames = LastFrameStore(context.cacheDir.resolve("frames-test").apply { deleteRecursively() }, XorCipherForTest)
    private val refresher = FrameRefresher(ScreenCapture(), frames, Handler(Looper.getMainLooper()), Executor { it.run() })

    private fun launch(): TestScreenActivity {
        val activity = instrumentation.startActivitySync(
            Intent(context, TestScreenActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as TestScreenActivity
        instrumentation.runOnMainSync { activity.setContentView(FrameLayout(activity).apply { setBackgroundColor(Color.RED) }) }
        instrumentation.waitForIdleSync()
        return activity
    }

    private fun open(): TestScreenActivity = launch().also { a -> instrumentation.runOnMainSync { refresher.onActivityResumed(a) } }

    @Test fun refreshWritesOnceThenOnlyTouchesForTheSamePixels() {
        open()
        instrumentation.runOnMainSync { refresher.refresh() }
        val first = frames.read()!!
        Thread.sleep(1_100) // some file systems keep whole seconds
        instrumentation.runOnMainSync { refresher.refresh() }
        val second = frames.read()!!
        assertTrue(first.png.contentEquals(second.png))
        assertTrue(second.capturedAtMs > first.capturedAtMs)
    }

    @Test fun secureScreenDeletesTheLastFrame() {
        val activity = open()
        instrumentation.runOnMainSync { refresher.refresh() }
        assertNotNull(frames.read())
        instrumentation.runOnMainSync {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            refresher.refresh()
        }
        assertNull(frames.read())
        instrumentation.runOnMainSync { activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
    }

    @Test fun anrIncidentCarriesTheLastFrameAsStale() {
        val server = MockWebServer().apply { enqueue(MockResponse().setResponseCode(200)) }
        val dir = File(context.noBackupFilesDir, "incident").apply { deleteRecursively() }
        try {
            IncidentSDK.init(context, IncidentConfig(server.url("/v1/incidents").toString(), "fake-token", "1.0", "abc1234",
                anrThresholdMs = 500, captureScreenshots = true))
            launch()
            Thread.sleep(2_500) // the first-draw refresh and one tick
            instrumentation.runOnMainSync { Thread.sleep(1_500) }
            val batch = JSONArray(server.takeRequest(10, TimeUnit.SECONDS)!!.body.readUtf8())
            val anr = (0 until batch.length()).map { batch.getJSONObject(it) }.first { it.getString("source") == "anr" }
            val shot = anr.getJSONObject("context").getJSONObject("screenshot")
            assertTrue(shot.getBoolean("stale"))
            val blockStart = parseIsoUtc(anr.getString("captured_at")) - anr.getJSONObject("context").getJSONObject("anr").getLong("blocked_ms")
            assertTrue(Screenshot.usable(shot.getLong("captured_at"), blockStart))
        } finally {
            IncidentSDK.resetForTest()
            server.shutdown()
            dir.deleteRecursively()
        }
    }
}
