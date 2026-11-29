/// Contents of the files the generator writes. Plain strings: a generated
/// project should read like one a person wrote.
library;

import 'product.dart';
import 'setup_answers.dart';

String _lines(Iterable<String> lines) => '${lines.join('\n')}\n';

const gitignore = '.env\n.engine/\n';

/// Keeps secrets and the engine out of the Docker build context.
const dockerignore = '.env\n.env.*\n!.env.example\n.engine/\n.git/\n';

/// Single-quoted YAML scalar, so `:` and `#` in a value stay literal.
String _yamlQuote(String v) => "'${v.replaceAll("'", "''")}'";

String configYaml(Map<String, String> values) => _lines([
      '# Non-secret settings. Secrets live in .env (local) or in your host\'s secret settings.',
      for (final k in values.keys.toList()..sort())
        '$k: ${_yamlQuote(values[k]!)}',
    ]);

String dotenv(Map<String, String> secrets) =>
    _lines([for (final k in secrets.keys.toList()..sort()) '$k=${secrets[k]}']);

String dotenvExample(Map<String, String> secrets) => _lines([
      '# Copy to .env and fill in. Never commit .env.',
      for (final k in secrets.keys.toList()..sort()) '$k=',
    ]);

/// The engine arrives as a published image; this adds only the project's
/// settings and symbols, and copies no `.env`: secrets reach the container
/// through the host.
String get dockerfile => '''
# The server engine is published as a compiled image; this project adds only
# your settings and release symbols.
FROM ${serverImage()}
COPY config.yaml /app/config.yaml
COPY releases/ /app/releases/
''';

/// The published engine image. GHCR names are lowercase.
String serverImage({String repo = publicRepo, String version = engineVersion}) {
  final owner = repo.isEmpty ? 'OWNER' : repo.split('/').first.toLowerCase();
  return 'ghcr.io/$owner/$productName-server:$version';
}

String renderYaml(SetupAnswers a, Iterable<String> secretKeys) => _lines([
      '# Render Blueprint. New > Blueprint in the dashboard; Render prompts for',
      '# every value marked `sync: false`. Render reads render.yaml at the repo',
      '# root, so keep this project at the root of its repository.',
      'services:',
      '  - type: web',
      '    name: ${a.projectName}',
      '    runtime: docker',
      '    dockerfilePath: ./Dockerfile',
      '    healthCheckPath: ${a.basePath}/health',
      '    envVars:',
      for (final k in secretKeys.toList()..sort()) ...[
        '      - key: $k',
        '        sync: false',
      ],
    ]);

String appSnippet(
  SetupAnswers a,
  String appToken, {
  String host = 'https://YOUR-SERVER-HOST',
}) =>
    _lines([
      'IncidentSDK.init(',
      "  endpoint: '$host${a.basePath}${a.ingestPath}',",
      "  appToken: '$appToken',",
      ');',
    ]);

String readme(SetupAnswers a, String appToken) => '''
# ${a.projectName}

Your own $productName server. It receives crashes from your Flutter app,
files a Jira ticket with an AI root cause, and posts to Slack.

This folder holds configuration only. The server engine ships compiled: a
container image for deploys, and a binary that `$productName engine fetch`
downloads for local runs.

- `config.yaml`: non-secret settings.
- `.env`: secrets. Never commit it. `.dockerignore` keeps it out of the image.
- `releases/`: per-release symbols and source, one folder per commit. Keep `RELEASES_DIR` set to `releases`: the Dockerfile copies only this folder.

## Run locally

```
$productName engine fetch
$productName run
```

## Deploy

Docker: `docker build -t ${a.projectName} .` then run it with the values from
`.env.example` as environment variables (the image never contains `.env`).

Render: create a Blueprint from `render.yaml` and fill in the secret values.

## After each release build

```
$productName bundle-symbols --app <app> --symbols <dir>
```

Then redeploy, so the server can decode that release's stack traces.

## After rotating keys

```
$productName check
```

## In your app

```dart
${appSnippet(a, appToken)}```
''';
