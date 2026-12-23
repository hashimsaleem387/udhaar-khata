# Progress: ready for other shopkeepers

Goal: safe for other shopkeepers to use. Only release-critical work.
Branch: `phase-1-accounts-shops` (not pushed). Firebase project:
`udhaar-khata-22658` (Udhaar Khata's own, free plan). Nothing has been
deployed, and nothing paid was switched on.

Status on 23 Dec 2026: 807 Flutter tests and 45 rules tests pass; analyzer
has no errors or warnings (2 info notes in `tool/_inspect.dart`).

| Step | Status | Proof | Still missing |
|---|---|---|---|
| 1. Google sign-in | Partly | `sign_in_service.dart`, `test/sign_in_test.dart`; Google is switched on in the project | A real Google account; the release key in Firebase |
| 2. Profile + shop, data comes back | Done | `integration_test/shops_test.dart` on the Infinix ("both shops found", "khata downloaded") | - |
| 3. Data per shop, A cannot see B | Partly | `firestore_tests/isolation.test.js`, `rules.test.js` | Publishing these rules |
| 4. Safe move of the old khata | Partly | `khata_mover.dart`, `test/khata_merge_test.dart`, "cloud numbers match" on the Infinix | Hashim's real khata has not been moved |
| 5. Offline, sync, who changed what | Done | "offline changes arrived, signed" on the Infinix, `two_users_offline.test.js` | - |
| 6. No overflows on small phones | Done | `test/small_phone_test.dart`, `test/screen_audit_test.dart` | - |
| 7. Release web + signed APK | Partly | `build/web` works in Chrome on the Infinix | The signed APK (key password, see 1 below) |

Steps 2, 4 and 5 were proven with made-up people on local Firebase
emulators, not on the real project.

Waiting for Hashim's reply before any new work.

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
