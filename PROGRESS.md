# Progress: ready for other shopkeepers

Goal: safe for other shopkeepers to use. Only release-critical work.
Branch: `phase-1-accounts-shops`. Firebase project: `udhaar-khata-22658`
(Udhaar Khata's own, free plan).

| Step | State |
|---|---|
| 0. Baseline commit | Done |
| 1. Google sign-in | In progress |
| 2. Profile + shop, data comes back | Built, being checked |
| 3. Data per shop, rules, A cannot see B | Built, being checked |
| 4. Safe move of the old khata | Built, being checked |
| 5. Offline + sync, who changed what | Built, being checked |
| 6. No overflows on small phones | Not checked yet |
| 7. Release web + signed APK | Not started |

## Needs Hashim's OK (nothing here was done without asking)
- [ ] Add the upload key's fingerprint in Firebase. Only the debug key is
      there, so Google sign-in does not work in the release APK yet.
- [ ] Publish `firestore.rules` to the real project.
- [ ] Publish the web version (and allow its address for sign-in).

## How to check
- `flutter analyze` and `flutter test`
- `cd firestore_tests && npm test` (local emulator only)
- End to end: see the top of `integration_test/shops_test.dart`
