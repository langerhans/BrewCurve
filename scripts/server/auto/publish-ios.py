#!/usr/bin/env python3
"""Builds the iOS app of one merge commit on this server and publishes it to the AltStore source, like GitHub's ios.yml.

  publish-ios.py COMMIT --dry-run   builds and checks for real, "publishes" into a local test repository, needs no token
  publish-ios.py --check-token      asks GitHub whether the token may write; changes nothing
  publish-ios.py COMMIT             the same as the dry run, then a real GitHub release and source.json

In between, the unit tests run in the iOS simulator on exactly this commit. Unless all of them pass, nothing is published;
there is no switch to leave them out. Started by hand, or by auto.py (--automatic) for new commits once "auto.py publish-on" was given. The build container never gets the token. The repository's own release script does, in a container that
sees nothing else of the server (sidestore_publish). The token gets into no command line and no log.
The token lies in the file "token_file" of the server's settings (mode 600; fine-grained, only this repository, contents: read and write).
"""
import argparse
import contextlib
import fcntl
import hashlib
import json
import os
import plistlib
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import auto  # noqa: E402  pylint: disable=wrong-import-position

REPO = auto.REPO
RAW = f"https://raw.githubusercontent.com/{REPO}/sidestore"
TOKEN_FILE = Path(auto.SETTINGS["token_file"])
CHECKOUT = auto.SETTINGS["checkouts"]["ios"]          # what the build container works in (my own one, not the automation's)
TEST_CHECKOUT = auto.SETTINGS["checkouts"]["tests"]   # app and tests for the simulator are built here
TEST_MEMORY_MB = 7000                       # free before the simulator starts, it takes up to 7 GB
TEST_TIMEOUT_S = 60 * 60
BUNDLE = "com.brewlog.app"
IMAGE = "brewcurve-ios:local"
ASKPASS = '#!/bin/sh\ncase "$1" in Username*) echo x-access-token ;; *) printf "%s\\n" "$GH_TOKEN" ;; esac\n'
# Stands in for gh in a dry run: no release exists, an upload lands in a folder
FAKE_GH = """#!/bin/sh
echo "gh $1 $2 $3" >> "$FAKE_GH_DIR/calls"
case "$1 $2" in
  "release view") exit 1 ;;
  "release create") exit 0 ;;
  "release upload") cp "$4" "$FAKE_GH_DIR/uploaded.ipa" ;;
  *) echo "unexpected: gh $*" >&2; exit 1 ;;
esac
"""


class Stop(Exception):
    """Ends the run with a message for the person who started it."""
    code = 1


class Again(Stop):
    """Too slow or too little room: another try may work."""
    code = auto.AGAIN


class Paused(Stop):
    """auto.py pause or publish-off was given meanwhile."""
    code = auto.NOT_NOW


def read_token(path=TOKEN_FILE):
    try:
        info = path.lstat()
    except FileNotFoundError:
        raise Stop(f"no token: {path} is missing") from None
    if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid():
        raise Stop(f"{path} is not a file of this user")
    if stat.S_IMODE(info.st_mode) & 0o077:
        raise Stop(f"others can read {path}: chmod 600 {path}")
    token = path.read_text(encoding="utf-8").strip()
    if not token:
        raise Stop(f"{path} is empty")
    if not re.fullmatch(r"\w{20,}", token):
        raise Stop(f"{path} does not hold one token")
    return token


def get(url, timeout=60, accept="*/*"):
    request = urllib.request.Request(url, headers={"User-Agent": "build-server", "Cache-Control": "no-cache", "Accept": accept})
    with urllib.request.urlopen(request, timeout=timeout) as answer:
        return answer.read()


def github_runs(**query):
    url = f"https://api.github.com/repos/{REPO}/actions/workflows/ios.yml/runs?" + urllib.parse.urlencode(query)
    return [r for r in json.loads(get(url))["workflow_runs"] if r["event"] != "pull_request"]


