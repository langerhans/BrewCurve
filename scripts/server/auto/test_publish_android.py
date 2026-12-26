"""python3 -m unittest test_publish_android   (made-up keys only; starts small containers without network)"""
import importlib.util, os, subprocess, tempfile, unittest, zipfile
from pathlib import Path
from unittest import mock


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), Path(__file__).with_name(name + ".py"))
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    return module


os.environ["BREWCURVE_SERVER_CONFIG"] = str(Path(__file__).resolve().parent.parent / "config.example.json")
p = load("publish-android")


class Small(unittest.TestCase):
    def test_results(self):
        self.assertEqual(p.test_result("x\nOK   unit tests: 480 tests, 0 failures, 0 errors, 2 skipped\n"), 480)
        for t in ("", "OK   unit tests: 480 tests, 1 failures, 0 errors, 0 skipped", "OK   unit tests: 0 tests, 0 failures, 0 errors, 0 skipped"):
            with self.assertRaises(p.Stop): p.test_result(t)

    def test_only_newer(self):
        out = [{"tag_name": "v3.6.0", "assets": [{"name": "BrewCurve.ipa"}]}, {"tag_name": "v3.5.0", "assets": [{"name": "BrewCurve-3.5.0.apk"}]}]
        for r, c in zip(out, ("aaa", "bbb")): r.update(body=f"x <!-- commit: {c} -->", target_commitish="sidestore")
        public = {"package": "p", "certificate": "c", "min_sdk": 26, "version": "3.5.0", "code": 218}
        new = {**public, "version": "3.6.0", "code": 3006000}
        p.check_public(new, public, "aaa", out, False)        # iOS made this release first
        for change in ({"version": "3.5.0"}, {"version": "3.4.9"}, {"code": 218}, {"min_sdk": 28}, {"certificate": "d"}, {"package": "q"}):
            with self.assertRaises(p.Stop, msg=change): p.check_public({**new, **change}, public, "aaa", out, False)
        with self.assertRaisesRegex(p.Stop, "another commit"): p.check_public(new, public, "bbb", out, False)


    def test_release_build_only_where_the_commit_has_its_script(self):
        with tempfile.TemporaryDirectory() as d:
            repo = Path(d); p.check_kind({"debuggable": True}, repo)
            (repo / "scripts").mkdir(); (repo / p.RELEASE_BUILD).touch()
            p.check_kind({"debuggable": False}, repo)
            with self.assertRaisesRegex(p.Stop, "debuggable"): p.check_kind({"debuggable": True}, repo)


class BuildScript(unittest.TestCase):
    """android-build.sh with stand-ins for Gradle and the SDK's programs."""
    def build(self, script=None, debuggable=False):
        with tempfile.TemporaryDirectory() as d:
            w = Path(d); src = w / "src"; tools = w / "sdk/build-tools/36.0.0"
            for f in (src / "android/app/build/test-results/testDebugUnitTest", src / "android/app/build/outputs/apk/debug", src / "scripts", src / "build", tools, w / "tmp", w / "out"): f.mkdir(parents=True)
            (src / "android/app/build/test-results/testDebugUnitTest/a.xml").write_text('<t tests="3" failures="0" errors="0" skipped="0"/>')
            (src / "build/old.apk").write_text("old")
            (src / "android/gradlew").write_text('#!/bin/sh\necho "gradle $3"\n[ "$3" != assembleDebug ] || cp "$W/debug.apk" android/app/build/outputs/apk/debug/app-debug.apk\n')
            for name in ("debug", "release"):
                with zipfile.ZipFile(w / f"{name}.apk", "w") as z: z.writestr("assets/whats-new.json", '{"version": "3.8.0"}'); z.writestr("kind", name)
            flag = "echo application-debuggable" if debuggable else ":"
            (tools / "aapt2").write_text(f"#!/bin/sh\necho \"package: name='com.brewlog.app' versionCode='3008000' versionName='3.8.0'\"\n{flag}\n")
            (tools / "apksigner").write_text("#!/bin/sh\necho certificate DN: test\n")
            (tools / "pkill").write_text('#!/bin/sh\necho "pkill $*"\n')      # the real one would find a build that is running right now
            for f in (src / "android/gradlew", tools / "aapt2", tools / "apksigner", tools / "pkill"): f.chmod(0o755)
            if script: (src / p.RELEASE_BUILD).write_text(script)
            text = (Path(__file__).resolve().parent.parent / "bin/android-build.sh").read_text().replace("/w/", f"{w}/")
            done = subprocess.run(["bash", "-c", text, "x", "3.8.0", "3008000"], cwd=src, env={"PATH": f"{tools}:/usr/bin:/bin", "W": d}, capture_output=True, text=True, check=False)
            made = w / "out/BrewCurve-3.8.0-3008000-linux.apk"
            return done.returncode, done.stdout, zipfile.ZipFile(made).read("kind").decode() if made.exists() else None

    def test_without_the_script_debug_as_before(self):
        code, out, kind = self.build(debuggable=True)
        self.assertEqual((code, kind, "gradle assembleDebug" in out), (0, "debug", True), out)

    def test_with_the_script_its_apk(self):
        code, out, kind = self.build('cp "$W/release.apk" build/app-release.apk')
        self.assertEqual((code, kind, "assembleDebug" in out), (0, "release", False), out)
        self.assertIn("pkill -f KotlinCompileDaemon", out)      # the tests' processes are gone before R8 starts

    def test_release_build_problems_give_no_apk(self):
        good = 'cp "$W/release.apk" build/a.apk'
        for script, debuggable in (("exit 3", False), ("true", False), (good + "; cp build/a.apk build/b.apk", False), (good, True)):
            code, out, kind = self.build(script, debuggable)
            self.assertEqual((bool(code), kind), (True, None), out)


