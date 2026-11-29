#!/usr/bin/env bash
# Builds the Flutter module as Swift packages for the host app.
# Temporary until the Swift package is published: see README.
set -euo pipefail
mode="${1:-debug}"
case "$mode" in debug|release) ;; *) echo "usage: $0 [debug|release]" >&2; exit 64 ;; esac
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
module="$here/flutter_module"
out="$here/build/flutter"

# Flutter runs `pod install` whenever this generated file exists; the host never uses it.
rm -f "$module/.ios/Podfile"
(cd "$module" && flutter pub get >/dev/null && rm -f .ios/Podfile \
  && flutter build swift-package --no-pub --no-codesign --build-mode "$mode" --output "$out")

# The build copies the plugin, which breaks its relative path to the Swift SDK.
# Point the copy at this repository's ios/ folder so the host and the plugin share one package.
manifest="$(find "$out/FlutterNativeIntegration" -path '*incident_sdk/Package.swift' -print -quit)"
[ -n "$manifest" ] || { echo "incident_sdk package not found under $out" >&2; exit 1; }
perl -0pi -e 's{let appleLayer = URL\(.*?\.standardizedFileURL\.path}{let appleLayer = "'"$repo"'/ios"}s' "$manifest"
grep -q "\"$repo/ios\"" "$manifest" || { echo "could not repoint $manifest" >&2; exit 1; }
echo "Built $mode module into $out. Open Host.xcodeproj and build."
