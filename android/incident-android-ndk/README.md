# incident-android-ndk

Opt-in C/C++ crash capture for Android. Crashpad's out-of-process handler writes a minidump;
`incident-android` uploads it on the next launch. Add this module next to `incident-android`;
`IncidentSDK.init` finds it by reflection.

Requirements:

- **minSdk 26 or higher in the app.** Crashpad calls `__system_property_read_callback`, which
  the NDK declares from API 26. An app with a lower minSdk fails the manifest merge.
- `arm64-v8a` only.
- Build Crashpad first: `cpp/tool/build_crashpad.sh android-arm64`. Without
  `cpp/out/android-arm64` the build fails with a message that says so.
