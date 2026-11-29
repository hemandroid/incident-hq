#!/usr/bin/env bash
# Refuses to publish until the Android library applies the vanniktech plugin,
# which provides publishToMavenCentral. Shared by the dry-run and maven jobs of
# publish.yml so the two paths cannot drift. Run from the android/ folder.
set -euo pipefail
if ! ./gradlew -q :incident-android:tasks --all | grep -q '^publishToMavenCentral'; then
  echo "::error file=android/incident-android/build.gradle.kts::Add maven-publish, signing and com.vanniktech.maven.publish to the library before publishing"
  exit 1
fi
