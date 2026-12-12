#!/bin/sh
# Builds Meetlint.app: the window (Contents/MacOS/meetlint), the transcriber next to it, the skills, the script
# that adds the status line indicator, and the icon (assets/AppIcon.icns; see scripts/app-icon.sh). At launch the app copies the skills and the transcriber into ~/.claude/skills.
# Usage: scripts/app.sh <output directory> <version>   (run by make app and scripts/dist.sh; Apple silicon only)
# The app is not signed here: make app signs it ad hoc to try it out, scripts/dist.sh with a Developer ID.
set -e
cd "$(dirname "$0")/.."
OUT=$1 VERSION=${2#v}   # v0.1.0 is 0.1.0
APP=$OUT/Meetlint.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
scripts/info-plist.sh meetlint "$VERSION" "$APP/Contents/Info.plist"
swiftc -O -parse-as-library -target arm64-apple-macos26.0 Sources/meetlint.swift -o "$APP/Contents/MacOS/meetlint" \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$APP/Contents/Info.plist"
swiftc -O -parse-as-library -target arm64-apple-macos26.0 Sources/meetlint-listen.swift -o "$APP/Contents/MacOS/meetlint-listen"
cp -R skills "$APP/Contents/Resources/skills"
cp scripts/statusline-settings.py "$APP/Contents/Resources/"
cp assets/AppIcon.icns "$APP/Contents/Resources/"
echo "$APP"
