#!/bin/zsh
# Paketerar det byggda programmet till en Lexi.app på angiven plats, med ikon, version och signatur.
#   scripts/package.sh /Applications/Lexi.app
set -euo pipefail
cd "$(dirname "$0")/.."
PRODUCTS=.build/xcode/Build/Products/Release
APP=$1

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp $PRODUCTS/SAI "$APP/Contents/MacOS/Lexi"
cp Support/App-Info.plist "$APP/Contents/Info.plist"
# Versionen bestäms på ett enda ställe: Sources/SAI/Release.swift.
VERSION=$(sed -n 's/.*static let current = "\(.*\)".*/\1/p' Sources/SAI/Release.swift)
BUILD=$(sed -n 's/.*static let build = \([0-9]*\).*/\1/p' Sources/SAI/Release.swift)
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R $PRODUCTS/*.bundle "$APP/Contents/Resources/"
# Ad hoc-signatur: fungerar på den här datorn. För andra datorer behövs Developer ID och notarisering.
# Signera med certifikatet "SAI Signering" om det finns i nyckelringen. Då är appens identitet densamma
# i alla versioner, och macOS behåller tillstånden (Tillgänglighet m.m.) genom uppdateringar.
# Utan certifikatet blir det ad hoc-signering, och macOS ser varje bygge som en ny app.
IDENTITY=$(security find-identity 2>/dev/null | awk '/"SAI Signering"/ {print $2; exit}')
if [ -n "$IDENTITY" ]; then
    codesign --force --deep --sign "$IDENTITY" --identifier se.sai.assistant "$APP" > /dev/null 2>&1 \
        || { echo "Signeringen med SAI Signering misslyckades."; exit 1; }
else
    echo "Obs: certifikatet SAI Signering saknas, signerar ad hoc (tillstånden försvinner vid nästa bygge)."
    codesign --force --deep --sign - --identifier se.sai.assistant "$APP" > /dev/null 2>&1 || { echo "Signeringen misslyckades."; exit 1; }
fi
