#!/bin/bash
# A simulator launch checks UI startup only, not cross-app playback capture.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t hearclip-ipad)"
trap 'rm -rf "$work"' EXIT
mkdir -p dist
xcrun simctl list devices available -j > "$work/devices.json"
device="$(python3 - "$work/devices.json" <<'PY'
import json, re, sys
devices = json.load(open(sys.argv[1]))["devices"]
for runtime in sorted(devices, reverse=True):
    if re.search(r"\.iOS-27-\d+", runtime):
        for dev in devices[runtime]:
            if dev["name"].startswith("iPad") and dev.get("isAvailable"):
                print(runtime, dev["name"], file=sys.stderr)
                print(dev["udid"])
                sys.exit(0)
sys.exit("No iPad simulator for iOS 27 available")
PY
)"
xcrun simctl bootstatus "$device" -b
xcodebuild -quiet -project HearClip.xcodeproj -scheme HearClip -configuration Release \
  -sdk iphonesimulator -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath "$work/DerivedData" CODE_SIGNING_ALLOWED=NO build
app="$work/DerivedData/Build/Products/Release-iphonesimulator/HearClip.app"
id="$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")"
xcrun simctl install "$device" "$app"
xcrun simctl launch "$device" "$id" | tee "$work/launch.txt"
pid="$(awk '/: [0-9]+$/ {print $NF}' "$work/launch.txt")"
[[ -n "$pid" ]]
sleep 5
kill -0 "$pid"
xcrun simctl io "$device" screenshot dist/iPad-launch.png
xcrun simctl terminate "$device" "$id"
echo "iPad simulator launch passed."
