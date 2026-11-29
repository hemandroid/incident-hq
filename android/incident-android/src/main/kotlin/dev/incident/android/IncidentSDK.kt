package dev.incident.android

import android.app.Application
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import java.io.File
import java.util.concurrent.Executors

object IncidentSDK {
    private const val TAG = "IncidentSDK"

    private class Runtime(
        val config: IncidentConfig,
        val store: IncidentStore,
        val uploader: Uploader,
        val breadcrumbs: Breadcrumbs,
        val screens: ScreenTracker,
        val app: Application,
        var watchdog: AnrWatchdog? = null,
    )

    @Volatile private var runtime: Runtime? = null
    private var warnedUninitialized = false

    val isInitialized: Boolean get() = runtime != null

    @Synchronized
    fun init(context: Context, config: IncidentConfig) {
        if (runtime != null) {
            Log.w(TAG, "init called twice; ignoring")
            return
        }
        // noBackupFilesDir keeps the queue out of cloud backups and device transfers.
        val store = IncidentStore(File(context.noBackupFilesDir, "incident/queue"), KeystoreCipher())
        val executor = Executors.newSingleThreadExecutor { r -> Thread(r, "incident-upload").apply { isDaemon = true } }
        val uploader = Uploader(store, config.endpoint, config.appToken, executor) { Log.w(TAG, it) }
        val screens = ScreenTracker()
        val app = context.applicationContext as Application
        app.registerActivityLifecycleCallbacks(screens)
        val rt = Runtime(config, store, uploader, Breadcrumbs(), screens, app)
        runtime = rt
        Thread.setDefaultUncaughtExceptionHandler(
            CrashHandler(Thread.getDefaultUncaughtExceptionHandler()) { thread, error ->
                persist(rt, error, "jvmCrash", thread.name)
            },
        )
        if (config.captureAnr) rt.watchdog = startWatchdog(rt)
        // Same single-thread executor as the drain, so dumps become incidents before the drain sends them.
        NativeHook.start(app, config)?.let { native ->
            executor.execute {
                MinidumpUploader(config.endpoint, config.appToken) { Log.w(TAG, it) }
                    .uploadPending(native, store, DeviceInfo.snapshot())
            }
        }
        uploader.drain()
    }

    // Test seam: the singleton outlives each instrumented test, so the init-twice guard would
    // otherwise make every later test silently reuse the first test's store and endpoint.
    @Synchronized
    internal fun resetForTest() {
        runtime?.let {
            it.watchdog?.stop()
            it.app.unregisterActivityLifecycleCallbacks(it.screens)
        }
        runtime = null
        warnedUninitialized = false
    }

    fun report(error: Throwable) {
        val rt = ready() ?: return
        guarded("report") {
            persist(rt, error, "manual", Thread.currentThread().name)
            rt.uploader.drain()
        }
    }

    fun breadcrumb(message: String) {
        ready()?.breadcrumbs?.add(message)
    }

    private fun startWatchdog(rt: Runtime): AnrWatchdog {
        val main = Looper.getMainLooper()
        val handler = Handler(main)
        return AnrWatchdog(
            thresholdMs = rt.config.anrThresholdMs,
            postToMain = { handler.post(it) },
            mainStack = { main.thread.stackTrace },
            // Monotonic and paused in deep sleep like Thread.sleep: wall-clock jumps or a wake-up
            // before the looper runs the tick would otherwise file a false ANR.
            clock = SystemClock::uptimeMillis,
            sleep = Thread::sleep,
        ) { stack, blockedMs ->
            guarded("anr report") {
                val text = "ANR: main thread blocked for $blockedMs ms"
                // The app is alive, so unlike a crash this uploads immediately.
                persist(rt, Throwable(text).apply { stackTrace = stack }, "anr", main.thread.name, text, mapOf("blocked_ms" to blockedMs))
                rt.uploader.drain()
            }
        }.also { it.start() }
    }

    // Reporting runs on app and watchdog threads; a failure must never propagate into them.
    private fun guarded(label: String, block: () -> Unit) {
        try {
            block()
        } catch (e: Exception) {
            Log.w(TAG, "$label failed: ${e.javaClass.simpleName}")
        }
    }

    private fun persist(
        rt: Runtime,
        error: Throwable,
        source: String,
        threadName: String,
        errorText: String? = null,
        anr: Map<String, Any>? = null,
    ) {
        val context = mutableMapOf(
            "device" to DeviceInfo.snapshot(),
            "routes" to rt.screens.snapshot(),
            "breadcrumbs" to rt.breadcrumbs.snapshot(),
        )
        if (anr != null) context["anr"] = anr
        rt.store.write(NativeIncident.build(error, source, rt.config, context, threadName = threadName, errorText = errorText))
    }

    @Synchronized
    private fun ready(): Runtime? {
        runtime?.let { return it }
        if (!warnedUninitialized) {
            warnedUninitialized = true
            Log.w(TAG, "call ignored: IncidentSDK.init has not run")
        }
        return null
    }
}
