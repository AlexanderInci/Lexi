import AppKit
import Foundation
import SwiftUI
import Speech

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
    if words.contains(where: { ["nej", "nä", "avbryt", "stopp", "inte", "no", "nope", "cancel", "stop", "don", "not"].contains($0) }) { return false }
    return words.contains(where: { ["ja", "japp", "jajamen", "jo", "absolut", "kör", "gör", "okej", "visst",
                                    "yes", "yeah", "yep", "yup", "sure", "okay", "ok", "absolutely", "go", "please", "do"].contains($0) })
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

// OBS: ingen await på översta nivån i den här filen. Då körs filen som vanlig synkron kod på
// huvudtråden, och NSApplication.run() nedan blir huvudslingan på riktigt. Med en await här skulle
// run() köras inuti ett jobb på huvudkön och blockera den: då når taligenkänningens svar aldrig fram.

// Utvecklarläge: en mening utan mikrofon.
if let index = arguments.firstIndex(of: "--test"), index + 1 < arguments.count {
  Task.detached {
    let brain = await chooseBrain()
    print("Hjärna: \(brain.name)")
    let autoYes = arguments.contains("--yes")
    let agent = Agent(brain: brain, hands: hands,
                      speak: { print("SAI: \($0)") },
                      confirm: { question in
                          print("SAI: \(question) -> \(autoYes ? "ja" : "nej") (testläge)")
                          return autoYes
                      })
    print("Du: \(arguments[index + 1])")
    let (called, rest) = WakeWord.split(arguments[index + 1])
    await agent.handle(called && !rest.isEmpty ? rest : arguments[index + 1])
    exit(0)
  }
  dispatchMain()
}

