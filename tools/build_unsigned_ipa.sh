#!/usr/bin/env bash
# Build a local-only, unsigned DayFlow IPA on a borrowed/rented Mac.
# Usage:  bash tools/build_unsigned_ipa.sh
# No Apple Developer account, certificate or provisioning profile is needed.
# Sign the output with Sideloadly on Windows using your own free Apple ID.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_PATH="build/DerivedData/Build/Products/Release-iphoneos/DayFlow.app"

xcodebuild \
  -project DayFlow.xcodeproj \
  -scheme DayFlow \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  DEVELOPMENT_TEAM="" \
  build

test -d "$APP_PATH"

rm -rf Payload DayFlow-unsigned.ipa
mkdir -p Payload
cp -R "$APP_PATH" Payload/
rm -rf Payload/DayFlow.app/_CodeSignature
zip -qry DayFlow-unsigned.ipa Payload

echo "Created $(pwd)/DayFlow-unsigned.ipa"
