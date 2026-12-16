import Foundation

/// Övningar i matte för årskurs 1–6: Lexi ger ett tal på elevens nivå, eleven svarar,
/// och Lexi rättar med räknemotorn. Vid fel kommer först en ledtråd, sedan hela uträkningen.
enum MathPractice {
    struct Exercise {
        let tokens: [MathEngine.Token]
        let problem: String
        let answer: MathEngine.Number
        var attempts = 0
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var exercise: Exercise?
    private static let gradeKey = "LexiStudentGrade"

    static var current: Exercise? { lock.lock(); defer { lock.unlock() }; return exercise }
    static func clear() { lock.lock(); exercise = nil; lock.unlock() }

    /// Elevens årskurs (1–9), sparas när eleven berättar den. 3 om ingen sagt något.
    static var grade: Int {
        get { let g = UserDefaults.standard.integer(forKey: gradeKey); return (1...9).contains(g) ? g : 3 }
        set {
            if SAIFolders.dryRun { testGrade = newValue; return }
            UserDefaults.standard.set(min(9, max(1, newValue)), forKey: gradeKey)
        }
    }
    nonisolated(unsafe) private static var testGrade: Int?
    static var effectiveGrade: Int { testGrade ?? grade }

    /// "Jag går i fyran", "årskurs 4", "i 5:an", "grade 4": årskursen eleven nämner, om någon.
    static func gradeMentioned(_ said: String) -> Int? {
        let t = said.lowercased()
        let names = ["ettan": 1, "tvåan": 2, "trean": 3, "fyran": 4, "femman": 5, "sexan": 6, "sjuan": 7, "åttan": 8, "nian": 9]
        for (name, g) in names where t.contains(name) { return g }
        let patterns = [#"(?:årskurs|klass|åk|grade|year)\s*(\d)"#, #"(\d)\s*:?\s*an\b"#, #"(\d)(?:st|nd|rd|th) grade"#]
        for p in patterns {
            if let r = t.range(of: p, options: .regularExpression),
               let d = t[r].first(where: { $0.isNumber })?.wholeNumberValue, (1...9).contains(d) { return d }
        }
        return nil
    }

    enum Kind: String, CaseIterable { case addition, subtraction, multiplication, division }

    static func kind(from text: String) -> Kind? {
        let t = text.lowercased()
        if t.contains("plus") || t.contains("addition") || t.contains("add") || t.contains("lägga ihop") { return .addition }
        if t.contains("minus") || t.contains("subtrak") || t.contains("subtract") || t.contains("dra bort") { return .subtraction }
        if t.contains("gång") || t.contains("multipl") || t.contains("times") || t.contains("tabell") { return .multiplication }
        if t.contains("delat") || t.contains("divi") || t.contains("dela") { return .division }
        return nil
    }

    /// Ett tal som passar årskursen.
    static func make(_ kind: Kind, grade: Int) -> (Int, MathEngine.Op, Int) {
        func r(_ range: ClosedRange<Int>) -> Int { Int.random(in: range) }
        switch (kind, grade) {
        case (.addition, ...1): let a = r(1...9); return (a, .add, r(1...(10 - a)))
        case (.addition, 2): return (r(10...60), .add, r(5...39))
        case (.addition, 3): return (r(100...599), .add, r(10...399))
        case (.addition, _): return (r(1000...7999), .add, r(100...1999))
        case (.subtraction, ...1): let a = r(5...10); return (a, .sub, r(1...a))
        case (.subtraction, 2): let a = r(20...99); return (a, .sub, r(5...(a - 5)))
        case (.subtraction, 3): let a = r(200...999); return (a, .sub, r(20...(a - 50)))
        case (.subtraction, _): let a = r(1000...9999); return (a, .sub, r(100...(a - 100)))
        case (.multiplication, ...2): return (r(1...5), .mul, r(2...5))
        case (.multiplication, 3): return (r(2...10), .mul, r(2...10))
        case (.multiplication, 4): return (r(12...99), .mul, r(3...9))
        case (.multiplication, _): return (r(12...99), .mul, r(11...49))
        case (.division, ...2): let b = r(2...5); return (b * r(1...5), .div, b)
        case (.division, 3): let b = r(2...10); return (b * r(2...10), .div, b)
        case (.division, 4): let b = r(2...9); return (b * r(11...30), .div, b)
        case (.division, _): let b = r(3...9); return (b * r(21...150), .div, b)
        }
    }

    /// Ger en ny övning och visar den på tavlan (utan svar).
    static func start(kind: Kind?, grade: Int) -> String {
        let chosen = kind ?? (grade <= 2 ? [.addition, .subtraction].randomElement()! : Kind.allCases.randomElement()!)
        let (a, op, b) = make(chosen, grade: grade)
        let tokens: [MathEngine.Token] = [.number(.int(a)), .op(op), .number(.int(b))]
        guard let answer = try? MathEngine.evaluate(tokens) else { return L("Jag kunde inte hitta på ett tal.", "I couldn't make up a problem.") }
        let problem = MathEngine.text(tokens)
        lock.lock(); exercise = Exercise(tokens: tokens, problem: problem, answer: answer); lock.unlock()
        // Bara uppgiften på tavlan, svaret räknar eleven ut själv.
        if let first = try? MathEngine.lesson(for: tokens).frames.first {
            var frame = first
            if frame.rows.count == 1 { frame.rows = [frame.rows[0].prefix { $0.text != "=" } + [MathEngine.Cell(text: "="), MathEngine.Cell(text: " "), MathEngine.Cell(text: "?", style: .focus)]] }
            frame.speech = ""
            Board.shared.show(frame)
        }
        return L("Här kommer ett tal: vad är \(a) \(op.word) \(b)? Ta den tid du behöver och säg svaret.",
                 "Here's one: what is \(a) \(op.word) \(b)? Take your time and tell me the answer.")
    }

    /// Talet i elevens svar, t.ex. "82", "det blir åttiotvå", "3,5".
    static func number(in said: String) -> Double? {
        let text = MathEngine.normalize(said)
        guard let range = text.range(of: #"-?\d+(\.\d+)?"#, options: .regularExpression) else { return nil }
        return Double(text[range])
    }

    enum Check { case right(String), hint(String), showSolution(String, [MathEngine.Token]) }

    /// Rättar elevens svar på den pågående övningen.
    static func check(_ said: String) -> Check? {
        lock.lock(); defer { lock.unlock() }
        guard var ex = exercise, let given = number(in: said) else { return nil }
        if abs(given - ex.answer.value) < 0.0001 {
            exercise = nil
            let praise = L(["Rätt!", "Helt rätt!", "Snyggt, det stämmer!", "Precis!"].randomElement()!,
                           ["Correct!", "That's right!", "Nice, spot on!", "Exactly!"].randomElement()!)
            return .right(praise + " " + L("\(ex.problem) är \(ex.answer.text). Vill du ha ett till?", "\(ex.problem) is \(ex.answer.text). Want another one?"))
        }
        ex.attempts += 1
        exercise = ex
        if ex.attempts == 1 {
            // Första felet: en ledtråd, inte svaret. Ledtråden är lektionens första steg.
            let tip = (try? MathEngine.lesson(for: ex.tokens).frames.first?.speech) ?? ""
            return .hint(L("Inte riktigt, men bra försök. Ett tips: \(tip) Försök igen.", "Not quite, but good try. A tip: \(tip) Try again."))
        }
        exercise = nil
        return .showSolution(L("Det var inte heller rätt. Vi räknar det tillsammans.", "Not that either. Let's work it out together."), ex.tokens)
    }

    // MARK: - Röstkommandon

    static var tools: [Tool] {
        [
            Tool(name: "show_math",
                 description: "Räknar ut ett räknetal steg för steg och visar uträkningen på tavlan medan du förklarar. Använd alltid detta för att räkna, räkna aldrig själv.",
                 arguments: #"{"expression": "räknetalet, t.ex. 47 + 35 eller 84 / 4"}"#,
                 risky: false, speaksResult: true) { args in
                // Själva visningen sköts av agenten (Agent.teach), som läser upp varje steg.
                guard let tokens = MathEngine.extract(args["expression"] ?? "") else {
                    throw ToolError(L("Jag förstod inte vilket tal du menar. Säg det igen, till exempel 47 plus 35.",
                                      "I didn't catch the problem. Say it again, for example 47 plus 35."), asksUser: true)
                }
                return MathEngine.text(tokens)
            },
            Tool(name: "math_exercise",
                 description: "Ger eleven en övningsuppgift i matte på rätt nivå och visar den på tavlan.",
                 arguments: #"{"kind": "addition, subtraktion, multiplikation, division eller tomt", "grade": "årskurs 1-9 om eleven sagt det, annars tomt"}"#,
                 risky: false, speaksResult: true) { args in
                if let g = Int(args["grade"] ?? ""), (1...9).contains(g) { grade = g }
                return start(kind: kind(from: args["kind"] ?? ""), grade: effectiveGrade)
            },
            Tool(name: "set_grade",
                 description: "Sparar vilken årskurs eleven går i, så att övningar och förklaringar passar.",
                 arguments: #"{"grade": "1-9"}"#,
                 risky: false, speaksResult: true) { args in
                guard let g = Int(args["grade"] ?? ""), (1...9).contains(g) else {
                    throw ToolError(L("Vilken årskurs går du i?", "Which grade are you in?"), asksUser: true)
                }
                grade = g
                return L("Okej, årskurs \(g). Jag anpassar talen efter det.", "Okay, grade \(g). I'll pick problems to match.")
            },
        ]
    }
}
