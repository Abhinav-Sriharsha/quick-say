import Foundation
import UserNotifications

/// Reminder alerts, the morning brief and the evening recap.
enum Notifier {
    private static let oldNudgeID = "evening-nudge"
    private static let briefDays = 7

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func schedule(_ entry: Entry) {
        guard entry.kind == .reminder, !entry.done, let due = entry.due, due > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = entry.title
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: due)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: entry.id.uuidString, content: content, trigger: trigger))
    }

    static func cancel(_ ids: Set<UUID>) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ids.map(\.uuidString))
    }

    /// Shows a notification right away, for moments like arriving home.
    static func now(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Schedules the next week of morning briefs and evening recaps.
    /// Today's (and tomorrow's) use your real numbers; later days use a general message,
    /// and are rewritten each time something changes.
    @MainActor
    static func scheduleBriefs() {
        let center = UNUserNotificationCenter.current()
        let ids = (0..<briefDays).flatMap { ["morning-\($0)", "evening-\($0)"] } + [oldNudgeID]
        center.removePendingNotificationRequests(withIdentifiers: ids)

        let store = Store.shared
        let settings = store.settings
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        for day in 0..<briefDays {
            guard let date = calendar.date(byAdding: .day, value: day, to: today) else { continue }

            if settings.morningOn, let at = calendar.date(byAdding: .minute, value: settings.morningMinutes, to: date), at > Date() {
                var body = "\(store.money(settings.limitCents)) to spend today."
                if day <= 1, let first = day == 0 ? store.firstReminderToday : store.firstReminderTomorrow, let due = first.due {
                    body += " First up: \(first.title) at \(due.formatted(date: .omitted, time: .shortened))."
                }
                add(center, id: "morning-\(day)", at: at, title: "Good morning", body: body)
            }

            if settings.nudgeOn, let at = calendar.date(byAdding: .minute, value: settings.nudgeMinutes, to: date), at > Date() {
                let body: String
                if day == 0 {
                    body = "Today: \(store.money(store.spentToday)) spent, \(store.todayCount) saved. Anything you missed?"
                } else {
                    body = "Anything you missed today?"
                }
                add(center, id: "evening-\(day)", at: at, title: "Evening recap", body: body)
            }
        }
    }

    private static func add(_ center: UNUserNotificationCenter, id: String, at date: Date, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        center.add(UNNotificationRequest(identifier: id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }
}
