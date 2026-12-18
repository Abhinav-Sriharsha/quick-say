import Foundation

enum EntryKind: String, Codable, Hashable {
    case expense, reminder, note
}

enum SpendCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case food, transport, shopping, bills, fun, health, other
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum Buddy: String, Codable, CaseIterable, Identifiable, Hashable {
    case eyes, hazel, pouch, puddle, penn, yuzu
    var id: String { rawValue }

    var name: String {
        self == .eyes ? "Just the eyes" : rawValue.capitalized
    }

    var about: String {
        switch self {
        case .eyes: return "Two small eyes, nothing else"
        case .hazel: return "A squirrel who stores what you save"
        case .pouch: return "A hamster with room in his cheeks"
        case .puddle: return "A duck who keeps you afloat"
        case .penn: return "A turtle who is never in a rush to spend"
        case .yuzu: return "A capybara who stays calm about money"
        }
    }
}

/// What the island creature does when you haven't used it for a while.
enum IdleStyle: String, Codable, CaseIterable, Identifiable, Hashable {
    case peek, hide, stay
    var id: String { rawValue }
    var label: String {
        switch self {
        case .peek: return "Peek"
        case .hide: return "Hide"
        case .stay: return "Stay"
        }
    }
}

/// Which animation the island plays.
enum Routine: String, Codable, Hashable {
    case idle, celebrate, welcome, focus, morning, bedtime
}

enum Mood: String, Codable, Hashable {
    case resting, listening, thinking, happy, wink, worried, shocked, sleeping
}

enum Money {
    static func format(_ cents: Int, _ code: String) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: code))
    }
}
