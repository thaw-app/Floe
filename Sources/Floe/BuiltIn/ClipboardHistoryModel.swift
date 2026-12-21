//
//  ClipboardHistoryModel.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The clipboard history in the panel: its query and selection, and pasting, copying, previewing, pinning
/// and deleting an entry. The copies themselves are `ClipboardHistoryStore`'s.
final class ClipboardHistoryModel: ObservableObject {
    @Published var query = "" {
        didSet {
            selection = 0
            isBrowsing = false
        }
    }

    @Published var selection = 0 {
        didSet { selectedID = selectedEntry?.id }
    }

    /// The kind of copy the list is narrowed to. Nil lists every kind.
    @Published var kind: ClipboardEntry.Kind? {
        didSet {
            selection = 0
            isBrowsing = false
        }
    }

    /// The copy selected last.
    private var selectedID: UUID?
    /// Whether the arrows moved the selection since the query last changed: Space then previews instead of typing.
    private var isBrowsing = false
    var host = ModeHost()
    /// Shows files in Quick Look; a test stands in for the system's panel.
    var quickLook: ([URL]) -> Void = { QuickLookPresenter.shared.show($0) }
    /// Writes the whole entry to the pasteboard.
    var writeEntry: (ClipboardEntry) -> Bool = { ClipboardHistoryStore.writeToPasteboard($0) }
    var writePlain: (ClipboardEntry) -> Bool = { ClipboardHistoryStore.writeToPasteboard($0, plain: true) }
    /// Pastes into the app in front once Floe is out of the way. False when Accessibility does not allow the keys.
    var pressPaste: () -> Bool = {
        guard KeySimulation.canPress else { return false }
        KeySimulation.pasteWhenClear()
        return true
    }

    /// Keeps a snippet, unless its text is one already. The launcher hands it the user's snippets.
    var saveSnippet: (Snippet) -> Bool = { _ in false }

    /// Puts text on the clipboard; a test keeps the user's own.
    var copyString: (String) -> Void = { NSPasteboard.general.copy($0) }
    private let usage: UsageStore
    /// Asked for on first use: the user's own store starts with the first thing that reads it.
    private let store: () -> ClipboardHistoryStore

    init(usage: UsageStore, store: @escaping () -> ClipboardHistoryStore) {
        self.usage = usage
        self.store = store
    }

    /// The history this view shows.
    var history: ClipboardHistoryStore {
        store()
    }

    /// The copies' search text, made once per change of the history.
    private let searchText = ClipboardSearchText()

    /// The last answer, kept while the query, the kind and the copies stay the same: the view asks several times a pass.
    private var matched: (query: String, kind: ClipboardEntry.Kind?, entries: [ClipboardEntry], matching: [ClipboardEntry])?

    /// History entries of the kind chosen that match the query, pins first, then newest first.
    func filteredEntries() -> [ClipboardEntry] {
        let entries = store().entries
        // Unchanged copies share their storage with the kept ones, so this comparison costs nothing.
        if let matched, matched.query == query, matched.kind == kind, matched.entries == entries {
            return matched.matching
        }
        let found = ClipboardSearchScope.matching(entries, query: query, searchText: searchText)
        let matching = kind.map { kind in found.filter { $0.kind == kind } } ?? found
        matched = (query, kind, entries, matching)
        return matching
    }

    var selectedEntry: ClipboardEntry? {
        let entries = filteredEntries()
        return entries.indices.contains(selection) ? entries[selection] : nil
    }

    /// After the list changes under it, the selection stays on the same copy, or in its place when that one is gone.
    func entriesChanged() {
        let entries = filteredEntries()
        if let selectedID, let index = entries.firstIndex(where: { $0.id == selectedID }) {
            if index != selection {
                selection = index
            }
        } else {
            selection = max(0, min(selection, entries.count - 1))
        }
    }

    /// Copies the entry, then pastes with Command-V when Accessibility allows it. A plain paste leaves the
    /// formatting behind.
    func paste(_ entry: ClipboardEntry, plain: Bool = false) {
        usage.recordUse(of: RootItem.clipboardHistory.id)
        guard plain ? writePlain(entry) : writeEntry(entry) else { return }
        host.dismiss()
        if !pressPaste() {
            host.showHUD(String(localized: "Copied. Press ⌘V to paste.", bundle: .floe))
        }
    }

    func copy(_ entry: ClipboardEntry, dismissPanel: Bool = true) {
        guard writeEntry(entry) else { return }
        if dismissPanel {
            host.dismiss()
        }
        host.showHUD(String(localized: "Copied", bundle: .floe, comment: "Said after something was copied."))
    }

    func delete(_ entry: ClipboardEntry) {
        store().delete(entry)
        selection = max(0, min(selection, filteredEntries().count - 1))
    }

    func togglePin(_ entry: ClipboardEntry) {
        store().togglePin(entry)
    }

    /// Shows the copy's files in Quick Look. False for a copy with none left to show.
    @discardableResult
    func preview(_ entry: ClipboardEntry) -> Bool {
        let files = entry.quickLookFiles()
        guard !files.isEmpty else { return false }
        quickLook(files)
        return true
    }

