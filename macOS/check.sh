#!/bin/zsh
set -eu
cd "$(dirname "$0")"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/hearclip-checks.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
swift run --scratch-path "$scratch/build" HearClipCoreChecks
xcrun swiftc -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 \
  Sources/HearClipCore/*.swift App/AudioSession.swift App/Hotkeys.swift App/HearClipModel.swift \
  Tests/HearClipAppTests/*.swift -o "$scratch/HearClipAppChecks"
"$scratch/HearClipAppChecks"
