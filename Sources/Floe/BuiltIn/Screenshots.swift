//
//  Screenshots.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// A screenshot on disk: where it is, when it was taken, and when the file last changed, which says whether the
/// text read from it is still the text in it.
nonisolated struct Screenshot: Identifiable, Hashable, Sendable {
    let url: URL
    let taken: Date
    var modified: Date

    var id: String {
        url.path
    }

    var name: String {
        url.deletingPathExtension().lastPathComponent
    }
}

/// How Search Screenshots shows them: one a row beside a preview, or thumbnails in a grid.
nonisolated enum ScreenshotLayout: String, CaseIterable, Sendable {
    case list
    case grid

    /// Where the choice is kept, for the view to open as it was left.
    static let storageKey = "screenshotsLayout"

    var other: ScreenshotLayout {
        self == .list ? .grid : .list
    }
}

/// How wide a thumbnail of the grid is, which Command with plus and minus change.
nonisolated enum ScreenshotTileSize {
    static let sizes: [Double] = [120, 160, 200, 260]
    static let standard: Double = 160
    /// Where the choice is kept, for the grid to open as it was left.
    static let storageKey = "screenshotsTileSize"

    /// The size kept, or the standard one for none or for one that is no longer a choice.
    static func kept(_ stored: Double) -> Double {
        sizes.contains(stored) ? stored : standard
    }

    /// The next size up or down, and the same one at either end.
    static func stepped(from size: Double, larger: Bool) -> Double {
        let index = sizes.firstIndex(of: size) ?? sizes.firstIndex(of: standard) ?? 0
        return sizes[min(max(index + (larger ? 1 : -1), 0), sizes.count - 1)]
    }
}

/// What Search Screenshots decides: which files count, the order they are shown in, which match a query, and
/// where the arrows move the selection.
nonisolated enum Screenshots {
    /// The kinds of picture a folder the user added is searched for. Spotlight's mark needs no such list.
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tif", "tiff", "gif", "webp"]

    static func isImage(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    /// Every screenshot once, newest first. Spotlight and a folder the user added can both find the same file.
    static func merged(_ lists: [[Screenshot]]) -> [Screenshot] {
        var seen: Set<String> = []
        var all: [Screenshot] = []
        for shot in lists.joined() where seen.insert(shot.url.standardizedFileURL.path).inserted {
            all.append(shot)
        }
        return all.sorted { $0.taken > $1.taken }
    }

    /// The folders the user added, each once, with a leading tilde read as the home folder.
    static func folders(_ paths: [String], home: String = NSHomeDirectory()) -> [URL] {
        var seen: Set<String> = []
        return paths.compactMap { path in
            let trimmed = path.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            let startsAtHome = trimmed == "~" || trimmed.hasPrefix("~/")
            let expanded = startsAtHome ? home + trimmed.dropFirst() : trimmed
            let url = URL(fileURLWithPath: expanded).standardizedFileURL
            return seen.insert(url.path).inserted ? url : nil
        }
    }

    /// The words of a query, folded so "Café" finds "cafe" and "INVOICE" finds "invoice".
    static func words(of query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// A screenshot's name and the text read from it, folded once so each key typed only looks words up in it.
    static func haystack(name: String, text: String?) -> String {
        fold(name) + "\n" + fold(text ?? "")
    }

    /// Whether every word is in a haystack. A word holds no spaces or line breaks, so none spans name and text.
    static func matches(haystack: String, words: [String]) -> Bool {
        words.allSatisfy { haystack.contains($0) }
    }

    /// The first line of the text that holds a word of the query the name does not, or one asked of the text
    /// alone, which says why a screenshot matched. Nil when the name holds every word, or the text none of them.
    static func excerpt(of text: String, name: String, words: [String], inText: [String] = []) -> String? {
        let folded = fold(name)
        let missing = words.filter { !folded.contains($0) } + inText
        guard !missing.isEmpty else { return nil }
        return text.split(whereSeparator: \.isNewline).first { line in
            let line = fold(String(line))
            return missing.contains { line.contains($0) }
        }.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The keys that move the selection: the arrows across a grid and down its columns, Up and Down in a list.
    enum Move {
        case up, down, left, right, pageUp, pageDown, first, last
    }

    static func move(_ key: UInt16) -> Move? {
        switch key {
        case 126: .up
        case 125: .down
        case 123: .left
        case 124: .right
        case 116: .pageUp
        case 121: .pageDown
        case 115: .first
        case 119: .last
        default: nil
        }
    }

    /// Where a move takes the selection. Left and Right do nothing in a list, where they move the cursor in the
    /// search field.
    static func moved(_ selection: Int, _ move: Move, count: Int, perRow: Int) -> Int {
        guard count > 0 else { return 0 }
        let row = max(1, perRow)
        let target = switch move {
        case .up: selection - row
        case .down: selection + row
        case .left: row > 1 ? selection - 1 : selection
        case .right: row > 1 ? selection + 1 : selection
        case .pageUp: selection - row * 4
        case .pageDown: selection + row * 4
        case .first: 0
        case .last: count - 1
        }
        // Down from a column the shorter last row lacks lands on the last screenshot.
        return min(max(target, move == .up || move == .pageUp ? selection % row : 0), count - 1)
    }

    static func perRow(width: Double, tile: Double, spacing: Double) -> Int {
        max(1, Int((width + spacing) / (tile + spacing)))
    }
}
