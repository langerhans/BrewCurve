# Data formats

Shared by the iOS, Android and web apps, so files can move between them. iOS and web implement everything below;
Android's gaps are listed in the checklist at the end.

## Recipe files

The same JSON as `Shared/recipes.json`. A file can hold a single recipe object, a list of recipes, or
`{ "recipes": [ ... ] }`. Only `name` and `steps` are required; everything else gets the defaults of a new
recipe. All values are validated and clamped on import (see `RecipeValidation.swift`).

```json
{
  "name": "Morning V60",
  "author": "Me",
  "method": "v60",
  "dose": 15,
  "water": 250,
  "temperature": 94,
  "targetTime": 180,
  "steps": [
    { "kind": "bloom", "time": 0, "target": 45, "note": "Swirl gently" },
    { "kind": "pour", "time": 45, "target": 150 },
    { "kind": "pour", "time": 75, "target": 250 }
  ]
}
```

| Field | Default | Notes |
|---|---|---|
| `id` | new `custom-<uuid>` | A file can't replace a built-in recipe: a built-in id becomes a copy. Same id as one of your recipes = update it |
| `method` | `universal` | `v60`, `switch`, `kalita`, `universal`, `espresso` |
| `dose`, `temperature` | 15 g, 94 °C | |
| `water` | last pour target | |
| `targetTime` | last step + 60 s | seconds |
| `flowMin`, `flowMax` | 3, 8 | g/s |
| `steps[].kind` | – | `bloom`, `pour`, `swirl`, `stir`, `closeValve`, `openValve`, `remove`, `preinfuse`, `extract` |
| `steps[].time` | – | seconds from start |
| `steps[].target` | – | cumulative grams on the scale (pours and blooms) |
| `steps[].valve` | – | `open` / `closed` (Hario Switch) |
| `steps[].pour` | – | `circular` / `straight`: how to pour, shown as an animation. Without it the note decides ("center pour", "slow circles"), otherwise circular |
| `pressure` | – | Espresso only: peak pressure in bar (e.g. 9, turbo shots 6) |

**Espresso recipes** use `"method": "espresso"`, `water` = yield in the cup, `targetTime` = shot time,
`flowMin`/`flowMax` = g/s in the cup, and two steps: `preinfuse` at 0 s, then `extract` with the yield as target
at the time the first drops are expected. Apps that don't know a method or step kind skip just that recipe.
Optional `pressureProfile`: the exact pressure curve sent to a GaggiMate, a list of
`{ name, seconds, pressure (bar, 0 = pump off), preinfusion (bool), ramp (seconds to reach the pressure) }`.

Export (iOS): a recipe's **⋯ → Share as file**, or **Recipes → + → Share my recipes**.

## BrewCurve backup

One JSON file with everything: **Settings → Backup & import → Export backup** (iOS, web). Importing it on any
device merges: what isn't there yet (by `id`) is added, nothing is replaced or deleted, so importing the same file
twice adds nothing. The same **Import** also reads recipe files and Beanconqueror backups (detected by content).

```json
{
  "app": "BrewLog", "format": 1, "exportedAt": "2026-10-17T08:00:00.000Z",
  "data": { "version": 1, "beans": [], "equipment": [], "brews": [], "customRecipes": [] },
  "samples": { "<brewId>": [[0, 0], [1.5, 12.3]] },
  "machine": { "<brewId>": [{ "t": 0, "p": 1.5, "c": 92.5, "f": 2.1 }] },
  "photos": { "<beanId>": "<base64 JPEG>" }
}
```

- Dates are milliseconds since 1970 (whole numbers). Ids are strings: lowercase UUIDs from iOS and Android; the web
  app falls back to `id-<time>-<random>` without a secure context. iOS stores UUIDs and maps other ids to a stable
  UUID, so references and de-duplication still work.
- `samples`: weight curve per brew as `[seconds, grams]` pairs (`{t, w}` objects are read too). `machine`: espresso
  pressure/temperature/flow per brew (see Espresso shots). Only stored for brews the import adds.
