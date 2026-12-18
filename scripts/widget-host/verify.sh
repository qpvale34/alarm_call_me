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
key="$tmp/test.jks"
keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias androiddebugkey \
  -dname CN=WidgetTest -keyalg RSA -validity 2
sign=("$tools/apksigner" sign --ks "$key" --ks-pass pass:android --ks-key-alias androiddebugkey)
"${sign[@]}" "$tmp/host.apk"
adb install -t "$tmp/host.apk"
adb shell appwidget grantbind --package dev.notecaller.launchertest
adb shell getprop ro.product.cpu.abilist
adb shell setprop log.tag.WidgetFlow DEBUG
failed=0
check_host() {
  adb shell am instrument -w -e state "$1" dev.notecaller.launchertest/.LauncherTest | tee "$tmp/result"
  adb logcat -d -v brief -s WidgetFlow || true
  if ! grep -q 'INSTRUMENTATION_CODE: -1' "$tmp/result"; then
    adb logcat -d -v brief | grep -iE 'WidgetTapTest|HomeNoteWidget|RemoteViews|AndroidRuntime|flutter|Background activity start|MainActivity|notecaller.app/.+Activity|AppWidgetHostView|PendingIntent' | tail -80 || true
    adb shell dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' || true
    failed=1
  fi
}
for apk in "$@"; do
  echo "Testing original $apk on first install"
  adb install "$apk"
  adb logcat -c
  check_host locked
  adb uninstall com.notecaller.app

  # Only the fixture writer needs matching signatures. The uploaded APK and
  # its signing key are never modified or used to sign instrumentation.
  echo "Testing temporary copy of $apk with a sample note"
  "${sign[@]}" --out "$tmp/fixture.apk" "$apk"
  adb install "$tmp/fixture.apk"
  adb logcat -c
  adb shell 'am instrument -w dev.notecaller.launchertest/.LauncherTest\$Seed' | tee "$tmp/seed"
  grep -q 'INSTRUMENTATION_CODE: -1' "$tmp/seed"
  check_host unlocked
  adb shell 'am instrument -w -e mode inspect dev.notecaller.launchertest/.LauncherTest\$Seed'
  adb uninstall com.notecaller.app
done
exit "$failed"
