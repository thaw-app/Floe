//
//  TextPlaceholderTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct TextPlaceholderTests {
    private let values: PlaceholderValues

    init() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        // Wednesday, June 15, 2022 at 13:44:39 UTC, the date Raycast's manual writes its examples with.
        values = PlaceholderValues(
            clipboard: "  Foo \"Bar\"/ ",
            now: Date(timeIntervalSince1970: 1_655_300_679),
            locale: Locale(identifier: "en_US"),
            calendar: calendar,
            lookups: PlaceholderLookups(
                earlierCopy: { $0 == 1 ? "earlier" : nil },
                snippet: { ["Bye": "Bye on {day}", "Nested": "{snippet name=\"Bye\"}"][$0] }
            )
        )
    }

    private func filled(_ text: String) -> String {
        TextPlaceholder.filled(text) { placeholder, _ in values.value(of: placeholder) }
    }

    // MARK: Reading

    @Test func aNameAttributesAndModifiersAreRead() throws {
        let match = try #require(TextPlaceholder.matches(in: "On {date offset=\"+2y +5M\" locale=fr-FR | trim | uppercase}.").first)
        #expect(match.placeholder == TextPlaceholder(name: "date", attributes: ["offset": "+2y +5M", "locale": "fr-FR"], modifiers: [.trim, .uppercase]))
    }

    @Test func aValueInQuotesMayHoldBracesBarsAndCurlyQuotesAroundIt() {
        #expect(filled("{date format=\"'{'yyyy'|'MM'}'\"}") == "{2022|06}")
        #expect(filled("{date format=“yyyy”}") == "2022")
    }

    @Test(arguments: [
        "{\"date\": \"{\"}", "{ date }", "{date }", "{Date}", "{}", "{{", "func a() { return {} }", "${name}", "{date", "{missing}", "{argument name=\"tone\"}",
        "{browser-tab}", "{selection}", "{query}", "{cursor}", "{calculator}",
        "{clipboard | shout}", "{clipboard | }", "{clipboard offset=-1}", "{clipboard offset=one}", "{clipboard format=\"x\"}", "{clipboard offset=1 offset=2}",
        "{uuid offset=1}", "{snippet}", "{snippet name=\"Gone\"}", "{snippet name=\"Nested\"}", "{snippet name=\"Bye\" offset=1}",
        "{date offset=\"+ 2d\"}", "{date offset=2d}", "{date offset=\"+2w\"}", "{date offset=\"\"}", "{date offset=+d}", "{date offset=+9999999d}",
        "{date format=\"\"}", "{date format=\"yyyy\" locale=\"fr-FR\"}", "{date locale=\"en_US\"}", "{date locale=\"nowhere\"}", "{date name=\"x\"}",
    ])
    func whatIsNoPlaceholderOrHasSomethingWrongStaysAsWritten(_ text: String) {
        #expect(filled("a \(text) b") == "a \(text) b")
    }

    @Test func aPlaceholderInsideOtherBracesIsFilled() {
        #expect(filled("{ \"day\": \"{day}\" }") == "{ \"day\": \"Wednesday\" }")
        #expect(filled("{{day}}") == "{Wednesday}")
    }

    @Test func aValueIsNotLookedThroughForPlaceholders() {
        var values = values
        values.clipboard = "{day}"
        #expect(TextPlaceholder.filled("{clipboard} {day}") { placeholder, _ in values.value(of: placeholder) } == "{day} Wednesday")
    }

    // MARK: Values

    @Test func modifiersChangeTheValueInTheOrderWritten() {
        #expect(filled("[{clipboard | trim}]") == "[Foo \"Bar\"/]")
        #expect(filled("{clipboard|trim|uppercase}") == "FOO \"BAR\"/")
        #expect(filled("{clipboard | lowercase | trim}") == "foo \"bar\"/")
        #expect(filled("{clipboard | trim | percent-encode}") == "Foo%20%22Bar%22%2F")
        #expect(filled("{clipboard | trim | json-stringify}") == "\"Foo \\\"Bar\\\"/\"")
        #expect(filled("{clipboard | raw}") == values.clipboard)
        #expect(filled("{day | uppercase}") == "WEDNESDAY")
    }

    @Test func anEarlierCopyIsCountedFromTheClipboardAndOneThatIsNotThereIsNothing() {
        #expect(filled("{clipboard offset=0}") == values.clipboard)
        #expect(filled("{clipboard offset=1}") == "earlier")
        #expect(filled("[{clipboard offset=\"7\"}]") == "[]")
    }

    @Test func anotherSnippetIsFilledInWithItsOwnPlaceholders() {
        #expect(filled("{snippet name=\"Bye\" | uppercase}!") == "BYE ON WEDNESDAY!")
    }

    // MARK: Dates

    @Test func datesWithoutAFormatAreWrittenAsTheyWereBeforeFormats() {
        let now = Date()
        let values = PlaceholderValues(now: now)
        let filled = TextPlaceholder.filled("{date}|{time}|{datetime}|{day}") { placeholder, _ in values.value(of: placeholder) }
        #expect(filled == [
            now.formatted(date: .abbreviated, time: .omitted), now.formatted(date: .omitted, time: .shortened),
            now.formatted(date: .abbreviated, time: .shortened), now.formatted(.dateTime.weekday(.wide)),
        ].joined(separator: "|"))
    }

    @Test(arguments: [
        ("{date format=\"EEEE, MMM d, yyyy\"}", "Wednesday, Jun 15, 2022"),
        ("{date format=\"MM-dd-yyyy HH:mm\"}", "06-15-2022 13:44"),
        ("{date format=\"yyyy-MM-dd'T'HH:mm:ssZ\"}", "2022-06-15T13:44:39+0000"),
        ("{date format=\"h:mm 'on the eve of' MMMM d\"}", "1:44 on the eve of June 15"),
        ("{time format=\"HH\"}", "13"),
        ("{date format=\"yyyy-MM-dd\" offset=\"+3M -5d\"}", "2022-09-10"),
        ("{date offset=\"+2y +5M\" format=\"yyyy-MM\"}", "2024-11"),
        ("{time offset=\"+3h +30m\" format=\"HH:mm\"}", "17:14"),
        ("{day offset=-3d}", "Sunday"),
        ("{date offset=\"+1d +1d\" format=\"d\"}", "17"),
        ("{date locale=\"fr-FR\"}", "15 juin 2022"),
        ("{day locale=\"es-ES\" offset=+1d}", "jueves"),
        ("{time locale=\"en-US-u-hc-h23\"}", "13:44"),
    ])
    func datesMoveAndAreWrittenAsAsked(_ text: String, _ expected: String) {
        #expect(filled(text) == expected)
    }
}