// Röstläge: animationen tar över skärmen och röstslingan körs i bakgrunden,
// så att animationen rör sig mjukt även när SAI tänker eller talar.
func voiceLoop() async {
    let brain = await chooseBrain()
    // Finns den stora hjärnan redan nedladdad: läs in den i bakgrunden, så är den redo för svåra frågor.
    DeepThinking.warmUpIfDownloaded()
    print("Hjärna: \(brain.name)")
    if Setup.isNeeded || arguments.contains("--setup") {
        await Setup.run(voice: voice)
    }
    guard await Ears.requestAccess() else {
        print("SAI behöver tillgång till mikrofon och taligenkänning.")
        print("Öppna Systeminställningar > Integritet och säkerhet och slå på det för appen du startade SAI från.")
        exit(1)
    }
    guard let ears = Ears() else {
        print(L("Svensk taligenkänning är inte tillgänglig på den här datorn.", "English speech recognition isn't available on this computer."))
        exit(1)
    }
    print(ears.runsOnDevice ? "Taligenkänning: lokalt på datorn" : "Taligenkänning: OBS, svensk taligenkänning körs inte lokalt på den här datorn")

    let agent = Agent(brain: brain, hands: hands,
                      speak: { voice.say($0) },
                      confirm: { question in
                          voice.say(question)
                          Stage.shared.set(.listening)
                          let answer = (try? await ears.listen(pause: 1.0, idleLimit: 8)) ?? ""
                          print("Du: \(answer)")
                          return isYes(answer)
                      })

    voice.say(L("Hej, jag är SAI. Säg SAI när du behöver mig.", "Hi, I'm SAI. Say SAI when you need me."))

    // Har SAI uppdaterats sedan förra gången? Berätta vad som är nytt.
    if let news = Release.updateAnnouncement() { voice.say(news) }
    Release.markRun()

    // Ny version på nätet? Högst en fråga per dygn.
    if Updater.feedURL != nil && Updater.isDue, let update = try? await Updater.check() {
        Updater.pending = update
        voice.say(Updater.question(for: update))
        Stage.shared.set(.listening)
        let answer = (try? await ears.listen(pause: 1.0, idleLimit: 8)) ?? ""
        print("Du: \(answer)")
        voice.say(isYes(answer) ? Updater.install(update) : L("Okej, jag frågar igen i morgon. Säg sök efter uppdateringar när du vill.", "Okay, I'll ask again tomorrow. Say check for updates whenever you like."))
    }

    for item in Schedule.takeDue() {
        voice.say(L("Missad påminnelse: \(item.text), \(Schedule.spoken(item.time)).", "Missed reminder: \(item.text)."))
    }

    // Väckningsord: SAI gör bara något när användaren säger "SAI". Efter ett svar är SAI vaken
    // i några sekunder, så att samtalet kan fortsätta utan att säga "SAI" igen.
    var awake = false
    var announceListening = true
    while true {
        // Påminnelser kontrolleras mellan varje lyssning, minst var tjugonde sekund.
        for item in Schedule.takeDue() {
            voice.say(L("Påminnelse: \(item.text).", "Reminder: \(item.text)."))
            announceListening = true
        }
        // Ett nytt program som går att styra har öppnats: fråga om lov, men bara mellan samtal.
        if !awake, let app = AppWatcher.next() {
            voice.say(L("Du öppnade \(app.name). Vill du att jag ska kunna styra det? Säg ja eller nej.", "You opened \(app.name). Do you want me to be able to control it? Say yes or no."))
            Stage.shared.set(.listening)
            let answer = (try? await ears.listen(pause: 1.0, idleLimit: 8)) ?? ""
            if !answer.isEmpty { print("Du: \(answer)") }
            if isYes(answer) {
                voice.say(L("Klicka OK i rutan från macOS.", "Click OK in the box from macOS."))
                let status = await AppWatcher.requestControl(of: app)
                voice.say(status == .granted ? L("Klart, nu kan jag styra \(app.name).", "Done, now I can control \(app.name).")
                                             : L("Okej, då låter jag \(app.name) vara.", "Okay, I'll leave \(app.name) alone."))
            } else if !answer.isEmpty {
                AppWatcher.markAsked(app.bundle)
                voice.say(L("Okej, jag frågar inte om \(app.name) igen.", "Okay, I won't ask about \(app.name) again."))
            }
            announceListening = true
        }
        if announceListening { print(awake ? "… lyssnar" : "… väntar på SAI"); announceListening = false }
        Stage.shared.set(awake ? .listening : .waiting)
        let heard: String
        do {
            heard = try await ears.listen(idleLimit: awake ? 10 : 20)
        } catch {
            print("Kunde inte lyssna: \(error.localizedDescription)")
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            continue
        }
        if heard.isEmpty {
            if awake { awake = false; announceListening = true }  // ingen fortsatte: vänta på SAI igen
            continue
        }
        let (called, rest) = WakeWord.split(heard)
        // Utan "SAI" och utan pågående samtal: inte till SAI. Skrivs bara i den lokala loggen,
        // så att man kan se vad taligenkänningen gjorde av namnet. Skickas aldrig till hjärnan.
        if !called && !awake {
            print("  (hörde, inte till SAI: \(heard))")
            continue
        }
        let command = called ? rest : heard
        print("Du: \(heard)")
        if command.isEmpty {
            // Bara "SAI": vakna tyst. Animationen visar att SAI lyssnar, inget behöver sägas.
            awake = true
            announceListening = true
            continue
        }
        if WakeWord.isThanks(command) {
            awake = false  // "tack" avslutar samtalet, inget svar behövs
            announceListening = true
            continue
        }

        let lower = command.lowercased()
        if lower.contains("hejdå") || lower.contains("hej då") || lower.contains("avsluta")
            || lower.contains("goodbye") || lower.contains("good bye") || lower.hasPrefix("quit") {
            voice.say(L("Hej då!", "Goodbye!"))
            exit(0)
        }
        Stage.shared.set(.thinking)
        Interrupt.reset()
        let work = Task { await agent.handle(command) }
        // Medan SAI tänker och arbetar: lyssna efter "SAI, avbryt" och håll koll på tiden.
        let watcher = Task {
            let started = Date()
            while !Task.isCancelled {
                if Date().timeIntervalSince(started) > Interrupt.taskLimit {
                    Interrupt.request(.timeout)
                    work.cancel()
                    return
                }
                let said = (try? await ears.listen(pause: 0.8, idleLimit: 3, maxDuration: 8,
                                                   showOnStage: false, yielding: true)) ?? ""
                if Task.isCancelled { return }
                let (called, rest) = WakeWord.split(said)
                if called, Agent.isCancel(rest) || rest.lowercased().contains("avsluta") || rest.lowercased().contains("quit") {
                    print("Du: \(said)")
                    Interrupt.request(.user)
                    work.cancel()
                    return
                }
            }
        }
        await work.value
        watcher.cancel()
        await watcher.value
        switch Interrupt.current {
        case .user:
            agent.forgetTask()
            voice.say(L("Okej, jag avbryter.", "Okay, I'll stop."))
        case .timeout:
            agent.forgetTask()
            voice.say(L("Det tog för lång tid, så jag avbröt. Försök gärna igen, kanske på ett enklare sätt.", "That took too long, so I stopped. Feel free to try again, maybe in a simpler way."))
        case nil:
            break
        }
        Interrupt.reset()
        // "SAI, ge dig tillstånd": guiden körs när svaret är uppläst.
        if Setup.requested {
            Setup.requested = false
            await Setup.run(voice: voice)
        }
        if Uninstall.requested {
            Uninstall.requested = false
            // Två tydliga frågor: först om avinstallationen, sedan om data.
            voice.say(L("Vill du att jag avinstallerar mig? Då tar jag bort alla tillstånd jag har fått i macOS, slutar starta vid inloggning och flyttar appen till papperskorgen. Säg ja eller nej.",
                        "Do you want me to uninstall myself? I'll remove every permission I have in macOS, stop opening at login and move the app to the Trash. Say yes or no."))
            Stage.shared.set(.listening)
            let first = (try? await ears.listen(pause: 1.0, idleLimit: 10)) ?? ""
            if !first.isEmpty { print("Du: \(first)") }
            if isYes(first) {
                voice.say(L("Ska jag också radera ditt minne, ditt schema, loggarna och de nedladdade hjärnorna? Säger du nej ligger de kvar om du installerar mig igen.",
                            "Should I also delete your memory, your schedule, the logs and the downloaded brains? If you say no, they'll still be here if you install me again."))
                Stage.shared.set(.listening)
                let second = (try? await ears.listen(pause: 1.0, idleLimit: 10)) ?? ""
                if !second.isEmpty { print("Du: \(second)") }
                let message = Uninstall.perform(deleteData: isYes(second))
                voice.say(message)
                if !SAIFolders.dryRun { exit(0) }
            } else {
                voice.say(L("Okej, jag stannar.", "Okay, I'll stay."))
            }
        }
        // Nytt språk eller ny röst: starta om, så börjar allt om på det nya valet.
        if Prefs.restartRequested { Prefs.restart() }
        // Program som SAI använde kan ha tagit tangentbordet: ta tillbaka det.
        StageController.refocusSoon()
        awake = true
        announceListening = true
    }
}

