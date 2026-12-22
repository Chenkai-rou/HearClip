#!/bin/bash
# Host QA only. With full Xcode installed, additionally build both apps without signing.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t hearclip-qa)"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$work"' EXIT
python3 tools/check_projects.py
plutil -lint App/PrivacyInfo.xcprivacy Config/Info.plist ReplayKitProbe/Config/Meter.plist
frontend="$(xcrun -f swift-frontend)"
"$frontend" -parse -target arm64-apple-ios27.0 App/*.swift
"$frontend" -parse -target arm64-apple-ios16.0 ReplayKitProbe/{Host,Extension}/*.swift App/{PCM,SignalMeter}.swift
host="$(uname -m)-apple-macos"
swiftc -swift-version 5 -target "${host}26.0" -typecheck -application-extension \
  ReplayKitProbe/Extension/*.swift App/{PCM,SignalMeter}.swift
build=(swiftc -swift-version 5 -target "${host}27.0" -warnings-as-errors -parse-as-library)
"${build[@]}" App/TranscriptBuffer.swift QA/CheckTranscript.swift -o "$work/transcript"
"$work/transcript" QA/transcript-cases.json --emit > "$work/results.json"
cp "$work/results.json" QA/results.json
python3 - <<'PY'
import json
from pathlib import Path
suite=json.loads(Path("QA/transcript-cases.json").read_text())
actual=json.loads(Path("QA/results.json").read_text())
assert len(actual)==25 and actual=={c["id"]:c["expected"] for c in suite["cases"]}
print("PASS 25 transcript cases")
PY
"${build[@]}" App/*.swift QA/SessionTests.swift -o "$work/sessions"
"$work/sessions"
"${build[@]}" App/*.swift QA/{AudioTests,PCMTests}.swift -o "$work/audio"
"$work/audio" "$@"
if xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    bash tools/build-ios.sh "$work"
else
    echo "SKIP iOS build: iPhoneOS SDK unavailable. QA above used the macOS SDK."
fi
