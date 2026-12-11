#!/bin/sh
# Redraws the app icon, logo and README banner from the app's own drawing code.
set -e
cd "$(dirname "$0")"
./build.sh >/dev/null
"build/Burn Notes.app/Contents/MacOS/BurnNotes" --render-art assets
iconutil -c icns assets/AppIcon.iconset -o Resources/AppIcon.icns
rm -rf assets/AppIcon.iconset
sips -s format jpeg -s formatOptions 85 assets/banner.png --out assets/banner.jpg >/dev/null && rm assets/banner.png
./build.sh   # again, so the new icon goes into the bundle
