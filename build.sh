#!/bin/sh
# Builds Click2Whoosh.app next to this script.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
APP=Click2Whoosh.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
# Liquid Glass icon (Assets.car) + AppIcon.icns fallback, from the Icon Composer bundle.
xcrun actool AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 13.0 --output-partial-info-plist /tmp/click2whoosh-icon.plist >/dev/null
swiftc -O -swift-version 5 -parse-as-library Click2Whoosh.swift -o "$APP/Contents/MacOS/Click2Whoosh"
# Stable identity so Accessibility permission survives rebuilds; falls back to ad-hoc.
ID="Click2Whoosh Local Signing"
KC="$HOME/Library/Keychains/click2whoosh.keychain-db"
if security find-identity -p codesigning | grep -q "$ID"; then
  security unlock-keychain -p click2whoosh "$KC" 2>/dev/null || true
  codesign --force -s "$ID" "$APP"; else codesign --force -s - "$APP"; fi
echo "Built $APP"
