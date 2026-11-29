#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif
import IncidentApple

public final class IncidentSdkPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        #if os(iOS)
        let messenger = registrar.messenger()
        #else
        let messenger = registrar.messenger
        #endif
        let channel = FlutterMethodChannel(name: "dev.incident/native", binaryMessenger: messenger)
        registrar.addMethodCallDelegate(IncidentSdkPlugin(), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "init" else { return result(FlutterMethodNotImplemented) }
        // Add-to-app: the host already started the native SDK, so its crash handler, queue and
        // hang detection stay the only ones.
        if IncidentSDK.isStarted { return result(true) }
        let args = call.arguments as? [String: Any] ?? [:]
        do {
            try IncidentSDK.start(config: IncidentConfig(
                endpoint: args["endpoint"] as? String ?? "",
                appToken: args["appToken"] as? String ?? "",
                appVersion: args["appVersion"] as? String ?? "",
                commitSha: args["commitSha"] as? String ?? "",
                // A running Dart UI-stall watchdog already files a ticket per freeze; the native
                // hang watchdog only when it is not (fail open: no flag keeps it on).
                // R21: on Apple the Dart UI thread is not the platform main thread, so the Dart
                // watchdog cannot see a main-thread hang; native hang capture always stays on.
                captureHangs: true,
                // The Dart SDK owns screenshots of Flutter UI, masked by IncidentMask.
                captureScreenshots: false
            ))
            result(true)
        } catch let error as IncidentConfigError {
            result(FlutterError(code: "invalid_config", message: "\(error)", details: nil))
        } catch {
            result(FlutterError(code: "init_failed", message: "\(error)", details: nil))
        }
    }
}
