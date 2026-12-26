"""python3 -m unittest test_run   The watchdog of bin/run.sh: which missing container stops a build. No Docker needed."""
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

RUN = Path(__file__).resolve().parent.parent / "bin/run.sh"


class Watchdog(unittest.TestCase):
    def crashed(self, answer, code=0):
        """What crashed() says about container "x" when docker inspect answers this."""
        function = re.search(r"^crashed\(\)\{.*?^.*esac; done; \}$", RUN.read_text(encoding="utf-8"), re.M | re.S)[0]
        folder = self.enterContext(tempfile.TemporaryDirectory())
        docker = Path(folder) / "docker"
        docker.write_text(f"#!/bin/sh\necho '{answer}' {'>&2' if code else ''}\nexit {code}\n", encoding="utf-8")
        docker.chmod(0o700)
        env = {**os.environ, "PATH": f"{folder}:{os.environ['PATH']}"}
        return subprocess.run(["bash", "-c", f"{function}\necho x | crashed"], env=env, check=False, capture_output=True, text=True).stdout.strip()

    def test_ended_on_purpose(self):
        for answer, code in (("exited 0 false", 0), ("exited 143 false", 0), ("Error: No such object: x", 1), ("error: no such object: x", 1)):
            self.assertEqual(self.crashed(answer, code), "", answer)

    def test_crashed(self):
        for answer, code in (("exited 137 true", 0), ("exited 0 true", 0), ("exited 1 false", 0), ("restarting 1 false", 0),
                             ("Cannot connect to the Docker daemon", 1)):
            self.assertEqual(self.crashed(answer, code), "x", answer)


if __name__ == "__main__":
    unittest.main()
