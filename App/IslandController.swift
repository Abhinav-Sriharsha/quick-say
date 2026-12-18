import ActivityKit
import Foundation

/// Starts, updates and restarts the Dynamic Island.
@MainActor
final class IslandController {
    static let shared = IslandController()

    private typealias State = QuickSayAttributes.ContentState

    private var activity: Activity<QuickSayAttributes>?
    private var phase: QuickSayAttributes.ContentState.Phase = .resting
    private var text = ""
    private var savedMood: Mood = .happy
    private var queued: ActivityContent<QuickSayAttributes.ContentState>?
    private var sending = false
    private var restartedThisLaunch = false
    private var awakeUntil = Date()
    private var awakeSince = Date()
    private var dozeTimer: Task<Void, Never>?

    private init() {
        activity = Activity<QuickSayAttributes>.activities.first
    }

    /// Call when the app comes to the front. iOS ends an island after about 8 hours,
    /// so each visit starts a fresh one when the current one is getting old.
    func start() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        wake()
        let running = Activity<QuickSayAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        if restartedThisLaunch, let current = running.first,
           Date().timeIntervalSince(current.attributes.startedAt) < 2 * 3600 {
            activity = current
            refresh()
            return
        }
        // A new app version may describe the island differently, so the first start after launch begins fresh.
        restartedThisLaunch = true
        let old = Activity<QuickSayAttributes>.activities
        activity = try? Activity.request(
            attributes: QuickSayAttributes(startedAt: Date()),
            content: content(),
            pushType: nil)
        Task {
            for item in old { await item.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func show(_ phase: QuickSayAttributes.ContentState.Phase, text: String = "", mood: Mood = .happy) {
        self.phase = phase
        self.text = String(text.suffix(120))
        savedMood = mood
        wake()
        refresh()
    }

    /// Keeps the creature out for a while, then lets it peek or hide.
    private func wake() {
        let seconds = Double(Store.shared.settings.awayAfterSeconds)
        awakeSince = Date()
        awakeUntil = Date().addingTimeInterval(seconds)
        dozeTimer?.cancel()
        // While the app is still running it tucks the creature away itself.
        // When it isn't, the island's own timer does it.
        dozeTimer = Task {
            try? await Task.sleep(for: .seconds(seconds + 0.5))
            guard !Task.isCancelled else { return }
            refresh()
        }
    }

    /// Sends the latest state. Updates go out one at a time, and only the newest one waits.
    func refresh() {
        guard activity != nil else { return }
        queued = content()
        guard !sending else { return }
        sending = true
        Task {
            while let next = queued {
                queued = nil
                await activity?.update(next)
            }
            sending = false
        }
    }

    private func content() -> ActivityContent<QuickSayAttributes.ContentState> {
        let store = Store.shared
        let voice = VoiceController.shared
        var state = State()
        state.phase = phase
        state.text = text
        state.buddy = store.settings.buddy
        state.spentCents = store.spentToday
        state.limitCents = store.settings.limitCents
        state.weekCents = store.weekTotal
        state.todayCount = store.todayCount
        state.currency = store.settings.currency
        state.voiceReady = voice.isWarm || !voice.backgroundBlocked
        state.idle = store.settings.idleStyle
        state.awakeUntil = awakeUntil
        state.awakeSince = awakeSince
        state.dozing = phase == .resting && Date() >= awakeUntil
        if let last = store.lastSaved {
            state.lastTitle = String(last.title.prefix(30))
            state.lastCents = last.cents
            state.lastDate = last.created
        }
        if let next = store.nextReminder {
            state.nextTitle = String(next.title.prefix(30))
            state.nextDate = next.due
        }
        if let id = store.lastBatch.first, let entry = store.entries.first(where: { $0.id == id }) {
            if store.lastBatch.count == 1, let cents = entry.cents {
                state.undoLabel = "Undo " + Money.format(cents, store.settings.currency)
            } else {
                state.undoLabel = "Undo"
            }
        }
        switch phase {
        case .resting, .message: state.mood = store.restingMood
        case .listening: state.mood = .listening
        case .thinking: state.mood = .thinking
        case .saved: state.mood = savedMood
        }
        // When the idle time runs out, iOS redraws the island as stale, which sends the creature away,
        // even if the app is no longer running.
        let away = phase == .resting && store.settings.idleStyle != .stay ? awakeUntil : nil
        return ActivityContent(state: state, staleDate: away)
    }
}
