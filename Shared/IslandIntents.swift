import AppIntents

/// The island buttons run inside the app's process. The app fills these in when it launches,
/// so the widget extension does not need to know about microphones or storage.
enum IslandActions {
    static var talk: (@MainActor () async -> Void)?
    static var finish: (@MainActor () async -> Void)?
    static var undo: (@MainActor () async -> Void)?
    static var stopFocus: (@MainActor () async -> Void)?
    static var goodNight: (@MainActor () async -> Void)?
    static var goodMorning: (@MainActor () async -> Void)?
}

/// Starts listening in the island without opening the app. Used by the island's Talk button.
struct TalkIntent: AudioRecordingIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Talk"
    static var isDiscoverable: Bool = false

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

struct StopFocusIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop focus"
    static var isDiscoverable: Bool = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await IslandActions.stopFocus?()
        return .result()
    }
}

/// For a Shortcuts automation: "When charger is connected".
struct GoodNightIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Good night, QuickSay"
    static var description = IntentDescription("The creature recaps your day and goes to sleep in the Dynamic Island.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await IslandActions.goodNight?()
        return .result()
    }
}

/// For a Shortcuts automation: "When charger is disconnected".
struct GoodMorningIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Good morning, QuickSay"
    static var description = IntentDescription("The creature wakes up in the Dynamic Island with your day ahead.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await IslandActions.goodMorning?()
        return .result()
    }
}
