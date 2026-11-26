#!/bin/sh
# Builds iPad Display and installs it into /Applications (IPADDISPLAY_APP_DIR overrides),
# quitting the running copy first so it releases its ports.
set -eu
if [ "$(uname)" != "Darwin" ]; then
  echo "install-local: macOS only" >&2
  exit 1
fi
cd "$(dirname "$0")/.."
app_dir="${IPADDISPLAY_APP_DIR:-/Applications}"
dest="$app_dir/IPadDisplay.app"

scripts/build-app.sh

pkill -INT -x IPadDisplay 2>/dev/null && sleep 1 || true

rm -rf "$dest.new"
ditto .build/app/IPadDisplay.app "$dest.new"
rm -rf "$dest"
mv "$dest.new" "$dest"

echo "Installed iPad Display $(cat VERSION) to $dest."
echo "Ad hoc signature: if macOS asks again, re-enable IPadDisplay under"
echo "System Settings > Privacy & Security > Screen Recording and Accessibility."
open "$dest"
