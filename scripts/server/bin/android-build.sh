#!/bin/bash
# Tests and builds the APK in the container (cwd: the BrewCurve checkout). No release key: signed with the build container's debug key.
set -o pipefail
V=${1:?version}; N=${2:?build number}
step(){ echo; echo "##### $(date -u +%T) $*"; }
export CI=1 VERSION_CODE=$N VERSION_NAME=$V RELEASE_REPO=proelio57/BrewCurve
export GRADLE_OPTS="-Dorg.gradle.jvmargs=-Xmx3g -Dorg.gradle.workers.max=4 -Dkotlin.daemon.jvm.options=-Xmx1536m"
chmod +x android/gradlew
step "A1/3 unit tests"
./android/gradlew -p android testDebugUnitTest || exit
step "A2/3 build APK"
if [ -f scripts/build-release-apk.sh ]; then     # the small one, once the commit brings its script; it leaves one APK in build/
  # The Gradle and Kotlin processes of the tests would keep 3 GB or more, and R8 needs the most of all
  ./android/gradlew -p android --stop; pkill -f KotlinCompileDaemon
  mkdir -p build; find build -maxdepth 1 -name '*.apk' -delete
  bash scripts/build-release-apk.sh || exit
  found=(build/*.apk); [ ${#found[@]} -eq 1 ] && [ -f "${found[0]}" ] || { echo "MISSING one APK in build/: ${found[*]}"; exit 1; }
  apk=${found[0]}; kind=release
else
  ./android/gradlew -p android assembleDebug || exit
  apk=android/app/build/outputs/apk/debug/app-debug.apk; kind=debug
fi
step "A3/3 check APK"
bt=$(ls -d /w/sdk/build-tools/* | sort -V | tail -1); bad=0
ok(){ echo "OK   $*"; }; no(){ echo "MISSING $*"; bad=1; }
info=$("$bt/aapt2" dump badging "$apk") || exit 1
grep -q "versionCode='$N' versionName='$V'" <<< "$info" && ok "version $V ($N)" || no "version $V ($N): $(head -1 <<< "$info")"
grep -q "^package: name='com.brewlog.app'" <<< "$info" && ok "com.brewlog.app" || no "package name"
[ $kind = debug ] || { grep -q "^application-debuggable" <<< "$info" && no "release build: it is debuggable" || ok "release build, not debuggable"; }
"$bt/apksigner" verify --print-certs "$apk" > /w/tmp/certs.txt 2>&1 && ok "$(grep -m1 'certificate DN' /w/tmp/certs.txt)" || no "signature"
unzip -p "$apk" assets/whats-new.json | grep -q "\"$V\"" && ok "whats-new.json for $V" || no "whats-new.json for $V"
t=$(python3 -I - <<'P'
import glob, xml.etree.ElementTree as E
n = dict.fromkeys(("tests", "failures", "errors", "skipped"), 0)
for f in glob.glob("android/*/build/test-results/testDebugUnitTest/*.xml"):
    r = E.parse(f).getroot()
    for k in n: n[k] += int(r.get(k, 0))
print(", ".join(f"{v} {k}" for k, v in n.items()))
P
); [[ $t == 0\ tests* ]] && no "unit tests" || ok "unit tests: $t"
[ $bad -eq 0 ] || exit 1
cp "$apk" "/w/out/BrewCurve-$V-$N-linux.apk"
echo "Size $(stat -c %s "$apk") bytes, SHA-256 $(sha256sum "$apk" | cut -d' ' -f1)"
echo "##### $(date -u +%T) APK READY BrewCurve-$V-$N-linux.apk $(stat -c %s "$apk")"
