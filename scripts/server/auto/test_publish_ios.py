"""python3 -m unittest test_publish_ios   (no network, no real token)"""
import base64, http.server, importlib.util, os, subprocess, tempfile, threading, unittest
from pathlib import Path
from unittest import mock
os.environ["BREWCURVE_SERVER_CONFIG"] = str(Path(__file__).resolve().parent.parent / "config.example.json")
spec = importlib.util.spec_from_file_location("publish_ios", Path(__file__).with_name("publish-ios.py"))
p = importlib.util.module_from_spec(spec); spec.loader.exec_module(p)
TOKEN = "test_" + "x" * 30


class Token(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory(); self.addCleanup(self.dir.cleanup); self.file = Path(self.dir.name) / "t"

    def test_missing(self):
        with self.assertRaisesRegex(p.Stop, "missing"): p.read_token(self.file)

    def test_readable_by_others(self):
        self.file.write_text(TOKEN); self.file.chmod(0o640)
        with self.assertRaisesRegex(p.Stop, "others can read") as e: p.read_token(self.file)
        self.assertNotIn(TOKEN, str(e.exception))

    def test_link_and_good_file(self):
        self.file.write_text(TOKEN + "\n"); self.file.chmod(0o600); self.assertEqual(p.read_token(self.file), TOKEN)
        link = self.file.with_name("l"); link.symlink_to(self.file)
        with self.assertRaises(p.Stop): p.read_token(link)


class Git(unittest.TestCase):
    def test_token_reaches_git_over_askpass_only(self):
        seen = []

        class Server(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                got = self.headers.get("Authorization"); seen.append(got)
                self.send_response(403 if got else 401); self.send_header("WWW-Authenticate", 'Basic realm="x"'); self.end_headers()

            def log_message(self, *a): pass
        server = http.server.HTTPServer(("127.0.0.1", 0), Server); threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close); self.addCleanup(server.shutdown)
        with tempfile.TemporaryDirectory() as d:
            env = p.environment(Path(d), "abc", TOKEN, "")
            out = subprocess.run(["git", "ls-remote", f"http://127.0.0.1:{server.server_port}/r.git"], env=env, capture_output=True, text=True)
        self.assertEqual(seen[-1], "Basic " + base64.b64encode(f"x-access-token:{TOKEN}".encode()).decode())
        self.assertNotIn(TOKEN, out.stdout + out.stderr)

    def test_release_script_sees_only_clone_ipa_and_token(self):
        """The commit's script prints what it can see. It gets the token, but not over the command line, and nothing else of the server."""
        with tempfile.TemporaryDirectory() as d:
            repo, ipa = Path(d) / "repo", Path(d) / "BrewCurve.ipa"; (repo / "scripts").mkdir(parents=True); ipa.write_text("ipa")
            (repo / "scripts/sidestore-publish.sh").write_text(
                'echo "args $*"; env | sort; [ "$GH_TOKEN" = "' + TOKEN + '" ] && echo TOKEN RIGHT; "$GIT_ASKPASS" Password; "$GIT_ASKPASS" Username; '
                'cut -d" " -f5 /proc/self/mountinfo | grep -v "^/\\(proc\\|sys\\|dev\\|etc\\)" | sort | sed "s/^/mount /"; ls -A /home | sed "s/^/home /"; echo x > /src/x || echo READ-ONLY')
            for rehearsal in (None, (Path(d) / "fake", Path(d) / "test.git")):
                for f in rehearsal or (): f.mkdir()
                with mock.patch("builtins.print") as out, mock.patch.object(p.subprocess, "run", wraps=subprocess.run) as calls:
                    p.sidestore_publish(repo, ipa, "3.6.1", 291, "abc", TOKEN, "https://github.com/x.git", rehearsal)
                seen, docker = out.call_args.args[0], calls.call_args.args[0]
                self.assertNotIn(TOKEN, seen); self.assertNotIn(TOKEN, " ".join(docker))
                for want in ("args release /ipa/BrewCurve.ipa 3.6.1 291", "TOKEN RIGHT", "x-access-token", "READ-ONLY", "GITHUB_SHA=abc"): self.assertIn(want, seen)
                own = ["/fake", "/test.git"] if rehearsal else ["/usr/local/bin/gh"]
                self.assertEqual([x[6:] for x in seen.splitlines() if x.startswith("mount ")], sorted(["/", "/askpass", "/ipa/BrewCurve.ipa", "/src", "/tmp", *own]))
                key = str(p.auto.SETTINGS["key_dir"]) if hasattr(p.auto, "SETTINGS") else str(Path.home() / ".config/brewcurve")
                for private in (key, str(Path.home())): self.assertNotIn(f"{private}:", " ".join(docker)); self.assertNotIn(private, seen)
                self.assertEqual(docker[docker.index("--network") + 1], "none" if rehearsal else "bridge")
            (repo / "scripts/sidestore-publish.sh").write_text("exit 7")
            with self.assertRaisesRegex(p.Stop, "exit code 7"): p.sidestore_publish(repo, ipa, "3.6.1", 291, "abc", TOKEN, "")

    def test_output_is_cleaned(self):
        env = {**os.environ, "GH_TOKEN": TOKEN}
        self.assertEqual(p.run(["sh", "-c", 'echo "a $GH_TOKEN b"'], env, "/"), "a *** b")


class Live(unittest.TestCase):
    def live(self, version, build):
        return {"sourceURL": p.RAW + "/source.json", "identifier": "com.brewlog.app.source", "apps": [{"versions": [
            {"version": version, "buildVersion": build, "downloadURL": f"https://github.com/{p.REPO}/releases/download/v1/BrewCurve.ipa"}]}]}

    def test_only_newer(self):
        p.check_live(self.live("3.5.0", "286"), "3.5.1", 287, False)
        p.check_live(self.live("3.5.0", "286"), "3.10.0", 287, False)
        for v, b in (("3.5.1", "286"), ("3.6.0", "286"), ("3.5.0", "287")):
            with self.assertRaisesRegex(p.Stop, "not newer"): p.check_live(self.live(v, b), "3.5.1", 287, False)

    def test_other_source(self):
        live = self.live("3.5.0", "286"); live["sourceURL"] = "https://example.org/source.json"
        with self.assertRaisesRegex(p.Stop, "another address"): p.check_live(live, "3.5.1", 287, False)


GOOD = """Test Case '-[A testB]' passed (0.1 seconds).
Test Suite 'All tests' passed at 2026-12-24 08:30:53.453.
\t Executed 343 tests, with 0 failures (0 unexpected) in 45.669 (48.139) seconds
** TEST EXECUTE SUCCEEDED **
"""


class UnitTests(unittest.TestCase):
    def test_all_passed(self):
        self.assertEqual(p.test_verdict(GOOD), 343)

    def test_one_failed_is_quoted(self):
        bad = GOOD.replace("** TEST", "/w/src/A.swift:7: error: -[A testB] : no\nTest Case '-[A testB]' failed (0.1 seconds).\n** TEST")
        with self.assertRaisesRegex(p.Stop, "A.swift:7: error: -.A testB. : no"): p.test_verdict(bad)

    def test_not_started_or_incomplete(self):
        for text in ("", "booting", GOOD.replace("Executed 343", "Executed 0"), GOOD.replace("** TEST EXECUTE SUCCEEDED **", ""),
                     GOOD.split("Test Suite")[0], "x86sim test: BrewCurveTests: install X failed: no answer in 120 s\n** TEST EXECUTE FAILED **"):
            with self.assertRaises(p.Stop): p.test_verdict(text)
        with self.assertRaises(p.Again): p.test_verdict(text)

    def test_simulator_that_never_started_the_app_gets_another_try(self):
        hang = "x86sim test: BrewCurveTests: the device did not answer (x86sim launch: CoreSimulatorBridge did not answer)\n** TEST EXECUTE FAILED **\n"
        with self.assertRaisesRegex(p.Again, "did not answer"): p.test_verdict(hang)
        started = "Test Case '-[A testB]' started.\n"
        for ran in (started, started + "Test Case '-[A testB]' passed (0.1 seconds).\n", started + "Test Case '-[A testB]' failed (0.1 seconds).\n"):
            with self.assertRaises(p.Stop) as e: p.test_verdict(ran + hang)
            self.assertNotIsInstance(e.exception, p.Again)

    def test_silent_test_process_gets_another_try_only_before_the_first_test(self):
        hang = "x86sim test: BrewCurveTests: the test process printed nothing in 300 s after its launch\n** TEST EXECUTE FAILED **\n"
        with self.assertRaisesRegex(p.Again, "printed nothing in 300 s"): p.test_verdict("Writing result bundle at path:\n" + hang + "Testing started\n")
        for ran in ("Test Suite 'All tests' started at x.\n", "Test Case '-[A testB]' started.\n", "Test Case '-[A testB]' failed (0.1 seconds).\n"):
            with self.assertRaises(p.Stop) as e: p.test_verdict(ran + hang)
            self.assertNotIsInstance(e.exception, p.Again)

    def test_pause_right_before_the_upload(self):
        from unittest import mock
        args = mock.Mock(automatic=True, dry_run=False)
        with tempfile.TemporaryDirectory() as d, mock.patch.multiple(p.auto, PAUSED=Path(d) / "P", PUBLISH_ON=Path(d) / "O"):
            with self.assertRaises(p.Paused): p.may_publish(args)
            p.auto.PUBLISH_ON.touch(); p.may_publish(args)
            p.auto.PAUSED.touch()
            with self.assertRaises(p.Paused): p.may_publish(args)

    def test_github_at_work(self):
        from unittest import mock
        run = {"id": 1, "run_number": 9, "event": "workflow_dispatch", "head_sha": "a", "status": "completed", "conclusion": "cancelled"}
        for change, stops in (({}, False), ({"status": "in_progress", "conclusion": None, "head_sha": "b"}, True), ({"conclusion": "success"}, True),
                              ({"conclusion": "success", "head_sha": "b"}, False)):
            with mock.patch.object(p, "github_runs", return_value=[{**run, **change}]):
                if stops:
                    with self.assertRaises(p.Stop): p.github_is_out("a")
                else: p.github_is_out("a")

    def test_nothing_goes_out_without_them(self):
        from unittest import mock
        names = "clone check_token public_source build_number github_is_out build_ipa check_ipa check_live publish read_token".split()
        with mock.patch.multiple(p, **{n: mock.DEFAULT for n in names}) as m, mock.patch.object(p.auto, "script"), \
                mock.patch.object(p, "unit_tests", side_effect=p.Stop("the unit tests failed")), mock.patch.object(p.sys, "argv", ["x", "abcdef1"]):
            m["build_number"].return_value = 291; m["clone"].return_value = "a" * 40
            with tempfile.TemporaryDirectory() as d, mock.patch.dict(p.auto.SETTINGS, work_dir=d), mock.patch.object(p.auto, "AUTO", Path(d)), \
                 self.assertRaisesRegex(p.Stop, "unit tests failed"): p.main()
            m["build_ipa"].assert_called_once(); m["publish"].assert_not_called()


if __name__ == "__main__":
    unittest.main()
