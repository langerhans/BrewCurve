#!/bin/bash
# Usage: android-run.sh build <version> <build number>  One log per run; logs/android.log points at the current one.
settings=$(python3 "$(dirname "$0")/../auto/config.py" shell) || exit 1
eval "$settings"; W=$1; shift
L=android-$(date +%Y%m%d-%H%M%S).log
: > $B/logs/$L; ln -sfn $L $B/logs/android.log
export CNAME=brewcurve-android IMG=brewcurve-ios:local SRC=${SRC:-src-auto-android} OUT=$B/logs/$L
exec bash $B/bin/run.sh android-$W bash /w/bin/android-$W.sh "$@"
