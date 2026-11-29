import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "NimbusChaos")!.messenger()
    FlutterMethodChannel(name: "nimbus/chaos", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        // Each trigger is dispatched or spawned so the failure escapes the
        // channel call, and the call answers first.
        switch call.method {
        case "crashMain":
          DispatchQueue.main.async { _ = chargeCard(tokens: []) }
        case "crashBackground":
          let thread = Thread {
            NSException(
              name: NSExceptionName("PaymentSyncException"),
              reason: "Payment sync failed in native code"
            ).raise()
          }
          thread.name = "payment-sync"
          thread.start()
        case "freezeMain":
          DispatchQueue.main.async { Thread.sleep(forTimeInterval: 8) }
        default:
          return result(FlutterMethodNotImplemented)
        }
        result(nil)
      }
  }
}

func chargeCard(tokens: [String]) -> String {
  tokens[0]  // Payment plugin crashed: card token missing
}
