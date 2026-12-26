#!/usr/bin/env python3
"""Builds every new commit on BrewCurve's main branch on this server: iOS (unsigned IPA) and Android (tests and APK).

It knows no keys or tokens itself. With publishing switched on, publish-ios.py and publish-android.py release every new commit
that changes their app, one after the other, after its build and the unit tests have passed.

  auto.py run            one round, called by the timer every 5 minutes
  auto.py status         what is queued, running and done
  auto.py pause|resume   switch for everything (a running build still finishes, but nothing more is published)
  auto.py publish-on|publish-off [ios|android]   switch for the releases (ios if nothing is said); only commits after publish-on are released
  auto.py build COMMIT [ios|android]   queue a commit of main by hand; "main" = the newest one that is not skipped

Only main of REPO is looked at, never pull requests, forks or other branches. A commit is built when it touches
the paths below and its message does not say [skip ci]. Everything from the repository runs inside containers:
builds and tests without key and token, only the iOS release script gets the token (publish-ios.py, sidestore_publish).
"""
import argparse
import datetime as dt
import fcntl
import fnmatch
import glob
import hashlib
import json
import math
import os
import re
import shutil
import stat
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import config  # noqa: E402  pylint: disable=wrong-import-position

SETTINGS = config.load()
REPO = "proelio57/BrewCurve"
BASE = Path(SETTINGS["base"])
AUTO = BASE / "auto"
GIT = AUTO / "repo.git"
OUT = BASE / "box/out"                      # /w/out of the build container: what it made
STATE = AUTO / "state.json"
PAUSED = AUTO / "PAUSED"
PUBLISH_ON = AUTO / "PUBLISH_ON"            # exists: new commits are released for the iPhone
PUBLISH_ANDROID_ON = AUTO / "PUBLISH_ANDROID_ON"
UPLOADING = AUTO / "UPLOADING"              # exists: an upload began and did not end well, no release until publish-on
RESULTS = AUTO / "results"
FIRST_BUILD = 1000
MAX_BYTES = 1 << 30                         # an app is far smaller
KEEP = 5                                    # results per platform
RETRIES = 2                                 # after the watchdog or a restart stopped a build
MIN_FREE_GB = SETTINGS["min_free_gb"]
QUIET = SETTINGS["quiet_hours"]             # nightly jobs of the server: no build starts
ANDROID_MEMORY_MB = 7000                    # free before an Android build starts: the release build takes 5.5 GB, below 1 GB run.sh stops it
TIMEOUT_S = 90 * 60
BUSY, NO_ROOM = 3, 4                        # exit codes of run.sh: another build runs, too little space
AGAIN, NOT_NOW = 75, 78                     # exit codes of the publish scripts: try once more, publishing is paused
RELEASE_TRIES = 2
TELL_AFTER_S = 30 * 60                      # a release that waits this long is worth a message
PAUSE, NIGHT = "paused", "quiet hours of the server"             # waiting on purpose: no message
# What goes into the apps: a change here is a release. GitHub's workflows no longer list paths for main.
IOS_APP = ["BrewCurve/**", "BrewCurveWidgets/**", "ActivityShared/**", "Shared/**", "android/shared/**", "android/gradle/**", "android/*.kts",
           "android/gradle.properties", "Config/**", "project.yml", "scripts/build-ipa.sh"]
IOS_CHECKS = ["BrewCurveTests/**", "scripts/*next-version.sh", "scripts/*next-build.sh", "scripts/*release-notes.sh", "scripts/sidestore*",
              ".github/workflows/ios.yml"]  # built, not released
SKIP = re.compile(r"\[(skip ci|ci skip|no ci|skip actions|actions skip)\]", re.I)
ANDROID_CHECKS = ["scripts/*android-signing.sh", "scripts/*next-version.sh", "scripts/*version-code.sh", "scripts/*release-notes.sh",
                  ".github/workflows/android.yml"]
ANDROID_TESTS = re.compile(r"^android/.*/src/(test|androidTest)/")
APP = {"android": ["android/**", "Shared/**", "scripts/build-apk.sh", "scripts/build-release-apk.sh"], "ios": IOS_APP}
CHECKS = {"android": ANDROID_CHECKS, "ios": IOS_CHECKS}
LABEL = {"ios": "iOS", "android": "Android"}
SOURCE = {"ios": "src-auto-ios", "android": "src-auto-android"}
CONTAINER = {"ios": "brewcurve-ios", "android": "brewcurve-android"}
SUFFIX = {"ios": "ipa", "android": "apk"}


