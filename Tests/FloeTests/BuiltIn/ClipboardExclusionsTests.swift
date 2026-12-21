//
//  ClipboardExclusionsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

@MainActor
struct ClipboardExclusionsTests {
    private let bank = CopySource(name: "Bank", bundleIdentifier: "com.example.Bank")

    private func board(holding text: String) -> NSPasteboard {
        let board = NSPasteboard.withUniqueName()
        board.copy(text)
        return board
    }

    @Test func aCopyMadeInAnExcludedAppIsNotRead() throws {
        let board = board(holding: "account 1234")
        defer { board.releaseGlobally() }
        guard case let .copy(capture) = ClipboardCapture.reading(board, from: bank) else {
            Issue.record("an app that is not excluded is read")
            return
        }
        #expect(capture.sourceApp == "Bank")
        #expect(capture.sourceBundleID == "com.example.Bank")
        guard case .skipped = ClipboardCapture.reading(board, from: bank, excluding: ["org.other", "com.example.bank"]) else {
            Issue.record("an excluded app is skipped, however its identifier is cased")
            return
        }
        #expect(ClipboardCapture.read(board, from: CopySource(name: "Nameless", bundleIdentifier: nil)) != nil, "an app with no identifier cannot be excluded")
    }

    @Test func aPasswordManagerIsSkippedByItsIdentifierOrItsName() {
        let board = board(holding: "hunter2")
        defer { board.releaseGlobally() }
        #expect(CopySource(name: "Passwords", bundleIdentifier: "com.1password.1password").isPasswordManager)
        #expect(CopySource(name: "KeePassXC", bundleIdentifier: nil).isPasswordManager)
        #expect(CopySource(name: "1Password 7", bundleIdentifier: nil).isPasswordManager)
        #expect(!CopySource(name: "Openpass Notes", bundleIdentifier: nil).isPasswordManager, "the letters of enpass inside a word name no password manager")
        #expect(!CopySource(name: "Enpassant", bundleIdentifier: nil).isPasswordManager, "nor does a word that only starts with them")
        #expect(!bank.isPasswordManager)
        #expect(ClipboardCapture.read(board, from: CopySource(name: "Bitwarden", bundleIdentifier: "com.bitwarden.desktop")) == nil)
    }

