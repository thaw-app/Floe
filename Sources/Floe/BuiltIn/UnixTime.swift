//
//  UnixTime.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// A Unix time as a date and a date as a Unix time, in seconds or in milliseconds.
nonisolated enum UnixTime {
    enum Unit: Sendable {
        case seconds, milliseconds
    }

    /// Seconds stay below this until the year 5138, and milliseconds have been above it since 1973.
    private static let firstMilliseconds = 100_000_000_000.0
    /// Until the end of the year 9999, as far as a date is written with four digits.
    private static let latest = 253_402_300_799.0
    /// The year one.
    private static let earliest = -62_135_596_800.0
    /// No date is longer than this, and the clipboard may hold anything.
    private static let longest = 100

    static func row(for text: String, in unit: Unit, now: Date = Date(), here: TimeZone = .current, locale: Locale = .current) -> AnswerRow? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, typed.utf8.count <= longest else { return nil }
        if typed.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?/) != nil {
            guard let number = Double(typed), let date = date(number, in: unit) else { return nil }
            return row(written(date, here: here), about: date, here: here, locale: locale)
        }
        guard let date = date(from: typed, now: now, here: here) else { return nil }
        let time = unit == .seconds ? date.timeIntervalSince1970.rounded(.down) : (date.timeIntervalSince1970 * 1000).rounded()
        return row(String(Int64(time)), about: date, here: here, locale: locale)
    }

    private static func row(_ text: String, about date: Date, here: TimeZone, locale: Locale) -> AnswerRow {
        let style = Date.FormatStyle(date: .complete, time: .complete, locale: locale, timeZone: here)
        let kind = TextChange.unixtime.kind
        return AnswerRow(id: "unixtime", text: text, subtitle: date.formatted(style), kind: kind, symbol: "clock")
    }

    /// A number too large to be seconds is read as milliseconds, whichever was asked for.
    private static func date(_ number: Double, in unit: Unit) -> Date? {
        let seconds = unit == .milliseconds || abs(number) >= firstMilliseconds ? number / 1000 : number
        return (earliest ... latest).contains(seconds) ? Date(timeIntervalSince1970: seconds) : nil
    }

    /// As ISO 8601 writes it, with this Mac's distance from UTC. A part of a second is shown when there is one.
    private static func written(_ date: Date, here: TimeZone) -> String {
        let milliseconds = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let style = Date.ISO8601FormatStyle(timeZoneSeparator: .colon, includingFractionalSeconds: milliseconds % 1000 != 0, timeZone: here)
        // The style cuts a part of a second off instead of rounding it, and .123 is held as a little less than that.
        return Date(timeIntervalSince1970: (Double(milliseconds) + 0.5) / 1000).formatted(style)
    }

    /// The word now, an ISO 8601 date, or a date as people write one. A date with no time of day is its midnight here.
    static func date(from text: String, now: Date, here: TimeZone) -> Date? {
        if text.lowercased() == "now" {
            return now
        }
        // The detector would read February 30 as a day in March.
        if text.prefixMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil {
            return isoDate(text, here: here)
        }
        guard let found = ReminderDate.detected(in: text), text[found.range].count == text.count else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = here
        return ReminderDate.saysATime(text) ? found.date : calendar.startOfDay(for: found.date)
    }

    /// 2026-10-12, with a time of day if there is one and a distance from UTC if there is one.
    private static func isoDate(_ text: String, here: TimeZone) -> Date? {
        let pattern = /([0-9]{4})-([0-9]{2})-([0-9]{2})(?:[Tt ]([0-9]{2}):([0-9]{2})(?::([0-9]{2})([.,][0-9]+)?)?\s*(?:([Zz]|UTC|GMT)|([+-])([0-9]{2}):?([0-5][0-9]))?)?/
        guard let match = text.wholeMatch(of: pattern) else { return nil }
        let number: (Substring?) -> Int = { $0.flatMap { Int($0) } ?? 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = here
        if match.8 != nil {
            calendar.timeZone = .gmt
        } else if let sign = match.9 {
            guard let zone = TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (number(match.10) * 60 + number(match.11)) * 60) else { return nil }
            calendar.timeZone = zone
        }
        let parts = DateComponents(
            year: number(match.1),
            month: number(match.2),
            day: number(match.3),
            hour: number(match.4),
            minute: number(match.5),
            second: number(match.6)
        )
        guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { return nil }
        let fraction = match.7.flatMap { Double("0." + $0.dropFirst()) } ?? 0
        return date.addingTimeInterval(fraction)
    }
}