class Wait(Exception):
    """Not now: the next round tries again, no attempt is used up."""


def log(text):
    print(f"{dt.datetime.now():%F %T} {text}", flush=True)


def git(*args, folder=None):
    # No credentials, no hooks, no helper programs, and nothing runs inside a submodule: the files of a checkout come from a build.
    # Its .git can't: the container has it read-only (bin/run.sh), so its settings name no program either
    cmd = ["git", "-c", "credential.helper=", "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false",
           "-c", "submodule.recurse=false", "-c", "diff.ignoreSubmodules=all", "-C", str(folder or GIT)]
    env = {**os.environ, "GIT_TERMINAL_PROMPT": "0", "GIT_CONFIG_GLOBAL": "/dev/null"}
    return subprocess.run([*cmd, *args], check=True, capture_output=True, text=True, env=env, timeout=600).stdout


# ---------------------------------------------------------------- state

def load():
    try:
        state = json.loads(STATE.read_text(encoding="utf-8"))
    except FileNotFoundError:
        state = {}
    return {"seen": None, "next_build": FIRST_BUILD, "queue": [], "running": None, "releases": [], "released": [], "release_error": None,
            "waiting": None, **state}


def write_json(path, data):
    part = path.with_suffix(".part")
    part.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    os.replace(part, path)


# ---------------------------------------------------------------- what to build

def matches(path, pattern):
    """GitHub's filters as far as the workflows use them: ** crosses folders, * does not."""
    if pattern.endswith("/**"):
        return path.startswith(pattern[:-2])
    return path.count("/") == pattern.count("/") and fnmatch.fnmatchcase(path, pattern)


def changes(commit):
    """The files that count. Markdown is for people and is in no app, so a commit with nothing else is neither built nor released."""
    if SKIP.search(git("log", "-1", "--format=%B", commit)):
        return []
    # A merge against main as it was before. diff-tree COMMIT compares it with the merged branch too, and shows what main got meanwhile
    parents = git("rev-list", "--parents", "-n", "1", commit).split()[1:]
    trees = [parents[0], commit] if parents else ["--root", "--no-commit-id", commit]
    return [x for x in git("diff-tree", "-r", "--name-only", "-z", *trees).split("\0")
            if x and not x.lower().endswith(".md")]


def releasable(commit, name):
    """Whether the commit changes the app itself, not only tests, docs, workflows or helper scripts."""
    return any(matches(path, p) for path in changes(commit) if not ANDROID_TESTS.search(path) for p in APP[name])


def platforms(commit):
    """Android first: it is out within minutes, so the shared release has its APK while the iPhone app is still being tested."""
    changed = changes(commit)
    return [name for name, own in APP.items() if any(matches(path, p) for path in changed for p in own + CHECKS[name])]


def released_as(commit, name):
    return commit if name == "ios" else f"{name} {commit}"


def enqueue(state, commit, names, release=()):
    for name in names:
        if not any(j["commit"] == commit and j["platform"] == name for j in state["queue"]):
            state["queue"].append({"commit": commit, "platform": name, "attempts": 0, "release": name in release})
            log(f"queued {name} {commit[:7]}")


def fetch():
    if not GIT.exists():
        GIT.mkdir(parents=True)
        git("init", "-q", "--bare")
    git("fetch", "-q", "--no-tags", f"https://github.com/{REPO}.git", "+refs/heads/main:refs/heads/main")
    return git("rev-parse", "refs/heads/main").strip()


def look_for_commits(state):
    tip = fetch()
    if state["seen"] is None:               # first run: only what comes from now on
        state["seen"] = tip
    if state["seen"] == tip:
        return
    try:
        git("merge-base", "--is-ancestor", state["seen"], tip)
        new = git("rev-list", "--reverse", "--first-parent", f"{state['seen']}..{tip}").split()
    except subprocess.CalledProcessError:
        log("main was rewritten, only its newest commit counts")
        new = [tip]
    for commit in new:
        enqueue(state, commit, platforms(commit),
                [n for n in APP if publishing(n) and released_as(commit, n) not in state["released"] and releasable(commit, n)])
    state["seen"] = tip


# ---------------------------------------------------------------- when to build

