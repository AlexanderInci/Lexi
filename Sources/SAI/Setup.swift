import AppKit
import ApplicationServices
import AVFoundation
import EventKit
import Foundation
import Speech
import Contacts
import Photos

/// Startguiden: Lexi tar alla tillstånd i en följd, så att användaren gör det en gång och sedan är klar.
/// macOS kräver att användaren själv klickar för varje tillstånd. Det kan inget program hoppa över,
/// men Lexi öppnar rätt ställe, säger vad som ska göras och går vidare så fort det är klart.
///
/// Guiden körs vid första start, med --setup, och efter en uppdatering om macOS har glömt något
/// (det händer när appen inte är signerad med ett Apple Developer-konto).
enum Setup {
    /// Program som Lexi styr med AppleScript. macOS frågar en gång per program.
    static let scriptedApps: [(name: String, bundle: String, why: String)] = [
        ("Mail", "com.apple.mail", "läsa och skicka mejl"),
        ("Anteckningar", "com.apple.Notes", "skriva anteckningar"),
        ("Finder", "com.apple.finder", "ordna filer"),
        ("Safari", "com.apple.Safari", "öppna och läsa webbsidor"),
        ("Musik", "com.apple.Music", "spela musik"),
        ("Påminnelser", "com.apple.reminders", "läsa och ändra påminnelser"),
        ("System Events", "com.apple.systemevents", "styra menyer och fönster i alla program"),
    ]

    private static let checkedBuildKey = "SAISetupCheckedBuild"

    /// Ska guiden köras nu?
    static var isNeeded: Bool {
        if !SAIFolders.setupDone { return true }
        // Efter en ny version: kolla en gång om macOS har glömt något.
        let checked = UserDefaults.standard.integer(forKey: checkedBuildKey)
        return checked != Release.build && !missing().isEmpty
    }

    // MARK: - Guiden

