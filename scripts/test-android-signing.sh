#!/usr/bin/env bash
# Tests scripts/android-signing.sh with throw-away keys. With an APK as argument also: a foreign signature is refused.
set -euo pipefail
unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS
here="$(cd "$(dirname "$0")" && pwd)"; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/scripts" "$tmp/android"; cp "$here/android-signing.sh" "$tmp/scripts/"; run="$tmp/scripts/android-signing.sh"
key() { keytool -genkeypair -storetype PKCS12 -keystore "$tmp/$1.p12" -storepass "$2" -alias "$3" -keyalg EC -groupname secp256r1 -dname CN=Test -validity 30 2>/dev/null; }
key good brewcurve brewcurve & key other brewcurve brewcurve & key own secret mine & wait
cert() { keytool -exportcert -keystore "$tmp/$1.p12" -storepass "$2" -alias "$3" 2>/dev/null | sha256sum | cut -d' ' -f1; }
cert good brewcurve brewcurve > "$tmp/android/signing-cert.sha256"
fail=0; props="$tmp/android/keystore.properties"
# name, expected exit status, expected text, then the environment (nothing is taken over from the release run)
check() {
  local name=$1 want=$2 text=$3 out status=0; shift 3
  rm -rf "$props" "$tmp/android/keystore"
  out=$(env -u REQUIRE_KEY -u KEYSTORE_BASE64 -u KEYSTORE_PASSWORD -u KEY_ALIAS -u KEY_PASSWORD "$@" bash "$run" setup 2>&1) || status=$?
  if [ "$status" != "$want" ] || [[ "$out" != *"$text"* ]]; then echo "FAIL: $name: $status $out"; fail=1; fi
  if [ "$status" != 0 ] && [ -e "$props" ]; then echo "FAIL: $name: left a key behind"; fail=1; fi
}
good=$(base64 -w0 < "$tmp/good.p12")
check "no key on a pull request" 0 "testing only"
check "no key for a release" 1 "KEYSTORE_BASE64 is missing" REQUIRE_KEY=true
check "cut off" 1 "::error::" KEYSTORE_BASE64="${good:0:301}"
check "another key" 1 "another signing key" KEYSTORE_BASE64="$(base64 -w0 < "$tmp/other.p12")"
check "wrong password" 1 "can't be opened" KEYSTORE_BASE64="$good" KEYSTORE_PASSWORD=wrong
check "with line breaks" 0 "release key" KEYSTORE_BASE64="$(base64 -w60 < "$tmp/good.p12")"
check "the release key" 0 "release key" KEYSTORE_BASE64="$good" REQUIRE_KEY=true
file=$(sed -n 's/^storeFile=//p' "$props")
if [ ! -s "$file" ] || [ "${file:0:1}" != / ]; then echo "FAIL: storeFile must be an existing absolute path: $file"; fail=1; fi
cert own secret mine > "$tmp/android/signing-cert.sha256"
check "own password and alias" 0 "release key" KEYSTORE_BASE64="$(base64 -w0 < "$tmp/own.p12")" KEYSTORE_PASSWORD=secret KEY_ALIAS=mine
# The APK check reads apksigner, which words its lines differently from version to version.
mkdir "$tmp/bin"; pin=$(cat "$tmp/android/signing-cert.sha256"); foreign=$(printf 'ab%.0s' {1..32})
apk() {
  local name=$1 want=$2 status=0; shift 2
  { echo '#!/bin/sh'; printf 'echo "%s"\n' "$@"; } > "$tmp/bin/apksigner"; chmod +x "$tmp/bin/apksigner"
  PATH="$tmp/bin:$PATH" bash "$run" check some.apk >/dev/null 2>&1 || status=$?
  if [ "$status" != "$want" ]; then echo "FAIL: $name: exit $status"; fail=1; fi
}
apk "Build Tools 35" 0 "Signer #1 certificate DN: CN=Test" "Signer #1 certificate SHA-256 digest: $pin" "Signer #1 public key SHA-256 digest: $foreign"
apk "Build Tools 37" 0 "V2 Signer: certificate DN: CN=Test" "V2 Signer: certificate SHA-256 digest: $pin" "V2 Signer: certificate SHA-1 digest: ab"
apk "two schemes, one key" 0 "V2 Signer: certificate SHA-256 digest: $pin" "V3 Signer: certificate SHA-256 digest: $pin"
apk "another key" 1 "V2 Signer: certificate SHA-256 digest: $foreign"
apk "a second, foreign key" 1 "V2 Signer: certificate SHA-256 digest: $pin" "V3 Signer: certificate SHA-256 digest: $foreign"
apk "no certificate" 1 "Verifies"
if [ -n "${1:-}" ] && bash "$run" check "$1" >/dev/null 2>&1; then echo "FAIL: foreign APK accepted"; fail=1; fi
if [ "$fail" = 0 ]; then echo "android signing: all tests passed"; fi
exit $fail
