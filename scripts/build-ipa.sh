#!/bin/bash
# Builds an unsigned build/BrewCurve.ipa for sideloading with SideStore / AltStore.
# Needs Xcode and XcodeGen, but no Apple ID. Run from anywhere: ./scripts/build-ipa.sh
# Extra arguments go to xcodebuild, e.g. MARKETING_VERSION=1.0.5 (used by GitHub Actions).
# Also runs on Linux with x86Sim's xcodebuild on the PATH.
set -euo pipefail

cd "$(dirname "$0")/.."

# One value from a plist (XML or binary), the first one of a list. A missing key prints nothing.
# Python instead of PlistBuddy, which exists only on a Mac.
plist_value() {
  python3 -c '
import plistlib, sys
with open(sys.argv[1], "rb") as file:
    value = plistlib.load(file).get(sys.argv[2])
if isinstance(value, list):
    value = value[0] if value else None
if value is not None:
    print(value)' "$1" "$2"
}

# Use the full Xcode even when xcode-select points at the Command Line Tools.
if [ "$(uname)" = Darwin ] && ! xcodebuild -version >/dev/null 2>&1; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

xcodegen generate

xcodebuild build \
  -project BrewCurve.xcodeproj \
  -scheme BrewCurve \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  -quiet \
  "$@"

rm -rf build/Payload build/BrewCurve.ipa
mkdir -p build/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/BrewCurve.app build/Payload/

# The build is unsigned, so the App Group entitlement (widgets) isn't in the binaries yet. ldid writes it in;
# SideStore keeps it when signing, registers the group for your team and updates ALTAppGroups in Info.plist.
app=build/Payload/BrewCurve.app
if command -v ldid >/dev/null 2>&1; then
  group=$(plist_value "$app/Info.plist" ALTAppGroups)
  if [ -n "$group" ]; then
    ent=$(mktemp)
    cat > "$ent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.application-groups</key><array><string>$group</string></array>
</dict></plist>
PLIST
    for appex in "$app"/PlugIns/*.appex; do
      [ -d "$appex" ] && ldid -S"$ent" "$appex/$(plist_value "$appex/Info.plist" CFBundleExecutable)"
    done
    ldid -S"$ent" "$app/$(plist_value "$app/Info.plist" CFBundleExecutable)"
    rm -f "$ent"
    echo "Added App Group entitlement $group"
  fi
else
  echo "warning: ldid not found, widgets will show no data (on a Mac: brew install ldid)"
fi
(cd build && zip -qry BrewCurve.ipa Payload)

echo "Built $(pwd)/build/BrewCurve.ipa"
if [ -z "${CI:-}" ] && [ "$(uname)" = Darwin ]; then open -R build/BrewCurve.ipa; fi