def github_is_out(commit):
    """Two publishers at once would overwrite each other: GitHub's workflow must not be at work, nor have released this commit."""
    runs = {r["id"]: r for r in github_runs(head_sha=commit) + github_runs(branch="main", per_page=20)}
    for r in runs.values():
        if r["status"] != "completed" or r["head_sha"] == commit and r["conclusion"] == "success":
            raise Stop(f"GitHub's iOS run {r['run_number']} on main is {r['conclusion'] or r['status']}; nothing was published")


def public_source():
    """source.json straight from the branch; raw.githubusercontent.com may be five minutes behind."""
    return json.loads(get(f"https://api.github.com/repos/{REPO}/contents/source.json?ref=sidestore", accept="application/vnd.github.raw+json"))


def build_number(repo, commit, live, args):
    """One above the public one (scripts/next-build.sh). Commits from before that script: GitHub's run number."""
    if (repo / "scripts/next-build.sh").exists():
        auto.script(repo, {}, "bash", "scripts/test-next-build.sh")
        return int(auto.script(repo, {"SOURCE_JSON": json.dumps(live)}, "bash", "scripts/next-build.sh"))
    if args.automatic and not args.dry_run:
        raise Stop(f"{commit[:7]} is from before the change that switches off GitHub's iOS release")
    runs = [r["run_number"] for r in github_runs(head_sha=commit)]
    if not runs:
        raise Stop(f"GitHub has no iOS run for {commit[:7]}")
    return max(runs)


def number(text):
    return [int(x) if x.isdigit() else 0 for x in str(text).split(".")]


def check_live(live, version, build, dry):
    """The public source must be the one the script writes, and must not hold this or a newer version already."""
    if live["sourceURL"] != f"{RAW}/source.json" or live["identifier"] != f"{BUNDLE}.source":
        raise Stop(f"the public source has another address: {live['sourceURL']}")
    newest = live["apps"][0]["versions"][0]
    if not newest["downloadURL"].startswith(f"https://github.com/{REPO}/releases/download/"):
        raise Stop(f"the public downloads lie somewhere else: {newest['downloadURL']}")
    there = f"public now: {newest['version']} ({newest['buildVersion']})"
    if number(newest["version"]) >= number(version) or int(newest["buildVersion"]) >= int(build):
        if not dry:
            raise Stop(f"{version} ({build}) is not newer than what is published, {there}")
        there += ", a real run would stop here"
    auto.log(there)


def clone(folder, commit):
    """A fresh clone for publishing. The build container never sees it."""
    auto.git("clone", "-q", "--no-tags", "--filter=blob:none", "--single-branch", "-b", "main",
             f"https://github.com/{REPO}.git", str(folder), folder="/")
    try:
        commit = auto.git("rev-parse", "--verify", f"{commit}^{{commit}}", folder=folder).strip()
        auto.git("merge-base", "--is-ancestor", commit, "origin/main", folder=folder)
    except subprocess.CalledProcessError:
        raise Stop(f"{commit} is not on main") from None
    auto.git("checkout", "-q", "--detach", commit, folder=folder)
    return commit


def build_ipa(commit, build, target, automatic):
    """Builds in the capped container without a token; returns the version."""
    if not automatic:                       # auto.py has just built this commit in its own checkout and waits meanwhile
        auto.SOURCE["ios"] = CHECKOUT
    auto.fetch()
    while True:
        while auto.other_build() or auto.moving():
            time.sleep(10)
        version = auto.prepare({"commit": commit, "platform": "ios"})
        auto.log(f"building {version} ({build}) from {commit[:7]}")
        code, aborted, output = auto.run_build({"platform": "ios"}, version, build)
        if code != auto.BUSY:
            break
    if aborted or code in (auto.NO_ROOM, 124, 137):
        raise Again(f"the build was stopped ({aborted or code}), see {output}")
    if code:
        raise Stop(f"build failed ({aborted or code}), see {output}")
    auto.take(auto.OUT / f"BrewCurve-{version}-{build}-linux.ipa", target)
    lines = [x for x in output.read_text(encoding="utf-8", errors="replace").splitlines() if re.match(r"(OK|MISSING) ", x)]
    print("\n".join(lines))
    if not lines or any(x.startswith("MISSING") for x in lines):
        raise Stop("the IPA is not complete")
    return version


