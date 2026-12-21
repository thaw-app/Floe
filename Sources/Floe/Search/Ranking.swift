//
//  Ranking.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import Foundation

nonisolated enum Fuzzy {
    /// Higher is better; nil means no match.
    static func score(_ query: String, _ candidate: String) -> Int? {
        evaluate(query, candidate, wantPositions: false)?.score
    }

    /// The score of a match that is a prefix, a word start, initials or one run of characters, and nil for anything looser.
    static func tierScore(_ query: String, _ candidate: String) -> Int? {
        evaluate(query, candidate, wantPositions: false, scattered: false)?.score
    }
}

extension RootItem {
    var isApp: Bool {
        if case .app = self {
            return true
        }
        return false
    }

    /// Other names a result has, matched as fully as its title: an app's name in the Mac's language.
    var otherTitles: [String] {
        if case let .app(app) = self {
            return app.otherNames
        }
        return []
    }

    /// Other words a result answers to, matched like its title.
    var keywords: [String] {
        switch self {
        case let .command(command): [command.extensionTitle] + command.keywords
        case let .system(command): command.keywords
        case let .settingsPane(pane): pane.keywords
        case let .note(action, _): action == .new ? AppRole.notes.keywords : [String(localized: "add to note", bundle: .floe, comment: "A search keyword for the row that adds text to a note. Lowercase.")]
        case let .thaw(action): action.keywords
        case let .punkto(action): action.keywords
        case let .finderSelection(role, _): role.keywords
        case .clipboardApp: AppRole.clipboard.keywords
        case let .snippet(snippet): [snippet.keyword]
        case let .app(app): app.spellings
        // A search's keyword is the start of a query. Alone it is a word the row answers to, under a name that starts with it.
        case let .quicklink(link, _, _, _): link.takesQuery ? [link.keyword] : []
        case let .sshHost(host, _): host.keywords
        case let .checkpoint(checkpoint): [checkpoint.name, Checkpoint.keyword, "checkpoint"]
        case .focus: FocusRequest.keywords.keywordList
        case .extensionStore: String(localized: "extensions, install, raycast", bundle: .floe, comment: "Words that find the Extension Store row in the launcher's search, separated by commas. Lowercase.").keywordList
        default: []
        }
    }
}

/// Orders the root search. Usage and settings come in as plain values, so this stays free of stored state.
enum Ranking {
    /// Use count weighted by recency: an item opened often but not lately fades behind one used today.
    static func frecency(count: Int, age: TimeInterval) -> Double {
        let weight: Double = switch age {
        case ..<3600: 4
        case ..<86400: 2
        case ..<604_800: 1
        case ..<2_592_000: 0.5
        default: 0.25
        }
        return Double(count) * weight
    }

    /// How far an app's use anywhere lifts it in a search: its days of use, weighted by how lately as Floe's own uses
    /// are, and at most half the lift those give. Opening an app from Floe says more about what is searched for there
    /// than opening it from the Dock.
    static func appUseBoost(_ use: AppUse?, now: Date) -> Double {
        guard let use else { return 0 }
        return min(10, frecency(count: use.days, age: now.timeIntervalSince(use.lastUsed)) / 4)
    }

    /// The most a row's picks from one search count.
    static let mostPicks = 3

    /// The picks from a search after one more. The row picked gains one and every other row loses one, so a row
    /// picked a few times running takes the place over, however long another held it.
    static func picks(_ picks: [String: Int], adding id: String) -> [String: Int] {
        var next = picks.compactMapValues { $0 > 1 ? $0 - 1 : nil }
        next[id] = min(mostPicks, (picks[id] ?? 0) + 1)
        return next
    }

    /// How far its picks from the search typed lift a row. One pick counts as much as all its use elsewhere can, and
    /// three carry it past a better match that is used a lot. An exact alias still wins.
    static func pickBoost(_ picks: Int) -> Double {
        Double(min(max(picks, 0), mostPicks)) * 20
    }

    /// An exact alias wins outright; an alias prefix ranks with a title prefix.
    static func score(query: String, title: String, alias: String?) -> Int? {
        let titleScore = Fuzzy.score(query, title)
        guard let alias = alias?.lowercased(), !alias.isEmpty else { return titleScore }
        if alias == query.lowercased() {
            return 1000
        }
        if alias.hasPrefix(query.lowercased()) {
            return max(titleScore ?? 0, 95)
        }
        return titleScore
    }

