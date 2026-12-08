//
//  SnippetTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Carbon.HIToolbox
@testable import Floe
import Foundation
import Testing

struct SnippetTests {
    private let sig = Snippet(name: "Signature", keyword: ";sig", text: "Best,\nOwen")
    private let sigLong = Snippet(name: "Long signature", keyword: ";siglong", text: "Best regards")

    @Test func placeholdersAreFilledIn() {
        let uuid = UUID()
        let text = Snippet.expand("{clipboard} {uuid} {missing}", clipboard: "copied", uuid: uuid)
        #expect(text == "copied \(uuid.uuidString) {missing}")
        #expect(!Snippet.expand("{date} {time} {day}", clipboard: "").contains("{"))
    }

    @Test func theCursorGoesWhereTheFirstCursorPlaceholderWas() {
        let hello = Snippet.expansion(of: "Hi {cursor},\n\nBest,\nJohn", clipboard: "")
        #expect(hello == Snippet.Expansion(text: "Hi ,\n\nBest,\nJohn", cursorBack: 13))
        let twice = Snippet.expansion(of: "{cursor}a{cursor}b", clipboard: "")
        #expect(twice == Snippet.Expansion(text: "ab", cursorBack: 2), "only the first counts")
        #expect(Snippet.expansion(of: "no mark", clipboard: "") == Snippet.Expansion(text: "no mark"))
    }

    @Test func theCursorCountsWhatThePlaceholdersAfterItBecame() {
        let uuid = UUID()
        let filled = Snippet.expansion(of: "{clipboard}{cursor} {uuid}", clipboard: "{cursor}", uuid: uuid)
        #expect(filled.text == "{cursor} \(uuid.uuidString)", "a {cursor} in the clipboard is pasted as it is")
        #expect(filled.cursorBack == uuid.uuidString.count + 1)
        #expect(Snippet.expansion(of: "a{cursor}é👍🏽", clipboard: "").cursorBack == 2, "characters, not code units")
    }

    @Test func theCursorMovesBackOneLeftArrowEachUpToTheLimit() throws {
        let arrows = KeySimulation.leftArrows(3)
        #expect(arrows.count == 6, "a press and a release for each character")
        #expect(arrows.allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_LeftArrow) })
        #expect(arrows.map { $0.type == .keyDown } == [true, false, true, false, true, false])
        let first = try #require(arrows.first)
        #expect(first.flags.contains([.maskNumericPad, .maskSecondaryFn]), "the flags a keyboard's own arrow keys carry")
        #expect(KeySimulation.leftArrows(0).isEmpty)
        #expect(KeySimulation.leftArrows(-1).isEmpty)
        #expect(KeySimulation.leftArrows(KeySimulation.maxMoveLeft).count == 2 * KeySimulation.maxMoveLeft)
        #expect(KeySimulation.leftArrows(KeySimulation.maxMoveLeft + 1).isEmpty, "past the limit the cursor stays at the end")
    }

    @MainActor
    @Test func aSnippetPastedFromTheLauncherPutsTheCursorWhereTheMarkWas() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
        var pressed: [Int] = []
        model.runner.pasteboard = pasteboard
        model.runner.canPressKeys = { true }
        model.runner.pressPaste = { pressed.append($0) }
        model.activate(.snippet(Snippet(name: "Greeting", keyword: ";hi", text: "Hi {cursor}, see you")))
        #expect(pasteboard.string(forType: .string) == "Hi , see you")
        for _ in 0 ..< 100 where pressed.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(pressed == [9])
    }

    @Test func theLongestKeywordTypedWins() {
        #expect(Snippet.match(typed: "hello ;sig", in: [sig, sigLong])?.name == "Signature")
        #expect(Snippet.match(typed: "x;siglong", in: [sig, sigLong])?.name == "Long signature")
        #expect(Snippet.match(typed: ";si", in: [sig, sigLong]) == nil)
    }

    @Test func keywordsMustBeUsableAndUnique() {
        #expect(Snippet.keywordProblem(";", id: UUID(), among: [sig]) != nil)
        #expect(Snippet.keywordProblem("a b", id: UUID(), among: [sig]) != nil)
        #expect(Snippet.keywordProblem(";sig", id: UUID(), among: [sig]) != nil)
        #expect(Snippet.keywordProblem(";sig", id: sig.id, among: [sig]) == nil, "a snippet keeps its own keyword")
    }

    @Test func keysAreListenedForOnlyWhileASnippetCouldExpand() {
        #expect(Snippet.canExpand([sig], enabled: true))
        #expect(!Snippet.canExpand([sig], enabled: false), "expansion is switched off")
        #expect(!Snippet.canExpand([], enabled: true), "nothing to expand")
        #expect(!Snippet.canExpand([Snippet(name: "No keyword", keyword: "", text: "x")], enabled: true), "a snippet without a keyword is only inserted from the launcher")
    }

    @Test func theFirstLineSkipsBlankLines() {
        #expect(Snippet(name: "n", keyword: "kk", text: "\n  \nHi there\nmore").firstLine == "Hi there")
    }
}
