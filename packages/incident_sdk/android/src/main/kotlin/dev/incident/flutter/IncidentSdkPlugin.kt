package dev.incident.flutter

import android.content.Context
import dev.incident.android.IncidentConfig
import dev.incident.android.IncidentSDK
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

class IncidentSdkPlugin : FlutterPlugin, MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "dev.incident/native")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        if (call.method != "init") return result.notImplemented()
        // Add-to-app: the host already started the native SDK, so its crash handler, queue and
        // freeze detection stay the only ones.
        if (IncidentSDK.isInitialized) return result.success(true)
        try {
            IncidentSDK.init(
                context,
                IncidentConfig(
                    endpoint = call.argument<String>("endpoint").orEmpty(),
                    appToken = call.argument<String>("appToken").orEmpty(),
                    appVersion = call.argument<String>("appVersion").orEmpty(),
                    commitSha = call.argument<String>("commitSha").orEmpty(),
                    // A running Dart UI-stall watchdog already files a ticket per freeze; native ANR capture only when it is not.
                    captureAnr = call.argument<Boolean>("uiWatchdog") != true, // fail open: no flag keeps ANR on
                    // The Dart SDK owns screenshots of Flutter UI, masked by IncidentMask.
                    captureScreenshots = false,
                ),
            )
            result.success(true)
        } catch (e: IllegalArgumentException) {
            // IncidentConfig rejects blank endpoint/token; surface it to Dart as a PlatformException.
            result.error("invalid_config", e.message, null)
        } catch (e: Throwable) {
            // Keystore, crypto-provider or file I/O failure (Errors included, e.g. ExceptionInInitializerError)
            // during native startup: report it, never crash the host app.
            result.error("init_failed", e.message, null)
        }
    }
}
