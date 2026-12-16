import AppKit
import ApplicationServices
import Foundation

/// Ett verktyg som Lexi kan använda på datorn.
struct Tool {
    let name: String
    let description: String
    let arguments: String
    /// Riskabla verktyg kräver att användaren säger ja innan de körs.
    let risky: Bool
    /// Om true läses verktygets resultat upp direkt, utan en extra runda i hjärnan.
    var speaksResult: Bool = false
    /// Egen fråga innan ett riskabelt verktyg körs, t.ex. vem ett mejl går till.
    var confirmation: (([String: String]) -> String)? = nil
    /// Kontroll innan användaren tillfrågas, så att Lexi inte frågar om något som ändå inte går.
    /// Får även det som sagts och lästs i samtalet plus Lexi:s minne, för att kunna kontrollera mot det.
    var precheck: ((_ args: [String: String], _ known: String) throws -> Void)? = nil
    /// För verktyg som bara ibland är riskabla, t.ex. ett klick på "Skicka" men inte på "Ny anteckning".
    var needsConfirmation: (([String: String]) -> Bool)? = nil
    let run: ([String: String]) throws -> String
}

extension Hands {
    /// Lexis egna verktyg (inställningar, röst, skola). Egen lista så att kompilatorn hinner typkontrollera.
    static var extraTools: [Tool] {
        var tools: [Tool] = [LoginItem.tool, Setup.tool, AppWatcher.tool, Uninstall.tool, SpeakerID.tool]
        tools += Prefs.tools
        tools += MathPractice.tools
        tools.append(Curriculum.tool)
        tools += [Topics.tool, Topics.attachTool]
        tools += Updater.tools
        return tools
    }
}

struct ToolError: LocalizedError {
    let message: String
    /// Om true läses felet upp direkt som en fråga till användaren, utan en ny runda i hjärnan.
    var asksUser = false
    init(_ message: String, asksUser: Bool = false) { self.message = message; self.asksUser = asksUser }
    var errorDescription: String? { message }
}

/// Händerna: verktygen som utför arbete direkt på datorn. Allt är inbyggt, inga externa servrar.
struct Hands {
    let tools: [Tool]

