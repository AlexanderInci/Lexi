import Foundation

/// Lexi:s egna mappar i Dokument/Lexi, så att användaren själv kan se och ändra vad Lexi sparar.
enum SAIFolders {
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Appen hette förut SAI. Flyttar de gamla mapparna till de nya namnen, en gång.
    /// Går flytten inte (t.ex. utan tillgång till Dokument) används den gamla mappen som förut.
    static func migrateFromSAI() {
        let fm = FileManager.default
        for (old, new) in [("Documents/SAI", "Documents/Lexi"), ("Library/Logs/SAI", "Library/Logs/Lexi"),
                           ("Library/Application Support/SAI", "Library/Application Support/Lexi")] {
            let from = home.appendingPathComponent(old), to = home.appendingPathComponent(new)
            if fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) {
                try? fm.moveItem(at: from, to: to)
            }
        }
        let oldLog = home.appendingPathComponent("Library/Logs/Lexi/sai.log")
        let newLog = home.appendingPathComponent("Library/Logs/Lexi/lexi.log")
        if fm.fileExists(atPath: oldLog.path), !fm.fileExists(atPath: newLog.path) { try? fm.moveItem(at: oldLog, to: newLog) }
    }

    /// SAI_DRYRUN=1: testläge där inget sparas och inga program styrs.
    static let dryRun = ProcessInfo.processInfo.environment["SAI_DRYRUN"] != nil
    static let root: URL = {
        let new = home.appendingPathComponent("Documents/Lexi"), old = home.appendingPathComponent("Documents/SAI")
        let fm = FileManager.default
        return !fm.fileExists(atPath: new.path) && fm.fileExists(atPath: old.path) ? old : new
    }()
    static let memory = root.appendingPathComponent("Minne")
    static let schedule = root.appendingPathComponent("Schema")
    static let setupMarker = root.appendingPathComponent(".installation-klar")

    static func create() throws {
        for folder in [root, memory, schedule] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    static var setupDone: Bool { FileManager.default.fileExists(atPath: setupMarker.path) }

    static func markSetupDone() {
        try? Date().formatted(.iso8601).write(to: setupMarker, atomically: true, encoding: .utf8)
    }
}

/// Minnet: saker användaren har bett Lexi komma ihåg. Sparas som en läsbar textfil.
enum Memory {
    static var file: URL { SAIFolders.memory.appendingPathComponent("minne.md") }

    static func all() -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init).filter { $0.hasPrefix("- ") }
    }

    /// Sparar ett minne. Returnerar false om samma sak redan finns, då sparas inget.
    @discardableResult
    static func add(_ fact: String) throws -> Bool {
        if all().contains(where: { key(of: $0) == key(fact) }) { return false }
        if SAIFolders.dryRun { print("  [torrkörning] sparar inte"); return true }
        try SAIFolders.create()
        let date = Date().formatted(.iso8601.year().month().day())
        let line = "- \(date): \(fact)\n"
        if FileManager.default.fileExists(atPath: file.path) {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        } else {
            try ("# Det här minns Lexi\n\n" + line).write(to: file, atomically: true, encoding: .utf8)
        }
        return true
    }

    /// Jämförelsenyckel: utan datum, skiljetecken och skillnad på stora och små bokstäver.
    static func key(_ fact: String) -> String {
        fact.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Samma som key, men för en rad i filen ("- 2026-12-16: text").
    static func key(of line: String) -> String {
        var text = line.dropFirst(2)
        if let colon = text.firstIndex(of: ":"), text.distance(from: text.startIndex, to: colon) == 10 {
            text = text[text.index(after: colon)...]
        }
        return key(String(text))
    }

    /// Tar bort minnen som innehåller frasen. Returnerar hur många som togs bort.
    static func forget(_ phrase: String) throws -> Int {
        if SAIFolders.dryRun { print("  [torrkörning] sparar inte"); return 0 }
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return 0 }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let kept = lines.filter { !($0.hasPrefix("- ") && $0.localizedCaseInsensitiveContains(phrase)) }
        try kept.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        return lines.count - kept.count
    }
}

struct ScheduleItem: Codable {
    var id = UUID()
    var time: Date
    var text: String
    var reminded = false
    /// Inlagd i appen Kalender. Saknas i äldre poster.
    var inCalendar: Bool? = nil
}

/// Schemat: påminnelser och händelser. Sparas som JSON som även går att läsa för hand.
enum Schedule {
    static var file: URL { SAIFolders.schedule.appendingPathComponent("schema.json") }

    static func load() -> [ScheduleItem] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ScheduleItem].self, from: data)) ?? []
    }

    static func save(_ items: [ScheduleItem]) throws {
        if SAIFolders.dryRun { print("  [torrkörning] sparar inte"); return }
        try SAIFolders.create()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(items.sorted { $0.time < $1.time }).write(to: file, options: .atomic)
    }

    /// Lägger till i Lexi:s schema. Samma sak vid samma tid läggs inte in två gånger.
    /// Returnerar true om den ännu inte finns i appen Kalender.
    @discardableResult
    static func add(time: Date, text: String) throws -> Bool {
        var items = load()
        if let existing = items.first(where: { $0.time == time && Memory.key($0.text) == Memory.key(text) }) {
            return existing.inCalendar != true
        }
        items.append(ScheduleItem(time: time, text: text))
        try save(items)
        return true
    }

    static func markInCalendar(time: Date, text: String) {
        var items = load()
        for i in items.indices where items[i].time == time && Memory.key(items[i].text) == Memory.key(text) {
            items[i].inCalendar = true
        }
        try? save(items)
    }

    static func upcoming(limit: Int = 8) -> [ScheduleItem] {
        load().filter { $0.time > Date() }.sorted { $0.time < $1.time }.prefix(limit).map { $0 }
    }

    /// Hämtar påminnelser vars tid har kommit och markerar dem som påminda.
    static func takeDue() -> [ScheduleItem] {
        var items = load()
        var due: [ScheduleItem] = []
        for index in items.indices where !items[index].reminded && items[index].time <= Date() {
            items[index].reminded = true
            due.append(items[index])
        }
        if !due.isEmpty { try? save(items) }
        return due
    }

    static func parse(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "sv_SE")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text.trimmingCharacters(in: .whitespaces)) { return date }
        }
        return nil
    }

    static func spoken(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "sv_SE")
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "'i dag klockan' HH:mm"
            : Calendar.current.isDateInTomorrow(date) ? "'i morgon klockan' HH:mm"
            : "EEEE d MMMM 'klockan' HH:mm"
        return formatter.string(from: date)
    }
}
