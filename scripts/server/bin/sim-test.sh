#!/bin/bash
# Usage: sim-test.sh <scheme> [xcodebuild arguments]   Boots the phone and runs one scheme's tests (built by sim-build.sh).
step(){ echo; echo "##### $(date -u +%T) $*"; }
S=$1; shift; DEV=device-a64-iphone-17; D=/w/home/.local/share/x86sim/var/$DEV; RES=/w/logs/sim-$S-$(date +%Y%m%d-%H%M%S)
export PATH=/w/home/.local/share/x86sim-dev/bin:/w/home/.local/bin:$PATH USER=builder LOGNAME=builder A64_DEVICE=$D
export X86SIM_NO_AUTO_AOT=1 X86SIM_AOT_AUTOUPDATE=0 X86SIM_APP_AOT=0 X86SIM_MIN_FREE_MEM=1536M X86SIM_MAX_LOAD=0 X86SIM_MAX_DEVICES=1
phone(){ x86sim --phone $DEV "$@"; }
mkdir -p "$RES"
# Always switched off properly: a phone cut off while it starts leaves a half-copied prefix behind
trap 'x86sim stop $DEV; cp /tmp/x86sim-1000/*/*.log "$RES"/ 2>/dev/null' EXIT
# x86Sim leaves this folder of its copy read-only and then can't renew it at the next start
chmod u+w /w/home/.cache/x86sim/a64prefix-iphone-17/private/var/mobile 2>/dev/null
step "phone"; t=$(date +%s); x86sim start $DEV --wait 120 || exit 20
# "wait home" once answered during the Apple logo: the home screen counts when it is colorful, twice in a row
colorful(){ python3 -c 'import json,sys; d=json.loads(sys.argv[1]); sys.exit(not(d["sat"]>3 and d["bright"]<0.5))' "$1" 2>/dev/null; }
good=0; for i in $(seq 40); do s=$(phone wait home 1500 | grep -o '{.*}' | tail -1); echo "$s"
  if colorful "$s"; then good=$((good+1)); else good=0; fi; [ $good -ge 2 ] && break; sleep 8; done
[ $good -ge 2 ]; rc=$?; echo "home screen rc=$rc after $(($(date +%s)-t)) s"
x86sim --phone $DEV screenshot "$RES/home.png" 2>&1 | tail -1
[ $rc -eq 0 ] || { x86sim device list; phone logs | tail -n 40; exit 21; }
step "tests $S"
xcodebuild test-without-building -project BrewCurve.xcodeproj -scheme "$S" -destination "name=iPhone 17" -derivedDataPath build/sim -resultBundlePath "$RES/result.xcresult" "$@"; rc=$?
step "tests rc=$rc, results in $RES"
exit $rc
