import Foundation

/// Räknemotorn: tolkar ett räknetal och tar fram stegen som en lärare visar på tavlan.
/// Allt räknas här i koden, aldrig av språkmodellen, så att svaren alltid stämmer.
/// Metoderna är de som används i svensk skola: uppställning med minnessiffror, växling,
/// uppställd multiplikation, liggande stolen och prioriteringsordning.
enum MathEngine {

    // MARK: - Tavlan

    struct Cell: Equatable {
        enum Style { case normal, focus, carry, strike, result, dim, line }
        var text: String
        var style: Style = .normal
    }

    /// En bild på tavlan och det Lexi säger till den.
    struct Frame: Equatable {
        var title: String
        var rows: [[Cell]]
        var speech: String
    }

    struct Lesson {
        let problem: String       // "47 + 35"
        let answer: Number
        let frames: [Frame]
    }

    // MARK: - Tal

    /// Heltal räknas exakt; tal med decimaler som Double.
    enum Number: Equatable {
        case int(Int)
        case real(Double)

        var value: Double {
            switch self { case .int(let i): return Double(i); case .real(let d): return d }
        }

        static func make(_ d: Double) -> Number {
            if d.rounded() == d && abs(d) < 1e15 { return .int(Int(d)) }
            return .real(d)
        }

        /// "82", "3,5", "−4"
        var text: String {
            switch self {
            case .int(let i): return i < 0 ? "−\(-i)" : "\(i)"
            case .real(let d):
                let formatter = NumberFormatter()
                formatter.locale = Locale(identifier: Prefs.language == .en ? "en_US" : "sv_SE")
                formatter.maximumFractionDigits = 4
                formatter.minimumFractionDigits = 0
                formatter.usesGroupingSeparator = false
                let s = formatter.string(from: NSNumber(value: abs(d))) ?? "\(abs(d))"
                return d < 0 ? "−" + s : s
            }
        }
    }

    enum Op: Character {
        case add = "+", sub = "-", mul = "*", div = "/"
        var symbol: String { switch self { case .add: return "+"; case .sub: return "−"; case .mul: return "·"; case .div: return "/" } }
        var precedence: Int { self == .add || self == .sub ? 1 : 2 }
        var word: String {
            switch self {
            case .add: return L("plus", "plus")
            case .sub: return L("minus", "minus")
            case .mul: return L("gånger", "times")
            case .div: return L("delat med", "divided by")
            }
        }
    }

    enum Token: Equatable { case number(Number), op(Op), open, close }

    // MARK: - Tolka det eleven sa

