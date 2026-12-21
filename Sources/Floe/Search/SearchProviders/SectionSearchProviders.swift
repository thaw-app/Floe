//
//  SectionSearchProviders.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Upcoming events for a query that asks for the agenda, split into Today and Tomorrow. With nothing typed,
/// the meeting about to start.
struct CalendarSearchProvider: SearchProvider {
    /// The agenda is read through these, so a test can stand in for the user's calendars.
    var events: (String) -> [CalendarEvent] = { CalendarAgenda.shared.events(matching: $0) }
    var upNext: () -> CalendarEvent? = { CalendarAgenda.shared.upNext() }

    func contribution(for context: SearchContext) -> SearchContribution {
        guard !context.query.isEmpty else {
            let section = String(localized: "Up Next", bundle: .floe, comment: "A section title above the meeting that is about to start.")
            return SearchContribution(sectioned: upNext().map { [RootResult(item: .event($0), section: section)] } ?? [])
        }
        let agenda = events(context.query)
        let today = agenda.filter { Calendar.current.isDateInToday($0.startDate) }
        let tomorrow = agenda.filter { !Calendar.current.isDateInToday($0.startDate) }
        return SearchContribution(
            sectioned: today.map { RootResult(item: .event($0), section: String(localized: "Today", bundle: .floe)) }
                + tomorrow.map { RootResult(item: .event($0), section: String(localized: "Tomorrow", bundle: .floe)) }
        )
    }
}

/// `:` followed by a name lists the emoji and symbols that match it.
struct EmojiSearchProvider: SearchProvider {
    static let prefix = ":"

    func contribution(for context: SearchContext) -> SearchContribution {
        guard !context.isOff(.emojiSearch) else { return SearchContribution() }
        let term = context.query.hasPrefix(Self.prefix) ? String(context.query.dropFirst(Self.prefix.count)) : context.text(afterAliasOf: .emojiSearch)
        guard let term else { return SearchContribution() }
        let matches = EmojiCatalog.search(
            term: term,
            frecency: { context.frecency(EmojiResult.id(for: $0)) },
            words: EmojiCatalog.ownWords(in: context.aliases)
        )
        let section = String(localized: "Emoji & Symbols", bundle: .floe)
        return SearchContribution(sectioned: matches.map { RootResult(item: .emoji($0.toned(context.emojiSkinTone)), section: section) })
    }
}
