#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: scripts/build-release-app.sh OUTPUT.zip

Builds the Release configuration of Upshot with an ad hoc signature and writes the app to OUTPUT.zip. Run it on a Mac
without the Developer ID certificate. scripts/release.sh signs, notarizes, and publishes the app on the Mac that has
the certificate: UPSHOT_BUILT_APP=OUTPUT.zip scripts/release.sh --release
USAGE
}

[[ $# == 1 && "$1" != -* ]] || { usage; exit 2; }
OUTPUT="$1"
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DATA="${UPSHOT_RELEASE_DERIVED_DATA:-$PROJECT_DIR/.local/release-derived-data}"
BUILD="$(date +%s)"

xcodebuild build -project "$PROJECT_DIR/Upshot.xcodeproj" -scheme Upshot -configuration Release \
    -destination generic/platform=macOS -derivedDataPath "$DERIVED_DATA" -skipPackagePluginValidation \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    CURRENT_PROJECT_VERSION="$BUILD" UPSHOT_BUNDLE_IDENTIFIER=co.chrisyork.upshot \
    UPSHOT_SPARKLE_UPDATES_ENABLED=YES CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO

APP="$DERIVED_DATA/Build/Products/Release/Upshot.app"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")" == co.chrisyork.upshot ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")" == "$BUILD" ]]
for architecture in arm64 x86_64; do lipo "$APP/Contents/MacOS/Upshot" -verify_arch "$architecture"; done
rm -f "$OUTPUT"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUTPUT"
printf 'Built Upshot build %s: %s\n' "$BUILD" "$OUTPUT"
