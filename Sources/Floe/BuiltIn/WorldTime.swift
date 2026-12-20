//
//  WorldTime.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// `time in tokyo` and `time 5pm in berlin`: the clock somewhere else, now or at a time of day here.
nonisolated enum WorldTime {
    static let keyword = "time"

    /// Cities people ask for that the time zone database files under another one.
    private static let aliases: [String: String] = [
        "san francisco": "America/Los_Angeles", "sf": "America/Los_Angeles", "la": "America/Los_Angeles", "seattle": "America/Los_Angeles",
        "nyc": "America/New_York", "boston": "America/New_York", "washington": "America/New_York", "miami": "America/New_York",
        "austin": "America/Chicago", "dallas": "America/Chicago", "houston": "America/Chicago", "montreal": "America/Toronto",
        "cdmx": "America/Mexico_City", "guadalajara": "America/Mexico_City", "rio": "America/Sao_Paulo",
        "munich": "Europe/Berlin", "frankfurt": "Europe/Berlin", "hamburg": "Europe/Berlin", "barcelona": "Europe/Madrid",
        "milan": "Europe/Rome", "geneva": "Europe/Zurich", "beijing": "Asia/Shanghai", "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata",
        "bangalore": "Asia/Kolkata", "osaka": "Asia/Tokyo", "kyoto": "Asia/Tokyo", "abu dhabi": "Asia/Dubai", "tel aviv": "Asia/Jerusalem",
        "ldn": "Europe/London", "ny": "America/New_York", "pt": "America/Los_Angeles", "mt": "America/Denver", "ct": "America/Chicago",
        "et": "America/New_York",
    ]

    /// Every zone's city, read from its identifier: "America/New_York" is New York. Made once, since the keyword asks on every keystroke.
    private static let cities: [(city: String, lowercased: String, identifier: String)] = TimeZone.knownTimeZoneIdentifiers.compactMap { identifier in
        guard let last = identifier.split(separator: "/").last else { return nil }
        let city = last.replacingOccurrences(of: "_", with: " ")
        return (city, city.lowercased(), identifier)
    }

    /// The zone a place name stands for, with the name to show. A city of the time zone database, one of the
    /// aliases, or an abbreviation such as UTC or PST.
    static func zone(named name: String) -> (zone: TimeZone, place: String)? {
        let wanted = name.lowercased().trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return nil }
        if let identifier = aliases[wanted], let zone = TimeZone(identifier: identifier) {
            return (zone, wanted.count <= 4 ? wanted.uppercased() : wanted.capitalized)
        }
        let match = cities.first { $0.lowercased == wanted }
            ?? cities.filter { $0.lowercased.hasPrefix(wanted) && wanted.count >= 3 }.min { $0.city.count < $1.city.count }
        if let match, let zone = TimeZone(identifier: match.identifier) {
            return (zone, match.city)
        }
        return TimeZone(abbreviation: wanted.uppercased()).map { ($0, wanted.uppercased()) }
    }

    /// The time of day typed before `in`, on the day of `now` in `here`. Nil when it is not a time.
    static func moment(_ text: String, now: Date, here: TimeZone) -> Date? {
        let compact = text.lowercased().replacingOccurrences(of: " ", with: "")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = here
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = here
        for format in ["h:mma", "ha", "H:mm"] {
            formatter.dateFormat = format
            guard let parsed = formatter.date(from: compact) else { continue }
            let time = calendar.dateComponents([.hour, .minute], from: parsed)
            return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: now)
        }
        return nil
    }

    /// "in tokyo", "5pm in berlin", "5pm ldn in sf", "in 4 hours", "in 4 hours in sf" and "diff paris".
    static func row(for text: String, now: Date = Date(), here: TimeZone = .current, locale: Locale = .current) -> AnswerRow? {
        var rest = text.trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        if let apart = rest.wholeMatch(of: /(?i)diff(?:erence)?\s+(?:to\s+|with\s+|from\s+)?(.+)/) {
            guard let there = zone(named: String(apart.1)) else { return nil }
            let far = difference(from: here, to: there.zone, at: now)
            return AnswerRow(id: "time", text: far, subtitle: title(of: now, in: there, locale: locale), kind: kind, symbol: "clock")
        }
        var date = now
        var origin: (zone: TimeZone, place: String)?
        if let later = rest.prefixMatch(of: /(?i)in\s+([0-9]+(?:\.[0-9]+)?)\s*(hours?|hrs?|h|minutes?|mins?|m)\b\s*/) {
            date = now.addingTimeInterval((Double(later.1) ?? 0) * (later.2.lowercased().hasPrefix("h") ? 3600 : 60))
            rest = String(rest[later.range.upperBound...])
        } else if let range = rest.range(of: " in ", options: [.caseInsensitive, .backwards]) {
            let asked = rest[..<range.lowerBound]
            guard let clock = asked.prefixMatch(of: /(?i)[0-9]{1,2}(?::[0-9]{2})?\s*(?:am|pm)?/) else { return nil }
            let from = asked[clock.range.upperBound...].trimmingCharacters(in: .whitespaces)
            origin = zone(named: from)
            guard from.isEmpty || origin != nil, let moment = moment(String(clock.output), now: now, here: origin?.zone ?? here) else { return nil }
            date = moment
            rest = String(rest[range.lowerBound...]).trimmingCharacters(in: .whitespaces)
        }
        if rest.lowercased().hasPrefix("in ") {
            rest = String(rest.dropFirst(3))
        }
        guard let found = rest.isEmpty ? (here, place(of: here)) : zone(named: rest) else { return nil }
        var clock = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        clock.timeZone = found.zone
        let subtitle = origin.map { title(of: date, in: $0, locale: locale) } ?? difference(from: here, to: found.zone, at: date)
        var row = AnswerRow(id: "time", text: date.formatted(clock), subtitle: subtitle, kind: kind, symbol: "clock")
        row.title = title(of: date, in: found, locale: locale)
        return row
    }

    /// "5pm ldn in sf" without the keyword: a time of day is no name of anything else, so it may lead.
    static func rowWithoutKeyword(for text: String, now: Date = Date(), here: TimeZone = .current, locale: Locale = .current) -> AnswerRow? {
        guard text.wholeMatch(of: /(?i)[0-9]{1,2}(?::[0-9]{2}\s*(?:am|pm)?|\s*(?:am|pm))\b.*\sin\s.+/) != nil else { return nil }
        return row(for: text, now: now, here: here, locale: locale)
    }

    private static var kind: String {
        String(localized: "Time", bundle: .floe, comment: "The kind of a result, shown beside its title. Here the time in another city.")
    }

    /// The city a zone is filed under: "America/Mexico_City" is Mexico City.
    private static func place(of zone: TimeZone) -> String {
        zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone.identifier
    }

    private static func title(of date: Date, in found: (zone: TimeZone, place: String), locale: Locale) -> String {
        var clock = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        clock.timeZone = found.zone
        var day = Date.FormatStyle(locale: locale).weekday(.wide)
        day.timeZone = found.zone
        return String(localized: "\(date.formatted(clock)), \(date.formatted(day)) in \(found.place)", bundle: .floe, comment: "A time somewhere else. The placeholders are a time of day, a weekday and a city, as in 9:41 PM, Tuesday in Tokyo.")
    }

    /// How far the place's clock is from the one here, in words.
    static func difference(from here: TimeZone, to there: TimeZone, at date: Date) -> String {
        let seconds = there.secondsFromGMT(for: date) - here.secondsFromGMT(for: date)
        guard seconds != 0 else {
            return String(localized: "The same time as here", bundle: .floe)
        }
        let length = Duration.seconds(abs(seconds)).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return seconds > 0
            ? String(localized: "\(length) ahead of here", bundle: .floe, comment: "The placeholder is a length of time, such as 9 hours.")
            : String(localized: "\(length) behind here", bundle: .floe, comment: "The placeholder is a length of time, such as 9 hours.")
    }
}
