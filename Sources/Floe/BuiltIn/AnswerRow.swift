//
//  AnswerRow.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Something Floe worked out from what was typed: a time elsewhere, a new identifier, a text changed. Return copies it.
nonisolated struct AnswerRow: Hashable, Sendable {
    /// Never holds the answer, so nothing that stores a row's id stores it.
    var id: String
    /// The answer on one line, as the row shows it.
    var title: String
    var subtitle: String?
    /// Beside the title: what kind of answer this is.
    var kind: String
    var symbol: String
    /// What Return copies. Empty when the row only says something.
    var text: String
    /// A password: clipboard managers are asked not to keep it.
    var isSecret = false
    /// Where Return goes when the row has nothing to copy, such as the settings that would make an answer possible.
    var link: URL?
    /// What Return's button says when the row has a link.
    var linkTitle: String?
    /// The calculation a row of the calculator's history stands for. It gives the row the calculator's actions.
    var calculation: PastCalculation?

    /// The row draws one line, so a long text is not made into a title whole.
    private static let longestTitle = 1000

    init(id: String, text: String, subtitle: String? = nil, kind: String, symbol: String, isSecret: Bool = false) {
        self.id = "answer:" + id
        self.text = text
        title = text.drop(while: \.isWhitespace).prefix(Self.longestTitle).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.subtitle = subtitle
        self.kind = kind
        self.symbol = symbol
        self.isSecret = isSecret
    }

    /// Something to say in place of an answer. It has no text, so Return copies nothing.
    init(id: String, message: String, subtitle: String, kind: String, symbol: String) {
        self.init(id: id, text: "", subtitle: subtitle, kind: kind, symbol: symbol)
        title = message
    }
}

/// `time in tokyo` and `uuid`: each leads with its answer.
struct AnswerRowSearchProvider: SearchProvider {
    var facts = SystemFacts.Readers()

    func contribution(for context: SearchContext) -> SearchContribution {
        // Under the ranked rows: "disk" still opens Disk Utility with Return.
        let found = SystemFacts.rows(for: context.trimmed, readers: facts)
        if !found.isEmpty {
            return SearchContribution(appended: found.map { RootResult(item: .answer($0), section: nil) })
        }
        guard let row = row(for: context) else { return SearchContribution() }
        return SearchContribution(pinned: [RootResult(item: .answer(row), section: nil)])
    }

    private func row(for context: SearchContext) -> AnswerRow? {
        if let place = context.text(after: WorldTime.keyword) {
            return WorldTime.row(for: place)
        }
        if let row = WorldTime.rowWithoutKeyword(for: context.trimmed) {
            return row
        }
        return Generators.row(for: context.trimmed)
    }
}
