//
//  PasteSequence.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// Which copy Paste Sequentially pastes next: the newest one, then the next older each time. It starts over from the
/// newest once a minute went by without a paste, or once something else is the newest copy.
nonisolated struct PasteSequence {
    enum Step: Equatable {
        case paste(ClipboardEntry)
        /// Every copy was pasted.
        case finished
        /// The history holds nothing.
        case empty
    }

    /// How long after a paste the next one still goes on from it.
    static let timeout: TimeInterval = 60

    /// A copy as it was. One copied again keeps its identifier and gets a new date.
    private struct Mark: Equatable {
        let id: UUID
        let date: Date

        init(_ entry: ClipboardEntry) {
            id = entry.id
            date = entry.date
        }
    }

    private struct Progress {
        let newest: Mark
        var pasted: Mark
        var pastedAt: Date
    }

    private var progress: Progress?

    /// The next step through the entries, which are newest first.
    mutating func next(in entries: [ClipboardEntry], at now: Date) -> Step {
        guard let newest = entries.first else {
            progress = nil
            return .empty
        }
        guard let progress, progress.newest == Mark(newest), (0 ... Self.timeout).contains(now.timeIntervalSince(progress.pastedAt)) else {
            progress = Progress(newest: Mark(newest), pasted: Mark(newest), pastedAt: now)
            return .paste(newest)
        }
        // At the end the time of the last paste stays, so running it again and again does not keep it from starting over.
        guard let entry = Self.entry(after: progress.pasted, in: entries) else { return .finished }
        self.progress?.pasted = Mark(entry)
        self.progress?.pastedAt = now
        return .paste(entry)
    }

    /// The entry under the one pasted last, or under where that one was when it has been deleted since.
    private static func entry(after pasted: Mark, in entries: [ClipboardEntry]) -> ClipboardEntry? {
        if let index = entries.firstIndex(where: { $0.id == pasted.id }) {
            return entries.dropFirst(index + 1).first
        }
        return entries.first { $0.date < pasted.date }
    }
}

/// Paste Sequentially: pastes the next copy of the sequence into the app in front.
final class SequentialPaste {
    struct Environment {
        /// Whether Floe keeps the clipboard history now.
        var keepsHistory: () -> Bool = { false }
        /// The copies, newest first, with one made just now among them. Returns once that one is in the list.
        var entries: @MainActor () async -> [ClipboardEntry] = { [] }
        /// Puts an entry on the pasteboard without moving it in the history.
        var write: (ClipboardEntry) -> Bool = { _ in false }
        var showHUD: (String) -> Void = { _ in
            // Set by LauncherFeatures.
        }

        var canPress: () -> Bool = { KeySimulation.canPress }
        /// Returns once the app in front had time to read the pasteboard.
        var pressPaste: @MainActor () async -> Void = {
            await KeySimulation.waitUntilClear()
            KeySimulation.paste()
            try? await Task.sleep(for: SequentialPaste.readingTime)
        }

        var now: () -> Date = { Date() }
    }

    /// How long an app gets to read the pasteboard before the next copy may take its place.
    private static let readingTime = Duration.milliseconds(100)

    var environment = Environment()
    private var sequence = PasteSequence()
    /// The last paste asked for. The next waits for it, so two quick ones do not paste the same copy twice.
    private(set) var pasting: Task<Void, Never>?

    func run() {
        let earlier = pasting
        pasting = Task {
            await earlier?.value
            await pasteNext()
        }
    }

    private func pasteNext() async {
        guard environment.keepsHistory() else {
            environment.showHUD(String(localized: "Choose Floe for Clipboard in Settings › Applications to paste sequentially", bundle: .floe, comment: "Shown when Paste Sequentially runs while Floe does not keep the clipboard history. Clipboard is a setting's name, and Settings › Applications is where it is."))
            return
        }
        let entries = await environment.entries()
        while true {
            switch sequence.next(in: entries, at: environment.now()) {
            case .empty:
                environment.showHUD(String(localized: "Nothing copied yet", bundle: .floe))
                return
            case .finished:
                environment.showHUD(String(localized: "No older copies to paste", bundle: .floe, comment: "Shown when Paste Sequentially has pasted every copy in the clipboard history."))
                return
            case let .paste(entry):
                // A copy that cannot be put back, such as an image whose file is gone, is passed over.
                guard environment.write(entry) else {
                    Log.app.notice("Paste Sequentially passed over a copy that could not be put on the clipboard (\(entry.kind))")
                    continue
                }
                await press()
                return
            }
        }
    }

    private func press() async {
        guard environment.canPress() else {
            environment.showHUD(String(localized: "Copied. Press ⌘V to paste.", bundle: .floe))
            return
        }
        await environment.pressPaste()
    }
}
