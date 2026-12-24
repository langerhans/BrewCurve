#!/usr/bin/env bash
# Android's versionCode for a version: 3.6.1 -> 3006001. It goes up with the version, so the home server and GitHub's
# manual run (android.yml) agree without looking anything up. Android refuses an update with a lower versionCode.
# Usage: version-code.sh VERSION. Test: scripts/test-version-code.sh.
set -euo pipefail

if ! [[ "${1:-}" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]]; then
  echo "version-code: expected MAJOR.MINOR.PATCH, each below 1000, got '${1:-}'" >&2
  exit 1
fi
echo $((10#${BASH_REMATCH[1]} * 1000000 + 10#${BASH_REMATCH[2]} * 1000 + 10#${BASH_REMATCH[3]}))
