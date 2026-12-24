#!/bin/bash
# Build the iPhone/iPad device target only. A simulator binary is never packaged.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t hearclip-ipa)"
trap 'rm -rf "$work"' EXIT
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
xcodebuild -quiet -project HearClip.xcodeproj -scheme HearClip \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$work/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO build

app="$work/DerivedData/Build/Products/Release-iphoneos/HearClip.app"
info="$app/Info.plist"
bin="$app/HearClip"
[[ -x "$bin" && -f "$app/Assets.car" && -f "$app/PrivacyInfo.xcprivacy" ]]
[[ "$(plutil -extract DTPlatformName raw "$info")" == iphoneos ]]
[[ "$(xcrun lipo -archs "$bin")" == arm64 ]]
xcrun vtool -show-build "$bin" | tee "$work/platform"
grep -Eq 'platform +IOS$' "$work/platform"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
build="$(plutil -extract CFBundleVersion raw "$info")"
name="HearClip-iOS-$version-preview.$build-unsigned.ipa"
mkdir -p "$work/stage/Payload" dist
ditto --norsrc --noextattr --noacl "$app" "$work/stage/Payload/HearClip.app"
cp ../LICENSE "$work/stage/Payload/HearClip.app/HearClip-MIT.txt"
(cd "$work/stage" && /usr/bin/zip -q -X -r "$work/$name" Payload)
unzip -tq "$work/$name"
mv "$work/$name" "dist/$name"
(cd dist && shasum -a 256 "$name" | tee "$name.sha256")
