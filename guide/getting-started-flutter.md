# Getting started: Flutter

From nothing to a Jira ticket for a test crash in about 15 minutes. You need a Jira project, a Slack app with a bot token, and an API key for an AI model (or none: tickets then carry a prompt to analyse by hand).

## 1. Install the CLI (1 min)

The CLI is not on pub.dev yet, so install it from the GitHub repository:

```sh
dart pub global activate --source git https://github.com/hemandroid/incident-hq.git --git-path packages/incident_cli
```

## 2. Create your server (5 min)

```sh
incident create my_server --ui
```

It opens a setup page that checks each key against the real service ([the setup page](README.md#the-setup-page)).

At the Deploy step the page shows the `IncidentSDK.init(...)` snippet with your app token. Keep it for step 5.

## 3. Run the server locally (2 min)

```sh
cd my_server
incident engine fetch
incident run
```

`incident engine fetch` downloads the compiled server for this machine and checks it against the published checksums. `incident run` starts it with your project's settings. It listens on port `8787` on all network interfaces ([what that exposes](README.md#running-the-server-locally)). `GET /health` answers `ok`.

## 4. Add the package (1 min)

The package is not on pub.dev yet. Add it to your app's `pubspec.yaml` as a git dependency:

```yaml
dependencies:
  incident_sdk:
    git:
      url: https://github.com/hemandroid/incident-hq.git
      path: packages/incident_sdk
```

Then run `flutter pub get`. On iOS and macOS you need Flutter 3.44 or later, with Swift Package Manager support on (the default). See the [requirements](../README.md#requirements).

## 5. Start it (2 min)

Call `IncidentSDK.init` before `runApp`, with the endpoint and token from step 2 passed as `--dart-define` values (never committed). This is the core of the [Start snippet](../packages/incident_sdk/README.md#start):

```dart
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:incident_sdk/incident_sdk.dart';

const _endpoint = String.fromEnvironment('INCIDENT_ENDPOINT');
const _appToken = String.fromEnvironment('INCIDENT_APP_TOKEN');
// Cleartext stays an explicit, debug-only opt-in so a release build with an
// http:// endpoint fails loudly in the SDK instead of leaking the token.
const _allowInsecure =
    kDebugMode && bool.fromEnvironment('INCIDENT_ALLOW_INSECURE');

void main() {
  IncidentSDK.init(
    endpoint: _endpoint,
    appToken: _appToken,
    allowInsecureEndpoint: _allowInsecure,
  );
  runApp(const MyApp());
}
```

Run against the local server:

```sh
flutter run \
  --dart-define=INCIDENT_ENDPOINT=http://10.0.2.2:8787/ingest \
  --dart-define=INCIDENT_APP_TOKEN=<your token> \
  --dart-define=INCIDENT_ALLOW_INSECURE=true
```

`10.0.2.2` is how the Android emulator reaches your machine; the iOS simulator uses `127.0.0.1`. The SDK refuses a plain `http` endpoint unless `allowInsecureEndpoint` is `true`, in any build mode; the snippet only sets it in a debug build with `INCIDENT_ALLOW_INSECURE=true`. Use an `https` endpoint for anything beyond a local test, and drop that define. See [configuration.md](configuration.md).

## 6. Send a test crash (2 min)

```sh
incident test-crash --dir my_server
```

This sends a sample crash through your server's own settings. Then send a real one: add a button that throws (`onPressed: () => throw StateError('test crash')`), tap it, and relaunch the app. The SDK uploads the crash on the next launch.

## 7. See the ticket and the alert (1 min)

A new Jira ticket holds the decoded trace, root cause and suggested fix, and Slack has the alert ([what to expect](README.md#the-ticket-and-the-alert)).

## 8. Release builds

A release trace is unreadable until it is decoded with the symbols of that exact build. Build with the commit baked in, then bundle the symbols into the server:

```sh
flutter build apk --release --obfuscate --split-debug-info=build/symbols --dart-define=COMMIT_SHA=$(git rev-parse HEAD)
incident bundle-symbols --app . --symbols build/symbols --server ../my_server
```

Redeploy the server after each release. See [Releasing an app](../packages/incident_cli/README.md#releasing-an-app).

Android C/C++ crash capture is opt-in and needs a local Crashpad build. Clone the repository, run `cpp/tool/build_crashpad.sh android-arm64` in it, and point the `incident_sdk` dependency at the clone with `path: <clone>/packages/incident_sdk`. Then build with `-P incidentNative=true`. Native capture needs `minSdk` 26 and an `arm64-v8a` device. See [incident-android-ndk](../android/incident-android-ndk/README.md).