def test_verdict(text):
    """How many unit tests passed, read from xcodebuild's log. Anything but a clean, complete run stops the release."""
    failed = [x.strip() for x in text.splitlines() if re.search(r"error:|^Test Case .* failed|\*\* TEST \w+ FAILED|^x86sim test: .*failed|^ABORT", x)]
    if failed and not re.search(r"^Test Case .* failed", text, re.M) and re.search(r"^x86sim test: .*no answer in", text, re.M):
        raise Again("the simulator was too slow:\n" + "\n".join(failed[:40]))
    hung = re.search(r"^x86sim test: .*(?:CoreSimulatorBridge did not answer|the test process printed nothing in \d+ s after its launch).*$", text, re.M)
    if hung and not re.search(r"^Test (?:Case|Suite) ", text, re.M):     # no test was started, so this says nothing about the commit
        raise Again("the simulator did not start the tests:\n" + hung[0])
    if failed:
        raise Stop("the unit tests failed:\n" + "\n".join(failed[:40]))
    total = re.search(r"Test Suite 'All tests' passed at .*\n\s*Executed (\d+) tests?, with 0 failures \(0 unexpected\)", text)
    if not total or not int(total[1]) or "** TEST EXECUTE SUCCEEDED **" not in text:
        raise Stop("the unit tests did not run to the end:\n" + "\n".join(text.strip().splitlines()[-15:]))
    return int(total[1])


def simulator(name, *script):
    """Runs one simulator script in its capped container. Returns its log."""
    log, begin = auto.BASE / "logs" / f"{name}.log", time.time()
    env = {**os.environ, "SHM": "1g", "MEM": "7g", "MEM_MIN": "1536", "CNAME": "brewcurve-sim", "IMG": IMAGE,
           "SRC": TEST_CHECKOUT, "OUT": str(log)}
    code = auto.BUSY
    while code == auto.BUSY:
        while auto.other_build() and time.time() - begin < TEST_TIMEOUT_S:
            time.sleep(10)
        with subprocess.Popen(["bash", str(auto.BASE / "bin/run.sh"), name, "bash", f"/w/bin/{script[0]}", *script[1:]],
                              env=env, start_new_session=True) as process:
            try:
                code = process.wait(max(1, TEST_TIMEOUT_S - (time.time() - begin)))
            except BaseException as e:
                subprocess.run(["docker", "stop", "brewcurve-sim"], check=False, capture_output=True)
                os.killpg(process.pid, signal.SIGTERM)
                if isinstance(e, subprocess.TimeoutExpired):
                    raise Again(f"{script[0]} took longer than {TEST_TIMEOUT_S // 60} minutes, see {log}") from e
                raise
    if code in (auto.NO_ROOM, 137):
        raise Again(f"{script[0]} was stopped, too little space or memory (exit code {code}), see {log}")
    return code, log.read_text(encoding="utf-8", errors="replace") if log.exists() else "", log


def free_memory_mb():
    return int(re.search(r"MemAvailable:\s+(\d+)", Path("/proc/meminfo").read_text(encoding="ascii"))[1]) // 1024


