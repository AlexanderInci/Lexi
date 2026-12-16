import AppKit
import Foundation
import SwiftUI

// SAI – Smart Artificiell Intelligens. Röststyrd, lokal och utan skrivgränssnitt.
//
//   SAI                      Röstläge: lyssnar, tänker, utför och svarar med rösten.
//   SAI --test "mening"      Utvecklarläge: kör en mening utan mikrofon.
//   SAI --mlx [modell-id]    Använd en öppen MLX-modell (standard: Gemma 4 E4B).
//   SAI --rules              Använd regelhjärnan i stället för Apples modell.
//   SAI --yes                Svara ja automatiskt på bekräftelser (bara i testläge).
//   SAI --setup              Kör guiden för tillstånd igen.
//   SAI --status             Visar vilka tillstånd SAI har.
//   SAI --say "mening"       Läser bara upp meningen med SAI:s röst och avslutar.

// Skriv ut loggrader direkt, även när utskriften går till en fil.
setvbuf(stdout, nil, _IOLBF, 0)

// Startad från Finder, Launchpad eller vid inloggning: då finns ingen terminal och utskriften
// försvinner. Skriv den i stället till ~/Library/Logs/SAI/sai.log.
func outputGoesNowhere() -> Bool {
    if isatty(STDOUT_FILENO) != 0 { return false }
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    guard fcntl(STDOUT_FILENO, F_GETPATH, &path) != -1 else { return false }  // t.ex. en pipe
    return String(cString: path) == "/dev/null"
}
if outputGoesNowhere() {
    let logs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SAI")
    try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
    let log = logs.appendingPathComponent("sai.log")
    // Börja om när loggen blir stor, så att den inte växer för evigt.
    if let size = try? FileManager.default.attributesOfItem(atPath: log.path)[.size] as? Int, size > 5_000_000 {
        try? FileManager.default.removeItem(at: log)
    }
    freopen(log.path, "a", stdout)
    freopen(log.path, "a", stderr)
    setvbuf(stdout, nil, _IOLBF, 0)
    print("\n— SAI startad \(Date().formatted()) —")
}

let arguments = CommandLine.arguments
try? SAIFolders.create()

if arguments.contains("--status") {
    print(Setup.status())
    exit(0)
}
let voice = Voice()
if let index = arguments.firstIndex(of: "--say") {
    voice.say(index + 1 < arguments.count ? arguments[index + 1] : "Hej, jag är SAI.")
    exit(0)
}
let hands = Hands()

func isYes(_ answer: String) -> Bool {
    let words = answer.lowercased()
        .components(separatedBy: CharacterSet.letters.inverted)
        .filter { !$0.isEmpty }
    if words.contains(where: { ["nej", "nä", "avbryt", "stopp", "inte"].contains($0) }) { return false }
    return words.contains(where: { ["ja", "japp", "jajamen", "jo", "absolut", "kör", "gör", "okej", "visst"].contains($0) })
}

func chooseBrain() async -> Brain {
    if arguments.contains("--rules") { return RuleBrain() }
    if let index = arguments.firstIndex(of: "--mlx") {
        let next = index + 1 < arguments.count ? arguments[index + 1] : ""
        let brain = MLXBrain(modelID: next.contains("/") ? next : MLXBrain.defaultModel)
        do {
            try await brain.prepare()
            return brain
        } catch {
            print("(Kunde inte ladda MLX-modellen: \(error.localizedDescription))")
        }
    }
    if let problem = AppleBrain.availability() {
        print("(\(problem) Använder regelhjärnan.)")
        return RuleBrain()
    }
    return AppleBrain()
}

let brain = await chooseBrain()
print("Hjärna: \(brain.name)")

// Utvecklarläge: en mening utan mikrofon.
if let index = arguments.firstIndex(of: "--test"), index + 1 < arguments.count {
    let autoYes = arguments.contains("--yes")
    let agent = Agent(brain: brain, hands: hands,
                      speak: { print("SAI: \($0)") },
                      confirm: { question in
                          print("SAI: \(question) -> \(autoYes ? "ja" : "nej") (testläge)")
                          return autoYes
                      })
    print("Du: \(arguments[index + 1])")
    await agent.handle(arguments[index + 1])
    exit(0)
}

