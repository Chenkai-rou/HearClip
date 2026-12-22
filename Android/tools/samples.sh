#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p testplayer/src/main/assets
cp QA/probe.wav testplayer/src/main/assets/
if [ "$#" = 1 ]; then
  cp "$1/zh-CN.wav" "$1/en-US.wav" testplayer/src/main/assets/
fi
