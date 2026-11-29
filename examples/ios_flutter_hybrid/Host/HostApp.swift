import Flutter
import FlutterPluginRegistrant
import IncidentApple
import SwiftUI

/// The host owns the Swift SDK: it starts first, so the Flutter plugin finds it running
/// and does not start a second one. Hang capture stays on: the host sees every
/// main-thread freeze, on its own screens and on the Flutter screen.
final class AppDelegate: NSObject, UIApplicationDelegate {
    let engine = FlutterEngine(name: "module")
    let trigger = UserDefaults.standard.string(forKey: "trigger")

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        func value(_ key: String) -> String { info[key] as? String ?? "" }
        let endpoint = value("IncidentEndpoint"), token = value("IncidentAppToken")
        do {
            try IncidentSDK.start(config: IncidentConfig(
                endpoint: endpoint, appToken: token,
                appVersion: value("CFBundleShortVersionString"), commitSha: value("IncidentCommitSha")))
        } catch {
            // Print the error type only: the config holds the token.
            print("incident start failed: \(type(of: error))")
        }
        var args = [endpoint, token]
        if let trigger, trigger.hasPrefix("dart") { args.append(trigger) }
        engine.run(withEntrypoint: nil, libraryURI: nil, initialRoute: nil, entrypointArgs: args)
        GeneratedPluginRegistrant.register(with: engine)
        return true
    }
}

@main
struct HostApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene { WindowGroup { HostView(engine: delegate.engine, trigger: delegate.trigger) } }
}

struct HostView: View {
    let engine: FlutterEngine
    let trigger: String?
    @State private var showFlutter = false

    var body: some View {
        NavigationStack {
            List {
                Button("Swift crash (main thread)") { swiftCrash() }
                Button("Swift crash (background thread)") { backgroundCrash() }
                Button("Freeze the main thread") { Thread.sleep(forTimeInterval: 8) }
                Button("Open Flutter screen") { showFlutter = true }
            }
            .navigationTitle("Host app")
            .fullScreenCover(isPresented: $showFlutter) { FlutterScreen(engine: engine).ignoresSafeArea() }
        }
        .onAppear(perform: runTrigger)
    }

    private func runTrigger() {
        switch trigger {
        case "swiftCrash": swiftCrash()
        case "swiftBackground": backgroundCrash()
        case "hang": DispatchQueue.main.async { Thread.sleep(forTimeInterval: 8) }
        case let t? where t.hasPrefix("dart"): showFlutter = true
        default: break
        }
    }
}

private func swiftCrash() {
    IncidentSDK.breadcrumb("Host: Swift crash")
    let items: [Int] = []
    _ = items[1]
}

private func backgroundCrash() {
    IncidentSDK.breadcrumb("Host: background crash")
    let thread = Thread { _ = NSMutableArray().object(at: 3) }
    thread.name = "host-background"
    thread.start()
}

struct FlutterScreen: UIViewControllerRepresentable {
    let engine: FlutterEngine
    func makeUIViewController(context: Context) -> FlutterViewController {
        FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    }
    func updateUIViewController(_ controller: FlutterViewController, context: Context) {}
}
