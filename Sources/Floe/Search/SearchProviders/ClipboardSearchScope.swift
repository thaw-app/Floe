//
//  ClipboardSearchScope.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// `clipboard meeting`: the saved copies that match, as the clipboard history lists them.
struct ClipboardSearchScope: SearchScope {
    var builtIn: RootItem? {
        .clipboardHistory
    }

    /// The history is long; the scope shows the first screens of it.
    static let limit = 50

    nonisolated static let word = "clipboard"

    let keyword = Self.word
    let title = String(localized: "Clipboard History", bundle: .floe)
    let emptyTitle = String(localized: "No clipboard entries match", bundle: .floe)
    /// The history is read through this, so a test can stand in for the user's own.
    var entries: () -> [ClipboardEntry] = { [] }

    /// Lives as long as the scope, which the launcher keeps.
    let searchText = ClipboardSearchText()

    func results(for text: String, context _: SearchContext) -> [RootItem] {
        Self.matching(entries(), query: text, searchText: searchText).prefix(Self.limit).map(RootItem.clipboardEntry)
    }

    /// Entries whose text, files, source app or the text in an image contain every word of the query, pins first,
    /// then newest first.
    static func matching(_ entries: [ClipboardEntry], query: String, searchText: ClipboardSearchText) -> [ClipboardEntry] {
        let words = TypedWords(query)
        let matching = words.isEmpty ? entries : zip(entries, searchText.texts(for: entries))
            .filter { words.areAll(inLowercased: $0.1) }
            .map(\.0)
        return matching.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned {
                return lhs.pinned
            }
            return lhs.date > rhs.date
        }
    }
}

/// The lowercased text each copy is searched by, kept until the list of copies changes.
final class ClipboardSearchText {
    private var made: (entries: [ClipboardEntry], texts: [String])?

    func texts(for entries: [ClipboardEntry]) -> [String] {
        // Unchanged copies share their storage with the kept ones, so this comparison costs nothing.
        if let made, made.entries == entries {
            return made.texts
        }
        let texts = entries.map(Self.text(of:))
        made = (entries, texts)
        return texts
    }

    static func text(of entry: ClipboardEntry) -> String {
        "\(entry.title) \(entry.text ?? "") \((entry.filePaths ?? []).joined(separator: " ")) \(entry.sourceApp ?? "") \(entry.recognizedText ?? "")".lowercased()
    }
}

nonisolated extension ClipboardEntry.Kind {
    var symbol: String {
        switch self {
        case .text: "doc.text"
        case .link: "link"
        case .image: "photo"
        case .file: "folder"
        }
    }
}
