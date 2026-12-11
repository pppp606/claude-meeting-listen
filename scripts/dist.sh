#!/bin/sh
# Builds a release: dist/meetlint-<version>.zip with the binaries (Apple silicon only), the skills and install.sh. Run by `make dist`.
#
# Signing: with a "Developer ID Application" certificate in the keychain (or SIGN_IDENTITY set to one), the binaries
# are signed with the hardened runtime, so that Gatekeeper lets them run once they are notarized. Without one, the
# release is unsigned (fine for trying it out; a browser download of it is blocked by Gatekeeper).
# Notarizing: with a notarytool keychain profile (NOTARY_PROFILE, default "meetlint"; create it once with
#   xcrun notarytool store-credentials meetlint --apple-id <id> --team-id <team>
# ), the zip is sent to Apple and the script waits for the verdict. Bare binaries cannot be stapled: Gatekeeper checks
# the notarization online the first time each one runs.
set -e
cd "$(dirname "$0")/.."
VERSION=${VERSION:-$(git describe --tags --always --dirty)}
NAME=meetlint-$VERSION
OUT=dist/$NAME
NOTARY_PROFILE=${NOTARY_PROFILE:-meetlint}
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
fi

rm -rf "$OUT" "dist/$NAME.zip"
mkdir -p "$OUT/build" "$OUT/scripts"
for b in meeting-listen meeting-panel; do
  if [ "$b" = meeting-panel ]; then   # named Meetlint in the menu bar and the About window
    scripts/info-plist.sh "$b" "$VERSION" "dist/$b-Info.plist"
    PLIST="-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker dist/$b-Info.plist"
  else
    PLIST=
  fi
  # shellcheck disable=SC2086
  swiftc -O -parse-as-library -target arm64-apple-macos26.0 "Sources/$b.swift" -o "$OUT/build/$b" $PLIST
  if [ -n "$SIGN_IDENTITY" ]; then
    codesign --force --options runtime --timestamp --entitlements scripts/entitlements.plist \
      --identifier "io.github.pppp606.meetlint.$b" --sign "$SIGN_IDENTITY" "$OUT/build/$b"
  fi
done
cp -R skills install.sh README.md "$OUT/"
cp scripts/statusline-settings.py "$OUT/scripts/"
(cd dist && ditto -c -k --keepParent "$NAME" "$NAME.zip")

if [ -z "$SIGN_IDENTITY" ]; then
  echo "dist/$NAME.zip (unsigned: no Developer ID Application certificate in the keychain)"
  exit 0
fi
echo "Signed with $SIGN_IDENTITY"
if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  xcrun notarytool submit "dist/$NAME.zip" --keychain-profile "$NOTARY_PROFILE" --wait
else
  echo "Not notarized: no notarytool profile \"$NOTARY_PROFILE\" (see the top of scripts/dist.sh)"
fi
echo "dist/$NAME.zip"
