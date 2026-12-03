#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
xcodebuild -project Phasegrid.xcodeproj -scheme Phasegrid -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app="build/DerivedData/Build/Products/Release-iphoneos/Phasegrid.app"
exe=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Info.plist")
test -x "$app/$exe"
test -s "$app/Resources/AfterHours.json"
xcrun lipo "$app/$exe" -verify_arch arm64
xcrun vtool -show-build "$app/$exe" | grep -E 'platform +IOS$'
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/Payload"
ditto "$app" "$stage/Payload/Phasegrid.app"
ditto -c -k --norsrc --keepParent "$stage/Payload" build/Phasegrid.ipa
unzip -tq build/Phasegrid.ipa
shasum -a 256 build/Phasegrid.ipa
