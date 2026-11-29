# Security policy

## Report a vulnerability

Report security vulnerabilities privately through GitHub. Don't open a public issue, pull request or discussion for a vulnerability.

1. On the repository page, click the **Security** tab.
1. Click **Report a vulnerability**.
1. Fill in the form, and then click **Submit report**.

Only you and the maintainers can see your report. They reply in the report thread, and you can follow the fix and the advisory there. To learn more about the form, see [Privately reporting a security vulnerability](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability) in the GitHub documentation.

## What to include

To help the maintainers reproduce and fix the issue, include the following in your report:

- The affected component, such as the Flutter SDK, the Android library, the server engine or the CLI.
- The commit or version you tested.
- The platform and OS version, if the issue is on a device or desktop.
- The steps to reproduce the issue, and a minimal proof of concept if you have one.
- What an attacker can do with the issue, and what they need first, such as network access or an app token.

Use fake keys, tokens and user data in your report. If a real key was exposed while you tested, rotate it before you report.

## Supported versions

The SDKs are in preview (0.x versions). The server engine is at version 1.0.0.

- **SDKs and CLI.** Security fixes go into the latest commit on the `main` branch only. To get a fix, update your checkout to the latest `main`.
- **Server engine.** Security fixes ship as a new engine release (`server-v*` tag and image). To get a fix, run `incident engine fetch` with the new `engine_version`, or pull the new image and redeploy.

| Version | Supported |
|---|---|
| Latest `main` (SDKs, CLI) | Yes |
| Latest engine release | Yes |
| Older commits and engine releases | No |

## Scope

The following components are in scope:

- The SDKs: the Flutter package (`packages/incident_sdk/`), the Android libraries (`android/`), the Swift package (`ios/`) and the C/C++ library (`cpp/`).
- The compiled server engine (the container image and the release binaries) and the server projects that the CLI generates. The engine source is private; report engine issues the same way.
- The CLI (`packages/incident_cli/`), including its local setup page.

The following are out of scope:

- The demo apps in `examples/`. Report an issue there only when it also affects an SDK.
- Vulnerabilities in Jira, Slack, your AI provider or your hosting provider. Report those to the vendor.
- Issues that need an attacker to already control the server, its `.env` file or the user's device.

## How the server engine is delivered

The server engine is not in this repository. It ships as an AOT-compiled binary, in a container image and as a download on this repository's releases. The image holds the compiled engine and its runtime tools only: no source code and no Dart SDK. `incident engine fetch` checks each download against the `SHA256SUMS` file of the release before it uses it.

Compiling and packaging the engine stops casual copying. It does not stop a determined reverse engineer, because the binary runs on your machine. Your data and your keys stay on your infrastructure: the engine talks only to the Jira, Slack and AI endpoints that you configure.

## What the SDK sends and where it stays

- **What is sent.** When a crash or a manual report happens, the SDK sends the stack trace, device and OS details, recent log lines, the app version and commit, and optionally a masked screenshot. Nothing is sent before that.
- **Where it goes.** The SDK sends reports only to the server address that you configure. You host that server.
- **On the device.** Reports wait on the device until your server accepts them, and are then removed.
- **Your keys.** Your Jira, Slack and AI keys stay in the server's `.env` file. The app carries only an app token, which can send reports but can't read tickets or settings.

For the full details, see [Security](guide/security.md) in the guide.
