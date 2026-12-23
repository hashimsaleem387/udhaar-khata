# Progress: ready for other shopkeepers

Goal: safe for other shopkeepers to use. Only release-critical work.
Branch: `phase-1-accounts-shops` (not pushed). Firebase project:
`udhaar-khata-22658` (Udhaar Khata's own, free plan). Nothing has been
deployed, and nothing paid was switched on.

| Step | State |
|---|---|
| 0. Baseline commit | Done |
| 1. Google sign-in | Built for Android and web. Not yet tried with a real Google account. Phone OTP is off (`PHONE_LOGIN`) |
| 2. Profile + shop, data comes back | Done, passed on the phone. The profile is the owner's name, phone and city on the shop form |
| 3. Data per shop, rules, A cannot see B | Done, 45 rules tests. Rules NOT published by this work |
| 4. Safe move of the old khata | Done, passed on the phone (backup first, numbers compared, old file kept) |
| 5. Offline + sync, who changed what | Done, passed on the phone. The web app also opens offline |
| 6. No overflows on small phones | Done: 320 dp, text up to x2, keyboard open |
| 7. Release web + signed APK | Web: built in `build/web`. APK: BLOCKED, see 1 below |

## To do, in this order
1. **Hashim:** in `android/key.properties`, make `keyPassword` the same as
   `storePassword`. (The key file is PKCS12, which has only one password.)
2. `flutter build apk --release`, then check the signer is not the debug
   key: `apksigner verify --print-certs`. An `app-release.apk` dated 20 Dec
   is OLD and debug-signed: never share it.
3. **Needs Hashim's OK:** add the upload key's SHA-1 and SHA-256 to the
   Android app in Firebase. Only the debug key is there, so Google sign-in
   would fail in the release APK. (Play Store: also add Play's own key.)
4. **Needs Hashim's OK:** publish the rules:
   `firebase deploy --only firestore:rules,firestore:indexes`
5. **Needs Hashim's OK:** publish the web app: `firebase deploy --only hosting`
6. Sign in with two real Google accounts and check that neither sees the
   other's shop.
7. Fill in [DEVELOPER NAME] and [CONTACT EMAIL] in `docs/privacy-policy.html`.

## Watch out
- **The Infinix has the debug app with a khata in it.** The release APK has
  another signature and cannot install over it; uninstalling deletes that
  khata. First make a backup in the app and share it off the phone.
  A copy from 23 Dec is on the PC in
  `C:\Final_Projects\Udhar_System\khata_phone_backup_*` (private: customer data).
- Test on the Infinix only, and only with `tool/e2e.sh`: it installs a
  separate app. Never run `flutter test integration_test` directly there.
- Never build a release with `--no-pub`: test plugins can leak in. After
  adding a plugin, check the web build has it. A stale list in
  `.dart_tool/flutter_build` once left Firebase out of the web app.

## How to check
- `flutter analyze` and `flutter test`
- `cd firestore_tests && npm test` (local emulator only)
- `bash tool/e2e.sh <device id>` (phone unlocked, about 4 minutes)
