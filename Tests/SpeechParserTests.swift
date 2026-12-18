import XCTest
@testable import QuickSay

final class SpeechParserTests: XCTestCase {
    private struct Case: Decodable {
        struct Item: Decodable, Equatable {
            var kind: String
            var title: String
            var cents: Int?
            var due: String?
        }
        var say: String
        var expect: [Item]
    }

    func testEveryPhrase() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        // Thursday, December 17, 2026, 2:00 PM
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 14))!

        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = calendar.timeZone
        clock.dateFormat = "yyyy-MM-dd HH:mm"

        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cases", withExtension: "json"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: file))
        XCTAssertFalse(cases.isEmpty)

        for test in cases {
            let got = SpeechParser.parse(test.say, now: now, calendar: calendar).map {
                Case.Item(kind: $0.kind.rawValue, title: $0.title, cents: $0.cents,
                          due: $0.due.map(clock.string(from:)))
            }
            XCTAssertEqual(got, test.expect, "Said: \(test.say)")
        }
    }

    func testWhenToStopListening() {
        XCTAssertEqual(Endpoint.quietNeeded(after: "spent 6.70 on a shake"), 0.9)
        XCTAssertEqual(Endpoint.quietNeeded(after: "uber 18"), 0.9)
        XCTAssertEqual(Endpoint.quietNeeded(after: "spent 6.70 on"), 2.4)
        XCTAssertEqual(Endpoint.quietNeeded(after: "spent 6.70"), 2.4)
        XCTAssertEqual(Endpoint.quietNeeded(after: "spent"), 2.4)
        XCTAssertEqual(Endpoint.quietNeeded(after: "remind me to call mom at 6"), 0.9)
        XCTAssertEqual(Endpoint.quietNeeded(after: "remind me to buy milk"), 1.6)
        XCTAssertEqual(Endpoint.quietNeeded(after: "remind me to"), 2.4)
        XCTAssertEqual(Endpoint.quietNeeded(after: "note blue logo for the app"), 1.4)
    }

    func testHomeReminders() {
        XCTAssertEqual(SpeechParser.parse("remind me when I get home to water the plants").first?.whenHome, true)
        XCTAssertEqual(SpeechParser.parse("when I get home, remind me to call mom").first?.whenHome, true)
        XCTAssertEqual(SpeechParser.parse("remind me to call mom at 6").first?.whenHome, false)
    }

    func testVoiceCommands() {
        XCTAssertEqual(VoiceCommand.match("focus 25 minutes"), .focus(minutes: 25))
        XCTAssertEqual(VoiceCommand.match("Focus for 10 min."), .focus(minutes: 10))
        XCTAssertEqual(VoiceCommand.match("start a focus session for an hour"), .focus(minutes: 60))
        XCTAssertEqual(VoiceCommand.match("focus"), .focus(minutes: 25))
        XCTAssertEqual(VoiceCommand.match("stop focus"), .stopFocus)
        XCTAssertEqual(VoiceCommand.match("Good night"), .goodNight)
        XCTAssertEqual(VoiceCommand.match("good morning"), .goodMorning)
        XCTAssertNil(VoiceCommand.match("spent 25 on focus group snacks"))
        XCTAssertEqual(Endpoint.quietNeeded(after: "focus 25 minutes"), 0.9)
    }

    func testCategories() {
        XCTAssertEqual(Categorizer.category(for: "Shake", learned: [:]), .food)
        XCTAssertEqual(Categorizer.category(for: "Uber", learned: [:]), .transport)
        XCTAssertEqual(Categorizer.category(for: "Business cards", learned: [:]), .other)
        XCTAssertEqual(Categorizer.category(for: "Uber", learned: ["uber": .fun]), .fun)
    }
}
