#!/usr/bin/env bash
# Build MecoSerial (Release) and package it as MecoSerial-<version>.dmg
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="MecoSerial"
SCHEME="MecoSerial"
PROJECT="MecoSerial.xcodeproj"
CONFIGURATION="Release"

VERSION="${1:-${MECO_VERSION:-}}"
if [[ -z "${VERSION}" ]]; then
  VERSION="$(sed -n 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/p' "$PROJECT/project.pbxproj" | head -1)"
fi
VERSION="${VERSION#v}"
if [[ -z "${VERSION}" ]]; then
  echo "error: could not determine version (pass as arg or set MECO_VERSION)" >&2
  exit 1
fi

BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
ARCHIVE_PATH="$BUILD_DIR/$APP_NAME.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
DMG_STAGING="$BUILD_DIR/dmg-staging"
DMG_PATH="${DMG_PATH:-$BUILD_DIR/$APP_NAME-$VERSION.dmg}"

echo "==> Version: $VERSION"
echo "==> Output:  $DMG_PATH"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "==> Resolving Swift packages"
xcodebuild -resolvePackageDependencies \
  -project "$PROJECT" \
  -scheme "$SCHEME"

echo "==> Archiving $APP_NAME"
# Ad-hoc signing works on CI without an Apple Developer account.
# Pass DEVELOPMENT_TEAM / CODE_SIGN_IDENTITY via the environment to use real signing.
# Override Automatic signing from the Xcode project so Xcode 26 on macos-26
# runners does not try to provision a development team.
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:--}"
SIGN_ARGS=(
  CODE_SIGN_IDENTITY="$CODE_SIGN_IDENTITY"
  CODE_SIGN_STYLE=Manual
  DEVELOPMENT_TEAM=
  CODE_SIGNING_ALLOWED=YES
  CODE_SIGNING_REQUIRED=YES
  ENABLE_HARDENED_RUNTIME=YES
  OTHER_CODE_SIGN_FLAGS="--timestamp=none"
)
if [[ "$CODE_SIGN_IDENTITY" != "-" ]]; then
  SIGN_ARGS=(
    CODE_SIGN_IDENTITY="$CODE_SIGN_IDENTITY"
    CODE_SIGNING_ALLOWED=YES
    CODE_SIGNING_REQUIRED=YES
    ENABLE_HARDENED_RUNTIME=YES
  )
  if [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
    SIGN_ARGS+=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
  fi
fi

xcodebuild archive \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination "generic/platform=macOS" \
  -archivePath "$ARCHIVE_PATH" \
  -derivedDataPath "$BUILD_DIR/DerivedData" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="${CURRENT_PROJECT_VERSION:-$VERSION}" \
  ONLY_ACTIVE_ARCH=NO \
  "${SIGN_ARGS[@]}"

APP_PATH="$ARCHIVE_PATH/Products/Applications/$APP_NAME.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "error: expected app missing at $APP_PATH" >&2
  exit 1
fi

echo "==> Verifying code signature"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
codesign --display --verbose=2 "$APP_PATH" || true

echo "==> Creating DMG staging folder"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"
ditto "$APP_PATH" "$DMG_STAGING/$APP_NAME.app"
ln -s /Applications "$DMG_STAGING/Applications"

echo "==> Creating $DMG_PATH"
rm -f "$DMG_PATH"
hdiutil create \
  -volname "$APP_NAME $VERSION" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

CHECKSUM_PATH="$DMG_PATH.sha256"
shasum -a 256 "$DMG_PATH" | tee "$CHECKSUM_PATH"

echo "==> Done"
echo "DMG=$DMG_PATH"
echo "SHA256=$CHECKSUM_PATH"
