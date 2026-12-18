import ActivityKit
import Foundation
import UserNotifications

/// Starts, updates and restarts the Dynamic Island.
@MainActor
final class IslandController {
    static let shared = IslandController()

    private typealias State = QuickSayAttributes.ContentState
    typealias Phase = QuickSayAttributes.ContentState.Phase

    private var activity: Activity<QuickSayAttributes>?
    private var phase: Phase = .resting
    private var text = ""
    private var savedMood: Mood = .happy
    private var queued: ActivityContent<QuickSayAttributes.ContentState>?
    private var queuedAlert: AlertConfiguration?
    private var sending = false
    private var restartedThisLaunch = false
    private var awakeUntil = Date()
    private var awakeSince = Date()
    private var dozeTimer: Task<Void, Never>?

    // Moments ("Welcome home", "Good night") and the focus timer
    private var momentTitle = ""
    private var momentMood: Mood = .happy
    private var routine: Routine?
    private var routineSince = Date()
    private var momentUntil = Date()
    private var momentTimer: Task<Void, Never>?
    private(set) var focusUntil: Date?
    private var focusMinutes = 0
    private var focusTimer: Task<Void, Never>?

    private static let focusNotice = "focus-done"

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

    /// Makes sure an island exists, for moments that happen while the app is in the background.
    private func ensureActivity() {
        if activity == nil || activity?.activityState == .ended || activity?.activityState == .dismissed {
            activity = Activity<QuickSayAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
        }
        if activity == nil { start() }
    }

    func show(_ phase: Phase, text: String = "", mood: Mood = .happy, alert: AlertConfiguration? = nil) {
        // After talking, a running focus timer comes back instead of plain resting.
        self.phase = phase == .resting && isFocusing ? .focus : phase
        self.text = String(text.suffix(120))
        savedMood = mood
        if phase == .saved {
            routine = .celebrate
            routineSince = Date()
        }
        wake()
        refresh(alert: alert)
    }

    // MARK: Moments

    /// Pops the island open with a message and an animation, then settles back after `seconds`.
    func moment(_ routine: Routine, title: String, body: String, mood: Mood = .happy,
                seconds: Double = 10, alert: Bool = true) {
        ensureActivity()
        phase = .moment
        self.routine = routine
        routineSince = Date()
        momentTitle = title
        momentMood = mood
        momentUntil = Date().addingTimeInterval(seconds)
        text = String(body.suffix(160))
        wake()
        let popUp = alert ? AlertConfiguration(title: "\(title)", body: "\(body)", sound: .default) : nil
        refresh(alert: popUp)
        momentTimer?.cancel()
        momentTimer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, self.phase == .moment else { return }
            self.show(.resting)
        }
    }

    // MARK: Focus

    var isFocusing: Bool { (focusUntil ?? .distantPast) > Date() }

    func startFocus(minutes: Int) {
        let minutes = max(1, min(minutes, 180))
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        focusUntil = end
        focusMinutes = minutes
        routine = .focus
        routineSince = Date()

        // A notification marks the end even if the app isn't running then.
        let content = UNMutableNotificationContent()
        content.title = "Focus done"
        content.body = "\(minutes) minutes. Nice work!"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes) * 60, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.focusNotice, content: content, trigger: trigger))

        ensureActivity()
        show(.focus, alert: AlertConfiguration(title: "Focus: \(minutes) min", body: "I'll keep the time.", sound: .default))
        focusTimer?.cancel()
        focusTimer = Task {
            try? await Task.sleep(for: .seconds(Double(minutes) * 60))
            guard !Task.isCancelled else { return }
            self.finishFocus(completed: true)
        }
    }

    func stopFocus() {
        guard focusUntil != nil else { return }
        finishFocus(completed: false)
    }

    private func finishFocus(completed: Bool) {
        focusTimer?.cancel()
        focusUntil = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.focusNotice])
        if completed {
            moment(.celebrate, title: "Focus done", body: "\(focusMinutes) minutes. Nice work!")
        } else {
            show(.resting)
        }
    }

    // MARK: Updating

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
    /// An alert pops the island open (or shows a banner on the Lock Screen).
    func refresh(alert: AlertConfiguration? = nil) {
        guard activity != nil else { return }
        queued = content()
        if let alert { queuedAlert = alert }
        guard !sending else { return }
        sending = true
        Task {
            while let next = queued {
                queued = nil
                let alert = queuedAlert
                queuedAlert = nil
                if let alert {
                    await activity?.update(next, alertConfiguration: alert)
                } else {
                    await activity?.update(next)
                }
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
        state.focusUntil = focusUntil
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

        // The island redraws itself as "stale" at this time, even if the app isn't running.
        var staleAt: Date?
        switch phase {
        case .resting, .message:
            state.mood = store.restingMood
            staleAt = store.settings.idleStyle != .stay ? awakeUntil : nil
        case .listening:
            state.mood = .listening
        case .thinking:
            state.mood = .thinking
        case .saved:
            state.mood = savedMood
            state.routine = .celebrate
            state.routineSince = routineSince
        case .moment:
            state.mood = momentMood
            state.title = momentTitle
            state.routine = routine
            state.routineSince = routineSince
            staleAt = momentUntil          // then the island shows the plain creature
        case .focus:
            state.mood = .listening
            state.title = "Focus"
            state.routine = .focus
            state.routineSince = routineSince
            staleAt = focusUntil           // then the island shows "Focus done"
        }
        return ActivityContent(state: state, staleDate: staleAt)
    }
}
