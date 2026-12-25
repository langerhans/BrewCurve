#!/bin/bash
# Runs in the container: samples memory, then prints the peak (anon = without file cache).
p=/w/tmp/peak; echo 0 > $p
( m=0; while sleep 1; do a=$(awk '$1=="anon"{print int($2/1048576)}' /sys/fs/cgroup/memory.stat); [ "$a" -gt "$m" ] && { m=$a; echo $m > $p; }; done ) & s=$!
"$@"; rc=$?; kill $s
echo "PEAK anon=$(cat $p)MB total_with_cache=$(( $(cat /sys/fs/cgroup/memory.peak)/1048576 ))MB oom_kills=$(awk '$1=="oom_kill"{print $2}' /sys/fs/cgroup/memory.events)"
exit $rc
