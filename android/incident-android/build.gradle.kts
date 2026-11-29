import com.vanniktech.maven.publish.AndroidSingleVariantLibrary
import com.vanniktech.maven.publish.SonatypeHost

plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("com.vanniktech.maven.publish")
}

// One version line for this library; tool/release_tag.dart reads this line.
val libraryVersion = "0.1.0"

apply(from = "../android-library.gradle")

android {
    namespace = "dev.incident.android"
    defaultConfig { minSdk = 23 }
    testOptions { unitTests.isReturnDefaultValues = true }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    // Android's org.json is a stub on the JVM, so unit tests need the real one.
    testImplementation("org.json:json:20240303")
    testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
}

mavenPublishing {
    coordinates("dev.incident", "incident-android", libraryVersion)
    configure(AndroidSingleVariantLibrary(variant = "release", sourcesJar = true, publishJavadocJar = true))
    // Staged only: the user releases each deployment by hand in the Central portal.
    publishToMavenCentral(SonatypeHost.CENTRAL_PORTAL, automaticRelease = false)
    // Central rejects unsigned artifacts; local builds have no key, so sign only when one is given.
    if (providers.gradleProperty("signingInMemoryKey").isPresent) signAllPublications()
    pom {
        name.set("incident-android")
        description.set("Captures Android crashes and ANRs and sends them to your own incident server.")
        inceptionYear.set("2026")
        licenses {
            license {
                name.set("The Apache License, Version 2.0")
                url.set("https://www.apache.org/licenses/LICENSE-2.0.txt")
                distribution.set("repo")
            }
        }
    }
}
