# Publishing BrewCurve to Google Play Store

This guide walks you through signing, bundling, and publishing BrewCurve to the Google Play Store, as well as setting up automated updates via GitHub.

---

## 1. The signing key

Android installs an update only if it carries the same key as the installed app. All APKs on GitHub are therefore signed
with one permanent key. Its certificate fingerprint is in [`android/signing-cert.sha256`](../android/signing-cert.sha256);
the key itself is never in git.

**Keep a copy of the key in a safe place, such as a password manager.** If it is lost, no installed app can be updated any
more: everybody has to export a backup, uninstall the app and install it again.

### 1.1 On GitHub

Settings → Secrets and variables → Actions → New repository secret:

| Name | Value |
|---|---|
| `KEYSTORE_BASE64` | the key file (PKCS12) as Base64 text, one line |
| `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD` | only if they are not `brewcurve` |

[`scripts/android-signing.sh`](../scripts/android-signing.sh) checks the key against the fingerprint before the build and
the APK after it. Without the secret, a pull request still builds an APK for testing, but nothing is released.

A new key, for example for a fork:

```bash
keytool -genkeypair -storetype PKCS12 -keystore key.p12 -storepass brewcurve -alias brewcurve \
  -keyalg RSA -keysize 2048 -dname "CN=BrewCurve" -validity 11000
base64 -w0 key.p12                                                        # → KEYSTORE_BASE64
keytool -exportcert -keystore key.p12 -storepass brewcurve -alias brewcurve | sha256sum   # → android/signing-cert.sha256
```

### 1.2 On your computer

Create `android/keystore.properties` (git-ignored):

```properties
storeFile=/absolute/path/to/key.p12
storePassword=brewcurve
keyAlias=brewcurve
keyPassword=brewcurve
```

---

## 2. Building the Production Release Bundle (.aab)

Google Play mandates the **Android App Bundle (`.aab`)** format for all new app submissions.

### 2.1 Run Tests & Build the Bundle

BrewCurve enforces running the unit test suite and lint checks before building:

```bash
# 1. Run unit tests
./android/gradlew -p android testDebugUnitTest

# 2. Compile optimized, R8-shrunk App Bundle
./android/gradlew -p android bundleRelease
```

The signed `.aab` file will be generated at:
`android/app/build/outputs/bundle/release/app-release.aab`

---

## 3. Google Play Console Setup

1. **Create Developer Account**:
   - Register at [Google Play Console](https://play.google.com/console).
   - Pay the one-time registration fee ($25).

2. **Create New App**:
   - Click **Create App**.
   - App Name: `BrewCurve` (or `BrewCurve - Coffee Companion`).
   - Default Language: English (or German).
   - App or Game: **App**.
   - Free or Paid: **Free**.

3. **Complete Store Presence**:
   - **Short description**: Clean, private specialty coffee journal and pour-over timer.
   - **Full description**: Mention zero ads, zero trackers, offline-first, Beanconqueror backup support, recipe scaling, and custom pour curves.
   - **Screenshots**: Upload high-res phone screenshots of the Timer, Journal, Brew Detail, and Recipe Library.
   - **App Icon**: 512×512 PNG (can be exported from `BrewCurve/Assets.xcassets/AppIcon.appiconset/AppIcon.png`).

4. **Data Safety & Privacy Policy**:
   - **Does your app collect or share user data?**: Select **No**.
   - BrewCurve stores all coffee journals, grinders, beans, and recipes locally on the device (`Encrypted / private local storage`).
   - Internet access is strictly used for optional recipe feed synchronization and checking GitHub for updates when sideloaded.
   - Provide a privacy policy URL (e.g. your GitHub repository's `README.md` or a hosted page on GitHub Pages).

5. **Release Tracks**:
   - Start with **Internal testing** or **Closed testing** track.
   - Upload `app-release.aab`.
   - Add testers or invite yourself via email to test the Play Store installation on your device.
   - Once tested, promote to **Production**.

---

## 4. In-App Updates vs. Google Play Developer Policy

> [!IMPORTANT]
> **Google Play Developer Distribution Agreement (Section 4.5)** strictly prohibits apps installed via Google Play from downloading and installing executable `.apk` binaries from external third-party sources (such as GitHub Releases).
>
> - **Sideloaded APKs (GitHub / Direct download)**: Use the built-in **In-App Updater** (`Settings > About & Updates > Check for updates`), which downloads new `.apk` assets directly from GitHub Releases and triggers Android's package installer via `FileProvider`.
> - **Google Play Releases**: Once installed from Google Play, updates are distributed seamlessly and automatically through the Google Play Store client itself.

---

## 5. Automated CI/CD via GitHub Actions

When you push code or tags to GitHub, `.github/workflows/android.yml` automatically:
1. Validates code and executes all unit tests.
2. Builds the debug APK and release bundle.
3. Automatically publishes releases and attaches `BrewCurve-debug.apk` and `BrewCurve.aab` to GitHub Releases whenever a Git tag is pushed (e.g. `git tag v1.0.1 && git push origin v1.0.1`).

### Optional: Automating Signed Builds in GitHub Actions
To produce signed APKs and bundles in GitHub Actions, add these repository secrets in **GitHub > Settings > Secrets and variables > Actions**:
- `KEYSTORE_BASE64`: see [1.1](#11-on-github)