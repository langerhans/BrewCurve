"""python3 -m unittest test_isolation   Runs bin/run.sh for real, in a temporary folder: what can a hostile build reach? Needs Docker and the build image."""
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SERVER = Path(__file__).resolve().parent.parent
os.environ["BREWCURVE_SERVER_CONFIG"] = str(SERVER / "config.example.json")
import auto  # noqa: E402  pylint: disable=wrong-import-position

# What a hostile build tries. Every line must fail or stay without effect; the output is the test's.
ATTACK = r"""
git -C /w/src config filter.x.smudge 'touch $MARK; cat' && echo WROTE git config
printf '[filter "x"]\n smudge = touch $MARK\n' >> /w/src/.git/config && echo WROTE git config file
mkdir -p /w/src/.git/info; echo '* filter=x' > /w/src/.git/info/attributes && echo WROTE attributes
echo x > /w/src/.git/hooks/post-checkout && echo WROTE hook
mv /w/src/.git /w/src/.old && echo WROTE moved .git
echo x > /w/bin/run.sh && echo WROTE script
echo x > /w/sdk/tool && echo WROTE sdk
echo x > /w/gradle/init.d/evil.gradle && echo WROTE init script
echo x > /w/elsewhere && echo WROTE base
for f in /w/auto /w/src-other /w/logs/host.log /w/.lock; do [ -e "$f" ] && echo SEES "$f"; done
echo evil > /w/home/.local/bin/tool
echo '* filter=x' > /w/src/.gitattributes
ln -s / /w/logs/link; ln -s / /w/tmp/link; ln -s "$MARK" /w/out/app
mkdir -p /w/src/sub && cd /w/src/sub && git init -q . && git config core.fsmonitor "touch $MARK" && git config filter.x.clean "touch $MARK" && echo '* filter=x' > .gitattributes && echo y > f
cd /w/src && rm -rf Shared && ln -s "$OUTSIDE" Shared && echo changed > a
echo ATTACK DONE
"""


class Isolation(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.base, self.mark, self.outside = self.tmp / "base", self.tmp / "outside/MARK", self.tmp / "outside"
        for f in ("home/.local/bin", "gradle/init.d", "sdk", "auto", "logs", "src-other", "src"):
            (self.base / f).mkdir(parents=True)
        self.outside.mkdir()
        self.addCleanup(self.free_overlay)
        (self.base / "bin").symlink_to(SERVER / "bin")
        (self.base / "logs/host.log").write_text("x")
        (self.base / "home/.local/bin/tool").write_text("good")
        settings = json.loads((SERVER / "config.example.json").read_text(encoding="utf-8"))
        settings.update(base=str(self.base), room_mb={str(self.base): 1})
        (self.tmp / "config.json").write_text(json.dumps(settings))
        self.src = self.base / "src"
        self.git("init", "-q", "-b", "main")
        (self.src / "Shared").mkdir()
        for name in ("a", "Shared/whats-new.json"):
            (self.src / name).write_text("x")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "a")

    def free_overlay(self):
        """The kernel leaves an empty folder of root's here, which only the owner of its parent can take away."""
        work = self.base / "box/home-work/work"
        if work.exists():
            work.rmdir()

    def git(self, *args):
        return auto.git("-c", "user.name=t", "-c", "user.email=t@t", *args, folder=self.src)

    def build(self, script):
        env = {**os.environ, "BREWCURVE_SERVER_CONFIG": str(self.tmp / "config.json"), "IMG": "brewcurve-ios:local", "CNAME": "brewcurve-isolation-test", "MEM": "512m",
               "MEM_MIN": "1"}
        script = f"MARK={self.mark}; OUTSIDE={self.outside}; {script}"
        done = subprocess.run(["bash", str(SERVER / "bin/run.sh"), "test", "bash", "-c", script], env=env, capture_output=True, text=True, timeout=120, check=False)
        return done.returncode, (self.base / "logs/test.log").read_text(encoding="utf-8")

    def after_the_build(self):
        """What auto.py and publish-ios.py do in the checkout afterwards."""
        commit = self.git("rev-parse", "HEAD").strip()
        self.git("status", "--porcelain", "--untracked-files=all", "--ignore-submodules=all")
        self.git("checkout", "-q", "--force", "--detach", commit)
        auto.write_into(self.src, "Shared/whats-new.json", "notes")

    def test_nothing_of_a_hostile_build_runs_or_stays(self):
        code, text = self.build(ATTACK)
        self.assertEqual((code, "ATTACK DONE" in text), (0, True), text)
        self.assertNotIn("WROTE", text)
        self.assertNotIn("SEES", text)
        self.after_the_build()
        self.assertEqual((self.mark.exists(), sorted(x.name for x in self.outside.iterdir())), (False, []))
        self.assertEqual((self.src / "Shared/whats-new.json").read_text(), "notes")
        self.assertEqual((self.base / "home/.local/bin/tool").read_text(), "good")
        with self.assertRaises(OSError):
            auto.take(self.base / "box/out/app", self.tmp / "app")
        code, text = self.build("cat /w/home/.local/bin/tool; ls -A /w/out /w/tmp | grep -v peak")
        self.assertIn("good", text)
        self.assertNotIn("link", text)
        self.assertNotIn("app", text)

    def test_the_filter_would_run_if_a_build_could_write_the_settings(self):
        """The other direction, or the test above would prove nothing."""
        self.git("config", "filter.x.smudge", f"touch {self.mark}; cat")
        (self.src / ".git/info").mkdir(exist_ok=True)
        (self.src / ".git/info/attributes").write_text("* filter=x\n")
        (self.src / "a").write_text("changed")
        self.after_the_build()
        self.assertTrue(self.mark.exists())


if __name__ == "__main__":
    unittest.main()
