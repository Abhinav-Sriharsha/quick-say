import Foundation

struct ParsedItem: Equatable {
    var kind: EntryKind
    var title: String
    var cents: Int? = nil
    var due: Date? = nil
    /// "Remind me when I get home to …"
    var whenHome = false
}

/// Turns "spent 6.70 on a shake" into an expense, "remind me to call mom at 6" into a
/// reminder, and everything else into a note. Runs on the phone with plain rules.
enum SpeechParser {

    // MARK: Entry point

    static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> [ParsedItem] {
        var text = raw.replacingOccurrences(of: "\u{2019}", with: "'")
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " \n\t.!?,"))
        guard !text.isEmpty else { return [] }

        if let hit = Rx.reminder.first(in: text) {
            var body = text.removing(hit.range)
            if let home = Rx.home.first(in: body) {
                body = body.removing(home.range)
                return [ParsedItem(kind: .reminder, title: tidy(body, empty: "Reminder"), whenHome: true)]
            }
            let found = extractDate(body, now: now, calendar: calendar)
            return [ParsedItem(kind: .reminder, title: tidy(found.rest, empty: "Reminder"), due: found.date)]
        }
        // "When I get home, remind me to …"
        if let home = Rx.home.first(in: text), home.range.location == 0 {
            var body = text.removing(home.range)
            if let ask = Rx.reminder.first(in: body) { body = body.removing(ask.range) }
            return [ParsedItem(kind: .reminder, title: tidy(body, empty: "Reminder"), whenHome: true)]
        }
        if let hit = Rx.note.first(in: text) {
            return [ParsedItem(kind: .note, title: tidy(text.removing(hit.range), empty: "Note"))]
        }

        let money = joinDollarsAndCents(text)
        if let items = expenses(in: money) { return items }

        // "spent six seventy on a shake", when the words were not turned into digits
        if Rx.moneyVerb.first(in: money) != nil || Rx.moneyWord.first(in: money) != nil,
           let items = expenses(in: joinDollarsAndCents(wordsToDigits(money))) {
            return items
        }

        let found = extractDate(text, now: now, calendar: calendar)
        if let date = found.date, Rx.command.first(in: text) != nil || wordCount(text) <= 6 {
            return [ParsedItem(kind: .reminder, title: tidy(found.rest, empty: "Reminder"), due: date)]
        }
        return [ParsedItem(kind: .note, title: capitalized(text))]
    }

    // MARK: Expenses

    struct Amount {
        var cents: Int
        var range: NSRange
        var score: Int
    }

    private static func expenses(in text: String) -> [ParsedItem]? {
        guard let amount = bestAmount(in: text), looksLikeExpense(text, amount) else { return nil }
        let parts = splitExpenses(text)
        let items = parts.compactMap { part -> ParsedItem? in
            guard let a = bestAmount(in: part), a.cents > 0 else { return nil }
            return ParsedItem(kind: .expense, title: expenseTitle(part.removing(a.range)), cents: a.cents)
        }
        return items.isEmpty ? nil : items
    }

    private static func looksLikeExpense(_ text: String, _ amount: Amount) -> Bool {
        if amount.score >= 2 { return true }
        if Rx.command.first(in: text) != nil { return false }
        if Rx.amount.all(in: text).count > 1, wordCount(text) <= 10 { return true }
        return Rx.moneyVerb.first(in: text) != nil || amount.range.location == 0 || wordCount(text) <= 4
    }

    static func bestAmount(in text: String) -> Amount? {
        let ns = text as NSString
        var best: Amount?
        for m in Rx.amount.all(in: text) {
            let sign = ns.part(m.range(at: 1))
            let whole = (ns.part(m.range(at: 2)) ?? "0").replacingOccurrences(of: ",", with: "")
            let decimals = ns.part(m.range(at: 3))
            let unit = ns.part(m.range(at: 4))?.lowercased()
            guard let units = Int(whole), units < 10_000_000 else { continue }

            var cents = units * 100
            if let d = decimals, let value = Int(d) { cents += d.count == 1 ? value * 10 : value }
            if let u = unit, u.hasPrefix("cent") { cents = units }

            var score = 0
            if sign != nil || unit != nil { score = 3 } else if decimals != nil { score = 2 }
            else if Rx.beforeAmount.first(in: ns.substring(to: m.range.location)) != nil { score = 1 }

            if best == nil || score >= best!.score {
                best = Amount(cents: cents, range: m.range, score: score)
            }
        }
        return best
    }

    /// Splits "6.70 shake and 12 lunch", but keeps "mac and cheese 12" together.
    static func splitExpenses(_ text: String) -> [String] {
        let ns = text as NSString
        var pieces: [String] = []
        var start = 0
        for m in Rx.splitter.all(in: text) {
            pieces.append(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
            start = m.range.location + m.range.length
        }
        pieces.append(ns.substring(from: start))
        pieces = pieces.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard pieces.filter({ bestAmount(in: $0) != nil }).count > 1 else { return [text] }

        let amountFirst = pieces.first.map(startsWithAmount) ?? false
        var result: [String] = []
        var waiting = ""
        for piece in pieces {
            if bestAmount(in: piece) != nil {
                result.append(waiting.isEmpty ? piece : waiting + " and " + piece)
                waiting = ""
            } else if amountFirst, let last = result.popLast() {
                result.append(last + " and " + piece)
            } else {
                waiting = waiting.isEmpty ? piece : waiting + " and " + piece
            }
        }
        if !waiting.isEmpty, let last = result.popLast() { result.append(last + " and " + waiting) }
        return result
    }

    private static func startsWithAmount(_ text: String) -> Bool {
        guard let a = bestAmount(in: text) else { return false }
        let before = (text as NSString).substring(to: a.range.location)
        return expenseTitle(before) == "Expense"
    }

    private static let leadingFiller: Set<String> = [
        "i", "i've", "just", "spent", "spend", "paid", "pay", "bought", "got", "cost", "costs", "for", "on",
        "a", "an", "the", "at", "to", "my", "some", "was", "it", "of", "in", "from", "and", "with", "charged", "today"
    ]
    private static let trailingFiller: Set<String> = [
        "for", "on", "at", "cost", "costs", "was", "is", "a", "an", "the", "to", "and", "spent", "of", "today",
        "i", "paid", "just", "me", "came", "about", "around", "it", "in"
    ]

    static func expenseTitle(_ text: String) -> String {
        var words = text.split(whereSeparator: { " \n\t,;:".contains($0) }).map(String.init)
        while let first = words.first, leadingFiller.contains(first.lowercased()) { words.removeFirst() }
        while let last = words.last, trailingFiller.contains(last.lowercased()) { words.removeLast() }
        return words.isEmpty ? "Expense" : capitalized(words.joined(separator: " "))
    }

    private static func joinDollarsAndCents(_ text: String) -> String {
        guard let m = Rx.dollarsAndCents.first(in: text) else { return text }
        let ns = text as NSString
        let whole = ns.substring(with: m.range(at: 1))
        let cents = Int(ns.substring(with: m.range(at: 2))) ?? 0
        return ns.replacingCharacters(in: m.range, with: "$\(whole)." + (cents < 10 ? "0\(cents)" : "\(cents)"))
    }

    // MARK: Number words

    private static let small: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
        "seventeen": 17, "eighteen": 18, "nineteen": 19
    ]
    private static let tens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90
    ]

    static func wordsToDigits(_ text: String) -> String {
        let words = text.replacingOccurrences(of: "-", with: " ").split(separator: " ").map(String.init)
        var out: [String] = []
        var i = 0

        // Reads 0-99 starting at index i.
        func under100() -> Int? {
            guard i < words.count else { return nil }
            let w = words[i].lowercased()
            if let t = tens[w] {
                i += 1
                if i < words.count, let s = small[words[i].lowercased()], s < 10 { i += 1; return t + s }
                return t
            }
            if let s = small[w] { i += 1; return s }
            return nil
        }

        while i < words.count {
            guard var value = under100() else { out.append(words[i]); i += 1; continue }
            if i < words.count, words[i].lowercased() == "hundred" {
                i += 1
                value *= 100
                if let more = under100() { value += more }
                out.append("\(value)")
            } else if i < words.count, tens[words[i].lowercased()] != nil, let cents = under100() {
                out.append("\(value).\(cents)")          // "six seventy"
            } else {
                out.append("\(value)")
            }
        }
        return out.joined(separator: " ")
    }

    // MARK: Dates

    static func extractDate(_ text: String, now: Date, calendar: Calendar) -> (date: Date?, rest: String) {
        var rest = text
        var base = now
        var hasDay = false
        var isToday = true

        if let m = Rx.relative.first(in: rest) {
            let ns = rest as NSString
            let count = amountWord(ns.part(m.range(at: 1)) ?? "1")
            let unit = (ns.part(m.range(at: 2)) ?? "minute").lowercased()
            rest = rest.removing(m.range)
            if unit.hasPrefix("min") { return (now.addingTimeInterval(count * 60), rest) }
            if unit.hasPrefix("h") { return (now.addingTimeInterval(count * 3600), rest) }
            let days = Int(count) * (unit.hasPrefix("w") ? 7 : 1)
            base = calendar.date(byAdding: .day, value: days, to: now) ?? now
            hasDay = true
            isToday = false
        }

        var partHour: Int?
        if let m = Rx.day.first(in: rest) {
            let word = (rest as NSString).substring(with: m.range).lowercased()
            rest = rest.removing(m.range)
            hasDay = true
            if word.contains("day after tomorrow") {
                base = calendar.date(byAdding: .day, value: 2, to: now) ?? now
                isToday = false
            } else if word.contains("tomorrow") {
                base = calendar.date(byAdding: .day, value: 1, to: now) ?? now
                isToday = false
            } else if word.contains("tonight") {
                partHour = 20
            } else if let index = weekdays.firstIndex(where: { word.contains($0) }) {
                let today = calendar.component(.weekday, from: now) - 1
                var ahead = (index - today + 7) % 7
                if ahead == 0 { ahead = 7 }
                base = calendar.date(byAdding: .day, value: ahead, to: now) ?? now
                isToday = false
            }
        }
        if let m = Rx.partOfDay.first(in: rest) {
            let word = (rest as NSString).substring(with: m.range).lowercased()
            rest = rest.removing(m.range)
            if word.contains("morning") { partHour = 9 }
            if word.contains("afternoon") { partHour = 14 }
            if word.contains("evening") { partHour = 19 }
            if word.contains("night") { partHour = 21 }
        }

        func at(_ hour: Int, _ minute: Int, on day: Date) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        }
        func roll(_ date: Date?) -> Date? {
            guard let date, isToday, date <= now else { return date }
            return calendar.date(byAdding: .day, value: 1, to: date)
        }

        if let m = Rx.namedTime.first(in: rest) {
            let noon = (rest as NSString).substring(with: m.range).lowercased().contains("noon")
            rest = rest.removing(m.range)
            return (noon ? roll(at(12, 0, on: base)) : at(0, 0, on: calendar.date(byAdding: .day, value: 1, to: base) ?? base), rest)
        }
        if let m = Rx.time.first(in: rest) {
            let ns = rest as NSString
            let g = m.range(at: 1).location != NSNotFound ? 1 : (m.range(at: 4).location != NSNotFound ? 4 : 7)
            let hour = Int(ns.part(m.range(at: g)) ?? "") ?? 0
            let minute = Int(ns.part(m.range(at: g + 1)) ?? "") ?? 0
            let half = g == 7 ? nil : ns.part(m.range(at: g + 2))?.lowercased().first
            if hour <= 23, minute <= 59 {
                rest = rest.removing(m.range)
                if half == "a" { return (roll(at(hour % 12, minute, on: base)), rest) }
                if half == "p" { return (roll(at(hour % 12 + 12, minute, on: base)), rest) }
                if hour == 0 || hour > 12 { return (roll(at(hour, minute, on: base)), rest) }
                if let part = partHour { return (roll(at(part >= 12 ? hour % 12 + 12 : hour % 12, minute, on: base)), rest) }
                if isToday {
                    // "at 6" means the next 6 o'clock
                    let options = [at(hour % 12, minute, on: now), at(hour % 12 + 12, minute, on: now)].compactMap { $0 }
                    return (options.first { $0 > now } ?? roll(options.first), rest)
                }
                let guess = hour == 12 || hour <= 6 ? hour % 12 + 12 : hour
                return (at(guess, minute, on: base), rest)
            }
        }
        if let part = partHour { return (roll(at(part, 0, on: base)), rest) }
        if hasDay, !isToday { return (at(9, 0, on: base), rest) }
        if hasDay { return (now.addingTimeInterval(3600), rest) }     // "today", with no time
        return (nil, text)
    }

    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    private static func amountWord(_ word: String) -> Double {
        let w = word.lowercased()
        if w.hasPrefix("half") { return 0.5 }
        if w == "a" || w == "an" { return 1 }
        if let n = Double(w) { return n }
        return Double(small[w] ?? tens[w] ?? 1)
    }

    // MARK: Small helpers

    private static func wordCount(_ text: String) -> Int { text.split(separator: " ").count }

    private static func tidy(_ text: String, empty: String) -> String {
        var words = text.split(whereSeparator: { " \n\t,".contains($0) }).map(String.init)
        while let w = words.first, ["to", "that", "about", "and", ":", "-"].contains(w.lowercased()) { words.removeFirst() }
        while let w = words.last, ["at", "on", "by", "and", "in"].contains(w.lowercased()) { words.removeLast() }
        return words.isEmpty ? empty : capitalized(words.joined(separator: " "))
    }

    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}

