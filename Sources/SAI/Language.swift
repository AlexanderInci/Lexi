import AppKit
import Foundation

/// Språk och röst: svenska eller engelska, kvinnlig eller manlig röst.
/// Valen sparas i inställningarna. När något ändras startar Lexi om, så att taligenkänning,
/// röst och hjärna börjar om på det nya språket.
enum Lang: String, CaseIterable {
    case sv, en

    var name: String { self == .sv ? "svenska" : "English" }
    var speechLocale: Locale { Locale(identifier: self == .sv ? "sv-SE" : "en-US") }
    var speechCode: String { self == .sv ? "sv-SE" : "en-US" }
}

enum Gender: String, CaseIterable {
    case female, male
}

/// Text på det valda språket: L("Hej", "Hello").
func L(_ swedish: String, _ english: String) -> String {
    Prefs.language == .en ? english : swedish
}

enum Prefs {
    private static let languageKey = "SAILanguage"
    private static let genderKey = "SAIVoiceGender"

    /// Språket. Första gången: datorns språk (svenska om det är svenska, annars engelska).
    static var language: Lang {
        get {
            // Utvecklarläge: SAI_LANGUAGE=en provar engelska utan att ändra appens inställning.
            if let raw = ProcessInfo.processInfo.environment["SAI_LANGUAGE"], let lang = Lang(rawValue: raw) { return lang }
            if let raw = UserDefaults.standard.string(forKey: languageKey), let lang = Lang(rawValue: raw) { return lang }
            let first = Locale.preferredLanguages.first?.lowercased() ?? "sv"
            return first.hasPrefix("sv") ? .sv : .en
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: languageKey) }
    }

    static var gender: Gender {
        get {
            if let raw = ProcessInfo.processInfo.environment["SAI_VOICE"], let gender = Gender(rawValue: raw) { return gender }
            return Gender(rawValue: UserDefaults.standard.string(forKey: genderKey) ?? "") ?? .female
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: genderKey) }
    }

    /// Satt av röstkommandot: huvudslingan startar om när svaret är uppläst.
    nonisolated(unsafe) static var restartRequested = false

    // MARK: - Byta

    /// Byter språk och/eller röst. Hämtar rösten först om den inte finns. Returnerar vad som ska sägas.
    static func change(language newLanguage: Lang? = nil, gender newGender: Gender? = nil) -> String {
        let lang = newLanguage ?? language
        let gen = newGender ?? gender
        if lang == language && gen == gender {
            return L("Det är redan så.", "That's already how it is.")
        }
        let voice = PiperVoices.voice(lang, gen)
        if !PiperVoices.isAvailable(voice) {
            print("(Hämtar rösten \(voice.id)…)")
            if !PiperVoices.download(voice) {
                print("(Kunde inte hämta \(voice.id), använder macOS röst i stället.)")
            }
        }
        language = lang
        gender = gen
        restartRequested = true
        if newLanguage != nil {
            return lang == .en ? "Okay, I'll switch to English. I'm restarting now." : "Okej, jag byter till svenska. Jag startar om nu."
        }
        return L("Okej, jag byter röst. Jag startar om nu.", "Okay, I'll change my voice. I'm restarting now.")
    }

    /// Startar om appen. Utanför en app (utvecklarläge) avslutas bara Lexi.
    static func restart() -> Never {
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app" {
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", bundle.path]
            try? relaunch.run()
        } else {
            print("(Starta Lexi igen för att använda det nya valet.)")
        }
        exit(0)
    }

    // MARK: - Röstkommandon

    static var tools: [Tool] {
        [
            Tool(name: "set_language",
                 description: "Byter språk som Lexi lyssnar och pratar på. Bara svenska och engelska finns.",
                 arguments: #"{"language": "svenska eller engelska"}"#,
                 risky: false, speaksResult: true) { args in
                let raw = (args["language"] ?? "").lowercased()
                // Inget språk angivet ("prata engelska" utan argument): byt till det andra.
                let lang: Lang = raw.isEmpty ? (language == .sv ? .en : .sv)
                    : (raw.hasPrefix("eng") || raw == "en" ? .en : .sv)
                return change(language: lang)
            },
            Tool(name: "set_voice",
                 description: "Byter Lexi:s röst till en kvinnlig eller manlig röst.",
                 arguments: #"{"voice": "kvinna eller man"}"#,
                 risky: false, speaksResult: true) { args in
                let raw = (args["voice"] ?? "").lowercased()
                let male = ["man", "manlig", "mansröst", "male", "killröst", "pojke"].contains(where: raw.contains)
                    && !raw.contains("kvinn") && !raw.contains("female")
                return change(gender: male ? .male : .female)
            },
        ]
    }
}

/// Piper-rösterna: två svenska följer med i appen, de engelska hämtas första gången de behövs.
enum PiperVoices {
    struct Voice {
        let id: String
        /// SHA-256 för sherpa-onnx paket (tts-models), för röster som hämtas. Nil = följer med i appen.
        let remote: String?
    }

