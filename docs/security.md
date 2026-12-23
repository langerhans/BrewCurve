# Security and privacy rules

- **No accounts, no analytics.** Data stays in the app's own storage, on iOS under Data Protection. The privacy manifest
  (`PrivacyInfo.xcprivacy`) declares no tracking and no data collection.
- **Network:** the public recipe list (HTTPS, at most 1 MB, checked like any imported recipe, can be turned off), the Android
  update check, and what the user sets up: Git backup to their own repository, a GaggiMate in the local network, a La Marzocco
  account. Tokens and keys are kept in the Keychain (iOS) or the Android Keystore.
- **Camera:** only to photograph a bag. The label is read on the device; photos stay in the app and in the user's backup file.
- **Imported files are untrusted:** limited in size (200 MB, 100 MB per ZIP entry), read leniently, then cleaned and clamped
  like typed input. Stored recipes are checked again when they are read.
- **Bluetooth is untrusted:** packets are checked for length, header and range, and values are clamped. Device names are cleaned
  and the scan list is limited. The app connects only to a scale the user picked.
- **Write allowlist:** only the fixed commands for tare and timer are ever written to a scale.
- **Limits:** a recording ends after 30 minutes at 10 Hz at most; live buffers are limited.
- **No secrets in git:** the signing team is in the ignored `Config/Local.xcconfig`, the Android key in a GitHub secret
  ([play-store.md](play-store.md)).
