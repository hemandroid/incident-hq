import IncidentApple
import SwiftUI

@main
struct NimbusDemoApp: App {
    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        func value(_ key: String) -> String { info[key] as? String ?? "" }
        do {
            try IncidentSDK.start(config: IncidentConfig(
                endpoint: value("IncidentEndpoint"), appToken: value("IncidentAppToken"),
                appVersion: value("CFBundleShortVersionString"), commitSha: value("IncidentCommitSha")))
        } catch {
            // The error type only: the config holds the token.
            print("incident start failed: \(type(of: error)) \(error is IncidentStartError ? "\(error)" : "")")
        }
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                CatalogueView().tabItem { Label("Catalogue", systemImage: "square.grid.2x2") }
                CartView().tabItem { Label("Cart", systemImage: "cart") }
                ChaosView().tabItem { Label("Chaos", systemImage: "bolt") }
            }
        }
    }
}
