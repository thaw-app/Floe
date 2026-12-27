//
//  FoundRows.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// Rows the search worked out from what was typed: keywords, dictionary definitions, answers, bookmarks and
/// the calculator's result.
final class FoundRows {
    var host = RowHost()
    /// Puts text into the search field, ready for the rest to be typed after it.
    var typeQuery: (String) -> Void = { _ in
        // Set by LauncherFeatures.
    }

    var showOutput: (_ title: String, _ text: String) -> Void = { _, _ in
        // Set by LauncherFeatures.
    }

    /// Where Return copies to. Tests replace it, so they leave the clipboard alone.
    var pasteboard = NSPasteboard.general
    /// Whether Command-V may be pressed for the user, and pressing it. Tests replace both, so they press nothing.
    var canPaste: () -> Bool = { KeySimulation.canPress }
    var pressPaste: () -> Void = { KeySimulation.pasteWhenClear() }
    /// Keeps a calculation whose answer was taken.
    var remember: (_ expression: String, _ result: String) -> Void = { _, _ in
        // Set by LauncherFeatures.
    }

    /// Forgets a calculation that was kept, or with nil all of them.
    var forget: (PastCalculation?) -> Void = { _ in
        // Set by LauncherFeatures.
    }

    /// Opens a bookmark in the browser profile it is saved in. False when its browser is not installed.
    var openInProfile: (URL, BrowserProfile) -> Bool = { _, _ in false }

    private func open(_ bookmark: WebBookmark) {
        if let profile = bookmark.profile, openInProfile(bookmark.url, profile) {
            return
        }
        host.reach(bookmark.url)
    }

    /// Return on an answer: a link opens, anything else goes to the clipboard, a password marked so that
    /// clipboard managers leave it alone.
    private func open(_ answer: AnswerRow) {
        if let link = answer.link {
            host.reach(link)
            return
        }
        guard !answer.text.isEmpty else {
            host.showHUD(answer.title)
            return
        }
        if answer.isSecret {
            pasteboard.copySecret(answer.text)
        } else {
            pasteboard.copy(answer.text)
        }
        host.showHUD(String(localized: "Copied Answer", bundle: .floe))
        host.leave()
    }

    /// What the dictionary says about the word goes to the clipboard.
    private func copy(_ definition: WordDefinition) {
        pasteboard.copy(definition.text)
        host.showHUD(HUDText.copied(definition.word))
        host.leave()
    }

