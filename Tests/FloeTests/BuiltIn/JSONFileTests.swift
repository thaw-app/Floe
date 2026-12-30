//
//  JSONFileTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

final class JSONFileTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-json-\(UUID().uuidString)")
    private static let damaged = Data(#"{"snippets":[{"name":"Signature""#.utf8)

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// What each file in the folder besides the one named holds.
    private func others(than file: URL) throws -> [Data] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != file.lastPathComponent }
            .map { try Data(contentsOf: $0) }
    }

    private func damagedFile(_ name: String) throws -> URL {
        let file = folder.appendingPathComponent(name)
        try Self.damaged.write(to: file)
        return file
    }

    @Test func aMissingFileIsWrittenWithNothingSetAside() throws {
        let file = folder.appendingPathComponent("list.json")
        #expect(JSONFile.read([Int].self, from: file) == nil)
        #expect(JSONFile.write([1], to: file))
        #expect(JSONFile.write([1, 2], to: file))
        #expect(JSONFile.read([Int].self, from: file) == [1, 2])
        #expect(try others(than: file).isEmpty)
    }

    @Test func savingSnippetsKeepsTheFileThatCouldNotBeRead() throws {
        let file = try damagedFile("snippets.json")
        let store = SnippetStore(file: file)
        #expect(store.snippets.isEmpty)
        #expect(try Data(contentsOf: file) == Self.damaged, "reading it moves nothing")

        store.upsert(Snippet(name: "New", keyword: ";new", text: "new"))
        store.upsert(Snippet(name: "Newer", keyword: ";newer", text: "newer"))
        #expect(SnippetStore(file: file).snippets.map(\.name) == ["New", "Newer"])
        #expect(try others(than: file) == [Self.damaged])
    }

    @Test func aStoreThatReadsItsFileEachTimeKeepsItToo() throws {
        let file = try damagedFile("Checkpoints.json")
        let store = CheckpointStore(file: file)
        store.delete(UUID())
        #expect(store.all.isEmpty)
        #expect(try others(than: file) == [Self.damaged])
    }

    @Test func aSecondDamagedFileDoesNotReplaceTheFirstCopy() throws {
        let file = try damagedFile("list.json")
        #expect(JSONFile.read([Int].self, from: file) == nil)
        #expect(JSONFile.write([1], to: file))
        let second = Data("[1,".utf8)
        try second.write(to: file)
        #expect(JSONFile.read([Int].self, from: file) == nil)
        #expect(JSONFile.write([2], to: file))
        #expect(try Set(others(than: file)) == [Self.damaged, second])
        #expect(JSONFile.read([Int].self, from: file) == [2])
    }

    @Test func aFileThatCouldBeReadOnlyLaterIsNotOverwritten() throws {
        let file = folder.appendingPathComponent("quicklinks.json")
        let links = [Quicklink(name: "Example", keyword: "ex", url: "https://example.com/?q={query}")]
        #expect(JSONFile.write(links, to: file))
        let saved = try Data(contentsOf: file)
        PrivateStorage.restrict(file, to: 0)
        let store = QuicklinkStore(file: file)
        #expect(store.links == QuicklinkStore.defaults)
        PrivateStorage.restrict(file, to: 0o600)

        store.add(Quicklink(name: "Other", keyword: "o", url: "https://example.org"))
        #expect(try others(than: file) == [saved])
    }

    @Test func aFileReadAfterAllIsSavedInPlace() throws {
        let file = folder.appendingPathComponent("list.json")
        #expect(JSONFile.write([1], to: file))
        PrivateStorage.restrict(file, to: 0)
        #expect(JSONFile.read([Int].self, from: file) == nil)
        PrivateStorage.restrict(file, to: 0o600)
        #expect(JSONFile.read([Int].self, from: file) == [1])
        #expect(JSONFile.write([1, 2], to: file))
        #expect(try others(than: file).isEmpty)
    }

    @Test func aFileThatCannotBeSetAsideStaysAsItIs() throws {
        // The name fits in a folder on its own, and not with the ending of a copy.
        let file = try damagedFile(String(repeating: "a", count: 230) + ".json")
        #expect(JSONFile.read([Int].self, from: file) == nil)
        #expect(!JSONFile.write([1], to: file))
        #expect(try Data(contentsOf: file) == Self.damaged)
    }

    @Test func aVolumeWithoutLinksKeepsACopyAndSaves() throws {
        let file = try damagedFile("list.json")
        #expect(JSONFile.read([Int].self, from: file) == nil)
        #expect(JSONFile.write([1], to: file, linking: { _, _ in throw CocoaError(.featureUnsupported) }))
        #expect(JSONFile.read([Int].self, from: file) == [1])
        #expect(try others(than: file) == [Self.damaged])
    }

    @Test func aFileDamagedAfterItWasReadIsKeptToo() throws {
        let file = folder.appendingPathComponent("quicklinks.json")
        let store = QuicklinkStore(file: file)
        store.add(Quicklink(name: "One", keyword: "one", url: "https://example.com"))
        try Self.damaged.write(to: file)
        store.add(Quicklink(name: "Two", keyword: "two", url: "https://example.org"))
        #expect(QuicklinkStore(file: file).links.suffix(2).map(\.name) == ["One", "Two"])
        #expect(try others(than: file) == [Self.damaged])
        #expect(JSONFile.copies(of: file).isEmpty, "nothing it held is missing")
        JSONFile.remove(file)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func aSaveThatFailsLeavesTheUnreadableFileInPlace() throws {
        let file = try damagedFile("list.json")
        #expect(JSONFile.read([Double].self, from: file) == nil)
        // JSON has no way to write this number.
        #expect(!JSONFile.write([Double.nan], to: file))
        #expect(try Data(contentsOf: file) == Self.damaged)
        #expect(try others(than: file).isEmpty)
        #expect(JSONFile.write([1.5], to: file))
        #expect(try others(than: file) == [Self.damaged])
    }

    @Test func forgettingAlsoDeletesWhatWasSetAside() throws {
        let file = try damagedFile("Receipts.json")
        let store = ReceiptStore(file: file)
        store.add(Receipt(date: Date(), kind: .command, subject: "echo", detail: ""))
        #expect(try others(than: file) == [Self.damaged])
        store.forget()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
