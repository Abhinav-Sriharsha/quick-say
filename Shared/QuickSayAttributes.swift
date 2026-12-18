import ActivityKit
import Foundation

/// What the Dynamic Island knows. The app sends a new ContentState whenever something changes.
struct QuickSayAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable, Hashable {
            case resting, listening, thinking, saved, message
            /// A short moment like "Welcome home" or "Good night", with its own animation.
            case moment
            /// A focus timer is running.
            case focus
        }

        var phase: Phase = .resting
        var mood: Mood = .resting
        var buddy: Buddy = .eyes
        /// Live words while listening, or a short message.
        var text: String = ""
        /// Headline for a moment, such as "Welcome home".
        var title: String = ""
        /// The animation to play, counted from `routineSince`. Nil means the idle moves.
        var routine: Routine?
        var routineSince: Date = Date()
        /// When the focus timer ends.
        var focusUntil: Date?
        var spentCents: Int = 0
        var limitCents: Int = 0
        var weekCents: Int = 0
        var todayCount: Int = 0
        var currency: String = "USD"
        var lastTitle: String?
        var lastCents: Int?
        var lastDate: Date?
        var nextTitle: String?
        var nextDate: Date?
        /// Label for the Undo button. Nil hides the button.
        var undoLabel: String?
        /// False after iOS refused to listen from the island. Talk then opens the app.
        var voiceReady: Bool = true
        /// What the creature does when idle, and until when it stays out.
        var idle: IdleStyle = .peek
        var awakeUntil: Date = .distantFuture
        /// When the creature last woke up. The idle moves count from here.
        var awakeSince: Date = Date()
        /// True once the app knows the creature should already be tucked away.
        var dozing: Bool = false

        var leftCents: Int { limitCents - spentCents }

        var leftFraction: Double {
            guard limitCents > 0 else { return 0 }
            return min(1, max(0, Double(leftCents) / Double(limitCents)))
        }
    }

    var startedAt: Date
}

enum QuickSayLink {
    static let talk = URL(string: "quicksay://talk")!
    static let today = URL(string: "quicksay://today")!
}
