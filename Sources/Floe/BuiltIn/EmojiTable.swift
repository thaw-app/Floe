//
//  EmojiTable.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Reads Emoji.tsv, which scripts/generate-emoji.py writes from Google's emoji-metadata and the Unicode CLDR:
/// each emoji in picker order with its name and the words that find it, then the symbols CLDR names.
nonisolated enum EmojiTable {
    struct Row: Equatable {
        let character: String
        let name: String
        let keywords: [String]
    }

    /// The rows of the bundled table this Mac can draw.
    static func bundled() -> [Row] {
        #if SWIFT_PACKAGE
            let bundle = Bundle.module
        #else
            let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "Emoji", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return rows(in: text)
    }

    /// One row per line that is not a comment: the character, its name, then its words, separated by tabs.
    /// An emoji newer than this Mac's Unicode is left out, since it would show as an empty box.
    static func rows(in text: String) -> [Row] {
        text.split(separator: "\n").compactMap { line in
            guard !line.hasPrefix("#") else { return nil }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 2, !fields[0].isEmpty, isKnown(fields[0]) else { return nil }
            return Row(character: fields[0], name: fields[1], keywords: Array(fields.dropFirst(2)))
        }
    }

    static func isKnown(_ character: String) -> Bool {
        character.unicodeScalars.allSatisfy { $0.properties.generalCategory != .unassigned }
    }

    /// The character without the variation selector that asks for emoji style, so the two forms of one symbol meet.
    static func plain(_ character: String) -> String {
        String(String.UnicodeScalarView(character.unicodeScalars.filter { $0 != "\u{FE0F}" }))
    }

    /// Each word's first letter raised and the rest kept, so "OK hand" becomes "OK Hand", not "Ok Hand".
    static func titled(_ name: String) -> String {
        name.split(separator: " ", omittingEmptySubsequences: false)
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}
