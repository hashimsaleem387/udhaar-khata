#!/bin/bash
# How long does the app take to open? 5 cold starts of the separate test
# app:   bash tool/start_time.sh <device id> <normal profile/release apk>
# (Build it with UDHAAR_E2E=1. Run tool/speed.sh first: it fills in 500
# made-up customers, which stay in the test app.)
DEVICE="${1:?Give the device id from: adb devices}"
APK="${2:?Give the apk}"
SDK="${ANDROID_HOME:-$LOCALAPPDATA/Android/sdk}"
ADB="$SDK/platform-tools/adb.exe"
AAPT="$(ls -d "$SDK"/build-tools/*/aapt.exe | tail -1)"
ID=com.hashim.udhaar_khata.e2e
export MSYS_NO_PATHCONV=1
"$AAPT" dump badging "$(cygpath -w "$APK")" | grep -q "^package: name='$ID'" \
  || { echo "STOP: this apk is not the separate test app"; exit 1; }
"$ADB" -s "$DEVICE" install -r "$(cygpath -w "$APK")" | tail -1
for i in 1 2 3 4 5; do
  "$ADB" -s "$DEVICE" shell "am force-stop $ID; sleep 2; am start -W -n $ID/com.hashim.udhaar_khata.MainActivity | grep TotalTime; sleep 4"
done
echo "First Flutter picture (Android's 'Fully drawn'):"
"$ADB" -s "$DEVICE" logcat -d | grep "Fully drawn $ID" | tail -5 | sed 's/.*Fully drawn/Fully drawn/'
