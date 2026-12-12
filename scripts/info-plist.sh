#!/bin/sh
# Writes the Info.plist of Meetlint: Meetlint.app's Contents/Info.plist, and the one embedded in the bare binary (its
# __TEXT,__info_plist section) that names the app "Meetlint" in the menu bar and the About window.
# Usage: scripts/info-plist.sh <binary name> <version> <output>
# The usage descriptions are what macOS shows when it asks for the microphone and for the sound the Mac plays. They
# are Meetlint's: meetlint-listen, started by the window, records under its name.
set -e
NAME=$1 VERSION=$2 OUT=$3
ID=$(scripts/bundle-id.sh "$NAME")
cat > "$OUT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleName</key><string>Meetlint</string>
  <key>CFBundleDisplayName</key><string>Meetlint</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Meetlint transcribes what you say in the meeting, on this Mac.</string>
  <key>NSAudioCaptureUsageDescription</key><string>Meetlint transcribes what the other participants say, from the sound your meeting app plays, on this Mac.</string>
</dict>
</plist>
PLIST