def unit_tests(commit):
    """Builds the app and its unit tests from this commit and runs them on the simulated iPhone."""
    folder = auto.BASE / TEST_CHECKOUT
    auto.git("fetch", "-q", "--no-tags", str(auto.GIT), "refs/heads/main", folder=folder)
    auto.git("checkout", "-q", "--force", "--detach", commit, folder=folder)
    if left := auto.git("status", "--porcelain", "--untracked-files=all", "--ignore-submodules=all", folder=folder).strip():
        raise Stop(f"{folder} holds files that are not in the commit:\n{left[:500]}")
    name = f"release-{commit[:7]}-{time.strftime('%Y%m%d-%H%M%S')}"
    auto.log("building the unit tests")
    code, text, log = simulator(f"{name}-build", "sim-build.sh")
    if code or "TESTBUILD DONE" not in text:
        raise Stop(f"the unit tests could not be built (exit code {code}), see {log}:\n" + "\n".join(text.strip().splitlines()[-15:]))
    for _ in range(180):
        if free_memory_mb() >= TEST_MEMORY_MB:
            break
        time.sleep(10)
    else:
        raise Again(f"the unit tests could not start: less than {TEST_MEMORY_MB} MB of memory free for 30 minutes")
    auto.log("running the unit tests in the simulator")
    code, text, log = simulator(f"{name}-tests", "sim-test.sh", "BrewCurve")
    passed = test_verdict(text)
    if code:
        raise Stop(f"the unit tests ended with exit code {code}, see {log}")
    auto.log(f"all {passed} unit tests passed")


def check_ipa(ipa, version, build):
    with zipfile.ZipFile(ipa) as z:
        info = plistlib.loads(z.read("Payload/BrewCurve.app/Info.plist"))
    want = {"CFBundleIdentifier": BUNDLE, "CFBundleShortVersionString": version, "CFBundleVersion": str(build),
            "BrewCurveRecipeFeedURL": f"{RAW}/recipes.json"}
    wrong = {k: info.get(k) for k, v in want.items() if info.get(k) != v}
    if wrong:
        raise Stop(f"unexpected values in the IPA: {wrong}")


def environment(work, commit, token, git_url):
    """What the publishing script gets: nothing of the user's own gh or git setup."""
    helper, home = work / "askpass", work / "home"
    helper.write_text(ASKPASS, encoding="utf-8")
    helper.chmod(0o700)
    home.mkdir(exist_ok=True)
    return {"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "HOME": str(home), "GH_CONFIG_DIR": str(home / "gh"),
            "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0", "GH_PROMPT_DISABLED": "1",
            "GIT_ASKPASS": str(helper), "GH_TOKEN": token, "RELEASE_REPO": REPO, "GITHUB_SHA": commit, "RELEASE_GIT_URL": git_url}


def run(command, env, folder):
    """Runs a command with the token in its environment; whatever it prints is cleaned of the token first."""
    done = subprocess.run(command, cwd=folder, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=1800, check=False)
    text = done.stdout.replace(env["GH_TOKEN"], "***").strip()
    if text:
        print(text)
    if done.returncode:
        raise Stop(f"{Path(command[0]).name} failed with exit code {done.returncode}")
    return text


def check_token(work, token):
    """A push --dry-run of the sidestore branch onto itself: GitHub asks for write access, nothing is sent."""
    url, test = f"https://github.com/{REPO}.git", work / "token-test"
    auto.git("clone", "-q", "--depth", "1", "--single-branch", "-b", "sidestore", url, str(test), folder="/")
    run(["git", "push", "--dry-run", url, "HEAD:sidestore"], environment(work, "", token, url), test)