- `photos` (iOS and Android, optional): bean photo per bean as base64 JPEG (or PNG), downsampled to at most 1024 px, at most
  2 MB each; anything else is ignored. Added on import to new beans and to existing beans that have no photo.
  Apps without bean photos ignore the key.
- **Bean:** `id, name, roaster, origin, varietal, process, roastLevel, roastDate (or null), tastingNotes, notes,
  bagWeight, remaining, price, isArchived, frozenAt, verdict (standout|solid|ordinary), buyAgain (yes|maybe|no), createdAt,
  externalId`. `verdict` and `buyAgain` are optional, missing or null = not said. `frozenAt` (optional): in the freezer
  since then, the roast date no longer counts. `price` (optional): what the bag cost, without a currency; entered and
  shown on iOS and Android, kept by the web app.
- **Equipment:** `id, name, type (brewer|grinder|kettle|filter|scale|water), notes, method, filterFlow, idealRoast,
  grinder {unit, step, adjustStep, finerIsLower, rangeNote, defaultGrind, micronsPerStep}, waterHardness,
  waterAlkalinity, createdAt, externalId`; iOS also writes `isFavorite`, Android only keeps it. `micronsPerStep` (µm one smallest step moves
  the burrs) is optional and used by the grind converter (see below). `waterHardness` / `waterAlkalinity`: water
  profiles only, mg/L as CaCO3 (0–500), optional.
- **Brew:** `id, date, recipeId, recipeName, recipe (snapshot of the scaled recipe or null), dose, targetWater,
  finalWeight, totalTime, waterTemp, grindSetting, grindValue, suggestedGrind, brewerId, brewerName, grinderId,
  grinderName, grinderSpec, filterId, filterName, filterFlow, filterIdealRoast, beanId, usedScale, tds,
  beverageWeight, milkWeight, recirculated, waterId, waterName, rating (0–5), stars, tasteScores, feedback ([perfect|sour|bitter|weak|strong|astringent|flat]),
  notes, externalId`. `tds` (refractometer reading in %, 0–25) and `beverageWeight` (drink in grams) are optional,
  as is `milkWeight` (milk weighed after the shot, set on iOS; Android only keeps it);
  `waterId` / `waterName` point to the water profile used (gear of type `water`). `recirculated` (Hario Switch: the
  coffee was poured back and drawn through the bed again) is optional, false when missing. `rating` is whole stars
  (rounded down, 0 = not rated); `stars` (optional) is the exact rating in tenths, 0.5–5, and only counts when it
  rounds down to `rating` (0.5 to 0.9 belong to 1). `tasteScores` (optional): `{aroma, sweetness, acidity, body, aftertaste}`,
  each 1–5 in tenths, or missing. The feedback `perfect` is shown as "Got the best out of it" and says nothing about the stars.
- `customRecipes`: recipe objects as in recipe files.
- Deleted brews stay restorable in the app for 30 days, but are never written to a backup.
- Android writes the same wrapped format (with `samples` and `machine`, without `photos`); a bare `data` object
  (older Android exports) is read too.
- The file is untrusted: every field is optional with the defaults of a new item, text is sanitized and limited,
  numbers are clamped (e.g. dose ≤ 150 g, water ≤ 3000 g, time ≤ 30 min), unknown fields and enum values are
  ignored, a broken entry (e.g. a bean without a name) only drops itself. Limits: 1000 beans, 1000 gear,
  10 000 brews, 500 recipes, 18 010 samples per brew, 200 MB per file.

## Extraction, water and grind conversion

- **Extraction yield** (`Tools/Extraction.swift`): `EY % = beverage g × TDS % / dose g`. Without a weighed drink the
  beverage is estimated: espresso = the yield in the cup, filter = water poured − 2 × dose (the grounds hold back
  about twice their weight). Ideal zone: filter 1.15–1.45 % TDS, espresso 8–12 % TDS, both at 18–22 % EY.