// MARK: - Patterns

enum Rx {
    static let reminder = re(#"^(?:please\s+)?(?:remind me|set (?:a|me a) reminder|reminder|don'?t (?:let me )?forget|remember to)\b[\s,:]*"#)
    static let home = re(#"\b(?:when|once|as soon as|after) i (?:get|arrive|reach|am|come) (?:back )?home\b[\s,]*"#)
    static let note = re(#"^(?:note to self|(?:take|make) a note|note|idea|write down|remember that)\b[\s,:]*"#)
    static let command = re(#"^(?:buy|get|call|email|text|message|pick|ask|book|check|send|finish|submit|pay|take|clean|water|meet)\b"#)
    static let moneyVerb = re(#"\b(?:spent|spend|paid|bought|cost|costs|charged|tipped|tip)\b"#)
    static let moneyWord = re(#"\b(?:dollars?|bucks?|euros?|pounds?|quid|rupees?|cents?)\b"#)
    static let beforeAmount = re(#"\b(?:for|spent|paid|cost|costs|was|me)\s*$"#)
    static let amount = re(#"(?<![\w.:,])(?<!\bat )([$€£₹])?\s?(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2}))?(?![\d:%]|\.\d|,\d{3})(?!\s*(?:am|pm|a\.m|p\.m|st|nd|rd|th|o'clock)\b)(?:\s*(dollars?|bucks?|usd|euros?|pounds?|quid|rupees?|cents?)\b)?"#)
    static let dollarsAndCents = re(#"\$?(\d+)\s*(?:dollars?|bucks?)\s+(?:and\s+)?(\d{1,2})\s*cents?\b"#)
    static let splitter = re(#"\s*(?:,(?!\d{3})|;|\band\b|\bplus\b|\bthen\b)\s*"#)

    static let relative = re(#"\bin\s+(half an|an?|\d+|one|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|forty)\s*(minutes?|mins?|hours?|hrs?|days?|weeks?)\b"#)
    static let day = re(#"\b(?:(?:the )?day after tomorrow|today|tonight|tomorrow|(?:(?:on|next|this)\s+)?(?:sunday|monday|tuesday|wednesday|thursday|friday|saturday))\b"#)
    static let partOfDay = re(#"\b(?:in the |this |at )?(?:morning|afternoon|evening|night)\b"#)
    static let namedTime = re(#"\b(?:at |by )?(?:noon|midnight)\b"#)
    static let time = re(#"\b(?:at|by|around)\s+(\d{1,2})(?::(\d{2}))?(?!\d)\s*(?:(am|pm|a\.m\.?|p\.m\.?)(?!\w)|o'clock)?|\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.?|p\.m\.?)(?!\w)|\b(\d{1,2}):(\d{2})\b"#)

    private static func re(_ pattern: String) -> NSRegularExpression {
        // The patterns are fixed and covered by tests, so a failure here is a programming error.
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }
}

extension NSRegularExpression {
    func first(in text: String) -> NSTextCheckingResult? {
        firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
    func all(in text: String) -> [NSTextCheckingResult] {
        matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
}

extension NSString {
    func part(_ range: NSRange) -> String? {
        range.location == NSNotFound ? nil : substring(with: range)
    }
}

extension String {
    func removing(_ range: NSRange) -> String {
        let cut = (self as NSString).replacingCharacters(in: range, with: " ")
        return cut.split(separator: " ").joined(separator: " ")
    }
}