    func saveAsSnippet(_ entry: ClipboardEntry) {
        guard let snippet = entry.asSnippet else { return }
        host.showHUD(saveSnippet(snippet)
            ? String(localized: "Saved as a snippet", bundle: .floe, comment: "Shown after a copied text was kept as a snippet.")
            : String(localized: "This text is already a snippet", bundle: .floe, comment: "Shown when a copied text was not saved as a snippet because a snippet with the same text exists."))
    }

    /// Copies the text read from an image.
    func copyText(of entry: ClipboardEntry) {
        guard let text = entry.recognizedText, !text.isEmpty else { return }
        copyString(text)
        host.showHUD(String(localized: "Copied the text", bundle: .floe, comment: "Shown after text on the screen was read."))
    }

    /// The panel's keys while the history is on screen. Returns true when the key was consumed.
    func handleKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, textInput: NSTextInputClient? = nil) -> Bool {
        if flags == .command, let taken = handleCommandLetter(Shortcuts.pressed(event), textInput: textInput) {
            return taken
        }
        if let delta = host.panelKeys().navigationDelta(for: event) {
            arrowsMoved(by: delta)
            return true
        }
        if let taken = handlePreviewKey(event.keyCode, flags) {
            return taken
        }
        switch event.keyCode {
        case 36, 76:
            if let entry = selectedEntry {
                paste(entry, plain: flags == .shift)
            }
        case 51 where flags == .shift:
            // Consume repeats so holding Shift-Delete changes neither the next entry nor the search text.
            if !event.isARepeat, let entry = selectedEntry {
                delete(entry)
            }
        case 53:
            if query.isEmpty {
                host.close()
            } else {
                query = ""
            }
        default: return false
        }
        return true
    }

    /// Command with C copies the selected copy, with P goes to the next kind and with S saves a text as a snippet.
    private func handleCommandLetter(_ letter: String?, textInput: NSTextInputClient?) -> Bool? {
        switch letter {
        case "c":
            return copySelection(textInput: textInput)
        case "p":
            kind = ClipboardEntry.Kind.next(after: kind)
            Spoken.row(Self.title(of: kind))
            return true
        case "s":
            selectedEntry.map(saveAsSnippet)
            return true
        default:
            return nil
        }
    }

    private func copySelection(textInput: NSTextInputClient?) -> Bool {
        // Leave Copy to the focused text view when it has a selection of its own.
        guard (textInput?.selectedRange().length ?? 0) == 0, let entry = selectedEntry else { return false }
        copy(entry)
        return true
    }

    /// Space once the arrows moved, and ⌘Y. Nil for any other key. A copy with no file to show leaves Space to the
    /// search field, and ⌘Y is taken all the same.
    private func handlePreviewKey(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> Bool? {
        switch code {
        case 49 where flags.isEmpty && isBrowsing:
            return selectedEntry.map(preview) ?? false
        case 16 where flags == .command:
            if let entry = selectedEntry {
                preview(entry)
            }
            return true
        default:
            return nil
        }
    }
}

extension ClipboardHistoryModel {
    /// What the filter calls a kind of copy, and every kind together.
    static func title(of kind: ClipboardEntry.Kind?) -> String {
        switch kind {
        case nil: String(localized: "All Types", bundle: .floe, comment: "The choice in the clipboard history's filter that lists copies of every kind.")
        case .text: String(localized: "Text", bundle: .floe, comment: "A kind of copied thing.")
        case .link: String(localized: "Links", bundle: .floe, comment: "Copied web addresses, as a choice in the clipboard history's filter.")
        case .image: String(localized: "Images", bundle: .floe, comment: "Copied pictures, as a choice in the clipboard history's filter.")
        case .file: String(localized: "Files", bundle: .floe, comment: "Copied files, as a choice in the clipboard history's filter.")
        }
    }

    /// The filter's choices as a dropdown lists them. A choice's value is the kind's raw value, empty for every kind.
    static var kindEntries: [DropdownMenu.Entry] {
        ([nil] + ClipboardEntry.Kind.allCases).map { .item(title: title(of: $0), value: $0?.rawValue ?? "") }
    }

    /// The entry the arrows reach is said. At the end of the list they move nothing, and nothing is said.
    private func arrowsMoved(by delta: Int) {
        let before = selection
        selection = max(0, min(selection + delta, filteredEntries().count - 1))
        isBrowsing = true
        if selection != before {
            Spoken.row(selectedEntry?.shownTitle)
        }
    }
}

extension ClipboardEntry {
    static var saveAsSnippetTitle: String {
        String(localized: "Save as Snippet", bundle: .floe, comment: "An action on a copied text: keeps it as a snippet.")
    }

    /// The copy as a snippet, named after its first line and with no keyword yet. Nil for a copy that is no text.
    var asSnippet: Snippet? {
        guard kind == .text || kind == .link, let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let name = Snippet(name: "", keyword: "", text: text).firstLine.trimmingCharacters(in: .whitespaces)
        return Snippet(name: name.prefix(40).trimmingCharacters(in: .whitespaces), keyword: "", text: text)
    }
}

extension ClipboardEntry.Kind {
    var name: String {
        switch self {
        case .text: String(localized: "Text", bundle: .floe, comment: "A kind of copied thing.")
        case .link: String(localized: "Link", bundle: .floe, comment: "A kind of copied thing.")
        case .image: String(localized: "Image", bundle: .floe, comment: "A copied picture.")
        case .file: String(localized: "File", bundle: .floe, comment: "A kind of copied thing.")
        }
    }
}
