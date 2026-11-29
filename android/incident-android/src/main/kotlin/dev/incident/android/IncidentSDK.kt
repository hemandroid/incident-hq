package dev.incident.android

import android.app.Application
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.View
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
        val frames: LastFrameStore,
        val shots: Screenshots?,
        val refresher: FrameRefresher?,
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
        val cipher = KeystoreCipher()
        val store = IncidentStore(File(context.noBackupFilesDir, "incident/queue"), cipher)
        val frames = LastFrameStore(File(context.noBackupFilesDir, "incident/frames"), cipher)
        val executor = Executors.newSingleThreadExecutor { r -> Thread(r, "incident-upload").apply { isDaemon = true } }
        val uploader = Uploader(store, config.endpoint, config.appToken, executor) { Log.w(TAG, it) }
        val screens = ScreenTracker()
        val app = context.applicationContext as Application
        app.registerActivityLifecycleCallbacks(screens)
        var shots: Screenshots? = null
        var refresher: FrameRefresher? = null
        if (config.captureScreenshots) {
            // Before anything can write a frame: last launch's frame stays for its native crash.
            frames.rotate()
            val main = Handler(Looper.getMainLooper())
            val capture = ScreenCapture()
            shots = Screenshots(frames) { capture.captureExact(screens.current(), main) }
            val io = Executors.newSingleThreadExecutor { r -> Thread(r, "incident-frames").apply { isDaemon = true } }
            refresher = FrameRefresher(capture, frames, main, io).also(app::registerActivityLifecycleCallbacks)
        } else {
            frames.clearAll()
        }
        val rt = Runtime(config, store, uploader, Breadcrumbs(), screens, app, frames, shots, refresher)
        runtime = rt
        Thread.setDefaultUncaughtExceptionHandler(
            CrashHandler(Thread.getDefaultUncaughtExceptionHandler()) { thread, error ->
                persist(rt, error, "jvmCrash", thread.name, screenshot = rt.shots?.exactOrLast(System.currentTimeMillis()))
            },
        )
        if (config.captureAnr) rt.watchdog = startWatchdog(rt)
        // Same single-thread executor as the drain, so dumps become incidents before the drain sends them.
        NativeHook.start(app, config)?.let { native ->
            executor.execute {
                val previous = shots?.let { frames.takePrevious() }
                MinidumpUploader(config.endpoint, config.appToken) { Log.w(TAG, it) }
                    .uploadPending(native, store, DeviceInfo.snapshot()) { at -> shots?.last(at, previous) }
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
            it.refresher?.let(it.app::unregisterActivityLifecycleCallbacks)
        }
        runtime = null
        warnedUninitialized = false
    }

    fun report(error: Throwable) {
        val rt = ready() ?: return
        guarded("report") {
            persist(rt, error, "manual", Thread.currentThread().name, screenshot = rt.shots?.exactOrLast(System.currentTimeMillis()))
            rt.uploader.drain()
        }
    }

    fun breadcrumb(message: String) {
        ready()?.breadcrumbs?.add(message)
    }

    /** Paints [view] as an opaque block in every screenshot. Safe to call before [init]. */
    fun mask(view: View) {
        ScreenCapture.masked.add(view)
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
                // The failure starts when main stopped responding, not when the watchdog noticed.
                val screenshot = rt.shots?.last(System.currentTimeMillis() - blockedMs)
                persist(rt, Throwable(text).apply { stackTrace = stack }, "anr", main.thread.name, text, mapOf("blocked_ms" to blockedMs), screenshot)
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
        screenshot: Map<String, Any>? = null,
    ) {
        val context = mutableMapOf(
            "device" to DeviceInfo.snapshot(),
            "routes" to rt.screens.snapshot(),
            "breadcrumbs" to rt.breadcrumbs.snapshot(),
        )
        if (anr != null) context["anr"] = anr
        if (screenshot != null) context["screenshot"] = screenshot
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
