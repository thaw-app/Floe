//
//  AnswerRowTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

/// One at a time: a generated answer is kept per query for the whole process.
@Suite(.serialized) struct AnswerRowTests {
    private let mexico = TimeZone(identifier: "America/Mexico_City")!
    private let english = Locale(identifier: "en_US")
    /// Monday 12 October 2026, 10:00 in Mexico City.
    private var now: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = mexico
        return calendar.date(from: DateComponents(year: 2026, month: 10, day: 12, hour: 10))!
    }

    /// The row for a place, with the narrow space the system puts before AM and PM made an ordinary one.
    private func time(_ text: String) -> AnswerRow? {
        guard var row = WorldTime.row(for: text, now: now, here: mexico, locale: english) else { return nil }
        row.title = row.title.replacingOccurrences(of: "\u{202F}", with: " ")
        row.text = row.text.replacingOccurrences(of: "\u{202F}", with: " ")
        row.subtitle = row.subtitle?.replacingOccurrences(of: "\u{202F}", with: " ")
        return row
    }

    private func pinned(_ query: String) -> [RootItem] {
        AnswerRowSearchProvider().contribution(for: SearchContext(query: query)).pinned.map(\.item)
    }

    @Test func aPlaceIsFoundByCityAliasOrAbbreviation() {
        #expect(WorldTime.zone(named: "Tokyo")?.zone.identifier == "Asia/Tokyo")
        #expect(WorldTime.zone(named: "new york")?.place == "New York")
        #expect(WorldTime.zone(named: "sf")?.zone.identifier == "America/Los_Angeles")
        #expect(WorldTime.zone(named: "sf")?.place == "SF")
        #expect(WorldTime.zone(named: "berl")?.zone.identifier == "Europe/Berlin", "the start of a city finds it")
        #expect(WorldTime.zone(named: "utc")?.zone.secondsFromGMT() == 0)
        #expect(WorldTime.zone(named: "be") == nil, "two letters are too few to guess a city from")
        #expect(WorldTime.zone(named: "nowhere at all") == nil)
    }

    @Test func theTimeElsewhereIsShownWithHowFarItIs() throws {
        let row = try #require(time("in tokyo"))
        #expect(row.title == "1:00 AM, Tuesday in Tokyo")
        #expect(row.text == "1:00 AM")
        #expect(row.subtitle == "15 hours ahead of here")
        #expect(time("Tokyo")?.title == row.title)
        #expect(time("los angeles")?.subtitle == "1 hour behind here")
        #expect(time("mexico city")?.subtitle == "The same time as here")
    }

    @Test func aTimeOfDayHereIsTakenThere() {
        #expect(time("5pm in berlin")?.title == "1:00 AM, Tuesday in Berlin")
        #expect(time("9:30 am in berlin")?.text == "5:30 PM")
        #expect(time("17:00 in berlin")?.text == "1:00 AM")
        #expect(time("soon in berlin") == nil)
    }

    @Test func aTimeOfDaySomewhereIsTakenSomewhereElse() throws {
        let row = try #require(time("5pm ldn in sf"))
        #expect(row.title == "9:00 AM, Monday in SF")
        #expect(row.subtitle == "5:00 PM, Monday in LDN")
        #expect(time("9:30 et in pt")?.text == "6:30 AM")
        #expect(time("5pm nowhere in sf") == nil)
        #expect(WorldTime.rowWithoutKeyword(for: "5pm ldn in sf", now: now, here: mexico, locale: english)?.id == row.id)
        #expect(WorldTime.rowWithoutKeyword(for: "17:00 in tokyo", now: now, here: mexico, locale: english) != nil)
        for typed in ["5 in berlin", "13:24 min/mile in mph", "5 ft 10 in in cm", "3pm", "tokyo"] {
            #expect(WorldTime.rowWithoutKeyword(for: typed, now: now, here: mexico, locale: english) == nil, "\(typed) is no clock")
        }
        #expect(pinned("5pm ldn in sf").count == 1)
        #expect(Calculator().evaluatePreview("4:00 PT in UTC") == nil, "the row answers, so the calculator has no pints to convert")
    }

    @Test func theClockLaterOnAndHowFarAPlaceIs() throws {
        let later = try #require(time("in 4 hours"))
        #expect(later.title == "2:00 PM, Monday in Mexico City")
        #expect(time("in 90 min")?.text == "11:30 AM")
        #expect(time("in 4 hours in san francisco")?.title == "1:00 PM, Monday in San Francisco")
        #expect(time("in 4 hours in san francisco")?.subtitle == "1 hour behind here")
        let apart = try #require(time("diff paris"))
        #expect(apart.text == "8 hours ahead of here")
        #expect(apart.subtitle == "6:00 PM, Monday in Paris")
        #expect(time("difference to nowhere") == nil)
        #expect(time("") == nil)
    }

    @Test func theGeneratorsAnswerOnlyTheirOwnWords() throws {
        var random = SystemRandomNumberGenerator()
        let uuid = try #require(Generators.make(for: "uuid", using: &random))
        #expect(UUID(uuidString: uuid.text) != nil)
        #expect(uuid.id == "answer:uuid", "the id never holds the answer")
        let password = try #require(Generators.make(for: "password 24", using: &random))
        #expect(password.text.count == 24)
        #expect(password.isSecret)
        #expect(password.id == "answer:password")
        #expect(Generators.make(for: "password", using: &random) == nil, "the word alone still finds the Passwords app")
        #expect(Generators.make(for: "password 4", using: &random) == nil)
        #expect(Generators.make(for: "password 500", using: &random) == nil)
        #expect(Generators.make(for: "lorem", using: &random)?.text.hasPrefix("Lorem ipsum") == true)
        #expect(Generators.make(for: "lorem 3", using: &random)?.text.components(separatedBy: "\n\n").count == 3)
        #expect(Generators.make(for: "lorem 99", using: &random) == nil)
        #expect(Generators.make(for: "uuid 3", using: &random) == nil)
        #expect(Generators.make(for: "lorem ipsum dolor", using: &random) == nil)
    }

    @Test func aGeneratedAnswerStaysWhileItsQueryStands() {
        let first = Generators.row(for: "uuid")
        #expect(first != nil)
        #expect(Generators.row(for: "UUID") == first)
        #expect(Generators.row(for: "password 12") != nil)
        #expect(Generators.row(for: "uuid") != first, "asked again after another query, it is a new one")
    }

    @Test func theProviderPinsOneAnswer() {
        #expect(pinned("time in tokyo").first?.kind == "Time")
        #expect(pinned("time").isEmpty)
        #expect(pinned("timer 5 minutes").isEmpty)
        #expect(pinned("uuid").first?.id == "answer:uuid")
        #expect(pinned("tide").isEmpty)
    }

    @Test func aQuicklinkWithTheSameKeywordKeepsIt() {
        var context = SearchContext(query: "time in tokyo")
        context.quicklinks = [Quicklink(name: "Time", keyword: "time", url: "https://time.is/{query}")]
        #expect(AnswerRowSearchProvider().contribution(for: context).pinned.isEmpty)
    }
}
