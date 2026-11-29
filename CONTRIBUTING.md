# Contributing

Thanks for helping improve incident. This page explains how to set up each package, run the same checks as CI, and send a pull request.

By taking part, you agree to follow the [code of conduct](CODE_OF_CONDUCT.md). To report a security vulnerability, don't open an issue: follow the [security policy](SECURITY.md) instead.

## Before you begin

Each package has its own toolchain. Install only what the packages you change need. The versions come from the package manifests and the CI workflow in [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

| Package | Prerequisites |
|---|---|
| [`packages/incident_config/`](packages/incident_config/), [`packages/incident_cli/`](packages/incident_cli/), [`tool/`](tool/) | Dart SDK 3.5 or later. CI uses Dart 3.12. The CLI's GUI tests need Node.js 22. |
| [`packages/incident_sdk/`](packages/incident_sdk/) | Flutter 3.38.1 or later (3.44 for iOS and macOS). CI uses Flutter 3.44.8. |
| [`android/incident-android/`](android/incident-android/) | JDK 21 to run Gradle 8.14, which doesn't run on newer JDKs. Android SDK platform 35 (the libraries set `compileSdk 35`). |
| [`android/incident-android-ndk/`](android/incident-android-ndk/) | Everything that `incident-android` needs, plus NDK 28.2.13676358, CMake 3.22.1 from the Android SDK manager, and a Crashpad build for `android-arm64`. |
| [`ios/`](ios/) | macOS with Xcode and Swift tools 5.9 or later. |
| [`cpp/`](cpp/) | CMake 3.22 or later, Ninja, a C++17 compiler and [`depot_tools`](https://chromium.googlesource.com/chromium/tools/depot_tools.git) on your `PATH`. On Linux, also `libcurl4-openssl-dev`. |

### Build Crashpad

The Android NDK module, the C/C++ library and the Flutter Linux plugin link against a pinned Crashpad build. The build script needs [`depot_tools`](https://chromium.googlesource.com/chromium/tools/depot_tools.git) on your `PATH`; without it, the script stops with `gn not found`. Build Crashpad once per target from the repository root:

```sh
cpp/tool/build_crashpad.sh linux-x64
```

The script accepts `mac-arm64`, `android-arm64`, `linux-x64` and `win-x64`. For `android-arm64`, set `ANDROID_NDK` to your NDK 28.2.13676358 folder first. The output goes to `cpp/out/<target>`.

## Build and test

CI runs only the jobs that a change needs. Before you open a pull request, run the checks for every package you changed. Each command runs from the repository root.

After you clone or pull, fetch the dependencies of every Dart and Flutter package with one command, so your editor resolves all imports:

```sh
tool/bootstrap.sh
```

### CLI, shared configuration and tools

The server engine is not in this public repository, so you build and test the SDKs, the CLI, `incident_config` and `tool/` only. The CLI tests run against a fake engine binary (`test/support/fake_engine.dart`) instead of the real engine. To try the CLI against an engine you built yourself, set `INCIDENT_ENGINE_BINARY` to its path.

Run these commands in each of `packages/incident_config`, `packages/incident_cli` and `tool`:

```sh
cd packages/incident_config
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test -x slow
```

For `packages/incident_cli`, also run the slow tests:

```sh
cd packages/incident_cli
dart test -t slow
```

### CLI setup page

The Playwright suite in [`packages/incident_cli/test_e2e/`](packages/incident_cli/test_e2e/) opens the setup page in Chromium against fake services, so it needs no real keys. Run it when you change `packages/incident_cli`:

```sh
cd packages/incident_cli
dart pub get
cd test_e2e
npm ci
npx playwright install --with-deps chromium
npx playwright test
```

On Linux, `--with-deps` installs the browser's system libraries and can ask for `sudo`. To run a single test, add its title: `npx playwright test -g "TITLE"`.

### Flutter SDK

```sh
cd packages/incident_sdk
flutter pub get
flutter test
```

When you change the SDK or the Flutter demo, also run the macOS integration tests on a Mac:

```sh
cd examples/flutter_nimbus
flutter pub get
flutter test integration_test -d macos
```

To check the Linux plugin, build the Flutter demo for Linux with a `linux-x64` Crashpad build. On Debian or Ubuntu, first install the packages that CI installs:

```sh
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev libjsoncpp-dev libcurl4-openssl-dev
```

Then build the demo:

```sh
export INCIDENT_CRASHPAD_OUT="$PWD/cpp/out/linux-x64"
cd examples/flutter_nimbus
flutter pub get
flutter build linux --release
test -x build/linux/x64/release/bundle/crashpad_handler
```

### Android libraries

```sh
cd android
./gradlew :incident-android:testDebugUnitTest
```

To build the NDK module, build Crashpad for `android-arm64` first, and then run:

```sh
cd android
./gradlew :incident-android-ndk:assembleRelease
```

### Apple package

```sh
cd ios
swift test
```

### C/C++ library

The following commands use a `linux-x64` Crashpad build. On a Mac, use `mac-arm64` instead.

```sh
CRASHPAD_OUT="$PWD/cpp/out/linux-x64"
cmake -S cpp -B cpp/build -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCRASHPAD_OUT="$CRASHPAD_OUT"
cmake --build cpp/build
ctest --test-dir cpp/build --output-on-failure
```

To check that a project can consume the library with `FetchContent`, build the consumer test:

```sh
build="$(mktemp -d)"
cmake -S cpp/tests/fetchcontent_consumer -B "$build" -DLOCAL_SOURCE_DIR="$PWD" -DCRASHPAD_OUT="$CRASHPAD_OUT"
cmake --build "$build"
```

### Demo apps

CI builds the demo apps in [`examples/`](examples/) with fake values whenever an SDK or a demo changes. Use the same fake values locally:

```sh
cd examples/flutter_nimbus
flutter pub get
flutter build apk --release --obfuscate --split-debug-info=build/symbols \
  --dart-define=INCIDENT_ENDPOINT=https://example.invalid/ingest \
  --dart-define=INCIDENT_APP_TOKEN=fake-demo-token
```

To build the native Android demo, follow these steps:

1. Copy `examples/android_nimbus/local.properties.example` to `examples/android_nimbus/local.properties`.
1. Set `sdk.dir` to the folder of your Android SDK, or delete the line and let Android Studio or `ANDROID_HOME` supply it.
1. Set `incident.endpoint` to `https://example.invalid/ingest` and `incident.appToken` to `fake-demo-token`, the same fake values that CI uses.
1. In `examples/android_nimbus`, run `./gradlew :app:assembleRelease`.

## Keep keys out of the repository

- Use fake values, such as `https://example.invalid/ingest` and `fake-demo-token`, in code, tests, docs and screenshots.
- Keep real keys in the git-ignored local files that each example names, such as `local.properties` or `dart_defines.local.json`. Start from the matching `.example` file.
- Never paste keys, tokens or user data into an issue, a pull request or a log.

## Branches, commits and pull requests

- Make one change per branch and per pull request. A fix and an unrelated cleanup go in separate pull requests.
- Name the branch after the change type and topic, for example `fix/apple-hang-duration` or `docs/final-report`.
- Write commit messages and pull request titles in the [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/) format: `type(scope): summary`. The summary is in the imperative mood and starts lowercase, with no period at the end.
  - Types used in this repository: `feat`, `fix`, `docs`, `test`, `build`, `ci`, `style` and `chore`.
  - Scopes name the area you changed, for example `sdk`, `android`, `apple`, `native`, `config`, `cli`, `guide` or `readme`.
  - Example: `fix(cli): reset later steps on Back and test every step flow end to end`.
- If your change affects users of a package, add a line for it under `## Unreleased` in that package's `CHANGELOG.md`. Say what changed for the user, not how the code changed.
- Fill in the pull request template: what changed and why, and how you verified it.

## Formatting and analysis

- **Dart.** Format with `dart format`. Analysis must pass with `dart analyze --fatal-infos`. The lint sets are `package:lints/recommended.yaml` for the Dart packages and `package:flutter_lints/flutter.yaml` for the Flutter SDK, as set in the `analysis_options.yaml` files of `packages/incident_config`, `packages/incident_cli` and `packages/incident_sdk`.
- **Kotlin, Swift and C++.** Follow the style of the surrounding code. The C/C++ library builds with `-Wall -Wextra`, so don't add new warnings.
- **Comments.** Explain why the code does something, not what it does.

## Documentation style

The README, the [guide](guide/README.md) and the package READMEs follow the [Google developer documentation style guide](https://developers.google.com/style):

- Write in the second person, present tense and active voice.
- Use sentence case for headings.
- Use US English.
- Start each procedure with what the reader wants to do, and keep steps short.
- Tag every code block with its language, such as `sh`, `dart` or `kotlin`.
- Use descriptive link text, never "here" or "this link".
- Don't use "please", "simply", "just" or "easy".

The `tool` tests check that every relative link in the guide and the READMEs resolves. Run them after you edit docs:

```sh
cd tool
dart test
```

## The product name

`incident` is a working name. Write it the way the repository does today; don't add a new name by hand. The rename tool reads the new name from [`product.yaml`](product.yaml) and renames every name that contains the product name: the repository folder, folders and files, packages and modules, classes, variables and fields, commands, environment variables such as `INCIDENT_ENDPOINT`, and app identifiers. In Markdown it keeps the plain English word ("an incident was filed") and renames only names, paths and code. After a rename, read the docs for sentences that should change too. The tool never opens local files that hold secrets (`.env`, `dart_defines.local.json`, `Config.local.xcconfig`); rename the variables in them by hand.

To preview a rename, change `name` in `product.yaml`, and then run this command from the repository root:

```sh
dart run tool/rename.dart --dry-run
```

To apply the rename, run the same command without `--dry-run`. If you change the rename tool, run its tests with `dart test` in `tool`.