    @Test func aCopyKeepsTheIdentifierOfTheAppItWasMadeIn() throws {
        let text = ClipboardCapture(content: .text("hello"), date: .now, sourceApp: "Bank", sourceBundleID: "com.example.Bank")
        #expect(ClipboardEntry.made(from: text)?.entry.sourceBundleID == "com.example.Bank")
        let files = ClipboardCapture(content: .files(["/tmp/floe-a.txt", "/tmp/floe-b.txt"]), date: .now, sourceApp: "Bank", sourceBundleID: "com.example.Bank")
        #expect(ClipboardEntry.made(from: files)?.entry.sourceBundleID == "com.example.Bank")
        #expect(ClipboardEntry.image(named: "a.png", png: Data([1]), date: .now, sourceApp: "Bank", bundleID: "com.example.Bank").sourceBundleID == "com.example.Bank")
        let earlier = try JSONDecoder().decode(ClipboardEntry.self, from: Data(#"{"id":"11111111-1111-1111-1111-111111111111","kind":"text","text":"hello","date":770000000,"pinned":false,"sourceApp":"Notes"}"#.utf8))
        #expect(earlier.sourceBundleID == nil, "a copy saved by an earlier Floe still reads")
    }

    @Test func anAppIsListedOnceAndNamedWhileItIsInstalled() {
        var list = ClipboardExclusions.adding("com.example.Bank", to: [])
        list = ClipboardExclusions.adding("COM.EXAMPLE.BANK", to: list)
        list = ClipboardExclusions.adding(nil, to: list)
        list = ClipboardExclusions.adding("", to: list)
        #expect(list == ["com.example.Bank"])
        #expect(ClipboardExclusions.removing("com.example.bank", from: list + ["org.other"]) == ["org.other"])
        #expect(ClipboardExclusions.name(of: "com.example.Bank") { _ in URL(fileURLWithPath: "/Applications/Bank.app") } == "Bank")
        #expect(ClipboardExclusions.name(of: "com.example.Gone") { _ in nil } == "com.example.Gone")
    }

    @Test func theExcludedAppsAreKeptWithTheSettingsAndAnImportOnlyAddsToThem() throws {
        let defaults = MemoryDefaults()
        let settings = AppSettings(defaults: defaults, savesAfterEdits: false)
        #expect(settings.clipboardExcludedApps.isEmpty)
        settings.clipboardExcludedApps = ["com.example.Bank"]
        settings.save()
        #expect(AppSettings(defaults: defaults, savesAfterEdits: false).clipboardExcludedApps == ["com.example.Bank"])
        #expect(SettingsSync.thisMacOnly["clipboardExcludedApps"]?.onImport == .mayOnlyAdd, "a file never puts an app back among those saved")
        #expect(SearchIndex.clipboardEntries.map(\.id).contains("applications.clipboardExcludedApps"))
    }

    @Test func aCopysRowLeavesItsAppOutFromThenOn() throws {
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        let model = LauncherModel(settings: settings, usage: UsageStore(defaults: MemoryDefaults(), later: { _, _ in }), snapshot: CatalogSnapshot(apps: [], commands: []))
        var said: [String] = []
        model.panelHost.showHUD = { said.append($0) }
        let copy = ClipboardEntry(id: UUID(), kind: .text, text: "account 1234", date: .now, pinned: false, sourceApp: "Bank", sourceBundleID: "com.example.Bank")
        let earlier = ClipboardEntry(id: UUID(), kind: .text, text: "hello", date: .now, pinned: false, sourceApp: "Notes")
        func row(_ entry: ClipboardEntry) -> ItemAction? {
            model.rootActions(for: .clipboardEntry(entry)).compactMap(\.self).first { $0.title == "Stop Saving Copies from Bank" }
        }
        #expect(row(earlier) == nil, "a copy whose app is not known has no such row")
        try #require(row(copy)).run()
        #expect(settings.clipboardExcludedApps == ["com.example.Bank"])
        #expect(said == ["Copies from Bank are no longer saved"])
        #expect(row(copy) == nil, "an app already left out is not offered again")
    }

    @Test func aCopyBelongsToTheAppThatLeftTheFrontAfterIt() {
        let mail = CopySource(name: "Mail", bundleIdentifier: "com.apple.mail")
        var attribution = CopyAttribution()
        #expect(attribution.source(at: 7, front: mail) == mail, "no app left the front")

        attribution.appLeftFront(bank, changeCount: 7)
        #expect(attribution.source(at: 7, front: mail) == bank, "copied in Bank, read once Mail was in front")
        attribution.appLeftFront(mail, changeCount: 7)
        #expect(attribution.source(at: 7, front: bank) == bank, "the first app to leave after the copy made it")
        #expect(attribution.source(at: 8, front: mail) == mail, "a copy made since is the app in front's")
    }

    @Test func theTrackerFollowsTheFrontAppAndTheWatcherSkipsACopyMadeInAnExcludedOne() {
        let mail = CopySource(name: "Mail", bundleIdentifier: "com.apple.mail")
        var front = bank
        var count = 3
        let center = NotificationCenter()
        let tracker = CopySourceTracker(changeCount: { count }, appInFront: { front }, center: center)
        #expect(tracker.source == bank)

        count = 4
        front = mail
        tracker.frontChanged()
        #expect(tracker.source == bank, "the copy was made before Mail came to the front")
        let board = board(holding: "an account number")
        defer { board.releaseGlobally() }
        if case .skipped = ClipboardCapture.reading(board, from: tracker.source, excluding: ["com.example.bank"]) {} else {
            Issue.record("a copy made in an excluded app is skipped after the app left the front")
        }

        count = 5
        #expect(tracker.source == mail)
    }
}
