#!/bin/zsh
# Runs iPad Display from the SwiftPM build, for development. Double-click in Finder or run in Terminal.app.
cd "$(dirname "$0")"
[ -x .build/release/IPadDisplay ] || swift build -c release
exec .build/release/IPadDisplay "$@"
