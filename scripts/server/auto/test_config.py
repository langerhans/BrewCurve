"""python3 -m unittest test_config   (temporary folders only)"""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

import config

EXAMPLE = Path(__file__).resolve().parent.parent / "config.example.json"


class Config(unittest.TestCase):
    def load(self, **changes):
        values = {**json.loads(EXAMPLE.read_text(encoding="utf-8")), **changes}
        with tempfile.TemporaryDirectory() as d:
            file = Path(d) / "c.json"
            file.write_text(json.dumps({k: v for k, v in values.items() if v is not None}), encoding="utf-8")
            return config.load(file)

    def test_example_is_complete(self):
        self.assertEqual(set(self.load()), set(config.KEYS))

    def test_problems_end_the_program(self):
        for changes, message in (({"base": None}, "base"), ({"quiet_hours": "x"}, "quiet_hours"), ({"tokn": "x"}, "tokn"),
                                 ({"token_file": "/data/brewcurve-build/t"}, "containers see"), ({"key_dir": "/data/x/../brewcurve-build/k"}, "containers see")):
            with self.assertRaisesRegex(SystemExit, message):
                self.load(**changes)
        with self.assertRaisesRegex(SystemExit, "no settings"):
            config.load("/does/not/exist")

    def test_shell_values_are_quoted(self):
        text = config.shell(self.load(base="/a b/$(x)", room_mb={"/c d": 5, "/e": 6}))
        out = subprocess.run(["bash", "-c", text + '; printf "%s\\n" "$B" "${ROOMS[@]}"'], check=True, capture_output=True, text=True).stdout
        self.assertEqual(out.splitlines(), ["/a b/$(x)", "5:/c d", "6:/e"])


if __name__ == "__main__":
    unittest.main()
