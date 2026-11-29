# Getting started: native Android

From nothing to a Jira ticket for a test crash in about 15 minutes. You need a Jira project, a Slack app with a bot token, and an API key for an AI model (or none: tickets then carry a prompt to analyse by hand). A Flutter app does not use this page: the Flutter plugin already bundles the Android layer ([Flutter page](getting-started-flutter.md)).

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

## 4. Add the library (1 min)

The `incident-android` library is in preview and is not on Maven Central. Build it from a clone of the repository with a Gradle composite build:

```sh
git clone https://github.com/hemandroid/incident-hq.git
```

In your project's `settings.gradle.kts`, include the clone's `android` folder. Use the path to your clone:

```kotlin
// The library's group is dev.incident, so dev.incident:incident-android resolves to this
// local build instead of a published artifact.
includeBuild("<path to incident-hq>/android")
```

The included build needs to find the Android SDK. Set `ANDROID_HOME`, or create `<path to incident-hq>/android/local.properties` with `sdk.dir=<path to the Android SDK>`.

In the app module's `build.gradle.kts`, depend on the library without a version:

```kotlin
implementation("dev.incident:incident-android")
```

[`examples/android_nimbus`](../examples/android_nimbus/) uses this setup. To capture C/C++ crashes too, add `incident-android-ndk`. It needs a local Crashpad build (`cpp/tool/build_crashpad.sh android-arm64`) and an app with minSdk 26 or higher ([requirements](../android/incident-android-ndk/README.md)).

## 5. Start it (3 min)

Put the endpoint and token in `local.properties` (git-ignored), not in source. The emulator reaches your machine at `10.0.2.2`:

```properties
incident.endpoint=http://10.0.2.2:8787/ingest
incident.appToken=replace-with-your-app-token
```

In the app module's `build.gradle.kts`, read them into `BuildConfig` with the commit that built the app:

```kotlin
import java.util.Properties

val local = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}
val incidentEndpoint = local.getProperty("incident.endpoint")
    ?: error("Set incident.endpoint in local.properties")
val incidentAppToken = local.getProperty("incident.appToken")
    ?: error("Set incident.appToken in local.properties")
val commitSha = providers.exec { commandLine("git", "rev-parse", "HEAD") }
    .standardOutput.asText.get().trim()

android {
    defaultConfig {
        buildConfigField("String", "INCIDENT_ENDPOINT", "\"$incidentEndpoint\"")
        buildConfigField("String", "INCIDENT_APP_TOKEN", "\"$incidentAppToken\"")
        buildConfigField("String", "COMMIT_SHA", "\"$commitSha\"")
        // Cleartext only while the endpoint itself is http (the local test server).
        manifestPlaceholders["usesCleartext"] = incidentEndpoint.startsWith("http://").toString()
    }
    buildFeatures { buildConfig = true }
}
```

Android 9 and later block plain `http`, so let the manifest take that flag:

```xml
<application
    android:usesCleartextTraffic="${usesCleartext}"
    ...>
```

Call `IncidentSDK.init` in `Application.onCreate`:

```kotlin
IncidentSDK.init(
    this,
    IncidentConfig(
        endpoint = BuildConfig.INCIDENT_ENDPOINT,
        appToken = BuildConfig.INCIDENT_APP_TOKEN,
        appVersion = BuildConfig.VERSION_NAME,
        commitSha = BuildConfig.COMMIT_SHA,
    ),
)
```

The demo app does the same wiring in Groovy: [examples/incident-demo-config.gradle](../examples/incident-demo-config.gradle), used by [examples/android_nimbus](../examples/android_nimbus).

## 6. Send a test crash (2 min)

```sh
incident test-crash --dir my_server
```

This sends a sample crash through your server's own settings. Then send a real one: call `error("test crash")` on the main thread (for example in a button's click handler), and relaunch the app. The library uploads the crash on the next launch.

## 7. See the ticket and the alert (1 min)

A new Jira ticket holds the decoded trace, root cause and suggested fix, and Slack has the alert ([what to expect](README.md#the-ticket-and-the-alert)).

## Screenshots (optional)

The library can attach a masked screenshot of what the user saw. Screenshots are off by default. To turn them on, set `captureScreenshots` in `IncidentConfig`:

```kotlin
IncidentConfig(
    endpoint = BuildConfig.INCIDENT_ENDPOINT,
    appToken = BuildConfig.INCIDENT_APP_TOKEN,
    appVersion = BuildConfig.VERSION_NAME,
    commitSha = BuildConfig.COMMIT_SHA,
    captureScreenshots = true,
)
```

Mark every view that can show personal data, so it is painted over on the device before the image is encoded, stored or sent:

```kotlin
IncidentSDK.mask(cardNumberView)
```

- Password fields are masked automatically.
- A window with `FLAG_SECURE` is never captured.
- Every other view is captured as drawn, so mask what you need to hide.

A crash and a handled `IncidentSDK.report(error)` carry a screenshot taken at that moment. An ANR or a native (NDK) crash cannot draw the screen when it happens, so it carries the last masked frame the library kept, taken at most 10 seconds earlier. The ticket says how old that frame is.

In a Flutter app, leave `captureScreenshots` off. The Dart SDK's `ScreenshotCollector` covers Flutter screens.

## 8. Release builds

R8 renames your classes, so a release trace needs the `mapping.txt` of that exact build. Bundle it with your source into the server:

```sh
incident bundle-symbols --app . --android-mapping app/build/outputs/mapping/release/mapping.txt \
  --android-source app/src/main --server ../my_server
```

Redeploy the server after each release. See [Releasing an app](../packages/incident_cli/README.md#releasing-an-app).
