package dev.incident.hybrid

import android.app.Application
import dev.incident.android.IncidentConfig
import dev.incident.android.IncidentSDK

class HybridApp : Application() {
    override fun onCreate() {
        super.onCreate()
        // The host initialises first; the Flutter plugin sees IncidentSDK.isInitialized and
        // skips its own init, so the process keeps exactly one crash handler and one queue.
        IncidentSDK.init(
            this,
            IncidentConfig(
                endpoint = BuildConfig.INCIDENT_ENDPOINT,
                appToken = BuildConfig.INCIDENT_APP_TOKEN,
                appVersion = BuildConfig.VERSION_NAME,
                commitSha = BuildConfig.COMMIT_SHA,
            ),
        )
    }
}
