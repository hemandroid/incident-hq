package dev.incident.flutter_nimbus

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nimbus/chaos")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Each trigger is posted or spawned so the failure escapes the
                    // channel call: a throw inside it would be caught and returned
                    // to Dart as a PlatformException instead of crashing.
                    "crashMain" -> Handler(Looper.getMainLooper()).post {
                        throw IllegalStateException("Payment plugin crashed: card token missing")
                    }
                    "crashBackground" -> thread(name = "payment-sync") {
                        error("Payment sync failed in native code")
                    }
                    "freezeMain" -> Handler(mainLooper).post { Thread.sleep(8_000) }
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            }
    }
}
