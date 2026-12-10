#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build -c release
binary_dir=$(swift build -c release --show-bin-path)
app="$PWD/build/Nearby Actions.app"
mkdir -p "$app/Contents/MacOS"
cp App/Info.plist "$app/Contents/Info.plist"
cp "$binary_dir/NearbyActions" "$app/Contents/MacOS/NearbyActions"
codesign --force --sign - "$app"
printf 'Built %s\n' "$app"