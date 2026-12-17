import AppKit
import Foundation
import ServiceManagement

/// Avinstallation: tar bort allt Lexi har fått och lämnat efter sig, och sist appen själv.
/// macOS säger inte till en app som dras till papperskorgen, så det här är sättet att städa ordentligt.
/// Allt flyttas till papperskorgen, inget raderas för gott.
enum Uninstall {
    /// Satt av röstkommandot; huvudslingan ställer frågorna när svaret är uppläst.
    nonisolated(unsafe) static var requested = false

    /// Det som kan raderas om användaren vill: data som Lexi har skapat.
    static var dataItems: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var items = [
            home.appendingPathComponent("Library/Logs/Lexi"),                     // loggar
            home.appendingPathComponent("Library/Application Support/Lexi"),      // hämtade röster
        ]
        // Minne, schema med mera i Dokument/Lexi, men inte ämnesmapparna: där ligger användarens egna filer.
        let saved = (try? FileManager.default.contentsOfDirectory(at: SAIFolders.root, includingPropertiesForKeys: nil)) ?? []
        items += saved.filter { $0.lastPathComponent != Topics.root.lastPathComponent }
        // De nedladdade hjärnorna (MLX-modeller).
        for model in Set([DeepThinking.modelID, MLXBrain.defaultModel] + DeepThinking.earlierModelIDs) {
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
            return L("Klart (torrkörning).", "Done (dry run).")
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
        if Prefs.language == .en { return "I've removed everything you asked for. It's all in the Trash. Goodbye!" }
        let list = done.count > 1 ? done.dropLast().joined(separator: ", ") + " och " + done.last! : (done.first ?? "inget")
        return "Jag har tagit bort \(list). Allt ligger i papperskorgen. Hej då!"
    }

    /// Röstkommandot "Lexi, avinstallera dig".
    static var tool: Tool {
        Tool(name: "uninstall_sai",
             description: "Avinstallerar Lexi: tar bort alla tillstånd i macOS, start vid inloggning och appen, och om användaren vill även Lexi:s data. Använd bara när användaren uttryckligen ber om att avinstallera eller ta bort Lexi.",
             arguments: "{}",
             risky: false, speaksResult: true) { _ in
            requested = true
            return "Okej."
        }
    }

    // MARK: - Från menyraden

    /// "Avinstallera Lexi…" i menyraden: en vanlig dialogruta med val för data.
    @MainActor
    static func fromMenu() {
        StageController.setVisible(false)
        let alert = NSAlert()
        alert.messageText = L("Avinstallera Lexi?", "Uninstall Lexi?")
        alert.informativeText = L("Lexi tar bort alla tillstånd den har fått i macOS (mikrofon, kalender, kontakter, Tillgänglighet, Full diskåtkomst, Automatisering), slutar starta vid inloggning och flyttar appen till papperskorgen.",
                                  "Lexi removes every permission it has in macOS (microphone, calendar, contacts, Accessibility, Full Disk Access, Automation), stops opening at login and moves the app to the Trash.")
        let checkbox = NSButton(checkboxWithTitle: L("Radera även minne, schema, loggar och nedladdade hjärnor", "Also delete memory, schedule, logs and downloaded brains"), target: nil, action: nil)
        checkbox.state = .off
        alert.accessoryView = checkbox
        alert.addButton(withTitle: L("Avinstallera", "Uninstall"))
        alert.addButton(withTitle: L("Avbryt", "Cancel"))
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else {
            StageController.setVisible(true)
            return
        }
        let message = perform(deleteData: checkbox.state == .on)
        print("Lexi: \(message)")
        exit(0)
    }
}
