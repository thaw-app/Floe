//
//  ScreenshotQueryTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

nonisolated struct ScreenshotQueryTests {
    /// Weeks from Monday, in a time zone of its own, so the Mac's region decides nothing.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    private static func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
    }

    /// A Wednesday at noon.
    private static let now = day(2026, 12, 16, hour: 12)

    private func query(_ text: String) -> ScreenshotQuery {
        ScreenshotQuery(text, now: Self.now, calendar: Self.calendar)
    }

    @Test func aQueryIsTakenApartIntoItsWordsAndWhatItAsksOfTheNameTheTextAndTheDay() {
        let asked = query("Invoice name:March text:CAFÉ date:yesterday")
        #expect(asked.words == ["invoice"])
        #expect(asked.nameWords == ["march"])
        #expect(asked.textWords == ["cafe"])
        #expect(asked.days == Self.day(2026, 12, 15) ..< Self.day(2026, 12, 16))
        #expect(!asked.isEmpty)
        #expect(query("  ").isEmpty)
        #expect(query("Date:Yesterday").days == asked.days, "the labels are read in any case")
    }

    @Test(arguments: [
        ("today", day(2026, 12, 16), day(2026, 12, 17)),
        ("yesterday", day(2026, 12, 15), day(2026, 12, 16)),
        ("this week", day(2026, 12, 14), day(2026, 12, 21)),
        ("last week", day(2026, 12, 7), day(2026, 12, 14)),
        ("this month", day(2026, 12, 1), day(2027, 1, 1)),
        ("last month", day(2026, 11, 1), day(2026, 12, 1)),
    ])
    func eachPeriodRunsFromItsFirstMomentToTheNextOnes(period: String, first: Date, next: Date) {
        #expect(query("date:\(period)").days == first ..< next)
        #expect(query("date:\(period) error").words == ["error"], "the words after it are still words")
    }

    @Test func aPeriodStillBeingTypedAsksForNothingYet() {
        for typed in ["date:", "date:yest", "date:last", "date:last w", "name:", "text:"] {
            #expect(query(typed).isEmpty, "\(typed)")
        }
        let asked = query("date:last invoice")
        #expect(asked.words == ["invoice"])
        #expect(asked.days == nil)
        #expect(query("date:yesterday date:la").days == query("date:yesterday").days, "an earlier day stands until the next is whole")
    }

    @Test func aDayThatNamesNoPeriodStaysAWord() {
        let asked = query("date:tuesday notes")
        #expect(asked.words == ["date:tuesday", "notes"])
        #expect(asked.days == nil)
    }

    @Test func aWordIsLookedForOnlyWhereItWasAskedToBe() {
        let shot = Screenshot(url: URL(fileURLWithPath: "/shots/Invoice March.png"), taken: Self.day(2026, 12, 15, hour: 9), modified: Self.now)
        let haystack = Screenshots.haystack(name: shot.name, text: "Total at Café Luna")
        #expect(query("name:invoice").matches(shot, haystack: haystack))
        #expect(!query("name:luna").matches(shot, haystack: haystack), "the text says it, the name does not")
        #expect(query("text:luna march").matches(shot, haystack: haystack))
        #expect(!query("text:invoice").matches(shot, haystack: haystack), "the name says it, the text does not")
        #expect(!query("name:invoice missing").matches(shot, haystack: haystack), "every word must still be there")
        #expect(!query("text:total").matches(shot, haystack: Screenshots.haystack(name: shot.name, text: nil)), "nothing was read in it")
    }

    @Test func aScreenshotIsOfADayFromItsFirstMomentUntilTheNextDays() {
        let yesterday = query("date:yesterday text:error")
        let haystack = Screenshots.haystack(name: "Screenshot", text: "Fatal error")
        func shot(_ taken: Date) -> Screenshot {
            Screenshot(url: URL(fileURLWithPath: "/shots/Screenshot.png"), taken: taken, modified: taken)
        }
        #expect(yesterday.matches(shot(Self.day(2026, 12, 15)), haystack: haystack))
        #expect(yesterday.matches(shot(Self.day(2026, 12, 15, hour: 23)), haystack: haystack))
        #expect(!yesterday.matches(shot(Self.day(2026, 12, 16)), haystack: haystack), "midnight is the next day's")
        #expect(!yesterday.matches(shot(Self.day(2026, 12, 14, hour: 23)), haystack: haystack))
        #expect(!yesterday.matches(shot(Self.day(2026, 12, 15)), haystack: Screenshots.haystack(name: "Screenshot", text: "Done")), "the day alone is not enough")
    }

    @Test func theExcerptShowsALineAskedOfTheTextEvenWhenTheNameSaysItToo() {
        let text = "Build log\nError: disk full"
        #expect(Screenshots.excerpt(of: text, name: "error report", words: [], inText: ["error"]) == "Error: disk full")
        #expect(Screenshots.excerpt(of: text, name: "error report", words: ["error"]) == nil)
    }
}
