//
//  NoteDeskModel+Search.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// The search of the notes' text for what is typed. It waits for typing to rest, asks the store once, and drops
/// the search before it, so an answer is always for the words on screen.
final class NoteTextSearch {
    /// How long typing rests before the store is asked: Apple Notes answers with a script each time.
    var delay = Duration.milliseconds(150)
    /// The search that is out. A test waits on it.
    private(set) var task: Task<Void, Never>?
    /// What was found while a note was being written, shown once the writing ends.
    var held: Set<String>?
    private let store: any FloatingNoteStore
    private let found: (Set<String>) -> Void

    init(store: any FloatingNoteStore, found: @escaping (Set<String>) -> Void) {
        self.store = store
        self.found = found
    }

    /// Looks for the words of a search in the text of these notes. No words or no notes find nothing, at once.
    func look(for query: String, in notes: [FloatingNote]) {
        task?.cancel()
        let words = NoteDesk.words(in: query)
        guard !words.isEmpty, !notes.isEmpty else {
            task = nil
            found([])
            return
        }
        task = Task { [store, delay, found] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let ids = await store.notes(holding: words, among: notes)
            guard !Task.isCancelled else { return }
            found(ids)
        }
    }

    func cancel() {
        task?.cancel()
    }
}

// MARK: What the list shows

extension NoteDeskModel {
    /// The notes named like the search, then the ones that only hold its words, in the order they are listed.
    var filtered: [FloatingNote] {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return notes }
        let named = notes.ranked { Fuzzy.score(name, $0.name) }
        guard !foundInText.isEmpty else { return named }
        let shown = Set(named.map(\.id))
        return named + notes.filter { foundInText.contains($0.id) && !shown.contains($0.id) }
    }

    var selected: FloatingNote? {
        let shown = filtered
        return shown.indices.contains(selection) ? shown[selection] : nil
    }

    func index(of id: String) -> Int? {
        filtered.firstIndex { $0.id == id }
    }

    /// Shows what a search of the text found. The note on screen stays selected while it is still listed, and
    /// nothing moves under a note that is being written.
    func take(_ found: Set<String>) {
        guard !isEditing else {
            textSearch.held = found
            return
        }
        textSearch.held = nil
        guard found != foundInText else { return }
        let shown = selected?.id
        foundInText = found
        if let index = shown.flatMap(index(of:)) {
            if index != selection {
                select(index)
            }
        } else if shown != nil || !filtered.isEmpty {
            select(0)
        }
    }

    func takeHeld() {
        if !isEditing, let held = textSearch.held {
            take(held)
        }
    }
}
