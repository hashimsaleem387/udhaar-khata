#!/bin/bash
# End-to-end test on a real phone: bash tool/e2e.sh <device id>
# Installs a SEPARATE test app (com.hashim.udhaar_khata.e2e), uses only the
# local Firebase emulators, and never touches the real app or its khata.
set -e
DEVICE="${1:?Give the device id from: adb devices}"
ADB="${ADB:-$LOCALAPPDATA/Android/sdk/platform-tools/adb.exe}"
export UDHAAR_E2E=1
"$ADB" -s "$DEVICE" reverse tcp:9099 tcp:9099
"$ADB" -s "$DEVICE" reverse tcp:8080 tcp:8080
firebase emulators:exec --only auth,firestore --project udhaar-khata-22658 \
  "flutter test --no-pub integration_test/shops_test.dart -d $DEVICE --dart-define=FIREBASE_EMULATOR=127.0.0.1"
