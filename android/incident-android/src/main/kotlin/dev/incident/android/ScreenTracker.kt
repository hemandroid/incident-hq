package dev.incident.android

import android.app.Activity
import android.app.Application
import android.os.Bundle
import java.lang.ref.WeakReference

// Resumed screens give the ticket the user's navigation path without any app-side routing hooks.
class ScreenTracker(capacity: Int = 20) : Application.ActivityLifecycleCallbacks {
    private val log = BoundedLog<Map<String, Any>>(capacity)
    // Weak: the SDK must never keep a finished activity alive.
    @Volatile private var resumed: WeakReference<Activity>? = null

    override fun onActivityResumed(activity: Activity) {
        resumed = WeakReference(activity)
        log.add(mapOf("t" to isoUtc(System.currentTimeMillis()), "screen" to activity.javaClass.simpleName))
    }

    override fun onActivityPaused(activity: Activity) {
        if (resumed?.get() === activity) resumed = null
    }

    fun snapshot(): List<Map<String, Any>> = log.snapshot()

    /** The activity on screen now, or null while none is resumed. */
    internal fun current(): Activity? = resumed?.get()

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivityStarted(activity: Activity) = Unit
    override fun onActivityStopped(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}
