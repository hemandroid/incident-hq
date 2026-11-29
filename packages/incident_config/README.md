# incident_config

The configuration schema and small helpers that the `incident` CLI and the
incident server both use. Sharing one definition means the CLI accepts exactly
the settings the server accepts.

## What it provides

| Name | Purpose |
| --- | --- |
| `Config` | Reads and validates the server settings from environment variables. Reports every missing required variable in one error. Its `toString` omits secrets. |
| `aiPresetEndpoints` | Chat-completions endpoints for the supported AI providers. |
| `parsePort` | Validates a `PORT` value. |
| `defaultSlackApiBase` | The default Slack API origin. |
| `loadEnvironment` | Reads settings from a YAML file and a `.env` file. |
| `chmodPrivate` | Restricts a file or folder to its owner. |
| `constantTimeEquals` | Compares two tokens without leaking where they differ. |
| `validCommitSha` | A `RegExp` that matches a 7 to 40 character hex commit SHA. |

## Use it

The package is not on pub.dev. Add it as a git dependency:

```yaml
dependencies:
  incident_config:
    git:
      url: https://github.com/hemandroid/incident-hq.git
      path: packages/incident_config
```

Validate settings before you start a server:

```dart
import 'package:incident_config/incident_config.dart';

void main() {
  final config = Config.fromMap(loadEnvironment());
  print(config); // Secrets are omitted.
}
```

`Config.fromMap` throws a `StateError` that names every missing or invalid
setting.

## Develop

```bash
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
```
