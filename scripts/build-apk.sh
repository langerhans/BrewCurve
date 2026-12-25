#!/bin/bash
# Builds an Android APK for sideloading or distribution.
# Runs unit tests first before compiling.
# Usage: ./scripts/build-apk.sh [--release]
set -euo pipefail

cd "$(dirname "$0")/.."

# Auto-detect JAVA_HOME if not set
if [ -z "${JAVA_HOME:-}" ]; then
  if [ -d "$HOME/.local/share/jdk-17" ]; then
    export JAVA_HOME="$HOME/.local/share/jdk-17"
  elif [ -d "/usr/lib/jvm/java-17-openjdk" ]; then
    export JAVA_HOME="/usr/lib/jvm/java-17-openjdk"
  elif [ -d "/usr/lib/jvm/default" ]; then
    export JAVA_HOME="/usr/lib/jvm/default"
  fi
fi

# Auto-detect Android SDK if not set
if [ -z "${ANDROID_HOME:-}" ] && [ ! -f "android/local.properties" ]; then
  if [ -d "$HOME/Android/Sdk" ]; then
    export ANDROID_HOME="$HOME/Android/Sdk"
    echo "sdk.dir=$ANDROID_HOME" > android/local.properties
  elif [ -d "$HOME/Library/Android/sdk" ]; then
    export ANDROID_HOME="$HOME/Library/Android/sdk"
    echo "sdk.dir=$ANDROID_HOME" > android/local.properties
  fi
fi

BUILD_TYPE="Debug"
GRADLE_TASK="assembleDebug"
for arg in "$@"; do
  if [ "$arg" == "--release" ]; then
    BUILD_TYPE="Release"
    GRADLE_TASK="assembleRelease"
  fi
done

echo "==> Running unit tests before compilation..."
./android/gradlew -p android testDebugUnitTest

echo "==> Compiling APK ($BUILD_TYPE)..."
./android/gradlew -p android "$GRADLE_TASK"

mkdir -p build
VERSION="${VERSION_NAME:-}"
if [ -z "$VERSION" ]; then
  VERSION=$(grep -o 'versionName = .*"\(.*\)"' android/app/build.gradle.kts | head -n1 | sed 's/.*"\(.*\)".*/\1/' || true)
  VERSION="${VERSION:-0.1}"
fi

if [ "$BUILD_TYPE" == "Release" ]; then
  # Clean up old release builds
  rm -f build/*release*.apk build/BrewCurve.apk build/BrewCurve-[0-9]*.apk BrewCurve.apk
  if [ -f "android/app/build/outputs/apk/release/app-release.apk" ]; then
    cp "android/app/build/outputs/apk/release/app-release.apk" "build/BrewCurve-${VERSION}.apk"
    cp "android/app/build/outputs/apk/release/app-release.apk" "BrewCurve.apk"
    echo "==> Successfully built: $(pwd)/build/BrewCurve-${VERSION}.apk and $(pwd)/BrewCurve.apk"
    if [ ! -f "android/keystore.properties" ]; then
      echo "WARNING: signed with this computer's debug key, because android/keystore.properties is missing." >&2
      echo "         It doesn't install over the published app. Don't publish it." >&2
    fi
  elif [ -f "android/app/build/outputs/apk/release/app-release-unsigned.apk" ]; then
    cp "android/app/build/outputs/apk/release/app-release-unsigned.apk" "build/BrewCurve-${VERSION}-release-unsigned.apk"
    cp "android/app/build/outputs/apk/release/app-release-unsigned.apk" "BrewCurve.apk"
    echo "==> Successfully built: $(pwd)/build/BrewCurve-${VERSION}-release-unsigned.apk (unsigned) and $(pwd)/BrewCurve.apk"
  fi
else
  # Clean up old debug builds
  rm -f build/*debug*.apk BrewCurve.apk
  cp "android/app/build/outputs/apk/debug/app-debug.apk" "build/BrewCurve-${VERSION}-debug.apk"
  cp "android/app/build/outputs/apk/debug/app-debug.apk" "BrewCurve.apk"
  echo "==> Successfully built: $(pwd)/build/BrewCurve-${VERSION}-debug.apk and $(pwd)/BrewCurve.apk"
fi
