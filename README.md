# BrewCurve

BrewCurve is a pour-over and espresso companion: it guides the brew, records it, and tells you what to change next time. It runs on iPhone, [Android](android/README.md) and the [web](web/README.md). It reads BOOKOO Themis Mini and Timemore Black Mirror Dot scales and the BOOKOO Espresso Monitor, and connects to Decent DE1, La Marzocco and GaggiMate machines. Manual machines work with just a scale. The app speaks English and German.

| Getting ready | Brewing | What to try next |
| :---: | :---: | :---: |
| <img src="docs/screenshots/getting-ready.png" width="220" alt="Weighing the beans before the pour"> | <img src="docs/screenshots/pouring.png" width="220" alt="Guided pour with live weight and flow"> | <img src="docs/screenshots/next-time.png" width="220" alt="Tips for the next cup"> |

| Beans | Recipe | Widgets |
| :---: | :---: | :---: |
| <img src="docs/screenshots/beans.png" width="220" alt="Bean shelf with a frozen bag"> | <img src="docs/screenshots/recipe.png" width="220" alt="Recipe with its taste profile"> | <img src="docs/screenshots/widgets.png" width="220" alt="Home screen widgets"> |

## Features

### Brewing

- Weigh the beans first; the recipe scales to what you weighed.
- The timer starts with your first pour.
- Sounds, spoken prompts and 3-2-1 start lights announce pour-over steps.
- A live graph shows weight and flow against the recipe, also full screen (iOS, Android).
- An animation shows whether to pour in circles or straight.
- Quick weigh gives you a scale and timer without saving anything.
- A Live Activity (iOS) or notification (Android) follows along from "Start brew". The brew goes on while you use another app.

### Recipes and gear

- Over 20 built-in recipes, updated online, including Hario Switch and espresso.
- Make your own recipes and share them as [files](docs/data-formats.md).
- Set up brewers, filters and grinders; grind settings use your grinder's scale.

### Espresso

- A shot screen with time, yield, ratio, flow, pressure and first drops.
- Stops GaggiMate and Decent shots near the target yield.
- Control GaggiMate or Decent DE1, or [La Marzocco](docs/la-marzocco-protocol.md) through your account (iOS, Android).
- Milk weighing (iOS) and a smart plug switched through Shortcuts (iOS).

### Beans

- Track roast date, weight left and photo, or scan the bag label (iOS, Android).
- See the two weeks of resting time; mark frozen bags so they stop ageing.
- "For today" suggests which open bag to brew, and why.
- Enter the price of a bag to see what a cup costs (iOS, Android).
- Each bean takes a color from its photo (iOS, Android).

### Taste feedback

- Rate a cup by tapping or sliding the stars, and tag what was off.
- Get concrete advice, such as how many clicks finer to grind.
- See which grind tasted best so far for each bean (iOS, Android).
- It runs on your device by [fixed rules](docs/brew-tips.md), without AI, and learns from your earlier ratings.

### Journal and data

- Every brew is saved with its curve; edit it or brew it again.
- Deleted brews can be restored for 30 days.
- Compare two brews: both curves in one chart and what was different (iOS, Android).
- Statistics cover trends, your best beans and recipes, and espresso shots.
- Back up to one file, or to your own Git repository (iOS, Android).
- Import your Beanconqueror history.

### Extras

- Two-column layout on unfolded foldables and tablets (Android).
- Water recipes, a grind converter and an optional extraction calculator.
- Home screen widgets (iOS, Android) and lock screen widgets (iOS).
- A review reminder after brewing (iOS, Android).
- A seasonal look that follows the date and can be switched off.

## Install

### iPhone (AltStore)

Needs iOS 17+ and **AltStore Classic** (not AltStore PAL); a free Apple ID is enough.

