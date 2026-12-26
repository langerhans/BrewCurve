#!/usr/bin/env python3
"""Builds the Android app of one merge commit on this server and publishes it like GitHub's android.yml.

  publish-android.py COMMIT --dry-run   builds, tests and checks for real, signs, "publishes" into local test repositories; needs no token.
                                        Without the release key it signs with a throw-away one
  publish-android.py COMMIT             the same, then the APK in the release v<version>. Nothing is committed

The APK is built in the build container without the key and signed afterwards in a container of its own: no network, only the key and the
APK, and Google's apksigner from a folder of its own, where no build can reach it. Nothing goes out unless all unit tests pass.
The key lies in the folder "key_dir" of the server's settings (mode 700; release.p12, storepass, keypass, alias with mode 600).
The versionCode comes from the version (scripts/version-code.sh). auto.py calls this with --automatic once publish-on android was given.
"""
import argparse
import importlib.util
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("publish_ios", Path(__file__).resolve().with_name("publish-ios.py"))
ios = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ios)
auto, Stop, Again, REPO = ios.auto, ios.Stop, ios.Again, ios.REPO

KEY = Path(auto.SETTINGS["key_dir"])
KEY_FILES = ("release.p12", "storepass", "keypass", "alias")
TOOLS = Path(auto.SETTINGS["signing_tools"])
TOOL_SUMS = {"apksigner.jar": "2defad215d7ff52968a409cde528cdaef7918b115e276b8e3378ca7a178e4180",     # Google's build tools 37.0.0
             "aapt2": "0f1c0e560f99db510a76ebc99ad5c3e68438f62e8e8617018a716ca4a589a699",
             "libc++.so": "9d4c9036e8eca07cb7cf161128c362e8e5550ede7cd7f99078d559c14a5fdf9a"}
IMAGE = "eclipse-temurin:17-jdk"
CHECKOUT = auto.SETTINGS["checkouts"]["android"]      # what the build container works in when started by hand
PACKAGE = "com.brewlog.app"
MEMORY_WAIT_S = 30 * 60
RELEASE_BUILD = "scripts/build-release-apk.sh"      # android-build.sh runs it when the commit has it, otherwise assembleDebug


def key_folder(path=KEY):
    """The folder with the release key, or None when there is none yet."""
    if not (path / "release.p12").exists():
        return None
    for entry in (path, *(path / name for name in KEY_FILES)):
        try:
            info = entry.lstat()
        except FileNotFoundError:
            raise Stop(f"{entry} is missing") from None
        if stat.S_ISLNK(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) & 0o077:
            raise Stop(f"{entry} must belong to this user alone (folder 700, files 600)")
    return path


def check_tools():
    for name, want in TOOL_SUMS.items():
        if ios.sha256((TOOLS / name).read_bytes()) != want:
            raise Stop(f"{TOOLS / name} is not Google's file")


def contained(mounts, *command):
    """A container without network and rights that sees only the given folders: {folder: (where, "ro"|"rw")}."""
    volumes = [x for folder, (where, mode) in mounts.items() for x in ("-v", f"{folder}:{where}:{mode}")]
    done = subprocess.run(["docker", "run", "--rm", "--network", "none", "--user", "1000:1000", "--read-only", "--cap-drop", "ALL",
                           "--security-opt", "no-new-privileges", "--memory", "1g", "--cpus", "2", "--pids-limit", "256", "--tmpfs", "/tmp",
                           *volumes, IMAGE, *command], capture_output=True, text=True, timeout=600, check=False)
    if done.returncode:
        raise Stop(f"{command[0]} failed: {(done.stderr or done.stdout).strip()[-600:]}")
    return done.stdout


def throwaway_key(folder):
    """For a dry run without the release key."""
    folder.mkdir(mode=0o700)
    for name, text in (("storepass", "dry-run-only"), ("keypass", "dry-run-only"), ("alias", "test")):
        (folder / name).write_text(text, encoding="utf-8")
    contained({folder: ("/key", "rw")}, "keytool", "-genkeypair", "-keystore", "/key/release.p12", "-storetype", "PKCS12", "-storepass:file", "/key/storepass",
              "-alias", "test", "-keyalg", "RSA", "-keysize", "2048", "-validity", "2", "-dname", "CN=Dry run")
    return folder


