#!/bin/sh
# Builds Click2Whoosh.app next to this script.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
APP=Click2Whoosh.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
cp AppIcon.icns "$APP/Contents/Resources/"
swiftc -O -swift-version 5 -parse-as-library Click2Whoosh.swift -o "$APP/Contents/MacOS/Click2Whoosh"
codesign --force -s - "$APP"
echo "Built $APP"