1. Set up AltStore Classic from [altstore.io](https://altstore.io).
2. In **Browse → Sources → +**, add `https://raw.githubusercontent.com/proelio57/BrewCurve/sidestore/source.json`
3. Install **BrewCurve**. Updates appear under **My Apps**.

With a free Apple ID, refresh the app every 7 days. Details: [docs/altstore.md](docs/altstore.md).

### Android

Needs Android 8.0+. Download the `.apk` from the [releases page](https://github.com/proelio57/BrewCurve/releases) (the newest release that has one) and open it.

From 3.3.1 on, updates install over the app, also from **Settings → About & Updates**. Coming from 3.3.0 or older, do this once: export a backup, uninstall, install the new version and import the backup.

### Web

An installable PWA that works offline; hosting is described in [web/README.md](web/README.md). The scale needs Chrome or Edge, or Bluefy on iPhone.

## Build it yourself

### iOS

Needs a Mac with Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and JDK 17, because the Xcode build runs Gradle for the shared Kotlin code.

```bash
xcodegen generate
open BrewCurve.xcodeproj     # run the BrewCurve scheme
```

For a real iPhone, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`, enter your Team ID and a unique bundle id, and generate again.

```bash
# unit tests (UI tests: scheme BrewCurveUITests)
xcodebuild test -project BrewCurve.xcodeproj -scheme BrewCurve \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

#### On Linux, in the simulator

[simbox](https://github.com/anshpay/simbox) builds the app, including the Kotlin framework, and runs it in an iOS simulator on x86-64 Linux. Apple licenses Xcode and its simulators for Apple computers only, so read [simbox's notice](https://github.com/anshpay/simbox/blob/main/NOTICE.md#apple-licensing-risks) first.

Needs a JDK, the Android SDK, [uv](https://docs.astral.sh/uv/), about 45 GB of free disk space and `Xcode.xip` from Apple in `~/Downloads`.

```bash
uv tool install simbox
simbox setup --dev                # simulator, Swift and the iOS SDK
simbox dev setup swiftbuild
simbox dev setup xcodegen
simbox run .                      # build, install and launch

# unit tests (UI tests: scheme BrewCurveUITests)
PATH="$HOME/.local/share/x86sim-dev/bin:$PATH" xcodebuild test \
  -project BrewCurve.xcodeproj -scheme BrewCurve -destination 'platform=iOS Simulator,name=iphone'
```

If the tests report missing XCTest files, `simbox dev status` shows the command that adds them. Widgets and Live Activities are off in this simulator by default, and Bluetooth needs the demo scale.

### Android

Needs JDK 17 and the Android SDK. See [android/README.md](android/README.md).

```bash
./android/gradlew -p android testDebugUnitTest
./android/gradlew -p android assembleDebug
```

### Web

Needs Node.js 22.12+.

```bash
cd web
npm install
npm run dev
npm test
npm run build      # output in web/dist
```

## Project layout

| Path | Content |
|---|---|
| `BrewCurve*/`, `ActivityShared/` | iOS app, widgets, Live Activity, tests |
| `android/` | Android app; `android/shared/` is Kotlin code also used by iOS |
| `web/` | Web app |
| `Shared/` | Recipes, brew tips and [app texts](docs/languages.md) used by all three apps |
| `project.yml`, `Config/` | XcodeGen spec and build settings |
| `scripts/`, `.github/workflows/` | Build and release automation |

Working with a coding agent, or as one: [AGENTS.md](AGENTS.md). Before porting a change, read the [parity guide](docs/ai-parity-guide.md). File and backup formats are in [docs/data-formats.md](docs/data-formats.md).

## Privacy and security

- No accounts and no analytics. Your data stays on the device (in the browser for the web app).
- Network use: the public recipe list, the Android update check, and features you set up yourself, such as an espresso machine or Git backup (iOS and Android).
- Imported files and Bluetooth data count as untrusted. The rules for contributors are in [docs/security.md](docs/security.md), the scale protocol in [docs/bookoo-protocol.md](docs/bookoo-protocol.md).
- Never commit secrets or signing keys. Android signing: [docs/play-store.md](docs/play-store.md).

## Releases

A merge to `main` that changes the iOS or Android app is built and tested on a home server, which publishes a GitHub release with the `.ipa` (and updates the AltStore source), the `.apk`, or both. If the server can't, start the iOS or Android workflow by hand on `main`. The web app is separate: `wrangler.json` serves `web/dist` on Cloudflare.

Commit messages set the version: `feat` is a minor release, a breaking change major, anything else a patch. For hand-written release notes, change [RELEASE_NOTES.md](RELEASE_NOTES.md) in the same merge, with lines grouped under `iOS`, `Android` and `Web`. Otherwise the notes are the `feat`, `fix` and `perf` commit subjects. The iOS and Android apps show them after updating.

Pull requests run the unit tests of the apps they change, plus the web tests. The iOS UI tests only run when a pull request gets the label `ui-tests`: set it once before merging.

## Credits

Recipes are based on the work of James Hoffmann, Tetsu Kasuya and Scott Rao, plus classic methods. Values are starting points. The BOOKOO protocol comes from [BOOKOO's open documentation](https://github.com/BooKooCode/OpenSource/blob/main/bookoo_mini_scale/protocols.md) and Beanconqueror's implementation.