def badging(apk):
    """What an APK says about itself."""
    out = contained({TOOLS: ("/tools", "ro"), apk.parent: ("/apk", "ro")}, "env", "LD_LIBRARY_PATH=/tools", "/tools/aapt2", "dump", "badging", f"/apk/{apk.name}")
    found = re.match(r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", out)
    lowest = re.search(r"^(?:minSdkVersion|sdkVersion):'(\d+)'", out, re.M)
    if not found or not lowest:
        raise Stop(f"{apk.name} is not a readable APK")
    return {"package": found[1], "code": int(found[2]), "version": found[3], "min_sdk": int(lowest[1]),
            "debuggable": bool(re.search(r"^application-debuggable", out, re.M))}


def fingerprint(apk):
    """The one certificate an APK is signed with, checked the way Android does."""
    out = contained({TOOLS: ("/tools", "ro"), apk.parent: ("/apk", "ro")}, "java", "-jar", "/tools/apksigner.jar", "verify", "--print-certs", f"/apk/{apk.name}")
    found = set(re.findall(r"certificate SHA-256 digest: ([0-9a-f]{64})", out))
    if len(found) != 1:
        raise Stop(f"{apk.name} carries {len(found)} certificates")
    return found.pop()


def sign(source, target, key):
    """Replaces the build machine's debug signature by the release key's, scheme v2 like GitHub's APKs."""
    alias = (key / "alias").read_text(encoding="utf-8").strip()
    out = target.parent / "signed"
    out.mkdir()
    contained({TOOLS: ("/tools", "ro"), key: ("/key", "ro"), source.parent: ("/in", "ro"), out: ("/out", "rw")}, "java", "-jar", "/tools/apksigner.jar", "sign",
              "--ks", "/key/release.p12", "--ks-key-alias", alias, "--ks-pass", "file:/key/storepass", "--key-pass", "file:/key/keypass",
              "--v1-signing-enabled", "false", "--v2-signing-enabled", "true", "--v3-signing-enabled", "false", "--v4-signing-enabled", "false",
              "--out", f"/out/{target.name}", f"/in/{source.name}")
    os.replace(out / target.name, target)


def check_with_script(repo, work, apk, pin):
    """The repository's own check (scripts/android-signing.sh); pin replaces the certificate in a dry run with a throw-away key."""
    copy = work / "check"
    (copy / "scripts").mkdir(parents=True)
    (copy / "android").mkdir()
    shutil.copy(repo / "scripts/android-signing.sh", copy / "scripts")
    (copy / "android/signing-cert.sha256").write_text(pin + "\n", encoding="utf-8")
    (copy / "bin").mkdir()
    (copy / "bin/apksigner").write_text('#!/bin/sh\nexec java -jar /tools/apksigner.jar "$@"\n', encoding="utf-8")
    (copy / "bin/apksigner").chmod(0o755)
    print(contained({TOOLS: ("/tools", "ro"), copy: ("/src", "ro"), apk.parent: ("/apk", "ro")}, "sh", "-c",
                    f'PATH=/src/bin:$PATH exec bash /src/scripts/android-signing.sh check "/apk/{apk.name}"').strip())


def all_releases():
    return json.loads(ios.get(f"https://api.github.com/repos/{REPO}/releases?per_page=100"))


def newest_apk(releases):
    """(version, asset) of the newest release that has an APK; not every release has one."""
    found = [(r["tag_name"].removeprefix("v"), a) for r in releases if not r["draft"] for a in r["assets"]
             if a["name"].endswith(".apk") and a["state"] == "uploaded"]
    if not found:
        raise Stop("no release on GitHub has an APK to compare with")
    return max(found, key=lambda x: ios.number(x[0]))


def public_apk(releases, work):
    """The APK installed apps came from. Without it nothing can be compared, so nothing is published."""
    version, asset = newest_apk(releases)
    try:
        data = ios.get(asset["browser_download_url"], 300)
    except OSError as e:
        raise Again(f"the public APK {asset['name']} can't be downloaded ({e}), so the new one can't be compared") from e
    if len(data) != asset["size"] or asset.get("digest") not in (None, f"sha256:{ios.sha256(data)}"):
        raise Again(f"the public APK {asset['name']} did not arrive complete, so the new one can't be compared")
    (work / "public").mkdir()
    apk = work / "public/public.apk"
    apk.write_bytes(data)
    found = {**badging(apk), "certificate": fingerprint(apk)}
    if found["version"] != version:
        raise Stop(f"the APK in release {version} says it is {found['version']}")
    auto.log(f"public APK: {found}")
    return found


def version_code(repo, version, branch=None):
    """scripts/version-code.sh of the commit; a dry run may take it from a branch where it is not merged yet."""
    file = "scripts/version-code.sh"
    if not (repo / file).exists():
        if not branch:
            raise Stop(f"this commit has no {file} yet")
        auto.git("fetch", "-q", "--depth", "1", "origin", branch, folder=repo)
        for name in (file, "scripts/test-version-code.sh"):
            (repo / name).write_text(auto.git("show", f"FETCH_HEAD:{name}", folder=repo), encoding="utf-8")
            (repo / name).chmod(0o755)
        auto.log(f"{file} comes from {branch}")
    auto.script(repo, {}, "bash", "scripts/test-version-code.sh")
    return int(auto.script(repo, {}, "bash", file, version))


def test_result(text):
    """How many unit tests passed, from android-build.sh's check of the result files."""
    found = re.search(r"^OK   unit tests: (\d+) tests, (\d+) failures, (\d+) errors, (\d+) skipped$", text, re.M)
    if not found or not int(found[1]) or int(found[2]) or int(found[3]):
        raise Stop("the unit tests did not all pass:\n" + "\n".join(text.strip().splitlines()[-15:]))
    return int(found[1])


def build_apk(commit, repo, target, args):
    """Unit tests and APK in the capped container, without any key; returns version and versionCode."""
    if not args.automatic:
        auto.SOURCE["android"] = CHECKOUT
    auto.fetch()
    while True:
        begin = time.time()
        while auto.other_build() or auto.moving() or auto.short_of_memory("android"):
            if time.time() - begin > MEMORY_WAIT_S and not auto.other_build() and (why := auto.short_of_memory("android")):
                raise Again(why)
            time.sleep(10)
        version = auto.prepare({"commit": commit, "platform": "android"})
        code = version_code(repo, version, args.code_from)
        auto.log(f"testing and building {version} ({code}) from {commit[:7]}")
        result, aborted, output = auto.run_build({"platform": "android"}, version, code)
        if result != auto.BUSY:
            break
    if aborted or result in (auto.NO_ROOM, 124, 137):
        raise Again(f"the build was stopped ({aborted or result}), see {output}")
    text = output.read_text(encoding="utf-8", errors="replace")
    if result:
        errors = [x for x in text.splitlines() if re.search(r"^e: |FAILED|error:|MISSING|AssertionError|ComparisonFailure", x)]
        raise Stop(f"tests or build failed (exit code {result}), see {output}:\n" + "\n".join(errors[:30] or text.strip().splitlines()[-15:]))
    print("\n".join(x for x in text.splitlines() if x.startswith("OK ")))
    auto.log(f"all {test_result(text)} unit tests passed")
    auto.take(auto.OUT / f"BrewCurve-{version}-{code}-linux.apk", target)
    return version, code


def check_kind(new, repo):
    """A commit with the script for the small release build must not go out as a debug build."""
    if (repo / RELEASE_BUILD).exists() and new["debuggable"]:
        raise Stop(f"{RELEASE_BUILD} was to make a release build, but the APK is debuggable")


def check_public(new, public, commit, releases, dry):
    """An installed app must accept the APK as its update, and the release must be this commit's (iOS may have made it)."""
    changed = {k: (public[k], new[k]) for k in ("package", "certificate", "min_sdk") if new[k] != public[k]}
    if changed:
        if not dry:
            raise Stop(f"not the same app as the public one: {changed}")
        auto.log(f"a real run would stop here, not the same as the public APK: {changed}")
    out = [r["tag_name"].lstrip("v") for r in releases if any(a["name"].endswith(".apk") for a in r["assets"])]
    newest = max([*out, public["version"]], key=ios.number)
    if ios.number(new["version"]) <= ios.number(newest) or new["code"] <= public["code"]:
        if not dry:
            raise Stop(f"{new['version']} ({new['code']}) is not newer than what is published ({newest}, {public['code']})")
        auto.log(f"a real run would stop here, {newest} ({public['code']}) is out already")
    for r in releases:
        if r["tag_name"] == f"v{new['version']}" and commit not in (r.get("body") or "") + r["target_commitish"]:
            raise Stop(f"the release {r['tag_name']} belongs to another commit")


def release(env, repo, commit, version, apk):
    """The APK in the release v<version>, which iOS may have made already. The commit's own script runs in a container, without the token."""
    tag, notes = f"v{version}", auto.script(repo, {}, "bash", "scripts/release-notes.sh", commit).strip()
    print(notes)
    seen = subprocess.run(["gh", "release", "view", tag, "--repo", REPO], env=env, cwd="/", capture_output=True, check=False, timeout=120)
    if seen.returncode:
        ios.run(["gh", "release", "create", tag, "--title", f"BrewCurve {version}", "--notes", f"{notes}\n\n<!-- commit: {commit} -->",
                 "--target", commit, "--repo", REPO], env, "/")
    ios.run(["gh", "release", "upload", tag, str(apk), "--clobber", "--repo", REPO], env, "/")


def rehearse(work, repo, commit, version, apk):
    fake = work / "fake"
    fake.mkdir()
    (fake / "gh").write_text(ios.FAKE_GH, encoding="utf-8")
    (fake / "gh").chmod(0o700)
    env = ios.environment(work, commit, "dry-run-no-token", "file:///nowhere")
    env.update(PATH=f"{fake}:{env['PATH']}", FAKE_GH_DIR=str(fake))
    release(env, repo, commit, version, apk)
    print((fake / "calls").read_text(encoding="utf-8").strip())
    if ios.sha256((fake / "uploaded.ipa").read_bytes()) != ios.sha256(apk.read_bytes()):
        raise Stop("the uploaded APK is not the signed one")


def github_is_out(commit):
    """GitHub's Android workflow must neither be at work on main nor have released this commit."""
    url = f"https://api.github.com/repos/{REPO}/actions/workflows/android.yml/runs?branch=main&per_page=30"
    for r in json.loads(ios.get(url))["workflow_runs"]:
        if r["event"] != "pull_request" and (r["status"] != "completed" or r["head_sha"] == commit and r["conclusion"] == "success"):
            raise Stop(f"GitHub's Android run {r['run_number']} on main is {r['conclusion'] or r['status']}; nothing was published")


def publish(work, repo, commit, version, code, apk, token):
    url = f"https://github.com/{REPO}.git"
    env = ios.environment(work, commit, token, url)
    auto.UPLOADING.write_text(f"Android {version} ({code}) from {commit}\n", encoding="utf-8")
    release(env, repo, commit, version, apk)
    if ios.sha256(ios.get(f"https://github.com/{REPO}/releases/download/v{version}/{apk.name}", 300)) != ios.sha256(apk.read_bytes()):
        raise Stop("published, but the public download is not the signed APK")
    auto.UPLOADING.unlink()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("commit")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--automatic", action="store_true", help="for auto.py: stops when publishing is paused or switched off")
    parser.add_argument("--code-from", metavar="BRANCH", help="dry run only: take scripts/version-code.sh from this branch if main lacks it")
    parser.add_argument("--without-apk", action="store_true", help="dry run only: as if BrewCurve.apk were already gone from the repository")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9a-f]{7,40}", args.commit):
        raise Stop("give the merge commit as a hash")
    if (args.code_from or args.without_apk) and not args.dry_run:
        raise Stop("--code-from and --without-apk are for dry runs")
    token = None if args.dry_run else ios.read_token()
    key = key_folder()
    if not key and not args.dry_run:
        raise Stop(f"the release key is missing in {KEY}")
    check_tools()
    parent = Path(auto.SETTINGS["work_dir"])     # not below base, which the build container sees
    parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with ios.alone(args), tempfile.TemporaryDirectory(dir=parent) as folder:
        if auto.UPLOADING.exists() and not args.dry_run:
            raise Stop(f"an upload did not end well, look at {auto.UPLOADING} first")
        work = Path(folder)
        repo = work / "repo"
        commit = ios.clone(repo, args.commit)
        if args.without_apk:
            (repo / "BrewCurve.apk").unlink(missing_ok=True)
        pin = re.sub(r"[:\s]", "", (repo / "android/signing-cert.sha256").read_text(encoding="utf-8")).lower()
        if token:
            ios.check_token(work, token)
        public = public_apk(all_releases(), work)
        (work / "built").mkdir()
        (work / "out").mkdir()
        built = work / "built/app.apk"
        version, code = build_apk(commit, repo, built, args)
        apk = work / f"out/BrewCurve-{version}.apk"
        if key:
            sign(built, apk, key)
        else:
            auto.log("no release key yet: signing with a throw-away one")
            sign(built, apk, throwaway_key(work / "key"))
            pin = fingerprint(apk)
        check_with_script(repo, work, apk, pin)
        new = {**badging(apk), "certificate": fingerprint(apk)}
        auto.log(f"new APK:    {new}")
        if (new["package"], new["code"], new["version"]) != (PACKAGE, code, version):
            raise Stop("the APK is not what was to be built")
        check_kind(new, repo)
        check_public(new, public, commit, all_releases(), args.dry_run)
        if args.dry_run:
            rehearse(work, repo, commit, version, apk)
        else:
            github_is_out(commit)
            ios.may_publish(args, "android")
            publish(work, repo, commit, version, code, apk, token)
        print(f"{'DRY RUN OK, nothing published' if args.dry_run else 'PUBLISHED'}: BrewCurve {version} ({code}) for Android, "
              f"{apk.stat().st_size} bytes, SHA-256 {ios.sha256(apk.read_bytes())}")


if __name__ == "__main__":
    ios.guarded(main)
