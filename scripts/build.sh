#!/bin/zsh
# Bygger Lexi vid behov (hämtar först röstmotor och röst om de saknas).
set -uo pipefail
cd "$(dirname "$0")/.."
PRODUCTS=.build/xcode/Build/Products/Release
mkdir -p .build

./scripts/fetch-deps.sh || exit 1

if [[ ! -x $PRODUCTS/SAI ]] || [[ -n $(find Sources Package.swift Support -newer $PRODUCTS/SAI -type f 2>/dev/null) ]]; then
    echo "Bygger Lexi (kan ta någon minut)…"
    if ! xcodebuild -scheme SAI -configuration Release -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath .build/xcode -skipMacroValidation -skipPackagePluginValidation build > .build/xcode-build.log 2>&1; then
        grep -E "error:" .build/xcode-build.log | head -20
        echo "Bygget misslyckades. Hela loggen: .build/xcode-build.log"
        exit 1
    fi
fi
