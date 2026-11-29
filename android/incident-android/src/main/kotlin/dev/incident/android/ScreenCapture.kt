package dev.incident.android

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.method.PasswordTransformationMethod
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.TextView
import java.io.ByteArrayOutputStream
import java.util.Collections
import java.util.WeakHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.roundToInt

/** Draws the current screen as a masked PNG. Parity with the Flutter ScreenshotCollector. */
internal class ScreenCapture(private val maxBytes: Int = Screenshot.MAX_BYTES) {
    sealed interface Plan {
        /** FLAG_SECURE or a Flutter view: never captured. */
        data object Refused : Plan
        /** No window, or not laid out yet. */
        data object Empty : Plan
        /** [masks] are in window pixels; [scale] maps window pixels to dp (Flutter's pixelRatio 1.0). */
        class Draw(val root: View, val masks: List<RectF>, val scale: Float) : Plan {
            val width: Int get() = max(1, (root.width * scale).roundToInt())
            val height: Int get() = max(1, (root.height * scale).roundToInt())
        }
    }

    /** Main thread only. */
    fun plan(activity: Activity): Plan {
        val window = activity.window ?: return Plan.Empty
        if (window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE != 0) return Plan.Refused
        val root = window.peekDecorView() ?: return Plan.Empty
        if (root.width == 0 || root.height == 0) return Plan.Empty
        val masks = ArrayList<RectF>()
        if (!collect(root, masks)) return Plan.Refused
        return Plan.Draw(root, masks, 1f / activity.resources.displayMetrics.density)
    }

    /** Main thread only. Draws the view tree at dp size, then masks it. SurfaceView content comes out empty. */
    fun drawMasked(plan: Plan.Draw): Bitmap {
        val bitmap = Bitmap.createBitmap(plan.width, plan.height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.scale(plan.scale, plan.scale)
        plan.root.draw(canvas)
        mask(bitmap, plan)
        return bitmap
    }

    /** Main thread only: the exact masked frame. */
    fun captureOnMain(activity: Activity?): Exact {
        activity ?: return Exact.Failed
        return try {
            when (val plan = plan(activity)) {
                Plan.Refused -> Exact.Refused
                Plan.Empty -> Exact.Failed
                is Plan.Draw -> encode(drawMasked(plan))?.let { Exact.Png(it) } ?: Exact.Failed
            }
        } catch (_: Throwable) {
            Exact.Failed
        }
    }

    /** [bitmap] is masked and at dp size; smaller scales are made from it, so masking always comes first. */
    fun encode(bitmap: Bitmap): ByteArray? = Screenshot.fitPng(maxBytes) { scale ->
        val scaled = if (scale == 1f) bitmap else Bitmap.createScaledBitmap(
            bitmap, max(1, (bitmap.width * scale).roundToInt()), max(1, (bitmap.height * scale).roundToInt()), true,
        )
        try {
            ByteArrayOutputStream().also { scaled.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
        } finally {
            if (scaled !== bitmap) scaled.recycle()
        }
    }

    /** Opaque blocks, grown by one pixel and rounded outward, so no edge pixel of masked content survives. */
    internal fun mask(bitmap: Bitmap, plan: Plan.Draw) {
        if (plan.masks.isEmpty()) return
        val canvas = Canvas(bitmap)
        val paint = Paint().apply { color = Screenshot.MASK_COLOR; isAntiAlias = false }
        val k = plan.scale
        for (r in plan.masks) {
            canvas.drawRect(floor(r.left * k) - 1, floor(r.top * k) - 1, ceil(r.right * k) + 1, ceil(r.bottom * k) + 1, paint)
        }
    }

    /** False when a Flutter view is on screen: the Dart SDK owns it, and a native capture would bypass IncidentMask. */
    private fun collect(view: View, out: MutableList<RectF>): Boolean {
        if (view.visibility != View.VISIBLE) return true
        if (view.javaClass.name.startsWith("io.flutter.")) return false
        if (isMasked(view)) {
            val at = IntArray(2).also(view::getLocationInWindow)
            out += RectF(at[0].toFloat(), at[1].toFloat(), (at[0] + view.width).toFloat(), (at[1] + view.height).toFloat())
            return true
        }
        if (view is ViewGroup) for (i in 0 until view.childCount) if (!collect(view.getChildAt(i), out)) return false
        return true
    }

    private fun isMasked(view: View): Boolean =
        view in masked ||
            (view is TextView && view.transformationMethod is PasswordTransformationMethod)

    /**
     * The exact masked frame from any thread, within [budgetMs]. On main it draws directly. Elsewhere one
     * main-thread message walks the masks and draws the tree, so nothing can move between the two; the caller
     * encodes. A blocked main thread costs the caller at most [budgetMs]; the caller then falls back to the
     * last masked frame.
     */
    // ponytail: View.draw, not PixelCopy, off main too. The window buffer can lag the views' current positions
    // (a scroll without a draw), so its masks could miss. Cost: SurfaceView content comes out empty.
    fun captureExact(activity: Activity?, main: Handler, budgetMs: Long = BUDGET_MS): Exact {
        activity ?: return Exact.Failed
        if (Looper.myLooper() == Looper.getMainLooper()) return captureOnMain(activity)
        val deadline = SystemClock.uptimeMillis() + budgetMs
        val planned = AtomicReference<Plan>(Plan.Empty)
        val drawn = AtomicReference<Bitmap?>()
        val ready = CountDownLatch(1)
        // Front of the queue: a responsive main thread answers within one message.
        main.postAtFrontOfQueue {
            try {
                val plan = plan(activity)
                planned.set(plan)
                if (plan is Plan.Draw && left(deadline) > 0) drawn.set(drawMasked(plan))
            } catch (_: Throwable) {
            } finally {
                ready.countDown()
            }
        }
        if (!ready.await(left(deadline), TimeUnit.MILLISECONDS)) return Exact.Failed
        if (planned.get() === Plan.Refused) return Exact.Refused
        return try {
            drawn.get()?.let(::encode)?.let { Exact.Png(it) } ?: Exact.Failed
        } catch (_: Throwable) {
            Exact.Failed
        }
    }

    private fun left(deadline: Long) = deadline - SystemClock.uptimeMillis()

    companion object {
        const val BUDGET_MS = 200L

        /**
         * Views passed to IncidentSDK.mask. Weak, so the SDK never keeps a view alive. A registry rather than a
         * view tag: the Flutter plugin compiles these sources without this library's resources.
         */
        val masked: MutableSet<View> = Collections.newSetFromMap(Collections.synchronizedMap(WeakHashMap()))
    }
}
