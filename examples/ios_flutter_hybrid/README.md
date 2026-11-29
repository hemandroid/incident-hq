# ios_flutter_hybrid

Native iOS host (SwiftUI) with an embedded Flutter module: the add-to-app case.
The host starts `IncidentSDK` (the `IncidentApple` Swift package) in its `App`
initializer; the module (`flutter_module`, depends on `incident_sdk` by path)
initializes the Dart SDK on the Flutter screen. Every failure must reach the
backend exactly once. This is the iOS counterpart of
[`android_flutter_hybrid`](../android_flutter_hybrid/).

| Screen | Button | `-trigger` | Expected incident (`runtime` / `source`) |
|---|---|---|---|
| Host | Swift crash (main thread) | `swiftCrash` | `apple` / `appleCrash`, sent on next launch |
| Host | Swift crash (background thread) | `swiftBackground` | `apple` / `appleCrash`, sent on next launch |
| Host | Freeze the main thread | `hang` | `apple` / `hang`, native stack |
| Host | Open Flutter screen | none | none |
| Flutter | Dart framework error | `dartFramework` | `dart` / `flutterError` |
| Flutter | Dart async error | `dartAsync` | `dart` / `platformDispatcher` |
| Flutter | Report handled error | `dartHandled` | `dart` / `manual` |
| Flutter | Freeze the UI | `dartFreeze` | `apple` / `hang`, native stack |

Each row was run on the iOS simulator (Debug) against the loopback fake ingest
server (`cpp/tool/fake_ingest.py`): every trigger added exactly one incident.

## Why one capture per failure

The host owns the SDK. When the Dart SDK starts, the Flutter plugin sees that
`IncidentSDK` is already started and skips its own start, so the host's crash
handler and queue stay the only ones. Swift Package Manager resolves
`IncidentApple` and PLCrashReporter once for the whole graph: one copy in the
app binary, none in the embedded frameworks. Dart errors are captured by the Dart
SDK alone; the native layer never sees them.

Freezes have one owner too: the native host. Flutter runs on the iOS main thread,
so the host's hang detector sees every main-thread freeze, host or Flutter screen,
and files it once as `apple` / `hang` with the native stack. The module therefore
starts the Dart SDK with `enableUiWatchdog: false`.

## Integration route: Swift package

The host consumes the module through `flutter build swift-package`, which outputs
`Flutter.xcframework`, `App.xcframework`, a `FlutterPluginRegistrant` package and
each plugin as a source package. `flutter build ios-framework` is not used: it
needs CocoaPods, and the plugin has no podspec.

`build_module.sh [debug|release]` wraps the command and fixes two side effects:

- the command runs `pod install` whenever the module's generated `.ios/Podfile`
  exists, so the script removes that file first;
- the command copies the plugin into its output, which breaks the plugin's
  relative path to the Swift SDK, so the script points the copy at this
  repository's `ios/` folder with an absolute path.

The script goes away once the Swift package is published: the plugin and the host
then depend on the same package URL, and only the build command remains.

## Run

Copy `Config.local.xcconfig.example` to `Config.local.xcconfig` (git-ignored) and
set `INCIDENT_ENDPOINT` and `INCIDENT_APP_TOKEN`. The host passes both to Dart as
entrypoint arguments, so there is one configuration. For a listener on the host
machine use `http:/$()/127.0.0.1:<port>/ingest` (the `$()` stops xcconfig reading
`//` as a comment). Dart allows `http://` in debug builds only.

    ./build_module.sh debug
    xcodebuild -project Host.xcodeproj -scheme Host -configuration Debug \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd build
    xcrun simctl install <udid> build/dd/Build/Products/Debug-iphonesimulator/Host.app
    xcrun simctl launch <udid> dev.incident.demo.hybrid

Launch with `simctl`, not from Xcode: a debugger intercepts crashes before the SDK
sees them. Rebuild the module after any change under `flutter_module/` or
`packages/incident_sdk`. Native crashes upload on the next launch; Dart uploads can
take up to 30 seconds (the uploader's retry interval).

To repeat the check without tapping, pass `-trigger <name>` from the table
(`simctl launch <udid> dev.incident.demo.hybrid -trigger swiftCrash`), then launch
again without it and watch the ingest server.

## Limits

- Release-mode Flutter does not run on the simulator. The Release build compiles
  for the simulator, but check Release at runtime on a device.
- The `-trigger` argument is for automated checks, not for production apps.