def transcoding():
    """A video is being converted: ffmpeg with a real video codec (copying the picture costs nothing)."""
    if not SETTINGS["wait_for_video"]:
        return False
    for file in glob.glob("/proc/[0-9]*/cmdline"):
        try:
            args = Path(file).read_bytes().decode("utf-8", "replace").split("\0")
        except OSError:
            continue
        if os.path.basename(args[0]) != "ffmpeg":
            continue
        for option, value in zip(args, args[1:]):
            if re.match(r"-(codec:v|c:v|vcodec)", option) and value != "copy":
                return True
    return False


def other_build():
    """Somebody holds the lock of run.sh. Asked first, so that a waiting build takes no number and no log."""
    with open(BASE / ".lock", "a", encoding="utf-8") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return True
    return False


def moving(proc=Path("/proc"), names=None):
    """Whether one of the server's own scripts that keep its disks busy for hours is running (wait_for_scripts)."""
    names = tuple(f"/{x}".encode() for x in (SETTINGS["wait_for_scripts"] if names is None else names))
    if not names:
        return False
    for file in proc.glob("[0-9]*/cmdline"):
        try:
            if any(arg.endswith(names) for arg in file.read_bytes().split(b"\0")):
                return True
        except OSError:                     # the process has just ended
            continue
    return False


def reason_to_wait(now=None):
    clock = f"{now or dt.datetime.now():%H:%M}"
    if PAUSED.exists():
        return PAUSE
    if any(start <= clock < end for start, end in QUIET):
        return NIGHT
    if (missing := MIN_FREE_GB - shutil.disk_usage(BASE).free / 1024 ** 3) > 0:
        return f"less than {MIN_FREE_GB} GB free for builds, {math.ceil(missing * 10) / 10:.1f} GB are missing"
    if other_build():
        return "another build is running"
    if transcoding():
        return "a video is being transcoded"
    if moving():
        return "another job keeps the disks busy"
    return None


def free_memory_mb():
    return int(re.search(r"MemAvailable:\s+(\d+)", Path("/proc/meminfo").read_text(encoding="ascii"))[1]) // 1024


def short_of_memory(name):
    """Asked before an Android build: otherwise the watchdog of run.sh stops it in the middle, after minutes of work."""
    if name == "android" and (free := free_memory_mb()) < ANDROID_MEMORY_MB:
        return f"only {free} MB of memory free, the Android build needs {ANDROID_MEMORY_MB} MB"
    return None


# ---------------------------------------------------------------- building

def releases():
    """[(tag, target, notes)] from the public API, without signing in."""
    out = []
    for page in range(1, 11):
        request = urllib.request.Request(f"https://api.github.com/repos/{REPO}/releases?per_page=100&page={page}",
                                         headers={"Accept": "application/vnd.github+json", "User-Agent": "build-server"})
        try:
            with urllib.request.urlopen(request, timeout=30) as answer:
                part = json.load(answer)
        except (OSError, ValueError) as e:
            raise Wait(f"GitHub's release list is not available: {e}") from e
        out += [(r["tag_name"], r.get("target_commitish"), r.get("body") or "") for r in part]
        if len(part) < 100:
            break
    return out


def script(folder, env, *command):
    """Runs a small script of the repository in a container without network, read-only; returns what it prints."""
    options = [x for k, v in env.items() for x in ("-e", f"{k}={v}")]
    return subprocess.run(
        ["docker", "run", "--rm", "--name", "brewcurve-version", "--user", "1000:1000", "--read-only", "--cap-drop", "ALL",
         "--security-opt", "no-new-privileges", "--network", "none", "--memory", "512m", "--cpus", "1", "--tmpfs", "/tmp",
         "-v", f"{folder}:/src:ro", "-w", "/src", "-e", "HOME=/tmp", *options, "brewcurve-ios:local", *command],
        check=True, capture_output=True, text=True, timeout=300).stdout


