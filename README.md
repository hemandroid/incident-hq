<div align="center">

# incident

**Every production crash becomes a ready-to-work Jira ticket, on a server you own.**

![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-0B57D0?style=flat-square)
![Platforms: Flutter, Android, iOS, macOS, Linux](https://img.shields.io/badge/platforms-Flutter%20%7C%20Android%20%7C%20iOS%20%7C%20macOS%20%7C%20Linux-444746?style=flat-square)
![Status: preview](https://img.shields.io/badge/status-preview-444746?style=flat-square)
![Hosting: self-hosted](https://img.shields.io/badge/hosting-self--hosted-444746?style=flat-square)

[Quick start](#quick-start) · [How it works](#how-it-works) · [Platforms](#platforms) · [Requirements](#requirements) · [Guide](guide/README.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/hero-dark.svg">
  <img src=".github/assets/hero.svg" width="100%" alt="A crash travels through five stations, and each lights up as it is reached. Your app catches a RangeError in Nimbus Shop 2.4.1. Your server decodes it to cart_page.dart:88. Your AI model finds the root cause and suggests a fix. Jira cannot be reached at first, so the crash steps back to your server, then goes forward again. Your Jira gets ticket ACME-142 and your Slack channel #mobile-crashes gets an alert.">
</picture>

</div>

## What it does

A small package in your app captures each crash and sends it to a server your team runs.
The server decodes the stack trace with your release files and asks your AI model for the root cause and a fix.
It then files a Jira ticket with everything a developer needs, and posts a Slack alert that links to it.

### Capture

- **Every platform.** Flutter, native Android, iOS, macOS and C/C++ apps send one shared crash format.
- **Decoded traces.** Obfuscated and native frames come back as real file, function and line names.

### Understand

- **Root cause and fix.** The ticket explains why the app crashed and suggests a fix with before and after code.
- **Your own AI model.** Use any OpenAI-compatible endpoint, a local Ollama model, or no model at all.
- **Repeat crashes recognized.** When the same bug comes back, the server updates its existing ticket instead of filing a new one.

### Deliver

- **Jira ticket.** Each ticket has the decoded trace, reproduction steps, a suggested fix and acceptance criteria, ready to assign.
- **Slack alert.** Your channel hears about the crash, with a link to the ticket.

### Own it

- **Self-hosted, your keys.** The server runs in your cloud. Your Jira, Slack and AI keys stay there.
- **Guided setup.** A local web page or a terminal wizard checks every key against the real service.

## See it in action

The setup page walks you through each service, checks every key, and lets you send a test crash before you finish.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/setup-flow-dark.webp">
  <img src=".github/assets/setup-flow-light.webp" width="100%" alt="The setup page in use. Each service is checked as you go. A Jira check fails with a wrong API token and says how to fix it; after the token is retyped it passes. Going Back keeps passed steps. The test crash then files a ticket and sends a Slack alert.">
</picture>

Each crash then arrives as a ticket and an alert like these. Both are illustrations with sample data from a demo shop app called Nimbus.

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/carousel-dark.svg">
  <img src=".github/assets/carousel.svg" width="720" alt="A carousel of two illustrations with sample data. First, ticket ACME-142: RangeError in CartPage when applying a coupon, with the root cause, steps to reproduce, acceptance criteria, the decoded stack trace and a suggested fix. Second, the alert in channel #mobile-crashes that links to the ticket.">
</picture>
</p>

## How it works

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/architecture-dark.svg">
  <img src=".github/assets/architecture.svg" width="100%" alt="Your app sends a crash report to your server, inside your infrastructure. The server uses your release symbols, asks your AI model for the root cause and a fix, files a Jira ticket and posts a Slack alert. Numbered badges match the steps below.">
</picture>

1. Your app starts the SDK with your server's address and app token.
2. When the app crashes, the SDK saves the report and sends it on the next launch.
3. Your server decodes the stack trace with the symbols you bundled for that release.
4. Your AI model reads the decoded crash and writes the root cause, reproduction steps and a suggested fix.
5. The server files a Jira ticket, or updates the existing one when the same bug comes back.
6. Slack gets an alert with a link to the ticket.

## Quick start

Before you begin, check the [requirements](#requirements) and have the [inputs you provide](#what-you-provide) ready.
The packages are in preview and not on pub.dev yet, so you install them from this GitHub repository.

1. Install the CLI:

   ```sh
   dart pub global activate --source git https://github.com/hemandroid/incident-hq.git --git-path packages/incident_cli
   ```

   To install from a local copy instead, clone the repository and activate the CLI from it:

   ```sh
   git clone https://github.com/hemandroid/incident-hq.git
   dart pub global activate --source path incident-hq/packages/incident_cli
   ```

2. Create and run your server. The server ships compiled, so `incident engine fetch` downloads it once for your machine. `--ui` opens a setup page on `127.0.0.1`. To answer the same questions in the terminal, leave it out.

   ```sh
   incident create my_server --ui
   cd my_server && incident engine fetch && incident run
   ```

3. Add the SDK to your Flutter app:

   ```yaml
   dependencies:
     incident_sdk:
       git:
         url: https://github.com/hemandroid/incident-hq.git
         path: packages/incident_sdk
   ```

   Add these lines to your app's `pubspec.yaml`, then run `flutter pub get`.

4. Start the SDK before `runApp`, with the endpoint and app token that setup shows:

   ```dart
   IncidentSDK.init(endpoint: _endpoint, appToken: _appToken);
   ```

5. Send a test crash:

   ```sh
   incident test-crash --dir my_server
   ```

   Open your Jira project and your Slack channel to see the ticket and the alert.

For release builds and native apps, follow the full guide for your app:

| Your app | Guide |
|---|---|
| Flutter | [guide/getting-started-flutter.md](guide/getting-started-flutter.md) |
| Native Android | [guide/getting-started-android.md](guide/getting-started-android.md) |
| C/C++ (CMake) | [guide/getting-started-native.md](guide/getting-started-native.md) |
| iOS / macOS | [guide/getting-started-apple.md](guide/getting-started-apple.md) |

## Platforms

| Platform | Languages | What is captured | Status |
|---|---|---|---|
| **Flutter** | Dart | Dart errors, UI stalls and native crashes | Android, iOS, macOS, Linux: supported<br>Windows: planned<br>Web: not yet supported |
| **Flutter add-to-app** | Kotlin or Swift host with Flutter screens | Host and Flutter crashes, each reported once. The host app detects freezes on every screen. | Android: supported, with a demo app<br>iOS: supported, with a [demo app](examples/ios_flutter_hybrid/) |
| **Native Android** | Kotlin, Java, C/C++ (NDK) | Crashes, ANRs (app not responding), native C/C++ crashes | Supported |
| **Apple** | Swift, Objective-C | Crashes and main-thread hangs on iOS and macOS | Supported ([guide](guide/getting-started-apple.md)) |
| **C/C++ desktop** | C, C++ | Native crashes | macOS, Linux: supported<br>Windows: planned |

### Features by platform

✅ supported &nbsp;·&nbsp; ➖ not available on this platform &nbsp;·&nbsp; 🕒 planned &nbsp;·&nbsp; ⚙️ opt-in, off by default

| Feature | Flutter | Android | Android NDK | iOS · macOS | C/C++ desktop | Windows |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| Crash capture | ✅ | ✅ | ✅ | ✅ | ✅<br><sub>macOS, Linux</sub> | 🕒 |
| Handled errors you report | ✅ | ✅ | ➖ | ✅ | ➖ | 🕒 |
| Freeze detection | ✅<br><sub>UI stalls</sub> | ✅<br><sub>ANRs</sub> | ➖ | ✅<br><sub>main-thread hangs</sub> | ➖ | 🕒 |
| Release traces decoded with symbols | ✅ | ✅ | ✅ | ✅ | ✅ | 🕒 |
| Context with each incident | ✅<br><sub>logs, network, route, device</sub> | ✅<br><sub>breadcrumbs, screen, device</sub> | ✅<br><sub>device</sub> | ✅<br><sub>breadcrumbs, screen, device</sub> | ✅<br><sub>version, commit, platform</sub> | 🕒 |
| Screenshot at the moment of failure ⚙️ | ✅ | ✅<br><sub>crashes, handled errors</sub> | ➖ | ✅<br><sub>handled errors, main-thread exceptions</sub> | ➖<br><sub>no UI</sub> | 🕒 |
| Last masked frame, at most 10 s old ⚙️ | ➖ | ✅<br><sub>ANRs</sub> | ✅ | ✅<br><sub>signal crashes, hangs</sub> | ➖ | 🕒 |
| Screenshot masking | ✅<br><sub>`IncidentMask`</sub> | ✅<br><sub>marked views, passwords</sub> | ✅<br><sub>marked views, passwords</sub> | ✅<br><sub>marked views, secure fields</sub> | ➖ | 🕒 |
| AI root cause and suggested fix | ✅ | ✅ | ✅ | ✅ | ✅ | 🕒 |
| Jira ticket and Slack alert | ✅ | ✅ | ✅ | ✅ | ✅ | 🕒 |
| Repeat crashes grouped into one ticket | ✅ | ✅ | ✅ | ✅ | ✅ | 🕒 |
| Regression detection ⚙️ | ✅ | ✅ | ✅ | ✅ | ✅ | 🕒 |
| Auto-assign from git history ⚙️ | ✅ | ✅ | ➖<br><sub>fallback owner</sub> | ✅ | ➖<br><sub>fallback owner</sub> | 🕒 |

To turn on an opt-in feature, see [Configuration](guide/configuration.md). Android covers Kotlin and Java; Android NDK covers C and C++ in Android apps.

Flutter web is not supported yet. The SDK keeps unsent reports on the device with `dart:io`, which browsers do not have. Release web builds also need JavaScript source maps to decode, and the server does not read them yet.

## Requirements

These minimum versions come from the package manifests in this repository and the packages they depend on.

| You are using | Minimum |
|---|---|
| CLI | Dart SDK 3.5 |
| Server | Docker (any host), or a macOS arm64 or Linux (x64, arm64) machine to run the downloaded engine with `incident run` |
| Flutter app | Flutter 3.38.1 (Dart 3.10), the minimum the plugin's dependencies accept. Android builds need Android SDK platform 36 installed, because the plugin compiles against it. |
| Flutter app on iOS or macOS | Flutter 3.44. The plugin ships only a Swift package, so your app needs Flutter's Swift Package Manager support. It is on by default from Flutter 3.44. If you turned it off, run `flutter config --enable-swift-package-manager`. |
| Android app | `minSdk` 23. The library compiles against Android SDK platform 35. Native C/C++ crash capture needs `minSdk` 26 and an `arm64-v8a` device. |
| Android build | JDK 21 to run Gradle (the libraries target Java 17). Gradle 8.14 does not run on newer JDKs. |
| iOS / macOS app | iOS 15, macOS 10.15, Swift tools 5.9 |
| C/C++ app | CMake 3.22, C++17, a Crashpad build (needs `depot_tools`); on Linux also `libcurl4-openssl-dev` |
| C/C++ release symbols | `dump_syms` (`cargo install dump_syms --locked`) |
| Accounts | A Jira Cloud project and a Slack workspace where you can install an app |

## What you provide

| Input | Why it is needed | Where it stays |
|---|---|---|
| Jira site, project key, account email and API token | The server files and updates tickets in your project. | In `.env` on your server (mode 600, git-ignored). |
| Slack bot token and channel ID | The server posts the alert to your channel. | In `.env` on your server. |
| AI provider, model and key (optional) | Writes the root cause and suggested fix. If you choose `none`, tickets carry a prompt you can run by hand. | In `.env` on your server. A local Ollama model needs no key. |
| A place to run the server | Docker anywhere, or Render with the generated blueprint (the generated `Dockerfile` pulls the compiled server image). | Your infrastructure. |
| Release symbols, once per build | A release stack trace is unreadable until the server decodes it with the files of that exact build. | Bundled into your server project with `incident bundle-symbols`. |
| App token (generated for you) | Lets your app send crashes to your server. | Passed to the app at build time, never committed. |

Your keys never leave your infrastructure. The server talks only to the Jira, Slack and AI endpoints you configure. To learn what the SDK captures and where it goes, see [guide/security.md](guide/security.md).

## Documentation

- [Guide](guide/README.md): go from nothing to a test ticket in about 15 minutes.
- [Configuration](guide/configuration.md): every SDK setting, and where to find the server settings (the `config.yaml` of your generated project).
- [Troubleshooting](guide/troubleshooting.md): what to check when no ticket arrives.
- [Security](guide/security.md): what the SDK captures, where it goes and what the app token is.
- [CLI reference](packages/incident_cli/README.md): every command and what each setup step needs.

## Project layout

| Path | What it is |
|---|---|
| [`packages/incident_cli/`](packages/incident_cli/README.md) | Setup CLI: creates, checks, runs and tests your server, and bundles release symbols |
| [`packages/incident_config/`](packages/incident_config/) | Configuration schema and loader that the CLI and the server engine share |
| [`packages/incident_sdk/`](packages/incident_sdk/README.md) | Flutter package |
| [`android/incident-android/`](android/incident-android/) | Android library (Kotlin) |
| [`android/incident-android-ndk/`](android/incident-android-ndk/) | Android add-on for native C/C++ crashes |
| [`ios/`](ios/) | Swift package for iOS and macOS |
| [`cpp/`](cpp/) | C/C++ library (CMake) |
| [`examples/`](examples/) | Demo apps that trigger each kind of failure |
| [`guide/`](guide/README.md) | Setup guides |
| `product.yaml`, [`tool/`](tool/) | Product name and the rename tool |

### Naming

`incident` is a working name. To rename the product everywhere, change `name` in `product.yaml`, then run `dart run tool/rename.dart` from the repository root. Add `--dry-run` to preview the changes.

## The server engine

The server engine is not in this repository. It ships compiled: as a container image (`linux/amd64` and `linux/arm64`) that the generated `Dockerfile` starts from, and as a binary for macOS arm64 and Linux (x64, arm64) attached to this repository's releases. A macOS x64 binary follows later. Everything else (the SDKs, the CLI, the shared configuration package and the tools) is in this repository. For what the compiled engine does and does not protect, see [SECURITY.md](SECURITY.md#how-the-server-engine-is-delivered).

## Contributing

To learn how to set up a package, run the CI checks and send a pull request, see [CONTRIBUTING.md](CONTRIBUTING.md). Everyone who takes part follows the [code of conduct](CODE_OF_CONDUCT.md). To report a security vulnerability privately, see [SECURITY.md](SECURITY.md).

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). The server engine ships as a compiled binary under the incident Server Engine License; see [ENGINE_LICENSE.md](ENGINE_LICENSE.md).
