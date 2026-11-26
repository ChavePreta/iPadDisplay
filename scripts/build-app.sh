#!/bin/sh
# Assembles .build/app/IPadDisplay.app (hidden, so Spotlight does not list a second copy) from the SwiftPM release build and signs it ad hoc.
set -eu
cd "$(dirname "$0")/.."

version=$(cat VERSION)
app=".build/app/IPadDisplay.app"

swift build -c release
bin=$(swift build -c release --show-bin-path)/IPadDisplay

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/IPadDisplay"
cp Sources/IPadDisplay/Web/index.html "$app/Contents/Resources/index.html"
sed "s/__VERSION__/$version/g" Resources/Info.plist > "$app/Contents/Info.plist"

# Ad hoc signatures default to a cdhash requirement, so every build would look like a new app to
# privacy permissions. Pinning the requirement to the identifier keeps grants across rebuilds.
codesign --force --sign - --identifier com.ipaddisplay \
  --requirements '=designated => identifier "com.ipaddisplay"' "$app"
codesign --verify --strict "$app"
echo "Built $app ($version)."
