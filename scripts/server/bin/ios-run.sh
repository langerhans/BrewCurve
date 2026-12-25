#!/bin/bash
# Usage: ios-run.sh setup|build [xcodebuild arguments]  One log per run; logs/ios.log points at the current one.
settings=$(python3 "$(dirname "$0")/../auto/config.py" shell) || exit 1
eval "$settings"; W=$1; shift
L=ios-$(date +%Y%m%d-%H%M%S).log
if [ -f $B/logs/ios.log ] && [ ! -L $B/logs/ios.log ]; then mv $B/logs/ios.log "$B/logs/ios-$(date -r $B/logs/ios.log +%Y%m%d-%H%M%S).log"; fi
: > $B/logs/$L; ln -sfn $L $B/logs/ios.log
export CNAME=brewcurve-ios IMG=brewcurve-ios:local SRC=${SRC:-src-ios} OUT=$B/logs/$L
exec bash $B/bin/run.sh ios-$W bash /w/bin/ios-$W.sh "$@"
