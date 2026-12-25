#!/bin/bash
# Usage: run.sh <name> <command...>  Runs one command in the capped build container, with a watchdog.
set -u
settings=$(python3 "$(dirname "$0")/../auto/config.py" shell) || exit 1
eval "$settings"      # B = folder of the builds, ROOMS = "MB that must stay free:path"
NAME=$1; shift
C=${CNAME:-brewcurve-build}; LOG=$B/logs/$NAME; OUT=${OUT:-$LOG.log}
MEM_MIN=${MEM_MIN:-1024}
exec 9>$B/.lock; flock -n 9 || { echo "another build is running"; exit 3; }
free_mb(){ df --output=avail -m "$1" | tail -1 | tr -d ' '; }
mem_mb(){ awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo; }
# Only services (with a restart policy): a one-off container of somebody else ends on its own
others(){ docker ps -q | xargs -r docker inspect -f '{{.HostConfig.RestartPolicy.Name}} {{.Name}}' 2>/dev/null | sed -nE '/^(no)? /!s/^[^ ]+ .//p' | sort; }
# Stopped on purpose (docker stop): it ended cleanly. A crash or lack of memory still counts
crashed(){ while read -r c; do [ -n "$c" ] || continue
    case "$(docker inspect -f '{{.State.Status}} {{.State.ExitCode}} {{.State.OOMKilled}}' "$c" 2>/dev/null)" in "exited 0 false"|"exited 143 false") ;; *) echo "$c" ;; esac; done; }
for r in "${ROOMS[@]}"; do [ "$(free_mb "${r#*:}")" -ge $((${r%%:*}+700)) ] || { echo "STOP: ${r#*:} too full"; exit 4; }; done
BASE=$(others)
( while sleep 4; do
    m=$(mem_mb); why=; free=
    for r in "${ROOMS[@]}"; do n=$(free_mb "${r#*:}"); free="$free ${r#*:}=$n"; [ "$n" -lt "${r%%:*}" ] && why="${r#*:} has only $n MB free"; done
    echo "$(date +%T)$free memavail=$m load=$(cut -d' ' -f1 /proc/loadavg)" >> $LOG.watch
    [ "$m" -lt $MEM_MIN ] && why="mem available $m MB"
    # Containers may be restarted on purpose: only one that stays away for a minute counts
    gone=$(comm -23 <(echo "$BASE") <(others) | crashed); [ -n "$gone" ] && missing=$((${missing:-0}+1)) || missing=0
    [ "$missing" -ge 15 ] && why="container gone: $gone"
    [ -n "$why" ] && { echo "ABORT: $why" | tee -a $LOG.watch; docker kill $C; }
  done ) 9>&- & W=$!
t0=$(date +%s)
docker run --rm --name $C --user 1000:1000 --read-only --cap-drop ALL --security-opt no-new-privileges \
  --memory ${MEM:-7g} --memory-swap ${MEM:-7g} --cpus 4 --cpu-shares 1024 --pids-limit 4096 ${SHM:+--shm-size $SHM} --log-opt max-size=10m \
  -v $B:/w -v $B/bin:/w/bin:ro -v $B/auto:/w/auto:ro -v $B/tmp:/tmp -v $B/${SRC:-src}:/w/src -w /w/src -e HOME=/w/home -e TMPDIR=/w/tmp -e GRADLE_USER_HOME=/w/gradle \
  -e ANDROID_HOME=/w/sdk -e ANDROID_USER_HOME=/w/home/.android -e KONAN_DATA_DIR=/w/home/.konan \
  -e JAVA_TOOL_OPTIONS="-Djava.io.tmpdir=/w/tmp -Duser.home=/w/home" \
  ${IMG:-eclipse-temurin:17-jdk} bash /w/bin/inner.sh "$@" >> $OUT 2>&1
rc=$?; kill $W 2>/dev/null
[ $rc -eq 0 ] || echo "##### $(date -u +%T) FAILED exit=$rc $NAME" >> $OUT
echo "$NAME rc=$rc wall=$(( $(date +%s)-t0 ))s $(grep -h '^PEAK' $OUT | tail -1)" | tee -a $B/logs/summary.txt
exit $rc
