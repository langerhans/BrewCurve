#!/usr/bin/env python3
"""What differs from server to server, read from a JSON file that is not in the repository (see config.example.json and README.md).

  config.py shell   the values bin/run.sh needs, as shell assignments
"""
import json
import os
import shlex
import sys
from pathlib import Path

KEYS = {"base": str, "room_mb": dict, "min_free_gb": (int, float), "quiet_hours": list, "wait_for_scripts": list, "wait_for_video": bool, "notify": list,
        "checkouts": dict, "work_dir": str, "token_file": str, "key_dir": str, "signing_tools": str}


def load(file=None):
    """All keys must be there: a value that was forgotten must not turn into a guess."""
    file = file or os.environ.get("BREWCURVE_SERVER_CONFIG") or Path.home() / ".config/brewcurve-server.json"
    try:
        values = json.loads(Path(file).read_text(encoding="utf-8"))
    except OSError as e:
        sys.exit(f"no settings: {e}")
    except ValueError as e:
        sys.exit(f"{file} is not valid JSON: {e}")
    wrong = [k for k, kind in KEYS.items() if not isinstance(values.get(k), kind)] + [k for k in values if k not in KEYS]
    if wrong:
        sys.exit(f"{file}: missing, unknown or of the wrong type: {', '.join(wrong)}")
    base = Path(values["base"]).resolve()
    for key in ("token_file", "key_dir", "signing_tools", "work_dir"):      # the build containers see all of base
        if Path(values[key]).resolve().is_relative_to(base):
            sys.exit(f"{file}: {key} must not lie in {base}, the build containers see that folder")
    return values


def shell(values):
    rooms = " ".join(shlex.quote(f"{int(mb)}:{path}") for path, mb in values["room_mb"].items())
    return f"B={shlex.quote(values['base'])}; ROOMS=({rooms})"


if __name__ == "__main__":
    if sys.argv[1:] != ["shell"]:
        sys.exit(__doc__)
    print(shell(load()))
