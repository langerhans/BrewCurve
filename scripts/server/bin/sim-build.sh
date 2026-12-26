#!/bin/bash
# Builds app, unit tests and UI tests for the iOS simulator (cwd: the BrewCurve checkout).
set -eo pipefail
step(){ echo; echo "##### $(date -u +%T) $*"; }
export PATH=/w/home/.local/share/x86sim-dev/bin:$(echo /w/home/.local/share/omarchy-apple-dev/xcodegen/xcodegen-*):/w/home/.local/bin:$PATH CI=1 USER=builder LOGNAME=builder
export GRADLE_OPTS="-Dorg.gradle.jvmargs=-Xmx2g -Dorg.gradle.workers.max=4 -Dkotlin.daemon.jvm.options=-Xmx1536m"
export JAVA_TOOL_OPTIONS="$JAVA_TOOL_OPTIONS -XX:MinHeapFreeRatio=10 -XX:MaxHeapFreeRatio=20 -XX:G1PeriodicGCInterval=10000"
step "generate project"; xcodegen generate
for s in BrewCurve BrewCurveUITests; do
  step "build-for-testing $s"
  xcodebuild build-for-testing -project BrewCurve.xcodeproj -scheme $s -destination 'generic/platform=iOS Simulator' ARCHS=arm64 ONLY_ACTIVE_ARCH=NO -derivedDataPath build/sim
done
step "products"; ls build/sim/Build/Products build/sim/Build/Products/*; du -sh build/sim
step "TESTBUILD DONE"
