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

    /// The copy selected last.
    private var selectedID: UUID?
    /// Whether the arrows moved the selection since the query last changed: Space then previews instead of typing.
    private var isBrowsing = false
    var host = ModeHost()
    /// Shows files in Quick Look; a test stands in for the system's panel.
    var quickLook: ([URL]) -> Void = { QuickLookPresenter.shared.show($0) }
    /// Writes the whole entry to the pasteboard.
    var writeEntry: (ClipboardEntry) -> Bool = { ClipboardHistoryStore.writeToPasteboard($0) }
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

    /// The last answer, kept while the query and the copies stay the same: the view asks several times a pass.
    private var matched: (query: String, entries: [ClipboardEntry], matching: [ClipboardEntry])?

    /// History entries matching the query, pins first, then newest first.
    func filteredEntries() -> [ClipboardEntry] {
        let entries = store().entries
        // Unchanged copies share their storage with the kept ones, so this comparison costs nothing.
        if let matched, matched.query == query, matched.entries == entries {
            return matched.matching
        }
        let matching = ClipboardSearchScope.matching(entries, query: query, searchText: searchText)
        matched = (query, entries, matching)
        return matching
    }

    var selectedEntry: ClipboardEntry? {
        let entries = filteredEntries()
        return entries.indices.contains(selection) ? entries[selection] : nil
    }

    var hasDeleteShortcut: Bool { query.isEmpty }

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

    /// Copies the entry, then pastes with Command-V when Accessibility allows it.
    func paste(_ entry: ClipboardEntry) {
        usage.recordUse(of: RootItem.clipboardHistory.id)
        guard ClipboardHistoryStore.writeToPasteboard(entry) else { return }
        host.dismiss()
        if KeySimulation.canPress {
            KeySimulation.pasteWhenClear()
        } else {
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

    /// Copies the text read from an image.
    func copyText(of entry: ClipboardEntry) {
        guard let text = entry.recognizedText, !text.isEmpty else { return }
        copyString(text)
        host.showHUD(String(localized: "Copied the text", bundle: .floe, comment: "Shown after text on the screen was read."))
    }

    /// The panel's keys while the history is on screen. Returns true when the key was consumed.
    func handleKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, textInput: NSTextInputClient? = nil) -> Bool {
        if flags == .command, Shortcuts.pressed(event) == "c" {
            return copySelection(textInput: textInput)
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
                paste(entry)
            }
        // A held Backspace can erase the last character and keep repeating after the query is empty.
        case 51 where hasDeleteShortcut && flags.isEmpty && !event.isARepeat && textInput?.hasMarkedText() != true:
            if let entry = selectedEntry {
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
