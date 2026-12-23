#!/bin/bash
# Speed test on a real phone: bash tool/speed.sh <device id> <speed_test apk>
# Build the apk first (profile mode, separate test app, own storage):
#   UDHAAR_E2E=1 flutter build apk --profile --target-platform android-arm64 \
#     -t integration_test/speed_test.dart
DEVICE="${1:?Give the device id from: adb devices}"
APK="${2:?Give the apk}"
SDK="${ANDROID_HOME:-$LOCALAPPDATA/Android/sdk}"
ADB="$SDK/platform-tools/adb.exe"
AAPT="$(ls -d "$SDK"/build-tools/*/aapt.exe | tail -1)"
ID=com.hashim.udhaar_khata.e2e
export MSYS_NO_PATHCONV=1
# Never install anything over the real app: it holds a real khata.
"$AAPT" dump badging "$(cygpath -w "$APK")" | grep -q "^package: name='$ID'" \
  || { echo "STOP: this apk is not the separate test app"; exit 1; }
"$ADB" -s "$DEVICE" install -r "$(cygpath -w "$APK")" | tail -1
"$ADB" -s "$DEVICE" shell am force-stop $ID
"$ADB" -s "$DEVICE" shell input keyevent KEYCODE_WAKEUP
SINCE="$("$ADB" -s "$DEVICE" shell date '+%m-%d\ %H:%M:%S.000' | tr -d '\r')"
"$ADB" -s "$DEVICE" shell am start -n $ID/com.hashim.udhaar_khata.MainActivity > /dev/null
for _ in $(seq 1 80); do
  sleep 2
  OUT="$("$ADB" -s "$DEVICE" logcat -d -T "${SINCE//\\/}" -s flutter:I Firestore:W)"
  grep -qE "SPEED done|Some tests failed|All tests passed|TestFailure" <<< "$OUT" && break
done
grep -E "SPEED|TestFailure|EXCEPTION|Expected|Could not reach|ERROR" <<< "$OUT" | cut -c1-260
