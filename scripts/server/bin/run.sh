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
# Stopped on purpose (docker stop): it ended cleanly. Removed on purpose (docker compose down): it is not there any more, while a crashed
# service stays. A crash or lack of memory still counts
crashed(){ while read -r c; do [ -n "$c" ] || continue
    case "$(docker inspect -f '{{.State.Status}} {{.State.ExitCode}} {{.State.OOMKilled}}' "$c" 2>&1)" in
      "exited 0 false"|"exited 143 false"|*[Nn]"o such "*) ;; *) echo "$c" ;; esac; done; }
for r in "${ROOMS[@]}"; do [ "$(free_mb "${r#*:}")" -ge $((${r%%:*}+700)) ] || { echo "STOP: ${r#*:} too full"; exit 4; }; done
# The container sees no more than it needs. Writable are the working files of one checkout, the caches of Gradle and Kotlin and the
# folder box/. The checkout's .git is read-only, because git runs there outside the container afterwards. The tools in home/ are an
# overlay: a build may write there, but the next one starts from the originals again.
BOX=$B/box; checkout=$B/${SRC:-src}
[ -d "$checkout/.git" ] && [ ! -L "$checkout/.git" ] || { echo "$checkout is no checkout"; exit 1; }
# Overlay marks a deleted file with a device of root: chmod fails there, deleting it works
empty(){ [ ! -e "$1" ] || { chmod -R u+rwX "$1" 2>/dev/null; find "$1" -mindepth 1 -delete; }; mkdir -p "$1"; }
mkdir -p "$BOX/home-work" "$BOX/logs" "$B/gradle" "$B/home/.konan"
empty "$BOX/home-new"; empty "$BOX/out"; empty "$BOX/tmp"
MOUNTS=(-v "$B/bin:/w/bin:ro" -v "$checkout:/w/src" -v "$checkout/.git:/w/src/.git:ro" -v "$BOX/out:/w/out" -v "$BOX/logs:/w/logs" -v "$BOX/tmp:/w/tmp" -v "$BOX/tmp:/tmp"
        -v "$B/gradle:/w/gradle" -v "$B/home/.konan:/w/home/.konan"
        --mount "type=volume,dst=/w/home,volume-driver=local,volume-opt=type=overlay,volume-opt=device=overlay,\"volume-opt=o=lowerdir=$B/home,upperdir=$BOX/home-new,workdir=$BOX/home-work\"")
[ -d "$B/gradle/init.d" ] && MOUNTS+=(-v "$B/gradle/init.d:/w/gradle/init.d:ro")
for t in sdk x86sim simfix venv; do [ -d "$B/$t" ] && MOUNTS+=(-v "$B/$t:/w/$t:ro"); done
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
  "${MOUNTS[@]}" -w /w/src -e HOME=/w/home -e TMPDIR=/w/tmp -e GRADLE_USER_HOME=/w/gradle \
  -e ANDROID_HOME=/w/sdk -e ANDROID_USER_HOME=/w/home/.android -e KONAN_DATA_DIR=/w/home/.konan \
  -e JAVA_TOOL_OPTIONS="-Djava.io.tmpdir=/w/tmp -Duser.home=/w/home" \
  ${IMG:-eclipse-temurin:17-jdk} bash /w/bin/inner.sh "$@" >> $OUT 2>&1
rc=$?; kill $W 2>/dev/null
empty "$BOX/home-new"; empty "$BOX/tmp"
[ $rc -eq 0 ] || echo "##### $(date -u +%T) FAILED exit=$rc $NAME" >> $OUT
echo "$NAME rc=$rc wall=$(( $(date +%s)-t0 ))s $(grep -h '^PEAK' $OUT | tail -1)" | tee -a $B/logs/summary.txt
exit $rc
