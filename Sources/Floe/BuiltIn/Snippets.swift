//
//  Snippets.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// Text saved under a name and a keyword: pasted from the root search, or typed as its keyword anywhere.
struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var keyword: String
    var text: String

    /// A copy to edit as a new snippet: named as one, and with no keyword, since two cannot share one.
    func duplicate() -> Snippet {
        Snippet(name: String(localized: "\(name) copy", bundle: .floe, comment: "The name of a duplicated snippet or quicklink. The placeholder is the name of the original."), keyword: "", text: text)
    }

    var firstLine: String {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    }

    /// The text with its placeholders filled in. A {cursor} is not one of them: expansion(of:) places it.
    static func expand(_ text: String, clipboard: String, now: Date = Date(), uuid: UUID = UUID(), lookups: PlaceholderLookups = PlaceholderLookups()) -> String {
        let values = PlaceholderValues(clipboard: clipboard, now: now, uuid: uuid, lookups: lookups)
        return TextPlaceholder.filled(text) { placeholder, _ in values.value(of: placeholder) }
    }

    /// The text ready to paste, and how many characters the cursor goes back once it is pasted.
    struct Expansion: Equatable {
        var text: String
        var cursorBack = 0
    }

    /// The text with its placeholders filled in, and the cursor put where the first {cursor} was. Any other {cursor}
    /// is dropped. The text is split before it is filled in, so a {cursor} in the clipboard is pasted as it is.
    static func expansion(
        of text: String,
        clipboard: String,
        now: Date = Date(),
        uuid: UUID = UUID(),
        lookups: PlaceholderLookups = PlaceholderLookups()
    ) -> Expansion {
        guard let mark = TextPlaceholder.matches(in: text).first(where: \.placeholder.isCursor)?.range else {
            return Expansion(text: expand(text, clipboard: clipboard, now: now, uuid: uuid, lookups: lookups))
        }
        let before = expand(String(text[..<mark.lowerBound]), clipboard: clipboard, now: now, uuid: uuid, lookups: lookups)
        let rest = TextPlaceholder.filled(String(text[mark.upperBound...])) { placeholder, _ in placeholder.isCursor ? "" : nil }
        let after = expand(rest, clipboard: clipboard, now: now, uuid: uuid, lookups: lookups)
        return Expansion(text: before + after, cursorBack: after.count)
    }

    /// Nil when a keyword can be used, otherwise why it can't.
    static func keywordProblem(_ keyword: String, id: UUID, among snippets: [Snippet]) -> String? {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 2 {
            return String(localized: "Keywords need at least 2 characters.", bundle: .floe)
        }
        if trimmed.contains(where: \.isWhitespace) {
            return String(localized: "Keywords can't contain spaces.", bundle: .floe)
        }
        if snippets.contains(where: { $0.id != id && $0.keyword == trimmed }) {
            return String(localized: "Another snippet uses that keyword.", bundle: .floe)
        }
        return nil
    }

    /// The snippet whose keyword the typed text ends with; the longest keyword wins.
    static func match(typed: String, in snippets: [Snippet]) -> Snippet? {
        snippets.filter { !$0.keyword.isEmpty && typed.hasSuffix($0.keyword) }.max { $0.keyword.count < $1.keyword.count }
    }

    /// Whether any key typed could expand a snippet. While none could, the keys of other apps are not listened to.
    static func canExpand(_ snippets: [Snippet], enabled: Bool) -> Bool {
        enabled && snippets.contains { !$0.keyword.isEmpty }
    }
}

/// Snippets and whether typed keywords expand, kept in Floe's support folder.
final class SnippetStore: ObservableObject {
    static let shared = SnippetStore()

    @Published var snippets: [Snippet] = [] {
        didSet { save() }
    }

    @Published var expansionEnabled = true {
        didSet { save() }
    }

    private struct Saved: Codable {
        var snippets: [Snippet]
        var expansionEnabled: Bool
    }

    let file: URL
    private var isLoading = false
    /// Called after each save. The process link sets it, to tell the other process.
    var onSaved: (() -> Void)?
    /// The texts copied before the text given, by how many copies before, as the history is when they are asked for.
    /// Floe's own process sets it, since it keeps the history.
    var earlierCopies: (_ clipboard: String) -> (_ offset: Int) -> String? = { _ in { _ in nil } }

    init(file: URL = Paths.support.appendingPathComponent("snippets.json")) {
        self.file = file
        reload()
    }

    /// Reads the file again, after another process saved it. Nothing is written back.
    func reload() {
        isLoading = true
        if let saved = JSONFile.read(Saved.self, from: file) {
            snippets = saved.snippets
            expansionEnabled = saved.expansionEnabled
        }
        isLoading = false
    }

    /// The snippet ready to paste, whether its keyword was typed or it was picked in the launcher.
    func expanded(_ snippet: Snippet, from pasteboard: NSPasteboard = .general) -> Snippet.Expansion {
        let clipboard = pasteboard.string(forType: .string) ?? ""
        return Snippet.expansion(of: snippet.text, clipboard: clipboard, lookups: lookups(clipboard: clipboard))
    }

    /// What placeholders look up here, with the text on the clipboard now, which earlier copies are counted from.
    /// The earlier copies are those of now as well, so a copy made before a placeholder is filled in is not one.
    func lookups(clipboard: String) -> PlaceholderLookups {
        PlaceholderLookups(
            earlierCopy: earlierCopies(clipboard),
            snippet: { [snippets] name in snippets.first { $0.name == name }?.text }
        )
    }

    func upsert(_ snippet: Snippet) {
        if let index = snippets.firstIndex(where: { $0.id == snippet.id }) {
            snippets[index] = snippet
        } else {
            snippets.append(snippet)
        }
    }

    /// Keeps a snippet unless its text is one already. False when it was.
    func keep(_ snippet: Snippet) -> Bool {
        guard !snippets.contains(where: { $0.text == snippet.text }) else { return false }
        upsert(snippet)
        return true
    }

    func remove(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
    }

    private func save() {
        guard !isLoading, JSONFile.write(Saved(snippets: snippets, expansionEnabled: expansionEnabled), to: file) else { return }
        onSaved?()
    }
}
