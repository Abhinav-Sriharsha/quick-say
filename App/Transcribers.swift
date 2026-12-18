import AVFoundation
import Speech

/// Turns live microphone sound into words.
/// iOS 26 and later use Apple's newer on-device speech model, which is faster and more accurate.
/// Older iOS uses the classic recognizer.
@MainActor
protocol LiveTranscriber: AnyObject {
    /// Installs a tap on the microphone. The caller starts and stops the audio engine.
    func start(input: AVAudioInputNode, format: AVAudioFormat,
               onText: @escaping @Sendable (String) -> Void,
               onLevel: @escaping @Sendable (Float) -> Void) async throws
    /// Called after the microphone stops. Returns the final words.
    func finish() async -> String
    func cancel()
}

enum VoiceError: Error {
    case unavailable
}

enum AudioLevel {
    /// Loudness of one slice of sound, in decibels (silence is about -60, speech about -30).
    nonisolated static func decibels(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return -160 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        return 10 * log10(max(sum / Float(count), 1e-12))
    }
}

// MARK: - iOS 26 and later

@available(iOS 26.0, *)
@MainActor
final class ModernTranscriber: LiveTranscriber {
    private let locale: Locale
    private var analyzer: SpeechAnalyzer?
    private var feed: AsyncStream<AnalyzerInput>.Continuation?
    private var reader: Task<String, Never>?
    private var latest = ""

    init(locale: Locale) {
        self.locale = locale
    }

    /// Downloads the speech model for this language the first time. Returns false if it can't be used.
    static func prepare(locale: Locale) async -> Bool {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return false }
        let module = makeModule(supported)
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            return true
        } catch {
            return false
        }
    }

    private static func makeModule(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [],
                          reportingOptions: [.volatileResults], attributeOptions: [])
    }

    func start(input: AVAudioInputNode, format: AVAudioFormat,
               onText: @escaping @Sendable (String) -> Void,
               onLevel: @escaping @Sendable (Float) -> Void) async throws {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw VoiceError.unavailable
        }
        let module = Self.makeModule(supported)
        let analyzer = SpeechAnalyzer(modules: [module])
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]),
              let converter = AVAudioConverter(from: format, to: target) else {
            throw VoiceError.unavailable
        }
        let (stream, feed) = AsyncStream<AnalyzerInput>.makeStream()
        self.analyzer = analyzer
        self.feed = feed

        // Settled words stay; the last few words keep changing until they settle too.
        reader = Task { [weak self] in
            var settled = ""
            var moving = ""
            do {
                for try await result in module.results {
                    let words = String(result.text.characters)
                    if result.isFinal {
                        settled += words
                        moving = ""
                    } else {
                        moving = words
                    }
                    let all = (settled + moving).trimmingCharacters(in: .whitespacesAndNewlines)
                    self?.latest = all
                    onText(all)
                }
            } catch {}
            return (settled + moving).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        try await analyzer.start(inputSequence: stream)
        Self.tap(input, format: format, converter: converter, target: target, feed: feed, onLevel: onLevel)
    }

    private nonisolated static func tap(_ node: AVAudioInputNode, format: AVAudioFormat,
                                        converter: AVAudioConverter, target: AVAudioFormat,
                                        feed: AsyncStream<AnalyzerInput>.Continuation,
                                        onLevel: @escaping @Sendable (Float) -> Void) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            onLevel(AudioLevel.decibels(buffer))
            let ratio = target.sampleRate / format.sampleRate
            let room = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: room) else { return }
            var handedOver = false
            var problem: NSError?
            converter.convert(to: converted, error: &problem) { _, status in
                if handedOver {
                    status.pointee = .noDataNow
                    return nil
                }
                handedOver = true
                status.pointee = .haveData
                return buffer
            }
            if problem == nil, converted.frameLength > 0 {
                feed.yield(AnalyzerInput(buffer: converted))
            }
        }
    }

    func finish() async -> String {
        let analyzer = self.analyzer
        let reader = self.reader
        feed?.finish()
        feed = nil
        // Give the model up to 1.5 seconds to settle the last words.
        let final: String? = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                try? await analyzer?.finalizeAndFinishThroughEndOfInput()
                return await reader?.value
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(1500))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        self.analyzer = nil
        self.reader = nil
        if let final, !final.isEmpty { return final }
        return latest
    }

    func cancel() {
        feed?.finish()
        feed = nil
        reader?.cancel()
        reader = nil
        let analyzer = self.analyzer
        self.analyzer = nil
        Task { await analyzer?.cancelAndFinishNow() }
    }
}

