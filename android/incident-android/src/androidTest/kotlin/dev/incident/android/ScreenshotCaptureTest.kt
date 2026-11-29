package dev.incident.android

import android.app.Activity
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.util.Base64
import android.view.View
import android.widget.FrameLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.concurrent.TimeUnit

@RunWith(AndroidJUnit4::class)
class ScreenshotCaptureTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val dir = File(context.noBackupFilesDir, "incident")
    private val server = MockWebServer()

    @Before fun clean() { dir.deleteRecursively() }

    @After fun tearDown() {
        IncidentSDK.resetForTest()
        server.shutdown()
        dir.deleteRecursively()
    }

    private lateinit var activity: Activity
    private lateinit var secret: View

    private fun startWithScreen(screenshots: Boolean) {
        server.enqueue(MockResponse().setResponseCode(200))
        IncidentSDK.init(context, IncidentConfig(server.url("/v1/incidents").toString(), "fake-token", "1.0", "abc1234", captureScreenshots = screenshots))
        activity = instrumentation.startActivitySync(
            Intent(context, TestScreenActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        instrumentation.runOnMainSync {
            activity.setContentView(FrameLayout(activity).apply {
                setBackgroundColor(Color.RED)
                secret = View(activity).apply { setBackgroundColor(Color.BLUE) }.also { IncidentSDK.mask(it) }
                addView(secret, FrameLayout.LayoutParams(200, 200).apply { topMargin = 200 })
            })
        }
        instrumentation.waitForIdleSync()
    }

    private fun uploadedContext(): JSONObject =
        JSONArray(server.takeRequest(10, TimeUnit.SECONDS)!!.body.readUtf8()).getJSONObject(0).getJSONObject("context")

    /** The masked view's centre is the mask colour; the red root beside it is drawn. */
    private fun assertMasked(shot: JSONObject) {
        val png = Base64.decode(shot.getString("image_base64"), Base64.DEFAULT)
        val bitmap = BitmapFactory.decodeByteArray(png, 0, png.size)
        val at = IntArray(2)
        var rootWidth = 0
        instrumentation.runOnMainSync {
            secret.getLocationInWindow(at)
            rootWidth = activity.window.decorView.width
        }
        val k = bitmap.width.toFloat() / rootWidth
        val y = ((at[1] + secret.height / 2) * k).toInt()
        assertEquals(Screenshot.MASK_COLOR, bitmap.getPixel(((at[0] + secret.width / 2) * k).toInt(), y))
        assertEquals(Color.RED, bitmap.getPixel(((at[0] + secret.width + 100) * k).toInt(), y))
    }

    @Test fun reportOnMainCarriesAnExactScreenshot() {
        startWithScreen(screenshots = true)
        instrumentation.runOnMainSync { IncidentSDK.report(RuntimeException("x")) }
        val shot = uploadedContext().getJSONObject("screenshot")
        assertEquals("png", shot.getString("format"))
        assertTrue(shot.getInt("bytes") in 1..Screenshot.MAX_BYTES)
        assertFalse(shot.has("stale"))
        assertMasked(shot)
    }

    @Test fun reportFromABackgroundThreadCarriesAnExactScreenshot() {
        startWithScreen(screenshots = true)
        Thread { IncidentSDK.report(RuntimeException("x")) }.apply { start(); join() }
        val shot = uploadedContext().getJSONObject("screenshot")
        assertFalse(shot.has("stale"))
        assertMasked(shot)
    }

    @Test fun screenshotsOffMeansNone() {
        startWithScreen(screenshots = false)
        IncidentSDK.report(RuntimeException("x"))
        assertFalse(uploadedContext().has("screenshot"))
        assertFalse(File(dir, "frames").exists())
    }
}
