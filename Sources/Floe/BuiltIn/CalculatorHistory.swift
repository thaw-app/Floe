//
//  CalculatorHistory.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// A calculation whose answer the user copied or pasted.
nonisolated struct PastCalculation: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var expression: String
    var result: String
    var date: Date

    /// The row the history lists it as. Return copies the answer.
    var row: AnswerRow {
        let ago = date.formatted(.relative(presentation: .named))
        var row = AnswerRow(id: "calculation:" + id.uuidString, text: result, subtitle: ago, kind: String(localized: "Calculator", bundle: .floe), symbol: "equal.square")
        row.title = Calculator.equation(expression, result)
        row.calculation = self
        return row
    }
}

/// The calculations whose answers were taken, newest first. The file is read each time, as Settings forgets them
/// from another process, and one a month old is left out from then on.
final nonisolated class CalculatorHistory: Sendable {
    static let shared = CalculatorHistory()
    static let limit = 200

    private let file: URL
    private let now: @Sendable () -> Date

    init(file: URL = Paths.support.appendingPathComponent("Calculations.json"), now: @escaping @Sendable () -> Date = { Date() }) {
        self.file = file
        self.now = now
    }

    var all: [PastCalculation] {
        let oldest = Calendar.current.date(byAdding: .month, value: -1, to: now()) ?? .distantPast
        let kept = JSONFile.read([PastCalculation].self, from: file) ?? []
        let recent = kept.filter { $0.date >= oldest }
        // One that ran out leaves the file when it is read, and does not wait for the next one kept.
        if recent.isEmpty, !kept.isEmpty {
            forget()
        } else if recent.count < kept.count {
            write(recent)
        }
        return recent
    }

    /// Asked again, a calculation moves to the top and is not listed twice. While searches are not remembered none
    /// is kept, and what an imported file's switch left behind goes.
    func add(_ expression: String, result: String, remembering: Bool = true) {
        guard remembering else { return forget() }
        guard !expression.isEmpty, !result.isEmpty else { return }
        let taken = PastCalculation(expression: expression, result: result, date: now())
        write(Array(([taken] + all.filter { $0.expression != expression }).prefix(Self.limit)))
    }

    func remove(_ id: UUID) {
        write(all.filter { $0.id != id })
    }

    func forget() {
        try? FileManager.default.removeItem(at: file)
    }

    /// What was calculated may be private: the file is the user's alone and stays out of backups, where forgetting
    /// it would not reach.
    private func write(_ calculations: [PastCalculation]) {
        guard JSONFile.write(calculations, to: file) else { return }
        PrivateStorage.restrict(file, to: 0o600)
        PrivateStorage.excludeFromBackups(file)
    }
}

/// "calc" and a space lists the calculations whose answers were taken, and with some text the ones that have it.
struct CalculatorHistoryScope: SearchScope {
    nonisolated static let word = "calc"

    let keyword = Self.word
    let title = String(localized: "Calculator History", bundle: .floe, comment: "The title over the list of past calculations.")
    let emptyTitle = String(localized: "No calculations yet", bundle: .floe, comment: "Shown when the list of past calculations is empty.")
    var calculations: @Sendable () -> [PastCalculation] = { CalculatorHistory.shared.all }
    /// Off, the list is empty, also where an imported file switched it off and nothing was forgotten yet.
    var remembers: () -> Bool = { AppSettings.shared.remembersSearches }

    /// The word alone still finds the Calculator app.
    func text(in context: SearchContext) -> String? {
        context.text(afterOrWithSpace: keyword)
    }

    func results(for text: String, context _: SearchContext) -> [RootItem] {
        guard remembers() else { return [] }
        let words = TypedWords(text)
        return calculations()
            .filter { words.areAll(in: "\($0.expression) \($0.result)") }
            .prefix(ReceiptsSearchScope.limit).map { .answer($0.row) }
    }
}
