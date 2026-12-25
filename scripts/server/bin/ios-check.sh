#!/bin/bash
# Prints what the IPA contains; fails when something essential is missing.
bad=0; ok(){ echo "OK   $*"; }; no(){ echo "MISSING $*"; bad=1; }
d=$(mktemp -d /w/tmp/ipa.XXXX); trap 'rm -rf "$d"' EXIT; unzip -q "$1" -d "$d" || exit 1
a=$d/Payload/BrewCurve.app; pv(){ python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb")).get(sys.argv[2]))' "$1" "$2"; }
OD=$(ls -d /w/home/.local/share/x86sim-dev/swift/usr/bin)/llvm-objdump
command -v "$OD" >/dev/null || OD=$(command -v llvm-objdump)
echo "Version $(pv $a/Info.plist CFBundleShortVersionString) ($(pv $a/Info.plist CFBundleVersion)), $(pv $a/Info.plist CFBundleIdentifier), SDK $(pv $a/Info.plist DTSDKName)"
feed=$(pv $a/Info.plist BrewCurveRecipeFeedURL); [[ $feed == https://* ]] && ok "recipe feed $feed" || no "recipe feed URL"
echo "     whats-new.json: $(tr -d "\n" < $a/whats-new.json | head -c 200)"
python3 -I -c 'import sys,zlib,struct
d=open(sys.argv[1],"rb").read(); i=8; z=b""
while i<len(d):
    n=struct.unpack_from(">I",d,i)[0]
    if d[i+4:i+8]==b"IDAT": z+=d[i+8:i+8+n]
    i+=n+12
sys.exit(len(set(zlib.decompress(z)))<32)' "$a/AppIcon60x60@2x.png" && ok "loose app icon drawn" || no "loose app icon (blank)"
w=$(ls -d $a/PlugIns/*.appex 2>/dev/null | head -1)
[ -n "$w" ] && ok "widget extension $(basename "$w")" || no "widget extension"
for b in "$a/$(pv $a/Info.plist CFBundleExecutable)" ${w:+"$w/$(pv "$w/Info.plist" CFBundleExecutable)"}; do
  n=$(basename "$b"); file -b "$b" | grep -q arm64 && ok "$n arm64" || no "$n arm64"
  m=$("$OD" --macho --private-headers "$b" 2>/dev/null | awk '/LC_BUILD_VERSION/{f=1} f&&/platform|minos|sdk/{printf "%s %s ",$1,$2}'); echo "     $n: $m"
  [[ $m == *"minos 17.0"* ]] && ok "$n minos 17.0" || no "$n minos 17.0"
  ldid -e "$b" | grep -q 'group\.' && ok "$n app group $(ldid -e "$b" | grep -o 'group\.[^<]*' | head -1)" || no "$n app group"
done
if [ -e $a/Frameworks/Shared.framework/Shared ]; then ok "Kotlin framework embedded"
elif strings -a "$a/BrewCurve" | grep -qi 'kotlin'; then ok "Kotlin framework linked statically"; else no "Kotlin framework"; fi
[ -n "$w" ] && { [ -d "$w/Metadata.appintents" ] && ok "Metadata.appintents: $(ls "$w/Metadata.appintents" | tr '\n' ' ')" || no "Metadata.appintents"; }
[ -s $a/Assets.car ] && ok "Assets.car $(stat -c %s $a/Assets.car) bytes" || no "Assets.car"
l=$(cd $a && ls -d *.lproj 2>/dev/null | tr '\n' ' '); src=$(find BrewCurve ActivityShared Shared \( -name '*.lproj' -o -name '*.xcstrings' \) 2>/dev/null | head -1)
if [ -d Shared/lang ]; then
  for f in Shared/lang/*.json; do n=$(basename "$f"); c=$(find "$a" -name "$n" | wc -l)
    [ "$c" -gt 0 ] && find "$a" -name "$n" -exec cmp -s "$f" {} \; -print | grep -c . | grep -qx "$c" && ok "language $n in $c places" || no "language $n"; done
elif [ -n "$l" ]; then ok "localizations: $l"; elif [ -z "$src" ]; then ok "English only (the source has no translations)"; else no "localizations"; fi
echo "Size $(stat -c %s "$1") bytes, SHA-256 $(sha256sum "$1" | cut -d' ' -f1)"
(cd $a && du -a . | sort -rn | head -12)
exit $bad
