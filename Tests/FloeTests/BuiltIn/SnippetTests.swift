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

    @Test func aSnippetIsKeptOnceForItsText() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-snippets-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SnippetStore(file: folder.appendingPathComponent("snippets.json"))
        #expect(store.keep(sig))
        #expect(!store.keep(Snippet(name: "Again", keyword: "", text: sig.text)), "the same text under another name")
        #expect(store.keep(sigLong))
        #expect(store.snippets.map(\.name) == ["Signature", "Long signature"])
    }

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

    @Test func theCursorIsPlacedByTheOuterSnippetAndNotByOneItNames() {
        let lookups = PlaceholderLookups(snippet: { $0 == "Bye" ? "Best,{cursor}\nOwen" : nil })
        let filled = Snippet.expansion(of: "{cursor} {snippet name=\"Bye\"}", clipboard: "", lookups: lookups)
        #expect(filled == Snippet.Expansion(text: " Best,\nOwen", cursorBack: 11))
        #expect(Snippet.expansion(of: "{snippet name=\"Bye\"}", clipboard: "", lookups: lookups) == Snippet.Expansion(text: "Best,\nOwen"))
    }

    @MainActor
    @Test func theStoreFillsInItsOwnSnippetsAndTheCopiesBeforeTheClipboard() {
        let store = SnippetStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("floe-snippets-\(UUID().uuidString)/snippets.json"))
        defer { try? FileManager.default.removeItem(at: store.file.deletingLastPathComponent()) }
        store.snippets = [sig]
        store.earlierCopies = { clipboard in { "\($0) before \(clipboard)" } }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("now", forType: .string)
        let snippet = Snippet(name: "All", keyword: ";all", text: "{clipboard}, {clipboard offset=2}. {snippet name=\"Signature\"}")
        #expect(store.expanded(snippet, from: pasteboard).text == "now, 2 before now. Best,\nOwen")
    }

    /// The keys a paste moving left by count sends, in order: "⌘V↓" for a key down with Command, "←↑" for an arrow up.
    private func keys(movingLeft count: Int) -> [String] {
        var keys: [String] = []
        KeySimulation.paste(movingLeft: count) { event in
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let name = code == 9 && event.flags.contains(.maskCommand) ? "⌘V" : code == Int64(kVK_LeftArrow) && event.flags.contains([.maskNumericPad, .maskSecondaryFn]) ? "←" : "?\(code)"
            keys.append(name + (event.type == .keyDown ? "↓" : "↑"))
        }
        return keys
    }

    @Test func theCursorMovesBackOneLeftArrowEachAfterThePasteUpToTheLimit() {
        #expect(keys(movingLeft: 0) == ["⌘V↓", "⌘V↑"])
        #expect(keys(movingLeft: -1) == ["⌘V↓", "⌘V↑"])
        #expect(keys(movingLeft: 2) == ["⌘V↓", "⌘V↑", "←↓", "←↑", "←↓", "←↑"], "the paste first, then a press and a release for each character")
        let most = keys(movingLeft: KeySimulation.maxMoveLeft)
        #expect(most.count == 2 + 2 * KeySimulation.maxMoveLeft)
        #expect(most.dropFirst(2).allSatisfy { $0.hasPrefix("←") })
        #expect(keys(movingLeft: KeySimulation.maxMoveLeft + 1) == ["⌘V↓", "⌘V↑"], "past the limit the cursor stays at the end")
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
        pasteboard.clearContents()
        pasteboard.setString("Ana", forType: .string)
        model.activate(.snippet(Snippet(name: "Greeting", keyword: ";hi", text: "Hi {clipboard}{cursor}, see you")))
        #expect(pasteboard.string(forType: .string) == "Hi Ana, see you", "the clipboard it fills in is the runner's")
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

    @Test func aDuplicateIsANewSnippetWithTheSameTextAndNoKeyword() {
        let copy = sig.duplicate()
        #expect(copy.id != sig.id)
        #expect(copy.name == sig.name + " copy")
        #expect(copy.text == sig.text)
        #expect(copy.keyword.isEmpty, "two snippets cannot share a keyword")
    }

    @Test func theFirstLineSkipsBlankLines() {
        #expect(Snippet(name: "n", keyword: "kk", text: "\n  \nHi there\nmore").firstLine == "Hi there")
    }
}
