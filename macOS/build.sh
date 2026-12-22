#!/bin/zsh
set -eu
TASK_ROOT="$(cd "$(dirname "$0")" && pwd)"
TASK_OUTPUT="${1:-$TASK_ROOT/dist}"
TASK_APP="$TASK_OUTPUT/听题剪贴板.app"
mkdir -p "$TASK_APP/Contents/MacOS" "$TASK_APP/Contents/Resources"
xcrun swiftc -swift-version 5 -O -parse-as-library -target arm64-apple-macos26.0 \
  "$TASK_ROOT/Sources/HearClipCore/TranscriptBuffer.swift" \
  "$TASK_ROOT/Sources/HearClipCore/RecognitionLanguage.swift" \
  "$TASK_ROOT/App/AudioSession.swift" "$TASK_ROOT/App/Hotkeys.swift" \
  "$TASK_ROOT/App/HearClipModel.swift" "$TASK_ROOT/App/HearClipApp.swift" \
  -o "$TASK_APP/Contents/MacOS/HearClip"
cp "$TASK_ROOT/Info.plist" "$TASK_APP/Contents/Info.plist"
codesign --force --sign - --identifier local.hearclip.app "$TASK_APP"
codesign --verify --deep --strict "$TASK_APP"
printf '%s\n' "$TASK_APP"
