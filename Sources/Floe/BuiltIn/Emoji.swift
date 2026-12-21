//
//  Emoji.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import Foundation
import Synchronization

/// One emoji or symbol: the character to paste and its display name.
nonisolated struct EmojiResult: Sendable {
    let character: String
    let name: String
    /// The emoji before a skin tone was put on it. Its use is counted under this one, whatever the tone.
    var untoned: String?

    var id: String {
        Self.id(for: untoned ?? character)
    }

    /// The same emoji in a skin tone, when it is one that takes a tone.
    func toned(_ tone: EmojiSkinTone) -> EmojiResult {
        let toned = tone.applied(to: character)
        return toned == character ? self : EmojiResult(character: toned, name: name, untoned: character)
    }

    /// One id for a symbol with and without the emoji style, so uses counted under "❤" carry over to "❤️".
    static func id(for character: String) -> String {
        "emoji:\(EmojiTable.plain(character))"
    }
}

/// The skin tone hands and people are shown and pasted in.
nonisolated enum EmojiSkinTone: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, light, mediumLight, medium, mediumDark, dark

    var id: String {
        rawValue
    }

    /// The tone's name, as the picker says it beside the hand.
    var label: String {
        switch self {
        case .none: String(localized: "Default", bundle: .floe, comment: "A skin tone for emoji: the yellow one, with no tone.")
        case .light: String(localized: "Light", bundle: .floe, comment: "A skin tone for emoji.")
        case .mediumLight: String(localized: "Medium-Light", bundle: .floe, comment: "A skin tone for emoji.")
        case .medium: String(localized: "Medium", bundle: .floe, comment: "A skin tone for emoji.")
        case .mediumDark: String(localized: "Medium-Dark", bundle: .floe, comment: "A skin tone for emoji.")
        case .dark: String(localized: "Dark", bundle: .floe, comment: "A skin tone for emoji.")
        }
    }

    /// The modifier Unicode puts after an emoji to tone it, U+1F3FB to U+1F3FF.
    var modifier: Unicode.Scalar? {
        switch self {
        case .none: nil
        case .light: "\u{1F3FB}"
        case .mediumLight: "\u{1F3FC}"
        case .medium: "\u{1F3FD}"
        case .mediumDark: "\u{1F3FE}"
        case .dark: "\u{1F3FF}"
        }
    }

    /// The emoji in this tone. Only one with a single person or hand in it is toned: a family or a
    /// handshake takes a tone for each of its people, and a guess at those draws as separate pictures.
    func applied(to emoji: String) -> String {
        guard let modifier else { return emoji }
        let scalars = Array(emoji.unicodeScalars)
        let bases = scalars.indices.filter { scalars[$0].properties.isEmojiModifierBase }
        guard bases.count == 1, let base = bases.first, !scalars.contains(where: \.properties.isEmojiModifier) else { return emoji }
        var toned = String.UnicodeScalarView(scalars[...base])
        toned.append(modifier)
        // A tone takes the place of the selector that asks for the picture form.
        let rest = scalars[(base + 1)...]
        toned.append(contentsOf: rest.first == "\u{FE0F}" ? rest.dropFirst() : rest)
        return String(toned)
    }
}

