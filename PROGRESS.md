# Progress: ready for Google Play?

**Not yet.** The code, the signed bundle and the store texts are done. What is
left needs Hashim: publishing the rules and pages, the release key in Firebase,
a name and email, and one real Google sign-in. Nothing has been deployed and
nothing paid was switched on.

Branch `phase-1-accounts-shops`. Firebase project `udhaar-khata-22658` (free
plan). Status 23 Dec 2026: 813 Flutter tests and 51 rules tests pass; the
analyzer has no errors or warnings (2 notes in the git-ignored `tool/_inspect.dart`).

## Why it said "No internet"
1. The phone gets an IPv6 address (from Wi-Fi calling) that leads nowhere.
   Firestore tried 8 such addresses one by one and gave up after 10 s, before
   the working IPv4 ones. `UdhaarApp.kt` makes it try them side by side.
2. The app called every timeout "No internet". `cloud_problem.dart` now checks
   the real connection first, and logs and shows the real reason.
3. **Still open:** the rules that are live are OLD. They refuse the new shop
   details, so creating a shop on the real project fails with
   `permission-denied` until the new rules are published (step 1 below).

## Measured on the Infinix (500 customers, 10,000 entries)
| | Before | After |
|---|---|---|
| Firestore answers | never ("unavailable" after 10.6 s) | 1.7-2.2 s, then 0.6 s |
| Saving an entry (stored on the phone) | 1.3 s | 0.16-0.25 s; release 0.12-0.16 s |
| App start to customer list, profile | 2.1-2.4 s | 0.7-0.8 s |
| Cold start (Android's TotalTime) | 1.9-2.4 s, profile | 0.8-1.4 s, release |
| First start with a big new khata | list after 15 s or more | 0.4 s |
| Scrolling | 60 fps | 60 fps |
| Creating a shop, good internet (local emulator) | - | 1.7-1.9 s |

While a very big khata is new on a phone (once, about a minute), saving takes
0.6-0.9 s.

## To do, in this order
1. **Needs Hashim's OK:** `firebase deploy --only firestore:rules,firestore:indexes`
2. Firebase console → Project settings → the Android app → Add fingerprint: the
   upload key's SHA-1 and SHA-256 (`keytool -list -v` on the key shows them).
3. Fill in [DEVELOPER NAME] and [CONTACT EMAIL] in `web/privacy-policy.html` and
   `web/delete-account.html`.
4. **Needs Hashim's OK:** `flutter build web --release`, then
   `firebase deploy --only hosting`. Until then the privacy and deletion links
   in the app and the store open nothing.
5. Two real Google accounts: sign in, make a shop, check that neither sees the
   other's shop, delete one account.
6. Upload the bundle to a testing track. Then add Play's App Signing SHA-1 and
   SHA-256 to Firebase too, or sign-in fails for everyone who installs from Play.

## Watch out
- Before changing `UdhaarApp.kt`: the two gRPC settings must be set before
  Firestore starts. Check them again after upgrading `cloud_firestore`.
- Deleting is only allowed for the OWNER, in their OWN shop, after closing it
  ("Delete my account"). Never widen that rule.
- Private phone backups are on the PC in
  `C:\Final_Projects\Udhar_System\khata_phone_backup_*`. The one of 10:58 holds
  the only copy of a khata with 1 customer. Never delete them.
- Test on the Infinix only, and only with the scripts in `tool/`: they use a
  separate app (`.e2e`). Never run `flutter test integration_test` directly.
- Never build a release with `--no-pub`: test plugins can leak in.
- Each upload to Play needs a higher number after the `+` in `pubspec.yaml`.

## How to check
- `flutter analyze` and `bash tool/test.sh` (all tests, in parts)
- `cd firestore_tests && npm test` (local emulator only)
- `bash tool/e2e.sh <device id>`: accounts, shops, offline, staff, moving
- `bash tool/e2e.sh <device id> network`: good, slow, dead, breaking internet
- `bash tool/speed.sh <device id> <apk>`: speed with a big khata
- `flutter test --update-goldens tool/store_screenshots_test.dart`: screenshots
