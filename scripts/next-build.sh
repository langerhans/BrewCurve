#!/usr/bin/env bash
# The iOS build number of the next release: one above the highest in the public AltStore source, and at least MIN.
# The home server and GitHub's manual run (ios.yml) both use it, so the number goes up whichever of them releases.
# Usage: next-build.sh [MIN]. Needs gh and $RELEASE_REPO. Test: scripts/test-next-build.sh ($SOURCE_JSON replaces
# the download).
set -euo pipefail

min=${1:-1}
if [ -z "${SOURCE_JSON+x}" ]; then
  # A repository without a source yet starts at MIN. Any other error stops here: a guessed number could be too low.
  if ! SOURCE_JSON=$(gh api -H "Accept: application/vnd.github.raw+json" \
    "repos/${RELEASE_REPO:?RELEASE_REPO not set}/contents/source.json?ref=sidestore" 2>&1); then
    case "$SOURCE_JSON" in
      *"HTTP 404"*) SOURCE_JSON="" ;;
      *) echo "$SOURCE_JSON" >&2; exit 1 ;;
    esac
  fi
fi

SOURCE="$SOURCE_JSON" python3 -c '
import json, os, sys
source = json.loads(os.environ["SOURCE"] or "{}")
builds = [int(v["buildVersion"]) for app in source.get("apps", []) for v in app.get("versions", [])]
print(max(int(sys.argv[1]), max(builds, default=0) + 1))
' "$min"
