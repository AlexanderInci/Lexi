import Foundation

/// Väckningsordet: SAI gör bara något när användaren säger "SAI". Efter ett svar är SAI vaken en
/// kort stund, så att man kan fortsätta samtalet utan att säga "SAI" igen.
enum WakeWord {
    /// Hur taligenkänningen kan skriva "SAI" (den hjälps också på traven med contextualStrings).
    static var spellings: Set<String> {
        // På engelska är "say" ett vanligt ord och räknas inte överallt.
        Prefs.language == .en ? ["sai", "saj", "saï", "sci"] : ["sai", "saj", "sajj", "sei", "say", "saï", "sae"]
    }

    /// Så hör Apples taligenkänning ofta "SAI" (uppmätt med --transcribe). De är vanliga ord, så de
    /// räknas bara när de kommer först, eventuellt efter "hej".
    static var misheard: Set<String> {
        Prefs.language == .en ? ["sigh", "psy", "psi", "say", "side", "sy", "thai", "tai", "zai", "siri", "sky", "sci-fi"]
                              : ["sa", "siri", "sari", "sally", "salig", "sorry", "sajt", "sigh", "psy", "zai", "thai", "tai"]
    }

    /// Ord som gärna sägs före väckningsordet och inte hör till själva frågan.
    private static let greetings: Set<String> = ["hej", "hallå", "okej", "ok", "du", "hörru", "hörrudu", "kära",
                                                 "hey", "hi", "hello", "okay", "oh", "dear"]

    /// Delar upp det som sades: sades "SAI", och vad är resten?
    /// "Hej SAI, vad är klockan?" -> (true, "vad är klockan?")
    static func split(_ text: String) -> (called: Bool, rest: String) {
        var words = text.split(separator: " ").map(String.init)
        // "S A I" som tre bokstäver.
        for i in 0..<max(0, words.count - 2) {
            if [words[i], words[i + 1], words[i + 2]].map(normalized) == ["s", "a", "i"] {
                words.replaceSubrange(i...(i + 2), with: ["SAI"])
                break
            }
        }
        let firstReal = words.firstIndex(where: { !greetings.contains(normalized($0)) })
        guard let index = words.firstIndex(where: { spellings.contains(normalized($0)) })
                ?? firstReal.flatMap({ misheard.contains(normalized(words[$0])) ? $0 : nil }) else {
            return (false, text)
        }
        var before = Array(words[..<index])
        while let last = before.last, greetings.contains(normalized(last)) { before.removeLast() }
        let rest = (before + words[(index + 1)...])
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",.!?;:")))
        return (true, rest.prefix(1).uppercased() + rest.dropFirst())
    }

    static func contains(_ text: String) -> Bool { split(text).called }

    /// "SAI, jag behöver din hjälp": ett rop utan uppgift. Då svarar SAI "Med vadå?".
    static func isHelpCall(_ text: String) -> Bool {
        var phrase = text.lowercased().components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
        for tail in [" med en sak", " med något", " en sak", " nu", " tack", " är du snäll", " lite",
                     " with something", " please", " now"] where phrase.hasSuffix(tail) {
            phrase = String(phrase.dropLast(tail.count))
        }
        return ["jag behöver din hjälp", "jag behöver hjälp", "behöver din hjälp", "jag behöver dig",
                "kan du hjälpa mig", "kan du hjälpa till", "hjälp mig", "hjälp", "är du där", "hallå",
                "hör du mig", "jag vill ha hjälp", "du",
                "i need your help", "i need help", "i need you", "can you help me", "help me", "help",
                "are you there", "hello", "can you hear me", "i want some help"].contains(phrase)
    }

    private static func normalized(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: CharacterSet.letters.inverted)
    }

    /// "Tack!", "tack så mycket", "okej tack": ett avslut som inte behöver något svar.
    static func isThanks(_ text: String) -> Bool {
        let words = text.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        guard !words.isEmpty, words.count <= 5 else { return false }
        let filler: Set<String> = ["tack", "tackar", "tusen", "så", "mycket", "okej", "ok", "bra", "toppen", "perfekt",
                                   "jättebra", "snällt", "schyst", "schysst", "då", "för", "hjälpen", "det",
                                   "thank", "thanks", "you", "much", "very", "great", "okay", "cheers", "a", "lot",
                                   "that", "s", "good", "the", "help", "perfect", "awesome"]
        return words.contains(where: { $0.hasPrefix("tack") || $0.hasPrefix("thank") || $0 == "cheers" })
            && words.allSatisfy { filler.contains($0) }
    }
}
