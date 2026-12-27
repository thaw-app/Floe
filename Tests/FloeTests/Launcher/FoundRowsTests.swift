//
//  FoundRowsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

/// Keywords, definitions, answers, bookmarks and the calculator as a row owner, on a pasteboard of their own.
@MainActor
final class FoundRowsTests {
    private let board = NSPasteboard.withUniqueName()
    private let asked = CallLog()
    /// What the rows asked the history to keep and to forget.
    private let kept = CallLog()
    private let rows = FoundRows()

    init() {
        let asked = asked
        rows.pasteboard = board
        rows.host = RowHost(
            showHUD: { asked.note("hud: \($0)") },
            leave: { asked.note("leave") },
            reach: { asked.note("reach: \($0?.absoluteString ?? "nil")") }
        )
        rows.typeQuery = { asked.note("type: \($0)") }
        let kept = kept
        rows.remember = { kept.note("\($0) = \($1)") }
        rows.forget = { kept.note("forget: \($0?.expression ?? "all")") }
        rows.host.rescan = { kept.note("rescan") }
    }

    isolated deinit {
        board.releaseGlobally()
    }

    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    @Test func returnOnAnAnswerCopiesItAndAPasswordIsMarkedConcealed() {
        #expect(rows.open(.answer(AnswerRow(id: "uuid", text: "1234", kind: "UUID", symbol: "number")), flags: []))
        #expect(board.string(forType: .string) == "1234")
        #expect(board.string(forType: Self.concealed) == nil)

        #expect(rows.open(.answer(AnswerRow(id: "password", text: "s3cret", kind: "Password", symbol: "key", isSecret: true)), flags: []))
        #expect(board.string(forType: .string) == "s3cret")
        #expect(board.string(forType: Self.concealed) == "")
        #expect(asked.all == ["hud: Copied Answer", "leave", "hud: Copied Answer", "leave"])
        #expect(rows.returnTitle(for: .answer(AnswerRow(id: "uuid", text: "1234", kind: "UUID", symbol: "number"))) == "Copy to Clipboard")
    }

    @Test func returnOnARowThatOnlySaysSomethingLeavesTheClipboardAlone() {
        board.copy("{ mine")
        let message = RootItem.answer(AnswerRow(id: "formatjson", message: "This is not valid JSON", subtitle: "Check line 1, column 3.", kind: "JSON", symbol: "globe"))
        #expect(rows.returnTitle(for: message) == nil)
        #expect(rows.open(message, flags: []))
        #expect(board.string(forType: .string) == "{ mine")
        #expect(asked.all == ["hud: This is not valid JSON"])
    }

    @Test func returnOnAnAnswerWithALinkReachesItAndCopiesNothing() {
        var answer = AnswerRow(id: "translate", text: "Spanish to German is not downloaded", kind: "Translation", symbol: "globe")
        answer.link = URL(string: "x-apple.systempreferences:com.apple.Localization")
        #expect(rows.returnTitle(for: .answer(answer)) == "Open")
        #expect(rows.open(.answer(answer), flags: []))
        #expect(asked.all == ["reach: x-apple.systempreferences:com.apple.Localization"])
        #expect(board.string(forType: .string) == nil)
    }

    @Test func returnOnADefinitionShowsTheWholeEntryInFloe() {
        let definition = WordDefinition(word: "floe", entry: "floe\nnoun\n a sheet of floating ice\n")
        var shown: [String] = []
        rows.showOutput = { shown.append("\($0)|\($1)") }
        #expect(rows.open(.definition(definition), flags: []))
        #expect(shown == ["floe|floe\nnoun\n a sheet of floating ice"], "with its line breaks")
        #expect(rows.returnTitle(for: .definition(definition)) == "Show Definition")
    }

