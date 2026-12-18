import Foundation

/// Things you can say that do something right away instead of being saved.
enum VoiceCommand: Equatable {
    case focus(minutes: Int)
    case stopFocus
    case goodNight
    case goodMorning

    static func match(_ raw: String) -> VoiceCommand? {
        let text = raw.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!?,"))
        if Pattern.stopFocus.first(in: text) != nil { return .stopFocus }
        if let hit = Pattern.focus.first(in: text) {
            let ns = text as NSString
            let number = ns.part(hit.range(at: 1)).flatMap { Int($0) } ?? wordNumber(ns.part(hit.range(at: 1)))
            let unit = ns.part(hit.range(at: 2))?.lowercased() ?? "min"
            var minutes = number ?? 25
            if unit.hasPrefix("h") { minutes *= 60 }
            return .focus(minutes: minutes)
        }
        if Pattern.goodNight.first(in: text) != nil { return .goodNight }
        if Pattern.goodMorning.first(in: text) != nil { return .goodMorning }
        return nil
    }

    private static func wordNumber(_ word: String?) -> Int? {
        guard let word else { return nil }
        let words: [String: Int] = [
            "five": 5, "ten": 10, "fifteen": 15, "twenty": 20, "twenty five": 25, "thirty": 30,
            "forty": 40, "forty five": 45, "fifty": 50, "sixty": 60, "an": 1, "a": 1, "one": 1, "two": 2
        ]
        return words[word.replacingOccurrences(of: "-", with: " ")]
    }

    private enum Pattern {
        static let stopFocus = re(#"^(?:stop|end|cancel|quit) (?:the )?focus(?: (?:mode|timer|session))?$"#)
        static let focus = re(#"^(?:start (?:a )?)?focus(?: mode| timer| session)?(?: for)?(?: (\d{1,3}|an?|one|two|five|ten|fifteen|twenty|twenty[ -]five|thirty|forty|forty[ -]five|fifty|sixty) ?(minutes?|mins?|hours?|hrs?)?)?$"#)
        static let goodNight = re(#"^(?:good ?night|going to (?:bed|sleep))(?: quicksay)?$"#)
        static let goodMorning = re(#"^good ?morning(?: quicksay)?$"#)

        private static func re(_ pattern: String) -> NSRegularExpression {
            // The patterns are fixed and covered by tests, so a failure here is a programming error.
            try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
    }
}
