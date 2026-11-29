# Getting started: iOS and macOS

From nothing to a Jira ticket for a test crash in about 15 minutes. You need a Jira project, a Slack app with a bot token, and an API key for an AI model (or none: tickets then carry a prompt to analyze by hand). This page is for native Swift apps built with SwiftUI, UIKit or AppKit. A Flutter app does not use this page: the Flutter plugin already bundles the Apple layer ([Flutter apps](#flutter-apps-on-ios-and-macos)).

## Requirements

- iOS 15 or macOS 10.15.
- Xcode 15 or later (Swift tools 5.9).
- A Mac with Xcode for release symbols.

## 1. Install the CLI (1 min)

The CLI is not on pub.dev. Install it from the GitHub repository:

```sh
dart pub global activate --source git https://github.com/hemandroid/incident-hq.git --git-path packages/incident_cli
```

Make sure the pub cache `bin` folder is on your `PATH`.

## 2. Create your server (5 min)

```sh
incident create my_server --ui
```

It opens a setup page that checks each key against the real service ([the setup page](README.md#the-setup-page)).

At the Deploy step the page shows your app token (inside a Dart snippet; take only the token and the path). Keep them for step 5.

## 3. Run the server locally (2 min)

```sh
cd my_server
incident engine fetch
incident run
```

`incident engine fetch` downloads the compiled server for this machine and checks it against the published checksums. `incident run` starts it with your project's settings. It listens on port `8787` on all network interfaces ([what that exposes](README.md#running-the-server-locally)). `GET /health` answers `ok`.

## 4. Add the package (2 min)

The `IncidentApple` Swift package is in preview. You add it as a local package from a clone of the repository. A remote package URL is not supported yet, because `Package.swift` is in the `ios` folder and not at the repository root.

1. Clone the repository:

   ```sh
   git clone https://github.com/hemandroid/incident-hq.git
   ```

1. In Xcode, choose **File > Add Package Dependencies**, then **Add Local**.
1. Select the [`ios`](../ios/) folder of the clone (`incident-hq/ios`).
1. Add the `IncidentApple` library to your app target.

Xcode also fetches the package's one dependency, PLCrashReporter.

In a `Package.swift`, depend on the folder instead. Use the path to your clone:

```swift
dependencies: [
    .package(path: "../incident-hq/ios"),
],
targets: [
    .target(name: "MyApp", dependencies: [.product(name: "IncidentApple", package: "ios")]),
]
```

## 5. Start it (4 min)

Keep the endpoint and token out of source control. Create `Config.local.xcconfig` next to your project and add it to `.gitignore`. The iOS simulator and a Mac reach your machine at `127.0.0.1`:

```xcconfig
// $() stops xcconfig reading // as a comment.
INCIDENT_ENDPOINT = http:/$()/127.0.0.1:8787/ingest
INCIDENT_APP_TOKEN = replace-with-your-app-token
```

Commit a `Config.xcconfig` that includes it and holds a default commit:

```xcconfig
COMMIT_SHA = unknown
#include? "Config.local.xcconfig"
```

In the project's **Info** tab, under **Configurations**, set `Config` as the configuration file of your app target for Debug and Release.

Tip: To catch a missing `Config.local.xcconfig` at build time instead of at launch, add a **Run Script** build phase to the app target:

```sh
[ -n "$INCIDENT_ENDPOINT" ] && [ -n "$INCIDENT_APP_TOKEN" ] || { echo "error: set INCIDENT_ENDPOINT and INCIDENT_APP_TOKEN in Config.local.xcconfig"; exit 1; }
```

In the target's `Info.plist`, read the values and allow plain `http` to local addresses only:

```xml
<key>IncidentEndpoint</key>
<string>$(INCIDENT_ENDPOINT)</string>
<key>IncidentAppToken</key>
<string>$(INCIDENT_APP_TOKEN)</string>
<key>IncidentCommitSha</key>
<string>$(COMMIT_SHA)</string>
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
</dict>
```

Add a function that starts the SDK from those keys:

```swift
import Foundation
import IncidentApple

func startIncident() {
    let info = Bundle.main.infoDictionary ?? [:]
    func value(_ key: String) -> String { info[key] as? String ?? "" }
    do {
        try IncidentSDK.start(config: IncidentConfig(
            endpoint: value("IncidentEndpoint"),
            appToken: value("IncidentAppToken"),
            appVersion: value("CFBundleShortVersionString"),
            commitSha: value("IncidentCommitSha")))
    } catch {
        // The app keeps running without crash reporting.
        // Print the error type only: the config holds the token.
        print("incident start failed: \(type(of: error))")
    }
}
```

Call it as early as possible, so a crash during launch is captured too. In a SwiftUI app, call it in the `App` initializer. On macOS 10.15, where the SwiftUI app lifecycle is not available, use the AppKit delegate.

```swift
import SwiftUI

@main
struct MyApp: App {
    init() {
        startIncident()
    }

    var body: some Scene {
        WindowGroup { Text("Hello") }
    }
}
```

In a UIKit app, call it first in `application(_:didFinishLaunchingWithOptions:)`:

```swift
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        startIncident()
        return true
    }
}
```

In an AppKit app, call it in `applicationWillFinishLaunching(_:)`:

```swift
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        startIncident()
    }
}
```

Sign the app, also for the simulator (**Sign to Run Locally** is enough): the SDK keeps waiting incidents encrypted with a Keychain key, and an unsigned app cannot use the Keychain. A sandboxed macOS app also needs the **Outgoing Connections (Client)** capability.

The demo app does the same wiring: [examples/ios_nimbus](../examples/ios_nimbus/).

## 6. Send a test crash (2 min)

```sh
incident test-crash --dir my_server
```

This sends a sample crash through your server's own settings. Then send a real one from a button:

```swift
Button("Test crash") {
    fatalError("test crash")
}
```

Xcode's debugger catches the crash before the SDK does. Stop the app in Xcode, open it from the Home Screen (or the Dock on a Mac), and tap the button. Then open the app again: the SDK uploads the crash on the next launch.

## 7. See the ticket and the alert (1 min)

A new Jira ticket holds the decoded trace, root cause and suggested fix, and Slack has the alert ([what to expect](README.md#the-ticket-and-the-alert)).

## Screenshots (optional)

The SDK can attach a masked screenshot of what the user saw. Screenshots are off by default. To turn them on, set `captureScreenshots` in `IncidentConfig`:

```swift
IncidentConfig(
    endpoint: value("IncidentEndpoint"),
    appToken: value("IncidentAppToken"),
    appVersion: value("CFBundleShortVersionString"),
    commitSha: value("IncidentCommitSha"),
    captureScreenshots: true)
```

Mark every `UIView` or `NSView` that can show personal data, so it is painted over on the device before the image is encoded, stored or sent:

```swift
IncidentSDK.mask(cardNumberField)
```

- Secure text fields are masked automatically.
- Every other view is captured as drawn, so mask what you need to hide.

A handled `IncidentSDK.report(error)` and an uncaught Objective-C exception on the main thread carry a screenshot taken at that moment. A signal crash or a main-thread hang cannot draw the screen when it happens, so it carries the last masked frame the SDK kept, taken at most 10 seconds earlier. The ticket says how old that frame is.

In a Flutter app, leave `captureScreenshots` off. The Dart SDK's `ScreenshotCollector` covers Flutter screens.

## 8. Release builds

A release trace shows addresses until it is decoded with the dSYM of that exact build. Xcode writes a dSYM when **Debug Information Format** is **DWARF with dSYM File**, the default for Release.

1. Archive the app with the commit baked in:

    ```sh
    xcodebuild archive -project MyApp.xcodeproj -scheme MyApp \
      -destination 'generic/platform=iOS' -archivePath build/MyApp.xcarchive \
      COMMIT_SHA="$(git rev-parse HEAD)"
    ```

    For a Mac app, use `-destination 'generic/platform=macOS'`.

1. Bundle the archive's dSYM with your source into the server:

    ```sh
    incident bundle-symbols --app . \
      --dsym build/MyApp.xcarchive/dSYMs/MyApp.app.dSYM \
      --apple-source MyApp --server ../my_server
    ```

    Repeat `--dsym` for each framework you build. `--apple-source` is the folder of your Swift and Objective-C source.

To try the flow on the simulator before you ship, build instead of archiving, and pass that build's dSYM. Only the dSYM of the build you ship decodes traces from the field.

```sh
xcodebuild -project MyApp.xcodeproj -scheme MyApp -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd \
  COMMIT_SHA="$(git rev-parse HEAD)" build
incident bundle-symbols --app . \
  --dsym build/dd/Build/Products/Release-iphonesimulator/MyApp.app.dSYM \
  --apple-source MyApp --server ../my_server
```

Redeploy the server after each release. See [Releasing an app](../packages/incident_cli/README.md#releasing-an-app).

## What the SDK captures

- **Crashes:** Swift runtime errors such as `fatalError` or an index out of range, uncaught Objective-C exceptions, and signals such as a bad memory access, on any thread. A crash uploads on the next launch.
- **Main-thread hangs:** the main thread blocked for 2 seconds or more, with its stack. Change the threshold with `hangThresholdMs`, or turn it off with `captureHangs: false` ([configuration.md](configuration.md#apple-incidentconfig)).
- **Handled errors** you report:

  ```swift
  do {
      try checkout()
  } catch {
      IncidentSDK.report(error)
  }
  ```

- **Breadcrumbs:** short notes on what the user did before the incident.

  ```swift
  IncidentSDK.breadcrumb("Tapped Pay")
  ```

- **Screens:** UIKit view controllers are recorded as they appear. SwiftUI views and AppKit windows are not, so name them yourself with `IncidentSDK.screen`:

  ```swift
  CartView()
      .onAppear { IncidentSDK.screen("Cart") }
  ```

Every incident also carries the device model, OS version, app version and commit. Hangs and handled errors upload right away. See [security.md](security.md) for what leaves the device.

## Flutter apps on iOS and macOS

Follow the [Flutter page](getting-started-flutter.md). The `incident_sdk` plugin already includes `IncidentApple` and starts it, so do not add the package or call `IncidentSDK.start` in the Runner project.

## Flutter screens in a native app

In add-to-app, the native host owns the SDK:

- Start `IncidentSDK` in the host as in step 5, before the host creates a Flutter engine.
- Start the Dart SDK in the Flutter module as the [Flutter page](getting-started-flutter.md#5-start-it-2-min) shows. When the host has already started the native SDK, the plugin uses it instead of starting its own, so each crash is reported once.
- Link `IncidentApple` into the app once. A second copy would mean a second crash handler.

[examples/android_flutter_hybrid](../examples/android_flutter_hybrid/) shows the same pattern with an Android host.