    @Test func returnOnAKeywordTypesItAndOnABookmarkReachesIt() throws {
        let hint = KeywordHint(keyword: "define", example: "define floe", detail: "Look up a word")
        let bookmark = WebBookmark(title: "Floe", url: try #require(URL(string: "https://example.com")), browser: "Safari")
        #expect(rows.open(.keyword(hint), flags: []))
        #expect(rows.open(.bookmark(bookmark), flags: []))
        #expect(asked.all == ["type: define ", "reach: https://example.com"])
        #expect(rows.returnTitle(for: .keyword(hint)) == "Type Keyword")
    }

    @Test func aDefinitionsMenuOpensTheDictionaryAppOrCopiesWhatItSays() throws {
        let definition = WordDefinition(word: "floe", entry: "floe a sheet of floating ice")
        let actions = try #require(rows.actions(for: .definition(definition)))
        #expect(actions.compactMap { $0?.title } == ["Open in Dictionary", "Copy Definition"])
        actions.first??.run()
        actions.last??.run()
        #expect(board.string(forType: .string) == "floe a sheet of floating ice")
        #expect(asked.all == ["reach: dict://floe", "hud: Copied floe", "leave"])
    }

    @Test func returnOnTheCalculatorCopiesTheAnswerOrSaysWhyNot() {
        #expect(rows.open(.calculator(expression: "2+2", result: "4"), flags: []))
        #expect(board.string(forType: .string) == "4")
        #expect(rows.open(.calculator(expression: "2+", result: "", error: "Incomplete"), flags: []))
        #expect(rows.open(.calculator(expression: "", result: ""), flags: []))
        #expect(asked.all == ["hud: Copied 4", "leave", "hud: Incomplete", "hud: Nothing to copy yet"])
        #expect(board.string(forType: .string) == "4")
        #expect(rows.returnTitle(for: .calculator(expression: "2+2", result: "4")) == "Copy to Clipboard")
        #expect(rows.returnTitle(for: .calculator(expression: "2+", result: "", error: "Incomplete")) == nil)
    }

    @Test func theCalculatorsMenuPastesTheAnswerOrCopiesItsNumberOrTheWholeSum() throws {
        var pressed = 0
        rows.canPaste = { true }
        rows.pressPaste = { pressed += 1 }
        let actions = try #require(rows.actions(for: .calculator(expression: "5 ft 10 in to cm =", result: "177.8 cm"))).compactMap(\.self)
        #expect(actions.map(\.title) == ["Paste Answer", "Copy Number", "Copy Calculation", "Put Answer in Search Field", "Show History"])

        actions[0].run()
        #expect(board.string(forType: .string) == "177.8 cm")
        #expect(pressed == 1)
        actions[1].run()
        #expect(board.string(forType: .string) == "177.8")
        actions[2].run()
        #expect(board.string(forType: .string) == "5 ft 10 in to cm = 177.8 cm")
        #expect(asked.all == ["leave", "hud: Copied 177.8", "leave", "hud: Copied 5 ft 10 in to cm = 177.8 cm", "leave"])
    }

    @Test func pastingAnAnswerWithoutAccessibilityCopiesItAndSaysSo() throws {
        rows.canPaste = { false }
        rows.pressPaste = { Issue.record("pressed Command-V without Accessibility") }
        let actions = try #require(rows.actions(for: .calculator(expression: "2+2", result: "4")))
        #expect(actions.compactMap { $0?.title } == ["Paste Answer", "Copy Calculation", "Put Answer in Search Field", "Show History"], "a bare number has no unit to leave out")
        actions.first??.run()
        #expect(board.string(forType: .string) == "4")
        #expect(asked.all == ["hud: Copied. Press ⌘V to paste.", "leave"], "Command-V in the open launcher would paste into its search field")
    }

    @Test func theCalculatorsMenuTypesTheAnswerOrTheConversionTurnedRound() throws {
        let actions = try #require(rows.actions(for: .calculator(expression: "5 km to miles", result: "≈ 3.1068559612 miles"))).compactMap(\.self)
        #expect(actions.map(\.title) == ["Paste Answer", "Copy Number", "Copy Calculation", "Put Answer in Search Field", "Swap Units", "Show History"])
        actions[2].run()
        #expect(board.string(forType: .string) == "5 km to miles ≈ 3.1068559612 miles")
        actions.dropFirst(3).forEach { $0.run() }
        #expect(asked.all.suffix(3) == ["type: 3.1068559612 miles", "type: 3.1068559612 miles to km", "type: calc "])
    }

    @Test(arguments: [
        ("100₁₆", "0x100", "101₁₆"), ("FF₁₆", "0xFF", "100₁₆"), ("−101₂", "−0b101", nil), ("101₂", "0b101", "110₂"), ("100₈", "0o100", "101₈"),
        ("11333311₇", "7#11333311", "7#11333312"), ("11₂ km", "0b11 km", nil), ("≈ 3.1 miles", "3.1 miles", nil), ("4", "4", "5"),
    ] as [(String, String, String?)])
    func anAnswerInAnotherBaseIsTypedSoItReadsBackAsTheSameNumber(result: String, typed: String, andOne: String?) throws {
        let put = try #require(rows.actions(for: .calculator(expression: "1+1", result: result))?.compactMap(\.self).first { $0.title == "Put Answer in Search Field" })
        put.run()
        #expect(asked.all.last == "type: \(typed)")
        if let andOne {
            #expect(Calculator(locale: Locale(identifier: "en_US")).evaluatePreview(typed + " + 1")?.result == andOne)
        }
    }

    @Test func takingAnAnswerKeepsTheCalculationAndTypingItDoesNot() throws {
        rows.canPaste = { true }
        rows.pressPaste = { /* Nothing is pressed in a test. */ }
        #expect(rows.open(.calculator(expression: "2+2 =", result: "4"), flags: []))
        #expect(rows.open(.calculator(expression: "2+", result: "", error: "Incomplete"), flags: []))
        let actions = try #require(rows.actions(for: .calculator(expression: "10 ft to m", result: "3.048 m"))).compactMap(\.self)
        actions.forEach { $0.run() }
        #expect(kept.all == ["2+2 = 4", "10 ft to m = 3.048 m", "10 ft to m = 3.048 m", "10 ft to m = 3.048 m"])
    }

    @Test func aRowOfTheHistoryHasTheCalculatorsActionsAndCanBeForgotten() throws {
        let past = PastCalculation(expression: "5 km to miles", result: "≈ 3.1068559612 miles", date: Date())
        #expect(past.row.title == "5 km to miles ≈ 3.1068559612 miles")
        #expect(past.row.text == "≈ 3.1068559612 miles")
        #expect(rows.returnTitle(for: .answer(past.row)) == "Copy to Clipboard")
        let actions = try #require(rows.actions(for: .answer(past.row))).compactMap(\.self)
        #expect(actions.map(\.title) == ["Paste Answer", "Copy Number", "Copy Calculation", "Put Answer in Search Field", "Swap Units", "Remove from History", "Clear History"])
        actions.suffix(2).forEach { $0.run() }
        #expect(kept.all == ["forget: 5 km to miles", "rescan", "forget: all", "rescan"])
        #expect(rows.actions(for: .answer(AnswerRow(id: "uuid", text: "1234", kind: "UUID", symbol: "number"))) == nil)
    }

    @Test(arguments: [
        ("5 km to miles", "≈ 3.1068559612 miles", "3.1068559612 miles to km"), ("23 C to F", "73.4 °F", "73.4 °F to C"), ("2rem in px", "32 px", "32 px to rem"),
        ("100 usd in gbp", "≈ 78.7037037037 GBP", "78.7037037037 GBP to usd"), ("1E3 m to cm", "100000 cm", "100000 cm to m"),
        ("5 ft 10 in to cm", "177.8 cm", String?.none), ("5 as % of 20", "25%", nil), ("90 seconds to mixed", "1 minute 30 seconds", nil),
        ("2 + 2", "4", nil), ("255 to base 7", "513₇", nil), ("5 km", "5 km", nil),
        ("1 in to cm", "2.54 cm", "2.54 cm to in"), ("3 in in mm", "76.2 mm", "76.2 mm to in"), ("1 m to cm to mm", "1000 mm", "1000 mm to m"),
        ("1 m^2 to cm^2", "10000 cm^2", "10000 cm^2 to m^2"), ("1 m^-1 to cm^-1", "0.01 cm^-1", "0.01 cm^-1 to m^-1"),
    ])
    func aConversionOfOneNumberIsAskedTheOtherWay(typed: String, answer: String, swapped: String?) {
        #expect(Calculator().swapped(typed, result: answer) == swapped)
    }

    @Test func aCalculationWithoutAnAnswerHasNoMenu() {
        #expect(rows.actions(for: .calculator(expression: "2+", result: "", error: "Incomplete")) == nil)
        #expect(rows.actions(for: .calculator(expression: "2+", result: "")) == nil)
    }

    @Test(arguments: [
        ("177.8 cm", "177.8"), ("≈ 462.9629629630 EUR", "462.9629629630"), ("-5 °C", "-5"), ("1.5e30 kg", "1.5e30"), ("60 km/h", "60"),
        ("1 second^2", "1"), ("9.8 m/s²", "9.8"),
        ("4", String?.none), ("≈ 3.1415926536", nil), ("5 ft 10 in", nil), ("Friday, 9 October 2026", nil), ("9 October 2026", nil),
        ("100000000₂", nil), ("FF₁₆", nil), ("50%", nil),
    ])
    func theNumberAloneIsWhatStandsBeforeAUnit(answer: String, number: String?) {
        #expect(Calculator.numberAlone(in: answer) == number)
    }

    @Test(arguments: [
        ("$92", "92"), ("≈ $74.07", "74.07"), ("-$5", "-5"), ("US$ 12.5", "12.5"), ("€40", "40"), ("177.8 cm", "177.8"),
        ("4", String?.none), ("$", nil), ("$5 and $6", nil), ("50%", nil),
    ])
    func theNumberToCopyIsAlsoTheOneAfterACurrencySymbol(answer: String, number: String?) {
        #expect(Calculator.numberToCopy(in: answer) == number)
    }

    @Test func aRowThatIsNotFoundIsLeftToOthers() {
        #expect(!rows.open(.emojiSearch, flags: []))
        #expect(rows.returnTitle(for: .emojiSearch) == nil)
        #expect(rows.actions(for: .emojiSearch) == nil)
        #expect(asked.all.isEmpty)
    }
}
