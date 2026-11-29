package dev.incident.android

import android.content.Context
import android.util.Log
import java.io.File

/** Source of minidumps left by a native crash; implemented by the optional incident-android-ndk module. */
interface NativeCrashes {
    fun pending(): List<PendingMinidump>
    fun delete(uuid: String)
}

/** Version fields belong to the build that crashed, which may differ from the build now running. */
data class PendingMinidump(
    val uuid: String,
    val file: File,
    val createdAtMs: Long,
    val appVersion: String,
    val commitSha: String,
)

internal object NativeHook {
    /** Finds the NDK module by reflection so apps without native code carry none of it. */
    fun start(context: Context, config: IncidentConfig): NativeCrashes? = try {
        Class.forName("dev.incident.android.ndk.IncidentNative")
            .getMethod("start", Context::class.java, IncidentConfig::class.java)
            .invoke(null, context, config) as NativeCrashes?
    } catch (_: ClassNotFoundException) {
        null
    } catch (e: Throwable) {
        Log.w("IncidentSDK", "native crash capture unavailable: ${e.javaClass.simpleName}")
        null
    }
}