    private static let numberWords: [String: Int] = [
        "noll": 0, "ett": 1, "en": 1, "två": 2, "tre": 3, "fyra": 4, "fem": 5, "sex": 6, "sju": 7, "åtta": 8, "nio": 9,
        "tio": 10, "elva": 11, "tolv": 12, "tretton": 13, "fjorton": 14, "femton": 15, "sexton": 16, "sjutton": 17,
        "arton": 18, "nitton": 19, "tjugo": 20, "trettio": 30, "fyrtio": 40, "femtio": 50, "sextio": 60, "sjuttio": 70,
        "åttio": 80, "nittio": 90, "hundra": 100,
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
        "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50,
        "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]

    /// "tjugofem" -> 25, "sju" -> 7
    private static func wordNumber(_ word: String) -> Int? {
        if let n = numberWords[word] { return n }
        for tens in ["tjugo", "trettio", "fyrtio", "femtio", "sextio", "sjuttio", "åttio", "nittio"] where word.hasPrefix(tens) {
            if let base = numberWords[tens], let one = numberWords[String(word.dropFirst(tens.count))], one < 10 { return base + one }
        }
        return nil
    }

    /// Gör om talat språk till en räkneuttryckssträng: "fyrtiosju plus trettiofem" -> "47+35".
    static func normalize(_ spoken: String) -> String {
        var text = " " + spoken.lowercased() + " "
        let phrases: [(String, String)] = [
            ("multiplicerat med", "*"), ("multiplied by", "*"), ("gånger", "*"), ("times", "*"),
            ("dividerat med", "/"), ("delat med", "/"), ("delat på", "/"), ("delat i", "/"), ("divided by", "/"),
            ("plus", "+"), ("minus", "-"), ("×", "*"), ("·", "*"), ("÷", "/"), ("−", "-"), ("–", "-"),
            ("parentes slut", ")"), ("parentes", "("),
        ]
        for (from, to) in phrases { text = text.replacingOccurrences(of: from, with: " \(to) ") }
        // "8 x 7"
        text = text.replacingOccurrences(of: #"(\d)\s*x\s*(\d)"#, with: "$1*$2", options: .regularExpression)
        // Decimalkomma: "3,5" -> "3.5"
        text = text.replacingOccurrences(of: #"(\d),(\d)"#, with: "$1.$2", options: .regularExpression)
        // Mellanslag i stora tal: "1 000" -> "1000"
        text = text.replacingOccurrences(of: #"(\d) (\d{3})(?!\d)"#, with: "$1$2", options: .regularExpression)
        let words = text.split(separator: " ").map { word -> String in
            let clean = word.trimmingCharacters(in: CharacterSet.letters.inverted)
            if let n = wordNumber(clean), clean == word.lowercased() { return String(n) }
            return String(word)
        }
        return words.joined(separator: " ")
    }

    /// Hittar räknetalet i det eleven sa, t.ex. "Vad är 47 plus 35, Lexi?" -> tokens för 47+35.
    /// Kräver minst två tal och ett räknesätt.
    static func extract(_ spoken: String) -> [Token]? {
        let text = normalize(spoken)
        guard let range = text.range(of: #"[\d(][\d\s.+\-*/()]*[\d)]"#, options: .regularExpression) else { return nil }
        let candidate = String(text[range])
        guard let tokens = tokenize(candidate) else { return nil }
        let numbers = tokens.filter { if case .number = $0 { return true }; return false }.count
        let ops = tokens.filter { if case .op = $0 { return true }; return false }.count
        guard numbers >= 2, ops >= 1, (try? evaluate(tokens)) != nil else { return nil }
        return tokens
    }

    static func tokenize(_ text: String) -> [Token]? {
        var tokens: [Token] = []
        var number = ""
        func flush() -> Bool {
            guard !number.isEmpty else { return true }
            guard let d = Double(number) else { return false }
            tokens.append(.number(number.contains(".") ? .real(d) : .int(Int(d))))
            number = ""
            return true
        }
        for ch in text {
            if ch.isNumber || ch == "." { number.append(ch); continue }
            guard flush() else { return nil }
            switch ch {
            case " ": continue
            case "(": tokens.append(.open)
            case ")": tokens.append(.close)
            case "+", "-", "*", "/":
                // Minustecken först eller efter en operator/parentes: negativt tal.
                if ch == "-", tokens.isEmpty || { if case .op = tokens.last! { return true }; return tokens.last! == .open }() {
                    number = "-"
                } else {
                    tokens.append(.op(Op(rawValue: ch)!))
                }
            default: return nil
            }
        }
        guard flush() else { return nil }
        return tokens
    }

    struct MathError: Error { let message: String }

    /// Räknar ut uttrycket med prioriteringsordning.
    static func evaluate(_ tokens: [Token]) throws -> Number {
        var list = tokens
        while list.count > 1 {
            guard let step = nextStep(in: list) else { throw MathError(message: "Kan inte tolka talet.") }
            list = step.result
        }
        guard case .number(let n) = list.first else { throw MathError(message: "Kan inte tolka talet.") }
        return n
    }

    private struct Reduction { let range: Range<Int>; let a: Number; let op: Op; let b: Number; let value: Number; let result: [Token]; let parens: Bool }

    /// Nästa räknesteg: innersta parentesen först, sedan gånger/delat, sist plus/minus, vänster till höger.
    private static func nextStep(in tokens: [Token]) -> Reduction? {
        // Parentes runt ett enda tal: ta bort den.
        for i in 0..<tokens.count where i + 2 < tokens.count {
            if tokens[i] == .open, case .number = tokens[i + 1], tokens[i + 2] == .close {
                var t = tokens; t.replaceSubrange(i...(i + 2), with: [tokens[i + 1]])
                return nextStep(in: t)
            }
        }
        // Innersta parentesen.
        var start = 0, end = tokens.count, parens = false
        if let close = tokens.firstIndex(of: .close), let open = tokens[..<close].lastIndex(of: .open) {
            start = open + 1; end = close; parens = true
        }
        let inner = Array(tokens[start..<end])
        for level in [2, 1] {
            for j in stride(from: 1, to: inner.count - 1, by: 1) {
                guard case .op(let op) = inner[j], op.precedence == level,
                      case .number(let a) = inner[j - 1], case .number(let b) = inner[j + 1] else { continue }
                guard let value = apply(op, a, b) else { return nil }
                var t = tokens
                let lo = start + j - 1, hi = start + j + 1
                t.replaceSubrange(lo...hi, with: [.number(value)])
                // Parentesen är klar om bara ett tal är kvar i den.
                if parens, t[lo - 1] == .open, lo + 1 < t.count, t[lo + 1] == .close {
                    t.replaceSubrange((lo - 1)...(lo + 1), with: [.number(value)])
                }
                return Reduction(range: lo..<(hi + 1), a: a, op: op, b: b, value: value, result: t, parens: parens)
            }
        }
        return nil
    }

    private static func apply(_ op: Op, _ a: Number, _ b: Number) -> Number? {
        if case .int(let x) = a, case .int(let y) = b {
            switch op {
            case .add: return .int(x + y)
            case .sub: return .int(x - y)
            case .mul: return .int(x * y)
            case .div:
                guard y != 0 else { return nil }
                return x % y == 0 ? .int(x / y) : .make(Double(x) / Double(y))
            }
        }
        switch op {
        case .add: return .make(a.value + b.value)
        case .sub: return .make(a.value - b.value)
        case .mul: return .make(a.value * b.value)
        case .div: return b.value == 0 ? nil : .make(a.value / b.value)
        }
    }

    static func text(_ tokens: [Token]) -> String {
        tokens.map { token -> String in
            switch token {
            case .number(let n): return n.text
            case .op(let op): return " \(op.symbol) "
            case .open: return "("
            case .close: return ")"
            }
        }.joined()
    }

    // MARK: - Lektionen

    /// Stegen för ett räknetal. En enda räkneoperation med heltal ställs upp; annars prioriteringsordning.
    static func lesson(for tokens: [Token]) throws -> Lesson {
        let answer = try evaluate(tokens)
        let problem = text(tokens)
        if tokens.count == 3, case .number(.int(let a)) = tokens[0], case .op(let op) = tokens[1], case .number(.int(let b)) = tokens[2],
           a >= 0, b >= 0 {
            let frames: [Frame]
            switch op {
            case .add: frames = (a >= 10 || b >= 10) ? addition(a, b) : simple(a, op, b, answer)
            case .sub: frames = (a >= 10) ? subtraction(a, b) : simple(a, op, b, answer)
            case .mul: frames = (a >= 10 || b >= 10) ? multiplication(a, b) : simple(a, op, b, answer)
            case .div:
                frames = (b > 0 && a >= 10 * b && b < 100) ? division(a, b) : simple(a, op, b, answer)
            }
            return Lesson(problem: problem, answer: answer, frames: frames)
        }
        return Lesson(problem: problem, answer: answer, frames: try order(tokens))
    }

    // MARK: Små tal

    private static func simple(_ a: Int, _ op: Op, _ b: Int, _ answer: Number) -> [Frame] {
        var speech = L("\(a) \(op.word) \(b) är \(answer.text).", "\(a) \(op.word) \(b) is \(answer.text).")
        switch op {
        case .add where a + b <= 10 && a > 0 && b > 0:
            speech += L(" Du kan börja på \(max(a, b)) och räkna \(min(a, b)) steg uppåt.", " You can start at \(max(a, b)) and count \(min(a, b)) steps up.")
        case .sub where b > a:
            speech += L(" Det andra talet är större, så svaret blir mindre än noll.", " The second number is bigger, so the answer is below zero.")
        case .sub:
            speech += L(" Kontrollera med plus: \(answer.text) plus \(b) är \(a).", " Check with plus: \(answer.text) plus \(b) is \(a).")
        case .mul:
            speech += L(" Det är samma sak som \(b) gånger \(a).", " That's the same as \(b) times \(a).")
        case .div where b != 0:
            if case .int(let q) = answer {
                speech += L(" För \(q) gånger \(b) är \(a).", " Because \(q) times \(b) is \(a).")
            } else {
                speech += L(" \(b) går \(a / b) gånger i \(a), och det blir \(a % b) över.", " \(b) goes into \(a) \(a / b) times, with \(a % b) left over.")
            }
        default: break
        }
        let problem = "\(a) \(op.symbol) \(b)"
        return [Frame(title: problem, rows: [cells("\(a) \(op.symbol) \(b) = ", .normal) + [Cell(text: answer.text, style: .result)]], speech: speech)]
    }

    // MARK: Uppställning: addition

    private static func digits(_ n: Int) -> [Int] { String(n).compactMap { $0.wholeNumberValue } }

    private static func place(_ i: Int) -> String {
        let sv = ["Entalen", "Tiotalen", "Hundratalen", "Tusentalen", "Tiotusentalen", "Hundratusentalen"]
        let en = ["The ones", "The tens", "The hundreds", "The thousands", "The ten thousands", "The hundred thousands"]
        return i < sv.count ? L(sv[i], en[i]) : L("Nästa kolumn", "The next column")
    }

    private static func placeSingular(_ i: Int) -> String {
        let sv = ["ental", "tiotal", "hundratal", "tusental", "tiotusental", "hundratusental"]
        let en = ["one", "ten", "hundred", "thousand", "ten thousand", "hundred thousand"]
        return i < sv.count ? L(sv[i], en[i]) : L("steg", "step")
    }

    private static func cells(_ s: String, _ style: Cell.Style) -> [Cell] { s.map { Cell(text: String($0), style: style) } }

    /// Rader i en uppställning: varje rad lika bred, siffrorna högerställda.
    private struct Grid {
        var width: Int
        var rows: [[Cell]]
        init(width: Int, rows: Int) {
            self.width = width
            self.rows = Array(repeating: Array(repeating: Cell(text: " "), count: width), count: rows)
        }
        /// Kolumn räknat från höger (0 = ental).
        mutating func set(_ row: Int, fromRight col: Int, _ text: String, _ style: Cell.Style = .normal) {
            let c = width - 1 - col
            guard c >= 0, row < rows.count else { return }
            rows[row][c] = Cell(text: text, style: style)
        }
        mutating func number(_ row: Int, _ n: Int, shift: Int = 0, style: Cell.Style = .normal) {
            for (i, d) in digits(n).reversed().enumerated() { set(row, fromRight: i + shift, "\(d)", style) }
        }
        mutating func line(_ row: Int) { for c in 0..<width { rows[row][c] = Cell(text: "─", style: .line) } }
        mutating func style(_ row: Int, fromRight col: Int, _ style: Cell.Style) {
            let c = width - 1 - col
            guard c >= 0, row < rows.count, rows[row][c].text != " " else { return }
            rows[row][c].style = style
        }
        mutating func clearFocus() {
            for r in rows.indices { for c in rows[r].indices where rows[r][c].style == .focus { rows[r][c].style = .normal } }
        }
    }

    private static func addition(_ a: Int, _ b: Int) -> [Frame] {
        let da = Array(digits(a).reversed()), db = Array(digits(b).reversed())
        let columns = max(da.count, db.count)
        let width = columns + 2
        var g = Grid(width: width, rows: 5)  // minnessiffror, a, +b, linje, svar
        g.number(1, a); g.number(2, b); g.set(2, fromRight: width - 1, "+"); g.line(3)
        let title = "\(a) + \(b)"
        var frames = [Frame(title: title, rows: g.rows, speech: L(
            "Vi ställer upp talen under varandra, med ental under ental och tiotal under tiotal. Vi börjar längst till höger.",
            "We line the numbers up, ones under ones and tens under tens. We start on the right."))]
        var carry = 0
        for i in 0..<columns {
            let x = i < da.count ? da[i] : 0, y = i < db.count ? db[i] : 0
            let sum = x + y + carry
            g.clearFocus()
            g.style(1, fromRight: i, .focus); g.style(2, fromRight: i, .focus)
            g.set(4, fromRight: i, "\(sum % 10)", .focus)
            var parts = carry > 0 ? "\(x) \(L("plus", "plus")) \(y) \(L("plus", "plus")) \(carry) \(L("i minnet", "carried"))" : "\(x) \(L("plus", "plus")) \(y)"
            if i >= da.count || i >= db.count { parts = carry > 0 ? "\(x + y) \(L("plus", "plus")) \(carry) \(L("i minnet", "carried"))" : "\(x + y)" }
            var speech = L("\(place(i)): \(parts) är \(sum).", "\(place(i)): \(parts) is \(sum).")
            carry = sum / 10
            if carry > 0 {
                if i + 1 < columns {
                    g.set(0, fromRight: i + 1, "\(carry)", .carry)
                    speech += L(" Vi skriver \(sum % 10) och lägger \(carry) i minnet ovanför \(place(i + 1).lowercased()).",
                                " We write \(sum % 10) and carry \(carry) above \(place(i + 1).lowercased()).")
                } else {
                    g.set(4, fromRight: i + 1, "\(carry)", .focus)
                    speech += L(" Vi skriver \(sum % 10), och ettan längst fram.", " We write \(sum % 10), and the \(carry) in front.")
                    carry = 0
                }
            } else if i > 0 || columns == 1 {
                speech += ""
            }
            frames.append(Frame(title: title, rows: g.rows, speech: speech))
        }
        g.clearFocus()
        for c in 0..<width where g.rows[4][c].text != " " { g.rows[4][c].style = .result }
        frames.append(Frame(title: title, rows: g.rows, speech: L("Svaret är \(a + b).", "The answer is \(a + b).")))
        return frames
    }

    // MARK: Uppställning: subtraktion med växling

    private static func subtraction(_ a: Int, _ b: Int) -> [Frame] {
        if b > a {
            var frames = subtraction(b, a)
            let title = "\(a) − \(b)"
            frames.insert(Frame(title: title, rows: [cells(title, .normal)], speech: L(
                "Det andra talet är större än det första, så svaret blir negativt. Vi räknar \(b) minus \(a) och sätter ett minustecken framför.",
                "The second number is bigger, so the answer is negative. We work out \(b) minus \(a) and put a minus sign in front.")), at: 0)
            if var last = frames.last {
                last.speech = L("Svaret är minus \(b - a).", "The answer is minus \(b - a).")
                last.title = title
                frames[frames.count - 1] = last
            }
            return frames
        }
        var top = Array(digits(a).reversed())
        let db = Array(digits(b).reversed())
        let columns = top.count
        let width = columns + 2
        var g = Grid(width: width, rows: 5)  // växlade siffror, a, −b, linje, svar
        g.number(1, a); g.number(2, b); g.set(2, fromRight: width - 1, "−"); g.line(3)
        let title = "\(a) − \(b)"
        var frames = [Frame(title: title, rows: g.rows, speech: L(
            "Vi ställer upp talen under varandra, med ental under ental. Vi börjar längst till höger, med entalen.",
            "We line the numbers up, ones under ones. We start on the right, with the ones."))]
        for i in 0..<columns {
            let y = i < db.count ? db[i] : 0
            g.clearFocus()
            g.style(1, fromRight: i, .focus); g.style(2, fromRight: i, .focus)
            var speech: String
            if top[i] < y {
                // Växla: låna från närmaste kolumn till vänster som inte är noll.
                var j = i + 1
                while j < columns && top[j] == 0 { j += 1 }
                top[j] -= 1
                g.style(1, fromRight: j, .strike); g.set(0, fromRight: j, "\(top[j])", .carry)
                for k in (i + 1)..<j { top[k] = 9; g.style(1, fromRight: k, .strike); g.set(0, fromRight: k, "9", .carry) }
                let before = top[i]
                top[i] += 10
                g.style(1, fromRight: i, .strike); g.set(0, fromRight: i, "\(top[i])", .carry)
                if j > i + 1 {
                    // Nollor emellan: växla genom dem, ett steg i taget.
                    let chain = ((i + 1)...j).reversed().map { k in L("ett \(placeSingular(k)) blir tio \(placeSingular(k - 1))", "one \(placeSingular(k)) becomes ten \(placeSingular(k - 1))s") }
                    speech = L("\(place(i)): \(before) minus \(y) går inte, och det står nollor närmast till vänster. Vi växlar från \(place(j).lowercased()): \(chain.joined(separator: ", ")). Nu blir det \(top[i]) minus \(y), som är \(top[i] - y).",
                               "\(place(i)): \(before) minus \(y) doesn't work, and there are zeros to the left. We exchange from \(place(j).lowercased()): \(chain.joined(separator: ", ")). Now it's \(top[i]) minus \(y), which is \(top[i] - y).")
                    g.set(4, fromRight: i, "\(top[i] - y)", .focus)
                    frames.append(Frame(title: title, rows: g.rows, speech: speech))
                    continue
                }
                speech = L("\(place(i)): \(before) minus \(y) går inte. Vi växlar ett \(placeSingular(i + 1)) till tio \(placeSingular(i)), så det blir \(top[i]) minus \(y), som är \(top[i] - y).",
                           "\(place(i)): \(before) minus \(y) doesn't work. We exchange one \(placeSingular(i + 1)) for ten \(placeSingular(i))s, so it's \(top[i]) minus \(y), which is \(top[i] - y).")
            } else if i >= db.count {
                // Inget att dra bort i den här kolumnen.
                if top[i] == 0 && i == columns - 1 { continue }  // en nolla längst fram skrivs inte
                speech = L("\(place(i)): det finns inget att dra bort, så \(top[i]) står kvar.", "\(place(i)): there's nothing to subtract, so \(top[i]) stays.")
            } else {
                speech = L("\(place(i)): \(top[i]) minus \(y) är \(top[i] - y).", "\(place(i)): \(top[i]) minus \(y) is \(top[i] - y).")
            }
            g.set(4, fromRight: i, "\(top[i] - y)", .focus)
            frames.append(Frame(title: title, rows: g.rows, speech: speech))
        }
        g.clearFocus()
        // Inledande nollor i svaret tas bort.
        let result = a - b
        for c in 0..<width { g.rows[4][c] = Cell(text: " ") }
        g.number(4, result, style: .result)
        frames.append(Frame(title: title, rows: g.rows, speech: L(
            "Svaret är \(result). Du kan kontrollera med plus: \(result) plus \(b) är \(a).",
            "The answer is \(result). You can check with plus: \(result) plus \(b) is \(a).")))
        return frames
    }

    // MARK: Uppställning: multiplikation

    private static func multiplication(_ x: Int, _ y: Int) -> [Frame] {
        // Det längre talet överst.
        let (a, b) = digits(x).count >= digits(y).count ? (x, y) : (y, x)
        let title = "\(x) · \(y)"
        let product = a * b
        let db = Array(digits(b).reversed())
        let width = max(digits(product).count, digits(a).count + 1) + 1
        if db.count == 1 {
            let da = Array(digits(a).reversed())
            var g = Grid(width: width, rows: 5)  // minnessiffror, a, ·b, linje, svar
            g.number(1, a); g.number(2, b); g.set(2, fromRight: width - 1, "·"); g.line(3)
            var frames = [Frame(title: title, rows: g.rows, speech: L(
                "Vi ställer upp med det större talet överst och multiplicerar \(b) med en siffra i taget, från höger.",
                "We put the bigger number on top and multiply each digit by \(b), from the right."))]
            var carry = 0
            for i in 0..<da.count {
                let p = da[i] * b + carry
                g.clearFocus()
                g.style(1, fromRight: i, .focus); g.style(2, fromRight: 0, .focus)
                var speech = L("\(place(i)): \(b) gånger \(da[i]) är \(da[i] * b)", "\(place(i)): \(b) times \(da[i]) is \(da[i] * b)")
                if carry > 0 { speech += L(", plus \(carry) i minnet blir \(p)", ", plus \(carry) carried makes \(p)") }
                speech += "."
                carry = p / 10
                if i == da.count - 1 {
                    g.number(4, p, shift: i, style: .focus)
                    if p >= 10 { speech += L(" Det är sista siffran, så vi skriver hela \(p).", " That's the last digit, so we write all of \(p).") }
                } else {
                    g.set(4, fromRight: i, "\(p % 10)", .focus)
                    if carry > 0 {
                        g.set(0, fromRight: i + 1, "\(carry)", .carry)
                        speech += L(" Vi skriver \(p % 10) och lägger \(carry) i minnet.", " We write \(p % 10) and carry \(carry).")
                    }
                }
                frames.append(Frame(title: title, rows: g.rows, speech: speech))
            }
            g.clearFocus()
            for c in 0..<width { g.rows[4][c] = Cell(text: " ") }
            g.number(4, product, style: .result)
            frames.append(Frame(title: title, rows: g.rows, speech: L("Svaret är \(product).", "The answer is \(product).")))
            return frames
        }
        // Flersiffrig: en rad per siffra i det nedre talet, sedan addition.
        let partialRows = db.count
        var g = Grid(width: width, rows: 4 + partialRows + 1)  // a, ·b, linje, delprodukter…, linje, svar
        g.number(0, a); g.number(1, b); g.set(1, fromRight: width - 1, "·"); g.line(2)
        var frames = [Frame(title: title, rows: g.rows, speech: L(
            "Vi multiplicerar det övre talet med en siffra i taget i det nedre talet, och lägger sedan ihop raderna.",
            "We multiply the top number by one digit of the bottom number at a time, then add the rows."))]
        for (i, d) in db.enumerated() {
            let p = a * d
            g.clearFocus()
            g.style(1, fromRight: i, .focus)
            for k in 0..<digits(a).count { g.style(0, fromRight: k, .focus) }
            for k in 0..<i { g.set(3 + i, fromRight: k, "0", .dim) }
            g.number(3 + i, p, shift: i, style: .focus)
            let speech: String
            if i == 0 {
                speech = L("Först \(d) gånger \(a), det är \(p).", "First \(d) times \(a), which is \(p).")
            } else {
                let value = d * Int(pow(10, Double(i)))
                speech = L("Sedan siffran \(d), som står på \(placeSingular(i))splatsen och alltså betyder \(value). \(d) gånger \(a) är \(p). Vi skriver \(i == 1 ? "en nolla" : "\(i) nollor") längst till höger först, så raden blir \(p * Int(pow(10, Double(i)))).",
                           "Next the digit \(d), in the \(placeSingular(i))s place, so it means \(value). \(d) times \(a) is \(p). We write \(i == 1 ? "a zero" : "\(i) zeros") on the right first, so the row is \(p * Int(pow(10, Double(i)))).")
            }
            frames.append(Frame(title: title, rows: g.rows, speech: speech))
        }
        g.clearFocus()
        g.line(3 + partialRows)
        g.number(4 + partialRows, product, style: .result)
        let parts = db.enumerated().map { String(a * $0.element * Int(pow(10, Double($0.offset)))) }
        frames.append(Frame(title: title, rows: g.rows, speech: L(
            "Till sist lägger vi ihop raderna: \(parts.joined(separator: " plus ")) är \(product). Svaret är \(product).",
            "Finally we add the rows: \(parts.joined(separator: " plus ")) is \(product). The answer is \(product).")))
        return frames
    }

    // MARK: Liggande stolen

    private static func division(_ a: Int, _ b: Int) -> [Frame] {
        let title = "\(a) / \(b)"
        let da = digits(a)
        let n = da.count
        let divisor = "│ \(b)"
        let width = n + 1 + divisor.count   // en kolumn för minustecken, siffrorna, sedan stolen och nämnaren
        var rows: [[Cell]] = []
        func blank() -> [Cell] { Array(repeating: Cell(text: " "), count: width) }
        // Rad 0: kvoten. Rad 1: linjen över täljaren. Rad 2: täljaren och nämnaren.
        var quotientRow = blank()
        var lineRow = blank()
        for c in 1...(n + 1) { lineRow[c] = Cell(text: "─", style: .line) }
        var dividendRow = blank()
        for (i, d) in da.enumerated() { dividendRow[1 + i] = Cell(text: "\(d)") }
        for (k, ch) in divisor.enumerated() { dividendRow[1 + n + k] = Cell(text: String(ch), style: ch == "│" ? .line : .normal) }
        rows = [quotientRow, lineRow, dividendRow]
        var frames = [Frame(title: title, rows: rows, speech: L(
            "Vi delar med liggande stolen. Täljaren \(a) står till vänster och nämnaren \(b) till höger. Vi delar en siffra i taget, från vänster.",
            "We use long division. \(a) is on the left and \(b) on the right. We divide one digit at a time, from the left."))]
        // Steg för steg.
        var index = 0
        var current = da[0]
        while current < b && index < n - 1 { index += 1; current = current * 10 + da[index] }
        var quotient = 0
        while true {
            let q = current / b
            let sub = q * b
            let rest = current - sub
            quotient = quotient * 10 + q
            quotientRow[1 + index] = Cell(text: "\(q)", style: .focus)
            // Subtraktionsrad högerställd under aktuell siffra.
            var subRow = blank()
            let subDigits = digits(sub)
            for (k, d) in subDigits.reversed().enumerated() { subRow[1 + index - k] = Cell(text: "\(d)", style: .focus) }
            subRow[max(0, 1 + index - subDigits.count)] = Cell(text: "−", style: .focus)
            var underline = blank()
            for k in 0..<max(subDigits.count, digits(current).count) { underline[1 + index - k] = Cell(text: "─", style: .line) }
            var restRow = blank()
            for (k, d) in digits(rest).reversed().enumerated() { restRow[1 + index - k] = Cell(text: "\(d)", style: .focus) }
            for r in rows.indices { for c in rows[r].indices where rows[r][c].style == .focus { rows[r][c].style = .normal } }
            rows[0] = quotientRow
            rows.append(contentsOf: [subRow, underline, restRow])
            var speech = L("Hur många gånger går \(b) i \(current)? \(q == 1 ? "En gång" : "\(q) gånger"), för \(q) gånger \(b) är \(sub). Vi skriver \(q) ovanför och drar bort: \(current) minus \(sub) är \(rest).",
                           "How many times does \(b) go into \(current)? \(q) times, because \(q) times \(b) is \(sub). We write \(q) on top and subtract: \(current) minus \(sub) is \(rest).")
            if index + 1 < n {
                index += 1
                let next = da[index]
                current = rest * 10 + next
                // Flytta ner nästa siffra till restraden.
                rows[rows.count - 1][1 + index] = Cell(text: "\(next)", style: .focus)
                speech += L(" Vi flyttar ner nästa siffra, \(next), och får \(current).", " We bring down the next digit, \(next), and get \(current).")
                frames.append(Frame(title: title, rows: rows, speech: speech))
            } else {
                frames.append(Frame(title: title, rows: rows, speech: speech))
                for r in rows.indices { for c in rows[r].indices where rows[r][c].style == .focus { rows[r][c].style = .normal } }
                for c in rows[0].indices where rows[0][c].text != " " { rows[0][c].style = .result }
                let end = rest == 0
                    ? L("Det blir ingenting över. Svaret är \(quotient).", "Nothing is left over. The answer is \(quotient).")
                    : L("Det blir \(rest) över. Svaret är \(quotient), med resten \(rest). Som decimaltal blir det ungefär \(Number.make((Double(a) / Double(b) * 100).rounded() / 100).text).",
                        "\(rest) is left over. The answer is \(quotient), remainder \(rest). As a decimal that's about \(Number.make((Double(a) / Double(b) * 100).rounded() / 100).text).")
                frames.append(Frame(title: title, rows: rows, speech: end))
                break
            }
        }
        return frames
    }

    // MARK: Prioriteringsordning

    private static func order(_ tokens: [Token]) throws -> [Frame] {
        var list = tokens
        let title = text(tokens)
        var lines: [[Cell]] = [cells(title, .normal)]
        let hasParens = tokens.contains(.open)
        let hasBoth = tokens.contains { if case .op(let o) = $0 { return o.precedence == 2 }; return false }
            && tokens.contains { if case .op(let o) = $0 { return o.precedence == 1 }; return false }
        var intro = L("Vi räknar ett steg i taget.", "We work one step at a time.")
        if hasParens { intro += L(" Först det som står inom parentes.", " First whatever is inside brackets.") }
        if hasBoth { intro += L(" Gånger och delat räknas före plus och minus.", " Multiplication and division come before addition and subtraction.") }
        var frames = [Frame(title: title, rows: lines, speech: intro)]
        while list.count > 1 {
            guard let step = nextStep(in: list) else { throw MathError(message: "Kan inte tolka talet.") }
            list = step.result
            for r in lines.indices { for c in lines[r].indices where lines[r][c].style == .focus { lines[r][c].style = .normal } }
            let line = "= " + text(list)
            lines.append(list.count == 1 ? cells(line, .result) : cells(line, .focus))
            let speech = L("\(step.a.text) \(step.op.word) \(step.b.text) är \(step.value.text).", "\(step.a.text) \(step.op.word) \(step.b.text) is \(step.value.text).")
                + (list.count == 1 ? L(" Svaret är \(step.value.text).", " The answer is \(step.value.text).")
                                   : L(" Nu står det \(text(list)).", " Now we have \(text(list))."))
            frames.append(Frame(title: title, rows: lines, speech: speech))
        }
        return frames
    }
}
