# Troubleshooting

Problems with the setup or the server (a rejected key, a missing channel): see [packages/incident_cli/README.md](../packages/incident_cli/README.md#troubleshooting).

## No incident arrives

- **Endpoint.** It is the full ingest URL, path included (`.../ingest`). From the Android emulator use `10.0.2.2`, not `127.0.0.1`. A phone needs your machine's address or a deployed server.
- **Token.** It must equal `INGEST_APP_TOKEN` in the server's `.env`. The server answers HTTP 401 and the SDK drops that incident; it is not retried.
- **Relaunch.** A crash is stored on the device and uploaded on the next launch. Start the app again after crashing it.
- **Server reachable.** `GET <server>/health` must answer `ok`. `incident test-crash --dir my_server --url <ingest URL>` tests the deployed server without the app.
- **Plain `http`, Flutter.** The Flutter SDK refuses an `http` endpoint unless `allowInsecureEndpoint: true` is passed, in any build mode. Use `https` outside local testing.
- **Plain `http`, Android.** Logcat shows `Cleartext HTTP traffic to 10.0.2.2 not permitted`: Android 9 and later block cleartext by default. Allow cleartext only while the endpoint is `http` (step 5 of [getting-started-android.md](getting-started-android.md)), and use `https` for a deployed server.

## Apple: no incident arrives

- **Endpoint.** The iOS simulator and a Mac reach your machine at `127.0.0.1`. A device needs your machine's address or a deployed server. In an `.xcconfig` file, write `http:/$()/` instead of `http://`: xcconfig reads `//` as the start of a comment, so the endpoint ends up blank.
- **Plain `http`.** App Transport Security blocks it. Add `NSAllowsLocalNetworking` for a local server (step 5 of [getting-started-apple.md](getting-started-apple.md)), and use `https` for a deployed server.
- **`IncidentStartError.keychain`.** The app is not signed, so it cannot use the Keychain. Sign it, also for the simulator (**Sign to Run Locally** is enough).
- **`IncidentConfigError`.** A value is blank or the endpoint is not a URL. Check that the target uses your `.xcconfig` file and that `Info.plist` reads the keys.
- **Debugger attached.** Xcode's debugger catches the crash before the SDK does. Stop the app in Xcode and open it from the Home Screen or the Dock.
- **Sandboxed macOS app.** Turn on the **Outgoing Connections (Client)** capability, or the upload cannot leave the app.

## The server engine does not run on this machine

`incident engine fetch` says `The server engine does not run on macos-x64`. The compiled engine is released for macOS on Apple silicon, Linux x64 and Linux arm64 only; Intel Macs and Windows are not supported. Deploy the container image the message names (`ghcr.io/<owner>/incident-server:<version>`, the one the project's `Dockerfile` builds on) instead, or run the engine on a supported machine.

## Android build needs JDK 21

Gradle 8.14 fails on newer JDKs. Point Gradle at a JDK 21 (`JAVA_HOME`), and for Flutter builds run `flutter config --jdk-dir=<path to JDK 21>`.

## The trace is obfuscated

The server decodes a trace with the symbols of the commit that built the app. Build with the commit baked in (`COMMIT_SHA` for Flutter, `commitSha` for Android and Apple), run `incident bundle-symbols` for that build, and redeploy the server. See step 8 of your getting-started page.

## Duplicate crash handlers

Do not add `incident-android` to a Flutter app next to the `incident_sdk` plugin: the plugin already bundles it, so two crash handlers would compete. The same holds on iOS and macOS: do not add `IncidentApple` next to the plugin.
