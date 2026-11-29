package dev.incident.demo

import android.app.Application
import dev.incident.android.IncidentConfig
import dev.incident.android.IncidentSDK

class NimbusApp : Application() {
    override fun onCreate() {
        super.onCreate()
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