    init() {
        tools = [
            Tool(name: "open_app",
                 description: "Startar ett program på datorn i bakgrunden.",
                 arguments: #"{"name": "programmets namn, t.ex. Safari"}"#,
                 risky: false, speaksResult: true) { args in
                let spoken = try Hands.require(args, "name")
                let app: (name: String, url: URL)
                switch AppNames.resolve(spoken) {
                case .sure(let entry): app = (entry.display, entry.url)
                case .maybe(let entry):
                    // Taligenkänningen kan ha hört fel: fråga hellre än att öppna fel program.
                    throw ToolError("Menar du \(entry.display)?", asksUser: true)
                case .none: throw ToolError("Hittade inget program som heter \(spoken).")
                }
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                // -g: starta i bakgrunden, Lexi:s animation ligger kvar framför.
                process.arguments = ["-g", app.url.path]
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { throw ToolError("Kunde inte öppna \(app.name).") }
                let name = app.name
                return "Öppnade \(name)."
            },
            Tool(name: "create_folder",
                 description: "Skapar en ny mapp.",
                 arguments: #"{"name": "mappens namn", "location": "Skrivbordet, Dokument eller Hämtade filer"}"#,
                 risky: false, speaksResult: true) { args in
                let name = try Hands.safeName(Hands.require(args, "name"))
                let folder = try Hands.location(args["location"]).appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: folder.path) { return "Mappen \(name) finns redan." }
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                let place = Hands.spokenLocation(folder.deletingLastPathComponent())
                return "Skapade mappen \(name) \(place == "Skrivbordet" ? "på skrivbordet" : "i \(place)")."
            },
            Tool(name: "list_folder",
                 description: "Visar vad som finns i en mapp.",
                 arguments: #"{"location": "Skrivbordet, Dokument eller Hämtade filer"}"#,
                 risky: false) { args in
                let folder = try Hands.location(args["location"])
                let items = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                    .filter { !$0.hasPrefix(".") }.sorted()
                    .map { name -> String in
                        var isFolder: ObjCBool = false
                        FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path, isDirectory: &isFolder)
                        return isFolder.boolValue ? "\(name) (mapp)" : "\(name) (fil)"
                    }
                if items.isEmpty { return "Mappen är tom." }
                let shown = items.prefix(15).joined(separator: ", ")
                return items.count > 15 ? "\(items.count) saker, bland annat: \(shown)." : "Innehåll: \(shown)."
            },
            Tool(name: "move_to_trash",
                 description: "Flyttar en fil eller mapp till papperskorgen.",
                 arguments: #"{"name": "filens eller mappens namn", "location": "Skrivbordet, Dokument eller Hämtade filer"}"#,
                 risky: true, speaksResult: true) { args in
                let name = try Hands.safeName(Hands.require(args, "name"))
                let item = try Hands.location(args["location"]).appendingPathComponent(name)
                guard FileManager.default.fileExists(atPath: item.path) else { throw ToolError("Hittade inte \(name).") }
                try FileManager.default.trashItem(at: item, resultingItemURL: nil)
                return "Flyttade \(name) till papperskorgen."
            },
            Tool(name: "create_note",
                 description: "Skriver en ny anteckning i appen Anteckningar. Använd när användaren vill anteckna eller skriva ner något.",
                 arguments: #"{"text": "texten som ska stå i anteckningen"}"#,
                 risky: false, speaksResult: true) { args in
                let text = try Hands.require(args, "text")
                // Texten skickas som argument, inte inbakad i skriptet, så den kan inte tolkas som kod.
                let script = """
                on run argv
                    tell application "Notes"
                        make new note with properties {body:item 1 of argv}
                    end tell
                end run
                """
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", script, text]
                let errors = Pipe()
                process.standardError = errors
                process.standardOutput = FileHandle.nullDevice
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else {
                    let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    print("  [create_note] osascript: \(message)")
                    throw ToolError("Jag fick inte skriva i Anteckningar. Kontrollera att jag har tillåtelse att styra appen.")
                }
                return "Klart, jag skrev: \(text)."
            },
            Tool(name: "remember",
                 description: "Sparar något i Lexi:s minne. Använd BARA när användaren uttryckligen säger kom ihåg, spara eller glöm inte. Aldrig för hälsningar, frågor eller vanligt prat.",
                 arguments: #"{"fact": "det som ska kommas ihåg, som en kort mening om användaren, t.ex. Användaren gillar kaffe"}"#,
                 risky: false, speaksResult: true,
                 precheck: { args, known in
                     // Spara aldrig en mejladress som hjärnan har hittat på.
                     let fact = args["fact"] ?? ""
                     let pattern = #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#
                     let found = fact.ranges(of: try Regex(pattern)).map { String(fact[$0]) }
                     try MailTools.checkKnown(found, known: known)
                 }) { args in
                let fact = try Hands.require(args, "fact")
                return try Memory.add(fact) ? "Jag kommer ihåg det." : "Det kommer jag redan ihåg."
            },
            Tool(name: "forget",
                 description: "Tar bort minnen som innehåller ett visst ord eller en fras.",
                 arguments: #"{"phrase": "ord eller fras som minnet innehåller"}"#,
                 risky: true, speaksResult: true) { args in
                let count = try Memory.forget(Hands.require(args, "phrase"))
                return count == 0 ? "Jag hittade inget sådant minne." : "Jag har glömt det."
            },
            Tool(name: "add_schedule",
                 description: "Lägger in en händelse eller påminnelse i appen Kalender, och Lexi säger till när tiden kommer. Använd för möten, bokningar och påminn mig.",
                 arguments: #"{"time": "YYYY-MM-DD HH:mm, räknat från nuvarande tid", "text": "vad det gäller, kort, t.ex. Tandläkaren", "minutes": "hur länge, standard 60"}"#,
                 risky: false, speaksResult: true) { args in
                let text = try Hands.require(args, "text")
                guard let time = Schedule.parse(try Hands.require(args, "time")) else {
                    throw ToolError("Jag förstod inte tiden. Använd formatet år-månad-dag timme:minut.")
                }
                // Lexi:s eget schema: för att kunna säga till med rösten när det är dags.
                let needsCalendar = try Schedule.add(time: time, text: text)
                if !needsCalendar {
                    return "Det finns redan: \(text), \(Schedule.spoken(time)). Jag lade inte in det igen."
                }
                // Kalender-appen: så att det finns på riktigt, även i telefonen. Bara en gång per händelse.
                do {
                    if needsCalendar {
                        try CalendarAccess.add(title: text, start: time, minutes: Int(args["minutes"] ?? "") ?? 60)
                        Schedule.markInCalendar(time: time, text: text)
                    }
                } catch {
                    return "Jag kommer att påminna dig om \(text), \(Schedule.spoken(time)), men det kom inte in i Kalender. \(error.localizedDescription)"
                }
                return "Inlagt i kalendern: \(text), \(Schedule.spoken(time))."
            },
            Tool(name: "find_file",
                 description: "Söker efter filer och mappar på hela datorn med namn.",
                 arguments: #"{"name": "hela eller delar av namnet"}"#,
                 risky: false) { args in
                let name = try Hands.require(args, "name")
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
                process.arguments = ["-onlyin", NSHomeDirectory(), "-name", name]
                let output = Pipe()
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                try process.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let hits = String(decoding: data, as: UTF8.self).split(separator: "\n")
                    .map(String.init).filter { !$0.contains("/Library/") && !$0.contains("/.") }
                if hits.isEmpty { return "Hittade inget som heter \(name)." }
                let home = NSHomeDirectory()
                let shown = hits.prefix(8).map { $0.replacingOccurrences(of: home, with: "~") }
                return "Hittade \(hits.count) träffar: " + shown.joined(separator: ", ")
            },
            Tool(name: "open_file",
                 description: "Öppnar en fil eller mapp med sökväg, t.ex. från find_file.",
                 arguments: #"{"path": "sökväg, t.ex. ~/Documents/rapport.pdf"}"#,
                 risky: false, speaksResult: true) { args in
                let path = try Hands.resolvePath(Hands.require(args, "path"))
                guard FileManager.default.fileExists(atPath: path.path) else { throw ToolError("Filen finns inte.") }
                // Öppna i bakgrunden, så att animationen ligger kvar framför.
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                process.arguments = ["-g", path.path]
                try process.run()
                process.waitUntilExit()
                return "Öppnade \(path.lastPathComponent)."
            },
            Tool(name: "current_time",
                 description: "Berättar vad klockan är och vilket datum det är.",
                 arguments: "{}",
                 risky: false, speaksResult: true) { _ in
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "sv_SE")
                formatter.dateFormat = "EEEE d MMMM, 'klockan' HH:mm"
                return "Det är \(formatter.string(from: Date()))."
            },
        ] + [Knowledge.tool] + CalendarAccess.tools + MacApps.tools + MailTools.tools + AppControl.tools + Hands.extraTools
    }

    func tool(named name: String) -> Tool? { tools.first { $0.name == name } }

    /// Beskrivning av verktygen som hjärnan får läsa.
    var catalog: String { catalog(of: tools) }

    private func catalog(of list: [Tool]) -> String {
        list.map { "- \($0.name): \($0.description) Argument: \($0.arguments)" }.joined(separator: "\n")
    }

    /// Verktygsgrupper och orden som väcker dem. Hjärnan får bara de verktyg som passar det som sades:
    /// en kortare instruktion gör varje tankesteg snabbare och minskar risken att fel verktyg väljs.
    private static let groups: [(words: [String], tools: [String])] = [
        (["mejl", "mail", "mejla", "maila", "e-post", "epost", "inkorg", "skicka", "svara", "utkast", "brev", "adress", "snabel",
          "email", "inbox", "reply", "draft", "send", "address"],
         ["send_email", "draft_email", "list_emails", "search_email", "read_email", "find_contact"]),
        (["safari", "webb", "internet", "nätet", "sida", "sidan", "google", "sök på", "länk", "hemsida", "flik",
          "nyheter", "väder", ".se", ".com", "öppettid",
          "web", "website", "search for", "look up", "news", "weather", "tab", "page", "online"],
         ["open_website", "web_search", "read_webpage", "list_safari_tabs"]),
        (["kontakt", "nummer", "telefon", "ring", "adress", "contact", "phone", "call", "number"], ["find_contact"]),
        (["musik", "spela", "låt", "pausa", "paus", "nästa", "föregående", "artist", "album", "spellista", "music", "play", "song", "pause", "next", "previous", "playlist"], ["music"]),
        (["kalender", "påminn", "boka", "möte", "schema", "imorgon", "i morgon", "idag", "i dag", "vecka", "klockan",
          "måndag", "tisdag", "onsdag", "torsdag", "fredag", "lördag", "söndag", "datum", "händelse", "tid ",
          "calendar", "remind", "book", "meeting", "schedule", "tomorrow", "today", "week", "o'clock", "monday", "tuesday",
          "wednesday", "thursday", "friday", "saturday", "sunday", "date", "event", "appointment"],
         ["add_schedule", "list_calendar", "delete_event"]),
        (["fil", "mapp", "dokument", "skrivbord", "nedladd", "hämtade", "släng", "papperskorg", "radera", "ta bort",
          "hitta", "pdf", "bild", "foto", "ordna", "flytta", "öppna",
          "file", "folder", "document", "desktop", "download", "trash", "delete", "find", "photo", "move", "open"],
         ["find_file", "open_file", "list_folder", "create_folder", "move_to_trash"]),
        (["program", "app", "klicka", "meny", "fönster", "skriv in", "skriv i", "tryck", "knapp", "inställning", "safari",
          "musik", "spotify", "finder", "systeminställningar", "sök efter", "spela", "öppna",
          "click", "menu", "window", "type", "button", "settings"],
         ["look_at_app", "click_in_app", "type_in_app", "use_menu"]),
        (["anteckning", "notera", "skriv ner", "lapp", "note", "write down"], ["create_note"]),
        (["glöm", "minne", "minns", "forget", "memory"], ["forget"]),
        (["version", "uppdater", "inloggning", "när datorn startar", "tillstånd", "behörighet", "åtkomst", "tillgång",
          "update", "login", "permission", "access"],
         ["start_at_login", "grant_permissions", "check_for_updates", "install_update", "app_version"]),
        (["nya program", "nytt program", "sluta fråga", "fråga om", "new app", "stop asking"], ["new_app_questions"]),
        (["avinstallera", "ta bort dig", "radera dig", "ta bort sai", "radera sai", "uninstall", "remove yourself"], ["uninstall_sai"]),
        (["språk", "engelska", "svenska", "english", "swedish", "language", "röst", "voice", "manlig", "kvinnlig",
          "mansröst", "kvinnoröst", "prata", "speak"], ["set_language", "set_voice"]),
        (["min röst", "my voice"], ["forget_my_voice"]),
        (["räkna", "plus", "minus", "gånger", "delat", "matte", "matematik", "uppställ", "övning", "öva", "uppgift",
          "årskurs", "klass", "läxa", "tal ", "+", "×", "÷", "math", "exercise", "practice", "grade", "times", "divided",
          "homework", "calculate"], ["show_math", "math_exercise", "set_grade"]),
        (["kursplan", "läroplan", "lgr", "centralt innehåll", "kunskapskrav", "betygskriteri", "betyg", "ska kunna",
          "ska lära", "lär man sig", "läser man", "skolverket", "ämne", "årskurs", "syllabus", "curriculum", "learn in",
          "grade criteria"], ["curriculum", "set_grade"]),
    ]
    /// Alltid med: billiga och ofta användbara.
    private static let base = ["current_time", "open_app", "search_knowledge", "remember"]

    /// Verktygen som passar det användaren sa nyss och de verktyg som redan används i samtalet.
    /// Passar ingen grupp får hjärnan alla verktyg, så att inget blir omöjligt.
    func catalog(for recent: String) -> String {
        let text = " " + recent.lowercased() + " "
        var names = Set(Hands.base)
        var matched = false
        for group in Hands.groups where group.words.contains(where: { text.contains($0) }) {
            names.formUnion(group.tools)
            matched = true
        }
        for tool in tools where text.contains("använder \(tool.name)") {
            if let group = Hands.groups.first(where: { $0.tools.contains(tool.name) }) { names.formUnion(group.tools) }
        }
        if !matched { return catalog }
        return catalog(of: tools.filter { names.contains($0.name) })
    }

    /// Kör ett AppleScript med argument (som aldrig tolkas som kod) och returnerar utskriften.
    static func appleScript(_ script: String, _ arguments: [String]) throws -> String {
        if ProcessInfo.processInfo.environment["SAI_DRYRUN"] != nil {
            // Testläge: kör inget i programmen, visa bara vad som skulle ha skickats.
            print("  [torrkörning] AppleScript med \(arguments)")
            return ""
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script] + arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        // Läs utdata medan skriptet körs, så att det inte fastnar på en full buffert.
        let collected = OutputBox()
        let reader = Thread { collected.set(output.fileHandleForReading.readDataToEndOfFile()) }
        reader.start()
        // Ett program som inte svarar, eller en tillståndsfråga som ingen besvarar, får inte låsa Lexi.
        let deadline = Date().addingTimeInterval(30)
        while process.isRunning {
            if Interrupt.requested || Date() > deadline {
                process.terminate()
                process.waitUntilExit()
                if Interrupt.requested { throw ToolError("Avbrutet.") }
                throw ToolError("Programmet svarade inte i tid. Om macOS frågar om jag får styra det, svara på frågan och be mig igen.")
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        while !collected.done { Thread.sleep(forTimeInterval: 0.01) }
        let data = collected.data
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            print("  [osascript] \(message.trimmingCharacters(in: .whitespacesAndNewlines))")
            if message.contains("-1743") || message.contains("Not authorized") {
                throw ToolError("Jag har inte tillåtelse att styra det programmet. Säg Lexi, ge dig tillstånd, så går vi igenom det.", asksUser: true)
            }
            throw ToolError("Det gick inte att göra det i programmet.")
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private final class OutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = Data()
        private var finished = false
        func set(_ data: Data) { lock.lock(); stored = data; finished = true; lock.unlock() }
        var done: Bool { lock.lock(); defer { lock.unlock() }; return finished }
        var data: Data { lock.lock(); defer { lock.unlock() }; return stored }
    }

    static func require(_ args: [String: String], _ key: String) throws -> String {
        guard let value = args[key]?.trimmingCharacters(in: .whitespaces), !value.isEmpty else {
            throw ToolError("Jag behöver veta \(key).")
        }
        return value
    }

    /// Tillåter bara enkla namn, så att verktygen inte kan nå andra delar av datorn.
    static func safeName(_ name: String) throws -> String {
        guard !name.contains("/"), name != ".", name != "..", !name.hasPrefix(".") else {
            throw ToolError("Namnet \(name) är inte tillåtet.")
        }
        return name
    }

    static func spokenLocation(_ url: URL) -> String {
        switch url.lastPathComponent {
        case "Desktop": return "Skrivbordet"
        case "Documents": return "Dokument"
        case "Downloads": return "Hämtade filer"
        default: return url.lastPathComponent
        }
    }

    /// Hittar ett program på både svenskt och engelskt namn, t.ex. "Kalkylatorn" eller "Calculator".
    /// Programmet som namnet säkert syftar på (se AppNames för felhörda namn).
    static func findApp(_ spoken: String) -> (name: String, url: URL)? {
        if case .sure(let entry) = AppNames.resolve(spoken) { return (entry.display, entry.url) }
        return nil
    }

    static func swedishName(of app: URL) -> String? {
        let resources = app.appendingPathComponent("Contents/Resources")
        let keys = ["CFBundleDisplayName", "CFBundleName"]
        if let data = try? Data(contentsOf: resources.appendingPathComponent("InfoPlist.loctable")),
           let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let swedish = table["sv"] as? [String: Any] {
            for key in keys { if let name = swedish[key] as? String { return name } }
        }
        if let data = try? Data(contentsOf: resources.appendingPathComponent("sv.lproj/InfoPlist.strings")),
           let strings = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            for key in keys { if let name = strings[key] as? String { return name } }
        }
        return nil
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }

    /// Tolkar en sökväg. Bara filer i användarens hemmapp är tillåtna.
    static func resolvePath(_ raw: String) throws -> URL {
        let expanded = (raw.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        guard url.path.hasPrefix(NSHomeDirectory()) else {
            throw ToolError("Jag arbetar bara med filer i din hemmapp.")
        }
        return url
    }

    /// Skickar text som tangenttryckningar till det aktiva programmet.
    static func type(_ text: String) {
        let source = CGEventSource(stateID: .hidSystemState)
        let units = Array(text.utf16)
        var index = 0
        while index < units.count {
            let chunk = Array(units[index..<min(index + 20, units.count)])
            for keyDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: keyDown)
                event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                event?.post(tap: .cghidEventTap)
            }
            usleep(15_000)
            index += 20
        }
    }

    static func location(_ spoken: String?) throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let key = (spoken ?? "skrivbordet").lowercased()
        if key.contains("skrivbord") || key.contains("desktop") { return home.appendingPathComponent("Desktop") }
        if key.contains("dokument") || key.contains("document") { return home.appendingPathComponent("Documents") }
        if key.contains("hämta") || key.contains("nedladd") || key.contains("download") { return home.appendingPathComponent("Downloads") }
        if key.contains("hem") || key == "~" { return home }
        if let spoken, spoken.hasPrefix("/") || spoken.hasPrefix("~") { return try resolvePath(spoken) }
        throw ToolError("Jag vet inte vilken mapp \(spoken ?? "") är. Säg till exempel Skrivbordet, Dokument eller en sökväg.")
    }
}
