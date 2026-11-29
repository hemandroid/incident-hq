package dev.incident.android.ndk

import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.system.Os
import android.system.OsConstants
import dev.incident.android.IncidentConfig

internal val TEST_CONFIG = IncidentConfig("http://127.0.0.1:1/ingest", "fake-token", "1.0", "abc1234")

/** Runs in its own process, so the SIGSEGV kills only it and the test process can read the dump. */
class CrasherService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        checkNotNull(IncidentNative.start(this, TEST_CONFIG)) { "native capture did not start" }
        Os.kill(Os.getpid(), OsConstants.SIGSEGV)
        return START_NOT_STICKY
    }
}
