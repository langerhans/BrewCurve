#!/usr/bin/env bash
# Tests scripts/version-code.sh.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/version-code.sh"
fail=0
check() {
  local actual
  actual=$("$script" "$1")
  if [ "$actual" != "$2" ]; then echo "FAIL: $1: expected '$2', got '$actual'"; fail=1; fi
}
check 3.6.1 3006001
check 3.10.0 3010000
check 4.0.0 4000000
check 3.6.08 3006008
for bad in "" 3.6 3.6.1-web 3.1000.0; do
  if "$script" "$bad" >/dev/null 2>&1; then echo "FAIL: '$bad' must be refused"; fail=1; fi
done
[ "$fail" -eq 0 ] && echo "version-code: all tests passed"
exit $fail
