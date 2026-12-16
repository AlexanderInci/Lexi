import AppKit
import Foundation
import ServiceManagement

/// Avinstallation: tar bort allt SAI har fått och lämnat efter sig, och sist appen själv.
/// macOS säger inte till en app som dras till papperskorgen, så det här är sättet att städa ordentligt.
/// Allt flyttas till papperskorgen, inget raderas för gott.
enum Uninstall {
    /// Satt av röstkommandot; huvudslingan ställer frågorna när svaret är uppläst.
    nonisolated(unsafe) static var requested = false

    /// Det som kan raderas om användaren vill: data som SAI har skapat.
    static var dataItems: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var items = [
            SAIFolders.root,                                                     // minne och schema
            home.appendingPathComponent("Library/Logs/SAI"),                     // loggar
        ]
        // De nedladdade hjärnorna (MLX-modeller).
        for model in [DeepThinking.modelID, MLXBrain.defaultModel] {
            items.append(home.appendingPathComponent(".cache/huggingface/hub/models--" + model.replacingOccurrences(of: "/", with: "--")))
        }
        return items.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Gör avinstallationen. Returnerar en mening om vad som gjordes. Avslutar sedan appen.
    static func perform(deleteData: Bool) -> String {
        var done: [String] = []
        let bundle = Bundle.main.bundleIdentifier ?? "se.sai.assistant"
        if SAIFolders.dryRun {
            print("  [torrkörning] tccutil reset All \(bundle), inloggning av, data: \(deleteData ? dataItems.map(\.path) : []), app: \(Bundle.main.bundleURL.path)")
            return "Klart (torrkörning)."
        }

        // 1. Alla tillstånd: mikrofon, taligenkänning, kalender, kontakter, Tillgänglighet, filer, Automatisering.
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "All", bundle]
        reset.standardOutput = FileHandle.nullDevice
        reset.standardError = FileHandle.nullDevice
        if (try? reset.run()) != nil {
            reset.waitUntilExit()
            if reset.terminationStatus == 0 { done.append("alla tillstånd") }
        }

        // 2. Starta vid inloggning.
        if SMAppService.mainApp.status != .notRegistered {
            try? SMAppService.mainApp.unregister()
            done.append("start vid inloggning")
        }

        // 3. Data, bara om användaren sa ja.
        if deleteData {
            for item in dataItems { try? FileManager.default.trashItem(at: item, resultingItemURL: nil) }
            UserDefaults.standard.removePersistentDomain(forName: bundle)
            done.append("minne, schema, hjärnor och inställningar")
        }

        // 4. Appen själv: till papperskorgen (går bra även medan den körs).
        if (try? FileManager.default.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil)) != nil {
            done.append("appen")
        }
        let list = done.count > 1 ? done.dropLast().joined(separator: ", ") + " och " + done.last! : (done.first ?? "inget")
        return "Jag har tagit bort \(list). Allt ligger i papperskorgen. Hej då!"
    }

    /// Röstkommandot "SAI, avinstallera dig".
    static var tool: Tool {
        Tool(name: "uninstall_sai",
             description: "Avinstallerar SAI: tar bort alla tillstånd i macOS, start vid inloggning och appen, och om användaren vill även SAI:s data. Använd bara när användaren uttryckligen ber om att avinstallera eller ta bort SAI.",
             arguments: "{}",
             risky: false, speaksResult: true) { _ in
            requested = true
            return "Okej."
        }
    }

    // MARK: - Från menyraden

    /// "Avinstallera SAI…" i menyraden: en vanlig dialogruta med val för data.
    @MainActor
    static func fromMenu() {
        StageController.setVisible(false)
        let alert = NSAlert()
        alert.messageText = "Avinstallera SAI?"
        alert.informativeText = "SAI tar bort alla tillstånd den har fått i macOS (mikrofon, kalender, kontakter, Tillgänglighet, Full diskåtkomst, Automatisering), slutar starta vid inloggning och flyttar appen till papperskorgen."
        let checkbox = NSButton(checkboxWithTitle: "Radera även minne, schema, loggar och nedladdade hjärnor", target: nil, action: nil)
        checkbox.state = .off
        alert.accessoryView = checkbox
        alert.addButton(withTitle: "Avinstallera")
        alert.addButton(withTitle: "Avbryt")
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else {
            StageController.setVisible(true)
            return
        }
        let message = perform(deleteData: checkbox.state == .on)
        print("SAI: \(message)")
        exit(0)
    }
}
