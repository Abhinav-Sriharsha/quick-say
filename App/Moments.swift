import ActivityKit
import Foundation

/// The companion moments: what the creature says and which animation it plays.
@MainActor
enum Moments {

    /// The pop-up after saving something while you're in another app.
    static func savedAlert(_ saved: [Entry]) -> AlertConfiguration? {
        guard let first = saved.first else { return nil }
        let store = Store.shared
        var body: String
        switch first.kind {
        case .expense:
            body = saved.map { "\($0.title) \(store.money($0.cents ?? 0))" }.joined(separator: ", ")
            let left = store.leftToday
            body += left < 0 ? " · \(store.money(-left)) over today" : " · \(store.money(left)) left today"
        case .reminder:
            body = first.title
            if first.whenHome == true {
                body += " · when you get home"
            } else if let due = first.due {
                body += " · " + due.formatted(date: .omitted, time: .shortened)
            }
        case .note:
            body = first.title
        }
        return AlertConfiguration(title: "Saved", body: "\(body)", sound: .default)
    }

    /// Arriving home: any "when I get home" reminders, with a wave.
    static func welcomeHome() {
        let store = Store.shared
        let waiting = store.homeReminders
        if waiting.isEmpty {
            IslandController.shared.moment(.welcome, title: "Welcome home",
                                           body: "\(store.money(store.spentToday)) spent today.", alert: false)
            return
        }
        let body = waiting.map(\.title).joined(separator: " · ")
        IslandController.shared.moment(.welcome, title: "Welcome home", body: body, seconds: 15)
        Notifier.now("Welcome home", body)
    }

    /// Plugging in at night (from a Shortcuts automation) or saying "good night".
    static func goodNight() {
        let store = Store.shared
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: Date())
        guard hour >= 18 || hour < 4 else {
            // Plugged in during the day: just a happy snack.
            IslandController.shared.moment(.celebrate, title: "Charging", body: "Thanks for the snack!", alert: false)
            return
        }
        var body = "Today: \(store.money(store.spentToday)) spent, \(store.todayCount) saved."
        if let first = store.firstReminderTomorrow, let due = first.due {
            body += " Tomorrow: \(first.title) at \(due.formatted(date: .omitted, time: .shortened))."
        }
        // Sleep until 6 AM.
        let start = calendar.startOfDay(for: Date())
        let sixToday = calendar.date(byAdding: .hour, value: 6, to: start) ?? Date()
        let tomorrowSix = calendar.date(byAdding: .day, value: 1, to: sixToday) ?? sixToday
        store.settings.sleepingUntil = sixToday > Date() ? sixToday : tomorrowSix
        IslandController.shared.moment(.bedtime, title: "Good night", body: body, mood: .sleeping, seconds: 60)
    }

    /// Unplugging in the morning (from a Shortcuts automation), saying "good morning",
    /// or the first time you open the app after 5 AM.
    static func goodMorning() {
        let store = Store.shared
        store.settings.sleepingUntil = nil
        store.settings.lastMorning = Date()
        var body = "\(store.money(store.leftToday)) to spend today."
        if let first = store.firstReminderToday, let due = first.due {
            body += " First up: \(first.title) at \(due.formatted(date: .omitted, time: .shortened))."
        }
        IslandController.shared.moment(.morning, title: "Good morning", body: body, seconds: 12)
    }

    /// Says good morning once a day, the first time the app opens after 5 AM.
    static func morningIfNeeded() {
        let store = Store.shared
        let calendar = Calendar.current
        guard calendar.component(.hour, from: Date()) >= 5, calendar.component(.hour, from: Date()) < 12 else { return }
        if let last = store.settings.lastMorning, calendar.isDateInToday(last) { return }
        goodMorning()
    }
}
