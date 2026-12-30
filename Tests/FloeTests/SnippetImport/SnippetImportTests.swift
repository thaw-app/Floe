//
//  SnippetImportTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

@MainActor
final class SnippetImportTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-tests-\(UUID().uuidString)", isDirectory: true)
    private lazy var store = SnippetStore(file: folder.appendingPathComponent("snippets.json"))
    private var told: [(title: String, detail: String)] = []

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: What comes in

    @Test func aTakenKeywordIsSkippedAndOneFloeCannotUseIsLeftOut() {
        let sig = Snippet(name: "Signature", keyword: ";sig", text: "Best,\nOwen")
        let plan = SnippetImport.plan([
            ImportedSnippet(name: "Other signature", keyword: ";sig", text: "Regards"),
            ImportedSnippet(name: "Address", keyword: " ;addr ", text: "221B Baker St."),
            ImportedSnippet(name: "Same keyword again", keyword: ";addr", text: "Elsewhere"),
            ImportedSnippet(name: "Short", keyword: "x", text: "Ex"),
            ImportedSnippet(name: "Spaced", keyword: "a b", text: "Ab"),
            ImportedSnippet(name: "", keyword: "", text: "\nNo name\nat all"),
            ImportedSnippet(name: "Empty", keyword: ";empty", text: ""),
        ], existing: [sig])
        #expect(plan.added.map(\.name) == ["Address", "Short", "Spaced", "No name"])
        #expect(plan.added.map(\.keyword) == [";addr", "", "", ""])
        #expect(plan.skipped == 2)
        #expect(plan.withoutKeyword == 2)
    }

    @Test func importingTheSameSnippetsAgainAddsNothing() {
        let found = [ImportedSnippet(name: "x", keyword: "x", text: "Ex"), ImportedSnippet(name: "omw", keyword: "omw", text: "On my way!")]
        let first = SnippetImport.plan(found, existing: [])
        let second = SnippetImport.plan(found, existing: first.added)
        #expect(first.added.count == 2)
        #expect(second.added.isEmpty)
        #expect(second.skipped == 2)
    }

    // MARK: The flow

    private func environment(file: URL? = URL(fileURLWithPath: "/tmp/a.alfredsnippets"), holds found: [ImportedSnippet]? = nil, replacements: [ImportedSnippet] = []) -> SnippetImportFlow.Environment {
        SnippetImportFlow.Environment(
            chooseFile: { file },
            read: { _ in found },
            textReplacements: { replacements },
            tell: { [unowned self] in told.append(($0, $1)) }
        )
    }

    @Test func theSummaryCountsWhatWasAddedAndSkipped() async {
        store.snippets = [Snippet(name: "Signature", keyword: ";sig", text: "Best")]
        await SnippetImportFlow.run(.file, into: store, environment: environment(holds: [
            ImportedSnippet(name: "Mine", keyword: ";sig", text: "Regards"),
            ImportedSnippet(name: "Address", keyword: ";addr", text: "221B Baker St."),
            ImportedSnippet(name: "Short", keyword: "x", text: "Ex"),
        ]))
        #expect(store.snippets.map(\.name) == ["Signature", "Address", "Short"])
        #expect(told.map(\.title) == ["Snippets imported: 2"])
        #expect(told.first?.detail == "Skipped, already in Floe: 1\nImported without a keyword Floe can't use: 1")
    }

    @Test func textReplacementsComeInWithoutAFile() async {
        await SnippetImportFlow.run(.textReplacements, into: store, environment: environment(file: nil, replacements: [ImportedSnippet(name: "omw", keyword: "omw", text: "On my way!")]))
        #expect(store.snippets.map(\.keyword) == ["omw"])
        #expect(told.map(\.title) == ["Snippets imported: 1"])
        #expect(told.first?.detail == "")
    }

    @Test func aFileWithoutSnippetsSaysWhichFilesHaveThem() async {
        await SnippetImportFlow.run(.file, into: store, environment: environment())
        #expect(store.snippets.isEmpty)
        #expect(told.map(\.detail) == [SnippetImportFlow.fileHint])
    }

    @Test func cancellingThePanelOrLeavingThePageChangesNothing() async {
        await SnippetImportFlow.run(.file, into: store, environment: environment(file: nil, holds: [ImportedSnippet(name: "a", keyword: ";a1", text: "a")]))
        var leaving = environment()
        leaving.read = { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return [ImportedSnippet(name: "a", keyword: ";a1", text: "a")]
        }
        await SnippetImportFlow.run(.file, into: store, environment: leaving)
        #expect(store.snippets.isEmpty)
        #expect(told.isEmpty)
    }

    @Test func anImportThatEndsLateLeavesTheOneStartedAfterItAlone() async {
        let files = ["first", "second"].map { URL(fileURLWithPath: "/tmp/\($0).alfredsnippets") }
        let gates = files.map { _ in AsyncStream.makeStream(of: Void.self) }
        let (began, beginning) = AsyncStream.makeStream(of: Void.self)
        var chosen = files.makeIterator()
        var held = environment()
        held.chooseFile = { chosen.next() }
        // Held by suspending, not on a semaphore: a waiting thread would be one of the few the tests share.
        held.read = { file in
            beginning.yield()
            let gate = gates[files.firstIndex(of: file) ?? 0].stream
            // Waited for in a task of its own: calling the import off ends that wait no more than it ends a read from disk.
            await Task {
                var opened = gate.makeAsyncIterator()
                await opened.next()
            }.value
            let name = file.deletingPathExtension().lastPathComponent
            return [ImportedSnippet(name: name, keyword: ";\(name)", text: name)]
        }
        var reading = began.makeAsyncIterator()
        let first = SnippetImportFlow.start(.file, inPlaceOf: nil, into: store, environment: held)
        await reading.next()
        let second = SnippetImportFlow.start(.file, inPlaceOf: first, into: store, environment: held)
        await reading.next()
        gates[0].continuation.yield()
        await first.value
        #expect(store.snippets.isEmpty, "the import that was replaced adds nothing")
        gates[1].continuation.yield()
        await second.value
        #expect(store.snippets.map(\.name) == ["second"])
        #expect(told.map(\.title) == ["Snippets imported: 1"])
    }

    @Test func anImportReplacedBeforeItBeganAddsNothing() async {
        var replaced = environment()
        replaced.textReplacements = { [ImportedSnippet(name: "omw", keyword: "omw", text: "On my way!")] }
        let first = SnippetImportFlow.start(.textReplacements, inPlaceOf: nil, into: store, environment: replaced)
        let second = SnippetImportFlow.start(.textReplacements, inPlaceOf: first, into: store, environment: replaced)
        await first.value
        await second.value
        #expect(store.snippets.map(\.name) == ["omw"])
        #expect(told.map(\.title) == ["Snippets imported: 1"], "the one replaced says nothing")
    }

    @Test func aFileIsReadFromDisk() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Text Substitutions.plist")
        try PropertyListSerialization.data(fromPropertyList: [["phrase": "On my way!", "shortcut": "omw"]], format: .xml, options: 0).write(to: file)
        #expect(await SnippetImportFlow.read(file) == [ImportedSnippet(name: "omw", keyword: "omw", text: "On my way!")])
        #expect(await SnippetImportFlow.read(folder.appendingPathComponent("gone.plist")) == nil)
        let large = folder.appendingPathComponent("large.plist")
        #expect(FileManager.default.createFile(atPath: large.path, contents: nil))
        try FileHandle(forWritingTo: large).truncate(atOffset: UInt64(SnippetExport.largestFile) + 1)
        #expect(await SnippetImportFlow.read(large) == nil, "a file past the limit is not read")
    }
}
