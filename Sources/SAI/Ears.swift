import AVFoundation
import Foundation
import Speech

/// Öronen: gör om tal till text med macOS inbyggda taligenkänning, lokalt på datorn.
final class Ears {
    private let recognizer: SFSpeechRecognizer
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var active: ListenState?
    private var priorityWaiting = 0

    private func activeState() -> ListenState? { lock.lock(); defer { lock.unlock() }; return active }
    private func setActive(_ state: ListenState?) { lock.lock(); active = state; lock.unlock() }
    private func changePriority(_ delta: Int) { lock.lock(); priorityWaiting += delta; lock.unlock() }
    private func priorityPending() -> Bool { lock.lock(); defer { lock.unlock() }; return priorityWaiting > 0 }
    /// Avslutar en pågående lyssning, så att en viktigare kan ta över mikrofonen.
    func stopListening() { activeState()?.update(text: nil, final: true) }

    init?(locale: Locale = Prefs.language.speechLocale) {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else { return nil }
        self.recognizer = recognizer
    }

    /// Ord taligenkänningen ska vara beredd på: namnet och programmen på datorn.
    private static let hints = ["Lexi", "Lexie"] + AppNames.hints

    /// Ljudet från den senaste vanliga lyssningen (kanal 1, appens samplingsfrekvens): för röstigenkänningen.
    private var audio: (samples: [Float], rate: Double) = ([], 48000)
    var lastAudio: (samples: [Float], rate: Double) { lock.lock(); defer { lock.unlock() }; return audio }

    var runsOnDevice: Bool { recognizer.supportsOnDeviceRecognition }

    static func requestAccess() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        let microphone = await AVCaptureDevice.requestAccess(for: .audio)
        return speech && microphone
    }

    /// Lyssnar tills användaren gör en paus och returnerar det som sades.
    /// Returnerar en tom sträng om ingen pratade.
    /// showOnStage: false för avbrottslyssnaren, som inte ska synas i animationen.
    /// yielding: true betyder att lyssningen viker undan för en vanlig lyssning (t.ex. en ja/nej-fråga).
    func listen(pause: TimeInterval = 1.2, idleLimit: TimeInterval = 45, maxDuration: TimeInterval = 30,
                showOnStage: Bool = true, yielding: Bool = false) async throws -> String {
        // Bara en lyssning åt gången.
        if yielding {
            while activeState() != nil || priorityPending() { try await Task.sleep(nanoseconds: 50_000_000) }
        } else {
            changePriority(1)
            stopListening()
            while activeState() != nil { try? await Task.sleep(nanoseconds: 20_000_000) }
            changePriority(-1)
        }
        let state = ListenState()
        setActive(state)
        defer { setActive(nil) }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.contextualStrings = Ears.hints  // hjälper taligenkänningen att höra väckningsordet
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true  // inget ljud lämnar datorn
        }

        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        let collected = AudioCollector()
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            // Ljudet sparas alltid, så att röstigenkänningen kan kolla vem som pratade (även medan Lexi tänker).
            if let samples = buffer.floatChannelData?[0] {
                collected.append(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
            }
            // Ljudnivån till animationen.
            if showOnStage, let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                var sum: Float = 0
                for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
                Stage.shared.setLevel(Stage.level(fromRMS: (sum / Float(buffer.frameLength)).squareRoot()))
            }
        }
        engine.prepare()
        try engine.start()

        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                // Om bästa gissningen missar namnet men en annan gissning har det, välj den.
                var text = result.bestTranscription.formattedString
                if !WakeWord.contains(text),
                   let other = result.transcriptions.first(where: { WakeWord.contains($0.formattedString) }) {
                    text = other.formattedString
                }
                state.update(text: text, final: result.isFinal)
                if showOnStage { Stage.shared.hearing(text) }
            } else if error != nil {
                state.update(text: nil, final: true)
            }
        }

        defer {
            request.endAudio()
            task.cancel()
            engine.stop()
            input.removeTap(onBus: 0)
            if showOnStage { Stage.shared.setLevel(0) }
            let samples = collected.samples
            lock.withLock { audio = (samples, format.sampleRate) }
        }
        let start = Date()
        while true {
            if Task.isCancelled { return "" }
            try? await Task.sleep(nanoseconds: 100_000_000)
            let snapshot = state.snapshot()
            let now = Date()
            if snapshot.final { break }
            if snapshot.text.isEmpty {
                if now.timeIntervalSince(start) > idleLimit { break }  // ingen pratade, börja om
            } else {
                if now.timeIntervalSince(snapshot.lastChange) > pause { break }  // användaren pausade
                if now.timeIntervalSince(start) > maxDuration { break }
            }
        }

        return state.snapshot().text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Samlar ljudet under en lyssning, högst 30 sekunder.
private final class AudioCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: [Float] = []

    func append(_ samples: UnsafeBufferPointer<Float>) {
        lock.lock(); defer { lock.unlock() }
        if buffer.count < 48000 * 30 { buffer.append(contentsOf: samples) }
    }

    var samples: [Float] { lock.lock(); defer { lock.unlock() }; return buffer }
}

private final class ListenState: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    private var lastChange = Date()
    private var final = false

    func update(text newText: String?, final isFinal: Bool) {
        lock.lock(); defer { lock.unlock() }
        if let newText, newText != text {
            text = newText
            lastChange = Date()
        }
        if isFinal { final = true }
    }

    func snapshot() -> (text: String, lastChange: Date, final: Bool) {
        lock.lock(); defer { lock.unlock() }
        return (text, lastChange, final)
    }
}
