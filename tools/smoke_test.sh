#!/bin/bash
# Installs the simulator build, opens each tab, plays a test video and takes screenshots.
# Fails if the app is no longer running at any step. Usage: smoke_test.sh App.app screenshots-dir
set -euo pipefail
APP="$1"
OUT="$2"
BUNDLE=com.malekalhamwe.shahidxr
mkdir -p "$OUT"

UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = [d for runtime, items in json.load(sys.stdin)["devices"].items() if "iOS" in runtime for d in items
           if d["name"].startswith("iPhone")]
devices.sort(key=lambda d: "Pro Max" not in d["name"])
print(devices[0]["udid"])')
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl install "$UDID" "$APP"
DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)
mkdir -p "$DATA/Documents"
swift tools/make_test_video.swift "$DATA/Documents/Sample.mp4"

# ONLY="name name" runs just those steps.
shot() {
  local name="$1"; shift
  if [ -n "${ONLY:-}" ] && [[ " $ONLY " != *" $name "* ]]; then return 0; fi
  local pid
  rm -f "$DATA/Documents/smoke.txt"
  pid=$(xcrun simctl launch --terminate-running-process --stdout="$OUT/$name.log" --stderr="$OUT/$name.log" \
        "$UDID" "$BUNDLE" "$@" | awk '{print $NF}')
  sleep 12
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png" >/dev/null
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "::error::The app stopped running during step '$name'"
    sleep 8
    tail -n 40 "$OUT/$name.log" 2>/dev/null || true
    python3 "$(dirname "$0")/crash_summary.py" || true
    cp -R ~/Library/Logs/DiagnosticReports "$OUT/reports" 2>/dev/null || true
    exit 1
  fi
  local video=""
  if [[ "$*" == *-autoplay* ]]; then
    video=$(cat "$DATA/Documents/smoke.txt" 2>/dev/null || true)
    if ! [[ "$video" =~ frames=[1-9][0-9]*\ position=[1-9] ]]; then
      echo "::error::The test video did not play in step '$name' (${video:-no report})"
      exit 1
    fi
  fi
  echo "ok: $name $video"
}

shot 01-home -startTab home
shot 02-streaming -startTab streaming
shot 03-web -startTab streaming -openURL https://www.youtube.com/
shot 04-cinema -startTab cinema -autoplay YES
shot 05-enhance -startTab enhance -autoplay YES
shot 06-more -startTab more
shot 07-home-arabic -startTab home -AppleLanguages "(ar)" -AppleLocale ar
shot 08-cinema-arabic -startTab cinema -autoplay YES -AppleLanguages "(ar)" -AppleLocale ar
for screen in assistant translator cinemaStudio gaming workspace memories queue together controls benchmarks settings; do
  shot "09-$screen" -startTab more -screen "$screen" -AppleLanguages "(ar)" -AppleLocale ar
done
# The virtual room, the 360 view and the AI stages while a video plays. Last, because the app keeps these choices.
shot 10-room -startTab cinema -autoplay YES -stage room
shot 11-sphere -startTab cinema -autoplay YES -stage sphere360
shot 12-ai -startTab cinema -autoplay YES -aiOn YES -stage screen
