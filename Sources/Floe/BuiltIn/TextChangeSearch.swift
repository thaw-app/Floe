//
//  TextChangeSearch.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The changed text for the query on screen. A short text is changed at once, so Return never copies the answer to an
/// earlier key; a long one is changed off the main thread, and its row joins the list when it is ready.
final class TextChangeSearch: LateAnswer {
    typealias Change = @concurrent @Sendable (TextChange, String) async -> AnswerRow?

    /// The longest text changed while the row waits, in UTF-8 bytes: too short for anyone to notice.
    static let changedAtOnce = 10000

    private struct Request: Equatable {
        var change: TextChange
        var text: String
    }

    /// What the word alone works on. Read only when the query is one of the words that change a text.
    private let clipboard: () -> String?
    private let change: Change
    /// The long text whose row is wanted or known. Nil when there is none.
    private var wanted: Request?
    private var row: AnswerRow?
    private(set) var task: Task<Void, Never>?

    init(clipboard: @escaping () -> String? = { NSPasteboard.general.string(forType: .string) }, change: @escaping Change = { $0.row(for: $1) }) {
        self.clipboard = clipboard
        self.change = change
    }

    deinit {
        task?.cancel()
    }

    var showsProgress: Bool {
        task != nil
    }

    func start(_ context: SearchContext, onChange: @escaping () -> Void) {
        guard let request = request(in: context) else {
            cancel()
            return
        }
        guard request != wanted else { return }
        cancel()
        guard request.text.utf8.count > Self.changedAtOnce else {
            row = request.change.row(for: request.text)
            return
        }
        wanted = request
        task = Task { [weak self, change] in
            let row = await change(request.change, request.text)
            guard !Task.isCancelled, let self else { return }
            self.row = row
            task = nil
            onChange()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        wanted = nil
        row = nil
    }

    func answer(into context: inout SearchContext) {
        context.changedText = row
    }

    func settled() async {
        await task?.value
    }

    private func request(in context: SearchContext) -> Request? {
        // The query may be a long text, so only its start is read for the word.
        let word = context.trimmed.prefix(TextChange.longestWord + 1).prefix { !$0.isWhitespace }
        guard let change = TextChange(rawValue: word.lowercased()), let typed = context.text(afterOrAlone: change.rawValue) else { return nil }
        return (typed.isEmpty ? clipboard() : typed).map { Request(change: change, text: $0) }
    }
}

/// `base64 hello` and `sortlines`: each leads with the changed text.
struct TextChangeSearchProvider: LateSearchProvider {
    func contribution(for context: SearchContext) -> SearchContribution {
        SearchContribution(pinned: context.changedText.map { [RootResult(item: .answer($0), section: nil)] } ?? [])
    }
}