    /// Return on the calculator's row: the answer goes to the clipboard. With no answer the row is still the
    /// selected one, so Return says what is wrong, or that there is nothing yet.
    private func copyCalculation(_ expression: String, result: String, error: String?) {
        guard error == nil, !result.isEmpty else {
            host.showHUD(error ?? String(localized: "Nothing to copy yet", bundle: .floe, comment: "Shown when Return is pressed on a calculation that has no answer."))
            return
        }
        remember(expression.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "="))), result)
        copy(result)
    }

    private func copy(_ text: String) {
        pasteboard.copy(text)
        host.showHUD(HUDText.copied(text))
        host.leave()
    }

    /// The answer goes into the app in front: onto the clipboard, then Command-V once the panel is gone, when
    /// Accessibility allows it; otherwise the copy and a HUD that says so.
    private func paste(_ result: String) {
        pasteboard.copy(result)
        guard canPaste() else {
            host.showHUD(String(localized: "Copied. Press ⌘V to paste.", bundle: .floe))
            return host.leave()
        }
        host.leave()
        pressPaste()
    }

    /// The calculator's rows after Return's copy: the ones that take the answer, then the ones that type into the
    /// search. A row of the history, given as past, can also be taken out of it.
    private func calculatorActions(for expression: String, result: String, past: PastCalculation? = nil) -> [ItemAction?] {
        let typed = expression.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "=")))
        let kept: [ItemAction?] = past.map { past in
            [
                nil,
                ItemAction(title: String(localized: "Remove from History", bundle: .floe, comment: "An action on a past calculation: it takes that one out of the list."), symbol: "minus.circle") { [weak self] in
                    self?.forget(past)
                    self?.host.rescan()
                },
                ItemAction(title: String(localized: "Clear History", bundle: .floe), symbol: "trash") { [weak self] in
                    self?.forget(nil)
                    self?.host.rescan()
                },
            ]
        } ?? []
        return takingActions(for: typed, result: result) + [nil] + typingActions(for: typed, result: result, listsHistory: past == nil) + kept
    }

    /// Copy Number is there only when the answer has a unit or a currency symbol to leave out.
    private func takingActions(for typed: String, result: String) -> [ItemAction?] {
        let number = Calculator.numberToCopy(in: result).map { number in
            ItemAction(title: String(localized: "Copy Number", bundle: .floe, comment: "An action on a calculator answer that has a unit, such as 177.8 cm: it copies 177.8."), symbol: "number", id: .copyNumber) { [weak self] in
                self?.remember(typed, result)
                self?.copy(number)
            }
        }
        return [
            ItemAction(title: String(localized: "Paste Answer", bundle: .floe), symbol: "doc.on.clipboard", id: .pasteAnswer) { [weak self] in
                self?.remember(typed, result)
                self?.paste(result)
            },
            number,
            ItemAction(title: String(localized: "Copy Calculation", bundle: .floe, comment: "An action on a calculator answer: it copies what was typed and the answer, such as 2 + 2 = 4."), symbol: "equal", id: .copyCalculation) { [weak self] in
                self?.remember(typed, result)
                self?.copy(Calculator.equation(typed, result))
            },
        ].compactMap(\.self)
    }

    /// Swap Units is there only on a conversion, and Show History not on a row of the history.
    private func typingActions(for typed: String, result: String, listsHistory: Bool) -> [ItemAction?] {
        let swap = Calculator.shared.swapped(typed, result: result).map { swapped in
            ItemAction(title: String(localized: "Swap Units", bundle: .floe, comment: "An action on a conversion, such as 5 km to miles: it asks the other way, miles to km."), symbol: "arrow.left.arrow.right") { [weak self] in
                self?.typeQuery(swapped)
            }
        }
        let history = ItemAction(title: String(localized: "Show History", bundle: .floe, comment: "An action on a calculator answer: it lists the past calculations."), symbol: "clock.arrow.circlepath") { [weak self] in
            self?.typeQuery(CalculatorHistoryScope.word + " ")
        }
        return [
            ItemAction(title: String(localized: "Put Answer in Search Field", bundle: .floe, comment: "An action on a calculator answer: it replaces what was typed with the answer, to go on calculating with it."), symbol: "arrow.up.left", id: .answerToSearch) { [weak self] in
                self?.typeQuery(Calculator.typed(answer: result))
            },
            swap,
            listsHistory ? history : nil,
        ].compactMap(\.self)
    }
}

extension FoundRows: RowOwner {
    func returnTitle(for item: RootItem) -> String? {
        switch item {
        case .keyword:
            String(localized: "Type Keyword", bundle: .floe, comment: "A button that puts the selected keyword into the search field, for the user to go on typing.")
        case .definition:
            String(localized: "Show Definition", bundle: .floe)
        case let .answer(row) where row.link == nil:
            row.text.isEmpty ? nil : String(localized: "Copy to Clipboard", bundle: .floe)
        case let .calculator(_, result, error, _) where error == nil && !result.isEmpty:
            String(localized: "Copy to Clipboard", bundle: .floe)
        case let .answer(row):
            row.linkTitle ?? String(localized: "Open", bundle: .floe, comment: "A verb on a button: open the selected result.")
        default: nil
        }
    }

    func open(_ item: RootItem, flags _: NSEvent.ModifierFlags) -> Bool {
        switch item {
        case let .keyword(hint): typeQuery(hint.typed)
        case let .definition(definition):
            host.hidePanel()
            showOutput(definition.word, definition.entry)
        case let .answer(row): open(row)
        case let .bookmark(bookmark): open(bookmark)
        case let .calculator(expression, result, error, _): copyCalculation(expression, result: result, error: error)
        default: return false
        }
        return true
    }

    func actions(for item: RootItem) -> [ItemAction?]? {
        switch item {
        case let .definition(definition):
            [
                ItemAction(title: String(localized: "Open in Dictionary", bundle: .floe, comment: "Dictionary is the name of Apple's app."), symbol: "book") { [weak self] in self?.host.reach(definition.link) },
                ItemAction(title: String(localized: "Copy Definition", bundle: .floe), symbol: "doc.on.doc") { [weak self] in self?.copy(definition) },
            ]
        case let .calculator(expression, result, error, _) where error == nil && !result.isEmpty:
            calculatorActions(for: expression, result: result)
        case let .answer(row):
            row.calculation.map { calculatorActions(for: $0.expression, result: $0.result, past: $0) }
        default: nil
        }
    }
}
