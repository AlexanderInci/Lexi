import Foundation
import FoundationModels

/// Hjärnan: tar emot samtalet och svarar med ett JSON-steg (verktyg eller tal).
/// Protokollet är oberoende av motor, så hjärnan kan bytas (Apples modell, MLX, llama.cpp).
protocol Brain {
    var name: String { get }
    func next(system: String, conversation: String) async throws -> String
}

/// Apples inbyggda språkmodell som körs lokalt på datorn. Ingen nedladdning krävs.
struct AppleBrain: Brain {
    let name = "Apples lokala modell"

    static func availability() -> String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Apple Intelligence är avstängt. Slå på det i Systeminställningar."
        case .unavailable(.modelNotReady):
            return "Apples modell laddas fortfarande ner av macOS."
        case .unavailable(.deviceNotEligible):
            return "Den här datorn stöder inte Apples modell."
        case .unavailable:
            return "Apples modell är inte tillgänglig."
        }
    }

    func next(system: String, conversation: String) async throws -> String {
        let session = LanguageModelSession(instructions: system)
        // Kort och stadigt: svaret är ett litet JSON-steg, och en låg temperatur ger färre påhitt.
        let options = GenerationOptions(temperature: 0.3, maximumResponseTokens: 300)
        return try await session.respond(to: conversation, options: options).content
    }
}

/// Reservhjärna utan AI: känner igen några enkla svenska fraser.
/// Används för att testa slingan när ingen modell finns.
struct RuleBrain: Brain {
    let name = "regelhjärnan (ingen AI)"

    func next(system: String, conversation: String) async throws -> String {
        let lines = conversation.split(separator: "\n").map(String.init)
        // Har ett verktyg just svarat? Läs upp resultatet.
        let recent = lines.reversed().first { !$0.hasPrefix("(") } ?? ""
        if recent.hasPrefix("Verktyg:") {
            return json(["say": String(recent.dropFirst("Verktyg:".count)).trimmingCharacters(in: .whitespaces)])
        }
        let said = lines.last { $0.hasPrefix("Användare:") }.map { String($0.dropFirst("Användare:".count)) } ?? ""
        let text = said.trimmingCharacters(in: .whitespaces)
        let lower = text.lowercased()

        if ["skapat dig", "skapade dig", "gjort dig", "ligger bakom dig", "äger dig", "kommer du ifrån", "vem är du"]
            .contains(where: lower.contains) {
            return json(["say": "Jag heter Lexi och är skapad av \(Identity.creator)."])
        }
        if let name = after(["öppna ", "starta "], in: text) {
            return tool("open_app", ["name": name.capitalizedFirst])
        }
        if lower.contains("mapp") && (lower.contains("skapa") || lower.contains("gör")) {
            let name = after(["som heter ", "kallad ", "med namnet "], in: text) ?? "Ny mapp"
            return tool("create_folder", ["name": name, "location": location(lower)])
        }
        if lower.contains("vad finns") || lower.contains("visa") || lower.contains("lista") {
            return tool("list_folder", ["location": location(lower)])
        }
        if let name = after(["släng ", "radera ", "ta bort "], in: text) {
            return tool("move_to_trash", ["name": name, "location": location(lower)])
        }
        if lower.contains("klock") || lower.contains("datum") || lower.contains("vilken dag") {
            return tool("current_time", [:])
        }
        return json(["say": "Jag kör utan AI just nu och förstår bara enkla kommandon, som öppna Safari eller vad är klockan."])
    }

    private func after(_ markers: [String], in text: String) -> String? {
        let lower = text.lowercased()
        for marker in markers {
            if let range = lower.range(of: marker) {
                let offset = lower.distance(from: lower.startIndex, to: range.upperBound)
                var rest = String(text.dropFirst(offset))
                for stop in [" på skrivbordet", " i dokument", " i hämtade filer", " i hämtade", "."] {
                    if let r = rest.lowercased().range(of: stop) {
                        rest = String(rest.prefix(rest.lowercased().distance(from: rest.lowercased().startIndex, to: r.lowerBound)))
                    }
                }
                let trimmed = rest.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private func location(_ lower: String) -> String {
        if lower.contains("dokument") { return "Dokument" }
        if lower.contains("hämta") || lower.contains("nedladd") { return "Hämtade filer" }
        return "Skrivbordet"
    }

    private func tool(_ name: String, _ args: [String: String]) -> String {
        json(["tool": name, "args": args])
    }

    private func json(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
