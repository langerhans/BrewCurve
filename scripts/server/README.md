# Release scripts for a build server

These scripts build BrewCurve on a Linux server and release it: every new commit on `main` that changes an app is built, its unit tests run, and
only when all of them pass does the app go out (Android APK in the GitHub release, iOS IPA in the release and the `sidestore` branch).

**The server does not run these files from the repository.** Whoever runs a server reads a change here and copies it over by hand. A merge
alone changes nothing on any server, because the scripts in `auto/` handle the signing key and the GitHub token. The other way round, a change made
on the server belongs here too.

## Parts

| File | What it does | Sees key or token |
|---|---|---|
| `auto/auto.py` | Looks for new commits on `main`, builds them, starts the releases | no |
| `auto/publish-ios.py` | Builds one commit for the iPhone, runs the unit tests in a simulator, releases it | token |
| `auto/publish-android.py` | Builds and tests one commit, signs the APK in a container without network, compares it with the public one, releases it | both |
| `auto/config.py` | Reads the server's settings | only their paths |
| `bin/run.sh` | Runs one command in the build container: no rights, 4 CPUs, 7 GB, a watchdog for memory and disk space | no |
| `bin/*-build.sh`, `bin/ios-check.sh`, `bin/sim-*.sh` | What runs inside the container | no |

The build container runs code from the repository, so it never sees the key, the token or the settings, and what it writes is not trusted:

- Of the checkout it can change the files, but not `.git`: git runs there outside the container afterwards, and a filter or hook in its settings
  would run as the server's user.
- The SDK and the other tools are read-only. `home/` is an overlay: changes are thrown away after each run, so a build can't leave a changed
  compiler for the next one.
- The caches of Gradle (`gradle/`, but not its `init.d/`) and Kotlin (`home/.konan`) stay writable for all builds.
- What it makes goes to `box/out`. A link there, or in the checkout, is not followed. Logs, states and results of the server are out of its sight.

`auto/test_isolation.py` runs a hostile build against all this. `config.py` refuses key and token paths below `base`.

### Which scripts of the repository see the token

Scripts of the commit that is released run in containers, never on the server itself:

| Script | Container | Token | Key |
|---|---|---|---|
| `scripts/release-notes.sh` for Android, `next-version.sh`, `version-code.sh`, `whats-new.sh` and their tests | no network, read-only | no | no |
| `scripts/sidestore-publish.sh`, and what it calls: `release-notes.sh`, `sidestore_source.py` | network; sees only the clone, the IPA and `gh` | **yes** | no |

So a change to `sidestore-publish.sh`, `sidestore_source.py` or `release-notes.sh` deserves a close look before it is merged: with the token it can write
to this repository. For Android, `publish-android.py` itself calls `gh`.

Only `main` is built. Pull requests and forks are not. `[skip ci]` in a commit message and commits that only change Markdown files are left out.

## Android: debug or release build

If the commit has `scripts/build-release-apk.sh`, `bin/android-build.sh` runs it after the unit tests and takes the one APK it leaves in `build/`.
Otherwise it runs `assembleDebug`. The script gets `VERSION_CODE`, `VERSION_NAME`, `RELEASE_REPO` and `GRADLE_OPTS` from the environment and has no key.
Before it starts, the Gradle and Kotlin processes of the unit tests are ended: together with R8 they took 6.6 GB instead of 5.5 GB. An Android build waits
until 7 GB of memory are free (`ANDROID_MEMORY_MB`), so that the watchdog doesn't stop it in the middle. Afterwards the APK is signed outside the container. Package name, version, `minSdk` and certificate must match before anything is uploaded, and a
debuggable APK is refused when the script exists.

## Setting it up

1. Copy `auto/` and `bin/` into a folder of the server, the `base`.
2. Copy `config.example.json` to `~/.config/brewcurve-server.json` (or set `BREWCURVE_SERVER_CONFIG`), `chmod 600`, and fill it in:

| Setting | Meaning |
|---|---|
| `base` | Folder of the builds: `auto/`, `bin/`, the checkouts, `home/`, `gradle/`, `sdk/` and other tools; `box/`, `logs/` and the rest appear by themselves |
| `room_mb` | Disks and how many MB must stay free on them while something is built |
| `min_free_gb` | No build starts with less space than this below `base` |
| `quiet_hours` | Times in which no build starts |
| `wait_for_scripts` | File names of programs that keep the disks busy; builds wait for them |
| `wait_for_video` | Whether builds wait while `ffmpeg` converts a video |
| `notify` | Program and arguments that get a message on standard input, or `[]` |
| `checkouts` | Folders below `base` with a clone each, for builds by hand and the simulator tests |
| `work_dir` | Folder for releases in progress, outside `base` |
| `token_file` | File with a fine-grained GitHub token for this repository only (contents: read and write), mode 600 |
| `key_dir` | Folder with `release.p12`, `storepass`, `keypass` and `alias`, mode 700, files 600 |
| `signing_tools` | Folder with Google's `apksigner.jar`, `aapt2` and `libc++.so`; their checksums are in `publish-android.py` |

3. Run `auto.py run` every few minutes, for example with a systemd timer. Releases stay off until `auto.py publish-on ios` or `publish-on android`.

The build image, the Android SDK and the iOS tools are not part of this folder.

By hand: `publish-android.py COMMIT --dry-run` and `publish-ios.py COMMIT --dry-run` do everything but publish.

## Tests

```sh
cd scripts/server/auto
python3 -m unittest
```

They use temporary folders and made-up keys. Some start small containers, so they need Docker and the build image
(`brewcurve-ios:local`).
