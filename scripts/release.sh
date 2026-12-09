#!/bin/bash
# Builds the direct-download edition: Snapname.app with the snapname CLI inside, signed with
# Developer ID, notarized and stapled. Writes dist/Snapname.zip and dist/snapname.rb (the cask).
#
#   scripts/release.sh            # sign, notarize, staple
#   scripts/release.sh --adhoc    # ad-hoc signed, no notarization: checks the packaging only
#
# Needs SNAPNAME_TEAM_ID and SNAPNAME_APP_GROUP_ID (environment or Config/Local.xcconfig), the
# team's "Developer ID Application" certificate in the keychain, and a notarytool keychain
# profile (SNAPNAME_NOTARY_PROFILE, default "snapname-notary"), made once with:
#   xcrun notarytool store-credentials snapname-notary --apple-id <id> --team-id <team>
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
DERIVED="$ROOT/build/release"
ADHOC=0
[[ "${1:-}" == "--adhoc" ]] && ADHOC=1

die() { echo "error: $*" >&2; exit 1; }
step() { echo "==> $*"; }

# A value from the environment, else from Config/Local.xcconfig.
setting() {
    local name="$1" value="${!1:-}"
    if [[ -z "$value" && -f "$ROOT/Config/Local.xcconfig" ]]; then
        value="$(sed -nE "s/^[[:space:]]*$name[[:space:]]*=[[:space:]]*([^[:space:]]+).*/\1/p" "$ROOT/Config/Local.xcconfig" | tail -1)"
    fi
    echo "$value"
}

VERSION="$(sed -nE 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"?([^"]+)"?/\1/p' "$ROOT/project.yml" | head -1)"
[[ -n "$VERSION" ]] || die "MARKETING_VERSION not found in project.yml"

if [[ $ADHOC == 1 ]]; then
    IDENTITY="-"
    TEAM_ID=""
    APP_GROUP_ID=""
    ENTITLEMENTS="Snapname/Snapname.entitlements"
else
    TEAM_ID="$(setting SNAPNAME_TEAM_ID)"
    APP_GROUP_ID="$(setting SNAPNAME_APP_GROUP_ID)"
    [[ -n "$TEAM_ID" ]] || die "set SNAPNAME_TEAM_ID (environment or Config/Local.xcconfig)"
    [[ -n "$APP_GROUP_ID" ]] || die "set SNAPNAME_APP_GROUP_ID (environment or Config/Local.xcconfig)"
    # The certificate's SHA-1, so another team's Developer ID in the same keychain is never picked.
    IDENTITY="$(security find-identity -v -p codesigning \
        | awk -v team="($TEAM_ID)\"" '/"Developer ID Application:/ && index($0, team) { print $2; exit }')"
    [[ -n "$IDENTITY" ]] || die "no \"Developer ID Application\" certificate for team $TEAM_ID in the keychain"
    ENTITLEMENTS="Config/SnapnameDirect.entitlements"
fi

step "Building Snapname $VERSION (direct edition)"
cd "$ROOT"
xcodegen generate --quiet
xcodebuild -project Snapname.xcodeproj -scheme Snapname -configuration Release \
    -derivedDataPath "$DERIVED" -destination "generic/platform=macOS" -quiet \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    PRODUCT_BUNDLE_IDENTIFIER=party.yoriai.snapname.direct \
    SNAPNAME_OTHER_EDITION_BUNDLE_ID=party.yoriai.snapname \
    SNAPNAME_TEAM_ID="$TEAM_ID" SNAPNAME_APP_GROUP_ID="$APP_GROUP_ID" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" \
    CODE_SIGN_ENTITLEMENTS="$ENTITLEMENTS" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    OTHER_CODE_SIGN_FLAGS=--timestamp \
    build
APP="$DERIVED/Build/Products/Release/Snapname.app"
[[ -d "$APP" ]] || die "build produced no app at $APP"

step "Building the CLI"
swift build --package-path snapname-cli -c release --arch arm64 --quiet
CLI="$(swift build --package-path snapname-cli -c release --arch arm64 --show-bin-path)/snapname"

# Contents/Helpers: Contents/MacOS/snapname would clash with Snapname on a case-insensitive disk.
step "Putting the CLI in the app and signing"
mkdir -p "$APP/Contents/Helpers"
cp "$CLI" "$APP/Contents/Helpers/snapname"
# SwiftPM leaves the symbol table in: drop it (about half the file).
strip -x "$APP/Contents/Helpers/snapname"
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/Helpers/snapname"
# Adding the CLI broke the app's seal: sign the app again with the entitlements it was built with.
APP_ENTITLEMENTS="$(mktemp)"
trap 'rm -f "$APP_ENTITLEMENTS"' EXIT
codesign -d --entitlements - --xml "$APP" > "$APP_ENTITLEMENTS" 2>/dev/null
codesign --force --options runtime --timestamp --entitlements "$APP_ENTITLEMENTS" --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"

rm -rf "$DIST"
mkdir -p "$DIST"
ZIP="$DIST/Snapname.zip"
ditto -c -k --keepParent "$APP" "$ZIP"

if [[ $ADHOC == 0 ]]; then
    step "Notarizing (this takes a few minutes)"
    xcrun notarytool submit "$ZIP" --keychain-profile "${SNAPNAME_NOTARY_PROFILE:-snapname-notary}" --wait
    xcrun stapler staple "$APP"
    spctl --assess --type execute "$APP"
    rm "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
fi

SHA="$(shasum -a 256 "$ZIP" | awk '{ print $1 }')"
sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SHA/" "$ROOT/scripts/snapname.rb.in" > "$DIST/snapname.rb"

step "Done"
echo "  $ZIP"
echo "  sha256 $SHA"
echo "  $DIST/snapname.rb (copy to Casks/ in shoot16625/homebrew-tap)"
if [[ $ADHOC == 0 ]]; then
    echo "Publish with: gh release create v$VERSION \"$ZIP\" --title \"snapname $VERSION\" --generate-notes"
fi
