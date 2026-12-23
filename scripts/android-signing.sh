#!/usr/bin/env bash
# Signs every Android release with the same key. Android installs an update only when it carries the key of the
# installed app, and without a key of our own Gradle makes a new debug key on every build machine.
#   android-signing.sh setup        KEYSTORE_BASE64 -> android/keystore.properties, checked against the pinned certificate
#   android-signing.sh check <apk>  fails unless the APK carries the pinned certificate
# KEYSTORE_PASSWORD, KEY_ALIAS and KEY_PASSWORD are optional. REQUIRE_KEY=true: no key is an error (releases).
set -euo pipefail
cd "$(dirname "$0")/.."
unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS
pin=$(tr -d ': \n' < android/signing-cert.sha256 | tr 'A-F' 'a-f')

case "${1:-}" in
  setup)
    if [ -z "${KEYSTORE_BASE64:-}" ]; then
      if [ "${REQUIRE_KEY:-}" = true ]; then
        echo "::error::The secret KEYSTORE_BASE64 is missing. An APK with a throw-away key can't update an installed app, so nothing is published. See docs/play-store.md, section 1."
        exit 1
      fi
      echo "::warning::No signing key: this APK is for testing only and can't update an installed app."
      exit 0
    fi
    pass=${KEYSTORE_PASSWORD:-brewcurve} alias=${KEY_ALIAS:-brewcurve}
    file="$PWD/android/keystore/release.p12"
    mkdir -p android/keystore
    trap 'if [ $? -ne 0 ]; then rm -rf android/keystore android/keystore.properties; fi' EXIT
    umask 077
    # Pasted secrets may carry spaces and line breaks.
    if ! printf %s "$KEYSTORE_BASE64" | tr -d ' \t\r\n' | base64 -d > "$file" 2>/dev/null; then
      echo "::error::KEYSTORE_BASE64 is not complete Base64 text. Paste the whole line again."; exit 1
    fi
    if ! KSPASS=$pass keytool -exportcert -keystore "$file" -storepass:env KSPASS -alias "$alias" > "$file.der" 2>/dev/null; then
      echo "::error::The signing key can't be opened: KEYSTORE_BASE64, the password or the alias is wrong."; exit 1
    fi
    found=$(sha256sum < "$file.der" | cut -d' ' -f1)
    rm "$file.der"
    if [ "$found" != "$pin" ]; then
      echo "::error::This is another signing key ($found) than the one in android/signing-cert.sha256. Installed apps would refuse the update."; exit 1
    fi
    printf 'storeFile=%s\nstorePassword=%s\nkeyAlias=%s\nkeyPassword=%s\n' "$file" "$pass" "$alias" "${KEY_PASSWORD:-$pass}" > android/keystore.properties
    echo "Signing with the release key"
    ;;
  check)
    signer=$(command -v apksigner || ls -d "${ANDROID_HOME:-}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1)
    out=$("$signer" verify --print-certs "$2")
    # "Signer #1 certificate SHA-256 digest: …", since Build Tools 37 "V2 Signer: certificate SHA-256 digest: …"
    found=$(printf '%s\n' "$out" | sed -n 's/^.*[^a-z]certificate SHA-256 digest: *//p' | sort -u)
    if [ "$found" != "$pin" ]; then
      printf '%s\n' "$out"
      echo "::error::$2 is signed with ${found:-an unknown key}, not with the release key. Installed apps would refuse the update."; exit 1
    fi
    echo "$2 carries the release key"
    ;;
  *) echo "usage: $0 setup | check <apk>" >&2; exit 2 ;;
esac