- **Water** (`Tools/WaterChemistry.swift`): hardness (GH) and alkalinity (KH) in mg/L as CaCO3. Per litre and ppm:
  Epsom salt (MgSO4·7H2O) 2.4625 mg, calcium chloride (CaCl2·2H2O) 1.4688 mg, baking soda (NaHCO3) 1.6786 mg.
  Concentrates as Barista Hustle: 2.46 g Epsom / 1.47 g CaCl2 / 1.68 g baking soda in 1 L = 1000 ppm, so 1 g of
  concentrate per litre of brewing water adds 1 ppm. Presets (GH / KH): SCA 68 / 40, Rao 76 / 50,
  Barista Hustle 81 / 40, Hendon 100 / 31, World of Coffee Budapest 51 / 40, Melbourne 24 / 12.
- **Grind converter** (`Tools/GrindConverter.swift`): a calibrated grinder has `defaultGrind` (medium-fine filter
  setting) and `micronsPerStep`. Its filter setting sits at 720 µm on a shared scale (Comandante 24 clicks × 30 µm),
  each step moves `micronsPerStep` along it (reversed when `finerIsLower` is false):
  `µm = 720 ± (value − defaultGrind) / step × micronsPerStep`. Built-in calibrations by preset name: Comandante C40
  30, 1Zpresso K-Ultra 20, 1Zpresso ZP6 Special 16, Kingrinder K6 16 µm per step; a `microns` grinder uses its step.
  Recipe grind texts give sizes on the same scale (`about 600–750 µm`), shown as a setting on the selected grinder.
- **Label scan** (`Tools/LabelParser.swift`, text recognized on the device with Apple Vision): English and German
  labels. Origin from a list of producing countries, process and roast level from keywords, varietals from a list
  (Colombia / Java only after a "varietal" label), weight from `250 g` / `1 kg`, roast date from the line that says
  "roast"/"röst" (or the next line), never from best-before lines, only up to a year old and not in the future.
  The biggest remaining text is the name; a "… Roasters" / "Rösterei" line (else big text above the name) the
  roaster. Found values fill empty fields only; process, roast level and date replace the pickers.
- **Voice prompts** (`Audio/StepAnnouncement.swift`): at each step "Bloom to 45 grams." plus the step's note when it
  is at most 80 characters; optionally "Next, pour to 250 grams." 5 s before a step when the step before is at least
  11 s long; "Brew time reached." at the target time.

## Git backup (iOS)

The same BrewCurve backup file, written pretty-printed (one field per line) to a repository with the provider's file
API, one commit per change (`GitRemote.swift`):

| | Read (blob sha) | Read (file) | Write |
|---|---|---|---|
| GitHub (`api.github.com`, Enterprise `https://<host>/api/v3`) | `GET /repos/{owner}/{repo}/contents/{path}?ref=` → `sha` | same URL, `Accept: application/vnd.github.raw+json` | `PUT` same URL `{message, content (base64), branch, sha?}` |
| GitLab (`https://<host>/api/v4`) | `GET /projects/{owner%2Fname}/repository/files/{path%2F…}?ref=` → `blob_id` | `…/raw?ref=` | `POST` (new) / `PUT` (existing) `{branch, content, encoding: "base64", commit_message}` |
| Gitea / Forgejo (`https://<host>/api/v1`) | `GET /repos/{owner}/{repo}/contents/{path}?ref=` → `sha` | `GET /repos/{owner}/{repo}/raw/{path}?ref=` | `POST` (new) / `PUT` (existing) `{message, content, branch, sha?}` |

Auth headers: GitHub `Authorization: Bearer`, GitLab `PRIVATE-TOKEN`, Gitea `Authorization: token`. HTTPS only;
server, repository, branch and path are validated (no `..`, path ends in `.json`). Sync: if the remote blob sha
differs from the last one written, download and merge it (the normal import: adds, never replaces); then export
with a fixed `exportedAt` and compare its FNV-1a hash with the last pushed one; if anything changed, write the file
with the current blob sha (409/422 = someone else wrote in between → once more from the start). Photos only with
"Include bean photos". Automatic sync: after saving a brew and when the app goes to the background, at most every
2 minutes.

## Widgets (iOS)

