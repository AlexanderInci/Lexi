import CSherpaOnnx
import Foundation

/// Lexi känner igen användarens röst. Varje gång användaren säger "Lexi" lär sig Lexi lite mer om hur
/// rösten låter (ett röstavtryck, ett par hundra tal). När Lexi är vaken behövs då inte namnet,
/// men bara användarens röst räknas: en tv eller någon annan i rummet väcker inget.
/// Allt sker lokalt. Modellen (CAM++, Apache-2.0) hämtas första gången, cirka 30 MB.
enum SpeakerID {
    private static let modelName = "3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx"
    private static let modelSHA = "98daf9bcf1c8abf3db374fec4c27a5eda7c58705bb3f180d057b085a72a88bb5"
    private static let profileKey = "LexiVoiceProfile"
    private static let countKey = "LexiVoiceProfileCount"
    /// Så lika måste rösterna vara (cosinuslikhet). Uppmätt med olika röster, se README.
    static let threshold: Float = 0.5
    /// Så många exempel behövs innan Lexi börjar skilja på röster.
    static let samplesNeeded = 3

    private static let lock = NSLock()
    nonisolated(unsafe) private static var extractor: OpaquePointer?
    nonisolated(unsafe) private static var loading = false

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Lexi/speaker")
    }
    private static var modelFile: URL {
        // Utvecklarläge: SAI_SPEAKER_MODEL pekar på en modellfil.
        if let custom = ProcessInfo.processInfo.environment["SAI_SPEAKER_MODEL"] { return URL(fileURLWithPath: custom) }
        return folder.appendingPathComponent(modelName)
    }

    /// Väntar tills modellen är laddad (utvecklarläge).
    static func waitUntilReady(seconds: Double) async -> Bool {
        prepare()
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            lock.lock(); let ready = extractor != nil; lock.unlock()
            if ready { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    // MARK: - Modellen

    /// Laddar modellen, och hämtar den först i bakgrunden om den saknas.
    static func prepare() {
        lock.lock()
        if extractor != nil || loading { lock.unlock(); return }
        loading = true
        lock.unlock()
        Task.detached(priority: .utility) {
            defer { lock.lock(); loading = false; lock.unlock() }
            if !FileManager.default.fileExists(atPath: modelFile.path) {
                guard !SAIFolders.dryRun, download() else { return }
            }
            let path = strdup(modelFile.path), provider = strdup("cpu")
            defer { free(path); free(provider) }
            var config = SherpaOnnxSpeakerEmbeddingExtractorConfig()
            config.model = UnsafePointer(path)
            config.num_threads = 1
            config.debug = 0
            config.provider = UnsafePointer(provider)
            guard let created = SherpaOnnxCreateSpeakerEmbeddingExtractor(&config) else {
                print("(Kunde inte ladda röstigenkänningen.)")
                return
            }
            lock.lock(); extractor = created; lock.unlock()
            print("(Röstigenkänning redo, \(count) exempel på din röst.)")
        }
    }

    private static func download() -> Bool {
        let address = "https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/\(modelName)"
        guard let url = URL(string: address) else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 120
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var data: Data?
        URLSession.shared.dataTask(with: request) { body, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { data = body }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 130)
        guard let data else { return false }
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appendingPathComponent("hämtas.onnx")
        guard (try? data.write(to: temporary)) != nil else { return false }
        // Kontrollsumma: bara exakt den modell Lexi är testad med.
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
        check.arguments = ["-a", "256", temporary.path]
        let pipe = Pipe()
        check.standardOutput = pipe
        guard (try? check.run()) != nil else { return false }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        check.waitUntilExit()
        guard output.hasPrefix(modelSHA) else { try? fm.removeItem(at: temporary); return false }
        try? fm.removeItem(at: modelFile)
        return (try? fm.moveItem(at: temporary, to: modelFile)) != nil
    }

    /// Röstavtrycket för ett ljud (normerat), eller nil om modellen inte är redo eller ljudet är för kort.
    static func embedding(_ samples: [Float], rate: Double) -> [Float]? {
        guard samples.count > Int(rate * 1.0) else { return nil }  // minst en sekund tal
        lock.lock(); defer { lock.unlock() }
        guard let ex = extractor else { return nil }
        guard let stream = SherpaOnnxSpeakerEmbeddingExtractorCreateStream(ex) else { return nil }
        defer { SherpaOnnxDestroyOnlineStream(stream) }
        let audio = resampled(samples, from: rate)
        audio.withUnsafeBufferPointer { buffer in
            SherpaOnnxOnlineStreamAcceptWaveform(stream, 16000, buffer.baseAddress, Int32(buffer.count))
        }
        SherpaOnnxOnlineStreamInputFinished(stream)
        guard SherpaOnnxSpeakerEmbeddingExtractorIsReady(ex, stream) != 0,
              let vector = SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(ex, stream) else { return nil }
        defer { SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding(vector) }
        let dim = Int(SherpaOnnxSpeakerEmbeddingExtractorDim(ex))
        return normalized(Array(UnsafeBufferPointer(start: vector, count: dim)))
    }

    // MARK: - Användarens röst

    static var count: Int { UserDefaults.standard.integer(forKey: countKey) }
    private static var profile: [Float]? { UserDefaults.standard.array(forKey: profileKey) as? [Float] }

    /// Lär sig av ett yttrande där användaren sa "Lexi".
    static func learn(_ samples: [Float], rate: Double) {
        guard !SAIFolders.dryRun, let new = embedding(samples, rate: rate) else { return }
        let n = count
        var mean = new
        if let old = profile, old.count == new.count {
            // Ett rullande medelvärde som väger de senaste 20 exemplen.
            let weight = 1 / Float(min(n + 1, 20))
            mean = normalized(zip(old, new).map { $0 * (1 - weight) + $1 * weight })
        }
        UserDefaults.standard.set(mean, forKey: profileKey)
        UserDefaults.standard.set(n + 1, forKey: countKey)
    }

    /// Är det användarens röst? nil = vet inte (modellen inte redo, för få exempel eller för kort ljud).
    static func isUser(_ samples: [Float], rate: Double) -> (match: Bool, score: Float)? {
        guard count >= samplesNeeded, let profile, let voice = embedding(samples, rate: rate),
              profile.count == voice.count else { return nil }
        let score = zip(profile, voice).reduce(0) { $0 + $1.0 * $1.1 }
        return (score >= threshold, score)
    }

    static func similarity(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: profileKey)
        UserDefaults.standard.removeObject(forKey: countKey)
    }

    /// Till 16 kHz, som modellen vill ha (linjär interpolation räcker för ett röstavtryck).
    private static func resampled(_ samples: [Float], from rate: Double) -> [Float] {
        guard rate != 16000, !samples.isEmpty else { return samples }
        let step = rate / 16000
        let count = Int(Double(samples.count) / step)
        return (0..<count).map { i in
            let position = Double(i) * step
            let index = Int(position)
            let next = min(index + 1, samples.count - 1)
            let fraction = Float(position - Double(index))
            return samples[index] * (1 - fraction) + samples[next] * fraction
        }
    }

    private static func normalized(_ v: [Float]) -> [Float] {
        let length = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return length > 0 ? v.map { $0 / length } : v
    }

    /// "Lexi, glöm min röst".
    static var tool: Tool {
        Tool(name: "forget_my_voice",
             description: "Glömmer det Lexi har lärt sig om hur användarens röst låter.",
             arguments: "{}", risky: false, speaksResult: true) { _ in
            forget()
            return L("Okej, jag har glömt hur din röst låter. Jag lär mig den igen när du säger mitt namn.",
                     "Okay, I've forgotten what your voice sounds like. I'll learn it again when you say my name.")
        }
    }
}
