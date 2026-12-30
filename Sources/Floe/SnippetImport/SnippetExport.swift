//
//  SnippetExport.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// A snippet as another app wrote it, before it is one of Floe's.
nonisolated struct ImportedSnippet: Equatable {
    var name: String
    var keyword: String
    var text: String
}

/// Reads the snippets out of a file another app exported, or out of the text replacements macOS keeps.
nonisolated enum SnippetExport {
    /// The key of the text replacements in the defaults every app may read.
    static let replacementsKey = "NSUserDictionaryReplacementItems"
    private static let zipSignature = Data("PK".utf8)
    /// The most a property list of text replacements may take.
    static let plistLimit = 16 * 1024 * 1024
    /// The most a file of either kind may take.
    static let largestFile = max(plistLimit, ZipArchive.Limits().archive)

    /// A collection exported from Alfred, or the property list macOS makes of dragged text replacements.
    static func read(_ file: Data) -> [ImportedSnippet]? {
        file.starts(with: zipSignature) ? alfredCollection(file) : draggedReplacements(file)
    }

    // MARK: Alfred

    private struct AlfredFile: Decodable {
        let alfredsnippet: AlfredSnippet
    }

    private struct AlfredSnippet: Decodable {
        let snippet: String
        let name: String?
        let keyword: String?
    }

    /// What a collection puts around each of its keywords.
    private struct AlfredAffixes: Decodable {
        var snippetkeywordprefix: String?
        var snippetkeywordsuffix: String?
    }

    /// An .alfredsnippets file: a zip archive of one JSON file per snippet, with the keywords' affixes in info.plist.
    private static func alfredCollection(_ file: Data) -> [ImportedSnippet]? {
        guard let archive = ZipArchive(file), archive.entries.allSatisfy({ staysInside($0.name) }),
              let files = archive.contents(where: { $0.hasSuffix(".json") || $0 == "info.plist" })
        else { return nil }
        let affixes = files.first { $0.name == "info.plist" }.flatMap { try? PropertyListDecoder().decode(AlfredAffixes.self, from: $0.data) }
        let snippets = files.compactMap { try? JSONDecoder().decode(AlfredFile.self, from: $0.data).alfredsnippet }
        guard !snippets.isEmpty else { return nil }
        return snippets.map { snippet in
            let keyword = snippet.keyword ?? ""
            return ImportedSnippet(
                name: snippet.name ?? "",
                // A snippet without a keyword is not one the affixes alone should expand.
                keyword: keyword.isEmpty ? "" : (affixes?.snippetkeywordprefix ?? "") + keyword + (affixes?.snippetkeywordsuffix ?? ""),
                text: floeText(snippet.snippet)
            )
        }
    }

    /// Alfred never writes a name that leaves the folder, so an archive with one is not its.
    private static func staysInside(_ name: String) -> Bool {
        !name.hasPrefix("/") && !name.split(separator: "/").contains("..")
    }

    /// Alfred's placeholders that Floe has under another name: {random:UUID}, and {clipboard:1} for an earlier copy.
    /// The rest either mean the same in both or stay as they are written.
    private static func floeText(_ text: String) -> String {
        text.replacing("{random:UUID}", with: "{uuid}")
            .replacing(#/\{clipboard:([0-9]+)\}/#) { "{clipboard offset=\($0.output.1)}" }
    }

    // MARK: Text replacements

    /// The replacements macOS keeps in the defaults, without those switched off.
    static func replacements(in items: [[String: Any]]) -> [ImportedSnippet] {
        items.filter { ($0["on"] as? NSNumber)?.boolValue ?? true }.compactMap { replacement(shortcut: $0["replace"], phrase: $0["with"]) }
    }

    private static func draggedReplacements(_ file: Data) -> [ImportedSnippet]? {
        guard file.count <= plistLimit, let rows = try? PropertyListSerialization.propertyList(from: file, format: nil) as? [[String: Any]] else { return nil }
        let found = rows.compactMap { replacement(shortcut: $0["shortcut"], phrase: $0["phrase"]) }
        return found.isEmpty ? nil : found
    }

    /// Named after its shortcut, which is how the user knows it.
    private static func replacement(shortcut: Any?, phrase: Any?) -> ImportedSnippet? {
        guard let shortcut = shortcut as? String, let phrase = phrase as? String else { return nil }
        return ImportedSnippet(name: shortcut, keyword: shortcut, text: phrase)
    }
}