The app writes `WidgetSnapshot` (last and best rated brew: recipe, brewer, date, rating, dose, water, time, grind,
ratio, weight curve in 0…1; current bean and up to 12 open bags: name, roaster, roast date, remaining, bag weight,
process; what's set up on the Brew tab; brews of the last 120 days; accent color) as JSON to the App Group's `UserDefaults` (key
`widget.snapshot`) when it goes to the background and after a brew is saved, and reloads the widgets only when it
changed. Fields added later are optional, so older snapshots still decode. Small copies of the bean photos are in the
group's `widget-photos` folder. The group id comes from `ALTAppGroups` / `BrewCurveAppGroup` in Info.plist (`group.<app bundle id>`;
AltStore rewrites `ALTAppGroups` to the group it registered). Widget links: `brewlog://brew`, `brewlog://weigh`
(Quick weigh), `brewlog://journal`, `brewlog://beans`.

## Ask Claude (iOS)

`POST https://api.anthropic.com/v1/messages` with the user's key (`x-api-key`, `anthropic-version: 2023-06-01`,
`anthropic-beta: server-side-fallback-2026-07-01`): model `claude-opus-5-5`, `output_config.effort: "medium"`,
`fallbacks: "default"`, tool `{"type": "web_search_20260209", "name": "web_search", "max_uses": 5}` when web
search is on. The prompt lists the bean (name, roaster, origin, varietal, process, roast level, days off roast,
roaster's notes), the brewers/grinders/filters/waters and up to 15 brews of that bean (recipe, amounts,
temperature, time, grind, rating, taste feedback, notes cut to 300 characters) and asks for the answer in the
phone's language. `pause_turn` is continued up to three times; `refusal`, 401/403, 429 and 529 get their own
messages. Sources are the cited pages (`citations[].url`), else the search results; only http(s) links.

## Espresso shots

A brew with an espresso recipe may carry `machineSamplesData`: `[{"t": seconds, "p": bar, "c": °C, "f": ml/s}]`
recorded from the machine (about 2–5 per second). The analysis (`EspressoAnalyzer.swift`) uses shot time vs. target
(±3 s), ratio vs. target (±0.2), time to the first gram in the cup, peak pressure vs. the recipe and sudden pressure
drops of ≥ 2 bar within 2 s (channeling).

### GaggiMate

WebSocket `ws://<host>/ws` (default host `gaggimate.local`), JSON messages with a `tp` field
(spec: `docs/websocket-api.yaml` in jniebuhr/gaggimate).

- Read: `evt:status` frames are partial and merged (missing key = unchanged, `null` = cleared). Telemetry every
  500 ms: `ct`/`tt` temperature/target, `pr`/`pt` pressure/target, `fl` pump flow, `cw` weight from GaggiMate's own
  scale (`bc` = scale connected), `process` `{a: 1 active, s: "infusion" | "brew" | "grind", u: 1 utility}`. Slow
  state: `m` mode (0 standby, 1 brew, 2 steam, 3 water), `p` profile, `cp` pressure sensor, `sys.s` system state.
  A shot is running while `process.a == 1`, `s` is `infusion` or `brew` and `u != 1`.
- Control: `req:change-mode {mode}`, `req:process:activate {ignoreWarnings}`, `req:process:deactivate`,
  `req:raise-temp` / `req:lower-temp`, `req:scale:tare`. A blocked start answers with `evt:brew:confirm {warn}`.
- Profiles: `req:profiles:save {rid, profile}` → `res:profiles:save {rid, profile.id}`, then
  `req:profiles:select {rid, id}`. BrewCurve's profiles are named `BrewCurve · <recipe>`: a pre-infusion phase at 3 bar
  (needs a pressure sensor), then the recipe's pressure with a 2 s linear ramp, stopped by a volumetric target at the
  yield when GaggiMate has a scale, otherwise by time. The profile id per recipe is remembered to update it next time.
- Profile import (iOS): `req:profiles:list {rid}` → `res:profiles:list {rid, profiles}`, or a profile `.json` exported
  from GaggiMate's web interface through Import (one profile, a list, or `{profiles: [...]}`). Each profile becomes an
  espresso recipe with id `gaggimate-<profile id>` (so importing again updates it): `label` → name, `description` →
  summary, `temperature`, `dose` (default 18 g), the last `volumetric` target → yield (default 1:2), the summed
  `preinfusion` phases → pre-infusion step, the highest brew-phase pressure → pressure (default 9 bar). Every phase is
  kept as a tip, e.g. `Phase 2: Extraction · 30 s · 2 ml/s, max 9 bar · to 36 g`. Utility profiles and, from the
  machine, BrewCurve's own `BrewCurve · …` profiles are skipped.
