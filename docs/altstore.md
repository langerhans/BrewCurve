# Updates via AltStore

Every merge to `main` that changes the iOS app is built on the home server: a new unsigned `BrewCurve.ipa` is published
as a GitHub release once the unit tests pass, and the AltStore source is updated. AltStore shows the update, you tap
**Update**, and AltStore signs the app with your own Apple ID. No paid developer account and no Codemagic.

Changing only `Shared/recipes.json` doesn't need an app update at all: the **Recipes** workflow publishes the
list in a few seconds and the app picks it up within a few hours (or right away via
**Settings → Recipes, backup & data → Check now**).

```
push to main ──► home server ──► GitHub release v<version>  (BrewCurve.ipa, .apk)
                                          └─► branch "sidestore": source.json, recipes.json, icon-<hash>.png
                .github/workflows/recipes.yml ─► branch "sidestore": recipes.json
AltStore ◄── https://raw.githubusercontent.com/proelio57/BrewCurve/sidestore/source.json
BrewCurve app ◄── https://raw.githubusercontent.com/proelio57/BrewCurve/sidestore/recipes.json
```

The icon's file name changes with the picture, because AltStore keeps pictures by their address. If an old icon still
shows, clear AltStore's cache: AltStore → Settings → Clear Cache.

If the server can't release, start the **iOS** or **Android** workflow by hand on `main` (Actions → Run workflow): it
builds and publishes the same way on GitHub.

The branch keeps its old name `sidestore`: the source URL and the recipe list URL in the app point to it.

## Setup

The workflows publish to this repository, `proelio57/BrewCurve` (public on GitHub). They need
Settings → Actions → General → Workflow permissions: **Read and write permissions**. Then recipe
updates publish on every push to `main`.

## On the iPhone

You need **AltStore Classic** and an **AltServer** that signs and refreshes the apps. That is either a computer
(Mac or Windows PC) in the same Wi-Fi, or, without a computer, the **Remote AltServer** below.

> **AltStore PAL is not enough.** The EU marketplace version of AltStore only installs apps that Apple has
> notarized (each app needs a `marketplaceID`). BrewCurve is signed with your own free Apple ID, so it needs
> AltStore Classic. If AltStore says "missing a marketplaceID", you have PAL.

1. Install AltServer on the computer and AltStore Classic on the iPhone ([altstore.io](https://altstore.io)),
   signing in with your Apple ID (a free one is enough).
2. Add the source: open `altstore://source?url=https://raw.githubusercontent.com/proelio57/BrewCurve/sidestore/source.json`
   on the iPhone, or in AltStore **Browse → Sources → +** and enter
   `https://raw.githubusercontent.com/proelio57/BrewCurve/sidestore/source.json`.
3. Install **BrewCurve** from the source once. If you installed BrewCurve another way before, export your recipes first,
   in case it installs as a separate app.
4. New builds then show up under **My Apps → Update**. `raw.githubusercontent.com` caches for about 5 minutes.

### Without a computer: Remote AltServer (LocalDevVPN)

AltStore Classic can refresh and install apps without a computer in the same Wi-Fi by using a **Remote AltServer**.
It works with a free Apple ID.

1. Install **[LocalDevVPN](https://apps.apple.com/us/app/localdevvpn/id6755608044)** from the App Store
   ([source on GitHub](https://github.com/jkcoxson/LocalDevVPN)). Open it, tap **Connect** and allow the VPN
   profile (the iPhone needs a passcode). Keep it connected while AltStore installs or refreshes apps, otherwise the
   Remote AltServer can't be reached.
2. In AltStore Classic open **Settings → Set up Remote AltServer** and follow the steps in the app.
3. Sign in with your (free) Apple ID, then add the source and install BrewCurve as above.

This feature is still in beta and the steps may change; AltStore's own guide has the current ones:
[faq.altstore.io/altstore-classic/no-computer-instructions](https://faq.altstore.io/altstore-classic/no-computer-instructions).
AltStore Classic itself is installed once the usual way (AltServer on a computer).

Without a source you can also install a release's `BrewCurve.ipa` directly (GitHub → Releases) with AltStore's
**My Apps → +** or with Sideloadly; then every update is a new install of the newer `.ipa`.

## Good to know

- **Widgets** need an App Group shared by the app and the widget extension. The CI build writes the entitlement
  into the unsigned IPA with `ldid` (`scripts/build-ipa.sh`); AltStore registers the group for your Apple ID and
  updates `ALTAppGroups` in Info.plist, which the app reads. If the widgets only say "Open BrewCurve once", the
  group is missing: reinstall from the source, then open the app once.
- **Version numbers**: semantic versioning from the Conventional Commits of the merge (`scripts/next-version.sh`):
  a `fix` raises the patch (2.12.0 → 2.12.1), a `feat` the minor (→ 2.13.0), a breaking change the major. iOS and
  Android publish the same version into one release, and a re-run of a release keeps its version. The iOS build
  number is one above the last published one (`scripts/next-build.sh`), Android's versionCode follows from the version
  (`scripts/version-code.sh`).
- **Changelog**: the notes of the release (`RELEASE_NOTES.md`, grouped by platform, a line that is the same for several platforms appears once under "iOS & Android" or "All platforms"; otherwise the commit subjects)
  are the update description in AltStore.
- **Free Apple ID**: apps have to be refreshed every 7 days, at most 3 apps are active at once and 10 app IDs
  can be created per week. The Live Activity is an app extension and needs its own app ID, so BrewCurve uses two.
  If you run out, remove the extension when AltStore asks; BrewCurve then works without the Lock Screen view.
- **Refreshing**: AltServer renews the signature in the background while the computer is on and in the same
  Wi-Fi; with the Remote AltServer, LocalDevVPN has to be connected. Otherwise open AltStore and tap
  **Refresh All** before the 7 days are over.
- **Pull requests** run the unit tests. They don't build an `.ipa`, so an error that only the release build has shows up
  after the merge. The label `ui-tests` starts the UI tests; to run them again, remove the label and set it again.
- **Manual run**: Actions → iOS → *Run workflow*.
- **Test the publishing locally**: `scripts/sidestore-publish.sh` takes `RELEASE_GIT_URL` to push to a local
  repository instead of GitHub.
