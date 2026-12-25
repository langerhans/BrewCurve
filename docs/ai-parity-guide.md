# Cross-Platform Parity & AI Maintenance Guide (for Claude, Gemini & Developers)

> **Audience:** Claude, Gemini, coding agents, and human contributors working on BrewCurve.  
> **Mission:** Ensure complete feature parity, architectural symmetry, and high-quality maintenance across **iOS (Swift/SwiftUI)**, **Android (Kotlin/Jetpack Compose)**, and **Web (TypeScript/React)**.

---

## 1. Core Philosophy & Non-Negotiable Invariants

Before writing or modifying any code in this repository, Claude and Gemini must respect these core invariants:

1. **Privacy & Security First:**
   - **Zero Telemetry / Zero Ads:** No analytics SDKs, trackers, or third-party monitoring servers.
   - **Zero Unnecessary Permissions:** On Android, Bluetooth permissions must use `android:usesPermissionFlags="neverForLocation"`. Network access is permitted **only** for reading the read-only public recipe feed, querying GitHub releases for self-updating APKs, and the user's own espresso machine (GaggiMate) in the local network.
   - **Opt-in network features (iOS and Android):** Git backup (the user's own repository and token), "Ask Claude" (the user's own Anthropic API key, sends only the chosen bean, gear and that bean's brews), and La Marzocco machines through the user's own La Marzocco account (their cloud, `lion.lamarzocco.io`; machine state, power and brew temperature only). All of them do nothing until set up and are never used in the background except the Git auto-sync the user turned on and, while La Marzocco is the chosen machine, its live dashboard connection.
   - **Camera (iOS):** only for bean photos and the label scan. Text recognition runs on the device (Vision); photos never leave the device except inside the user's own backup file.
   - **Camera (Android):** BrewCurve has no camera or storage permission: photos come from the system camera app or photo picker. The label scan runs Tesseract on the device (no Google services, no ML Kit, nothing uploaded).
2. **Offline-First & Local Sovereignty:**
   - All user data (brews, beans, gear, recipes) is stored locally on the user's device (SwiftData on iOS, atomic JSON on Android, IndexedDB on Web; settings in `UserDefaults` / `SharedPreferences` / `localStorage`).
3. **Format Interchangeability:**
   - A backup JSON exported from iOS **must** import flawlessly into Android and Web, and vice versa. The format is specified in `docs/data-formats.md` ("BrewCurve backup").
   - Any model field added to one platform must have a safe default on the other platforms so older backups never crash newer app versions.
4. **Mandatory Pre-Compilation Testing:**
   - Always write and run unit tests and linters **before** compiling binaries or finalizing tasks.
5. **Incident Documentation:**
   - Whenever an unexpected compilation, parsing, or toolchain failure occurs, document the incident in `notes.md` (Symptoms, Root Cause, Resolution) and add a regression test.

---

## 2. Cross-Platform Architecture & File Mapping

Use this reference table to find the corresponding implementation files across platforms
(paths relative to `BrewCurve/`, `android/app/src/main/java/com/brewlog/app/` and `web/src/`):

| Architectural Role | iOS (Swift / SwiftUI) | Android (Kotlin / Jetpack Compose) | Web (TypeScript / React) |
| :--- | :--- | :--- | :--- |
| **Domain Models** | `Models/Models.swift`, `Recipes/Recipe.swift` | `domain/Models.kt`, `domain/Recipe.kt` | `domain/models.ts`, `domain/recipe.ts` |
| **Validation / Limits** | `Recipes/RecipeValidation.swift` | `domain/Validation.kt` | `domain/validation.ts` |
| **Data Storage** | SwiftData (`@Model` classes in `Models/Models.swift`, container in `App/BrewCurveApp.swift`) | `data/Repositories.kt` | `data/repository.ts`, `data/db.ts` |
| **Backup & Importer** | `Import/DataImporter.swift`, `Import/BrewCurveBackup.swift`, `Import/BeanconquerorBackup.swift`, `Import/RecipeFile.swift`, `Import/ZipArchive.swift` | `data/DataImporter.kt`, `domain/BeanconquerorBackup.kt`, `domain/RecipeFile.kt` | `import/importer.ts`, `import/beanconqueror.ts`, `import/recipeFile.ts`, `import/zip.ts` |
| **Recipe Feed (Online)** | `Recipes/RecipeFeed.swift` | `data/RecipeFeed.kt` | `data/recipeFeed.ts` |
| **Built-in Recipes & Gear Presets** | `Recipes/RecipeLibrary.swift` + `Shared/recipes.json` | `domain/Library.kt` + `Shared/recipes.json` | `domain/library.ts` + `Shared/recipes.json` |
| **Brew Setup State** | `BrewSetup` in `App/BrewCurveApp.swift`, `Brewing/GrindMemory.swift` | `data/BrewSetupState.kt` | `data/setup.ts` |
| **Brewing Engine** | `Brewing/BrewSession.swift` | `brewing/BrewSession.kt` | `brewing/brewSession.ts` |
| **Live Timer / Heads-Up** | `Brewing/BrewLiveActivity.swift`, `ActivityShared/`, `BrewCurveWidgets/` (Live Activity & Dynamic Island) | `brewing/BrewNotificationManager.kt` | – |
| **Bluetooth Scale (BLE)** | `Scale/ScaleManager.swift`, `Scale/BookooProtocol.swift` | `scale/ScaleManager.kt`, `scale/BookooProtocol.kt` | `scale/scaleManager.ts`, `scale/bookoo.ts` (Web Bluetooth) |
| **Pressure Sensor (BOOKOO Espresso Monitor)** | `Scale/PressureMonitor.swift`, `Scale/BookooMonitorProtocol.swift` | `scale/PressureManager.kt`, `scale/BookooPressureProtocol.kt` | `scale/pressure.ts` |
| **Brew Statistics** | `Analysis/BrewStats.swift`, `Analysis/BrewStats+Brew.swift`, `Views/Stats/StatsView.swift`, `Views/Stats/StatsCharts.swift` | `analysis/BrewStats.kt`, `ui/screens/StatsScreens.kt`, `ui/screens/JournalScreen.kt` | `analysis/brewStats.ts`, `screens/Stats.tsx`, `screens/Journal.tsx` |
| **Espresso Tab** | `Brewing/ShotMonitor.swift`, `Views/Espresso/EspressoSetupView.swift`, `Views/Espresso/DeviceStrip.swift`, `Views/Espresso/ShotReadouts.swift`, `Views/Brew/BrewSetupView.swift` | `brewing/ShotMonitor.kt`, `data/BrewSetupState.kt`, `ui/components/Components.kt` (`CapsuleSwitch`), `ui/screens/BrewSetupScreen.kt` (`DeviceStrip`, `EspressoSetupCard`), `ui/screens/LiveBrewScreen.kt` (`ShotReadouts`) | `brewing/shotMonitor.ts`, `data/setup.ts`, `screens/BrewSetup.tsx` (`DeviceStrip`), `screens/LiveBrew.tsx` (`EspressoShotReadouts`) |
| **Espresso Machine (GaggiMate, Decent DE1, La Marzocco)** | `Machine/MachineManager.swift`, `Machine/MachineStatus.swift`, `Machine/GaggiMateProfileImport.swift` (profiles → recipes), `Views/Espresso/MachineProfilesSheet.swift` (profile picker), `Machine/DecentProtocol.swift` + `Machine/DecentConnection.swift` + `Views/Gear/DecentConnectSheet.swift` (Decent DE1, Bluetooth), `Machine/LaMarzoccoAuth.swift` + `Machine/LaMarzoccoProtocol.swift` + `Machine/LaMarzoccoCloud.swift` + `Views/Gear/LaMarzoccoAccountSheet.swift` (La Marzocco cloud) | `machine/MachineManager.kt`, `machine/GaggiMate.kt`, `machine/GaggiMateProfileImport.kt`, `machine/DecentProtocol.kt`, `machine/DecentConnection.kt`, `machine/LaMarzoccoAuth.kt`, `machine/LaMarzoccoProtocol.kt`, `machine/LaMarzoccoCloud.kt`, `ui/screens/MachineViews.kt` (`MachineProfilesSheet`, `EspressoMachineSettingsCard`, `DecentConnectSheet`, `LaMarzoccoAccountSheet`) | `machine/machineManager.ts`, `machine/gaggimate.ts`, `machine/gaggimateProfileImport.ts`, `machine/decent.ts`, `machine/laMarzocco.ts`, `screens/Machine.tsx` |
| **Audio & Haptics** | `Audio/SoundPlayer.swift` | `audio/SoundPlayer.kt` | `audio/sound.ts` |
| **Voice Prompts** | `Audio/StepAnnouncement.swift` (texts), `Audio/VoicePrompter.swift` (AVSpeechSynthesizer) | `domain/StepAnnouncement.kt`, `audio/VoicePrompter.kt` (TextToSpeech) | `audio/voicePrompter.ts` (SpeechSynthesis) |
| **Extraction (TDS / EY)** | `Tools/Extraction.swift`, `Views/Tools/ToolViews.swift` (`ExtractionCalculatorView`, `BrewExtractionCard`, `ExtractionChart`) | `domain/Extraction.kt`, `ui/screens/ToolsScreens.kt` (`ExtractionCalculatorScreen`, `BrewExtractionCard`, `ExtractionChart`) | `domain/extraction.ts`, `screens/Tools.tsx`, `screens/BrewDetail.tsx` |
| **Water Recipes** | `Tools/WaterChemistry.swift`, `Views/Tools/ToolViews.swift` (`WaterCalculatorView`) | `domain/WaterChemistry.kt`, `ui/screens/ToolsScreens.kt` (`WaterCalculatorScreen`) | `domain/waterChemistry.ts`, `screens/Tools.tsx` |
| **Grind Converter** | `Tools/GrindConverter.swift`, `Views/Tools/ToolViews.swift` (`GrindConverterView`) | `domain/GrindConverter.kt`, `ui/screens/ToolsScreens.kt` (`GrindConverterScreen`) | `domain/grindConverter.ts`, `screens/Tools.tsx` |
| **Recipe Filter by Brewer** | `Recipes/RecipeFilter.swift`, `MethodFilterBar` in `Views/Recipes/RecipeViews.swift` | `domain/RecipeFilter.kt` (matching + clearer alternative only) | `domain/recipeFilter.ts` (matching + clearer alternative only) |
| **Weigh the Beans** | `Brewing/BeanDosing.swift`, `BrewSession` (`.dosing`), `DoseCard` in `Views/Brew/BrewSessionView.swift` | `brewing/BeanDosing.kt`, `BrewSession.kt`, `DoseCard` in `ui/screens/LiveBrewScreen.kt` | `brewing/dosing.ts`, `brewSession.ts`, `DoseCard` in `screens/LiveBrew.tsx` |
| **Home & Lock Screen Widgets** | `ActivityShared/WidgetSnapshot.swift` (shared), `App/WidgetSync.swift`, `ActivityShared/WidgetViews.swift`, `BrewCurveWidgets/HomeWidgets.swift`, `WidgetIntents.swift` | `domain/WidgetSnapshot.kt`, `widget/Widgets.kt` (Glance) | – Android: Jetpack Glance ("Next brew", "Quick start", "Coffee stats", "Beans left"). |
| **Git Backup** | `Import/GitRemote.swift` (requests), `Import/GitSync.swift` (sync, Keychain), `Views/Gear/GitBackupView.swift` | `sync/GitRemote.kt`, `sync/GitSync.kt`, `sync/SecretStore.kt`, `ui/screens/GitBackupScreen.kt` | – Android: token encrypted with an Android Keystore key (`sync/SecretStore.kt`), no photos in the sync. |
| **Ask Claude (bean advice)** | `Tools/BeanAdvisor.swift`, `Views/Beans/BeanAdviceView.swift` | `ai/BeanAdvisor.kt`, `ui/screens/AskClaudeScreens.kt` | – Android: official Java SDK (`anthropic-java`), key in `SecretStore`; sources only from citations. |
| **Bean Photos & Label Scan** | `Tools/LabelParser.swift`, `Tools/LabelScanner.swift` (Vision, `BeanPhoto`), `Views/Beans/BeanPhotoViews.swift` | `domain/LabelParser.kt`, `tools/LabelScanner.kt` (Tesseract), `tools/BeanPhoto.kt`, `ui/components/BeanPhotoViews.kt` | – |
| **Brew Analysis** | `Analysis/BrewAnalyzer.swift`, `Analysis/EspressoAnalyzer.swift`, `Analysis/BrewAnalysis+Brew.swift` (grind recommender) | `analysis/BrewAnalyzer.kt`, `analysis/GrindRecommender.kt` | `analysis/analyzer.ts`, `analysis/espresso.ts`, `analysis/recommender.ts` |
| **App Entry / Root** | `App/BrewCurveApp.swift`, `Views/RootView.swift` | `AppContainer.kt` (activity + container), `ui/AppRoot.kt` | `main.tsx`, `app.ts`, `Shell.tsx` |
| **Journal & History UI** | `Views/History/` (`HistoryListView`, `BrewDetailView`, `BrewEditorView`) | `ui/screens/JournalScreen.kt`, `BrewDetailScreen.kt`, `BrewEditorScreen.kt` | `screens/Journal.tsx`, `BrewDetail.tsx`, `BrewEditor.tsx` |
| **Brew Setup & Live Brew** | `Views/Brew/BrewSetupView.swift`, `BrewSessionView.swift`, `MachineCard.swift`, `QuickWeighView.swift` | `ui/screens/BrewSetupScreen.kt`, `LiveBrewScreen.kt`, `QuickWeighScreen.kt` | `screens/BrewSetup.tsx`, `LiveBrew.tsx`, `Machine.tsx`, `QuickWeigh.tsx` |
| **Recipe Library UI** | `Views/Recipes/RecipeViews.swift` | `ui/screens/RecipeScreens.kt` | `screens/Recipes.tsx` |
| **Bean Cellar UI** | `Views/Beans/BeanViews.swift` | `ui/screens/BeanScreens.kt` | `screens/Beans.tsx` |
| **Gear, Grinders & Settings UI** | `Views/Gear/GearViews.swift` | `ui/screens/GearScreens.kt` | `screens/Gear.tsx` |
| **Onboarding** | `Views/Onboarding/OnboardingView.swift` | `ui/screens/OnboardingScreen.kt` | `screens/Onboarding.tsx` |
| **In-App Updater** | AltStore source (branch `sidestore`) | `data/AppUpdater.kt` + GitHub Releases | Service worker (`main.tsx`), reload = latest |

---

## 3. Current Feature Parity Status Matrix

| Feature | iOS | Android | Web | Notes for AI Agents |
| :--- | :---: | :---: | :---: | :--- |
| **Preset Recipes** | Yes | Yes | Yes | Sourced from `Shared/recipes.json`, updated by the online recipe list. |
| **Online Recipe List** | Yes | Yes | Yes | Same merge rule and cache (`docs/data-formats.md`). |
| **Custom Recipe Builder** | Yes | Yes | Yes | Step editing, recipe files import/export. |
| **Recipe Filter by Brewer** | Yes | Yes | Yes | Chips "All / V60 / Hario Switch / Flat bottom / Espresso" on the Recipes tab and the recipe picker; the picker starts with the selected brewer's type. "Any pour-over" recipes show under every pour-over filter (`RecipeFilter`). |
| **Bean Inventory** | Yes | Yes | Yes | Bag weight, remaining grams, roast date freshness, archiving. |
| **Bean Photos** | Yes | Yes | No | Camera or photo library, downsampled JPEG (≤ 1024 px) in SwiftData external storage, placeholder tinted by roast level. In the backup as `photos`. |
| **Bean Label Scan (OCR)** | Yes | Yes | No | Apple Vision on the device, `LabelParser` fills empty fields (name, roaster, origin, process, varietal, roast level, roast date, weight, tasting notes). Android candidate: ML Kit. Android: Tesseract 4.9.0 (Tesseract4Android from JitPack, repository limited to that group) with the English + German `tessdata_fast` models in `assets/tessdata` (Apache-2.0, no Google services). |
| **Equipment & Grinder Scale** | Yes | Yes | Yes | Clicks/numbers/dial/microns, step and adjustment size, presets. |
| **Grind Converter** | Yes | Yes | Yes | Between calibrated grinders (`defaultGrind` + `micronsPerStep`) and from the recipe's µm range to the selected grinder (shown under the grind in Brew setup). |
| **Grind Remembered per Grinder** | Yes | Yes | Yes | Switching grinders restores that grinder's setting, else history, else a starting value (`defaultGrind`). |
| **Live Brew Flow Tracking** | Yes | Yes | Yes | Weight curve, flow rate, step timing, pings. |
| **Weigh the Beans First** | Yes | Yes | Yes | Phase `dosing` before `preparing` when a scale is ready and `weighBeansFirst` is on (default). Tare button, bar to the dose, one target ping within ±0.2 g (`BeanDosing`). **Ready** straight from weighing keeps the last settled reading (`stableWeight`: ≥ 4 readings in 1 s within ±0.2 g, so lifting the cup off doesn't count) as the brew's dose (`acceptedDose`) and from 0.5 g off scales the recipe to it (`BeanDosing.recipe` / `recipeForDose`; `plannedRecipe` keeps the plan). Skip is optional; only once per brew. Demo scale simulates the beans. |
| **Optional Rinse Step** | Yes | Yes | Yes | Phase `rinsing` before weighing when *Rinse the paper* (`rinsePaper`, default on) is checked under "Before you brew" on the Brew tab (also Settings → Brew assistant); pour-over only. Card with "Rinsed" / "Skip rinsing", then weighing (if on) or Ready. The rinse line is no longer in the preparation list. |
| **Spoken Step Prompts** | Yes | Yes | Yes | Settings → Voice. Off by default. Texts in `StepAnnouncement` (port them 1:1), optional announcement 5 s ahead. |
| **BOOKOO Scale** | Yes | Yes | Yes | Web: Web Bluetooth (Chromium browsers, not iOS Safari). |
| **Live Activity / Timer** | Yes | Yes | No | iOS: ActivityKit / Dynamic Island. Android: ongoing notification. |
| **Valve Countdown (Hario Switch)** | Yes | Yes | Yes | 3-2-1 ticks with haptics before every step that opens or closes the valve (`Recipe.valveChange(at:)`), on by default, independent of the ticks before every step. |
| **Home & Lock Screen Widgets** | Yes | Yes | No | iOS (configurable with App Intents; "Last cup" is iOS only): "Next brew", "Last cup", "Coffee stats" (today, week, 7-day bars, streak, avg rating; computed at render time from `activity` in the snapshot; also systemLarge), "Beans left" (cups left from the last dose, freshness: resting < 5 d, prime 5–30 d, past peak after), "Quick start" (today's cups / the Brew tab's recipe). `brewlog://start` opens Brew and starts the brew. Data via App Group (`ALTAppGroups`, entitlement added with `ldid` in `scripts/build-ipa.sh`), links `brewlog://brew|start|weigh|journal|beans`. Android: Jetpack Glance widgets matching iOS: "Next brew", "Quick start", "Coffee stats", "Beans left". |
| **Brew Analysis & Grind Suggestions** | Yes | Yes | Yes | Pour-over analysis and history-based grind recommendation. "Flat" suggests a clearer recipe for the same brewer via `RecipeFilter.clearerAlternative` (never the brewed recipe, a same-name copy, a template or espresso; clarity ≥ max(current, 4), then sweetness), plus a fast paper unless one was used. The analysis input gets the preset list as `alternatives`. |
| **TDS & Extraction Yield** | Yes | Yes | Yes | TDS (and optional drink weight) on a brew, EY %, verdict and control chart; standalone calculator under Gear → Tools. Beanconqueror `tds` is imported on iOS and web. |
| **Water Recipes & Profiles** | Yes | Yes | Yes | Calculator for distilled water + Epsom salt / calcium chloride / baking soda (dry or Barista Hustle concentrates), presets, saved as gear of type water with GH/KH; water chosen per brew. |
| **Edit a Saved Brew** | Yes | Yes | Yes | |
| **Espresso Mode** (recipes, shot screen, espresso analysis) | Yes | Yes | Yes | Android: shot screen, espresso analysis; the BOOKOO Espresso Monitor starts the timer at ≥ 1 bar and records the pressure curve (saved per brew, in backups as `machine`). |
| **BOOKOO Espresso Monitor** (pressure) | Yes | Yes | Yes | |
| **Espresso Tab** (Filter \| Espresso switch on the Brew tab, own remembered espresso setup, device strip, GaggiMate values win, live shot numbers) | Yes | Yes | Yes | GaggiMate's target temperature, pressure and profile are shown and saved instead of the recipe's; Pull shot never sends a profile. |
| **Brew Statistics** (Journal → Stats: pour-over / espresso, 30 / 90 days / all; brews per week, rating trend, times, ratios, extraction, first drops, peak pressure, channeling, shot scatter, beans and recipes ranking) | Yes | Yes | Yes | `BrewStats` (pure, tested); a ranking needs at least 2 rated brews. |
| **Auto Stop at Yield** (stop when weight + flow × lead ≥ yield, "Stop now" without machine control, finish when the cup has settled) | Yes | Yes | Yes | `ShotMonitor`; settings "Stop at the target yield" and "Stop lead" (0.5–2.5 s, default 1.0). |
| **GaggiMate** (live telemetry, send profiles, machine profile picker, import profiles as recipes from machine and files) | Yes | Yes | Yes | Web connects over WebSocket/HTTP when on same LAN or localhost. |
| **Decent DE1** (Bluetooth telemetry, espresso mode, remote start/stop, group-head alert) | Yes | Yes | Yes | BLE service A000, ShotSample notification, StateInfo decoding, Web Bluetooth. |
| **La Marzocco** (cloud API, machine status, power & target temperature, live STOMP dashboard) | Yes | Yes | No | Opt-in with user's own La Marzocco account, P-256 installation key, signed headers. Not possible on the web: their server refuses the browser's CORS preflight for sign-in and every signed request (checked 2026-12-23), and a browser WebSocket can't send signed headers. |
| **Compare Brews** (both curves in one chart, what was different; best cup of the same beans and recipe first) | Yes | Yes | No | `BrewComparison`; from a brew in the journal. |
| **Best Grind So Far** (on a bean's page, per grinder) | Yes | Yes | No | `BestGrind`: at least 3 rated cups at 2 settings; best average, then more cups, then the last one. |
| **Cost per Cup** (price of the bag; bean page and Stats) | Yes | Yes | No | `BeanCost`; currency of the device's region. The web app keeps `price` in backups. |
| **Backup Export** (wrapped format with curves) | Yes | Yes | Yes | Android writes the same wrapped format with `samples`, `machine` and `photos`. Bean photos, TDS and water fields: iOS only so far; Android and web ignore them on import (unknown keys), so they are lost when re-exported there. |
| **Backup Import** (merge by id) | Yes | Yes | Yes | Android reads the wrapped format (and bare `data` objects from older Android exports). |
| **Beanconqueror Import** | Yes | Yes | Yes | `.zip` and `.json`, de-duplicated by `externalId`. |
| **Git Backup** | Yes | Yes | No | Settings → Backup & import → Git backup. GitHub, GitLab, Gitea/Forgejo file APIs over HTTPS; token in the Keychain; sync = download + merge, then commit if changed (pretty-printed backup for readable diffs); optional automatic sync after brews / on background. |
| **Ask Claude (bean advice)** | Yes (hidden) | Yes (hidden) | No | **Hidden in the UI for now** while the AI connection is reworked: `Features.askAI` (iOS, `App/Features.swift`) and `Features.askAi` (Android, `Features.kt`) are `false`; the code stays and is tested. Opt-in with the user's own Anthropic API key (Keychain). Sends only the bean, gear and that bean's brews; `claude-opus-5-5`, `web_search_20260209` for roaster pages and community posts, `fallbacks: "default"`. |
| **In-App Self Updater** | Via AltStore | Yes | Reload | Android checks GitHub releases and downloads the APK. |
| **Play Store Bundle (AAB)** | N/A | Yes | N/A | Documented in `docs/play-store.md`, buildable via `./scripts/build-apk.sh --release`. |

---

## 4. How to Restore Parity When a Feature Changes on One Platform

If a new feature is implemented on **iOS** (e.g., in Swift) and needs to be ported to **Android** (or vice versa):

### Step 1: Inspect the Source Diff
Run git diff or examine the commits:
```bash
git log -n 5 --stat
git diff HEAD~1 BrewCurve/
```
Identify:
1. Did any domain models change? (New fields, altered enum values, changed defaults).
2. Did repository storage logic change? (New update methods, migrations).
3. Did the data exchange formats change? (Backup JSON schema, Beanconqueror parsing).
4. What UI views and user flows were added or modified?

### Step 2: Update Domain Models with Lenient Defaults
**Critical Rule:** Kotlin `@Serializable` and Swift `Codable` handle missing JSON fields differently.
- In Swift, `decodeIfPresent` or custom initializers can assign default values.
- In Kotlin, **every optional field MUST have an explicit default value in the data class constructor**:
  ```kotlin
  // Good:
  val notes: String = "",
  val targetTime: Double? = null,
  val taste: TasteProfile = TasteProfile()
  ```
  Failure to supply defaults causes `kotlinx.serialization.MissingFieldException` when importing JSON files generated by other platforms.

### Step 3: Implement Business Logic & Repository Methods
Port repository methods symmetrically:
- Swift uses `@Published` / `ObservableObject` or Swift Observation.
- Android uses Kotlin Coroutines `StateFlow<AppData>` with atomic update functions:
  ```kotlin
  repo.update { current ->
      current.copy(...)
  }
  ```
- Ensure any ID generation uses UUID strings (`newId()`).

### Step 4: Write Unit Tests BEFORE Compiling (Mandatory Rule)
Before writing UI code or invoking Gradle/Xcode, write comprehensive unit tests:
1. Test serialization round-trip: Model -> JSON -> Model.
2. Test cross-platform payload compatibility (decode samples generated from the other platform).
3. Test deduplication logic (re-importing the same payload must not create duplicate brews/beans).
4. Run tests:
   ```bash
   JAVA_HOME=/home/proelio/.local/share/jdk-17 ./android/gradlew -p android testDebugUnitTest
   ```

### Step 5: Port UI Screens to Jetpack Compose / SwiftUI
- **Layout Parity:** Match navigation hierarchy (Tab / Bottom Navigation: Journal, Beans, Gear, Recipes, Settings).
- **Theme Parity:** Use the project's curated warm coffee palette:
  - Deep Espresso / Dark surfaces (`#12100E`, `#1A1614`).
  - Warm Caramel / Amber accents (`#E68A3C`, `#D47A2C`).
  - Clean typographic hierarchy with clear contrast ratios.
- **Audio & Haptic parity:** Trigger cues on step transitions.

### Step 6: Verify Linting and Compilation
Run the full Android quality pipeline:
```bash
JAVA_HOME=/home/proelio/.local/share/jdk-17 ./android/gradlew -p android lintDebug
JAVA_HOME=/home/proelio/.local/share/jdk-17 ./scripts/build-apk.sh
```

---

## 5. How to Update Both Platforms Simultaneously ("Double-Barreled Protocol")

When adding a brand-new feature to BrewCurve across both platforms at once:

```
                  Simultaneous Multi-Platform Protocol
                  
       1. Define Specification (docs/data-formats.md)
                         |
       +-----------------+-----------------+
       |                                   |
2a. iOS Swift Model                 2b. Android Kotlin Model
       |                                   |
3a. iOS Tests & Repo                3b. Android Tests & Repo
       |                                   |
4a. iOS SwiftUI Screen              4b. Android Compose Screen
       |                                   |
       +-----------------+-----------------+
                         |
          5. Cross-Import Verification Test
                         |
          6. Commit & Verify Lint/CI Pipelines
```

### Detailed Step-by-Step Procedure:

1. **Document the Schema Change First:**
   - Update `docs/data-formats.md` with the new JSON keys, types, and constraints.
2. **Synchronize Model Definitions:**
   - Add the fields to `BrewCurve/Models/Models.swift` with `var property: Type? = default`.
   - Add the fields to `android/.../domain/Models.kt` with `val property: Type = default`.
   - Add the fields to `web/src/domain/models.ts` with `property?: Type` and parse them in `web/src/domain/validation.ts`.
3. **Keep `Shared/recipes.json` as the Single Source of Truth:**
   - If adding a new preset recipe, edit `Shared/recipes.json` once. Both iOS and Android reference this file directly.
4. **Implement Platform-Specific Services:**
   - On iOS: Leverage native iOS frameworks (e.g. ActivityKit, CoreBluetooth, AVFoundation).
   - On Android: Leverage Android Jetpack equivalents (e.g. NotificationCompat, BluetoothLeScanner, ToneGenerator / SoundPool).
5. **Cross-Test Import/Export:**
   - Export an AppData backup from Android in unit test -> pass to Swift unit test -> verify all items match.
   - Verify that importing an older backup without the new fields still succeeds with defaults.

---

## 6. Self-Healing & Incident Logging Protocol

If Claude or Gemini encounters any unexpected error:

1. **Do not silently ignore or hack around the error.**
2. **Open `notes.md`:**
   Add a new entry with the current date:
   - **Symptoms:** The exact error message and stack trace.
   - **Root Cause:** Explanation of why it occurred (e.g., toolchain mismatch, missing JDK binary, Kotlin serialization missing default).
   - **Resolution:** What concrete changes were made to fix it permanently.
3. **Add a Regression Test:**
   Write a unit test targeting the root cause to ensure the build fails if the regression is ever reintroduced.

---

## 7. AI Agent Command Reference Cheat-Sheet

### Android (Linux Environment)
```bash
# 1. Environment variables
export JAVA_HOME=/home/proelio/.local/share/jdk-17
export ANDROID_HOME=/home/proelio/Android/Sdk

# 2. Run unit tests
./android/gradlew -p android testDebugUnitTest

# 3. Run Android linter
./android/gradlew -p android lintDebug

# 4. Build debug APK
./scripts/build-apk.sh

# 5. Build release APK & Play Store AAB
./scripts/build-apk.sh --release
```

### Web
```bash
# 1. Run web unit tests
npm --prefix web test

# 2. Typecheck and build web bundle
npm --prefix web run build
```

### iOS (macOS Environment)
```bash
# 1. Regenerate Xcode project if project.yml changed
xcodegen generate

# 2. Run iOS unit tests
xcodebuild test -project BrewCurve.xcodeproj -scheme BrewCurve -destination 'platform=iOS Simulator,name=iPhone 16'
```

## Parity status of recent features

| Feature | iOS | Android | Web |
|---|---|---|---|
| Compact Brew tab, two-tap stop, Back, Discard brew, learned stop lead, journal filters, accent color, What's new, full-screen bean photo, grind in the brew editor | yes | yes | no |
| Milk drink (switch, weigh the milk before or after the shot), power button and smart plug (Shortcuts), flush button, Settings in pages, light/dark/system choice in Settings → Appearance | yes | no (Android has light/dark/system already) | no |

Shared logic goes in `android/shared` (Kotlin, also used by iOS where it is wired up): `StopLagLearner`, `StopConfirmation`, `BrewMistake`, `WhatsNew`, `AccentChoice`. Their Swift counterparts (`StopConfirmation.swift`, `BrewMistake.swift`, `WhatsNew.swift`, `AppAppearance.swift`) use the same numbers and have the same tests; keep them in step. `Shared/whats-new.json` is written by CI for the release (`scripts/whats-new.sh`).
