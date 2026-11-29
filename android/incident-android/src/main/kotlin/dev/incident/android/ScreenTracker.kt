package dev.incident.android

import android.app.Activity
import android.app.Application
import android.os.Bundle

// Resumed screens give the ticket the user's navigation path without any app-side routing hooks.
class ScreenTracker(capacity: Int = 20) : Application.ActivityLifecycleCallbacks {
    private val log = BoundedLog<Map<String, Any>>(capacity)

    override fun onActivityResumed(activity: Activity) =
        log.add(mapOf("t" to isoUtc(System.currentTimeMillis()), "screen" to activity.javaClass.simpleName))

    fun snapshot(): List<Map<String, Any>> = log.snapshot()

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivityStarted(activity: Activity) = Unit
    override fun onActivityPaused(activity: Activity) = Unit
    override fun onActivityStopped(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}
