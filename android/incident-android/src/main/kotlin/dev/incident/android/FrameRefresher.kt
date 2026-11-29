package dev.incident.android

import android.app.Activity
import android.app.Application
import android.graphics.Bitmap
import android.os.Bundle
import android.os.Handler
import android.view.ViewTreeObserver
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Keeps the last masked frame fresh while an activity is in the foreground: after the first draw of each
 * resumed activity, every 2 s after that, and once more on pause. Lifecycle callbacks and [refresh] run on
 * the main thread; encoding and file work run on [io].
 */
internal class FrameRefresher(
    private val capture: ScreenCapture,
    private val frames: LastFrameStore,
    private val main: Handler,
    private val io: Executor,
) : Application.ActivityLifecycleCallbacks {
    private var activity: Activity? = null
    private var previous: Bitmap? = null
    private val tick = Runnable { refresh(); schedule() }

    override fun onActivityResumed(activity: Activity) {
        this.activity = activity
        main.removeCallbacks(tick)
        afterNextDraw(activity) { refresh(); schedule() }
    }

    override fun onActivityPaused(activity: Activity) {
        if (this.activity !== activity) return
        refresh() // still on screen: the frame the user left on
        main.removeCallbacks(tick)
        this.activity = null
    }

    fun refresh() {
        val activity = activity ?: return
        try {
            when (val plan = capture.plan(activity)) {
                ScreenCapture.Plan.Refused -> {
                    previous = null
                    io.execute { frames.clear() }
                }
                ScreenCapture.Plan.Empty -> Unit
                is ScreenCapture.Plan.Draw -> {
                    val bitmap = capture.drawMasked(plan)
                    val now = System.currentTimeMillis()
                    if (previous?.sameAs(bitmap) == true) {
                        bitmap.recycle()
                        io.execute { frames.touch(now) }
                    } else {
                        previous = bitmap
                        io.execute { store(bitmap, now) }
                    }
                }
            }
        } catch (_: Throwable) {
            // A failed refresh keeps the previous frame; the next tick tries again.
        }
    }

    private fun store(bitmap: Bitmap, now: Long) {
        try {
            // Too big or unwritable: delete, so a later touch can never re-date an older picture.
            capture.encode(bitmap)?.let { frames.write(it, now) } ?: frames.clear()
        } catch (_: Throwable) {
            frames.clear()
        }
    }

    private fun schedule() {
        main.removeCallbacks(tick)
        if (activity != null) main.postDelayed(tick, INTERVAL_MS)
    }

    private fun afterNextDraw(activity: Activity, block: () -> Unit) {
        val root = activity.window?.decorView ?: return
        val fired = AtomicBoolean(false)
        root.viewTreeObserver.addOnDrawListener(object : ViewTreeObserver.OnDrawListener {
            override fun onDraw() {
                if (!fired.compareAndSet(false, true)) return
                val listener = this
                // A draw listener cannot remove itself inside onDraw; the post runs after this frame.
                main.post {
                    root.viewTreeObserver.takeIf { it.isAlive }?.removeOnDrawListener(listener)
                    if (this@FrameRefresher.activity === activity) block()
                }
            }
        })
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivityStarted(activity: Activity) = Unit
    override fun onActivityStopped(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit

    private companion object {
        const val INTERVAL_MS = 2_000L
    }
}
