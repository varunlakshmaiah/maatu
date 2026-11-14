#!/usr/bin/env bash
# Installs the debug build on a running emulator or device and checks the basics:
# the app starts, its accessibility service binds, and the bubble appears on a focused text field.
# Usage: scripts/android-smoke.sh   (build first: cd android && ./gradlew assembleDebug)
# It enables Maatu's accessibility service, keeping any others that are on.
set -euo pipefail
cd "$(dirname "$0")/.."

apk=android/app/build/outputs/apk/debug/app-debug.apk
[ -f "$apk" ] || { echo "build the app first: cd android && ./gradlew assembleDebug" >&2; exit 1; }
adb get-state >/dev/null

adb install -r "$apk" >/dev/null
adb shell pm grant app.maatu android.permission.RECORD_AUDIO 2>/dev/null || echo "note: could not grant the microphone over adb; allow it in the app"
service=app.maatu/app.maatu.MaatuService
enabled=$(adb shell settings get secure enabled_accessibility_services | tr -d '\r')
others=$(echo "$enabled" | tr ':' '\n' | grep -v -x -e "$service" -e null -e '' | paste -sd: - || true)
# Written without Maatu, then with it: after a reinstall the setting can still name Maatu, and Android only
# binds the service again when the value changes.
adb shell settings put secure enabled_accessibility_services "${others:-null}"
# Two writes in quick succession can be seen as no change at all.
sleep 2
adb shell settings put secure enabled_accessibility_services "${others:+$others:}$service"
adb shell settings put secure accessibility_enabled 1

adb logcat -c
adb shell am start -n app.maatu/.MainActivity >/dev/null
sleep 5

fail=0
# No `grep -q` in checks: it closes the pipe early, and with pipefail that reads as a failure.
# Tries for up to 20 s: a slow emulator (CI) can take that long to bind the service and add its window.
check() { for _ in $(seq 10); do if eval "$2" >/dev/null 2>&1; then echo "ok    $1"; return; fi; sleep 2; done; echo "FAIL  $1"; fail=1; }
check "app process is running" 'adb shell pidof app.maatu | grep .'
check "no crash in the log" '! adb logcat -d | grep "FATAL EXCEPTION.*\|Process: app.maatu"'
check "accessibility service is bound" 'adb shell dumpsys accessibility | grep "Bound services:.*label=Maatu"'
check "bubble window exists" 'adb shell dumpsys window windows | grep "u0 app.maatu}"'

# The home screen's own "Try it" field should bring the bubble up (older Android reports its hint as text).
# Scroll until it shows: on a fresh install the setup steps above it are long, and on a small screen one swipe
# is not enough.
field=""
# Swipe within the screen: the CI emulator is 320x640, a phone is several times taller.
height=$(adb shell wm size | tr -d '\r' | grep -o '[0-9]*x[0-9]*' | tail -1 | cut -dx -f2)
for _ in $(seq 8); do
  field=$(adb exec-out uiautomator dump /dev/tty 2>/dev/null | tr '<' '\n' | grep -E '(hint|text)="Tap here' | grep -o 'bounds="\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]"' | head -1 | tr -c '0-9' ' ' || true)
  [ -n "${field// /}" ] && break
  adb shell input swipe 100 $((height * 7 / 10)) 100 $((height * 3 / 10)) >/dev/null
  sleep 1
done
# Blank when the field never came on screen, which fails the run.
if [ -n "${field// /}" ]; then
  # shellcheck disable=SC2086
  set -- $field
  adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2))
  sleep 2
  check "bubble shows on a focused field" 'adb shell dumpsys window windows | grep -A12 "u0 app.maatu}" | grep "mViewVisibility=0x0"'
else
  echo "FAIL  could not find the test field on screen"; fail=1
fi
if [ $fail = 1 ]; then
  echo "--- on screen:"
  adb exec-out uiautomator dump /dev/tty 2>/dev/null | tr '<' '\n' | grep -o 'text="[^"]\+"\|resource-id="[^"]*permission[^"]*"' | head -25 || true
  echo "--- Maatu windows:"
  adb shell dumpsys window windows | grep -i "maatu" | head -10 || true
fi
exit $fail
