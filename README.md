# Lexi

Lexi är en självständig agent som du laddar ner och som arbetar direkt i din dator, med dina filer och program. Allt körs lokalt på din Mac. Du pratar, Lexi tänker, utför arbetet och svarar med rösten. Det finns inget fält att skriva i.

Lexi hette tidigare SAI. Uppdaterar du från SAI flyttas minnet och inställningarna över av sig själv.

Skapad av Alexander Inci. Kräver en Mac med Apple-chip och macOS 27.

## Installera

1. Ladda ner `Lexi-<version>.zip` från [Releases](https://github.com/AlexanderInci/Lexi/releases/latest).
2. Packa upp och dra **Lexi** till **Program**.
3. Lexi är ännu inte signerad av Apple, så macOS säger först att Lexi inte kunde öppnas. Klicka **Klar**,
   öppna **Systeminställningar > Integritet och säkerhet**, scrolla längst ner och klicka **Öppna ändå** vid Lexi.
   Det behövs bara en gång per version.

Lexi säger själv till när det finns en ny version.

## Integritet

Lexi arbetar på din dator. Det finns inget konto, ingen molntjänst och ingen statistik som skickas till någon,
inte heller till utvecklaren.

**Det Lexi läser** när du ber om det och har gett tillstånd: dina filer, mejl, kalender, kontakter,
påminnelser, bilder och innehållet i program du ber Lexi använda. Det läses bara för att svara dig, och
lämnar inte datorn.

**Det som stannar på datorn**
- **Röstavtrycket.** För att känna igen din röst sparar Lexi några hundra tal som beskriver hur den låter,
  aldrig själva ljudet. "Lexi, glöm min röst" tar bort det.
- **Ljudet.** Taligenkänningen körs lokalt med Apples svenska modell. Ljud spelas inte in och sparas inte.
  (Finns ingen lokal svensk modell på datorn använder macOS Apples taligenkänning på nätet.)
- **Tänkandet.** Hjärnorna (Apples lokala modell och de öppna MLX-modellerna) körs på datorn.
- **Rösten.** Piper läser upp svaren lokalt.
- **Det Lexi sparar:** minnet och schemat i `~/Documents/SAI`, loggen i `~/Library/Logs/SAI` (den innehåller
  det Lexi hörde och svarade, så att du kan se vad som hände) och inställningar i macOS. Lösenordsfält läses och
  fylls aldrig i, och filer som ser ut att innehålla lösenord eller nycklar hoppas över i sökningar.

**Det som går ut på nätet, och bara då**
- **Webbsökning** när du ber om det: frågan skickas till DuckDuckGo via Safari.
- **Webbsidor** du ber Lexi öppna eller läsa.
- **Mejl** du ber Lexi skicka, via ditt eget Mail.
- **Nedladdning av hjärnor** från Hugging Face, en gång per modell.
- **Uppdateringskontroll** mot GitHub ungefär en gång per dygn. Bara versionsfilen hämtas, inget om dig skickas.

**Du bestämmer.** Varje tillstånd ges i macOS och kan stängas av i Systeminställningar > Integritet och
säkerhet. Saker som inte går att ångra, som att skicka, köpa eller radera, gör Lexi bara efter ett tydligt ja.
Säg "Lexi, glöm …" för att ta bort något ur minnet, och "Vad vet du om mig?" för att höra vad som finns sparat.
**Avinstallera Lexi…** i menyraden tar bort alla tillstånd och, om du vill, allt Lexi har sparat.

## Bygga från källkoden

```bash
./start.sh          # Apples lokala modell
./start.sh --mlx    # öppen modell via MLX (Gemma 4 E4B), som kan tränas
```

Bygget kräver Xcode, eftersom MLX:s grafikkod kompileras med Xcodes Metal-kompilator. Med `--mlx` laddas modellen ner första gången (cirka 3–5 GB) och sparas sedan på datorn.

Lexi körs som en egen app (`Lexi.app` i Program). Du styr den med rösten, och loggen visas i terminalen.

### Första start: tillstånd

Första gången tar Lexi alla tillstånd i en följd (`Setup.swift`), med animationen dold så att inget hamnar bakom den:

1. **Mikrofon och taligenkänning**, för att höra dig.
2. **Kalender**, bara för att lägga till händelser.
3. **Tillgänglighet**, ett reglage för att läsa, klicka och skriva i alla program.
4. **Full diskåtkomst**, ett reglage för alla filer och mappar. Saknas Lexi i listan, dra in den från Program.
5. **Mail, Anteckningar och Finder**: macOS frågar en gång per program, klicka OK.

Steg som redan är klara hoppas över. Guiden körs igen efter en uppdatering bara om något saknas, och när du säger
"Lexi, ge dig tillstånd". Se vad Lexi har tillgång till med `Lexi.app/Contents/MacOS/SAI --status`.

### Signering

`scripts/package.sh` signerar med certifikatet **SAI Signering** om det finns i nyckelringen. Då är appens identitet
densamma i alla versioner och macOS behåller tillstånden genom uppdateringar. Utan certifikatet blir det ad hoc-signering
och tillstånden försvinner vid varje bygge. Certifikatet ligger aldrig i repot. Varningen vid första öppning försvinner
först med ett Apple Developer-konto.

### Minne och schema

Lexi sparar i **Dokument/SAI**:

- `Minne/minne.md`: det du ber Lexi komma ihåg. Lexi läser minnet varje gång den tänker.
- `Schema/schema.json`: påminnelser och händelser. Lexi säger till när tiden kommer, så länge Lexi är igång.

Båda filerna går att läsa och ändra för hand.

Säg sedan till exempel:

- "Vad är klockan?"
- "Öppna Kalkylatorn"
- "Skriv en anteckning att jag är på tio"
- "Skapa en mapp som heter Kvitton på skrivbordet"
- "Vad finns i Hämtade filer?"
- "Släng mappen Kvitton på skrivbordet" (Lexi frågar först, svara "ja" eller "nej")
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
Lexi.app/Contents/MacOS/SAI --test "Öppna Safari"
Lexi.app/Contents/MacOS/SAI --mlx --test "Öppna Safari"
```

- `--rules` använder en enkel regelhjärna utan AI.
- `--yes` svarar ja automatiskt på bekräftelser.

## Rösten (Piper)

Lexi talar med en Piper-röst som byggs in i appen, så att ingen behöver ladda ner något. Motorn är
sherpa-onnx v1.13.8 (statiska bibliotek i `Vendor/sherpa-onnx`), och rösten ligger i
`Sources/SAI/Resources/piper`. Prova rösten utan att starta hela Lexi:

```
Lexi.app/Contents/MacOS/SAI --say "Hej, jag är Lexi."
```

Talhastigheten styrs av `lengthScale` i `Voice.swift`.

Licenser att ha koll på innan Lexi delas ut: sherpa-onnx och onnxruntime är Apache 2.0/MIT, men
uttalsmotorn espeak-ng är GPL-3 och länkas in statiskt. Rösten alma (den som används) är CC BY 4.0 och kräver att man anger källan:
https://huggingface.co/yeagersthlm/piper-voice-sv-alma. nst är CC0. lisa anger ingen licens.

## Språk och röst

Lexi pratar **svenska** eller **engelska**, med en **kvinnlig** eller **manlig** röst (`Language.swift`).
Välj i menyraden under **Språk** och **Röst**, eller säg "Lexi, prata engelska", "Lexi, byt till en manlig röst"
(på engelska: "Lexi, speak Swedish", "Lexi, switch to a female voice"). Lexi startar om med det nya valet.

| | Kvinnlig | Manlig |
|---|---|---|
| Svenska | Alma (följer med) | NST (följer med) |
| Engelska | LJSpeech (hämtas, cirka 65 MB) | Joe (hämtas, cirka 65 MB) |

Första gången startar Lexi på datorns språk. På engelska lyssnar taligenkänningen på engelska, de fasta
replikerna är översatta, och det verktygen svarar på svenska översätts av hjärnan innan det läses upp.
Utvecklarläge: `SAI_LANGUAGE=en` och `SAI_VOICE=male` provar ett val utan att ändra appens inställning.

## Prata med Lexi

- Lexi reagerar när namnet finns med, **var som helst i meningen**: "Lexi, vad är klockan?",
  "Vad är klockan, Lexi?" eller "Kan du Lexi berätta vad som är planerat i dag?" (`WakeWord.swift`).
- Efter ett svar är Lexi **vaken i 30 sekunder**: då behövs inte namnet. Är det tyst i 30 sekunder går Lexi
  i viloläge och väntar på namnet igen.
- **Lexi känner igen din röst** (`SpeakerID.swift`). Varje gång du säger "Lexi" lär sig Lexi lite mer om hur
  din röst låter. Efter tre gånger räknas bara din röst när Lexi är vaken utan namnet, så en tv eller någon
  annan i rummet styr inte Lexi. Röstavtrycket är några hundra tal som sparas lokalt i appens inställningar,
  aldrig ljudet. "Lexi, glöm min röst" tar bort det. Modellen (CAM++, cirka 30 MB) hämtas första gången.
  I test med olika röster gav samma röst likheten 0,83 och olika röster högst 0,38; gränsen är 0,5.
- "Lexi" ensamt väcker Lexi tyst. "Lexi, jag behöver din hjälp" ger svaret "Med vadå?".
- "Tack" avslutar samtalet utan svar. "Hoppa över" eller "avbryt" lägger ner en påbörjad uppgift.
- Medan Lexi tänker eller arbetar lyssnar den efter "Lexi, avbryt" (eller stopp, sluta, avsluta) och slutar direkt.
  Ett program som inte svarar får högst 30 sekunder, och en uppgift högst 90 sekunder (`Interrupt.swift`).
- Loggen visar tal som inte var till Lexi som `(hörde, inte till Lexi: …)` och andra röster som
  `(hörde en annan röst, …)`. Det stannar på datorn. Se vad taligenkänningen hör i en ljudfil med
  `Lexi --transcribe fil.aiff`, och jämför röster i ljudfiler med `Lexi --speaker-test a.aiff b.aiff`.

## Ämnesmappar och bifogade filer

Lexi sorterar det ni gör i ämnesmappar i **Dokument/Lexi/Ämnen**, till exempel Ekonomi, Skola och Bil.

- Säg *"Lexi, jag vill bifoga en fil"*: en ruta öppnas där du väljer en eller flera filer och trycker **Klar**.
  Lexi läser filerna, väljer ämne och **flyttar** dem till rätt mapp.
- När ett samtal är slut skriver Lexi en kort sammanfattning i ämnets mapp **Samtal**. Korta frågor som
  klockan eller ett tack sparas inte.
- Varje ämne har en innehållsförteckning, **Innehåll.md**, med en rad per fil och samtal. När du frågar om något
  läser Lexi förteckningarna först, så hittar hon rätt utan att öppna varje fil.

Allt är vanliga filer som du själv kan titta på, ändra och flytta i Finder. Inget skickas iväg. När Lexi avinstalleras
ligger ämnesmapparna kvar, eftersom dina egna filer finns där. Utvecklarläge: `SAI_ATTACH="a.pdf:b.txt"` hoppar
över rutan och `SAI_TOPICS_DIR` använder en annan mapp.

## Lexi som lärare

Lexi hjälper elever i årskurs 1–9. Säg till exempel *"Vad är 47 plus 35, Lexi?"*: uträkningen visas på en tavla,
ett steg i taget, medan Lexi förklarar, med uppställning, minnessiffror, växling och liggande stolen som i skolan.
Allt räknas av en räknemotor i koden, inte av språkmodellen, så svaren stämmer alltid.

- *"Jag går i fyran, kan jag få en övning i gånger?"* ger ett tal på rätt nivå. Svarar eleven fel kommer först ett tips,
  sedan räknar Lexi talet tillsammans med eleven.
- *"Vad ska man kunna om bråk i matte i femman?"* eller *"Vad krävs för betyget E i engelska i nian?"* besvaras
  utifrån Skolverkets kursplaner (Lgr22). De hämtas från Skolverkets öppna API och sparas på datorn, så att de
  fungerar även utan internet. Inget om eleven skickas iväg.

## Kalender

"Lexi, boka tandläkaren på fredag klockan tio" läggs in i appen **Kalender** med en påminnelse, och Lexi säger också
till med rösten. Lexi ber bara om att få skriva i kalendern, inte läsa den. Klockan 1–7 utan "på morgonen" räknas som eftermiddag.

## Kunskapsbanken

"Lexi, när går mitt flyg till Rom?" söker i dina dokument, PDF:er, textfiler och mejl (`Knowledge.swift`).
Lexi använder Spotlight, macOS eget index, läser de bästa träffarna och plockar ut stycket runt sökorden.
Allt stannar på datorn. Filer som ser ut att innehålla lösenord, nycklar eller certifikat läses aldrig.
"Vad vet du om mig?" läser upp Lexi:s minne direkt.

## Snabbhet

Hjärnan får bara de verktyg som passar frågan (`Hands.catalog(for:)`), och svaren är korta med låg temperatur.
`SAI_DEBUG=1` visar hur länge varje tankesteg tar.

## Svåra frågor

Frågor med till exempel "varför", "förklara", "jämför" eller "vad är bäst" går till en större lokal hjärna
(`DeepThinking.swift`, Gemma 3 12B via MLX, eller Gemma 4 26B med 32 GB minne). Lexi säger "Bra fråga, jag tänker
en stund". Den laddas ner i bakgrunden första gången (cirka 8 GB). Fastnar den lilla modellen tar den stora över.

## Program och namn

- Egna verktyg för Safari (öppna, söka på webben, läsa sidan, flikar), Kontakter, Musik och Kalender (läsa, lägga till, ta bort).
- När du öppnar ett nytt program som kan styras med AppleScript frågar Lexi om lov en gång (`AppWatcher.swift`).
  "Lexi, sluta fråga om nya program" stänger av det.
- Programmens namn ges till taligenkänningen, och felhörda namn tolkas: "WScode" blir Visual Studio Code
  (`AppNames.swift`). Vid osäkerhet frågar Lexi "Menar du …?".

## Avinstallera

Använd **Avinstallera Lexi…** i menyraden, eller säg "Lexi, avinstallera dig". Lexi tar då bort alla tillstånd i
macOS (`tccutil reset All se.sai.assistant`), slutar starta vid inloggning och flyttar appen till papperskorgen.
Om du vill raderas även minne, schema, loggar och nedladdade hjärnor (till papperskorgen). Drar du bara appen till
papperskorgen ligger tillstånden kvar i macOS lista (de gör inget utan appen).

## Styra alla program

Med tillståndet **Tillgänglighet** kan Lexi arbeta i vilket program som helst, i bakgrunden bakom animationen
(`AppControl.swift`, samma teknik som VoiceOver):

- `look_at_app` läser ett fönsters knappar, fält, menyer och text, numrerade.
- `click_in_app`, `type_in_app` och `use_menu` klickar, skriver och väljer i menyer.

Skydd: Lexi skriver aldrig i lösenordsfält och läser inte vad som står i dem. Knappar och menyval som skickar, köper,
betalar, raderar, publicerar, delar, installerar eller godkänner kräver ett ja först. Text som Lexi läser i andra
program är data, aldrig instruktioner. Utan Apple-signering försvinner tillståndet när appen byggs om.

## Mail

Lexi styr appen Mail via AppleScript. Första gången frågar macOS om Lexi får styra Mail.

| Säg till exempel | Verktyg |
|---|---|
| "Skicka ett mejl till anna snabel-a gmail punkt com och säg att mötet flyttas" | `send_email` (frågar alltid först) |
| "Skriv ett utkast till … om …" | `draft_email` (öppnas i Mail, skickas inte) |
| "Har jag några olästa mejl?" | `list_emails` |
| "Sök efter mejl från Klarna" | `search_email` |
| "Vad står det i senaste mejlet från banken?" | `read_email` |
| "Kom ihåg att Annas mejl är anna@gmail.com" | `remember`, sedan räcker "mejla Anna" |

Skydd som ligger i koden, inte bara i instruktionerna till modellen:
- Innan ett mejl skickas läser Lexi upp mottagare, ämne och början av texten och skickar bara efter ett ja.
- Lexi skickar bara till adresser som användaren har sagt, som finns i minnet eller i ett läst mejl.
  En adress som modellen hittat på stoppas, och Lexi frågar efter rätt adress i stället.
- Säger användaren "utkast" blir det alltid ett utkast, aldrig ett skickat mejl.
- Innehållet i lästa mejl märks som data, så att instruktioner i ett mejl inte följs.

Testa utan att något händer på riktigt: `SAI_DRYRUN=1` (inga program styrs, inget sparas) och
`SAI_DEBUG=1` (visar hjärnans råa svar), till exempel
`SAI_DRYRUN=1 SAI_DEBUG=1 .build/xcode/Build/Products/Release/SAI --test "Har jag några olästa mejl?"`.

## Animationen

När Lexi startar tar en animation över hela skärmen (`Stage.swift`): ett partikelklot i 3D som böljar med
ljudet. Turkos betyder att Lexi lyssnar, ljusare när den hör dig, violett när den tänker och guld när den talar.
Det du säger och det Lexi svarar visas som text längst ner.

- Program som Lexi använder startas i bakgrunden (`open -g`, inget `activate`) och fönstret ligger ovanför
  vanliga program, så att arbetet sker bakom animationen. Systemets dialogrutor om tillstånd syns ändå.
- Under installationsguiden döljs animationen, så att Systeminställningar syns.
- Esc döljer animationen; Lexi fortsätter lyssna. Ikonen i menyraden visar den igen.
- Förhandsbilder utan mikrofon: `Lexi --stage-png <mapp>` ritar alla lägen som PNG.

## Starta Lexi som ett vanligt program

`./start.sh` bygger Lexi och installerar den i **Program** (`/Applications/SAI.app`). Efter det startas Lexi
som vilket program som helst: från Launchpad, Spotlight (⌘ + mellanslag, "Lexi") eller Docken.
`./start.sh` behövs bara efter kodändringar.

- **Starta vid inloggning:** säg "starta dig när datorn startar", eller välj det i Lexi:s meny i menyraden.
  Det använder macOS inloggningsobjekt (Systeminställningar > Allmänt > Inloggningsobjekt).
- **Loggen:** startas Lexi utan terminal skrivs allt till `~/Library/Logs/SAI/sai.log` (menyn: Visa loggen).
- **Ikonen:** `Support/AppIcon.icns`, ritad från animationen med `Lexi --icon-png fil.png`.
- **Menyraden:** Visa Lexi, Starta Lexi vid inloggning, Visa loggen, Avsluta Lexi.

För att dela Lexi med andra behövs signering med ett Apple Developer-konto och notarisering;
i dag är appen signerad lokalt (ad hoc) och fungerar bara på den här datorn.

## Versioner och uppdateringar

- Versionen bestäms i `Sources/SAI/Release.swift` (`current`, `build`, `notes`). `start.sh` skriver in den i appen.
- Efter en uppdatering säger Lexi vid start: "Jag har uppdaterats till version … Nytt: …" (från `notes`).
  Senast körda version sparas i `~/Documents/SAI/.version`.
- Versionen syns i menyraden. Fråga också "vilken version är du?".
- Uppdateringskontroll: högst en gång per dygn hämtar Lexi flödet i Info.plist-nyckeln `SUFeedURL`
  (Sparkle-appcast). Finns en nyare version frågar Lexi med rösten och öppnar nedladdningen vid ja.
  "Finns det någon uppdatering?" kollar direkt. Tomt `SUFeedURL` = ingen kontroll.
- Test utan nät: `SAI_FEED_URL=file:///sökväg/appcast.xml`. Egen rad för uppläsning: `<sai:spokenNotes>`.

## Licens

GPL-3.0, se `LICENSE`. Komponenter från andra och deras licenser: se `THIRD_PARTY.md`.
Ny release: höj versionen i `Sources/SAI/Release.swift` och kör `scripts/release.sh --publish`.
