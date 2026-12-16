import Foundation

/// Väckningsordet: Lexi gör något när användaren säger "Lexi", var som helst i meningen:
/// "Lexi, vad är klockan?", "Vad är klockan Lexi?", "Kan du Lexi berätta vad som är planerat i dag?".
/// Efter ett svar är Lexi vaken i 30 sekunder, och då räcker det att användaren pratar.
enum WakeWord {
    /// Hur taligenkänningen skriver "Lexi" (den hjälps också på traven med contextualStrings). Räknas överallt.
    static let spellings: Set<String> = ["lexi", "lexie", "lexy", "lexis", "leksi", "läxi", "lexii", "lexxi", "lexi's"]

    /// Felhörningar som också är vanliga ord: räknas bara först eller sist i meningen.
    static let misheard: Set<String> = ["lexus", "lexa", "lex", "leksie", "lexit", "lexikon"]

    /// Ord som gärna sägs före namnet och inte hör till själva frågan.
    private static let greetings: Set<String> = ["hej", "hallå", "okej", "ok", "du", "hörru", "hörrudu", "kära",
                                                 "hey", "hi", "hello", "okay", "oh", "dear"]

    /// Delar upp det som sades: sades "Lexi", och vad är resten?
    /// "Hej Lexi, vad är klockan?" -> (true, "vad är klockan?"), "Vad är klockan Lexi" -> (true, "Vad är klockan")
    static func split(_ text: String) -> (called: Bool, rest: String) {
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return (false, text) }
        var index = words.firstIndex(where: { spellings.contains(normalized($0)) })
        if index == nil {
            let firstReal = words.firstIndex(where: { !greetings.contains(normalized($0)) })
            if let firstReal, misheard.contains(normalized(words[firstReal])) { index = firstReal }
            else if misheard.contains(normalized(words[words.count - 1])) { index = words.count - 1 }
        }
        guard let index else { return (false, text) }
        var before = Array(words[..<index])
        // Bara hälsningar före namnet ("Hej Lexi"): ta bort dem. Annars hör orden till frågan ("Kan du Lexi …").
        if before.allSatisfy({ greetings.contains(normalized($0)) }) { before = [] }
        let rest = (before + words[(index + 1)...])
            .joined(separator: " ")
            .replacingOccurrences(of: " ,", with: ",")
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",.!?;:")))
        return (true, rest.prefix(1).uppercased() + rest.dropFirst())
    }

    static func contains(_ text: String) -> Bool { split(text).called }

    /// "Lexi, jag behöver din hjälp": ett rop utan uppgift. Då svarar Lexi "Med vadå?".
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
