import Foundation
import SwiftUI

struct Entry: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: EntryKind
    var title: String
    var cents: Int?
    var category: SpendCategory?
    var created = Date()
    var due: Date?
    var done = false
    /// A reminder for when you next arrive home. Nil in data saved before this existed.
    var whenHome: Bool?
}

struct AppSettings: Codable, Equatable {
    var buddy: Buddy = .hazel
    var limitCents = 4000
    var currency = "USD"
    var nudgeOn = true
    var nudgeMinutes = 21 * 60
    var keepVoiceReady = true
    var readyMinutes = 60
    var idleStyle: IdleStyle = .peek
    var awayAfterSeconds = 60
    var jumpBack = true
    var morningOn = true
    var morningMinutes = 8 * 60
    /// Where home is, for "remind me when I get home". Nil until set in Settings.
    var homeLatitude: Double?
    var homeLongitude: Double?
    /// After "Good night", the creature sleeps until this time.
    var sleepingUntil: Date?
    /// The last day the island said good morning.
    var lastMorning: Date?
    var onboarded = false
}

extension AppSettings {
    /// Reads settings saved by older versions, filling in anything new with its default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        buddy = try c.decodeIfPresent(Buddy.self, forKey: .buddy) ?? d.buddy
        limitCents = try c.decodeIfPresent(Int.self, forKey: .limitCents) ?? d.limitCents
        currency = try c.decodeIfPresent(String.self, forKey: .currency) ?? d.currency
        nudgeOn = try c.decodeIfPresent(Bool.self, forKey: .nudgeOn) ?? d.nudgeOn
        nudgeMinutes = try c.decodeIfPresent(Int.self, forKey: .nudgeMinutes) ?? d.nudgeMinutes
        keepVoiceReady = try c.decodeIfPresent(Bool.self, forKey: .keepVoiceReady) ?? d.keepVoiceReady
        readyMinutes = try c.decodeIfPresent(Int.self, forKey: .readyMinutes) ?? d.readyMinutes
        idleStyle = try c.decodeIfPresent(IdleStyle.self, forKey: .idleStyle) ?? d.idleStyle
        awayAfterSeconds = try c.decodeIfPresent(Int.self, forKey: .awayAfterSeconds) ?? d.awayAfterSeconds
        jumpBack = try c.decodeIfPresent(Bool.self, forKey: .jumpBack) ?? d.jumpBack
        morningOn = try c.decodeIfPresent(Bool.self, forKey: .morningOn) ?? d.morningOn
        morningMinutes = try c.decodeIfPresent(Int.self, forKey: .morningMinutes) ?? d.morningMinutes
        homeLatitude = try c.decodeIfPresent(Double.self, forKey: .homeLatitude)
        homeLongitude = try c.decodeIfPresent(Double.self, forKey: .homeLongitude)
        sleepingUntil = try c.decodeIfPresent(Date.self, forKey: .sleepingUntil)
        lastMorning = try c.decodeIfPresent(Date.self, forKey: .lastMorning)
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? d.onboarded
    }
}