// MARK: - Older iOS

@MainActor
final class LegacyTranscriber: LiveTranscriber {
    private let recognizer: SFSpeechRecognizer?
    private let hints: [String]
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var latest = ""
    private var settled = false

    init(locale: Locale, hints: [String]) {
        recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        self.hints = hints
    }

    var worksOffline: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    func start(input: AVAudioInputNode, format: AVAudioFormat,
               onText: @escaping @Sendable (String) -> Void,
               onLevel: @escaping @Sendable (Float) -> Void) async throws {
        guard let recognizer, recognizer.isAvailable else { throw VoiceError.unavailable }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.taskHint = .dictation
        request.contextualStrings = hints
        self.request = request
        Self.tap(input, format: format, request: request, onLevel: onLevel)
        task = Self.recognize(request, with: recognizer) { [weak self] words, final in
            Task { @MainActor in
                guard let self else { return }
                if let words, !words.isEmpty {
                    self.latest = words
                    onText(words)
                }
                if final { self.settled = true }
            }
        }
    }

    private nonisolated static func tap(_ node: AVAudioInputNode, format: AVAudioFormat,
                                        request: SFSpeechAudioBufferRecognitionRequest,
                                        onLevel: @escaping @Sendable (Float) -> Void) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            onLevel(AudioLevel.decibels(buffer))
            request.append(buffer)
        }
    }

    private nonisolated static func recognize(_ request: SFSpeechAudioBufferRecognitionRequest,
                                              with recognizer: SFSpeechRecognizer,
                                              handler: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            handler(result?.bestTranscription.formattedString, (result?.isFinal ?? false) || error != nil)
        }
    }

    func finish() async -> String {
        request?.endAudio()
        for _ in 0..<8 where !settled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        task?.cancel()
        task = nil
        request = nil
        return latest
    }

    func cancel() {
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
    }
}

// MARK: - When to stop listening

enum Endpoint {
    /// Words that mean the sentence isn't finished yet.
    private static let unfinished: Set<String> = [
        "on", "for", "at", "to", "and", "the", "a", "an", "of", "in", "by", "my", "with", "about", "is", "was",
        "spent", "spend", "paid", "bought", "remind", "me", "note", "plus", "then", "around", "like", "um", "uh",
        "from", "it", "that", "some", "cost", "costs"
    ]

    /// How many seconds of quiet to wait before saving what was said.
    /// A sentence that already reads as complete saves quickly; one that trails off gets more time.
    static func quietNeeded(after text: String) -> Double {
        if VoiceCommand.match(text) != nil { return 0.9 }
        let words = text.lowercased()
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "." }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
            .filter { !$0.isEmpty }
        guard let last = words.last else { return 3.0 }
        if unfinished.contains(last) { return 2.4 }

        let items = SpeechParser.parse(text)
        guard let first = items.first else { return 2.4 }
        switch first.kind {
        case .expense:
            let complete = items.allSatisfy { ($0.cents ?? 0) > 0 && $0.title != "Expense" }
            return complete ? 0.9 : 2.4
        case .reminder:
            if first.title == "Reminder" { return 2.4 }
            return first.due == nil ? 1.6 : 0.9
        case .note:
            if Rx.moneyVerb.first(in: text) != nil { return 2.4 }   // "spent ..." with no amount yet
            return words.count < 3 ? 2.0 : 1.4
        }
    }
}
