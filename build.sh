#!/bin/sh
# Builds build/Burn Notes.app with the Command Line Tools only (no Xcode needed).
set -e
cd "$(dirname "$0")"
APP="build/Burn Notes.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 -parse-as-library \
  -target "$(uname -m)-apple-macos14.0" \
  Sources/*.swift -o "$APP/Contents/MacOS/BurnNotes"
codesign --force --sign - "$APP"
"$APP/Contents/MacOS/BurnNotes" --selftest
echo "Built $APP"
