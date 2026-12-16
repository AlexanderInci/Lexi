#!/bin/zsh
# Bygger SAI vid behov, installerar SAI.app i Program och startar den.
# Efter det kan SAI startas som vilket program som helst: Launchpad, Spotlight eller Docken.
#   ./start.sh            Apples lokala modell
#   ./start.sh --mlx      Öppen MLX-modell som kan tränas
#   ./start.sh --setup    Kör guiden för tillstånd igen
#
# SAI körs som en egen app, så att tillstånden (mikrofon, filer, tillgänglighet)
# ges till SAI och inte till Terminal. Loggen visas här i terminalen.
cd "$(dirname "$0")"
PRODUCTS=.build/xcode/Build/Products/Release
APP=/Applications/SAI.app
LOG=.build/sai.log
mkdir -p .build

./scripts/build.sh || exit 1

if [[ ! -d $APP ]] || [[ $PRODUCTS/SAI -nt $APP/Contents/MacOS/SAI ]] || [[ Support/App-Info.plist -nt $APP/Contents/Info.plist ]] || [[ Support/AppIcon.icns -nt $APP/Contents/Resources/AppIcon.icns ]]; then
    echo "Installerar SAI.app i Program…"
    ./scripts/package.sh $APP || exit 1
    security find-identity 2>/dev/null | grep -q "SAI Signering" || echo "Obs: SAI byggdes om, så macOS kan be om tillstånden igen."
fi

# Stoppa en SAI som redan körs, så att två inte lyssnar samtidigt.
pkill -f "SAI.app/Contents/MacOS/SAI" 2>/dev/null
sleep 0.3

: > $LOG
tail -f $LOG &
TAIL=$!
trap 'pkill -f "$APP/Contents/MacOS/SAI"; kill $TAIL 2>/dev/null; exit 0' INT TERM
open -W -n --stdout $LOG --stderr $LOG $APP --args "$@"
sleep 0.5
kill $TAIL 2>/dev/null
