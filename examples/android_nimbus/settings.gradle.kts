pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositories { google(); mavenCentral() }
}
rootProject.name = "android_nimbus"
include(":app")
// The library's group is dev.incident, so dev.incident:incident-android resolves to this
// local build instead of a published artifact.
includeBuild("../../android")