def check_source(source, version, build, ipa):
    entry = source["apps"][0]["versions"][0]
    want = {"version": version, "buildVersion": str(build), "size": ipa.stat().st_size,
            "downloadURL": f"https://github.com/{REPO}/releases/download/v{version}/BrewCurve.ipa"}
    return {k: entry.get(k) for k, v in want.items() if entry.get(k) != v}


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def sidestore_publish(repo, ipa, version, build, commit, token, url, rehearsal=None):
    """Runs the commit's scripts/sidestore-publish.sh. It gets the token, so it sees only the clone, the IPA and gh: no key, no home folder.

    The token comes over standard input: neither a command line nor "docker inspect" shows it. rehearsal = (folder with the stand-in
    for gh, bare test repository): then there is no network either."""
    name = "brewcurve-publish"
    mounts = [(repo, "/src", "ro"), (ipa, "/ipa/BrewCurve.ipa", "ro")]
    env = {"PATH": "/usr/local/bin:/usr/bin:/bin", "LANG": "C.UTF-8", "HOME": "/tmp", "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0",
           "GH_PROMPT_DISABLED": "1", "RELEASE_REPO": REPO, "GITHUB_SHA": commit, "RELEASE_GIT_URL": url}
    if rehearsal:
        mounts += [(rehearsal[0], "/fake", "rw"), (rehearsal[1], "/test.git", "rw")]
        env.update(PATH=f"/fake:{env['PATH']}", FAKE_GH_DIR="/fake", RELEASE_GIT_URL="/test.git")
    else:
        mounts.append((shutil.which("gh", path="/usr/bin:/bin"), "/usr/local/bin/gh", "ro"))
    # git asks GIT_ASKPASS for the token; the program is made in here, because /tmp allows no programs
    start = 'IFS= read -r GH_TOKEN; export GH_TOKEN; exec "$@" < /dev/null'
    askpass = ipa.parent / "askpass-container"
    askpass.write_text(ASKPASS, encoding="utf-8")
    askpass.chmod(0o755)
    mounts.append((askpass, "/askpass", "ro"))
    env["GIT_ASKPASS"] = "/askpass"
    command = ["docker", "run", "--rm", "-i", "--name", name, "--user", "1000:1000", "--read-only", "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
               "--network", "none" if rehearsal else "bridge", "--memory", "1g", "--cpus", "2", "--pids-limit", "256", "--tmpfs", "/tmp", "-w", "/src",
               *(x for folder, where, mode in mounts for x in ("-v", f"{folder}:{where}:{mode}")), *(x for k, v in env.items() for x in ("-e", f"{k}={v}")),
               IMAGE, "sh", "-c", start, "sh", "bash", "scripts/sidestore-publish.sh", "release", "/ipa/BrewCurve.ipa", version, str(build)]
    try:
        done = subprocess.run(command, input=token + "\n", stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=1800, check=False)
    except subprocess.TimeoutExpired:
        subprocess.run(["docker", "stop", name], check=False, capture_output=True)
        raise
    if text := done.stdout.replace(token, "***").strip():
        print(text)
    if done.returncode:
        raise Stop(f"sidestore-publish.sh failed with exit code {done.returncode}")


def rehearse(work, repo, commit, version, build, ipa, live):
    """Publishes into a local copy of the sidestore branch, with a stand-in for gh."""
    fake, test = work / "fake", work / "test.git"
    fake.mkdir()
    (fake / "gh").write_text(FAKE_GH, encoding="utf-8")
    (fake / "gh").chmod(0o700)
    auto.git("clone", "-q", "--bare", "--depth", "1", "--single-branch", "-b", "sidestore", f"https://github.com/{REPO}.git", str(test), folder="/")
    sidestore_publish(repo, ipa, version, build, commit, "dry-run-no-token", "", (fake, test))
    print((fake / "calls").read_text(encoding="utf-8").strip())
    source = json.loads(auto.git("show", "sidestore:source.json", folder=test))
    wrong = check_source(source, version, build, ipa)
    if wrong:
        raise Stop(f"source.json of the test repository is wrong: {wrong}")
    changed = [k for k in live if k != "apps" and live[k] != source.get(k)] + \
              [k for k in live["apps"][0] if live["apps"][0][k] != source["apps"][0].get(k)]
    auto.log(f"source.json differs from the public one in: {', '.join(changed) or 'nothing'}")
    if sha256((fake / "uploaded.ipa").read_bytes()) != sha256(ipa.read_bytes()):
        raise Stop("the uploaded IPA is not the built one")


def may_publish(args, name="ios"):
    if args.automatic and not args.dry_run and (auto.PAUSED.exists() or not auto.publishing(name)):
        raise Paused("publishing was paused or switched off")


