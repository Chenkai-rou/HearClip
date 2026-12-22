#!/bin/sh
set -eu
# Usage: ./prepare.sh /path/to/synthetic-samples /tmp/empty-fixture-directory
cd "$(dirname "$0")"
mkdir "$2"
cp index.html ../probe.wav "$2/"
cp "$1/zh-CN.wav" "$2/"
ffmpeg -hide_banner -loglevel error -f lavfi -i 'testsrc2=size=480x270:rate=24' -i "$1/en-US.wav" \
    -c:v libx264 -pix_fmt yuv420p -profile:v baseline -c:a aac -ar 44100 -shortest -movflags +faststart "$2/en.mp4"
