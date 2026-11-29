# android_nimbus

Native Android demo app for `incident-android`. Tabs: Catalogue, Cart and Chaos.
The Chaos tab has four buttons: an uninitialised-property crash on the main
thread, a crash on a background thread, an 8 second main-thread freeze (ANR) and
a handled error reported through `IncidentSDK.report`.

## Run

Copy `local.properties.example` to `local.properties` (git-ignored) and set
`sdk.dir`, `incident.endpoint` and `incident.appToken`. The build fails with a
message when either `incident.*` key is missing. An `http://` endpoint enables
cleartext traffic for that build only; use `http://10.0.2.2:<port>/ingest` to reach
a listener on the host from the emulator.

The library at `../../android` is an included build and needs the Android SDK too:
set `ANDROID_HOME`, or create `android/local.properties` at the repository root with
`sdk.dir=<path to the Android SDK>`.

    export JAVA_HOME=<path to a JDK 21>
    ./gradlew :app:assembleRelease

The release build is minified with R8; its `mapping.txt` is at
`app/build/outputs/mapping/release/mapping.txt`. It is signed with the debug key so
it installs without a keystore.