/// Everything lives in one small file on the phone.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    private struct Saved: Codable {
        var entries: [Entry]
        var settings: AppSettings
        var learned: [String: SpendCategory]
    }

    @Published private(set) var entries: [Entry] = []
    @Published var settings = AppSettings() {
        didSet {
            guard settings != oldValue, !loading else { return }
            save()
            if settings.nudgeOn != oldValue.nudgeOn || settings.nudgeMinutes != oldValue.nudgeMinutes
                || settings.morningOn != oldValue.morningOn || settings.morningMinutes != oldValue.morningMinutes {
                Notifier.scheduleBriefs()
            }
            IslandController.shared.refresh()
        }
    }
    private var learned: [String: SpendCategory] = [:]
    private(set) var lastBatch: [UUID] = []
    private var loading = false

    private let file: URL = {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "quicksay.json")
    }()

    private init() {
        loading = true
        if let data = try? Data(contentsOf: file) {
            if let saved = try? JSONDecoder().decode(Saved.self, from: data) {
                entries = saved.entries
                settings = saved.settings
                learned = saved.learned
            } else {
                // Never overwrite data we could not read.
                let backup = file.deletingLastPathComponent().appending(path: "quicksay-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.copyItem(at: file, to: backup)
            }
        }
        loading = false
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(Saved(entries: entries, settings: settings, learned: learned)) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Changes

    @discardableResult
    func add(_ items: [ParsedItem]) -> [Entry] {
        let new = items.map { item in
            Entry(kind: item.kind,
                  title: item.title,
                  cents: item.cents,
                  category: item.kind == .expense ? Categorizer.category(for: item.title, learned: learned) : nil,
                  due: item.due,
                  whenHome: item.whenHome ? true : nil)
        }
        entries.append(contentsOf: new)
        lastBatch = new.map(\.id)
        save()
        new.forEach(Notifier.schedule)
        Notifier.scheduleBriefs()
        return new
    }

    func undoLast() {
        guard !lastBatch.isEmpty else { return }
        let ids = Set(lastBatch)
        lastBatch = []
        remove(ids)
    }

    func delete(_ entry: Entry) { remove([entry.id]) }

    private func remove(_ ids: Set<UUID>) {
        entries.removeAll { ids.contains($0.id) }
        lastBatch.removeAll { ids.contains($0) }
        save()
        Notifier.cancel(ids)
        Notifier.scheduleBriefs()
        IslandController.shared.refresh()
    }

    func update(_ entry: Entry) {
        guard let i = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        if let category = entry.category, category != entries[i].category {
            learned[entry.title.lowercased()] = category
        }
        entries[i] = entry
        save()
        Notifier.cancel([entry.id])
        Notifier.schedule(entry)
        IslandController.shared.refresh()
    }

    func deleteEverything() {
        Notifier.cancel(Set(entries.map(\.id)))
        entries = []
        lastBatch = []
        learned = [:]
        save()
        IslandController.shared.refresh()
    }

    // MARK: Reading

    private var calendar: Calendar { .current }

    var todayExpenses: [Entry] {
        entries.filter { $0.kind == .expense && calendar.isDateInToday($0.created) }
    }

    var spentToday: Int { todayExpenses.reduce(0) { $0 + ($1.cents ?? 0) } }

    var leftToday: Int { settings.limitCents - spentToday }

    var todayCount: Int { entries.filter { calendar.isDateInToday($0.created) }.count }

    var lastSaved: Entry? {
        entries.filter { calendar.isDateInToday($0.created) }.max { $0.created < $1.created }
    }

    var weekTotal: Int { weekExpenses.reduce(0) { $0 + ($1.cents ?? 0) } }

    /// Things you have said before, to help speech recognition on older iOS.
    var recentTitles: [String] {
        var seen = Set<String>()
        return entries.reversed().compactMap { entry -> String? in
            guard entry.kind == .expense, seen.insert(entry.title.lowercased()).inserted else { return nil }
            return entry.title
        }
        .prefix(40)
        .map { $0 }
    }

    /// Open reminders first (soonest on top), then today's expenses and notes, newest first.
    var todayList: [Entry] {
        let open = entries
            .filter { $0.kind == .reminder && !$0.done }
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        let rest = entries
            .filter { $0.kind != .reminder && calendar.isDateInToday($0.created) }
            .sorted { $0.created > $1.created }
        let finished = entries.filter { $0.kind == .reminder && $0.done && calendar.isDateInToday($0.created) }
        return open + rest + finished
    }

    var nextReminder: Entry? {
        entries
            .filter { $0.kind == .reminder && !$0.done && ($0.due ?? .distantPast) > Date() }
            .min { $0.due! < $1.due! }
    }

    var notes: [Entry] {
        entries.filter { $0.kind == .note }.sorted { $0.created > $1.created }
    }

    var weekDays: [Date] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: Date()) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
    }

    var weekExpenses: [Entry] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: Date()) else { return [] }
        return entries.filter { $0.kind == .expense && week.contains($0.created) }
    }

    func spent(on day: Date) -> Int {
        entries.filter { $0.kind == .expense && calendar.isDate($0.created, inSameDayAs: day) }
            .reduce(0) { $0 + ($1.cents ?? 0) }
    }

    struct CategoryTotal: Identifiable {
        var category: SpendCategory
        var cents: Int
        var id: SpendCategory { category }
    }

    struct DayTotal: Identifiable {
        var date: Date
        var cents: Int
        var id: Date { date }
    }

    var weekByCategory: [CategoryTotal] {
        Dictionary(grouping: weekExpenses, by: { $0.category ?? .other })
            .map { group in
                CategoryTotal(category: group.key, cents: group.value.reduce(0) { $0 + ($1.cents ?? 0) })
            }
            .sorted { $0.cents > $1.cents }
    }

    /// How the buddy feels when nothing else is going on.
    var restingMood: Mood {
        if settings.limitCents > 0 {
            if leftToday < 0 { return .shocked }
            if Double(leftToday) <= Double(settings.limitCents) * 0.15 { return .worried }
        }
        // Asleep only after "Good night", until morning.
        if let until = settings.sleepingUntil, until > Date() { return .sleeping }
        return .resting
    }

    /// Reminders waiting for you to get home.
    var homeReminders: [Entry] {
        entries.filter { $0.kind == .reminder && !$0.done && $0.whenHome == true }
    }

    /// The first reminder tomorrow, for the good night message.
    var firstReminderTomorrow: Entry? {
        entries
            .filter { $0.kind == .reminder && !$0.done && ($0.due.map { calendar.isDateInTomorrow($0) } ?? false) }
            .min { $0.due! < $1.due! }
    }

    /// The first reminder still to come today, for the good morning message.
    var firstReminderToday: Entry? {
        entries
            .filter { $0.kind == .reminder && !$0.done && ($0.due.map { calendar.isDateInToday($0) && $0 > Date() } ?? false) }
            .min { $0.due! < $1.due! }
    }

    func money(_ cents: Int) -> String { Money.format(cents, settings.currency) }
}
