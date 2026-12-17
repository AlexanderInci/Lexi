import Foundation
import FoundationModels
import HuggingFace
import MLXFoundationModels
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// En öppen modell som körs med MLX direkt på datorns grafikprocessor.
/// Det här är hjärnan som Lexi kan träna vidare (LoRA), till skillnad från Apples modell.
final class MLXBrain: Brain {
    static let defaultModel = "mlx-community/gemma-4-e4b-it-4bit"

    let name: String
    private let model: MLXLanguageModel

    init(modelID: String = MLXBrain.defaultModel) {
        name = "MLX (\(modelID))"
        model = #huggingFaceLanguageModel(configuration: ModelConfiguration(id: modelID))
    }

    /// Laddar ner modellen första gången och läser in den i minnet.
    func prepare() async throws {
        print("Laddar modellen (första gången laddas den ner, det kan ta några minuter)…")
        let start = Date()
        try await model.preload()
        print(String(format: "Modellen är redo efter %.0f sekunder.", Date().timeIntervalSince(start)))
    }

    func next(system: String, conversation: String) async throws -> String {
        // gpt-oss gör ibland ett eget funktionsanrop i stället för att skriva JSON. MLX tar bort sådana anrop,
        // så svaret blir tomt. Försök då igen och påminn om att svaret ska vara text.
        let reminder = "\n\n(Skriv svaret som JSON-text i ditt slutsvar. Gör inga funktionsanrop.)"
        for attempt in 0..<2 {
            let session = LanguageModelSession(model: model, instructions: system)
            let answer = try await session.respond(to: attempt == 0 ? conversation : conversation + reminder).content
            if !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return answer }
            if Task.isCancelled { break }
        }
        return ""
    }
}
