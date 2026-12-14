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

shot() {
  local name="$1"; shift
  local pid
  rm -f "$DATA/Documents/smoke.txt"
  pid=$(xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE" "$@" | awk '{print $NF}')
  sleep 12
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png" >/dev/null
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "::error::The app stopped running during step '$name'"
    cp ~/Library/Logs/DiagnosticReports/ShahidXR* "$OUT/" 2>/dev/null || true
    head -c 3000 "$OUT"/ShahidXR*.ips 2>/dev/null || true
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

shot 1-home -startTab home
shot 2-streaming -startTab streaming
shot 3-web -startTab streaming -openURL https://www.youtube.com/
shot 4-cinema -startTab cinema -autoplay YES
shot 5-enhance -startTab enhance -autoplay YES
shot 6-settings -startTab settings
shot 7-home-arabic -startTab home -AppleLanguages "(ar)" -AppleLocale ar
shot 8-cinema-arabic -startTab cinema -autoplay YES -AppleLanguages "(ar)" -AppleLocale ar