/// The emoji and symbol catalog: the bundled emoji table with its names and words, then every other named
/// symbol scalar under its Unicode name. The table is built by the first search that needs it and dropped
/// when the launcher trims.
nonisolated enum EmojiCatalog {
    struct Entry: Sendable {
        let character: String
        let name: String
        let searchText: String
        let keywords: [String]
    }

    private struct Cache {
        var entries: [Entry]?
        var builds = 0
    }

    private static let cache = Mutex(Cache())

    /// Lets the table go; the next search builds it again.
    static func release() {
        cache.withLock { $0.entries = nil }
    }

    /// How many times the table has been built since launch.
    static var buildCount: Int {
        cache.withLock { $0.builds }
    }

    static func entries() -> [Entry] {
        if let cached = cache.withLock({ $0.entries }) {
            return cached
        }
        // Built outside the lock: two callers may both build, and the first to finish is kept.
        let built = build()
        return cache.withLock { cache in
            if let cached = cache.entries {
                return cached
            }
            cache.entries = built
            cache.builds += 1
            return built
        }
    }

    /// With an empty term: recent picks first, then common standbys. Otherwise the best
    /// name and keyword matches, nudged by how often and how recently each was used.
    /// The words are the user's own for an emoji, by its id: the aliases given to emoji, as ownWords reads them.
    static func search(term: String, frecency: (String) -> Double, words: [String: [String]] = [:], limit: Int = 8) -> [EmojiResult] {
        let all = entries()
        let needle = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else {
            let recent = all
                .filter { frecency($0.character) > 0 }
                .min(count: limit) { frecency($0.character) > frecency($1.character) }
            let seen = Set(recent.map(\.character))
            let fill = commonCharacters
                .compactMap { character in all.first(where: { $0.character == character }) }
                .filter { !seen.contains($0.character) }
                .prefix(max(0, limit - recent.count))
            return (recent + fill).map { EmojiResult(character: $0.character, name: $0.name) }
        }
        return all
            .compactMap { entry -> (Entry, Double)? in
                let own = words.isEmpty ? nil : words[EmojiResult.id(for: entry.character)]
                guard let match = score(needle: needle, entry: entry, own: own ?? []) else { return nil }
                return (entry, Double(match) + min(20, frecency(entry.character) * 2))
            }
            .min(count: limit) { $0.1 > $1.1 }
            .map { EmojiResult(character: $0.0.character, name: $0.0.name) }
    }

    /// The words the user gave each emoji, by its id, from the aliases: an emoji's alias is one or more words.
    static func ownWords(in aliases: [String: String]) -> [String: [String]] {
        aliases.filter { $0.key.hasPrefix("emoji:") }.mapValues { alias in
            alias.lowercased().split { $0 == "," || $0.isWhitespace }.map(String.init)
        }
    }

    private static func score(needle: String, entry: Entry, own: [String]) -> Int? {
        // A word the user gave the emoji leads every name and keyword, typed whole or from its start.
        if own.contains(needle) {
            return 1200
        }
        if own.contains(where: { $0.hasPrefix(needle) }) {
            return 1150
        }
        // An exact name beats an exact word, so "fire" puts 🔥 before ❤️‍🔥 and 🚒.
        if entry.searchText == needle {
            return 1100
        }
        if entry.keywords.contains(needle) {
            return 1000
        }
        // Words match only from a start or as one run: across this many, scattered letters would match nearly everything.
        let keywordScore = entry.keywords.compactMap { Fuzzy.tierScore(needle, $0) }.max()
        return [Fuzzy.score(needle, entry.searchText), keywordScore].compactMap(\.self).max()
    }

    private static func build() -> [Entry] {
        var out: [Entry] = []
        out.reserveCapacity(8192)
        var covered = Set<String>()
        for row in EmojiTable.bundled() {
            covered.insert(EmojiTable.plain(row.character))
            out.append(Entry(
                character: row.character,
                name: EmojiTable.titled(row.name),
                searchText: row.name.lowercased(),
                keywords: row.keywords.map { $0.lowercased() }
            ))
        }
        let symbols = CharacterSet.symbols
        for value in UInt32(0) ... 0x10FFFF {
            guard let scalar = Unicode.Scalar(value), symbols.contains(scalar) else { continue }
            // Swift counts a few of them as the same character, the Greek varia as the grave accent, so each comes in once.
            guard let rawName = scalar.properties.name, covered.insert(String(scalar)).inserted else { continue }
            out.append(Entry(character: String(scalar), name: rawName.capitalized, searchText: rawName.lowercased(), keywords: []))
        }
        return out
    }

    /// Standbys shown for an empty query when there are no recents yet, each written as the emoji table writes it.
    private static let commonCharacters: [String] = [
        "🔥", "❤️", "😀", "👍", "🎉", "✅", "❌", "⭐",
    ]
}
