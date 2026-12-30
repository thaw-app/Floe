//
//  PlaceholderValues.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What a placeholder may name that is kept elsewhere in Floe.
nonisolated struct PlaceholderLookups {
    /// The text copied that many copies before the last one. Nil when there is none, or no history is kept.
    var earlierCopy: (Int) -> String? = { _ in nil }
    /// The text of the snippet with that name.
    var snippet: (String) -> String? = { _ in nil }
}

/// What placeholders are filled in with, for one snippet pasted or one quicklink opened.
nonisolated struct PlaceholderValues {
    /// The text typed for a quicklink and the text selected. Nil in a snippet, where they stand for nothing.
    var query: String?
    var selection: String?
    var clipboard = ""
    var now = Date()
    var uuid = UUID()
    var locale = Locale.autoupdatingCurrent
    var calendar = Calendar.autoupdatingCurrent
    var lookups = PlaceholderLookups()

    /// The text to put in place of a placeholder, or nil to leave it as written: a name Floe does not know, or an
    /// attribute it does not take.
    func value(of placeholder: TextPlaceholder) -> String? {
        unmodified(placeholder).map { placeholder.modifiers.reduce($0) { $1.changed($0) } }
    }

    /// Whether the placeholder is written as one that is filled in where there is a text for it: a name Floe knows,
    /// with the attributes it takes. Asked of value(of:) itself, over values with a text for everything, so what
    /// reads the selection or the clipboard for a placeholder is never at odds with what fills it in.
    static func takes(_ placeholder: TextPlaceholder) -> Bool {
        let everything = PlaceholderValues(query: "", selection: "", lookups: PlaceholderLookups(snippet: { _ in "" }))
        return everything.value(of: placeholder) != nil
    }

    private func unmodified(_ placeholder: TextPlaceholder) -> String? {
        let attributes = placeholder.attributes
        return switch placeholder.name {
        case "query" where attributes.isEmpty: query
        case "selection" where attributes.isEmpty: selection
        case "uuid" where attributes.isEmpty: uuid.uuidString
        case "clipboard": copiedText(attributes)
        case "snippet": snippetText(attributes)
        case "date", "time", "datetime", "day": dateText(placeholder.name, attributes)
        default: nil
        }
    }

    /// Nothing is filled in for an earlier copy that is not there, as for an empty clipboard.
    private func copiedText(_ attributes: [String: String]) -> String? {
        guard !attributes.isEmpty else { return clipboard }
        guard attributes.count == 1, let offset = attributes["offset"].flatMap(Int.init), offset >= 0 else { return nil }
        return offset == 0 ? clipboard : lookups.earlierCopy(offset) ?? ""
    }

    /// As in Raycast, a snippet that names another one can't be put inside a third, so two can't name each other forever.
    private func snippetText(_ attributes: [String: String]) -> String? {
        guard attributes.count == 1, let text = attributes["name"].flatMap(lookups.snippet),
              !TextPlaceholder.matches(in: text).contains(where: { $0.placeholder.name == "snippet" })
        else { return nil }
        var inside = self
        inside.query = nil
        inside.selection = nil
        // The cursor is the outer snippet's to place.
        return TextPlaceholder.filled(text) { placeholder, _ in placeholder.isCursor ? "" : inside.value(of: placeholder) }
    }

    // MARK: Dates

    private func dateText(_ name: String, _ attributes: [String: String]) -> String? {
        guard Set(attributes.keys).isSubset(of: ["offset", "format", "locale"]), let date = date(movedBy: attributes["offset"]) else { return nil }
        // Raycast rejects the two together: a format already says all there is to say.
        switch (attributes["format"], attributes["locale"]) {
        case (nil, nil): return styled(date, as: name, locale: locale, calendar: calendar)
        case let (format?, nil): return format.isEmpty ? nil : formatted(date, as: format)
        case let (nil, identifier?): return localized(date, as: name, for: identifier)
        case (_?, _?): return nil
        }
    }

    private func styled(_ date: Date, as name: String, locale: Locale, calendar: Calendar) -> String {
        func style(_ day: Date.FormatStyle.DateStyle?, _ time: Date.FormatStyle.TimeStyle?) -> Date.FormatStyle {
            Date.FormatStyle(date: day, time: time, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        }
        return switch name {
        case "date": date.formatted(style(.abbreviated, .omitted))
        case "time": date.formatted(style(.omitted, .shortened))
        case "day": date.formatted(style(nil, nil).weekday(.wide))
        default: date.formatted(style(.abbreviated, .shortened))
        }
    }

    private func formatted(_ date: Date, as format: String) -> String {
        let formatter = DateFormatter()
        // Made from its identifier, the locale leaves out the 12 or 24 hour choice in System Settings, which would
        // otherwise overrule the hours written in the format.
        formatter.locale = Locale(identifier: locale.identifier)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    private func localized(_ date: Date, as name: String, for identifier: String) -> String? {
        let region = Locale(identifier: identifier)
        guard !identifier.contains("_"), region.language.languageCode?.isISOLanguage == true, region.region?.isISORegion ?? true else { return nil }
        var calendar = region.calendar
        calendar.timeZone = self.calendar.timeZone
        return styled(date, as: name, locale: region, calendar: calendar)
    }

    private static let units: [Character: Calendar.Component] = ["m": .minute, "h": .hour, "d": .day, "M": .month, "y": .year]
    /// The most digits one offset may have: enough for any date worth writing, and too few to overflow.
    private static let offsetDigits = 6

    /// The date moved by offsets such as +2y -5M. Nil when one is not a sign, a number and a unit.
    private func date(movedBy offsets: String?) -> Date? {
        guard let offsets else { return now }
        var moved = DateComponents()
        let parts = offsets.split(whereSeparator: \.isWhitespace)
        for part in parts {
            guard let sign = part.first, sign == "+" || sign == "-", let unit = part.last.flatMap({ Self.units[$0] }) else { return nil }
            let digits = part.dropFirst().dropLast()
            guard digits.count <= Self.offsetDigits, digits.allSatisfy({ ("0" ... "9").contains($0) }), let count = Int(digits) else { return nil }
            moved.setValue((moved.value(for: unit) ?? 0) + (sign == "-" ? -count : count), for: unit)
        }
        return parts.isEmpty ? nil : calendar.date(byAdding: moved, to: now)
    }
}
