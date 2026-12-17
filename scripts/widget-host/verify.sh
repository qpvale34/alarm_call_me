#!/usr/bin/env bash
# Only use the disposable GitHub emulator. No app data or keys from a user's phone.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" == 1 ]]
sdk="$ANDROID_HOME"
tools="$sdk/build-tools/35.0.0"
jar="$sdk/platforms/android-35/android.jar"
src="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
mkdir "$tmp/classes"
javac --release 8 -cp "$jar" -d "$tmp/classes" "$src/LauncherTest.java"
"$tools/d8" --lib "$jar" --min-api 26 --output "$tmp" "$tmp"/classes/dev/notecaller/launchertest/*.class
"$tools/aapt2" link -I "$jar" --manifest "$src/AndroidManifest.xml" -o "$tmp/host.apk"
zip -jq "$tmp/host.apk" "$tmp/classes.dex"
key="$HOME/.android/debug.keystore"
if [[ ! -e "$key" ]]; then
  key="$tmp/test.jks"
  keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias androiddebugkey \
    -dname CN=WidgetTest -keyalg RSA -validity 2
fi
sign=("$tools/apksigner" sign --ks "$key" --ks-pass pass:android --ks-key-alias androiddebugkey)
"${sign[@]}" "$tmp/host.apk"
adb install -t "$tmp/host.apk"
adb shell appwidget grantbind --package dev.notecaller.launchertest
adb shell getprop ro.product.cpu.abilist
failed=0
for apk in "$@"; do
  echo "Testing $apk"
  # Historical runs used different signing keys. Only re-sign a disposable copy
  # when explicitly comparing past releases. Never modify the uploaded APK.
  if [[ "${COMPARE_PAST_BUILDS:-}" == true ]]; then
    "${sign[@]}" --out "$tmp/previous.apk" "$apk"
    apk="$tmp/previous.apk"
  fi
  adb install "$apk"
  adb logcat -c
  adb shell 'am instrument -w dev.notecaller.launchertest/.LauncherTest\$Seed' | tee "$tmp/seed"
  adb shell am instrument -w dev.notecaller.launchertest/.LauncherTest | tee "$tmp/result"
  if ! grep -q 'INSTRUMENTATION_CODE: -1' "$tmp/seed" || ! grep -q 'INSTRUMENTATION_CODE: -1' "$tmp/result"; then
    adb logcat -d -v brief | grep -iE 'widget|RemoteViews|AndroidRuntime|Inflat[eio]|exception' | grep -v 'BestClock' | tail -100 || true
    failed=1
  fi
  adb uninstall com.notecaller.app
done
exit "$failed"
