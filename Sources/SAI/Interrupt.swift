import Foundation

/// Avbrott: användaren sa "Lexi, avbryt" medan Lexi tänkte, lade till något, eller uppgiften tog för lång tid.
/// Agenten och verktygen kollar flaggan och slutar så fort de kan.
enum Interrupt {
    enum Reason { case user, timeout, addition }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var reason: Reason?
    nonisolated(unsafe) private static var started = false
    nonisolated(unsafe) private static var added = ""

    static func reset() {
        lock.lock(); reason = nil; started = false; added = ""; lock.unlock()
        taskLimit = 90
    }
    static func request(_ why: Reason) { lock.lock(); if reason == nil { reason = why }; lock.unlock() }
    static var current: Reason? { lock.lock(); defer { lock.unlock() }; return reason }
    static var requested: Bool { current != nil }

    /// Lexi har börjat svara eller göra något (inte bara tänka). Då går det inte längre att börja om
    /// med ett tillägg: ett mejl kunde annars skickas två gånger. Tillägget blir i stället nästa fråga.
    static func markStarted() { lock.lock(); started = true; lock.unlock() }
    static var hasStarted: Bool { lock.lock(); defer { lock.unlock() }; return started }

    /// Det användaren lade till medan Lexi tänkte.
    static func setAddition(_ text: String) { lock.lock(); added = text; lock.unlock() }
    static var addition: String { lock.lock(); defer { lock.unlock() }; return added }

    /// Längsta tid en uppgift får ta innan Lexi ger upp och säger det.
    /// Den stora hjärnan får mer tid (sätts av agenten).
    nonisolated(unsafe) static var taskLimit: TimeInterval = 90

    /// Fraser som betyder "jag vill lägga till något" när de kommer först i meningen.
    static let additionStarts = [
        "vet du vad", "jag vill lägga till", "lägg till att", "en sak till", "förresten", "dessutom", "också",
        "och ", "jag glömde", "glömde säga", "jag menar", "nej vänta", "vänta", "just det",
        "you know what", "i want to add", "one more thing", "by the way", "also", "and ", "i forgot", "i mean", "wait",
    ]

    /// Börjar meningen som ett tillägg?
    static func looksLikeAddition(_ said: String) -> Bool {
        // Hela ord: "vänta" räknas, men inte "väntan på bussen".
        let words = said.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        let t = words.joined(separator: " ") + " "
        return additionStarts.contains(where: { t.hasPrefix($0.trimmingCharacters(in: .whitespaces) + " ") })
    }
}
