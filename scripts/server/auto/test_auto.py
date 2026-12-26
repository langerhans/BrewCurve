"""python3 -m unittest test_auto  (in this folder). Uses temporary folders only, starts no container."""
import datetime as dt
import fcntl
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

os.environ["BREWCURVE_SERVER_CONFIG"] = str(Path(__file__).resolve().parent.parent / "config.example.json")
import auto  # noqa: E402  pylint: disable=wrong-import-position


class Auto(unittest.TestCase):
    def setUp(self):
        self.moving, self.tell = auto.moving, auto.tell
        self.tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.work, self.said = self.tmp / "work", []
        for name, value in {"AUTO": self.tmp, "BASE": self.tmp, "GIT": self.work, "STATE": self.tmp / "state.json", "PAUSED": self.tmp / "PAUSED",
                            "PUBLISH_ON": self.tmp / "PUBLISH_ON", "UPLOADING": self.tmp / "UPLOADING", "PUBLISH_ANDROID_ON": self.tmp / "PUBLISH_ANDROID_ON",
                            "RESULTS": self.tmp / "results", "OUT": self.tmp / "out", "tell": self.said.append, "log": lambda text: None,
                            "transcoding": lambda: False, "moving": lambda: False, "prepare": lambda job: "3.4.0", "MIN_FREE_GB": 0, "ANDROID_MEMORY_MB": 0, "QUIET": []}.items():
            self.enterContext(mock.patch.object(auto, name, value))
        self.work.mkdir()
        self.git("init", "-q", "-b", "main")
        self.first = self.commit("start")

    def git(self, *args):
        return subprocess.run(["git", "-C", str(self.work), "-c", "user.name=t", "-c", "user.email=t@t", *args], check=True, capture_output=True, text=True).stdout.strip()

    def write(self, name, text="x"):
        (self.work / name).parent.mkdir(parents=True, exist_ok=True)
        (self.work / name).write_text(text)

    def commit(self, message, *files):
        for f in files:
            self.write(f, message)
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", message)
        return self.git("rev-parse", "HEAD")

    def rounds(self, results, state):
        """Runs one round with a fake build; results = [(code, aborted), …]"""
        auto.write_json(auto.STATE, state)
        with mock.patch.object(auto, "fetch", lambda: self.git("rev-parse", "main")), \
             mock.patch.object(auto, "run_build", side_effect=[(c, a, self.tmp / "no.log") for c, a in results]) as build:
            auto.round_()
        return build.call_args_list, json.loads(auto.STATE.read_text())

    def release_round(self, codes, state=None, builds=2, during=None):
        """A round with releases on; codes = what publish-ios.py returns. Gives back the commits it was called with."""
        called = []

        def release(commit, name):
            called.append(commit if name == "ios" else (name, commit))
            if during:
                during()
            return codes[len(called) - 1], "PUBLISHED: BrewCurve 3.6.1 (291), x" if not codes[len(called) - 1] else "x\nSTOPPED: because"
        with mock.patch.object(auto, "run_release", release):
            _, state = self.rounds([(0, "")] * builds, state or {"seen": self.first})
        return called, state

    def test_releases_in_order_and_once(self):
        auto.PUBLISH_ON.touch()
        a, b = self.commit("a", "BrewCurve/a"), self.commit("b", "Shared/b")
        called, state = self.release_round([0, 0], builds=3)
        self.assertEqual((called, state["released"], state["releases"]), ([a, b], [a, b], []))
        self.assertEqual(self.said, ["✅ BrewCurve 3.6.1 (291) is out in AltStore"] * 2)
        self.assertEqual(self.release_round([], state, 0)[0], [])
        self.assertEqual(self.release_round([], {**state, "seen": self.first}, 3)[0], [])

    def test_no_release_when_off_or_nothing_for_the_app(self):
        a = self.commit("a", "BrewCurve/a")
        called, state = self.release_round([], builds=1)
        self.assertEqual((called, state["releases"]), ([], []))
        with mock.patch.object(auto, "fetch", lambda: self.git("rev-parse", "main")), mock.patch("builtins.print"):
            b = self.commit("b", "BrewCurve/b")
            auto.publish_on()               # b was merged before: built, not released
        for i, f in enumerate((".github/workflows/ios.yml", "docs/a.md", "BrewCurveTests/A.swift", "BrewCurveUITests/A.swift", "scripts/next-build.sh", "README.md", "web/a")):
            self.commit(f"x{i}", f)
        called, state = self.release_round([], json.loads(auto.STATE.read_text()), builds=5)
        self.assertEqual((called, state["releases"], state["queue"], len({a, b})), ([], [], [], 2))

    def test_failed_build_is_no_release(self):
        auto.PUBLISH_ON.touch()
        a = self.commit("a", "BrewCurve/a")
        with mock.patch.object(auto, "run_release") as release:
            _, state = self.rounds([(65, "")], {"seen": self.first})
        release.assert_not_called()
        self.assertIn(a[:7], state["release_error"])

    def test_release_fails_then_next_one_goes(self):
        auto.PUBLISH_ON.touch()
        a, b = self.commit("a", "BrewCurve/a"), self.commit("b", "BrewCurve/b")
        called, state = self.release_round([1, 0])
        self.assertEqual((called, state["released"], state["release_error"]), ([a, b], [b], None))
        self.assertIn("because", self.said[0])

    def test_one_more_try_only_for_time_and_room(self):
        auto.PUBLISH_ON.touch()
        a = self.commit("a", "BrewCurve/a")
        called, state = self.release_round([auto.AGAIN], builds=1)
        self.assertEqual((called, len(state["releases"]), self.said), ([a], 1, []))
        called, state = self.release_round([auto.AGAIN], state, 0)
        self.assertEqual((called, state["releases"], len(self.said)), ([a], [], 1))

    def test_unfinished_upload_halts(self):
        auto.PUBLISH_ON.touch()
        a, b = self.commit("a", "BrewCurve/a"), self.commit("b", "BrewCurve/b")
        called, state = self.release_round([auto.AGAIN], during=auto.UPLOADING.touch)
        self.assertEqual((called, [r["commit"] for r in state["releases"]], state["released"]), ([a], [b], [a]))
        self.assertIn("halted", state["release_error"])
        self.assertEqual(self.release_round([], state, 0)[0], [])

    def test_crash_during_upload_halts(self):
        auto.PUBLISH_ON.touch()
        auto.UPLOADING.touch()
        called, state = self.release_round([], {"seen": self.first, "releases": [{"commit": "a" * 40, "attempts": 1}]}, 0)
        self.assertEqual((called, state["releases"], len(self.said)), ([], [], 1))

    def test_pause_holds_the_release(self):
        auto.PUBLISH_ON.touch()
        a = self.commit("a", "BrewCurve/a")
        called, state = self.release_round([auto.NOT_NOW], builds=1, during=auto.PAUSED.touch)
        self.assertEqual((called, state["releases"]), ([a], [{"commit": a, "platform": "ios", "attempts": 0}]))
        self.assertEqual(self.release_round([], state, 0)[0], [])
        auto.PAUSED.unlink()
        self.assertEqual(self.release_round([0], state, 0)[0], [a])

    def wait_rounds(self, state, *steps):
        """One round per (minute, reason to wait); None = nothing in the way."""
        for minute, why in steps:
            with mock.patch.object(auto.time, "time", lambda m=minute: 1e9 + m * 60), mock.patch.object(auto, "reason_to_wait", lambda w=why: w), \
                 mock.patch.object(auto, "run_release", lambda *_: (0, "PUBLISHED: BrewCurve 3.6.1 (291), x")):
                _, state = self.rounds([] if why else [(0, "")] * 2, state)
        return state

    def test_long_wait_is_told_once_per_cause(self):
        auto.PUBLISH_ON.touch()
        self.commit("a", "BrewCurve/a")
        disk = "less than 20 GB free for builds, {} GB are missing"
        state = self.wait_rounds({"seen": self.first}, (0, disk.format(1.5)), (29, disk.format(1.1)))
        self.assertEqual(self.said, [])
        state = self.wait_rounds(state, (31, disk.format(1.2)), (90, disk.format(0.3)))
        self.assertEqual((len(self.said), "1.2 GB are missing" in self.said[0]), (1, True))
        state = self.wait_rounds(state, (91, "a video is being transcoded"), (100, disk.format(2)), (140, disk.format(2)))
        self.assertEqual(len(self.said), 1)
        state = self.wait_rounds(state, (141, None))
        self.assertEqual((self.said[1:], state["waiting"]), (["▶️ BrewCurve: the waiting release goes on", "✅ BrewCurve 3.6.1 (291) is out in AltStore"], None))

    def test_no_message_for_night_pause_and_plain_builds(self):
        auto.PUBLISH_ON.touch()
        self.commit("a", "BrewCurve/a")
        state = self.wait_rounds({"seen": self.first}, (0, "x"), (20, auto.NIGHT), (200, auto.NIGHT), (201, "x"), (220, "x"), (221, auto.PAUSE), (400, auto.PAUSE), (401, None))
        self.assertEqual((self.said, state["waiting"]), (["✅ BrewCurve 3.6.1 (291) is out in AltStore"], None))
        self.commit("t", "BrewCurveTests/a")
        self.wait_rounds(state, (500, "x"), (600, "x"))
        self.assertEqual(len(self.said), 1)

    def test_wait_inside_a_build_does_not_flap(self):
        auto.PUBLISH_ON.touch()
        self.commit("a", "BrewCurve/a")
        state = {"seen": self.first}
        for minute in (0, 31, 40, 50):
            with mock.patch.object(auto.time, "time", lambda m=minute: 1e9 + m * 60):
                _, state = self.rounds([(auto.NO_ROOM, "")], state)
        self.assertEqual(len(self.said), 1)

    def test_android_needs_its_own_switch(self):
        auto.PUBLISH_ON.touch()
        a = self.commit("a", "Shared/a")
        called, state = self.release_round([0])
        self.assertEqual((called, state["released"], state["releases"]), ([a], [a], []))
        with mock.patch.object(auto, "fetch", lambda: self.git("rev-parse", "main")), mock.patch("builtins.print"):
            auto.publish_on("android")
        b, c = self.commit("b", "Shared/b"), self.commit("c", "android/app/c.kt")
        self.commit("apk [skip ci]", "BrewCurve.apk")
        self.commit("t", "android/app/src/test/T.kt")
        called, state = self.release_round([0, 0, 0], json.loads(auto.STATE.read_text()), builds=4)
        self.assertEqual(called, [("android", b), b, ("android", c)])           # merge by merge, one platform after the other
        self.assertEqual(self.said[-1], "✅ BrewCurve 3.6.1 (291) is out for Android")

    def test_nothing_overtakes_a_second_try(self):
        auto.PUBLISH_ON.touch()
        auto.PUBLISH_ANDROID_ON.touch()
        a, b = self.commit("a", "Shared/a"), self.commit("b", "android/app/b.kt")
        called, state = self.release_round([0, auto.AGAIN])
        self.assertEqual(called, [("android", a), a])
        called, state = self.release_round([0, 0], state, 1)
        self.assertEqual((called, state["releases"]), ([a, ("android", b)], []))

    def test_switching_android_off_does_not_block_ios(self):
        auto.PUBLISH_ON.touch()
        waiting = [{"commit": "a" * 40, "platform": "android", "attempts": 0}, {"commit": "b" * 40, "attempts": 0}]
        self.assertEqual(self.release_round([0], {"seen": self.first, "releases": waiting}, 0)[0], ["b" * 40])

    def test_paths_and_skip(self):
        for files, message, expected in ((["BrewCurve/a/b.swift"], "x", ["ios"]), (["android/build.gradle.kts"], "x", ["android", "ios"]),
                                         (["android/app/x.kts"], "x", ["android"]), (["web/a.js"], "x", []),
                                         (["scripts/test-next-version.sh"], "x", ["android", "ios"]), (["android/a"], "apk [skip ci]", [])):
            self.assertEqual(auto.platforms(self.commit(message, *files)), expected, files)

    def test_markdown_alone_does_nothing(self):
        for files in (["android/README.md", "README.md"], ["Shared/README.md"], ["BrewCurve/a/NOTES.MD"], ["RELEASE_NOTES.md"]):
            commit = self.commit("docs", *files)
            self.assertEqual((auto.platforms(commit), [auto.releasable(commit, n) for n in auto.APP]), ([], [False, False]), files)
        commit = self.commit("mixed", "android/README.md", "RELEASE_NOTES.md", "android/app/x.md.kt")
        self.assertEqual((auto.platforms(commit), auto.releasable(commit, "android"), auto.releasable(commit, "ios")), (["android"], True, False))
        auto.PUBLISH_ON.touch()
        auto.PUBLISH_ANDROID_ON.touch()
        first = self.git("rev-parse", "HEAD")
        last = self.commit("docs", "android/README.md")
        calls, state = self.rounds([], {"seen": first})
        self.assertEqual((calls, state["queue"], state["releases"], state["seen"]), ([], [], [], last))

    def test_merge_counts_what_it_brings_and_only_once(self):
        self.git("checkout", "-q", "-b", "topic")
        self.commit("feat: a", "BrewCurve/a")
        self.commit("feat: b", "android/b")
        self.git("checkout", "-q", "main")
        self.git("merge", "-q", "--no-ff", "-m", "Merge", "topic")
        merge = self.git("rev-parse", "HEAD")
        calls, state = self.rounds([(0, ""), (0, "")], {"seen": self.first})
        self.assertEqual([(c.args[0]["commit"], c.args[0]["platform"], c.args[2]) for c in calls], [(merge, "android", 1000), (merge, "ios", 1001)])
        self.assertEqual((state["queue"], state["seen"], state["next_build"], self.said), ([], merge, 1002, []))

    def test_merge_of_an_old_branch_is_no_app_change(self):
        """The app moved on after the branch began: that is no change of this merge (it once made a release without anything new)."""
        self.git("checkout", "-q", "-b", "old")
        self.commit("chore: scripts", "scripts/server/a.sh")
        self.git("checkout", "-q", "main")
        self.commit("feat: a", "BrewCurve/a", "android/app/a.kt")
        self.git("merge", "-q", "--no-ff", "-m", "Merge old", "old")
        merge = self.git("rev-parse", "HEAD")
        self.assertEqual(auto.changes(merge), ["scripts/server/a.sh"])
        self.assertEqual((auto.platforms(merge), auto.releasable(merge, "ios"), auto.releasable(merge, "android")), ([], False, False))

    def test_first_run_builds_nothing(self):
        calls, state = self.rounds([], {})
        self.assertEqual((calls, state["seen"]), ([], self.first))

    def test_order(self):
        a, b = self.commit("a", "BrewCurve/a"), self.commit("b", "BrewCurve/b")
        calls, _ = self.rounds([(0, ""), (0, "")], {"seen": self.first})
        self.assertEqual([c.args[0]["commit"] for c in calls], [a, b])

    def test_watchdog_three_attempts_then_message(self):
        self.commit("a", "BrewCurve/a")
        state = {"seen": self.first}
        for i in range(1, 4):
            _, state = self.rounds([(137, "ABORT: container gone: x")], state)
            self.assertEqual((state["queue"][0]["attempts"], self.said), (i, []))
        calls, state = self.rounds([], state)
        self.assertEqual((calls, state["queue"], len(self.said)), ([], [], 1))

    def test_failure_once_and_goes_on(self):
        self.commit("a", "android/a.kts")
        calls, state = self.rounds([(65, ""), (0, "")], {"seen": self.first})
        self.assertEqual((len(calls), state["queue"], len(self.said)), (2, [], 1))

    def test_busy_uses_no_attempt(self):
        self.commit("a", "BrewCurve/a")
        _, state = self.rounds([(auto.BUSY, "")], {"seen": self.first})
        self.assertEqual(state["queue"][0]["attempts"], 0)

    def test_another_build_costs_nothing(self):
        self.commit("a", "BrewCurve/a")
        with open(self.tmp / ".lock", "w", encoding="utf-8") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            calls, state = self.rounds([], {"seen": self.first})
        self.assertEqual((calls, state["next_build"], len(state["queue"])), ([], 1000, 1))
        self.assertEqual(len(self.rounds([(0, "")], state)[0]), 1)

    def test_waiting(self):
        with mock.patch.object(auto, "QUIET", [("00:30", "01:30"), ("02:45", "05:45")]):
            for clock, waits in (("00:29", False), ("00:30", True), ("01:30", False), ("05:44", True), ("12:00", False)):
                self.assertEqual(bool(auto.reason_to_wait(dt.datetime.strptime(clock, "%H:%M"))), waits, clock)
        auto.PAUSED.touch()
        self.commit("a", "BrewCurve/a")
        calls, state = self.rounds([], {"seen": self.first})
        self.assertEqual((calls, state["seen"]), ([], self.first))
        auto.PAUSED.unlink()
        self.assertEqual(len(self.rounds([(0, "")], state)[0]), 1)       # caught up after the pause

    def test_android_waits_for_memory(self):
        """Too little memory costs neither an attempt nor a number, and iOS doesn't ask for it."""
        self.commit("a", "android/app/a.kt")
        self.enterContext(mock.patch.object(auto, "ANDROID_MEMORY_MB", 7000))
        with mock.patch.object(auto, "free_memory_mb", return_value=6999):
            calls, state = self.rounds([], {"seen": self.first})
            self.assertIsNone(auto.short_of_memory("ios"))
        self.assertEqual((calls, state["next_build"], [(j["platform"], j["attempts"]) for j in state["queue"]], self.said), ([], 1000, [("android", 0)], []))
        with mock.patch.object(auto, "free_memory_mb", return_value=7000):
            self.assertEqual(len(self.rounds([(0, "")], state)[0]), 1)

    def test_slow_disk_is_tried_again(self):
        self.commit("a", "BrewCurve/a")
        with mock.patch.object(auto, "prepare", side_effect=subprocess.TimeoutExpired("git", 600)):
            calls, state = self.rounds([], {"seen": self.first})
        self.assertEqual((calls, state["queue"][0]["attempts"], self.said), ([], 1, []))
        self.assertEqual(len(self.rounds([(0, "")], state)[0]), 1)

    def test_waits_for_the_move(self):
        for pid, line in ((1, b"/sbin/init\0"), (2, b"/usr/bin/python3\0-I\0/opt/x/tidy_disks.py\x00380\0")):
            (self.tmp / "proc" / str(pid)).mkdir(parents=True)
            self.assertFalse(self.moving(self.tmp / "proc", ["tidy_disks.py"]))
            (self.tmp / "proc" / str(pid) / "cmdline").write_bytes(line)
        self.assertTrue(self.moving(self.tmp / "proc", ["tidy_disks.py"]))

    def test_message_goes_to_the_program_in_the_settings(self):
        out = self.tmp / "said"
        with mock.patch.dict(auto.SETTINGS, notify=["sh", "-c", f"cat > {out}"]):
            self.tell("✅ out")
        self.assertEqual(out.read_text(encoding="utf-8"), "✅ out")
        with mock.patch.dict(auto.SETTINGS, notify=["/does/not/exist"]):
            self.tell("a failure stops nothing")

    def test_link_instead_of_an_app_is_not_followed(self):
        auto.OUT.mkdir()
        secret, link = self.tmp / "secret", auto.OUT / "BrewCurve-3.4.0-1000-linux.ipa"
        secret.write_text("key")
        link.symlink_to(secret)
        auto.PUBLISH_ON.touch()
        self.commit("a", "BrewCurve/a")
        _, state = self.rounds([(0, "")], {"seen": self.first})
        self.assertEqual((state["releases"], len(self.said), list(auto.RESULTS.glob("*/*/*.ipa"))), ([], 1, []))
        self.assertIn("no usable file", self.said[0])
        link.unlink()
        link.write_text("app")
        auto.take(link, self.tmp / "app")
        self.assertEqual(((self.tmp / "app").read_text(), link.exists()), ("app", False))
        (auto.OUT / "folder").mkdir()
        os.mkfifo(auto.OUT / "pipe")
        for name in ("folder", "pipe"):
            with self.assertRaises(OSError):
                auto.take(auto.OUT / name, self.tmp / "other")

    def test_links_in_a_checkout_are_not_followed(self):
        outside = self.tmp / "outside"
        outside.mkdir()
        (outside / "whats-new.json").write_text("mine")
        (self.work / "Shared").symlink_to(outside)
        with self.assertRaisesRegex(RuntimeError, "Shared is not"):
            auto.write_into(self.work, "Shared/whats-new.json", "x")
        (self.work / "Shared").unlink()
        (self.work / "Shared").mkdir()
        for name in ("whats-new.json", "whats-new.json.part"):
            (self.work / "Shared" / name).symlink_to(outside / "whats-new.json")
        auto.write_into(self.work, "Shared/whats-new.json", "x")
        self.assertEqual(((outside / "whats-new.json").read_text(), (self.work / "Shared/whats-new.json").read_text()), ("mine", "x"))

    def test_keeps_five(self):
        for n in (998, 999, 1000, 1001, 1002, 1003, 1004):
            (auto.RESULTS / "ios" / f"{n}-abcdef0").mkdir(parents=True)
        (auto.RESULTS / "ios" / "mine").mkdir()
        auto.tidy("ios")
        self.assertEqual(sorted(f.name for f in (auto.RESULTS / "ios").iterdir()), ["1000-abcdef0", "1001-abcdef0", "1002-abcdef0", "1003-abcdef0", "1004-abcdef0", "mine"])


if __name__ == "__main__":
    unittest.main()