// Utvecklarläge: skriv ut vad taligenkänningen hör i ljudfiler (med alternativ) och avsluta.
if let index = arguments.firstIndex(of: "--transcribe"), index + 1 < arguments.count {
    let files = Array(arguments[(index + 1)...])
    Task.detached {
        let recognizer = SFSpeechRecognizer(locale: Prefs.language.speechLocale)!
        for file in files {
            let request = SFSpeechURLRecognitionRequest(url: URL(fileURLWithPath: file))
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            request.contextualStrings = ["SAI"]
            let text: String = await withCheckedContinuation { continuation in
                var done = false
                recognizer.recognitionTask(with: request) { result, error in
                    guard !done else { return }
                    if let result, result.isFinal {
                        done = true
                        let all = result.transcriptions.prefix(5).map(\.formattedString)
                        continuation.resume(returning: all.joined(separator: "  |  "))
                    } else if let error {
                        done = true
                        continuation.resume(returning: "fel: \(error.localizedDescription)")
                    }
                }
            }
            print("\((file as NSString).lastPathComponent): \(text)")
        }
        exit(0)
    }
    dispatchMain()
}

// Utvecklarläge: rita app-ikonen (1024 × 1024) till en PNG-fil och avsluta.
if let index = arguments.firstIndex(of: "--icon-png"), index + 1 < arguments.count {
  MainActor.assumeIsolated {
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
  }
    exit(0)
}

// Utvecklarläge: rita animationen i alla lägen till PNG-filer och avsluta.
if let index = arguments.firstIndex(of: "--stage-png"), index + 1 < arguments.count {
  MainActor.assumeIsolated {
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
  }
    exit(0)
}

// Fönstret och appens huvudslinga på huvudtråden; röstslingan i bakgrunden.
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    StageController.shared.show()
    AppWatcher.start()
}
Task.detached { await voiceLoop() }
NSApplication.shared.run()
