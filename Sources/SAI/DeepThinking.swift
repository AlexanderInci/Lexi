import Foundation

/// Den stora hjärnan: en större öppen modell (MLX) som Lexi använder för svåra frågor.
/// Lätta frågor går som förut till den lilla, snabba modellen. Den stora laddas ner i bakgrunden
/// första gången en svår fråga kommer, och ligger sedan kvar på datorn.
enum DeepThinking {
    /// Största modell som får plats bredvid allt annat:
    /// - 32 GB eller mer: Gemma 4, en blandmodell (26B, 4B aktiva).
    /// - 24 GB: gpt-oss-20b från OpenAI (cirka 12 GB), en blandmodell (21B, cirka 3,6B aktiva): stor men snabb.
    /// - Mindre: Qwen3.5-9B (cirka 6 GB).
    static var modelID: String {
        let gigabytes = ProcessInfo.processInfo.physicalMemory / 1_073_741_824
        if gigabytes >= 32 { return "mlx-community/gemma-4-26b-a4b-it-4bit" }
        if gigabytes >= 24 { return "mlx-community/gpt-oss-20b-MXFP4-Q8" }
        return "mlx-community/Qwen3.5-9B-4bit"
    }

    /// Stora hjärnor som Lexi kan ha laddat ner förut, med en annan version eller mer minne.
    /// Avinstallationen tar bort dem också.
    static let earlierModelIDs = ["mlx-community/gemma-3-12b-it-4bit", "mlx-community/gemma-4-26b-a4b-it-4bit",
                                  "mlx-community/gpt-oss-20b-MXFP4-Q8", "mlx-community/Qwen3.5-9B-4bit"]

    enum State { case notStarted, loading, ready, failed }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var state: State = .notStarted
    nonisolated(unsafe) private static var loaded: MLXBrain?

    nonisolated(unsafe) private static var announced = false
    /// True första gången: då berättar Lexi att den hämtar den stora hjärnan.
    static func announceDownloadOnce() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if announced { return false }
        announced = true
        return true
    }

    static var current: State { lock.lock(); defer { lock.unlock() }; return state }

    /// Den stora hjärnan om den är redo, annars nil.
    static var brain: Brain? {
        lock.lock(); defer { lock.unlock() }
        return state == .ready ? loaded : nil
    }

    /// Startar nedladdning och inläsning i bakgrunden, en gång.
    static func prepareInBackground() {
        if SAIFolders.dryRun { print("  [torrkörning] hämtar inte den stora hjärnan"); return }
        lock.lock()
        guard state == .notStarted || state == .failed else { lock.unlock(); return }
        state = .loading
        lock.unlock()
        Task.detached(priority: .utility) {
            let candidate = MLXBrain(modelID: modelID)
            do {
                try await candidate.prepare()
                lock.lock(); loaded = candidate; state = .ready; lock.unlock()
                print("(Den stora hjärnan är redo: \(modelID))")
            } catch {
                lock.lock(); state = .failed; lock.unlock()
                print("(Kunde inte ladda den stora hjärnan: \(error.localizedDescription))")
            }
        }
    }

    /// Startar den stora hjärnan direkt om den redan finns nedladdad, så att den är redo när den behövs.
    static func warmUpIfDownloaded() {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/huggingface/hub/models--" + modelID.replacingOccurrences(of: "/", with: "--"))
        if FileManager.default.fileExists(atPath: folder.path) { prepareInBackground() }
    }

    // MARK: - Svåra frågor

    private static let hardWords = [
        "varför", "förklara", "jämför", "skillnaden", "skillnad mellan", "räkna ut", "beräkna", "analysera",
        "vad är bäst", "vilken är bäst", "vilket är bäst", "för- och nackdelar", "fördelar", "nackdelar",
        "hur fungerar", "hur funkar", "vad tycker du", "ska jag", "borde jag", "rekommendera", "gör en plan", "planera en", "planera min",
        "sammanfatta", "strategi", "resonera", "hur kan jag", "vad händer om", "hjälp mig förstå", "tänk igenom",
        "utvärdera", "argument", "hur mycket blir", "procent", "lös problemet", "lösa problemet",
        "why", "explain", "compare", "difference between", "calculate", "analyze", "analyse", "what's best",
        "which is best", "pros and cons", "advantages", "disadvantages", "how does", "what do you think",
        "should i", "recommend", "make a plan", "summarize", "strategy", "how can i", "what happens if", "help me understand",
        "think through", "evaluate", "percent", "solve",
    ]

    /// Kommandon som är enkla att utföra, även om de är långa.
    private static let actionStarts = ["boka", "skicka", "öppna", "lägg", "påminn", "spela", "pausa", "ta bort",
                                       "släng", "skriv", "mejla", "ring", "kom ihåg", "glöm", "visa", "starta",
                                       "book", "send", "open", "add", "remind", "play", "pause", "delete", "write",
                                       "email", "call", "remember", "forget", "show", "start"]

    static func isHard(_ said: String) -> Bool {
        let text = said.lowercased()
        if actionStarts.contains(where: { text.hasPrefix($0) }) { return false }
        let words = text.split(separator: " ").count
        return words >= 25 || hardWords.contains(where: { text.contains($0) })
    }
}