def publish(repo, commit, version, build, ipa, token):
    auto.UPLOADING.write_text(f"{version} ({build}) from {commit}\n", encoding="utf-8")      # stays when anything fails from here on
    sidestore_publish(repo, ipa, version, build, commit, token, f"https://github.com/{REPO}.git")
    wrong = {"source": "not read"}
    for _ in range(40):                     # raw.githubusercontent.com may serve the old file for five minutes
        wrong = check_source(json.loads(get(f"{RAW}/source.json")), version, build, ipa)
        if not wrong:
            break
        time.sleep(15)
    if wrong:
        raise Stop(f"published, but the public source.json still differs: {wrong}")
    if sha256(get(f"https://github.com/{REPO}/releases/download/v{version}/BrewCurve.ipa", 300)) != sha256(ipa.read_bytes()):
        raise Stop("published, but the public download is not the built IPA")
    auto.UPLOADING.unlink()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("commit", nargs="?", default="")
    parser.add_argument("--check-token", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--automatic", action="store_true", help="for auto.py: stops when publishing is paused or switched off")
    parser.add_argument("--build", type=int, help="the build number that is expected; any other one stops the run")
    args = parser.parse_args()
    if not args.check_token and not re.fullmatch(r"[0-9a-f]{7,40}", args.commit):
        raise Stop("give the merge commit as a hash")
    token = None if args.dry_run and not args.check_token else read_token()
    parent = Path(auto.SETTINGS["work_dir"])     # not below base, which the build container sees
    parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with alone(args), tempfile.TemporaryDirectory(dir=parent) as folder:
        work = Path(folder)
        if args.check_token:
            check_token(work, token)
            print("TOKEN OK: GitHub accepts it for writing, nothing was changed")
            return
        repo, ipa = work / "repo", work / "BrewCurve.ipa"
        commit = clone(repo, args.commit)
        if token:
            check_token(work, token)
        for test in ("test-release-notes.sh", "test-next-version.sh", "test-sidestore-source.sh"):
            auto.script(repo, {"GITHUB_SHA": commit}, "bash", f"scripts/{test}")
        live = public_source()
        build = build_number(repo, commit, live, args)
        auto.log(f"{commit[:7]} is on main and becomes build {build}")
        if args.build and args.build != build:
            raise Stop(f"build number {args.build} was expected, not {build}")
        version = build_ipa(commit, build, ipa, args.automatic)
        check_ipa(ipa, version, build)
        check_live(live, version, build, args.dry_run)
        may_publish(args)
        unit_tests(commit)
        live = public_source()                      # once more: the tests took a while
        check_live(live, version, build, args.dry_run)
        if args.dry_run:
            rehearse(work, repo, commit, version, build, ipa, live)
        else:
            github_is_out(commit)
            may_publish(args)
            publish(repo, commit, version, build, ipa, token)
        print(f"{'DRY RUN OK, nothing published' if args.dry_run else 'PUBLISHED'}: BrewCurve {version} ({build}), "
              f"{ipa.stat().st_size} bytes, SHA-256 {sha256(ipa.read_bytes())}")


def alone(args):
    """A release by hand waits for the automation's round and keeps the next one out, so no two releases overtake each other."""
    if args.automatic or args.dry_run:      # auto.py holds this lock itself while it releases
        return contextlib.nullcontext()
    lock = open(auto.AUTO / ".lock", "w", encoding="utf-8")  # pylint: disable=consider-using-with
    fcntl.flock(lock, fcntl.LOCK_EX)
    return lock


def guarded(what):
    """Runs what and turns every expected problem into one line and an exit code."""
    try:
        what()
    except (Stop, auto.Wait) as e:
        print(f"STOPPED: {e}", flush=True)
        sys.exit(getattr(e, "code", 1))
    except (TimeoutError, subprocess.TimeoutExpired) as e:
        print(f"STOPPED: took too long: {e.__class__.__name__}", flush=True)
        sys.exit(auto.AGAIN)
    except subprocess.CalledProcessError as e:
        print(f"STOPPED: {Path(str(e.cmd[0])).name} failed: {(e.stderr or '').strip()[-500:]}", flush=True)
        sys.exit(1)
    except (OSError, ValueError, KeyError) as e:
        print(f"STOPPED: {e.__class__.__name__}: {e}", flush=True)
        sys.exit(1)


if __name__ == "__main__":
    guarded(main)
