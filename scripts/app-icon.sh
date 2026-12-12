#!/bin/sh
# Makes assets/AppIcon.icns from assets/AppIcon.svg, with Google Chrome (headless) to draw it. Run it after changing the
# SVG; the .icns is kept in the repository, so building the app does not need Chrome.
set -e
cd "$(dirname "$0")/.."
CHROME=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
printf '<html><body style="margin:0"><img src="file://%s" width="1024" height="1024"></body></html>' "$PWD/assets/AppIcon.svg" > "$WORK/icon.html"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars --user-data-dir="$WORK/profile" --default-background-color=00000000 \
  --window-size=1024,1024 --screenshot="$WORK/icon.png" "file://$WORK/icon.html" >/dev/null 2>&1
mkdir "$WORK/AppIcon.iconset"
for size in 16 32 128 256 512; do
  sips -z $size $size "$WORK/icon.png" --out "$WORK/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double "$WORK/icon.png" --out "$WORK/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/AppIcon.iconset" -o assets/AppIcon.icns
echo assets/AppIcon.icns
