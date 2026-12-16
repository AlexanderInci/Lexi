#!/bin/zsh
# Bygger Lexi vid behov, installerar Lexi.app i Program och startar den.
# Efter det kan Lexi startas som vilket program som helst: Launchpad, Spotlight eller Docken.
#   ./start.sh            Apples lokala modell
#   ./start.sh --mlx      Öppen MLX-modell som kan tränas
#   ./start.sh --setup    Kör guiden för tillstånd igen
#
# Lexi körs som en egen app, så att tillstånden (mikrofon, filer, tillgänglighet)
# ges till Lexi och inte till Terminal. Loggen visas här i terminalen.
cd "$(dirname "$0")"
PRODUCTS=.build/xcode/Build/Products/Release
APP=/Applications/Lexi.app
LOG=.build/lexi.log
mkdir -p .build

./scripts/build.sh || exit 1

if [[ ! -d $APP ]] || [[ $PRODUCTS/SAI -nt $APP/Contents/MacOS/Lexi ]] || [[ Support/App-Info.plist -nt $APP/Contents/Info.plist ]] || [[ Support/AppIcon.icns -nt $APP/Contents/Resources/AppIcon.icns ]]; then
    echo "Installerar Lexi.app i Program…"
    ./scripts/package.sh $APP || exit 1
    security find-identity 2>/dev/null | grep -q "SAI Signering" || echo "Obs: Lexi byggdes om, så macOS kan be om tillstånden igen."
fi

# Stoppa en Lexi (eller gamla SAI) som redan körs, så att två inte lyssnar samtidigt.
pkill -f "Lexi.app/Contents/MacOS/Lexi" 2>/dev/null
pkill -f "SAI.app/Contents/MacOS/SAI" 2>/dev/null
sleep 0.3
# Appen hette förut SAI: lägg den gamla i papperskorgen, så att bara Lexi finns kvar.
if [[ -d /Applications/SAI.app ]]; then
    mv /Applications/SAI.app ~/.Trash/"SAI (gammal) $(date +%H%M%S).app" && echo "Lade gamla SAI.app i papperskorgen."
fi

: > $LOG
tail -f $LOG &
TAIL=$!
trap 'pkill -f "$APP/Contents/MacOS/Lexi"; kill $TAIL 2>/dev/null; exit 0' INT TERM
open -W -n --stdout $LOG --stderr $LOG $APP --args "$@"
sleep 0.5
kill $TAIL 2>/dev/null
