# android_flutter_hybrid

Native Android host (Kotlin, Compose) with an embedded Flutter module: the
add-to-app case. The host initialises `IncidentSDK` in its `Application`; the
module (`flutter_module`, depends on `incident_sdk` by path) initialises the Dart
SDK on the Flutter screen. Every failure must reach the backend exactly once.
The iOS counterpart is [`ios_flutter_hybrid`](../ios_flutter_hybrid/).

| Screen | Button | Expected incident |
|---|---|---|
| Host | Kotlin crash (main) | `jvm` / `jvmCrash`, sent on next launch |
| Host | Kotlin crash (background) | `jvm` / `jvmCrash`, sent on next launch |
| Host | Freeze main (ANR) | `jvm` / `anr`, native stack |
| Host | Open Flutter screen | none |
| Flutter | Dart framework error | `dart` / `flutterError` |
| Flutter | Dart async error | `dart` / `platformDispatcher` |
| Flutter | Report handled error | `dart` / `manual` |
| Flutter | Freeze Dart (ANR) | `jvm` / `anr`, native stack |

## Why one capture per failure

When the Dart SDK starts, the Flutter plugin sees `IncidentSDK.isInitialized` and
skips native init, so the host's crash handler and queue stay the only ones. Dart errors are captured by the Dart SDK
alone; the JVM layer never sees them. The host must not depend on
`dev.incident:incident-android` next to the module: the `incident_sdk` plugin
already compiles those sources, and a second copy would mean two `IncidentSDK`
singletons and two crash handlers.

Freezes have one owner too: the native host. Dart runs on the Android main thread,
so the host's ANR watchdog sees every main-thread freeze, host or Flutter screen,
and files it once as `jvm` / `anr` with the native stack. The module therefore
starts the Dart SDK with `enableUiWatchdog: false`.

The Gradle config that turns `local.properties` into `BuildConfig` fields is shared
with `android_nimbus` in `examples/incident-demo-config.gradle`.

The breadcrumb button wrapper is intentionally copied from `examples/android_nimbus`
so each demo stays standalone.

## Integration route: AAR

The host consumes the module as AARs (`flutter build aar`), not through
`include_flutter.groovy`. With Flutter 3.44.8 and AGP 9.0.1 the source include
fails: the pub plugins' own `build.gradle.kts` files (for example
`device_info_plus`) cannot resolve `flutter.compileSdkVersion` inside a host build.

## Run

Copy `local.properties.example` to `local.properties` (git-ignored) and set
`sdk.dir`, `incident.endpoint` and `incident.appToken`. The host passes the
endpoint and token to Dart as entrypoint arguments, so there is one configuration.
An `http://` endpoint enables cleartext for that build; for a listener on the
host machine use `http://10.0.2.2:<port>/ingest`. Dart allows `http://` in debug
builds only.

    export JAVA_HOME=<path to a JDK 21>
    (cd flutter_module && flutter build aar --no-profile)
    ./gradlew :app:assembleDebug

Rebuild the AAR after any change under `flutter_module/` or `packages/incident_sdk`.
`flutter build aar` runs Gradle with the JDK from `flutter config --jdk-dir`; it
needs a JDK 21 ([Android build needs JDK 21](../../guide/troubleshooting.md#android-build-needs-jdk-21)). Dart uploads can take up to 30 seconds
(the uploader's retry interval); native crashes upload on the next launch.
