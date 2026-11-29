package dev.incident.hybrid

import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity

class HybridFlutterActivity : FlutterActivity() {
    // Dart reads the same endpoint and token the host uses; see lib/main.dart in the module.
    override fun getDartEntrypointArgs(): List<String> =
        listOf(BuildConfig.INCIDENT_ENDPOINT, BuildConfig.INCIDENT_APP_TOKEN)

    companion object {
        fun intent(context: Context): Intent =
            Intent(context, HybridFlutterActivity::class.java)
    }
}
