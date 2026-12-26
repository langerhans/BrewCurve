#!/bin/bash
# Builds and checks the unsigned iPhone IPA in the container (cwd: the BrewCurve checkout).
set -o pipefail
V=${1:?version}; N=${2:?build number}      # usage: ios-run.sh build 3.3.2 273
step(){ echo; echo "##### $(date -u +%T) $*"; }
export PATH=/w/home/.local/share/x86sim-dev/bin:$(echo /w/home/.local/share/omarchy-apple-dev/xcodegen/xcodegen-*):/w/home/.local/bin:$PATH CI=1 USER=builder LOGNAME=builder
export GRADLE_OPTS="-Dorg.gradle.jvmargs=-Xmx2g -Dorg.gradle.workers.max=4 -Dkotlin.daemon.jvm.options=-Xmx1536m"
# While Kotlin/Native links (up to 3 GB heap plus LLVM), Gradle's and Kotlin's daemons only wait: they give their memory back
export JAVA_TOOL_OPTIONS="$JAVA_TOOL_OPTIONS -XX:MinHeapFreeRatio=10 -XX:MaxHeapFreeRatio=20 -XX:G1PeriodicGCInterval=10000"
step "B1/5 generate Xcode project"
start=$(mktemp)        # an earlier build left its files behind: only newer ones count
xcodebuild -version
# build-ipa.sh is one command: the later steps are read off the files and processes it makes
( until [ BrewCurve.xcodeproj -nt $start ]; do sleep 1; done
  step "B2/5 build Kotlin framework"
  fw(){ find android/shared/build/xcode-frameworks -path '*Shared.framework/Shared' 2>/dev/null | grep -q .; }
  until fw; do sleep 2; done
  step "B3/5 compile Swift code"
  until [ build/Payload -nt $start ]; do sleep 2; done
  step "B4/5 package IPA" ) & P=$!
scripts/build-ipa.sh MARKETING_VERSION=$V CURRENT_PROJECT_VERSION=$N "RECIPE_FEED_URL=https://raw.githubusercontent.com/proelio57/BrewCurve/sidestore/recipes.json"; rc=$?
sleep 3; kill $P 2>/dev/null
[ $rc -eq 0 ] || exit $rc
step "B5/5 check IPA"
bash /w/bin/ios-check.sh build/BrewCurve.ipa || exit 1
cp build/BrewCurve.ipa /w/out/BrewCurve-$V-$N-linux.ipa
echo "##### $(date -u +%T) IPA READY BrewCurve-$V-$N-linux.ipa $(stat -c %s build/BrewCurve.ipa)"