def take(source, target):
    """Moves a file a build left. The build may have put a link there, and what that points to must not end up in a release."""
    with open(os.open(source, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as file:
        info = os.fstat(file.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_BYTES:
            raise OSError(f"{source.name} is not a file of a sensible size")
        with open(target, "xb") as copy:
            shutil.copyfileobj(file, copy)
    source.unlink()


def write_into(folder, name, text):
    """Replaces a file of a checkout. Links a build may have left on the way there are not followed."""
    target = folder / name
    if target.parent.resolve() != folder.resolve() / Path(name).parent:
        raise RuntimeError(f"{Path(name).parent} is not a folder of the checkout")
    part = target.with_name(target.name + ".part")
    part.unlink(missing_ok=True)
    with open(part, "x", encoding="utf-8") as file:
        file.write(text)
    os.replace(part, target)


def prepare(job):
    """Checks out the commit, works out the version and writes the release notes into the app. Returns the version."""
    commit, folder = job["commit"], BASE / SOURCE[job["platform"]]
    git("fetch", "-q", "--no-tags", str(GIT), "refs/heads/main", folder=folder)
    git("checkout", "-q", "--force", "--detach", commit, folder=folder)
    known = releases()
    own = next((tag for tag, target, notes in known if target == commit or f"commit: {commit}" in notes), "")
    env = {"RELEASE_TAGS": "\n".join(tag for tag, _, _ in known), "COMMIT_RELEASE": own, "GITHUB_SHA": commit, "RELEASE_REPO": REPO}
    version = script(folder, env, "bash", "scripts/next-version.sh").strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise RuntimeError(f"unexpected version {version!r}")
    for test in ("scripts/test-release-notes.sh", "scripts/test-next-version.sh"):
        script(folder, {"GITHUB_SHA": commit}, "bash", test)
    notes = script(folder, {"GITHUB_SHA": commit}, "bash", "scripts/whats-new.sh", version)
    write_into(folder, "Shared/whats-new.json", notes)
    return version


def run_build(job, version, number):
    """Starts the capped container through run.sh with its watchdog. Returns (exit code, stopped from outside, log file)."""
    name = job["platform"]
    env = {**os.environ, "SRC": SOURCE[name]}
    started = time.time()
    process = subprocess.Popen(["bash", str(BASE / "bin" / f"{name}-run.sh"), "build", version, str(number)], env=env)  # pylint: disable=consider-using-with
    timed_out = False
    try:
        code = process.wait(TIMEOUT_S)
    except subprocess.TimeoutExpired:
        timed_out = True
        subprocess.run(["docker", "stop", CONTAINER[name]], check=False, capture_output=True)
        code = process.wait(120)
    output = (BASE / "logs" / f"{name}.log").resolve()
    watch = BASE / "logs" / f"{name}-build.watch"
    aborted = ""
    if code and not timed_out and watch.exists() and watch.stat().st_mtime >= started:
        lines = [x for x in watch.read_text(encoding="utf-8", errors="replace").splitlines()[-20:] if x.startswith("ABORT")]
        aborted = lines[-1] if lines else ""
    if timed_out:
        code = code or 124
    return code, aborted, output


def tidy(name):
    """Keeps the newest KEEP results of this program; only its own numbered folders are touched."""
    folders = [f for f in (RESULTS / name).iterdir() if f.is_dir() and re.fullmatch(r"\d+-[0-9a-f]{7}", f.name)]
    for old in sorted(folders, key=lambda f: int(f.name.split("-")[0]))[:-KEEP]:
        shutil.rmtree(old)


def finish(job, version, number, seconds, code, aborted, output):
    name, commit = job["platform"], job["commit"]
    folder = RESULTS / name / f"{number}-{commit[:7]}"
    folder.mkdir(parents=True, exist_ok=True)
    text = output.read_text(encoding="utf-8", errors="replace") if output.exists() else ""
    if output.exists():
        shutil.copy(output, folder / "build.log")
    built = OUT / f"BrewCurve-{version}-{number}-linux.{SUFFIX[name]}"
    result = {"commit": commit, "platform": name, "version": version, "build": number,
              "result": "ok" if code == 0 else "stopped" if aborted else "failed", "attempt": job["attempts"],
              "seconds": round(seconds), "finished": f"{dt.datetime.now(dt.timezone.utc):%FT%TZ}",
              "checks": [x.strip() for x in text.splitlines() if re.match(r"(OK|MISSING) ", x)],
              "file": None, "bytes": None, "sha256": None}
    if code:
        result["error"] = aborted or f"exit code {code}: " + " | ".join(re.findall(r"^.*(?:error:|^e: |FAILED|MISSING).*$", text, re.M)[:5])[:600]
    if not code:
        target = folder / f"BrewCurve-{version}-{number}.{SUFFIX[name]}"
        try:
            take(built, target)
            result.update(file=target.name, bytes=target.stat().st_size, sha256=hashlib.sha256(target.read_bytes()).hexdigest())
        except FileNotFoundError:
            pass
        except OSError as e:
            result.update(result="failed", error=f"the build left no usable file: {e}")
    write_json(folder / "status.json", result)
    write_json(AUTO / f"last-{name}.json", result)
    tidy(name)
    return result


def tell(text):
    """A line for the server's owner: goes to the program in "notify" on its standard input. If that fails, the log has it."""
    log(text)
    if SETTINGS["notify"]:
        try:
            subprocess.run(SETTINGS["notify"], input=text, text=True, check=True, capture_output=True, timeout=60)
        except (subprocess.SubprocessError, OSError) as e:
            log(f"message not delivered: {e.__class__.__name__}")


def no_release(state, job, why):
    if job.get("release"):
        state["release_error"] = f"{LABEL[job['platform']]} {job['commit'][:7]} was not released: {why}"


def switch(name):
    return PUBLISH_ON if name == "ios" else PUBLISH_ANDROID_ON


def publishing(name):
    return switch(name).exists()


def platform(job):
    return job.get("platform", "ios")       # releases queued before Android came along have none


def may_release(state):
    """The oldest waiting release whose platform is switched on."""
    return None if UPLOADING.exists() else next((j for j in state["releases"] if publishing(platform(j))), None)


def run_release(commit, name):
    """publish-ios.py or publish-android.py builds with the release's own number, runs the unit tests and uploads. Returns (exit code, its output)."""
    file = BASE / "logs" / f"release-{name}-{commit[:7]}-{dt.datetime.now():%Y%m%d-%H%M%S}.log"
    with open(file, "w", encoding="utf-8") as output:
        code = subprocess.run([sys.executable, str(AUTO / f"publish-{name}.py"), commit, "--automatic"], stdout=output, stderr=subprocess.STDOUT,
                              check=False).returncode
    return code, file.read_text(encoding="utf-8", errors="replace").strip()


def release_next(state):
    """Releases the oldest waiting commit. A failure drops it; the next commit brings its changes along."""
    job = may_release(state)
    name, commit = platform(job), job["commit"]
    short, label = commit[:7], LABEL[name]
    if job["attempts"] >= RELEASE_TRIES:    # the server went down during the last try
        code, text = 1, "STOPPED: interrupted twice"
    else:
        job["attempts"] += 1
        write_json(STATE, state)
        log(f"releasing {label} {short}, attempt {job['attempts']}")
        code, text = run_release(commit, name)
    why = text.split("STOPPED: ", 1)[-1][-600:] if text else f"exit code {code}"
    if not UPLOADING.exists():
        if code == NOT_NOW:
            job["attempts"] -= 1
            raise Wait("publishing was paused")
        if code == AGAIN and job["attempts"] < RELEASE_TRIES:
            raise Wait(f"release of {short} is tried once more: {why}")
    state["releases"].remove(job)
    if code == 0 and not UPLOADING.exists():
        state["released"] = [*state["released"], released_as(commit, name)][-50:]
        if (state["release_error"] or "").startswith(label):
            state["release_error"] = None
        done = re.search(r"^PUBLISHED: (BrewCurve \S+ \(\d+\))", text, re.M)
        tell(f"✅ {done[1] if done else 'BrewCurve ' + short} is out {'in AltStore' if name == 'ios' else 'for Android'}")
        return
    state["release_error"] = f"{label} {short} was not released: {why}"
    if UPLOADING.exists():
        state["released"] = [*state["released"], released_as(commit, name)][-50:]
        state["release_error"] = f"{label}: upload of {short} did not finish, releases are halted: {why}"
    tell(f"⚠️ BrewCurve {state['release_error'][:500]}")


def build_next(state):
    """Builds the first job of the queue. True when it is off the queue."""
    job = state["queue"][0]
    name, commit = job["platform"], job["commit"]
    if job["attempts"] > RETRIES:
        state["queue"].pop(0)
        no_release(state, job, "its build was stopped again and again")
        tell(f"⚠️ BrewCurve {name} build of {commit[:7]} was stopped {job['attempts']} times, giving up. "
             f"Again: python3 {AUTO}/auto.py build {commit[:7]} {name}")
        return True
    number, version, begin = state["next_build"], "?", time.time()
    try:
        version = prepare(job)
    except Wait:
        raise
    except subprocess.TimeoutExpired as e:   # the disk was too busy, nothing is wrong with the commit: again in the next round
        job["attempts"] += 1
        raise Wait("preparing took too long, trying again") from e
    except (subprocess.SubprocessError, OSError, RuntimeError) as e:
        state["queue"].pop(0)
        no_release(state, job, "its build could not be prepared")
        detail = (getattr(e, "stderr", "") or str(e)).strip()[-300:]
        tell(f"⚠️ BrewCurve {name} build of {commit[:7]} could not be prepared: {detail}")
        return True
    state["next_build"] += 1
    job["attempts"] += 1
    state["running"] = {**job, "version": version, "build": number, "started": round(begin)}
    write_json(STATE, state)
    log(f"building {name} {version} ({number}) from {commit[:7]}, attempt {job['attempts']}")
    code, aborted, output = run_build(job, version, number)
    state["running"] = None
    if code in (BUSY, NO_ROOM):
        job["attempts"] -= 1
        raise Wait("another build is running" if code == BUSY else "run.sh: too little space")
    result = finish(job, version, number, time.time() - begin, code, aborted, output)
    code = code or result["result"] == "failed"
    log(f"{name} {version} ({number}): {result['result']} after {result['seconds']} s")
    if aborted:
        return False                        # stays first in the queue, the next round tries again
    state["queue"].pop(0)
    if job.get("release") and not code:
        state["releases"].append({"commit": commit, "platform": name, "attempts": 0})
    if code:
        no_release(state, job, "its build failed")
        tell(f"⚠️ BrewCurve {name} build {version} ({number}) of {commit[:7]} failed: {result['error'][:500]}")
    return True


def waits(state, why, now=None):
    """Says once per cause that a release has been waiting for long. Quiet hours and a pause are meant to be, they don't count."""
    now = time.time() if now is None else now
    if not state["releases"] and not any(j.get("release") for j in state["queue"]):
        return
    waiting = state["waiting"] = state["waiting"] or {"told": []}
    cause = None if why in (PAUSE, NIGHT) else re.sub(r"[\d.]+", "#", why)
    if waiting.get("cause") != cause:
        waiting.update(cause=cause, since=round(now))
    if cause and cause not in waiting["told"] and now - waiting["since"] >= TELL_AFTER_S:
        waiting["told"].append(cause)
        tell(f"⏳ BrewCurve: the next release has been waiting for {(now - waiting['since']) / 60:.0f} min: {why}. It goes on by itself.")


def goes_on(state):
    told = (state["waiting"] or {}).get("told")
    state["waiting"] = None
    if told:
        tell("▶️ BrewCurve: the waiting release goes on")


def round_():
    state = load()
    if state["running"]:                    # the server or this program was stopped in the middle: counts as an attempt
        log(f"the last build was interrupted: {state['running']['platform']} {state['running']['commit'][:7]}")
        state["running"] = None
    if not PAUSED.exists():
        try:
            look_for_commits(state)
        except (subprocess.SubprocessError, OSError) as e:
            log(f"main not readable: {(getattr(e, 'stderr', '') or str(e)).strip()[-200:]}")
    job = next((j for j in state["releases"] if j["attempts"]), None)
    if job and UPLOADING.exists():          # the server went down during an upload
        state["releases"].remove(job)
        state["released"] = [*state["released"], released_as(job["commit"], platform(job))][-50:]
        state["release_error"] = f"{LABEL[platform(job)]}: upload of {job['commit'][:7]} was interrupted, releases are halted"
        tell(f"⚠️ BrewCurve {state['release_error']}")
    write_json(STATE, state)
    while may_release(state) or state["queue"]:
        why = reason_to_wait() or short_of_memory(platform(may_release(state) or state["queue"][0]))
        try:
            if why:
                raise Wait(why)
            if not (state["waiting"] or {}).get("inside"):
                goes_on(state)
            if may_release(state):          # before the next build, so the releases keep the order of the merges
                release_next(state)
                done = True
            else:
                done = build_next(state)
            goes_on(state)
        except Wait as e:
            waits(state, str(e))
            if state["waiting"]:            # turned back by the build or the release itself: only its end shows that it goes on
                state["waiting"]["inside"] = not why
            log(f"{len(state['queue'])} builds, {len(state['releases'])} releases waiting: {e}")
            break
        finally:
            write_json(STATE, state)
        if not done:
            break


def show():
    state = load()
    print("paused" if PAUSED.exists() else "active", f"| main seen up to {(state['seen'] or '-')[:7]} | next build number {state['next_build']}")
    print("releases:", "halted, look at the last release, then publish-on" if UPLOADING.exists() else
          ", ".join(f"{LABEL[n]} {'on' if publishing(n) else 'off'}" for n in ("ios", "android")),
          *(f"| waiting: {platform(r)} {r['commit'][:7]}" for r in state["releases"]), *([f"| last one {state['released'][-1].split()[-1][:7]}"] if state["released"] else []))
    if state["release_error"]:
        print("release problem:", state["release_error"])
    if state["running"]:
        r = state["running"]
        print(f"running: {r['platform']} {r['version']} ({r['build']}) {r['commit'][:7]}, {(time.time() - r['started']) / 60:.0f} min")
    for job in state["queue"][1 if state["running"] else 0:]:       # the running one stays first until it is done
        print(f"queued:  {job['platform']} {job['commit'][:7]}, attempts {job['attempts']}")
    if state["queue"] and not state["running"]:
        print("waiting:", reason_to_wait() or short_of_memory(state["queue"][0]["platform"]) or "next round of the timer")
    for file in sorted(RESULTS.glob("*/*/status.json"), key=lambda f: int(f.parent.name.split("-")[0])):
        r = json.loads(file.read_text(encoding="utf-8"))
        print(f"{r['result']:<8} {r['platform']:<8} {r['version']} ({r['build']}) {r['commit'][:7]} {r['seconds']} s  {file.parent}")


def by_hand(commit, name):
    """Under the lock: puts a commit of main into the queue, whatever its paths say."""
    tip, state = fetch(), load()
    state["seen"] = state["seen"] or tip
    if commit == "main":
        commit = next(c for c in git("rev-list", "--first-parent", "-50", tip).split() if platforms(c))
    commit = git("rev-parse", "--verify", f"{commit}^{{commit}}").strip()
    try:
        git("merge-base", "--is-ancestor", commit, tip)
    except subprocess.CalledProcessError:
        sys.exit("this commit is not on main")
    enqueue(state, commit, [name] if name else platforms(commit) or list(APP))
    write_json(STATE, state)


def publish_on(name="ios"):
    """Under the lock. What is on main by now is built at most, only later commits are released."""
    state = load()
    look_for_commits(state)
    for job in state["queue"]:
        job["release"] = job.get("release", False) and job["platform"] != name
    state["releases"], state["release_error"] = [j for j in state["releases"] if platform(j) != name], None
    write_json(STATE, state)
    if UPLOADING.exists():
        os.replace(UPLOADING, BASE / "logs" / f"uploading-{dt.datetime.now():%Y%m%d-%H%M%S}.txt")
    switch(name).touch()
    print(f"{LABEL[name]} releases are on for commits after {state['seen'][:7]}")


def main():
    parser = argparse.ArgumentParser(description="Builds new commits on BrewCurve's main branch .")
    parser.add_argument("action", choices=["run", "status", "pause", "resume", "build", "publish-on", "publish-off"])
    parser.add_argument("commit", nargs="?")
    parser.add_argument("platform", nargs="?", choices=list(APP))
    a = parser.parse_args()
    if a.action.startswith("publish") and (a.commit or "ios") not in APP:
        parser.error("ios or android?")
    if a.action == "status":
        show()
    elif a.action == "pause":
        PAUSED.touch()
        print("paused: a running build still finishes, nothing more is published (an upload that has begun ends normally)")
    elif a.action == "publish-off":
        switch(a.commit or "ios").unlink(missing_ok=True)
        print(f"{LABEL[a.commit or 'ios']} releases are off (an upload that has begun ends normally)")
    elif a.action == "resume":
        PAUSED.unlink(missing_ok=True)
        print("active")
    else:
        with open(AUTO / ".lock", "w", encoding="utf-8") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                sys.exit(0 if a.action == "run" else "a round is running, try again later")
            if a.action == "run":
                round_()
            elif a.action == "publish-on":
                publish_on(a.commit or "ios")
            else:
                by_hand(a.commit or parser.error("which commit?"), a.platform)


if __name__ == "__main__":
    main()
