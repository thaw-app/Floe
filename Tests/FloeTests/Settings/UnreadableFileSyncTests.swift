//
//  UnreadableFileSyncTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
@testable import FloeSync
import Foundation
import Testing

/// One Mac's Floe whose snippets, quicklinks and journal are files, so it can be started again over them.
private final class RestartingFloe {
    let snippetFile: URL
    let quicklinkFile: URL
    let store: MemorySyncStore
    private let journal: URL
    private let scratch = ScratchDefaults()
    private(set) var snippets: SnippetStore
    private(set) var quicklinks: QuicklinkStore
    private var service: SettingsSyncService?
    private var time: TimeInterval = 1000

    init(cloud: MemorySyncCloud, folder: URL) {
        snippetFile = folder.appendingPathComponent("snippets.json")
        quicklinkFile = folder.appendingPathComponent("quicklinks.json")
        journal = folder.appendingPathComponent("Sync.json")
        store = MemorySyncStore(cloud: cloud)
        snippets = SnippetStore(file: snippetFile)
        quicklinks = QuicklinkStore(file: quicklinkFile)
        restart()
    }

    func restart(syncs: Bool = true) {
        time += 1000
        snippets = SnippetStore(file: snippetFile)
        quicklinks = QuicklinkStore(file: quicklinkFile)
        let service = SettingsSyncService(
            settings: AppSettings(defaults: scratch.defaults, savesAfterEdits: false),
            snippets: snippets,
            quicklinks: quicklinks,
            storage: .file(journal),
            setup: SyncSetup(availability: SyncAvailability(isEntitled: { true }, hasAccount: { true }), makeStore: { [store] in store }),
            now: { [unowned self] in Date(timeIntervalSince1970: time) }
        )
        self.service = service
        service.engine.setOn(syncs)
    }

    /// Lets the engine look, as the debounced observers do in the app.
    func look() {
        time += 1000
        service?.engine.localChanged()
    }

    var names: [String] {
        snippets.snippets.map(\.name)
    }

    var addresses: [String] {
        quicklinks.links.map(\.url)
    }
}

