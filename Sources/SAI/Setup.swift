import AppKit
import ApplicationServices
import Foundation

/// Första start: SAI guidar användaren med rösten genom tillstånden den behöver.
/// macOS kräver att användaren själv klickar för varje tillstånd. Det kan inget program hoppa över,
/// men SAI öppnar rätt ställe och väntar tills det är klart.
enum Setup {
    static func run(voice: Voice) async {
        try? SAIFolders.create()
        // Användaren behöver se Systeminställningar under guiden: dölj animationen så länge.
        StageController.setVisible(false)
        defer { StageController.setVisible(true) }

        voice.say("Välkommen till SAI. Innan vi börjar behöver jag några tillstånd från dig. Jag öppnar rätt inställning, och du klickar Tillåt eller slår på reglaget för SAI.")

        // 1. Mikrofon och taligenkänning.
        voice.say("Först mikrofonen och taligenkänningen, så att jag kan höra dig.")
        if await Ears.requestAccess() {
            voice.say("Tack, nu kan jag höra dig.")
        } else {
            voice.say("Jag fick inte tillgång till mikrofonen. Du kan slå på det senare i Systeminställningar under Integritet och säkerhet.")
        }

        // 2. Tillgänglighet: styra mus och tangentbord, t.ex. skriva text i andra program.
        if !AXIsProcessTrusted() {
            voice.say("Nu tillgänglighet, så att jag kan skriva och klicka i dina program. Slå på reglaget för SAI i fönstret som öppnas.")
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            let granted = await waitFor(seconds: 120) { AXIsProcessTrusted() }
            voice.say(granted ? "Tack, nu kan jag styra dina program." : "Jag väntar inte längre. Du kan slå på tillgänglighet senare.")
        }

        // 3. Full diskåtkomst: läsa och ordna alla filer.
        if !hasFullDiskAccess() {
            voice.say("Sist full diskåtkomst, så att jag kan hitta och ordna alla dina filer. Slå på reglaget för SAI. Om SAI inte finns i listan, klicka på plus och välj SAI i mappen Program.")
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
            let granted = await waitFor(seconds: 180) { hasFullDiskAccess() }
            voice.say(granted ? "Tack, nu kommer jag åt alla dina filer." : "Jag väntar inte längre. Du kan slå på full diskåtkomst senare. Ibland behöver jag startas om innan det gäller.")
        }

        // 4. Automation: styra Finder. macOS frågar en gång per program.
        voice.say("macOS kan nu fråga om jag får styra Finder. Klicka OK.")
        runAppleScript(#"tell application "Finder" to get name"#)

        SAIFolders.markSetupDone()
        voice.say("Klart. Mitt minne och schema sparas i mappen SAI under Dokument. Säg till exempel: kom ihåg att jag gillar kaffe, eller påminn mig om mötet klockan tre.")
    }

    /// Full diskåtkomst går inte att fråga efter direkt, så vi provar att läsa en skyddad fil.
    static func hasFullDiskAccess() -> Bool {
        let protected = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
        guard let handle = try? FileHandle(forReadingFrom: protected) else { return false }
        try? handle.close()
        return true
    }

    static func status() -> String {
        let access = [
            ("Tillgänglighet", AXIsProcessTrusted()),
            ("Full diskåtkomst", hasFullDiskAccess()),
        ]
        return access.map { "\($0.0): \($0.1 ? "ja" : "nej")" }.joined(separator: ", ")
    }

    private static func waitFor(seconds: Int, _ check: () -> Bool) async -> Bool {
        for _ in 0..<seconds {
            if check() { return true }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        return check()
    }

    private static func open(_ url: String) {
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }

    private static func runAppleScript(_ source: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
