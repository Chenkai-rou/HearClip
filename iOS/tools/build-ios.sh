#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="${1:-$PWD/build}"
xcrun --sdk iphoneos --show-sdk-version
for name in HearClip ReplayKitProbe; do
    path="$name.xcodeproj"
    if [[ "$name" == ReplayKitProbe ]]; then path="ReplayKitProbe/$path"; fi
    xcodebuild -project "$path" -scheme "$name" -configuration Debug \
      -destination 'generic/platform=iOS' -derivedDataPath "$output/$name" \
      CODE_SIGNING_ALLOWED=NO build
done
echo "Unsigned builds only. Choose your team in Xcode to run on a device."