class Upload(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory(); self.addCleanup(d.cleanup); self.dir = Path(d.name)

    def test_public_apk_is_the_newest_that_exists(self):
        def rel(tag, *names, draft=False): return {"tag_name": tag, "draft": draft, "assets": [{"name": n, "state": "uploaded", "size": 3, "browser_download_url": "u" + tag} for n in names]}
        rs = [rel("v3.10.0", "BrewCurve.ipa"), rel("v3.7.0", "a.apk", "b.ipa"), rel("v3.9.0", "a.apk"), rel("v4.0.0", "a.apk", draft=True)]
        self.assertEqual(p.newest_apk(rs)[0], "3.9.0")
        with self.assertRaisesRegex(p.Stop, "no release"): p.newest_apk(rs[:1])
        with mock.patch.object(p.ios, "get", side_effect=OSError("404")), self.assertRaisesRegex(p.Again, "can't be downloaded"): p.public_apk(rs, self.dir)
        with mock.patch.object(p.ios, "get", return_value=b"xx"), self.assertRaisesRegex(p.Again, "complete"): p.public_apk(rs, self.dir)

    def test_release_of_ios_is_shared(self):
        for exists, calls in ((0, ["view", "upload"]), (1, ["view", "create", "upload"])):
            log = self.dir / f"calls{exists}"; gh = self.dir / "gh"
            gh.write_text(f'#!/bin/sh\necho "$2" >> {log}\n[ "$2" != view ] || exit {exists}\n'); gh.chmod(0o755)
            (self.dir / "scripts").mkdir(exist_ok=True); notes = self.dir / "scripts/release-notes.sh"; notes.write_text("#!/bin/sh\necho notes\n"); notes.chmod(0o755)
            env = p.ios.environment(self.dir, "c", "t0ken", ""); env["PATH"] = f"{self.dir}:{env['PATH']}"
            # subprocess looks the program up in our PATH, so give both the same
            with mock.patch.dict("os.environ", PATH=env["PATH"]), mock.patch("builtins.print"): p.release(env, self.dir, "c", "3.6.1", Path("x.apk"))
            self.assertEqual(log.read_text().split(), calls)

    def test_release_notes_get_no_token_and_no_key(self):
        """The commit's script prints what it can see; the token is only in the environment of gh."""
        (self.dir / "scripts").mkdir()
        (self.dir / "scripts/release-notes.sh").write_text('env; grep " / \\| /src\\|/home" /proc/self/mountinfo | cut -d" " -f4,5; ls /home; cat /sys/class/net/*/address; echo x > /src/x || echo read-only')
        with mock.patch.object(p.ios, "run") as run, mock.patch.object(p.subprocess, "run", wraps=subprocess.run) as calls, mock.patch("builtins.print") as out, \
             mock.patch.dict("os.environ", GH_TOKEN="t0ken-in-the-environment"):
            env = {"PATH": f"{self.dir}:/usr/bin:/bin", "GH_TOKEN": "t0ken"}
            (self.dir / "gh").write_text("#!/bin/sh\nexit 0\n"); (self.dir / "gh").chmod(0o755)
            with mock.patch.dict("os.environ", PATH=f"{self.dir}:/usr/bin:/bin"): p.release(env, self.dir, "c", "3.6.1", Path("x.apk"))
        seen = out.call_args_list[0].args[0]
        self.assertIn("HOME=/tmp", seen); self.assertIn("read-only", seen)
        self.assertNotIn("t0ken", seen)
        for private in (str(p.KEY), str(p.KEY.parent), str(Path.home())): self.assertNotIn(private, seen)
        docker = next(c.args[0] for c in calls.call_args_list if c.args[0][0] == "docker")
        self.assertEqual([docker[i + 1] for i, x in enumerate(docker) if x == "-v"], [f"{self.dir}:/src:ro"])
        self.assertEqual(docker[docker.index("--network") + 1], "none"); run.assert_called_once()


class Key(unittest.TestCase):
    def test_only_for_this_user(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertIsNone(p.key_folder(Path(d)))
            key = p.throwaway_key(Path(d) / "key")
            for f in key.iterdir(): f.chmod(0o600)
            self.assertEqual(p.key_folder(key), key)
            (key / "storepass").chmod(0o640)
            with self.assertRaisesRegex(p.Stop, "this user alone"): p.key_folder(key)


if __name__ == "__main__":
    unittest.main()
