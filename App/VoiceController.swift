import ActivityKit
import AVFoundation
import Speech
import UIKit

/// Listens, shows live words, stops when you stop, then saves.
@MainActor
final class VoiceController: ObservableObject {
    static let shared = VoiceController()

    enum Phase: Equatable {
        case idle, listening, thinking
        case saved([Entry])
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var transcript = ""

    /// True while the audio session stays open after talking, which makes Talk in the island reliable.
    private(set) var isWarm = false
    /// True after iOS refused to start the microphone from the island. Talk then opens the app instead.
    private(set) var backgroundBlocked = false

    private var engine = AVAudioEngine()
    /// True only while a tap is on the microphone. Touching the microphone input before
    /// iOS is set up to record leaves it in a broken state, so nothing else touches it.
    private var tapped = false
    private var transcriber: LiveTranscriber?
    private var modelReady = false
    private var run = 0
    private var ticker: Task<Void, Never>?
    private var resetTimer: Task<Void, Never>?
    private var coolTimer: Task<Void, Never>?
    private var keepAlive: AVAudioPlayer?
    private var lastIslandText = Date.distantPast

    // Listening for when you stop talking
    private var startedAt = Date()
    private var lastVoice = Date()
    private var heardVoice = false
    private var noiseFloor: Float?

