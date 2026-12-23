#!/bin/bash
# End-to-end test on a real phone: bash tool/e2e.sh <device id> [test]
#   shops    (default) accounts, shops, moving, offline, staff (4 minutes)
#   network  good, slow, dead and breaking internet; deleting the account
# Installs a SEPARATE test app (com.hashim.udhaar_khata.e2e), uses only the
# local Firebase emulators, and never touches the real app or its khata.
set -e
DEVICE="${1:?Give the device id from: adb devices}"
TEST="${2:-shops}"
ADB="${ADB:-$LOCALAPPDATA/Android/sdk/platform-tools/adb.exe}"
export UDHAAR_E2E=1
"$ADB" -s "$DEVICE" reverse tcp:9099 tcp:9099
if [ "$TEST" = network ]; then
  node tool/bad_internet.mjs & PROXY=$!
  trap 'kill $PROXY' EXIT
  "$ADB" -s "$DEVICE" reverse tcp:8080 tcp:8090 # through the bad internet
  "$ADB" -s "$DEVICE" reverse tcp:8091 tcp:8091 # chooses how bad
  "$ADB" -s "$DEVICE" reverse tcp:8092 tcp:8080 # straight to the emulator
else
  "$ADB" -s "$DEVICE" reverse tcp:8080 tcp:8080
fi
firebase emulators:exec --only auth,firestore --project udhaar-khata-22658 \
  "flutter test --no-pub integration_test/${TEST}_test.dart -d $DEVICE --dart-define=FIREBASE_EMULATOR=127.0.0.1"