- Profile picker (iOS, espresso screen → "Profile"): `req:profiles:list` lists them (selected first, then favorites;
  utility profiles hidden); tapping one sends `req:profiles:select {rid, id}` → `res:profiles:select {rid, error?}` and
  brews with it: a profile BrewCurve sent selects its BrewCurve recipe again (found through the remembered profile id),
  any other is imported as a recipe once (as above) and selected; picking it again uses the recipe in BrewCurve as it
  is, so your changes stay (Settings → "Import profiles as recipes" updates from the machine on purpose). A BrewCurve
  profile whose recipe is gone is brewed with but not added as a copy. Yields keep 0.1 g, they aren't rounded. `evt:status.p` carries the selected profile's label only.
  Pump `pressure`/`flow` `-1` means "hold the current value" and is not read as a pressure; a `ratio` target sets the
  yield to dose × ratio when there is no `volumetric` target.

### Decent DE1

Bluetooth LE, service `0000A000-0000-1000-8000-00805F9B34FB`, characteristics `0000A00x-…`: `A002` RequestedState
(write 1 byte), `A00D` ShotSample (notify), `A00E` StateInfo (read + notify). Big-endian. Source: decentespresso/de1app
(`de1plus/binary.tcl`), cross-checked with nicpottier/decent.

- ShotSample, 19 bytes: SampleTime U16 (half-cycles), GroupPressure U16 /4096 bar, GroupFlow U16 /4096 ml/s, MixTemp
  U16 /256 °C, HeadTemp U24 /65536 °C, SetMixTemp U16 /256, SetHeadTemp U16 /256, SetGroupPressure U8 /16,
  SetGroupFlow U8 /16, FrameNumber U8, SteamTemp U8. BrewCurve uses head temperature as "temperature".
- StateInfo: state, substate. States 0 sleep, 2 idle, 4 espresso, 5 steam, 6 hot water, 11 fatal error, 15 hot water
  rinse (flush), 16 steam rinse, 18 clean, 10 descale … Substates 4 pre-infuse, 5 pour, 6 flush, 7 steaming, ≥ 200
  errors (204 temperature sensor, 205 pressure sensor, 206 water level).
- A shot runs while state 4 with substate 4 or 5. Flush, hot water, steam, clean and descale are never shots.
- Commands (RequestedState): 0 sleep (standby), 2 idle (brew mode / stop a shot), 4 espresso (start), 5 steam,
  6 hot water. A DE1 with a group head controller ignores app-started shots; BrewCurve then says "Start the shot on the
  machine." No profile upload yet.

### La Marzocco (cloud, opt-in)

Through the user's own La Marzocco account; protocol, signing and test vectors in
[`docs/la-marzocco-protocol.md`](la-marzocco-protocol.md). BrewCurve reads `CMMachineStatus` (`Brewing` = a shot runs,
`StandBy`/`Off` = standby) and `CMCoffeeBoiler` (target temperature, `HeatingUp`/`Ready`/`NoWater`) and sends
`CoffeeMachineChangeMode` and `CoffeeMachineSettingCoffeeBoilerTargetTemperature`. No pressure: the BOOKOO pressure
sensor stays available. Login, password and the installation key are in the Keychain (`lm.username`, `lm.password`,
`lm.installation`), the chosen machine (serial, name, model) in UserDefaults `machine.lmMachine`; none of it is in
backups or the Git sync.

## Online recipe list

`Shared/recipes.json` is published by `.github/workflows/recipes.yml` to
`https://raw.githubusercontent.com/<RELEASE_REPO>/sidestore/recipes.json`. The URL is baked into the app at
build time (`RECIPE_FEED_URL`, Info.plist key `BrewCurveRecipeFeedURL`; empty = feature off).

