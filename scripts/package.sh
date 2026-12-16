#!/bin/zsh
# Paketerar det byggda programmet till en SAI.app på angiven plats, med ikon, version och signatur.
#   scripts/package.sh /Applications/SAI.app
set -euo pipefail
cd "$(dirname "$0")/.."
PRODUCTS=.build/xcode/Build/Products/Release
APP=$1

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp $PRODUCTS/SAI "$APP/Contents/MacOS/SAI"
cp Support/App-Info.plist "$APP/Contents/Info.plist"
# Versionen bestäms på ett enda ställe: Sources/SAI/Release.swift.
VERSION=$(sed -n 's/.*static let current = "\(.*\)".*/\1/p' Sources/SAI/Release.swift)
BUILD=$(sed -n 's/.*static let build = \([0-9]*\).*/\1/p' Sources/SAI/Release.swift)
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R $PRODUCTS/*.bundle "$APP/Contents/Resources/"
# Ad hoc-signatur: fungerar på den här datorn. För andra datorer behövs Developer ID och notarisering.
codesign --force --deep --sign - --identifier se.sai.assistant "$APP" > /dev/null 2>&1 || { echo "Signeringen misslyckades."; exit 1; }