// Röstläge: animationen tar över skärmen och röstslingan körs i bakgrunden,
// så att animationen rör sig mjukt även när SAI tänker eller talar.
func voiceLoop() async {
    if !SAIFolders.setupDone || arguments.contains("--setup") {
        await Setup.run(voice: voice)
    }
    guard await Ears.requestAccess() else {
        print("SAI behöver tillgång till mikrofon och taligenkänning.")
        print("Öppna Systeminställningar > Integritet och säkerhet och slå på det för appen du startade SAI från.")
        exit(1)
    }
    guard let ears = Ears() else {
        print("Svensk taligenkänning är inte tillgänglig på den här datorn.")
        exit(1)
    }
    print(ears.runsOnDevice ? "Taligenkänning: lokalt på datorn" : "Taligenkänning: OBS, svensk taligenkänning körs inte lokalt på den här datorn")

    let agent = Agent(brain: brain, hands: hands,
                      speak: { voice.say($0) },
                      confirm: { question in
                          voice.say(question)
                          let answer = (try? await ears.listen(pause: 1.0, idleLimit: 8)) ?? ""
                          print("Du: \(answer)")
                          return isYes(answer)
                      })

    voice.say("Hej, jag är SAI. Jag lyssnar.")

    // Har SAI uppdaterats sedan förra gången? Berätta vad som är nytt.
    if let news = Release.updateAnnouncement() { voice.say(news) }
    Release.markRun()

    // Ny version på nätet? Högst en fråga per dygn.
    if Updater.feedURL != nil && Updater.isDue, let update = try? await Updater.check() {
        Updater.pending = update
        voice.say(Updater.question(for: update))
        let answer = (try? await ears.listen(pause: 1.0, idleLimit: 8)) ?? ""
        print("Du: \(answer)")
        voice.say(isYes(answer) ? Updater.install(update) : "Okej, jag frågar igen i morgon. Säg sök efter uppdateringar när du vill.")
    }

    for item in Schedule.takeDue() {
        voice.say("Missad påminnelse: \(item.text), \(Schedule.spoken(item.time)).")
    }

    var announceListening = true
    while true {
        // Påminnelser kontrolleras mellan varje lyssning, minst var tjugonde sekund.
        for item in Schedule.takeDue() {
            voice.say("Påminnelse: \(item.text).")
            announceListening = true
        }
        if announceListening { print("… lyssnar"); announceListening = false }
        let heard: String
        do {
            heard = try await ears.listen(idleLimit: 20)
        } catch {
            print("Kunde inte lyssna: \(error.localizedDescription)")
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            continue
        }
        if heard.isEmpty { continue }
        print("Du: \(heard)")

        let lower = heard.lowercased()
        if lower.contains("hejdå") || lower.contains("hej då") || lower.contains("avsluta") {
            voice.say("Hej då!")
            exit(0)
        }
        Stage.shared.set(.thinking)
        await agent.handle(heard)
        // Program som SAI använde kan ha tagit tangentbordet: ta tillbaka det.
        StageController.refocusSoon()
        announceListening = true
    }
}

// Utvecklarläge: rita app-ikonen (1024 × 1024) till en PNG-fil och avsluta.
if let index = arguments.firstIndex(of: "--icon-png"), index + 1 < arguments.count {
    let renderer = OrbRenderer(count: 520)
    renderer.sizeFactor = 0.27
    renderer.pointScale = 3.2
    renderer.prime(.listening, level: 0.55, time: 1000)
    let image = ImageRenderer(content: IconView(renderer: renderer))
    image.scale = 1
    if let cg = image.cgImage,
       let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: arguments[index + 1]))
        print("ritade ikonen")
    }
    exit(0)
}

// Utvecklarläge: rita animationen i alla lägen till PNG-filer och avsluta.
if let index = arguments.firstIndex(of: "--stage-png"), index + 1 < arguments.count {
    let folder = URL(fileURLWithPath: arguments[index + 1])
    let shots: [(StageMode, String, String, Float)] = [
        (.listening, "", "", 0.1),
        (.hearing, "Skicka ett mejl till Anna om mötet i morgon", "", 0.7),
        (.thinking, "Skicka ett mejl till Anna om mötet i morgon", "", 0.2),
        (.speaking, "", "Ska jag skicka mejlet till Anna med ämnet Mötet? Säg ja eller nej.", 0.6),
    ]
    for (mode, heard, said, level) in shots {
        Stage.shared.preview(mode, heard: heard, said: said, level: level)
        let renderer = OrbRenderer()
        renderer.prime(mode, level: level, time: Date().timeIntervalSinceReferenceDate)
        let view = StageView(stage: Stage.shared, renderer: renderer).frame(width: 1512, height: 982)
        let image = ImageRenderer(content: view)
        image.scale = 1
        if let cg = image.cgImage {
            let rep = NSBitmapImageRep(cgImage: cg)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(mode.rawValue).png"))
            print("ritade \(mode.rawValue)")
        }
    }
    exit(0)
}

// Efter en await fortsätter koden här inte nödvändigtvis på huvudtråden, men AppKit
// visar bara fönster som skapas där. Därför körs allt som rör fönstret på MainActor.
await MainActor.run {
    NSApplication.shared.setActivationPolicy(.accessory)
    StageController.shared.show()
}
Task.detached { await voiceLoop() }
await MainActor.run { NSApplication.shared.run() }