    /// No query: favourites, then recently used, then commands and applications.
    /// `searchOnly` items are too many to list: they show here only as a favorite or a suggestion.
    static func browse(_ all: [RootItem], searchOnly: [RootItem] = [], favorites: [String], frecency: (String) -> Double) -> [RootResult] {
        let known = all + searchOnly
        let byID = known.keyed(by: \.id) { _, first, _ in first }
        let favoriteItems = favorites.compactMap { byID[$0] }
        let favoriteIDs = Set(favoriteItems.map(\.id))
        // Equally used items keep the order they came in, which a plain sort does not promise.
        let suggestions = known
            .filter { !favoriteIDs.contains($0.id) && frecency($0.id) > 0 }
            .min(count: 5) { frecency($0.id) > frecency($1.id) }
        let shown = favoriteIDs.union(suggestions.map(\.id))
        let (commands, apps) = all.filter { !shown.contains($0.id) }.partitioned(by: \.isApp)
        return favoriteItems.map { RootResult(item: $0, section: String(localized: "Favorites", bundle: .floe)) }
            + suggestions.map { RootResult(item: $0, section: String(localized: "Suggestions", bundle: .floe, comment: "A section title above results Floe suggests.")) }
            + commands.map { RootResult(item: $0, section: String(localized: "Commands", bundle: .floe)) }
            + apps.map { RootResult(item: $0, section: String(localized: "Applications", bundle: .floe)) }
    }

    /// What nudges a row besides its use in Floe: an app's use anywhere, as appUse weighs it, and how often each row
    /// was opened from this very query before, by id.
    struct Learned {
        var appUse: (AppEntry) -> Double = { _ in 0 }
        var picks: [String: Int] = [:]
    }

    /// With a query: match quality first, nudged by how often and how recently each item is used, and by what was
    /// learned of it.
    static func search(
        _ all: [RootItem],
        query: String,
        favorites: [String],
        alias: (RootItem) -> String?,
        frecency: (String) -> Double,
        learned: Learned = Learned(),
        limit: Int = 40
    ) -> [RootResult] {
        // A set, so the favorite check inside the loop is one hash lookup and not a walk of the list.
        let favoriteIDs = Set(favorites)
        let typos = TypoMatch(query)
        return all.compactMap { item -> (RootItem, Double)? in
            var best = score(query: query, title: item.title, alias: alias(item))
            for title in item.otherTitles {
                if let found = Fuzzy.score(query, title), found > best ?? Int.min {
                    best = found
                }
            }
            for keyword in item.keywords {
                if let found = keywordScore(query, keyword), found > best ?? Int.min {
                    best = found
                }
            }
            if best == nil {
                best = heldTextScore(query, in: item)
            }
            // An app the query only misses by a typo or two, ranked under everything that matched without one.
            if best == nil, item.isApp, let typos {
                best = ([item.title] + item.otherTitles).compactMap(typos.score).max()
            }
            guard let match = best else { return nil }
            // The id is built from the row each time it is asked for, so it is asked for once.
            let id = item.id
            let usedInFloe = min(20, frecency(id) * 2)
            // The larger of the two, not their sum: macOS counts an app opened from Floe among its uses too.
            let usedAnywhere = if case let .app(app) = item { learned.appUse(app) } else { 0.0 }
            let boost = max(usedInFloe, usedAnywhere) + (favoriteIDs.contains(id) ? 5 : 0) + pickBoost(learned.picks[id] ?? 0)
            return (item, Double(match) + boost)
        }
        // Equal scores keep the order they came in, which a plain sort does not promise.
        .min(count: limit) { $0.1 > $1.1 }
        .map { RootResult(item: $0.0, section: nil) }
    }

    /// A keyword counts for less than the title it stands in for, and scattered letters in one do
    /// not count at all: an item with many keywords would otherwise answer to almost anything.
    static func keywordScore(_ query: String, _ keyword: String) -> Int? {
        // The tiers start at a substring's score, so nothing scattered is worked out only to be dropped.
        Fuzzy.tierScore(query, keyword).map { $0 - 15 }
    }

    /// A snippet is found by its text too, as a weak match: under any row whose name or keyword holds the search.
    /// Not by a search under three letters, which most texts hold.
    static func heldTextScore(_ query: String, in item: RootItem) -> Int? {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard case let .snippet(snippet) = item, words.count >= 3 else { return nil }
        return snippet.text.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) == nil ? nil : 30
    }

    /// A menu bar item matches on its name, or less strongly on the app that owns it.
    static nonisolated func menuBarScore(query: String, name: String, owner: String) -> Int? {
        [Fuzzy.score(query, name), Fuzzy.score(query, owner).map { $0 - 10 }].compactMap(\.self).max()
    }
}

extension Collection {
    /// The elements a score keeps, the highest first. Equal scores keep the order they came in.
    nonisolated func ranked(limit: Int? = nil, by score: (Element) -> Int?) -> [Element] {
        compactMap { element in score(element).map { (element, $0) } }
            .min(count: limit ?? count) { $0.1 > $1.1 }
            .map(\.0)
    }
}
