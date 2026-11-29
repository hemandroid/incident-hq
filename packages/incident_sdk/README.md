# incident_sdk

Captures production Flutter failures (Dart errors, UI stalls, and native Android crashes) with device context, logs and an optional screenshot. Sends each one to your own incident backend.

## Install

The package is not on pub.dev yet. Add it to your app's `pubspec.yaml` as a git dependency, then run `flutter pub get`:

```yaml
dependencies:
  incident_sdk:
    git:
      url: https://github.com/hemandroid/incident-hq.git
      path: packages/incident_sdk
```

iOS and macOS apps need Flutter 3.44 or later, with Swift Package Manager support on (the default).

## Start

New to incident? The [guide](../../guide/README.md) takes you from nothing to a test crash in 15 minutes.

Call `IncidentSDK.init` before `runApp`. Pass the values with `--dart-define`.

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

## Android

The plugin bundles the native Android layer, so Kotlin crashes and ANRs are caught with no extra setup.

## Configuration

| Parameter | Default | Meaning |
|---|---|---|
| `endpoint` | required | Full ingest URL of your backend; no path is appended. |
| `appToken` | required | App token the backend checks on every upload. |
| `collectors` | `const []` | Extra context collectors run on every capture. |
| `includeDefaultCollectors` | `true` | Adds the device-info and log collectors. |
| `screenshots` | `null` | A `ScreenshotCollector` that attaches a screenshot to each incident. |
| `maxPending` | `50` | Most incidents kept on disk waiting to upload. |
| `enableUiWatchdog` | `true` | Reports a stall when the UI thread stops responding. |
| `uiWatchdogThreshold` | `5 seconds` | How long the UI may stall before it is reported. |
| `allowInsecureEndpoint` | `false` | Permits a plain `http` endpoint; for local testing only. |

## Licence

MIT. See [LICENSE](LICENSE).
