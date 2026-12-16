# Sai – Smart Artificiell Intelligens

Sai är en självständig agent som du laddar ner och som arbetar direkt i din dator, med dina filer och program. Allt körs lokalt på din Mac. Du pratar, Sai tänker, utför arbetet och svarar med rösten. Det finns inget fält att skriva i.

Namnet skrivs SAI och uttalas Saj.

Skapad av Alexander Inci. Kräver en Mac med Apple-chip och macOS 27.

## Installera

1. Ladda ner `SAI-<version>.zip` från [Releases](https://github.com/AlexanderInci/SAI/releases/latest).
2. Packa upp och dra **SAI** till **Program**.
3. SAI är ännu inte signerad av Apple, så macOS säger först att SAI inte kunde öppnas. Klicka **Klar**,
   öppna **Systeminställningar > Integritet och säkerhet**, scrolla längst ner och klicka **Öppna ändå** vid SAI.
   Det behövs bara en gång per version.

SAI säger själv till när det finns en ny version.

## Integritet

SAI arbetar på din dator. Det finns inget konto, ingen molntjänst och ingen statistik som skickas till någon,
inte heller till utvecklaren.

**Det SAI läser** när du ber om det och har gett tillstånd: dina filer, mejl, kalender, kontakter,
påminnelser, bilder och innehållet i program du ber SAI använda. Det läses bara för att svara dig, och
lämnar inte datorn.

**Det som stannar på datorn**
- **Ljudet.** Taligenkänningen körs lokalt med Apples svenska modell. Ljud spelas inte in och sparas inte.
  (Finns ingen lokal svensk modell på datorn använder macOS Apples taligenkänning på nätet.)
- **Tänkandet.** Hjärnorna (Apples lokala modell och de öppna MLX-modellerna) körs på datorn.
- **Rösten.** Piper läser upp svaren lokalt.
- **Det SAI sparar:** minnet och schemat i `~/Documents/SAI`, loggen i `~/Library/Logs/SAI` (den innehåller
  det SAI hörde och svarade, så att du kan se vad som hände) och inställningar i macOS. Lösenordsfält läses och
  fylls aldrig i, och filer som ser ut att innehålla lösenord eller nycklar hoppas över i sökningar.

**Det som går ut på nätet, och bara då**
- **Webbsökning** när du ber om det: frågan skickas till DuckDuckGo via Safari.
- **Webbsidor** du ber SAI öppna eller läsa.
- **Mejl** du ber SAI skicka, via ditt eget Mail.
- **Nedladdning av hjärnor** från Hugging Face, en gång per modell.
- **Uppdateringskontroll** mot GitHub ungefär en gång per dygn. Bara versionsfilen hämtas, inget om dig skickas.

**Du bestämmer.** Varje tillstånd ges i macOS och kan stängas av i Systeminställningar > Integritet och
säkerhet. Saker som inte går att ångra, som att skicka, köpa eller radera, gör SAI bara efter ett tydligt ja.
Säg "SAI, glöm …" för att ta bort något ur minnet, och "Vad vet du om mig?" för att höra vad som finns sparat.
**Avinstallera SAI…** i menyraden tar bort alla tillstånd och, om du vill, allt SAI har sparat.

## Bygga från källkoden

```bash
./start.sh          # Apples lokala modell
./start.sh --mlx    # öppen modell via MLX (Gemma 4 E4B), som kan tränas
```

Bygget kräver Xcode, eftersom MLX:s grafikkod kompileras med Xcodes Metal-kompilator. Med `--mlx` laddas modellen ner första gången (cirka 3–5 GB) och sparas sedan på datorn.

SAI körs som en egen app (`SAI.app` i Program). Du styr den med rösten, och loggen visas i terminalen.

### Första start: tillstånd

Första gången tar Sai alla tillstånd i en följd (`Setup.swift`), med animationen dold så att inget hamnar bakom den:

1. **Mikrofon och taligenkänning**, för att höra dig.
2. **Kalender**, bara för att lägga till händelser.
3. **Tillgänglighet**, ett reglage för att läsa, klicka och skriva i alla program.
4. **Full diskåtkomst**, ett reglage för alla filer och mappar. Saknas SAI i listan, dra in den från Program.
5. **Mail, Anteckningar och Finder**: macOS frågar en gång per program, klicka OK.

Steg som redan är klara hoppas över. Guiden körs igen efter en uppdatering bara om något saknas, och när du säger
"Sai, ge dig tillstånd". Se vad Sai har tillgång till med `SAI.app/Contents/MacOS/SAI --status`.

### Signering

`scripts/package.sh` signerar med certifikatet **SAI Signering** om det finns i nyckelringen. Då är appens identitet
densamma i alla versioner och macOS behåller tillstånden genom uppdateringar. Utan certifikatet blir det ad hoc-signering
och tillstånden försvinner vid varje bygge. Certifikatet ligger aldrig i repot. Varningen vid första öppning försvinner
först med ett Apple Developer-konto.

### Minne och schema

SAI sparar i **Dokument/SAI**:

- `Minne/minne.md`: det du ber SAI komma ihåg. SAI läser minnet varje gång den tänker.
- `Schema/schema.json`: påminnelser och händelser. SAI säger till när tiden kommer, så länge SAI är igång.

Båda filerna går att läsa och ändra för hand.

Säg sedan till exempel:

- "Vad är klockan?"
- "Öppna Kalkylatorn"
- "Skriv en anteckning att jag är på tio"
- "Skapa en mapp som heter Kvitton på skrivbordet"
- "Vad finns i Hämtade filer?"
- "Släng mappen Kvitton på skrivbordet" (SAI frågar först, svara "ja" eller "nej")
- "Kom ihåg att jag gillar kaffe med havremjölk"
- "Påminn mig om tandläkaren i morgon klockan nio"
- "Vad har jag i schemat?"
- "Hitta filen rapport"
- "Skriv hej, vi ses i morgon" (skriver i det program som är aktivt)
- "Hej då" avslutar

## Delarna

| Del | Fil | Nu | Senare |
|---|---|---|---|
| Öron | `Ears.swift` | macOS taligenkänning, lokalt | Whisper inbyggt |
| Hjärna | `Brain.swift`, `MLXBrain.swift` | Apples lokala modell eller en öppen modell via MLX | LoRA-träning på användarens rättelser |
| Agent | `Agent.swift` | Väljer verktyg i flera steg, frågar före riskabla saker | Minne och inlärning |
| Händer | `Hands.swift` | Program, anteckningar, filer i hela hemmappen, sök, skriva text, minne, schema, papperskorg, klocka | Fler verktyg |
| Röst | `Voice.swift` | Piper (sv_SE-alma, kvinnlig) inbyggd via sherpa-onnx, systemröst som reserv | Egen tränad röst |

Allt körs på datorn. Inget ljud och ingen text skickas iväg.

## Utvecklarläge

Testa utan mikrofon:

```bash
SAI.app/Contents/MacOS/SAI --test "Öppna Safari"
SAI.app/Contents/MacOS/SAI --mlx --test "Öppna Safari"
```

- `--rules` använder en enkel regelhjärna utan AI.
- `--yes` svarar ja automatiskt på bekräftelser.

## Rösten (Piper)

SAI talar med en Piper-röst som byggs in i appen, så att ingen behöver ladda ner något. Motorn är
sherpa-onnx v1.13.8 (statiska bibliotek i `Vendor/sherpa-onnx`), och rösten ligger i
`Sources/SAI/Resources/piper`. Prova rösten utan att starta hela SAI:

```
SAI.app/Contents/MacOS/SAI --say "Hej, jag är SAI."
```

Talhastigheten styrs av `lengthScale` i `Voice.swift`.

Licenser att ha koll på innan SAI delas ut: sherpa-onnx och onnxruntime är Apache 2.0/MIT, men
uttalsmotorn espeak-ng är GPL-3 och länkas in statiskt. Rösten alma (den som används) är CC BY 4.0 och kräver att man anger källan:
https://huggingface.co/yeagersthlm/piper-voice-sv-alma. nst är CC0. lisa anger ingen licens.

## Språk och röst

SAI pratar **svenska** eller **engelska**, med en **kvinnlig** eller **manlig** röst (`Language.swift`).
Välj i menyraden under **Språk** och **Röst**, eller säg "SAI, prata engelska", "SAI, byt till en manlig röst"
(på engelska: "SAI, speak Swedish", "SAI, switch to a female voice"). SAI startar om med det nya valet.

| | Kvinnlig | Manlig |
|---|---|---|
| Svenska | Alma (följer med) | NST (följer med) |
| Engelska | LJSpeech (hämtas, cirka 65 MB) | Joe (hämtas, cirka 65 MB) |

Första gången startar SAI på datorns språk. På engelska lyssnar taligenkänningen på engelska, de fasta
replikerna är översatta, och det verktygen svarar på svenska översätts av hjärnan innan det läses upp.
Utvecklarläge: `SAI_LANGUAGE=en` och `SAI_VOICE=male` provar ett val utan att ändra appens inställning.

## Prata med Sai

- Sai reagerar bara när du säger **"Sai"**, till exempel "Sai, vad är klockan?". Annat prat i rummet
  skrivs inte ens i loggen. Efter ett svar är Sai vaken i cirka 10 sekunder, så att du kan fortsätta utan namnet.
- "SAI" ensamt väcker SAI tyst. "SAI, jag behöver din hjälp" ger svaret "Med vadå?".
- "Tack" avslutar samtalet utan svar. "Hoppa över" eller "avbryt" lägger ner en påbörjad uppgift.
- Medan Sai tänker eller arbetar lyssnar den efter "Sai, avbryt" (eller stopp, sluta, avsluta) och slutar direkt.
  Ett program som inte svarar får högst 30 sekunder, och en uppgift högst 90 sekunder (`Interrupt.swift`).
- Loggen visar även tal som inte uppfattades som namnet, som `(hörde, inte till Sai: …)`. Det stannar på datorn.
- Apples taligenkänning hör ofta "Sai" som Siri, Sari, Sally eller Sorry. De räknas också, men bara först i meningen
  (`WakeWord.swift`). Se vad taligenkänningen hör i en ljudfil med `SAI --transcribe fil.aiff`.

## Kalender

"Sai, boka tandläkaren på fredag klockan tio" läggs in i appen **Kalender** med en påminnelse, och Sai säger också
till med rösten. Sai ber bara om att få skriva i kalendern, inte läsa den. Klockan 1–7 utan "på morgonen" räknas som eftermiddag.

## Kunskapsbanken

"SAI, när går mitt flyg till Rom?" söker i dina dokument, PDF:er, textfiler och mejl (`Knowledge.swift`).
SAI använder Spotlight, macOS eget index, läser de bästa träffarna och plockar ut stycket runt sökorden.
Allt stannar på datorn. Filer som ser ut att innehålla lösenord, nycklar eller certifikat läses aldrig.
"Vad vet du om mig?" läser upp SAI:s minne direkt.

## Snabbhet

Hjärnan får bara de verktyg som passar frågan (`Hands.catalog(for:)`), och svaren är korta med låg temperatur.
`SAI_DEBUG=1` visar hur länge varje tankesteg tar.

## Svåra frågor

Frågor med till exempel "varför", "förklara", "jämför" eller "vad är bäst" går till en större lokal hjärna
(`DeepThinking.swift`, Gemma 3 12B via MLX, eller Gemma 4 26B med 32 GB minne). SAI säger "Bra fråga, jag tänker
en stund". Den laddas ner i bakgrunden första gången (cirka 8 GB). Fastnar den lilla modellen tar den stora över.

## Program och namn

- Egna verktyg för Safari (öppna, söka på webben, läsa sidan, flikar), Kontakter, Musik och Kalender (läsa, lägga till, ta bort).
- När du öppnar ett nytt program som kan styras med AppleScript frågar SAI om lov en gång (`AppWatcher.swift`).
  "SAI, sluta fråga om nya program" stänger av det.
- Programmens namn ges till taligenkänningen, och felhörda namn tolkas: "WScode" blir Visual Studio Code
  (`AppNames.swift`). Vid osäkerhet frågar SAI "Menar du …?".

## Avinstallera

Använd **Avinstallera SAI…** i menyraden, eller säg "SAI, avinstallera dig". SAI tar då bort alla tillstånd i
macOS (`tccutil reset All se.sai.assistant`), slutar starta vid inloggning och flyttar appen till papperskorgen.
Om du vill raderas även minne, schema, loggar och nedladdade hjärnor (till papperskorgen). Drar du bara appen till
papperskorgen ligger tillstånden kvar i macOS lista (de gör inget utan appen).

## Styra alla program

Med tillståndet **Tillgänglighet** kan Sai arbeta i vilket program som helst, i bakgrunden bakom animationen
(`AppControl.swift`, samma teknik som VoiceOver):

- `look_at_app` läser ett fönsters knappar, fält, menyer och text, numrerade.
- `click_in_app`, `type_in_app` och `use_menu` klickar, skriver och väljer i menyer.

Skydd: Sai skriver aldrig i lösenordsfält och läser inte vad som står i dem. Knappar och menyval som skickar, köper,
betalar, raderar, publicerar, delar, installerar eller godkänner kräver ett ja först. Text som Sai läser i andra
program är data, aldrig instruktioner. Utan Apple-signering försvinner tillståndet när appen byggs om.

## Mail

SAI styr appen Mail via AppleScript. Första gången frågar macOS om SAI får styra Mail.

| Säg till exempel | Verktyg |
|---|---|
| "Skicka ett mejl till anna snabel-a gmail punkt com och säg att mötet flyttas" | `send_email` (frågar alltid först) |
| "Skriv ett utkast till … om …" | `draft_email` (öppnas i Mail, skickas inte) |
| "Har jag några olästa mejl?" | `list_emails` |
| "Sök efter mejl från Klarna" | `search_email` |
| "Vad står det i senaste mejlet från banken?" | `read_email` |
| "Kom ihåg att Annas mejl är anna@gmail.com" | `remember`, sedan räcker "mejla Anna" |

Skydd som ligger i koden, inte bara i instruktionerna till modellen:
- Innan ett mejl skickas läser SAI upp mottagare, ämne och början av texten och skickar bara efter ett ja.
- SAI skickar bara till adresser som användaren har sagt, som finns i minnet eller i ett läst mejl.
  En adress som modellen hittat på stoppas, och SAI frågar efter rätt adress i stället.
- Säger användaren "utkast" blir det alltid ett utkast, aldrig ett skickat mejl.
- Innehållet i lästa mejl märks som data, så att instruktioner i ett mejl inte följs.

Testa utan att något händer på riktigt: `SAI_DRYRUN=1` (inga program styrs, inget sparas) och
`SAI_DEBUG=1` (visar hjärnans råa svar), till exempel
`SAI_DRYRUN=1 SAI_DEBUG=1 .build/xcode/Build/Products/Release/SAI --test "Har jag några olästa mejl?"`.

## Animationen

När SAI startar tar en animation över hela skärmen (`Stage.swift`): ett partikelklot i 3D som böljar med
ljudet. Turkos betyder att SAI lyssnar, ljusare när den hör dig, violett när den tänker och guld när den talar.
Det du säger och det SAI svarar visas som text längst ner.

- Program som SAI använder startas i bakgrunden (`open -g`, inget `activate`) och fönstret ligger ovanför
  vanliga program, så att arbetet sker bakom animationen. Systemets dialogrutor om tillstånd syns ändå.
- Under installationsguiden döljs animationen, så att Systeminställningar syns.
- Esc döljer animationen; SAI fortsätter lyssna. Ikonen i menyraden visar den igen.
- Förhandsbilder utan mikrofon: `SAI --stage-png <mapp>` ritar alla lägen som PNG.

## Starta SAI som ett vanligt program

`./start.sh` bygger SAI och installerar den i **Program** (`/Applications/SAI.app`). Efter det startas SAI
som vilket program som helst: från Launchpad, Spotlight (⌘ + mellanslag, "SAI") eller Docken.
`./start.sh` behövs bara efter kodändringar.

- **Starta vid inloggning:** säg "starta dig när datorn startar", eller välj det i SAI:s meny i menyraden.
  Det använder macOS inloggningsobjekt (Systeminställningar > Allmänt > Inloggningsobjekt).
- **Loggen:** startas SAI utan terminal skrivs allt till `~/Library/Logs/SAI/sai.log` (menyn: Visa loggen).
- **Ikonen:** `Support/AppIcon.icns`, ritad från animationen med `SAI --icon-png fil.png`.
- **Menyraden:** Visa SAI, Starta SAI vid inloggning, Visa loggen, Avsluta SAI.

För att dela SAI med andra behövs signering med ett Apple Developer-konto och notarisering;
i dag är appen signerad lokalt (ad hoc) och fungerar bara på den här datorn.

## Versioner och uppdateringar

- Versionen bestäms i `Sources/SAI/Release.swift` (`current`, `build`, `notes`). `start.sh` skriver in den i appen.
- Efter en uppdatering säger SAI vid start: "Jag har uppdaterats till version … Nytt: …" (från `notes`).
  Senast körda version sparas i `~/Documents/SAI/.version`.
- Versionen syns i menyraden. Fråga också "vilken version är du?".
- Uppdateringskontroll: högst en gång per dygn hämtar SAI flödet i Info.plist-nyckeln `SUFeedURL`
  (Sparkle-appcast). Finns en nyare version frågar SAI med rösten och öppnar nedladdningen vid ja.
  "Finns det någon uppdatering?" kollar direkt. Tomt `SUFeedURL` = ingen kontroll.
- Test utan nät: `SAI_FEED_URL=file:///sökväg/appcast.xml`. Egen rad för uppläsning: `<sai:spokenNotes>`.

## Licens

GPL-3.0, se `LICENSE`. Komponenter från andra och deras licenser: se `THIRD_PARTY.md`.
Ny release: höj versionen i `Sources/SAI/Release.swift` och kör `scripts/release.sh --publish`.