final class UnreadableFileSyncTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-unreadable-\(UUID().uuidString)")
    private let cloud = MemorySyncCloud()
    private let mac: RestartingFloe
    private let other: RestartingFloe
    private static let search = "https://example.com/?q={query}"

    /// Two Macs in step: three snippets, the first default quicklink changed, the second deleted and one added.
    init() {
        mac = RestartingFloe(cloud: cloud, folder: folder.appendingPathComponent("mac"))
        other = RestartingFloe(cloud: cloud, folder: folder.appendingPathComponent("other"))
        mac.snippets.snippets = ["One", "Two", "Three"].map { Snippet(name: $0, keyword: "", text: $0) }
        mac.quicklinks.links[0].url = Self.search
        mac.quicklinks.links.remove(at: 1)
        mac.quicklinks.add(Quicklink(name: "Mine", keyword: "mine", url: "https://example.org"))
        mac.look()
        cloud.deliver()
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func damage(_ file: URL) throws {
        try Data("[{".utf8).write(to: file)
    }

    @Test func aFileThatCannotBeReadSendsNothing() throws {
        let addresses = mac.addresses
        #expect(other.names == ["One", "Two", "Three"] && other.addresses == addresses)
        let sent = NSDictionary(dictionary: mac.store.all())
        try damage(mac.snippetFile)
        try damage(mac.quicklinkFile)
        for syncs in [true, false, true] {
            mac.restart(syncs: syncs)
            mac.look()
            cloud.deliver()
        }
        #expect(sent.isEqual(to: mac.store.all()))
        #expect(other.names == ["One", "Two", "Three"] && other.addresses == addresses)
    }

    @Test(arguments: [false, true])
    func whatWasLostComesBackOnceTheFileIsReplaced(restarts: Bool) throws {
        let addresses = mac.addresses
        try damage(mac.snippetFile)
        try damage(mac.quicklinkFile)
        mac.restart()
        mac.snippets.upsert(Snippet(name: "New", keyword: "", text: "new"))
        mac.quicklinks.add(Quicklink(name: "New", keyword: "new", url: "https://example.net"))
        if restarts {
            // Quit before the engine looked: only the files say what happened.
            mac.restart()
        }
        mac.look()
        cloud.deliver()
        for floe in [mac, other] {
            #expect(floe.names == ["One", "Two", "Three", "New"])
            #expect(floe.addresses == addresses + ["https://example.net"])
        }

        mac.snippets.snippets.removeAll { $0.name == "Two" }
        mac.look()
        mac.restart()
        cloud.deliver()
        #expect(mac.names == ["One", "Three", "New"], "the copy set aside brings nothing back twice")
        #expect(other.names == ["One", "Three", "New"], "a deletion still syncs")
    }

    @Test func whatCouldNotBeSavedComesBackAfterARestart() throws {
        try damage(mac.snippetFile)
        mac.restart()
        mac.snippets.upsert(Snippet(name: "New", keyword: "", text: "new"))
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: mac.snippetFile.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: mac.snippetFile.path) }
        mac.look()
        #expect(SnippetStore(file: mac.snippetFile).snippets.map(\.name) == ["New"], "the save failed")

        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: mac.snippetFile.path)
        mac.restart()
        cloud.deliver()
        #expect(mac.names == ["One", "Two", "Three", "New"])
        #expect(other.names == ["One", "Two", "Three", "New"])
        #expect(SnippetStore(file: mac.snippetFile).snippets.count == 4)
    }

    @Test func aDefaultQuicklinkDeletedFromTheNewFileStaysDeleted() throws {
        let addresses = mac.addresses
        let github = try #require(QuicklinkStore.defaults.first { $0.keyword == "gh" })
        try damage(mac.quicklinkFile)
        mac.restart()
        mac.quicklinks.remove(github)
        mac.look()
        cloud.deliver()
        #expect(mac.addresses == addresses.filter { $0 != github.url })
        #expect(other.addresses == mac.addresses)
    }

    @Test func anItemDeletedAfterTheFileIsDamagedStaysDeleted() throws {
        try damage(mac.snippetFile)
        mac.snippets.snippets.removeAll { $0.name == "Two" }
        mac.look()
        cloud.deliver()
        #expect(mac.names == ["One", "Three"], "the list was whole in memory, so nothing is given back")
        #expect(other.names == ["One", "Three"])
    }

    @Test func aFileReplacedBySettingsLosesNothingEither() throws {
        try damage(mac.snippetFile)
        let settings = SnippetStore(file: mac.snippetFile)
        settings.upsert(Snippet(name: "New", keyword: "", text: "new"))
        mac.snippets.reload()
        mac.look()
        cloud.deliver()
        #expect(mac.names == ["One", "Two", "Three", "New"])
        #expect(other.names == ["One", "Two", "Three", "New"])
    }

    @Test func whatWasLostComesBackWithoutICloud() throws {
        mac.restart(syncs: false)
        try damage(mac.snippetFile)
        mac.restart(syncs: false)
        mac.snippets.upsert(Snippet(name: "New", keyword: "", text: "new"))
        mac.look()
        #expect(mac.names == ["One", "Two", "Three", "New"])
    }

    @Test func aFileReadLaterSyncsAgain() throws {
        PrivateStorage.restrict(mac.snippetFile, to: 0)
        mac.restart()
        other.snippets.snippets[0].text = "changed"
        other.look()
        cloud.deliver()
        #expect(mac.names.isEmpty, "nothing is written over a file that may be read later")
        PrivateStorage.restrict(mac.snippetFile, to: 0o600)
        mac.look()
        #expect(mac.names == ["One", "Two", "Three"])
        #expect(mac.snippets.snippets.first?.text == "changed")

        mac.snippets.snippets.removeAll { $0.name == "Three" }
        mac.look()
        cloud.deliver()
        #expect(other.names == ["One", "Two"])
    }

    @Test func aMissingFileIsStillAnEmptyList() throws {
        try FileManager.default.removeItem(at: mac.snippetFile)
        mac.restart()
        cloud.deliver()
        #expect(other.names.isEmpty)
    }
}
