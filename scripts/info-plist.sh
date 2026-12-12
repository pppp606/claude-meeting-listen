#!/bin/sh
# Writes the Info.plist embedded in a binary (its __TEXT,__info_plist section), which names the app "Meetlint" in the
# menu bar and the About window, and gives its version.  Usage: scripts/info-plist.sh <binary name> <version> <output>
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
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
</dict>
</plist>
PLIST
