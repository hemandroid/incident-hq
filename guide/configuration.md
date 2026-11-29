# Configuration

## Flutter: `IncidentSDK.init`

| Parameter | Default | Meaning |
|---|---|---|
| `endpoint` | required | Full ingest URL of your server; no path is appended. |
| `appToken` | required | App token the server checks on every upload. |
| `collectors` | `const []` | Extra context collectors run on every capture. |
| `includeDefaultCollectors` | `true` | Adds the device-info and log collectors. |
| `screenshots` | `null` | A `ScreenshotCollector` that attaches a masked screenshot to each incident. |
| `maxPending` | `50` | Most incidents kept on disk waiting to upload. |
| `enableUiWatchdog` | `true` | Reports a stall when the UI thread stops responding. |
| `uiWatchdogThreshold` | `5 seconds` | How long the UI may stall before it is reported. |
| `allowInsecureEndpoint` | `false` | Permits a plain `http` endpoint; for local testing only. |

The commit and app version come from `--dart-define=COMMIT_SHA=...` and `--dart-define=APP_VERSION=...`.

## Android: `IncidentConfig`

| Field | Default | Meaning |
|---|---|---|
| `endpoint` | required | Full ingest URL of your server. Must not be blank. |
| `appToken` | required | App token the server checks on every upload. Must not be blank. |
| `appVersion` | required | Shown on the ticket, for example `BuildConfig.VERSION_NAME`. |
| `commitSha` | required | The commit this build came from; it selects the symbols and source used to decode the trace. |
| `captureAnr` | `true` | Reports an app-not-responding freeze. |
| `anrThresholdMs` | `5000` | How long the main thread may block before it is reported. Must be positive. |

## Apple: `IncidentConfig`

| Parameter | Default | Meaning |
|---|---|---|
| `endpoint` | required | Full ingest URL of your server, `http` or `https`. Must not be blank. |
| `appToken` | required | App token the server checks on every upload. Must not be blank. |
| `appVersion` | required | Shown on the ticket, for example `CFBundleShortVersionString`. |
| `commitSha` | required | The commit this build came from; it selects the symbols and source used to decode the trace. |
| `captureHangs` | `true` | Reports a main-thread hang. |
| `hangThresholdMs` | `2000` | How long the main thread may block before it is reported. Must be positive. |

The initializer throws `IncidentConfigError` for a blank value, an endpoint that is not an `http` or `https` URL with a host, or a threshold that is not positive. `IncidentSDK.start` throws `IncidentStartError` when the Keychain, the crash reporter or on-device storage is unavailable. A second `start` call is ignored.

## Server

Server settings (AI, Jira, Slack, ports, rate limit, dedupe) are in the `config.yaml` and `.env` files of your generated server project. The comments in `config.yaml` and the project's `README.md` explain each one.