    private init() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            guard began else { return }
            Task { @MainActor in VoiceController.shared.interrupted() }
        }
    }

    /// Downloads the newer speech model in the background, so the first use is fast.
    func prepare() {
        guard !modelReady else { return }
        if #available(iOS 26.0, *) {
            Task { modelReady = await ModernTranscriber.prepare(locale: .current) }
        }
    }

    var worksOffline: Bool {
        if modelReady { return true }
        return LegacyTranscriber(locale: .current, hints: []).worksOffline
    }

    private func makeTranscriber() -> LiveTranscriber {
        if #available(iOS 26.0, *), modelReady {
            return ModernTranscriber(locale: .current)
        }
        return LegacyTranscriber(locale: .current, hints: ["spent", "remind me", "note", "bucks"] + Store.shared.recentTitles)
    }

    // MARK: Permission

    static func requestPermission() async -> Bool {
        let mic = await AVAudioApplication.requestRecordPermission()
        let speech = await speechPermission()
        return mic && speech
    }

    private nonisolated static func speechPermission() async -> Bool {
        await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }

    // MARK: Start

    /// From a tap on the island, or the mic button in the app.
    func startFromApp(jumpBack: Bool = false) {
        guard phase != .listening, phase != .thinking else { return }
        Task {
            guard await Self.requestPermission() else {
                fail("Turn on Microphone and Speech Recognition for QuickSay in Settings.")
                return
            }
            await begin(fromBackground: false)
            if jumpBack, phase == .listening {
                // Let the island show Listening, then hand back to the Home Screen.
                try? await Task.sleep(for: .milliseconds(250))
                Self.goToHomeScreen()
            }
        }
    }

    /// From Talk in the island, without opening the app.
    func startFromIsland() async {
        guard phase != .listening, phase != .thinking else { return }
        await begin(fromBackground: UIApplication.shared.applicationState != .active)
    }

    private func begin(fromBackground: Bool) async {
        resetTimer?.cancel()
        stopAudio()
        run += 1
        let myRun = run
        do {
            let session = AVAudioSession.sharedInstance()
            if !isWarm {
                try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
                try session.setActive(true)
            }
            var format = engine.inputNode.outputFormat(forBus: 0)
            if format.sampleRate == 0 || format.channelCount == 0 {
                // The input was set up too early. Start over with a fresh audio engine.
                engine = AVAudioEngine()
                format = engine.inputNode.outputFormat(forBus: 0)
            }
            guard format.sampleRate > 0, format.channelCount > 0 else {
                fail("The microphone is busy. Close other apps using it and try again.")
                return
            }
            let transcriber = makeTranscriber()
            self.transcriber = transcriber
            tapped = true
            try await transcriber.start(
                input: engine.inputNode, format: format,
                onText: { words in Task { @MainActor in VoiceController.shared.heard(words, run: myRun) } },
                onLevel: { level in Task { @MainActor in VoiceController.shared.level(level, run: myRun) } })
            engine.prepare()
            try engine.start()
            guard myRun == run else { return }

            transcript = ""
            heardVoice = false
            noiseFloor = nil
            startedAt = Date()
            lastVoice = Date()
            backgroundBlocked = false
            phase = .listening
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            IslandController.shared.show(.listening)
            watchForQuiet(run: myRun)
        } catch {
            stopAudio()
            if fromBackground {
                backgroundBlocked = true
                fail("Tap to talk. iOS wants QuickSay opened first.")
            } else {
                fail("Could not start listening. Try again.")
            }
        }
    }

    // MARK: While listening

    private func heard(_ words: String, run: Int) {
        guard run == self.run, phase == .listening, !words.isEmpty, words != transcript else { return }
        transcript = words
        if !heardVoice {
            heardVoice = true
            lastVoice = Date()
        }
        if Date().timeIntervalSince(lastIslandText) > 0.25 {
            lastIslandText = Date()
            IslandController.shared.show(.listening, text: words)
        }
    }

    /// Tracks the room's background noise and notices when you are speaking above it.
    private func level(_ decibels: Float, run: Int) {
        guard run == self.run, phase == .listening else { return }
        guard let floor = noiseFloor else {
            noiseFloor = decibels
            return
        }
        noiseFloor = decibels < floor ? decibels : floor + 0.02
        if decibels > max(floor + 12, -52) {
            heardVoice = true
            lastVoice = Date()
        }
    }

    private func watchForQuiet(run: Int) {
        ticker?.cancel()
        ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard run == self.run, phase == .listening else { return }
                let now = Date()
                let elapsed = now.timeIntervalSince(startedAt)
                if !heardVoice {
                    if elapsed > 7 {
                        giveUp("I didn't hear anything.")
                        return
                    }
                    continue
                }
                let quiet = now.timeIntervalSince(lastVoice)
                let needed = transcript.isEmpty ? 3.0 : Endpoint.quietNeeded(after: transcript)
                if quiet >= needed || elapsed > 30 {
                    // A separate task, because finish() stops this one.
                    Task { await self.finish() }
                    return
                }
            }
        }
    }

    // MARK: Finish

    func finish() async {
        guard phase == .listening else { return }
        let background = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(background) }

        phase = .thinking
        ticker?.cancel()
        run += 1
        IslandController.shared.show(.thinking, text: transcript)
        if engine.isRunning { engine.stop() }
        removeTap()
        settleSession()
        let final = await transcriber?.finish() ?? ""
        transcriber = nil
        if !final.isEmpty { transcript = final }
        guard phase == .thinking else { return }

        if let command = VoiceCommand.match(transcript) {
            phase = .idle
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            switch command {
            case .focus(let minutes): IslandController.shared.startFocus(minutes: minutes)
            case .stopFocus: IslandController.shared.stopFocus()
            case .goodNight: Moments.goodNight()
            case .goodMorning: Moments.goodMorning()
            }
            return
        }

        let items = SpeechParser.parse(transcript)
        guard !items.isEmpty else {
            fail("I didn't catch that.", for: .seconds(2))
            return
        }
        let saved = Store.shared.add(items)
        phase = .saved(saved)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // When you're not looking at the app, the island pops open to confirm what was saved.
        let popUp = UIApplication.shared.applicationState == .active ? nil : Moments.savedAlert(saved)
        IslandController.shared.show(.saved, mood: saved.allSatisfy { $0.kind == .reminder } ? .wink : .happy,
                                     alert: popUp)
        await returnToRest(after: .seconds(3))
    }

    func cancel() {
        guard phase != .idle else { return }
        run += 1
        stopAudio()
        settleSession()
        phase = .idle
        IslandController.shared.show(.resting)
    }

    private func giveUp(_ message: String) {
        run += 1
        stopAudio()
        settleSession()
        fail(message, for: .seconds(2))
    }

    func undo() async {
        guard phase != .listening, phase != .thinking else { return }
        resetTimer?.cancel()
        Store.shared.undoLast()
        phase = .idle
        IslandController.shared.show(.resting)
    }

    private func fail(_ message: String, for time: Duration = .seconds(5)) {
        stopAudio()
        phase = .failed(message)
        IslandController.shared.show(.message, text: message)
        Task { await returnToRest(after: time) }
    }

    private func returnToRest(after time: Duration) async {
        resetTimer?.cancel()
        let timer = Task {
            try? await Task.sleep(for: time)
            guard !Task.isCancelled else { return }
            phase = .idle
            IslandController.shared.show(.resting)
        }
        resetTimer = timer
        await timer.value
    }

    private func stopAudio() {
        ticker?.cancel()
        if engine.isRunning { engine.stop() }
        removeTap()
        transcriber?.cancel()
        transcriber = nil
    }

    private func removeTap() {
        guard tapped else { return }
        engine.inputNode.removeTap(onBus: 0)
        tapped = false
    }

    /// Sends QuickSay to the background, like swiping up. This uses an undocumented iOS command:
    /// fine for your own phone, but the App Store would reject it. Settings can turn it off.
    private static func goToHomeScreen() {
        UIControl().sendAction(NSSelectorFromString("suspend"), to: UIApplication.shared, for: nil)
    }

    // MARK: Staying ready

    /// Keeps the audio session open for a while after you talk, so Talk works over other apps.
    /// The microphone itself is off during this time. Settings can change or turn off this.
    private func settleSession() {
        let minutes = Store.shared.settings.keepVoiceReady ? Store.shared.settings.readyMinutes : 0
        guard minutes > 0 else { coolDown(); return }
        if keepAlive == nil {
            keepAlive = try? AVAudioPlayer(data: Self.silence)
            keepAlive?.numberOfLoops = -1
            keepAlive?.volume = 0
        }
        isWarm = keepAlive?.play() ?? false
        coolTimer?.cancel()
        coolTimer = Task {
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled else { return }
            if phase == .listening { settleSession(); return }
            coolDown()
        }
    }

    func coolDown() {
        coolTimer?.cancel()
        keepAlive?.stop()
        isWarm = false
        if phase != .listening {
            if engine.isRunning { engine.stop() }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        IslandController.shared.refresh()
    }

    private func interrupted() {
        run += 1
        stopAudio()
        keepAlive?.stop()
        coolTimer?.cancel()
        isWarm = false
        phase = .idle
        IslandController.shared.show(.resting)
    }

    /// One second of silent sound, built as a tiny WAV file.
    private static let silence: Data = {
        let rate: UInt32 = 8000
        let bytes = rate * 2
        var data = Data()
        func text(_ s: String) { data.append(contentsOf: s.utf8) }
        func number<T: FixedWidthInteger>(_ n: T) { withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) } }
        text("RIFF"); number(UInt32(36) + bytes); text("WAVE")
        text("fmt "); number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(rate); number(rate * 2); number(UInt16(2)); number(UInt16(16))
        text("data"); number(bytes)
        data.append(Data(count: Int(bytes)))
        return data
    }()
}
