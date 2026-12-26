# BrewCurve

Three separate apps with the same features: iOS (Swift, `BrewCurve/`), Android (Kotlin, `android/`) and web (TypeScript, `web/`).
Which file does what on each platform, and which features are missing where: [docs/ai-parity-guide.md](docs/ai-parity-guide.md).

## What a merge does

- A merge to `main` that changes the iOS or Android app is a public release, built by the owner's home server. The web app is
  served by Cloudflare.
- `Shared/recipes.json` reaches installed apps without an app update.
- Android can't go back to a lower version. Repair a bad release with a new one.

## Commits and release notes

- `feat` is a minor release, `!` a major one, anything else a patch.
- The `feat`, `fix` and `perf` subjects become the release notes that users read in the app: say what changed for them, without a
  period at the end. With the scope `ios`, `android` or `web` (`fix(android): …`) a line only shows up there. To write the notes
  by hand, change [RELEASE_NOTES.md](RELEASE_NOTES.md) in the same pull request.

## Checks

Run the ones for what you changed. Always run the web tests after changing a visible text: they check all three apps.

```bash
cd web && npm ci && npm test && npm run build

./android/gradlew -p android testDebugUnitTest lintDebug     # needs ANDROID_HOME or android/local.properties

xcodegen generate                                            # a Mac, or simbox on Linux: see README.md
xcodebuild test -project BrewCurve.xcodeproj -scheme BrewCurve -destination 'platform=iOS Simulator,name=iPhone 17'
```

The iOS UI tests only run when the pull request gets the label `ui-tests`. For a change to iOS screens, set it once before merging.

A red iOS check that says "The job was not acquired by Runner" never ran. That is no failed test, and no passed one either.
Say what you couldn't test, above all with real scales and machines.

## Logic exists more than once

- `android/shared` is Kotlin for Android. iOS only uses `WeightCleanup` from it, everything else has a twin in Swift, and the web
  app has its own copy. A change in behaviour belongs in all three, with the same numbers and tests.
- Brew tips must match word for word. After changing `Shared/advice.json` or a tip:
  `cd web && UPDATE_CASES=1 npx vitest run tests/advice.test.ts`, then read the diff of `scripts/advice-cases.json`.
- A new stored field needs a safe default on every platform and an entry in [docs/data-formats.md](docs/data-formats.md), also
  where it isn't shown. Otherwise the next backup or Git sync loses it.

## Texts

Every visible text goes through `tr("English text")`, with the German one in `Shared/lang/de.json`. Rules:
[docs/languages.md](docs/languages.md).

## Privacy and security

No analytics, no accounts, no new permissions or hosts without asking the owner. Imported files and Bluetooth data are
untrusted. Never commit keys. Rules: [docs/security.md](docs/security.md).

## Leave alone

- `BrewCurve.xcodeproj` is generated from `project.yml` and ignored by git.
- `Shared/whats-new.json` is a placeholder that the release build fills.
- Season pictures: change `art/season/*.svg`, then run `scripts/season-art.py`.
- The names `BrewLog` (Swift module), `com.brewlog.app` and `brewlog://`: saved data, widgets and links depend on them.
- No two files with the same name and package in `android/app` and `android/shared`: the classes collide and the app crashes.
- `docs/superpowers/` and `docs/gemini-android-parity.md` describe work that is largely done. They are no to-do lists.
