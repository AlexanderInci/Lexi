import Foundation

/// Programnamnen på datorn: används för att hjälpa taligenkänningen att höra dem rätt,
/// och för att tolka namn som ändå blev fel ("WScode" -> Visual Studio Code).
enum AppNames {
    struct Entry {
        let display: String
        let url: URL
        /// Normaliserade varianter: engelskt namn, svenskt namn, smeknamn, förkortning.
        let keys: [String]
    }

    enum Match {
        case sure(Entry)
        case maybe(Entry)
        case none
    }

    /// Smeknamn som folk säger, och hur taligenkänningen brukar skriva dem.
    static let aliases: [String: [String]] = [
        "Visual Studio Code": ["VS Code", "vscode", "visual studio", "vs kod"],
        "Google Chrome": ["Chrome", "krom"],
        "Microsoft Word": ["Word"],
        "Microsoft Excel": ["Excel"],
        "Microsoft PowerPoint": ["PowerPoint"],
        "Microsoft Outlook": ["Outlook"],
        "Microsoft Teams": ["Teams"],
        "Microsoft Edge": ["Edge"],
        "WhatsApp": ["Whats App", "vatsapp"],
        "Xcode": ["X code", "ex code"],
        "Claude": ["Klod"],
        "FileZilla": ["File Zilla"],
        "Spotify": ["Spottify"],
        "System Settings": ["inställningar"],
        "Photo Booth": ["fotobås"],
    ]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: [Entry]?

    /// Alla program på datorn. Läses en gång.
    static var all: [Entry] {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        let folders = ["/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications",
                       "/System/Applications", "/System/Applications/Utilities"]
        var entries: [Entry] = []
        for folder in folders {
            for item in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where item.hasSuffix(".app") {
                let url = URL(fileURLWithPath: folder).appendingPathComponent(item)
                let english = String(item.dropLast(4))
                let local = Hands.swedishName(of: url) ?? english
                var keys = [english, local] + (aliases[english] ?? [])
                if let short = acronym(english) { keys.append(short) }
                entries.append(Entry(display: local, url: url, keys: Array(Set(keys.map(normalize)))))
            }
        }
        cached = entries
        return entries
    }

    /// Fraser till taligenkänningen: först egna program, sedan smeknamn och systemets program.
    /// Apple rekommenderar högst omkring hundra.
    static var hints: [String] {
        var phrases: [String] = []
        for entry in all where entry.url.path.hasPrefix("/Applications") || entry.url.path.hasPrefix(NSHomeDirectory()) {
            phrases.append(entry.display)
            let english = entry.url.deletingPathExtension().lastPathComponent
            phrases += aliases[english] ?? []
        }
        for entry in all where entry.url.path.hasPrefix("/System") { phrases.append(entry.display) }
        var seen = Set<String>()
        return phrases.filter { seen.insert($0.lowercased()).inserted }.prefix(95).map { $0 }
    }

    // MARK: - Tolka ett namn

    static func resolve(_ spoken: String) -> Match {
        let wanted = normalize(spoken)
        guard !wanted.isEmpty else { return .none }
        // Svensk bestämd form: "Kalkylatorn" -> "Kalkylator".
        var variants = [wanted]
        for suffix in ["en", "n", "et", "t"] where wanted.hasSuffix(suffix) && wanted.count > suffix.count + 3 {
            variants.append(String(wanted.dropLast(suffix.count)))
        }
        let entries = all
        for variant in variants {
            if let hit = entries.first(where: { $0.keys.contains(variant) }) { return .sure(hit) }
        }
        for variant in variants where variant.count >= 4 {
            if let hit = entries.first(where: { $0.keys.contains { $0.hasPrefix(variant) } }) { return .sure(hit) }
        }
        // Närmast i stavning: tål en felhörd bokstav eller två.
        var best: (entry: Entry, score: Double)?
        for entry in entries {
            for key in entry.keys {
                let score = variants.map { similarity($0, key) }.max() ?? 0
                if score > (best?.score ?? 0) { best = (entry, score) }
            }
        }
        guard let best else { return .none }
        if best.score >= 0.8 { return .sure(best.entry) }
        if best.score >= 0.6 { return .maybe(best.entry) }
        return .none
    }

    /// Gemener, bara bokstäver och siffror. W och V låter likadant på svenska, liksom C och K.
    static func normalize(_ text: String) -> String {
        text.lowercased()
            .filter { $0.isLetter || $0.isNumber }
            .replacingOccurrences(of: "w", with: "v")
            .replacingOccurrences(of: "c", with: "k")
    }

    /// "Visual Studio Code" -> "vsk" (efter normalisering): när någon säger förkortningen.
    private static func acronym(_ name: String) -> String? {
        let words = name.split(separator: " ")
        guard words.count >= 2 else { return nil }
        return String(words.compactMap(\.first))
    }

    /// 1 = samma, 0 = helt olika (Levenshtein mot längsta ordet).
    private static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a), y = Array(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var previous = Array(0...y.count)
        for i in 1...x.count {
            var row = [i] + Array(repeating: 0, count: y.count)
            for j in 1...y.count {
                row[j] = min(previous[j] + 1, row[j - 1] + 1, previous[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            previous = row
        }
        return 1 - Double(previous[y.count]) / Double(max(x.count, y.count))
    }
}
