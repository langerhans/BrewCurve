#!/bin/bash
# Builds the small release APK (assembleRelease, shrunk by R8) for a build server and leaves exactly one in build/.
# The server runs the unit tests before and signs the APK afterwards, so this needs no key: it carries this computer's debug signature.
# Usage: VERSION_NAME=3.7.3 VERSION_CODE=3007003 ./scripts/build-release-apk.sh   (GRADLE_OPTS is passed on to Gradle)
set -euo pipefail
cd "$(dirname "$0")/.."

: "${VERSION_NAME:?is missing}" "${VERSION_CODE:?is missing}"
export VERSION_NAME VERSION_CODE GRADLE_OPTS="${GRADLE_OPTS:-}"

# An APK from an earlier run must not pass for the new one
out=android/app/build/outputs/apk/release
mkdir -p build
rm -f "$out"/*.apk build/*.apk

./android/gradlew -p android assembleRelease

cp "$out/app-release.apk" "build/BrewCurve-$VERSION_NAME.apk"
echo "==> build/BrewCurve-$VERSION_NAME.apk"