- Checked at launch and when the app comes to the foreground, at most every 6 hours. Max 1 MB, HTTPS only.
- Merge rule: built-in recipes keep their order, an online recipe with the same `id` replaces it, new ids are
  appended. Online recipes are presets (not editable, can be duplicated). User recipes are never touched.
- The last good download is cached on the device; a broken or unreachable list keeps the old one.

## Beanconqueror import

Beanconqueror's **Settings → Export** produces `Beanconqueror.zip` (older versions: `Beanconqueror.json`).
The ZIP contains `Beanconqueror.json` plus chunks `Beanconqueror_Brews_<n>.json` / `Beanconqueror_Beans_<n>.json`
for large backups (stored or deflated entries). Mapping:

| Beanconqueror | BrewCurve |
|---|---|
| `BEANS[]` name, roaster, roastingDate, weight, aromatics, note, finished | Bean (finished → archived, remaining = weight − doses used) |
| `bean_information[0]` country, region, variety, processing | origin, varietal, process (text match: washed / natural / honey / anaerobic / other) |
| `roast` (`ROASTS_ENUM`) | Cinnamon/New England/Half City → light, American/Moderate-Light → medium-light, City/City+ → medium, Full City(+) → medium-dark, Vienna/French/Italian → dark |
| `MILL[]` | Grinder (known models get the preset's scale, e.g. Comandante) |
| `PREPARATION[]` (skipped if finished and unused) | Brewer; `type` V60/Origami/Kono/… → V60, HARIO_SWITCH → Switch, KALITA_WAVE/OREA/APRIL… → flat bottom |
| `BREWS[]` `config.unix_timestamp` (seconds) | date |
| `grind_weight` | dose |
| `brew_quantity` (else `brew_beverage_quantity`) | water / final weight |
| `brew_time` + `brew_time_milliseconds` / 1000 | total time |
| `brew_temperature`, `note` | water temp, notes |
| `grind_size` | grind text; numeric (`24`, `7,5`) → grind value on the grinder's scale |
| `tds`, `brew_beverage_quantity` | TDS; drink weight for filter brews when both quantities are set |
| `rating` on `SETTINGS[0].brew_rating` scale (default 5) | 1–5 stars, 0 = not rated |

Imported items remember their Beanconqueror id (`externalID = "beanconqueror:<uuid>"`), so importing the same
backup again only adds what's new. Gear with the same name as existing gear is reused. Brews have no recipe and
no pour curve; choosing a recipe via **Edit** enables the analysis.

## Porting checklist (Android, web)

Android still needs:

- [ ] BrewCurve backup in the wrapped format above: export with `samples`/`machine`, import that detects
  `"app": "BrewLog"` (today Android exports and reads only the bare `data` object, without curves)
- [ ] Espresso: shot screen, espresso analysis, GaggiMate (started on branch `wip/android-espresso-parity`)

Android and web still need the iOS tools (logic and test cases to port: `BrewCurve/Tools/*.swift`,
`BrewCurve/Audio/StepAnnouncement.swift`, `BrewCurveTests/ToolsTests.swift`):

- [ ] TDS / extraction yield on a brew (`tds`, `beverageWeight`) and the extraction calculator with control chart
- [ ] Water recipes calculator, water profiles (`waterHardness`, `waterAlkalinity`) and `waterId` / `waterName` on brews
- [ ] Grind converter, `micronsPerStep` in the grinder settings, recipe grind size on the selected grinder
- [ ] Spoken step prompts (Android: `TextToSpeech`, web: `speechSynthesis`)
- [ ] Recipe filter by brewer type, valve countdown before Switch valve steps (`Recipe.valveChange`)
- [ ] Home screen widgets (Android: Glance), Git backup (same file and APIs as above), Ask Claude
- [ ] Bean photos (`photos` in the backup) and the label scan (Android: ML Kit text recognition on the device;
  web: photo only, no on-device text recognition)

Test data: `BrewCurveTests/ImportTests.swift` (`backupJSON`, ZIP fixtures) and `BrewCurveTests/BackupTests.swift`
(`webBackupJSON`, a web backup with broken entries) can be reused as fixtures.
