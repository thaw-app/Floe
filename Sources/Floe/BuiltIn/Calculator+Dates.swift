//
//  Calculator+Dates.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import FloeRust
import Foundation

/// Questions about days and times of day, which fend has no words for.
nonisolated extension Calculator {
    func dateAnswer(to typed: String) -> CalculationPreview? {
        let asked = typed.lowercased()
        let answer = daysCounted(asked) ?? dayMoved(asked) ?? dayAsked(asked) ?? between(asked)
        return answer.flatMap { $0.isEmpty ? nil : Self.shown($0, for: typed) }
    }

    /// Weeks start on Monday and are numbered as ISO 8601 numbers them.
    private var calendar: Calendar {
        Calendar(identifier: .iso8601)
    }

    private var today: Date {
        calendar.startOfDay(for: now())
    }

    private static let names: (months: [String], weekdays: [String]) = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return (formatter.monthSymbols.map { $0.lowercased() }, formatter.weekdaySymbols.map { $0.lowercased() })
    }()

    /// Where a name stands in a list, by its first three letters or more: "dec" and "decem" are December.
    private static func place(of word: some StringProtocol, in names: [String]) -> Int? {
        word.count >= 3 ? names.firstIndex { $0.hasPrefix(word) } : nil
    }

    /// Written as fend writes a day, so an answer from here reads like one of its own.
    private static func spans(for day: Date, in calendar: Calendar) -> [FendSpan] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE, d MMMM yyyy"
        return [FendSpan(string: formatter.string(from: day), kind: .date)]
    }

    /// The day a few words name: "25 dec", "december 25 2027", "march", "friday", "2026-12-25", "tomorrow".
    /// Without a year it is the next such day from the reference, or the last one when the question looks back.
    private func day(named text: some StringProtocol, lookingBack: Bool = false, from reference: Date? = nil) -> Date? {
        let name = text.trimmingCharacters(in: .whitespaces)
        if let offset = ["today": 0, "now": 0, "tomorrow": 1, "yesterday": -1][name] {
            return calendar.date(byAdding: .day, value: offset, to: today)
        }
        let reference = reference ?? today
        if let iso = name.wholeMatch(of: Self.kept(/([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})/)) {
            return day(year: Int(iso.1), month: Int(iso.2) ?? 0, day: Int(iso.3) ?? 0, lookingBack: lookingBack, from: reference)
        }
        if let weekday = Self.place(of: name, in: Self.names.weekdays) {
            return calendar.nextDate(after: reference, matching: DateComponents(weekday: weekday + 1), matchingPolicy: .nextTime, direction: lookingBack ? .backward : .forward)
        }
        let dated = name.wholeMatch(of: Self.kept(/(?:([0-9]{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?([a-z]+)|([a-z]+)\s+([0-9]{1,2})(?:st|nd|rd|th)?|([a-z]+))(?:,?\s+([0-9]{4}))?/))
        guard let dated, let month = Self.place(of: dated.2 ?? dated.3 ?? dated.5 ?? "", in: Self.names.months) else { return nil }
        return day(year: dated.6.flatMap { Int($0) }, month: month + 1, day: Int(dated.1 ?? dated.4 ?? "1") ?? 1, lookingBack: lookingBack, from: reference)
    }

    /// 29 February has no day in most years, and none for eight around 2100: the years looked through reach that far.
    private func day(year: Int?, month: Int, day: Int, lookingBack: Bool, from reference: Date) -> Date? {
        let near = calendar.component(.year, from: reference)
        let days = (year.map { [$0] } ?? Array(near - 8 ... near + 8)).compactMap { year -> Date? in
            let parts = DateComponents(calendar: calendar, year: year, month: month, day: day)
            return parts.isValidDate ? calendar.date(from: parts) : nil
        }
        guard year == nil else { return days.first }
        return lookingBack ? days.last { $0 <= reference } : days.first { $0 >= reference }
    }

    /// "days until 25 dec", "weeks since march", "workdays left in this month".
    private func daysCounted(_ asked: String) -> [FendSpan]? {
        let unit: Substring
        let other: Date?
        if let apart = asked.wholeMatch(of: Self.kept(/(?:how many\s+)?(days|weeks|workdays|weekdays)\s+(until|till|to|before|since)\s+(.+)/)) {
            (unit, other) = (apart.1, day(named: apart.3, lookingBack: apart.2 == "since"))
        } else if let left = asked.wholeMatch(of: Self.kept(/(?:how many\s+)?(days|weeks|workdays|weekdays)\s+left\s+(?:in\s+)?(?:this\s+|the\s+)?(week|month|year)/)) {
            let spans: [Substring: Calendar.Component] = ["week": .weekOfYear, "month": .month, "year": .year]
            let whole = calendar.dateInterval(of: spans[left.2] ?? .month, for: today)
            (unit, other) = (left.1, whole.flatMap { calendar.date(byAdding: .day, value: -1, to: $0.end) })
        } else {
            return nil
        }
        return other.flatMap { counted(from: min(today, $0), to: max(today, $0), in: unit) }
    }

    /// The days after the first and up to the second. Workdays leave out the region's weekend, and no holidays.
    private func counted(from start: Date, to end: Date, in unit: Substring = "days") -> [FendSpan]? {
        var days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        if unit != "days", unit != "weeks" {
            var regional = Calendar(identifier: .gregorian)
            regional.locale = locale
            let isWorkday: (Int) -> Bool = { [calendar] offset in
                calendar.date(byAdding: .day, value: offset, to: start).map { !regional.isDateInWeekend($0) } ?? false
            }
            // Every week has as many, so only the days over whole weeks are looked at one by one.
            days = days / 7 * (1 ... 7).count(where: isWorkday) + (1 ... 7).prefix(days % 7).count(where: isWorkday)
        }
        return unit == "weeks" ? parted("\(days) days", into: ["weeks", "days"], leavingOutNone: true) : spans(of: "\(days) days to days")
    }

    /// "35 days ago", "in 2 weeks", "3 days before 25 dec", "august 5 + 5": a day a length of time from another.
    private func dayMoved(_ asked: String) -> [FendSpan]? {
        var start: Date? = today
        var forward = true
        let count: Substring
        let unit: Substring?
        if let apart = asked.wholeMatch(of: Self.kept(/([0-9]{1,6})\s*(day|week|month|year)s?\s+(ago|before|after|from)(?:\s+(.+))?/)) {
            guard (apart.3 == "ago") == (apart.4 == nil) else { return nil }
            (count, unit, forward) = (apart.1, apart.2, apart.3 == "after" || apart.3 == "from")
            start = apart.4.map { day(named: $0) } ?? today
        } else if let ahead = asked.wholeMatch(of: Self.kept(/in\s+([0-9]{1,6})\s*(day|week|month|year)s?/)) {
            (count, unit) = (ahead.1, ahead.2)
        } else if let sum = asked.wholeMatch(of: Self.kept(/(.+?)\s*([+\-−])\s*([0-9]{1,6})\s*(?:(day|week|month|year)s?)?/)) {
            (count, unit, forward) = (sum.3, sum.4, sum.2 == "+")
            start = day(named: sum.1)
        } else {
            return nil
        }
        let parts: [Substring: Calendar.Component] = ["day": .day, "week": .weekOfYear, "month": .month, "year": .year]
        guard let start, let count = Int(count), let moved = calendar.date(byAdding: parts[unit ?? "day"] ?? .day, value: forward ? count : -count, to: start) else { return nil }
        return Self.spans(for: moved, in: calendar)
    }

    /// "monday in 3 weeks" is the Monday of the week three weeks after this one. "week 44 2026" is that week's Monday.
    private func dayAsked(_ asked: String) -> [FendSpan]? {
        var found: Date?
        if let later = asked.wholeMatch(of: Self.kept(/([a-z]+)\s+in\s+([0-9]{1,6})\s+weeks?/)), let weekday = Self.place(of: later.1, in: Self.names.weekdays),
           let week = calendar.dateInterval(of: .weekOfYear, for: today)?.start
        {
            found = calendar.date(byAdding: .day, value: 7 * (Int(later.2) ?? 0) + (weekday + 6) % 7, to: week)
        } else if let near = asked.wholeMatch(of: Self.kept(/(next|last)\s+([a-z]+)/)), Self.place(of: near.2, in: Self.names.weekdays) != nil {
            found = day(named: near.2, lookingBack: near.1 == "last")
        } else if let numbered = asked.wholeMatch(of: Self.kept(/week\s+([0-9]{1,2})(?:,?\s+(?:of\s+)?([0-9]{4}))?/)), let week = Int(numbered.1), (1 ... 53).contains(week) {
            let year = numbered.2.flatMap { Int($0) } ?? calendar.component(.yearForWeekOfYear, from: today)
            found = calendar.date(from: DateComponents(weekday: 2, weekOfYear: week, yearForWeekOfYear: year))
            // A week the year does not have, such as week 53 of 2027, comes back as a week of the next year.
            found = found.flatMap { calendar.component(.weekOfYear, from: $0) == week ? $0 : nil }
        }
        return found.map { Self.spans(for: $0, in: calendar) }
    }

    /// "25 dec to 3 jan" in days, and "10pm to 2am" in hours and minutes, on the next day when the second comes first.
    /// A minus sign takes the second day from the first: "today - tomorrow" is -1 days, as fend writes it.
    private func between(_ asked: String) -> [FendSpan]? {
        guard let pair = asked.wholeMatch(of: Self.kept(/(?:(?:days\s+)?(?:from|between)\s+)?(.+?)\s+(-|−|to|until|till|and)\s+(.+)/)) else { return nil }
        let isTaken = pair.2 == "-" || pair.2 == "−"
        // A range looks for its second day after the first. A day taken from another is found from today, as the first is.
        if let first = day(named: pair.1), let second = (isTaken ? nil : day(named: pair.3, from: first)) ?? day(named: pair.3) {
            return isTaken ? counted(from: second, to: first) : counted(from: min(first, second), to: max(first, second))
        }
        let zone = calendar.timeZone
        guard let first = WorldTime.moment(String(pair.1), now: today, here: zone), var second = WorldTime.moment(String(pair.3), now: today, here: zone) else { return nil }
        if second <= first {
            second = calendar.date(byAdding: .day, value: 1, to: second) ?? second
        }
        return parted("\(Int(second.timeIntervalSince(first) / 60)) minutes", into: ["hours", "minutes"], leavingOutNone: true)
    }
}
