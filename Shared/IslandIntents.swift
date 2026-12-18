import AppIntents

/// The island buttons run inside the app's process. The app fills these in when it launches,
/// so the widget extension does not need to know about microphones or storage.
enum IslandActions {
    static var talk: (@MainActor () async -> Void)?
    static var finish: (@MainActor () async -> Void)?
    static var undo: (@MainActor () async -> Void)?
}

/// Starts listening in the island without opening the app. Used by the island's Talk button,
/// the Control Center / Action button control, Back Tap and Shortcuts.
struct TalkIntent: AudioRecordingIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Listen with QuickSay"
    static var description = IntentDescription("Starts listening in the Dynamic Island without opening QuickSay.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await IslandActions.talk?()
        return .result()
    }
}

struct FinishIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Done talking"
    static var isDiscoverable: Bool = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await IslandActions.finish?()
        return .result()
    }
}

struct UndoIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Undo"
    static var isDiscoverable: Bool = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await IslandActions.undo?()
        return .result()
    }
}
