import Foundation

/// Lexi:s version och vad som är nytt. Den enda platsen där versionen bestäms:
/// start.sh läser `current` och `build` härifrån och skriver in dem i appens Info.plist.
///
/// Ny version: höj `current` och `build`, och lägg till en rad överst i `notes`
/// med en kort mening som Lexi kan säga högt.
enum Release {
    static let current = "0.8.1"
    static let build = 18

    /// Nyheter per version, nyast först. Skrivs för att läsas upp.
    static let notes: [(version: String, spoken: String)] = [
        ("0.8.1", "På datorer med 24 gigabyte minne har jag fått en större och smartare hjärna för svåra frågor."),
        ("0.8", "Jag sorterar nu det vi gör i ämnesmappar i Dokument, Lexi, Ämnen. Säg Lexi, jag vill bifoga en fil, så öppnar jag en ruta där du väljer filer, och jag lägger dem i rätt mapp. Efter varje samtal skriver jag en kort sammanfattning, så att jag minns vad vi pratade om."),
        ("0.7.4", "Jag väntar tre sekunder innan jag börjar tänka, så du hinner fortsätta din mening. Medan jag tänker kan du lägga till något, till exempel: Vet du vad, eller: Jag vill lägga till att. Då tänker jag om med allt du har sagt."),
        ("0.7.3", "Jag ser nu att full diskåtkomst är påslagen i macOS 27, så jag frågar inte efter den vid varje start."),
        ("0.7.2", "När jag ber om tillstånd säger jag bara det viktigaste."),
        ("0.7.1", "När jag startar hälsar jag kort, och jag läser inte längre upp nyheterna efter en uppdatering."),
        ("0.7", "Jag heter Lexi nu, och du kan säga mitt namn var som helst i meningen. Jag lär mig känna igen din röst. Jag kan också hjälpa elever i årskurs ett till nio: jag visar uträkningar steg för steg på en tavla, ger övningar och berättar vad man ska kunna enligt Skolverket. På datorer med mindre än 32 gigabyte minne har jag fått en ny, snabbare hjärna för svåra frågor."),
        ("0.6", "Nu kan du välja mellan en kvinnlig och en manlig röst, och jag kan prata engelska. Välj under Språk och Röst i menyraden, eller säg till exempel: Lexi, byt till en manlig röst."),
        ("0.5.1", "Nu kan du avinstallera mig ordentligt. Säg Lexi, avinstallera dig, eller välj Avinstallera Lexi i menyraden, så tar jag bort alla mina tillstånd."),
        ("0.5", "Jag kan nu läsa och ändra din kalender, söka på webben i Safari, slå upp kontakter och spela musik. Svåra frågor tänker jag igenom med en större hjärna. När du öppnar ett nytt program frågar jag om jag får styra det, och jag förstår programnamn bättre."),
        ("0.4.3", "Jag svarar snabbare, och jag kan leta i dina dokument och mejl när du frågar om något du har sparat. Fråga vad vet du om mig, så berättar jag vad jag minns."),
        ("0.4.2", "Jag tar alla tillstånd på en gång, och från och med nu minns macOS dem när jag uppdateras. Om något saknas, säg Lexi, ge dig tillstånd."),
        ("0.4.1", "Du kan säga Lexi, avbryt medan jag tänker eller arbetar, så slutar jag direkt. Jag fastnar inte längre om ett program inte svarar, och om en uppgift tar för lång tid säger jag till."),
        ("0.4", "Säg mitt namn när du behöver mig, annars lyssnar jag bara efter det. Jag skriver in möten och påminnelser i din kalender, och när du säger tack behöver jag inte svara. Jag kan också läsa, klicka, skriva och välja i menyer i dina andra program, om du ger mig tillgänglighet. Jag hör dig också igen, det fungerade inte i förra versionen."),
        ("0.3", "Jag har fått rösten Alma, en animation som tar över skärmen, och jag kan skicka, skriva och läsa mejl. Jag sparar bara minnen när du ber om det, och du kan säga hoppa över för att avbryta."),
        ("0.2", "Jag kan komma ihåg saker, påminna dig och ordna filer."),
    ]

    private static var file: URL { SAIFolders.root.appendingPathComponent(".version") }

    /// Versionen som kördes förra gången, eller nil första gången.
    static var lastRun: String? {
        (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func markRun() {
        try? SAIFolders.create()
        try? current.write(to: file, atomically: true, encoding: .utf8)
    }

    /// "0.3" -> "0 punkt 3", så att rösten inte läser det som ett datum eller decimaltal.
    static func spokenVersion(_ version: String) -> String {
        version.replacingOccurrences(of: ".", with: L(" punkt ", " point "))
    }

    /// Jämför versioner del för del: 0.10 är nyare än 0.9.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}
