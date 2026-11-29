# flutter_nimbus

Minimal demo app for `incident_sdk`. The "Nimbus chaos" screen has four
buttons: a framework error, an async error, a UI freeze longer than the SDK
stall threshold, and a manually reported handled error.

## Running with the SDK

Copy `dart_defines.example.json` to `dart_defines.local.json` (git-ignored), fill in the values, then:

    flutter run --dart-define-from-file=dart_defines.local.json

With an empty `INCIDENT_ENDPOINT` the SDK is not initialised and the app shows "SDK not configured".
An empty `INCIDENT_APP_TOKEN` with a set endpoint makes the SDK throw at startup.

The endpoint must be `https://`. For a local backend in a debug build only, add
`"INCIDENT_ALLOW_INSECURE": "true"` to `dart_defines.local.json` to allow an
`http://` endpoint. Release builds ignore it, so an `http://` endpoint there
fails at startup. Android 9+ also blocks cleartext traffic unless the app has a
network security config that allows it.

## Native crashes on Android (NDK capture)

The "C crash via FFI (null pointer)" button calls a C function that writes
through a null pointer. Native capture is opt-in: build Crashpad once with
`cpp/tool/build_crashpad.sh android-arm64`, then build with the property:

    flutter build apk --release -P incidentNative=true --dart-define-from-file=dart_defines.local.json

Without the property the FFI crash still kills the app but files nothing.
Native capture needs the app at `minSdk 26` or higher; this demo raises it
only when `incidentNative` is on.
The release build needs JDK 21 (`flutter config --jdk-dir`).

## Desktop (macOS)

The macOS target captures Dart errors (framework, async and zone errors),
UI stalls and handled reports (`IncidentSDK.report`). The plugin also starts
the bundled Apple layer, which captures native crashes and main-thread hangs and
uploads a crash on the next launch. The "Native (Android)" section, with the FFI
crash button, stays Android-only. Uploads need `com.apple.security.network.client`,
which both entitlements files grant.

The demo has no signing team, so it cannot carry the Keychain Sharing
(`keychain-access-groups`) entitlement. Without keychain access the SDK cannot
resolve its data key and logs a warning: the offline queue (error text and
stack traces) is then stored unencrypted on disk. A shipping macOS app should
sign with a team and enable Keychain Sharing so the queue stays encrypted.

An automated test drives the app against a local `127.0.0.1` server and checks
that a handled, an async and a framework error each arrive once:

    flutter test integration_test -d macos

## Native crashes on Linux

Build Crashpad once with `cpp/tool/build_crashpad.sh linux-x64`, then build with its output
directory in the environment (without it the app still builds and Dart capture works):

    INCIDENT_CRASHPAD_OUT=$PWD/../../cpp/out/linux-x64 flutter build linux --release --dart-define-from-file=dart_defines.local.json

The plugin copies `crashpad_handler` into the bundle next to the executable. Needs
`libgtk-3-dev`, `libsecret-1-dev`, `libjsoncpp-dev` and `libcurl4-openssl-dev`.
