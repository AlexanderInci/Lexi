#!/bin/zsh
# Gör en release av den version som står i Sources/SAI/Release.swift och lägger ut den på GitHub:
# Lexi-<version>.zip och appcast.xml (flödet som Lexi läser för att hitta uppdateringar).
#   scripts/release.sh            bygger och skapar filerna i .build/dist
#   scripts/release.sh --publish  lägger dessutom ut dem som en GitHub-release (kräver gh)
set -euo pipefail
cd "$(dirname "$0")/.."
REPO=AlexanderInci/Lexi
VERSION=$(sed -n 's/.*static let current = "\(.*\)".*/\1/p' Sources/SAI/Release.swift)
BUILD=$(sed -n 's/.*static let build = \([0-9]*\).*/\1/p' Sources/SAI/Release.swift)
# Nyheterna för versionen: första raden i notes, den som Lexi läser upp.
NOTES=$(python3 -I - <<'PY'
import re
src = open("Sources/SAI/Release.swift", encoding="utf-8").read()
m = re.search(r'\("([^"]+)",\s*"((?:[^"\\]|\\.)*)"\)', src)
print(m.group(2) if m else "")
PY
)
OUT=.build/dist
ZIP=Lexi-$VERSION.zip

./scripts/build.sh
rm -rf $OUT && mkdir -p $OUT
./scripts/package.sh $OUT/Lexi.app
ditto -c -k --keepParent $OUT/Lexi.app $OUT/$ZIP
LENGTH=$(stat -f %z $OUT/$ZIP)
DATE=$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")
ESCAPED_NOTES=$(printf '%s' "$NOTES" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')

cat > $OUT/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:sai="https://github.com/$REPO">
  <channel>
    <title>Lexi</title>
    <link>https://github.com/$REPO</link>
    <item>
      <title>Lexi $VERSION</title>
      <pubDate>$DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>27.0</sparkle:minimumSystemVersion>
      <sai:spokenNotes>$ESCAPED_NOTES</sai:spokenNotes>
      <enclosure url="https://github.com/$REPO/releases/download/v$VERSION/$ZIP" length="$LENGTH" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
echo "Klart: $OUT/$ZIP ($((LENGTH / 1000000)) MB) och $OUT/appcast.xml"

if [[ ${1:-} == --publish ]]; then
    gh release create "v$VERSION" "$OUT/$ZIP" "$OUT/appcast.xml" -R $REPO --title "Lexi $VERSION" --notes "$NOTES

**Installera:** ladda ner $ZIP, packa upp och dra Lexi till Program. Lexi är ännu inte signerad av Apple,
så macOS säger först att Lexi inte kunde öppnas. Klicka **Klar**, öppna **Systeminställningar > Integritet och
säkerhet**, scrolla längst ner och klicka **Öppna ändå** vid Lexi. Har du gamla SAI.app i Program kan du lägga den i papperskorgen.

**Avinstallera:** använd **Avinstallera Lexi…** i menyraden (eller säg \"Lexi, avinstallera dig\"), så tas alla
tillstånd bort. Att bara dra appen till papperskorgen lämnar tillstånden kvar i macOS."
fi
