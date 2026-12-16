import AVFoundation
import CSherpaOnnx

/// Rösten: läser upp svar med en Piper-röst som följer med i appen (körs lokalt via sherpa-onnx).
/// Om Piper inte går att ladda används den bästa svenska systemrösten i stället.
/// Rösten väljs i Prefs (svenska/engelska, kvinna/man), se PiperVoices i Language.swift.
struct Voice {
    private let speaker: Speaker

    init() {
        if let piper = PiperSpeaker() {
            speaker = piper
        } else {
            // Den valda Piper-rösten finns inte (än): hämta den till nästa gång, använd macOS röst så länge.
            PiperVoices.fetchCurrentInBackground()
            speaker = SystemSpeaker()
        }
    }

    /// Namnet Lexi läses rätt av rösterna. (Förr hette appen SAI, som annars lästes som bokstäver.)
    static func pronounced(_ text: String) -> String { text }

    func say(_ text: String) {
        print("Lexi: \(text)")
        Voice.setSpeaking(true)
        Stage.shared.speaking(text)
        speaker.speak(Voice.pronounced(text))
        Stage.shared.setLevel(0)
        Voice.setSpeaking(false)
    }

    // När Lexi pratade senast, så att lyssnaren medan Lexi tänker inte tar Lexis egen röst för användarens.
    private static let speakLock = NSLock()
    nonisolated(unsafe) private static var speakingNow = false
    nonisolated(unsafe) private static var lastSpoke = Date.distantPast

    private static func setSpeaking(_ on: Bool) {
        speakLock.lock(); speakingNow = on; lastSpoke = Date(); speakLock.unlock()
    }

    /// Pratade Lexi någon gång efter `date` (eller pratar just nu)?
    static func spoke(since date: Date) -> Bool {
        speakLock.lock(); defer { speakLock.unlock() }
        return speakingNow || lastSpoke > date
    }
}

private protocol Speaker {
    func speak(_ text: String)
}

// MARK: - Piper

private final class PiperSpeaker: Speaker {
    private let tts: OpaquePointer
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let lock = NSLock()
    /// Talhastighet: under 1 blir snabbare, över 1 långsammare.
    private let lengthScale: Float = 0.95

    init?() {
        let voice = PiperVoices.current
        guard let dir = VoiceFolder.find(), let files = PiperVoices.files(for: voice, bundled: dir) else {
            print("(Piper-rösten \(voice.id) finns inte här, använder systemrösten.)")
            return nil
        }
        let model = voice.id

        // Strängarna måste leva så länge rösten skapas; strdup och frigör efteråt.
        let paths = [files.model.path,
                     files.tokens.path,
                     dir.appendingPathComponent("espeak-ng-data").path,
                     "cpu"].map { strdup($0) }
        defer { paths.forEach { free($0) } }

        var config = SherpaOnnxOfflineTtsConfig()
        config.model.vits.model = UnsafePointer(paths[0])
        config.model.vits.tokens = UnsafePointer(paths[1])
        config.model.vits.data_dir = UnsafePointer(paths[2])
        config.model.vits.noise_scale = 0.667
        config.model.vits.noise_scale_w = 0.8
        config.model.vits.length_scale = lengthScale
        config.model.num_threads = 2
        config.model.provider = UnsafePointer(paths[3])
        config.max_num_sentences = 1

        guard let tts = SherpaOnnxCreateOfflineTts(&config) else {
            print("(Kunde inte ladda Piper-rösten, använder systemrösten.)")
            return nil
        }
        self.tts = tts

        engine.attach(player)
        let rate = Double(SherpaOnnxOfflineTtsSampleRate(tts))
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        engine.connect(player, to: engine.mainMixerNode, format: format)
        print("(Röst: Piper \(model))")
    }

    deinit { SherpaOnnxDestroyOfflineTts(tts) }

    func speak(_ text: String) {
        lock.lock(); defer { lock.unlock() }
        guard let audio = SherpaOnnxOfflineTtsGenerate(tts, text, 0, 1.0) else { return }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
        let count = Int(audio.pointee.n)
        guard count > 0, let samples = audio.pointee.samples else { return }

        let format = AVAudioFormat(standardFormatWithSampleRate: Double(audio.pointee.sample_rate), channels: 1)!
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return }
        buffer.frameLength = AVAudioFrameCount(count)
        buffer.floatChannelData![0].update(from: samples, count: count)

        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            print("(Kunde inte starta ljudet: \(error.localizedDescription))")
            return
        }
        // Ljudstyrkan i steg om 1/60 sekund, så att animationen kan röra sig i takt med rösten.
        let step = max(1, Int(format.sampleRate / 60))
        let envelope: [Float] = stride(from: 0, to: count, by: step).map { start in
            let end = min(count, start + step)
            var sum: Float = 0
            for i in start..<end { sum += samples[i] * samples[i] }
            return min(1, (sum / Float(end - start)).squareRoot() * 4)
        }

        // Vänta tills ljudet har spelats klart, så att Lexi inte hör sig själv.
        let done = DispatchSemaphore(value: 0)
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in done.signal() }
        player.play()
        let started = Date()
        let limit = Double(max(10, count / Int(format.sampleRate) + 5))
        while done.wait(timeout: .now() + .milliseconds(16)) == .timedOut {
            let elapsed = Date().timeIntervalSince(started)
            if elapsed > limit { break }
            let index = Int(elapsed * 60)
            Stage.shared.setLevel(index < envelope.count ? envelope[index] : 0)
        }
    }
}

// MARK: - Systemröst (reserv)

private final class SystemSpeaker: Speaker {
    let synthesizer = AVSpeechSynthesizer()
    let voice: AVSpeechSynthesisVoice?

    init() {
        let code = Prefs.language.speechCode
        let wanted: AVSpeechSynthesisVoiceGender = Prefs.gender == .male ? .male : .female
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == code }
        let matching = all.filter { $0.gender == wanted }
        // Högst kvalitet först: premium > förbättrad > standard. Rätt kön om det finns.
        voice = (matching.isEmpty ? all : matching).max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: code)
        print("(Röst: \(voice?.name ?? "standard"), kvalitet \(voice?.quality.rawValue ?? 0))")
    }

    func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)

        let start = Date()
        while synthesizer.isSpeaking || Date().timeIntervalSince(start) < 0.3 {
            // Systemrösten ger ingen ljudnivå: låt animationen pulsera i talets takt.
            let t = Date().timeIntervalSince(start)
            Stage.shared.setLevel(Float(0.35 + 0.3 * abs(sin(t * 9)) * abs(sin(t * 2.3))))
            if Thread.isMainThread {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            } else {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if Date().timeIntervalSince(start) > 120 { break }
        }
    }
}
