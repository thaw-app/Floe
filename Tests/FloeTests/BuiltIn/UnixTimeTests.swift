//
//  UnixTimeTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct UnixTimeTests {
    private let mexico = TimeZone(identifier: "America/Mexico_City")!
    private let now = Date(timeIntervalSince1970: 1_700_000_000.75)

    private func row(_ text: String, _ unit: UnixTime.Unit = .seconds, here: TimeZone? = nil) -> AnswerRow? {
        UnixTime.row(for: text, in: unit, now: now, here: here ?? mexico, locale: Locale(identifier: "en_US"))
    }

    @Test(arguments: [
        ("1700000000", UnixTime.Unit.seconds, "2023-11-14T16:13:20-06:00"),
        ("1700000000123", .seconds, "2023-11-14T16:13:20.123-06:00"),
        ("1700000000000", .milliseconds, "2023-11-14T16:13:20-06:00"),
        ("1700000000.5", .seconds, "2023-11-14T16:13:20.500-06:00"),
        ("5000", .milliseconds, "1969-12-31T18:00:05-06:00"),
        (" 0\n", .seconds, "1969-12-31T18:00:00-06:00"),
        ("-86400", .seconds, "1969-12-30T18:00:00-06:00"),
    ])
    func aNumberBecomesADate(text: String, unit: UnixTime.Unit, date: String) {
        #expect(row(text, unit)?.text == date)
    }

    @Test(arguments: [
        ("2023-11-14T22:13:20Z", "1700000000", "1700000000000"),
        ("2023-11-14 22:13:20.123 UTC", "1700000000", "1700000000123"),
        ("2023-11-14T16:13:20-06:00", "1700000000", "1700000000000"),
        ("2023-11-14 16:13", "1699999980", "1699999980000"),
        ("2023-11-14", "1699941600", "1699941600000"),
        ("1969-12-31T23:59:59.5Z", "-1", "-500"),
        ("Now", "1700000000", "1700000000750"),
    ])
    func aDateBecomesANumber(text: String, seconds: String, milliseconds: String) {
        #expect(row(text)?.text == seconds)
        #expect(row(text, .milliseconds)?.text == milliseconds)
    }

    /// The system's detector reads in the Mac's own time zone.
    @Test func aDateAsPeopleWriteItIsReadToo() throws {
        let day = try #require(UnixTime.date(from: "14 November 2023", now: now, here: .current))
        #expect(day == Calendar.current.startOfDay(for: day))
        #expect(Calendar.current.dateComponents([.year, .month, .day], from: day) == DateComponents(year: 2023, month: 11, day: 14))
        let time = try #require(UnixTime.date(from: "14 November 2023 at 5:30 pm", now: now, here: .current))
        #expect(time.timeIntervalSince(day) == 17.5 * 3600)
    }

    @Test(arguments: ["", "tide", "2023-13-01", "2023-02-30", "99999999999999999999", "see you on 14 November 2023", "1,700", "2023-11-14T25:00:00Z", "2023-11-14T22:13:20+00:99"])
    func anythingElseHasNoAnswer(text: String) {
        #expect(row(text) == nil)
    }

    @Test func theRowSaysWhatTheDateIs() throws {
        let row = try #require(row("1700000000"))
        #expect(row.kind == "Unix Time")
        #expect(row.subtitle?.contains("Tuesday, November 14, 2023") == true)
    }
}
