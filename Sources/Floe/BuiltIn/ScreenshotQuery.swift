//
//  ScreenshotQuery.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What a Search Screenshots query asks for: words to find in the name or the text, words for the name alone after
/// name:, for the text alone after text:, and the days after date:, as in date:yesterday text:error.
nonisolated struct ScreenshotQuery: Equatable, Sendable {
    private(set) var words: [String] = []
    private(set) var nameWords: [String] = []
    private(set) var textWords: [String] = []
    /// When the screenshots asked for were taken. Nil for any day.
    private(set) var days: Range<Date>?

    /// The days a query can ask for, by the words typed after date:.
    enum Period: String, CaseIterable {
        case today, yesterday
        case thisWeek = "this week"
        case lastWeek = "last week"
        case thisMonth = "this month"
        case lastMonth = "last month"

        /// From the first moment of the period to the first one after it, on the user's calendar.
        func days(around now: Date, in calendar: Calendar) -> Range<Date>? {
            let (unit, back): (Calendar.Component, Int) = switch self {
            case .today: (.day, 0)
            case .yesterday: (.day, 1)
            case .thisWeek: (.weekOfYear, 0)
            case .lastWeek: (.weekOfYear, 1)
            case .thisMonth: (.month, 0)
            case .lastMonth: (.month, 1)
            }
            guard let moment = calendar.date(byAdding: unit, value: -back, to: now), let whole = calendar.dateInterval(of: unit, for: moment) else { return nil }
            return whole.start ..< whole.end
        }
    }

    /// A period still being typed, such as date:yest, asks for nothing yet. A day that names no period stays a
    /// word, which nothing matches.
    init(_ query: String, now: Date = Date(), calendar: Calendar = .current) {
        var tokens = Screenshots.words(of: query)[...]
        while let token = tokens.popFirst() {
            if let word = Self.value(of: token, after: "name:") {
                nameWords += word.isEmpty ? [] : [word]
            } else if let word = Self.value(of: token, after: "text:") {
                textWords += word.isEmpty ? [] : [word]
            } else if let day = Self.value(of: token, after: "date:") {
                let two = tokens.first.map { day + " " + $0 }
                guard let typed = [two, day].compactMap(\.self).first(where: { typed in Period.allCases.contains { $0.rawValue.hasPrefix(typed) } }) else {
                    words.append(token)
                    continue
                }
                tokens = typed == two ? tokens.dropFirst() : tokens
                days = Period(rawValue: typed)?.days(around: now, in: calendar) ?? days
            } else {
                words.append(token)
            }
        }
    }

    var isEmpty: Bool {
        words.isEmpty && nameWords.isEmpty && textWords.isEmpty && days == nil
    }

    private static func value(of token: String, after label: String) -> String? {
        token.hasPrefix(label) ? String(token.dropFirst(label.count)) : nil
    }

    /// Whether a screenshot is one asked for. The haystack is the one Screenshots.haystack makes: the name on its
    /// first line, the text after it.
    func matches(_ shot: Screenshot, haystack: String) -> Bool {
        if let days, !days.contains(shot.taken) {
            return false
        }
        guard Screenshots.matches(haystack: haystack, words: words) else { return false }
        guard !nameWords.isEmpty || !textWords.isEmpty else { return true }
        let cut = haystack.firstIndex(of: "\n") ?? haystack.endIndex
        return nameWords.allSatisfy { haystack[..<cut].contains($0) } && textWords.allSatisfy { haystack[cut...].contains($0) }
    }
}
