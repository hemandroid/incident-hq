package dev.incident.android

import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.text.InputType
import android.view.View
import android.view.WindowManager
import android.widget.EditText
import android.widget.FrameLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.flutter.embedding.android.FlutterView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ScreenCaptureTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val activity = instrumentation.startActivitySync(
        Intent(instrumentation.targetContext, TestScreenActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
    ) as TestScreenActivity

    private fun show(build: (FrameLayout) -> Unit): FrameLayout {
        lateinit var root: FrameLayout
        instrumentation.runOnMainSync {
            root = FrameLayout(activity).apply { setBackgroundColor(Color.RED); build(this) }
            activity.setContentView(root)
        }
        instrumentation.waitForIdleSync()
        return root
    }

    private fun capture(): Exact {
        lateinit var result: Exact
        instrumentation.runOnMainSync { result = ScreenCapture().captureOnMain(activity) }
        return result
    }

    /** The decoded pixel at [view]'s centre; the PNG is at dp size. */
    private fun pixelAt(view: View, png: ByteArray): Int {
        val bitmap = BitmapFactory.decodeByteArray(png, 0, png.size)
        val at = IntArray(2)
        instrumentation.runOnMainSync { view.getLocationInWindow(at) }
        val k = bitmap.width.toFloat() / activity.window.decorView.width
        return bitmap.getPixel(((at[0] + view.width / 2) * k).toInt(), ((at[1] + view.height / 2) * k).toInt())
    }

    @Test fun maskedViewIsAnOpaqueBlockAndTheRestIsDrawn() {
        lateinit var secret: View
        lateinit var open: View
        show { root ->
            secret = View(activity).apply { setBackgroundColor(Color.BLUE) }.also { IncidentSDK.mask(it) }
            open = View(activity).apply { setBackgroundColor(Color.GREEN) }
            root.addView(secret, FrameLayout.LayoutParams(300, 300).apply { leftMargin = 0; topMargin = 300 })
            root.addView(open, FrameLayout.LayoutParams(300, 300).apply { leftMargin = 400; topMargin = 300 })
        }
        val png = (capture() as Exact.Png).bytes
        assertTrue(png.size <= Screenshot.MAX_BYTES)
        assertEquals(Screenshot.MASK_COLOR, pixelAt(secret, png))
        assertEquals(Color.GREEN, pixelAt(open, png))
    }

    @Test fun passwordFieldIsMaskedWithoutBeingTagged() {
        lateinit var field: EditText
        show { root ->
            field = EditText(activity).apply {
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
                setText("hunter2")
            }
            root.addView(field, FrameLayout.LayoutParams(400, 200).apply { topMargin = 300 })
        }
        assertEquals(Screenshot.MASK_COLOR, pixelAt(field, (capture() as Exact.Png).bytes))
    }

    @Test fun flagSecureWindowIsRefused() {
        show { }
        instrumentation.runOnMainSync { activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE) }
        instrumentation.waitForIdleSync()
        assertEquals(Exact.Refused, capture())
        instrumentation.runOnMainSync { activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
    }

    @Test fun screenWithAFlutterViewIsRefused() {
        show { root -> root.addView(FlutterView(activity), FrameLayout.LayoutParams(100, 100)) }
        assertEquals(Exact.Refused, capture())
    }

    @Test fun eachScaleStepsDown() {
        show { }
        val big = ScreenCapture(maxBytes = Int.MAX_VALUE).captureOnMainSync()
        val small = ScreenCapture(maxBytes = big.size - 1).captureOnMainSync()
        assertNotEquals(big.size, small.size)
        val wBig = BitmapFactory.decodeByteArray(big, 0, big.size).width
        val wSmall = BitmapFactory.decodeByteArray(small, 0, small.size).width
        assertEquals(wBig / 2.0, wSmall.toDouble(), 1.0)
    }

    private fun ScreenCapture.captureOnMainSync(): ByteArray {
        lateinit var r: Exact
        instrumentation.runOnMainSync { r = captureOnMain(activity) }
        return (r as Exact.Png).bytes
    }
}
