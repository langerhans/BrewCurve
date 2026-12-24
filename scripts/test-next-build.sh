#!/usr/bin/env bash
# Tests scripts/next-build.sh with fixed AltStore sources.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/next-build.sh"
fail=0
check() {
  local name=$1 source=$2 min=$3 expected=$4 actual
  actual=$(SOURCE_JSON="$source" "$script" "$min")
  if [ "$actual" != "$expected" ]; then echo "FAIL: $name: expected '$expected', got '$actual'"; fail=1; fi
}
source='{"apps":[{"versions":[{"buildVersion":"290"},{"buildVersion":"99"}]}]}'
check "one above the highest" "$source" 1 291
check "the minimum wins when higher" "$source" 300 300
check "a lower minimum doesn't count" "$source" 288 291
check "no source yet" "" 5 5
if SOURCE_JSON="not json" "$script" 1 >/dev/null 2>&1; then echo "FAIL: a broken source must stop the release"; fail=1; fi
[ "$fail" -eq 0 ] && echo "next-build: all tests passed"
exit $fail
