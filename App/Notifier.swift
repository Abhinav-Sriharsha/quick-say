import Foundation
import UserNotifications

/// Reminder alerts and the one evening nudge.
enum Notifier {
    private static let nudgeID = "evening-nudge"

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

    static func scheduleNudge(_ settings: AppSettings) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [nudgeID])
        guard settings.nudgeOn else { return }
        let content = UNMutableNotificationContent()
        content.title = "Anything you missed today?"
        content.sound = .default
        var time = DateComponents()
        time.hour = settings.nudgeMinutes / 60
        time.minute = settings.nudgeMinutes % 60
        center.add(UNNotificationRequest(
            identifier: nudgeID, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)))
    }
}
