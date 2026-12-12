#!/bin/sh
# Builds a release: dist/Meetlint.dmg with Meetlint.app (Apple silicon only), to drag into Applications. Run by `make dist`.
# The name stays the same from version to version, so that .../releases/latest/download/Meetlint.dmg is always the newest.
#
# Signing: with a "Developer ID Application" certificate in the keychain (or SIGN_IDENTITY set to one), the app and
# the transcriber in it are signed with the hardened runtime, so that Gatekeeper lets them run once they are notarized.
# Without one, they are signed ad hoc (fine for trying it out; a browser download of it is blocked by Gatekeeper).
# Notarizing: with a notarytool keychain profile (NOTARY_PROFILE, default "meetlint"; create it once with
#   xcrun notarytool store-credentials meetlint --apple-id <id> --team-id <team>
# ), the app is sent to Apple and stapled, then the disk image is sent and stapled too. Each waits for the verdict.
set -e
cd "$(dirname "$0")/.."
VERSION=${VERSION:-$(git describe --tags --always --dirty)}
VERSION=${VERSION#v}   # the tag v0.1.0 is version 0.1.0
OUT=dist/Meetlint-$VERSION
DMG=dist/Meetlint.dmg
NOTARY_PROFILE=${NOTARY_PROFILE:-meetlint}
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
fi

rm -rf "$OUT" "$DMG"
mkdir -p "$OUT"
scripts/app.sh "$OUT" "$VERSION" >/dev/null
APP=$OUT/Meetlint.app
LISTEN_ID=$(scripts/bundle-id.sh meetlint-listen)
if [ -n "$SIGN_IDENTITY" ]; then
  # The transcriber first: the app's signature covers it.
  codesign --force --options runtime --timestamp --entitlements scripts/entitlements.plist \
    --identifier "$LISTEN_ID" --sign "$SIGN_IDENTITY" "$APP/Contents/MacOS/meetlint-listen"
  codesign --force --options runtime --timestamp --entitlements scripts/entitlements.plist \
    --sign "$SIGN_IDENTITY" "$APP"
  echo "Signed with $SIGN_IDENTITY"
else
  codesign --force --sign - --identifier "$LISTEN_ID" "$APP/Contents/MacOS/meetlint-listen"
  codesign --force --sign - "$APP"
fi

NOTARIZE=
if [ -n "$SIGN_IDENTITY" ] && xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  NOTARIZE=yes
  ditto -c -k --keepParent "$APP" "$OUT/Meetlint.zip"
  xcrun notarytool submit "$OUT/Meetlint.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm "$OUT/Meetlint.zip"
fi

# The disk image: the app and a link to Applications to drag it onto.
STAGE=$OUT/dmg
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname Meetlint -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

if [ -z "$SIGN_IDENTITY" ]; then
  echo "$DMG (signed ad hoc: no Developer ID Application certificate in the keychain)"
  exit 0
fi
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
if [ -n "$NOTARIZE" ]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
else
  echo "Not notarized: no notarytool profile \"$NOTARY_PROFILE\" (see the top of scripts/dist.sh)"
fi
echo "$DMG"
