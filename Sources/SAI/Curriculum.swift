import Foundation

/// Kursplanerna för grundskolan (Lgr22) från Skolverkets öppna API (Syllabus API).
/// Lexi hämtar bara de offentliga kursplanerna: inget om eleven skickas iväg.
/// De sparas på datorn, så att Lexi kan svara även utan internet, och hämtas på nytt efter 30 dagar.
enum Curriculum {
    static let source = "https://api.skolverket.se/syllabus/v1"

    struct Subject: Codable {
        let code: String
        let name: String
        var purpose: String = ""
        /// Centralt innehåll per årskursintervall, t.ex. "1-3", "4-6", "7-9".
        var content: [String: String] = [:]
        /// Kriterier per årskurs ("3", "6", "9") och betygssteg ("E", "C", "A"; tomt för åk 3).
        var criteria: [String: String] = [:]
        var modified: String = ""
    }

    /// Det eleven sa senast: används för att välja del, årskurs och betyg, eftersom språkmodellen ibland gissar.
    nonisolated(unsafe) static var lastQuestion = ""
    /// Kort uppläsbar version av senaste svaret, om hjärnan inte kommer fram till något eget.
    nonisolated(unsafe) static var lastSummary = ""

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Lexi/kursplaner", isDirectory: true)
    }

    // MARK: - Hämta

    private static func get(_ path: String) throws -> Data {
        guard let url = URL(string: source + path) else { throw ToolError("Fel adress.") }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var result: Result<Data, Error> = .failure(ToolError(L("Skolverket svarade inte.", "Skolverket didn't answer.")))
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let data, (response as? HTTPURLResponse)?.statusCode == 200 { result = .success(data) }
            else if let error { result = .failure(error) }
            done.signal()
        }.resume()
        done.wait()
        return try result.get()
    }

    /// Ämnena i grundskolan: kod och namn.
    static func subjects() throws -> [(code: String, name: String)] {
        let file = folder.appendingPathComponent("amnen.json")
        if let cached = try? Data(contentsOf: file), !isOld(file), let list = parseSubjects(cached) { return list }
        do {
            let data = try get("/subjects?schooltype=GR&timespan=LATEST")
            guard let list = parseSubjects(data), !list.isEmpty else { throw ToolError(L("Kunde inte läsa ämneslistan.", "Couldn't read the subject list.")) }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file)
            return list
        } catch {
            // Utan internet: använd den gamla listan om den finns.
            if let cached = try? Data(contentsOf: file), let list = parseSubjects(cached) { return list }
            throw error
        }
    }

    private static func parseSubjects(_ data: Data) -> [(code: String, name: String)]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["subjects"] as? [[String: Any]] else { return nil }
        return list.compactMap { s in
            guard let code = s["code"] as? String, let name = s["name"] as? String,
                  (s["schoolTypes"] as? [String])?.contains("GR") ?? true else { return nil }
            return (code, name)
        }
    }

    /// Hela kursplanen för ett ämne.
    static func subject(code: String) throws -> Subject {
        let file = folder.appendingPathComponent("\(code).json")
        if let cached = try? Data(contentsOf: file), !isOld(file), let s = try? JSONDecoder().decode(Subject.self, from: cached) { return s }
        do {
            let data = try get("/subjects/\(code)?timespan=LATEST")
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let s = json["subject"] as? [String: Any] else { throw ToolError(L("Kunde inte läsa kursplanen.", "Couldn't read the syllabus.")) }
            var subject = Subject(code: code, name: s["name"] as? String ?? code)
            subject.purpose = plain(s["purpose"] as? String ?? "")
            subject.modified = s["modifiedDate"] as? String ?? ""
            for c in s["centralContents"] as? [[String: Any]] ?? [] {
                if let year = c["year"] as? String { subject.content[year] = plain(c["text"] as? String ?? "") }
            }
            for k in s["knowledgeRequirements"] as? [[String: Any]] ?? [] {
                guard let year = k["year"] as? String else { continue }
                subject.criteria[year + (k["gradeStep"] as? String ?? "")] = plain(k["text"] as? String ?? "")
            }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode(subject).write(to: file)
            return subject
        } catch {
            if let cached = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Subject.self, from: cached) { return s }
            throw error
        }
    }

    private static func isOld(_ file: URL) -> Bool {
        let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        return Date().timeIntervalSince(date) > 30 * 24 * 3600
    }

    /// Hämtar alla kursplaner i bakgrunden, så att de finns även utan internet.
    static func prefetchInBackground() {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 20) {
            guard let list = try? subjects() else { return }
            for s in list { _ = try? subject(code: s.code) }
            print("Kursplaner från Skolverket finns sparade (\(list.count) ämnen).")
        }
    }

    /// HTML till läsbar text: rubriker på egna rader, punktlistor med streck.
    static func plain(_ html: String) -> String {
        var t = html
        let rules: [(String, String)] = [
            (#"<h\d[^>]*>"#, "\n\n"), (#"</h\d>"#, "\n"), (#"<li[^>]*>"#, "\n- "), (#"</p>"#, "\n"), (#"<br\s*/?>"#, "\n"),
            (#"<[^>]+>"#, ""), ("\u{00AD}", ""), (#"[ \t]+"#, " "), (#" *\n *"#, "\n"), (#"\n{3,}"#, "\n\n"),
        ]
        for (pattern, replacement) in rules { t = t.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression) }
        let entities = ["&amp;": "&", "&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&ndash;": "–"]
        for (e, c) in entities { t = t.replacingOccurrences(of: e, with: c) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Hitta rätt ämne och del

    private static let aliases: [String: String] = [
        "matte": "Matematik", "matematik": "Matematik", "math": "Matematik", "maths": "Matematik", "mathematics": "Matematik",
        "svenska": "Svenska", "swedish": "Svenska", "sva": "Svenska som andraspråk", "andraspråk": "Svenska som andraspråk",
        "engelska": "Engelska", "english": "Engelska", "bild": "Bild", "art": "Bild", "biologi": "Biologi", "bio": "Biologi",
        "biology": "Biologi", "fysik": "Fysik", "physics": "Fysik", "kemi": "Kemi", "chemistry": "Kemi",
        "geografi": "Geografi", "geography": "Geografi", "historia": "Historia", "history": "Historia",
        "hemkunskap": "Hem- och konsumentkunskap", "hkk": "Hem- och konsumentkunskap", "idrott": "Idrott och hälsa",
        "gympa": "Idrott och hälsa", "pe": "Idrott och hälsa", "musik": "Musik", "music": "Musik",
        "religion": "Religionskunskap", "religionskunskap": "Religionskunskap", "samhällskunskap": "Samhällskunskap",
        "samhälle": "Samhällskunskap", "civics": "Samhällskunskap", "slöjd": "Slöjd", "teknik": "Teknik", "technology": "Teknik",
        "moderna språk": "Moderna språk", "spanska": "Moderna språk", "tyska": "Moderna språk", "franska": "Moderna språk",
        "modersmål": "Modersmål", "dans": "Dans", "samiska": "Samiska", "teckenspråk": "Teckenspråk för hörande",
    ]

    /// Ämnet som eleven nämner, t.ex. "matte" -> Matematik.
    static func match(_ said: String, in list: [(code: String, name: String)]) -> (code: String, name: String)? {
        let t = said.lowercased()
        if let exact = list.first(where: { $0.name.lowercased() == t }) { return exact }
        // Längsta alias först, så att "moderna språk" vinner över "språk".
        for (alias, name) in aliases.sorted(by: { $0.key.count > $1.key.count }) where t.contains(alias) {
            if let s = list.first(where: { $0.name == name }) { return s }
        }
        return list.first { t.contains($0.name.lowercased()) }
    }

    /// Årskursintervallet för en årskurs: 1–3, 4–6 eller 7–9. Vissa ämnen (t.ex. engelska) har andra intervall.
    static func span(for grade: Int, in keys: [String]) -> String? {
        for key in keys {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            if parts.count == 2, (parts[0]...parts[1]).contains(grade) { return key }
            if parts.count == 1, parts[0] == grade { return key }
        }
        return keys.sorted().first
    }

    /// Slutet av vilken årskurs som har kriterier: 3, 6 eller 9.
    static func checkpoint(for grade: Int, in subject: Subject) -> String? {
        let years = Set(subject.criteria.keys.map { String($0.prefix { $0.isNumber }) }).compactMap(Int.init).sorted()
        return years.first { $0 >= grade }.map(String.init) ?? years.last.map(String.init)
    }

    /// Bara de punkter som handlar om ämnet eleven frågar om, t.ex. "bråk". Hela texten om inget matchar.
    static func filter(_ text: String, topic: String) -> String {
        let words = topic.lowercased().split(separator: " ").map(String.init).filter { $0.count >= 3 }
        guard !words.isEmpty else { return text }
        // Behåll rubriker och de rader där något ord finns (även som ordstam: "bråk" i "bråkform").
        var kept: [String] = []
        var heading = ""
        for line in text.components(separatedBy: "\n") {
            if !line.hasPrefix("- ") { heading = line; continue }
            if words.contains(where: { line.lowercased().contains($0.prefix(max(3, $0.count - 2))) }) {
                if !heading.isEmpty { kept.append(heading); heading = "" }
                kept.append(line)
            }
        }
        return kept.isEmpty ? text : kept.joined(separator: "\n")
    }

    // MARK: - Verktyget

    static let tool = Tool(
        name: "curriculum",
        description: "Läser Skolverkets kursplan (Lgr22) för ett ämne i grundskolan: vad eleven ska lära sig (centralt innehåll), "
            + "vad som krävs för betygen (kriterier) eller ämnets syfte. Använd när någon frågar vad man ska kunna eller lära sig i ett ämne eller en årskurs.",
        arguments: #"{"subject": "ämnet, t.ex. matematik", "grade": "årskurs 1-9 om den är känd, annars tomt", "part": "innehåll, betyg eller syfte", "topic": "ett område, t.ex. bråk, om eleven nämnt det, annars tomt", "level": "E, C eller A bara om eleven själv nämnt ett betyg, annars tomt"}"#,
        risky: false
    ) { args in
        let list = try subjects()
        guard let found = match(args["subject"] ?? "", in: list) ?? match(lastQuestion, in: list) else {
            throw ToolError(L("Vilket ämne menar du?", "Which subject do you mean?"), asksUser: true)
        }
        let plan = try subject(code: found.code)
        if SAIFolders.dryRun { print("  (curriculum \(args))") }
        // Årskursen: "5", "årskurs 5", "femman" – annars den eleven nämnt tidigare.
        let gradeText = args["grade"] ?? ""
        var grade = (Int(gradeText) ?? gradeText.first(where: \.isNumber)?.wholeNumberValue ?? MathPractice.gradeMentioned(gradeText))
            .flatMap { (1...9).contains($0) ? $0 : nil } ?? MathPractice.effectiveGrade
        let question = lastQuestion.lowercased()
        var asksGrades = ["betyg", "krav", "kriteri", "grade criteria", "to get an", "to get a"].contains(where: question.contains)
        // Betyget eleven nämner: "betyget E", "ett C", "för A".
        var level = ""
        if let r = question.range(of: #"\b(betyget|betyg|ett|för|an|a|grade)\s+([eca])\b"#, options: .regularExpression) {
            level = String(question[r].last!).uppercased()
            asksGrades = true
        }
        if let g = MathPractice.gradeMentioned(question) { grade = g }
        // Modellen fyller ibland i ett betyg av farten; betygskriterier bara när betyg nämns i del eller område,
        // eller när ett betyg anges utan någon del.
        var part = asksGrades ? "betyg" : (args["part"] ?? "").lowercased()
        if part.contains("betyg") && !asksGrades && !question.isEmpty { part = "innehåll" }
        if question.contains("syfte") || question.contains("varför läser") { part = "syfte" }
        let topicText = (args["topic"] ?? "").lowercased()
        // Området bara om eleven själv nämnde det, t.ex. "bråk".
        let topic = topicText.split(separator: " ").contains { question.contains($0.prefix(max(3, $0.count - 2))) } ? topicText : ""
        let cite = L("Källa: Skolverket, kursplanen i \(plan.name) (Lgr22).", "Source: Skolverket, the \(plan.name) syllabus (Lgr22).")
        var text: String
        if part.contains("syfte") || part.contains("purpose") {
            text = plan.purpose
        } else if part.contains("betyg") || part.contains("krav") || part.contains("kriteri") || part.contains("grade") || part.contains("criteria") {
            guard let year = checkpoint(for: grade, in: plan) else { return L("Kursplanen i \(plan.name) har inga kriterier.", "The \(plan.name) syllabus has no criteria.") }
            let key = plan.criteria[year + level] != nil ? year + level : (plan.criteria[year] != nil ? year : year + "E")
            text = plan.criteria[key] ?? ""
        } else {
            guard let span = span(for: grade, in: Array(plan.content.keys)), let content = plan.content[span] else {
                return L("Kursplanen i \(plan.name) har inget centralt innehåll.", "The \(plan.name) syllabus has no core content.")
            }
            text = filter(content, topic: topic)
        }
        // Håll svaret lagom långt för hjärnan.
        if text.count > 3500 { text = String(text.prefix(3500)) + " …" }
        // Reserv: rubriken och de tre första punkterna/meningarna, plus källan.
        let lines = text.components(separatedBy: "\n").filter { !$0.isEmpty }
        let points = lines.dropFirst().prefix(3).map { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : $0 }
        lastSummary = ([lines.first ?? ""] + points).joined(separator: " ") + " " + cite
        return text + "\n\n" + cite
    }
}