    static func run(voice: Voice) async {
        try? SAIFolders.create()
        defer { UserDefaults.standard.set(Release.build, forKey: checkedBuildKey) }
        let firstTime = !SAIFolders.setupDone
        let todo = missing(includeScripts: true)
        if todo.isEmpty {
            SAIFolders.markSetupDone()
            return
        }

        // Användaren behöver se Systeminställningar och macOS frågor: dölj animationen så länge.
        StageController.setVisible(false)
        defer { StageController.setVisible(true) }

        if firstTime {
            voice.say(L("Välkommen till Lexi. För att kunna arbeta i alla dina program behöver jag full åtkomst till dem. Vi tar alla tillstånd nu i en följd, så behöver du aldrig göra det igen. Det tar ett par minuter.", "Welcome to Lexi. To work in all your apps I need full access to them. We'll go through every permission now, in one go, so you never have to do it again. It takes a couple of minutes."))
        } else {
            voice.say(L("macOS har glömt några av mina tillstånd. Vi tar dem nu, det går snabbt.", "macOS has forgotten some of my permissions. Let's set them again now, it's quick."))
        }
        voice.say(L("När en fråga dyker upp klickar du Tillåt eller OK. När ett fönster öppnas slår du på reglaget för Lexi.", "When a question pops up, click Allow or OK. When a window opens, turn on the switch for Lexi."))

        // 1. Mikrofon och taligenkänning: utan dem hör Lexi ingenting.
        if todo.contains(.hearing) {
            if await Ears.requestAccess() {
                voice.say(L("Bra, nu hör jag dig.", "Good, now I can hear you."))
            } else {
                // Säg exakt vad som saknas och öppna rätt ställe.
                let micOK = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
                let speechOK = SFSpeechRecognizer.authorizationStatus() == .authorized
                print("  (mikrofon: \(micOK ? "ja" : "nej"), taligenkänning: \(speechOK ? "ja" : "nej"))")
                if !micOK {
                    voice.say(L("Jag får inte använda mikrofonen. Slå på Lexi under Mikrofon i fönstret jag öppnar.", "I'm not allowed to use the microphone. Turn on Lexi under Microphone in the window I'm opening."))
                    open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
                    _ = await waitFor(seconds: 90) { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
                }
                if !speechOK {
                    voice.say(L("Jag får inte använda taligenkänningen. Slå på Lexi under Taligenkänning i fönstret jag öppnar.", "I'm not allowed to use speech recognition. Turn on Lexi under Speech Recognition in the window I'm opening."))
                    open("x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
                    _ = await waitFor(seconds: 90) { SFSpeechRecognizer.authorizationStatus() == .authorized }
                }
            }
        }

        // 2. Mappen Dokument: där ligger Lexi:s minne och schema.
        if todo.contains(.documents) {
            voice.say(L("Nu mappen Dokument, där jag sparar mitt minne om dig. Klicka Tillåt.", "Now the Documents folder, where I keep my memory of you. Click Allow."))
            _ = canReadDocuments()  // läsförsöket får macOS att fråga
            let granted = await waitFor(seconds: 60) { canReadDocuments() }
            try? SAIFolders.create()
            voice.say(granted ? L("Tack, nu kommer jag åt mitt minne.", "Thanks, now I can reach my memory.") : L("Jag går vidare. Utan mappen Dokument kan jag inte minnas något, men full diskåtkomst löser det också.", "I'll move on. Without the Documents folder I can't remember anything, but Full Disk Access solves that too."))
        }

        // Kontakter: för att hitta mejladresser och nummer.
        if todo.contains(.contacts) {
            voice.say(L("Nu kontakterna, så att jag hittar mejladresser och telefonnummer.", "Now your contacts, so I can find email addresses and phone numbers."))
            let granted = await Task.detached { MacApps.Contacts.requestAccess() }.value
            voice.say(granted ? L("Kontakterna är klara.", "Contacts are done.") : L("Okej, då frågar jag dig efter adresser i stället.", "Okay, then I'll ask you for addresses instead."))
        }

        // Påminnelser och Bilder: full åtkomst, läsa och ändra.
        if todo.contains(.reminders) {
            let granted = await withCheckedContinuation { continuation in
                EKEventStore().requestFullAccessToReminders { ok, _ in continuation.resume(returning: ok) }
            }
            voice.say(granted ? L("Påminnelserna är klara.", "Reminders are done.") : L("Okej, då rör jag inte dina påminnelser.", "Okay, I won't touch your reminders."))
        }
        if todo.contains(.photos) {
            let status = await withCheckedContinuation { continuation in
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { continuation.resume(returning: $0) }
            }
            voice.say(status == .authorized ? L("Bilderna är klara.", "Photos are done.") : L("Okej, då rör jag inte dina bilder.", "Okay, I won't touch your photos."))
        }

        // 3. Kalender: full åtkomst, så att Lexi kan läsa, lägga till och ta bort händelser.
        if todo.contains(.calendar) {
            voice.say(L("Nu kalendern, så att jag kan se dina möten och boka nya.", "Now the calendar, so I can see your meetings and book new ones."))
            let granted = await Task.detached { CalendarAccess.requestFullAccess() }.value
            voice.say(granted ? L("Kalendern är klar.", "The calendar is done.") : L("Okej, då rör jag inte din kalender.", "Okay, I won't touch your calendar."))
        }

        // 3. Tillgänglighet: ett reglage för att läsa, klicka och skriva i alla program.
        if todo.contains(.accessibility) {
            voice.say(L("Nu tillgänglighet. Det är ett enda reglage, och det gäller alla dina program.", "Now Accessibility. It's a single switch, and it covers all your apps."))
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            let granted = await waitFor(seconds: 120) { AXIsProcessTrusted() }
            voice.say(granted ? L("Tack, nu kan jag arbeta i alla dina program.", "Thanks, now I can work in all your apps.") : L("Jag går vidare. Du kan slå på tillgänglighet senare.", "I'll move on. You can turn on Accessibility later."))
        }

        // 4. Full diskåtkomst: ett reglage för alla filer och systemmappar.
        if todo.contains(.files) {
            voice.say(L("Nu full diskåtkomst. Det är också ett enda reglage, för alla dina filer och mappar. Om Lexi inte finns i listan, dra in Lexi från mappen Program som jag öppnar bredvid. Om macOS vill avsluta och öppna mig igen, säg ja till det, så fortsätter jag efteråt.", "Now Full Disk Access. It's also a single switch, for all your files and folders. If Lexi isn't in the list, drag Lexi in from the Applications folder I'm opening next to it. If macOS wants to quit and reopen me, say yes, and I'll carry on afterwards."))
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
            await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
            let granted = await waitFor(seconds: 180) { hasFullDiskAccess() }
            voice.say(granted ? L("Tack, nu kommer jag åt alla dina filer.", "Thanks, now I can reach all your files.") : L("Jag går vidare. Ibland gäller full diskåtkomst först när jag har startats om.", "I'll move on. Sometimes Full Disk Access only takes effect after I've restarted."))
        }

        // 5. Program som Lexi styr med AppleScript: macOS frågar en gång per program.
        let apps = scriptedApps.filter { todo.contains(.script($0.bundle)) }
        if !apps.isEmpty {
            let names = apps.map(\.name)
            let list = names.count > 1 ? names.dropLast().joined(separator: ", ") + L(" och ", " and ") + names.last! : names[0]
            voice.say(L("Sist frågar macOS om jag får använda \(list). Klicka OK på varje fråga.", "Finally macOS will ask whether I may use \(list). Click OK on each question."))
            for app in apps {
                let status = await askAutomation(bundle: app.bundle)
                if status == .denied {
                    voice.say(L("Jag fick inte använda \(app.name), så jag kan inte \(app.why). Det går att ändra under Integritet och säkerhet, Automatisering.", "I wasn't allowed to use \(app.name). You can change that under Privacy and Security, Automation."))
                }
            }
        }

        SAIFolders.markSetupDone()
        let left = missing(includeScripts: true)
        if left.isEmpty {
            voice.say(firstTime
                ? L("Klart, nu har jag allt jag behöver. Nämn mitt namn när du behöver mig, till exempel: Vad är klockan, Lexi?", "Done, now I have everything I need. Mention my name when you need me, for example: What time is it, Lexi?")
                : L("Klart, nu har jag allt igen.", "Done, I have everything again."))
        } else {
            voice.say(L("Klart. Det som saknas kan du slå på senare, eller säga Lexi, ge dig tillstånd, så tar vi det igen.", "Done. You can turn on what's missing later, or say: Lexi, grant permissions, and we'll do it again."))
        }
    }

    // MARK: - Vad saknas?

    enum Need: Equatable {
        case hearing, documents, calendar, contacts, reminders, photos, accessibility, files, script(String)
    }

    /// Tillstånd som saknas. AppleScript-program kontrolleras bara om de är igång, eller om
    /// includeScripts är satt (då startas de i bakgrunden för att kunna fråga).
    static func missing(includeScripts: Bool = false) -> [Need] {
        var needs: [Need] = []
        if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
            || SFSpeechRecognizer.authorizationStatus() != .authorized {
            needs.append(.hearing)
        }
        if !canReadDocuments() { needs.append(.documents) }
        let calendar = EKEventStore.authorizationStatus(for: .event)
        // Nej är ett svar: fråga inte igen. Bara "lägga till" räcker inte längre: be om full åtkomst.
        if calendar == .notDetermined || calendar == .writeOnly { needs.append(.calendar) }
        if CNContactStore.authorizationStatus(for: .contacts) == .notDetermined { needs.append(.contacts) }
        if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined { needs.append(.reminders) }
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined { needs.append(.photos) }
        if !AXIsProcessTrusted() { needs.append(.accessibility) }
        if !hasFullDiskAccess() { needs.append(.files) }
        for app in scriptedApps {
            switch automationStatus(bundle: app.bundle) {
            case .granted, .denied: break
            case .notAsked: needs.append(.script(app.bundle))
            case .notRunning: if includeScripts { needs.append(.script(app.bundle)) }
            }
        }
        return needs
    }

    /// Minnet och schemat ligger i Dokument/Lexi. macOS skyddar mappen Dokument separat.
    static func canReadDocuments() -> Bool {
        let documents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
        return (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) != nil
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
        func yes(_ ok: Bool) -> String { ok ? "ja" : "nej" }
        var parts = [
            "Mikrofon: \(yes(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized))",
            "Taligenkänning: \(yes(SFSpeechRecognizer.authorizationStatus() == .authorized))",
            "Kalender: \(EKEventStore.authorizationStatus(for: .event) == .fullAccess ? "full" : EKEventStore.authorizationStatus(for: .event) == .writeOnly ? "bara lägga till" : "nej")",
            "Kontakter: \(yes(CNContactStore.authorizationStatus(for: .contacts) == .authorized))",
            "Påminnelser: \(yes(EKEventStore.authorizationStatus(for: .reminder) == .fullAccess))",
            "Bilder: \(yes(PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized))",
            "Tillgänglighet: \(yes(AXIsProcessTrusted()))",
            "Full diskåtkomst: \(yes(hasFullDiskAccess()))",
        ]
        for app in scriptedApps {
            let state: String
            switch automationStatus(bundle: app.bundle) {
            case .granted: state = "ja"
            case .denied: state = "nej"
            case .notAsked: state = "inte tillfrågad"
            case .notRunning: state = "okänt (inte igång)"
            }
            parts.append("\(app.name): \(state)")
        }
        return parts.joined(separator: ", ")
    }

    // MARK: - Automatisering

    enum AutomationStatus { case granted, denied, notAsked, notRunning }

    /// Kollar (och med ask: frågar) om Lexi får styra ett program med AppleScript.
    /// Blockerar medan macOS fråga visas, så anropa inte från huvudtråden med ask.
    static func automationStatus(bundle: String, ask: Bool = false) -> AutomationStatus {
        var target = AEAddressDesc()
        let bytes = Array(bundle.utf8)
        guard AECreateDesc(DescType(typeApplicationBundleID), bytes, bytes.count, &target) == noErr else { return .notAsked }
        defer { AEDisposeDesc(&target) }
        switch AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask) {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(procNotFound): return .notRunning
        default: return .notAsked
        }
    }

    /// Startar programmet i bakgrunden om det behövs och låter macOS fråga användaren.
    private static func askAutomation(bundle: String) async -> AutomationStatus {
        if automationStatus(bundle: bundle) == .notRunning {
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-g", "-b", bundle]
            try? open.run()
            open.waitUntilExit()
            _ = await waitFor(seconds: 15) { automationStatus(bundle: bundle) != .notRunning }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        // Frågan blockerar tills användaren svarar: kör den utanför huvudtråden.
        return await Task.detached { automationStatus(bundle: bundle, ask: true) }.value
    }

    // MARK: - Hjälp

    private static func waitFor(seconds: Int, _ check: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 2) {
            if check() { return true }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return check()
    }

    private static func open(_ url: String) {
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }

    /// Röstkommandot "Lexi, ge dig tillstånd": kör guiden igen.
    static var tool: Tool {
        Tool(name: "grant_permissions",
             description: "Går igenom Lexi:s tillstånd i macOS (mikrofon, kalender, tillgänglighet, filer, Mail och andra program) och ber användaren slå på det som saknas. Använd när användaren vill ge tillstånd, eller när ett verktyg saknar behörighet.",
             arguments: "{}",
             risky: false, speaksResult: true) { _ in
            let todo = missing(includeScripts: true)
            if todo.isEmpty { return "Jag har redan alla tillstånd jag behöver." }
            Setup.requested = true
            return "Okej, vi går igenom tillstånden nu."
        }
    }

    /// Satt av verktyget ovan; huvudslingan kör guiden när svaret är uppläst.
    nonisolated(unsafe) static var requested = false
}