    static func voice(_ lang: Lang, _ gender: Gender) -> Voice {
        switch (lang, gender) {
        case (.sv, .female): return Voice(id: "sv_SE-alma-medium", remote: nil)         // CC BY 4.0
        case (.sv, .male):   return Voice(id: "sv_SE-nst-medium", remote: nil)          // CC0
        case (.en, .female): return Voice(id: "en_US-ljspeech-medium", remote: "3dfb4b759d8be032a4903a9538d128b0fda2a06ab1de6cbc2d93a97e2dd83dba")  // public domain
        case (.en, .male):   return Voice(id: "en_US-joe-medium", remote: "261b903a1fb2ce621e2b5b14233cd41223c3b9f9590f896c11daee4df22d9bd3")            // CC0
        }
    }

    static var current: Voice { voice(Prefs.language, Prefs.gender) }

    /// Hämtade röster ligger här.
    static var downloads: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Lexi/voices")
    }

    /// Mappen med modellen och dess tokens, eller nil om rösten inte finns på datorn.
    static func files(for voice: Voice, bundled: URL?) -> (model: URL, tokens: URL)? {
        let fm = FileManager.default
        for dir in [bundled, downloads].compactMap({ $0 }) {
            let model = dir.appendingPathComponent(voice.id + ".onnx")
            guard fm.fileExists(atPath: model.path) else { continue }
            let tokens = [dir.appendingPathComponent(voice.id + ".tokens.txt"), dir.appendingPathComponent("tokens.txt")]
                .first { fm.fileExists(atPath: $0.path) }
            if let tokens { return (model, tokens) }
        }
        return nil
    }

    static func isAvailable(_ voice: Voice) -> Bool {
        files(for: voice, bundled: VoiceFolder.find()) != nil
    }

    /// Hämtar rösten (cirka 65 MB) från sherpa-onnx, kontrollerar summan och packar upp den.
    /// Blockerar, högst ett par minuter.
    static func download(_ voice: Voice) -> Bool {
        guard let sha = voice.remote, !SAIFolders.dryRun else { return false }
        let fm = FileManager.default
        let address = "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-\(voice.id).tar.bz2"
        let work = fm.temporaryDirectory.appendingPathComponent("sai-voice-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        guard (try? fm.createDirectory(at: work, withIntermediateDirectories: true)) != nil,
              let data = fetch(address, timeout: 180) else { return false }
        let archive = work.appendingPathComponent("voice.tar.bz2")
        guard (try? data.write(to: archive)) != nil,
              run("/usr/bin/shasum", ["-a", "256", archive.path])?.hasPrefix(sha) == true,
              run("/usr/bin/tar", ["xjf", archive.path, "-C", work.path]) != nil else { return false }
        let unpacked = work.appendingPathComponent("vits-piper-\(voice.id)")
        do {
            try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
            for (from, to) in [(voice.id + ".onnx", voice.id + ".onnx"), ("tokens.txt", voice.id + ".tokens.txt"),
                               ("MODEL_CARD", voice.id + ".MODEL_CARD")] {
                let target = downloads.appendingPathComponent(to)
                try? fm.removeItem(at: target)
                try fm.moveItem(at: unpacked.appendingPathComponent(from), to: target)
            }
            return true
        } catch {
            return false
        }
    }

    private static func run(_ tool: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: output, as: UTF8.self) : nil
    }

    private static func fetch(_ address: String, timeout: TimeInterval) -> Data? {
        guard let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Data?
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { result = data }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + timeout + 5)
        return result
    }

    /// Hämtar den valda rösten i bakgrunden om den saknas (t.ex. när Lexi startar på engelska första gången).
    static func fetchCurrentInBackground() {
        let voice = current
        guard voice.remote != nil, !isAvailable(voice) else { return }
        Task.detached(priority: .utility) {
            if download(voice) { print("(Rösten \(voice.id) är hämtad och används nästa gång Lexi startar.)") }
        }
    }
}

/// Mappen "piper" bland appens resurser: röstfilerna och espeak-ng-data.
enum VoiceFolder {
    static func find() -> URL? {
        let fm = FileManager.default
        if let custom = ProcessInfo.processInfo.environment["SAI_PIPER_DIR"] {
            return URL(fileURLWithPath: custom)
        }
        let roots = [Bundle.main.resourceURL, Bundle.main.executableURL?.deletingLastPathComponent()].compactMap { $0 }
        for root in roots {
            let direct = root.appendingPathComponent("piper")
            if fm.fileExists(atPath: direct.path) { return direct }
            let bundles = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            for bundle in bundles where bundle.pathExtension == "bundle" {
                for candidate in [bundle.appendingPathComponent("piper"), bundle.appendingPathComponent("Contents/Resources/piper")]
                where fm.fileExists(atPath: candidate.path) {
                    return candidate
                }
            }
        }
        return nil
    }
}
