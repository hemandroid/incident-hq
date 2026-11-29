plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

apply(from = "../android-library.gradle")

android {
    namespace = "dev.incident.android.ndk"
}

// Shared with the Flutter plugin, which compiles IncidentNative.kt from source. It also sets
// minSdk 26, which Crashpad needs.
apply(from = "native-build.gradle")

dependencies {
    api(project(":incident-android"))
}
