//
//  ScreenshotsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import CryptoKit
@testable import Floe
import Foundation
import Testing
import ThawUI
import UniformTypeIdentifiers

private nonisolated func shot(_ name: String, at seconds: TimeInterval, in folder: String = "/Users/me/Desktop") -> Screenshot {
    Screenshot(url: URL(fileURLWithPath: "\(folder)/\(name).png"), taken: Date(timeIntervalSince1970: seconds), modified: Date(timeIntervalSince1970: seconds))
}

struct ScreenshotsTests {
    @Test func screenshotsFoundTwiceAreListedOnceNewestFirst() {
        let old = shot("Screenshot 1", at: 10)
        let new = shot("Screenshot 2", at: 20)
        let other = shot("CleanShot 1", at: 15, in: "/Users/me/Pictures/CleanShot")
        let merged = Screenshots.merged([[old, new], [other, new]])
        #expect(merged.map(\.name) == ["Screenshot 2", "CleanShot 1", "Screenshot 1"])
    }

    @Test func foldersReadATildeAsHomeAndDropBlanksAndRepeats() {
        let folders = Screenshots.folders(["~/Pictures/Shots", " ", "/Users/me/Pictures/Shots/", "/tmp/a/../b", "~"], home: "/Users/me")
        #expect(folders.map(\.path) == ["/Users/me/Pictures/Shots", "/tmp/b", "/Users/me"])
    }

    @Test func everyWordMustBeInTheNameOrTheTextIgnoringCaseAndAccents() {
        let words = Screenshots.words(of: "INVOICE café")
        #expect(words == ["invoice", "cafe"])
        #expect(Screenshots.matches(haystack: Screenshots.haystack(name: "Invoice March", text: "Total at Café Luna"), words: words))
        #expect(!Screenshots.matches(haystack: Screenshots.haystack(name: "Invoice March", text: nil), words: words), "the name alone lacks café")
        #expect(Screenshots.matches(haystack: Screenshots.haystack(name: "Invoice", text: nil), words: []), "no words match everything")
        #expect(Screenshots.words(of: "  ").isEmpty)
    }

    @Test func theExcerptIsTheLineHoldingAWordTheNameLacks() {
        let text = "Build log\n  Error: disk full  \nDone"
        #expect(Screenshots.excerpt(of: text, name: "Screenshot", words: ["error"]) == "Error: disk full")
        #expect(Screenshots.excerpt(of: text, name: "error report", words: ["error"]) == nil, "the name already says it")
        #expect(Screenshots.excerpt(of: text, name: "Screenshot", words: ["missing"]) == nil)
    }

    @Test func picturesAreTheOnlyFilesAFolderOffers() {
        #expect(Screenshots.isImage(URL(fileURLWithPath: "/a/Shot.PNG")))
        #expect(Screenshots.isImage(URL(fileURLWithPath: "/a/Shot.heic")))
        #expect(!Screenshots.isImage(URL(fileURLWithPath: "/a/notes.txt")))
        #expect(!Screenshots.isImage(URL(fileURLWithPath: "/a/clip.mov")))
    }

    @Test func theArrowsMoveAcrossAGridAndDownItsColumns() {
        // Ten screenshots, four to a row: 0-3, 4-7, 8-9.
        #expect(Screenshots.moved(5, .right, count: 10, perRow: 4) == 6)
        #expect(Screenshots.moved(5, .left, count: 10, perRow: 4) == 4)
        #expect(Screenshots.moved(5, .down, count: 10, perRow: 4) == 9)
        #expect(Screenshots.moved(6, .down, count: 10, perRow: 4) == 9, "below the last row is the last screenshot")
        #expect(Screenshots.moved(5, .up, count: 10, perRow: 4) == 1)
        #expect(Screenshots.moved(2, .up, count: 10, perRow: 4) == 2, "the top row stays where it is")
        #expect(Screenshots.moved(0, .left, count: 10, perRow: 4) == 0)
        #expect(Screenshots.moved(9, .right, count: 10, perRow: 4) == 9)
        #expect(Screenshots.moved(5, .first, count: 10, perRow: 4) == 0)
        #expect(Screenshots.moved(5, .last, count: 10, perRow: 4) == 9)
        #expect(Screenshots.moved(1, .pageDown, count: 30, perRow: 4) == 17)
        #expect(Screenshots.moved(17, .pageUp, count: 30, perRow: 4) == 1)
    }

    /// Select Next and Select Previous act as ↓ and ↑, as in an extension's grid, and arrows switched off on the
    /// Keyboard page no longer move up or down.
    @MainActor
    @Test func theKeysFromSettingsMoveUpAndDown() {
        var choices = PanelKeyChoices()
        choices.set(KeyCombination(key: .j, modifiers: .control), for: .selectNext)
        choices.set(KeyCombination(key: .k, modifiers: .control), for: .selectPrevious)
        var keys = PanelKeyMap(choices: choices)
        #expect(Screenshots.move(38, .control, keys: keys) == .down)
        #expect(Screenshots.move(40, .control, keys: keys) == .up)
        #expect(Screenshots.move(125, [], keys: keys) == .down)
        #expect(Screenshots.move(125, .command, keys: keys) == nil, "⌘↓ is left to the field")
        #expect(Screenshots.move(38, [], keys: keys) == nil, "a plain J types")
        choices.setUsesArrows(false)
        keys = PanelKeyMap(choices: choices)
        #expect(Screenshots.move(125, [], keys: keys) == nil)
        #expect(Screenshots.move(126, [], keys: keys) == nil)
        #expect(Screenshots.move(124, [], keys: keys) == .right, "← and → step through the grid, as in an extension's")
        #expect(Screenshots.move(121, [], keys: keys) == .pageDown)
    }

    @Test func inAListOnlyUpAndDownMove() {
        #expect(Screenshots.moved(3, .down, count: 10, perRow: 1) == 4)
        #expect(Screenshots.moved(3, .up, count: 10, perRow: 1) == 2)
        #expect(Screenshots.moved(3, .left, count: 10, perRow: 1) == 3)
        #expect(Screenshots.moved(3, .right, count: 10, perRow: 1) == 3)
        #expect(Screenshots.moved(0, .up, count: 10, perRow: 1) == 0)
        #expect(Screenshots.moved(4, .down, count: 0, perRow: 1) == 0, "nothing to select")
    }

    @Test func theKeysThatMoveAreTheArrowsAndThePageKeys() {
        #expect(Screenshots.move(123) == .left)
        #expect(Screenshots.move(124) == .right)
        #expect(Screenshots.move(125) == .down)
        #expect(Screenshots.move(126) == .up)
        #expect(Screenshots.move(115) == .first)
        #expect(Screenshots.move(119) == .last)
        #expect(Screenshots.move(116) == .pageUp)
        #expect(Screenshots.move(121) == .pageDown)
        #expect(Screenshots.move(36) == nil)
    }

    @Test func aRowHoldsAsManyTilesAsFitAndAtLeastOne() {
        #expect(Screenshots.perRow(width: 700, tile: 160, spacing: 10) == 4)
        #expect(Screenshots.perRow(width: 690, tile: 160, spacing: 10) == 4)
        #expect(Screenshots.perRow(width: 669, tile: 160, spacing: 10) == 3)
        #expect(Screenshots.perRow(width: 50, tile: 160, spacing: 10) == 1)
    }

    @Test func theLayoutSwitchesBetweenItsTwoKinds() {
        #expect(ScreenshotLayout.grid.other == .list)
        #expect(ScreenshotLayout.list.other == .grid)
    }
}

struct ScreenshotFolderTests {
    @Test func aFolderOffersThePicturesRightInsideIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-shots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Older"), withIntermediateDirectories: true)
        for name in ["CleanShot 1.png", "Shot.jpg", "notes.txt", ".hidden.png", "Older/Inside.png"] {
            try Data([0]).write(to: folder.appendingPathComponent(name))
        }
        let found = ScreenshotLibrary.pictures(in: folder).map(\.url.lastPathComponent).sorted()
        #expect(found == ["CleanShot 1.png", "Shot.jpg"])
        #expect(ScreenshotLibrary.pictures(in: folder.appendingPathComponent("Gone")).isEmpty)
    }

    @Test func aFileThatIsNoPictureHasNoText() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-shot-\(UUID().uuidString).png")
        try? Data("not a picture".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(await ScreenshotLibrary.text(in: file).isEmpty)
        #expect(await ScreenshotLibrary.png(of: file.deletingPathExtension().appendingPathExtension("jpg")) == nil)
    }

    @Test func theTextAndCodesInAPictureAreRead() async throws {
        let text = "https://github.com/thaw-app/Floe"
        let code = try #require(ScreenTools.qrCode(for: text))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-shot-\(UUID().uuidString).png")
        try #require(ScreenTools.png(code)).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(await ScreenshotLibrary.text(in: file) == text)
    }

    @Test func aPictureThatIsNoPNGIsMadeOne() async throws {
        let code = try #require(ScreenTools.qrCode(for: "Floe"))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-shot-\(UUID().uuidString).tiff")
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, code, nil)
        try #require(CGImageDestinationFinalize(destination))
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(await ScreenshotLibrary.png(of: file)?.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func theNewestScreenshotOutsideLibraryAndHiddenFoldersIsTheLatest() {
        let found = [
            shot("In Library", at: 5, in: "/Users/me/Library/Caches/App"),
            shot("Hidden", at: 4, in: "/Users/me/.trash"),
            shot("Desk", at: 3),
            shot("Older", at: 2),
        ]
        #expect(ScreenshotLibrary.kept(found, home: "/Users/me", limit: 1).map(\.name) == ["Desk"], "the limit counts only those kept")
        #expect(ScreenshotLibrary.kept(found, home: "/Users/me", limit: 10).map(\.name) == ["Desk", "Older"])
    }

    @Test func theFoldersAddedAreSearchedWithWhatSpotlightMarks() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-shots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([0]).write(to: folder.appendingPathComponent("CleanShot 1.png"))
        let marked = shot("Desk", at: 3)
        let found = await ScreenshotLibrary.find(in: [folder]) { [marked] }
        #expect(found.contains { $0.url.lastPathComponent == "CleanShot 1.png" })
        #expect(found.contains { $0.url == marked.url })
    }

    @MainActor
    @Test func aCopyPutsTheFileAndThePictureOnThePasteboard() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("floe-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let url = URL(fileURLWithPath: "/Users/me/Desktop/Shot.png")
        #expect(ScreenshotLibrary.copy(url, png: Data([1, 2]), to: board))
        let item = try #require(board.pasteboardItems?.first)
        #expect(item.string(forType: .fileURL) == url.absoluteString)
        #expect(item.data(forType: .png) == Data([1, 2]))
        #expect(ScreenshotLibrary.copy(url, png: nil, to: board))
        #expect(board.pasteboardItems?.first?.data(forType: .png) == nil, "a copy without a picture replaces the one before")
    }

    @Test func theSaveLocationIsTheOneChosenOrTheDesktop() throws {
        let domain = "app.thaw.floe.tests.screencapture-\(UUID().uuidString)"
        defer {
            CFPreferencesSetAppValue("location" as CFString, nil, domain as CFString)
            CFPreferencesAppSynchronize(domain as CFString)
            let preferences = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/\(domain).plist")
            try? FileManager.default.removeItem(at: preferences)
        }
        #expect(ScreenshotLocation.current(home: "/Users/me", domain: domain).path == "/Users/me/Desktop")
        let chosen = FileManager.default.temporaryDirectory.appendingPathComponent("floe-shots-\(UUID().uuidString)")
        ScreenshotLocation.set(chosen, domain: domain)
        #expect(ScreenshotLocation.current(home: "/Users/me", domain: domain).path == chosen.path)
    }

    @Test func aPNGIsPastedAsItIs() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-shot-\(UUID().uuidString).png")
        let bytes = Data([0x89, 0x50, 0x4E, 0x47])
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(await ScreenshotLibrary.png(of: file) == bytes)
    }
}

struct ScreenshotTextStoreTests {
    private func file() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("floe-text-\(UUID().uuidString)/\(ScreenshotTextStore.fileName)")
    }

    @Test func whatWasReadIsKeptForTheNextShowing() async {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let one = shot("one", at: 1)
        let two = shot("two", at: 2)
        let store = ScreenshotTextStore(file: file)
        #expect(await store.unread([one, two]) == [one, two])
        await store.record("hello", for: one)
        await store.save(keeping: [one, two])

        let later = ScreenshotTextStore(file: file)
        #expect(await later.texts(for: [one, two]) == [one.id: "hello"])
        #expect(await later.unread([one, two]) == [two])
    }

    @Test func aScreenshotChangedSinceIsReadAgain() async {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var one = shot("one", at: 1)
        let store = ScreenshotTextStore(file: file)
        await store.record("old", for: one)
        one.modified = Date(timeIntervalSince1970: 99)
        #expect(await store.texts(for: [one]).isEmpty)
        #expect(await store.unread([one]) == [one])
    }

    @Test func savingDropsScreenshotsThatAreGoneAndKeepsWhatAnotherShowingSaved() async {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let one = shot("one", at: 1)
        let two = shot("two", at: 2)
        let gone = shot("gone", at: 3)
        let first = ScreenshotTextStore(file: file)
        let second = ScreenshotTextStore(file: file)
        _ = await second.texts(for: [two])
        await first.record("one", for: one)
        await first.record("gone", for: gone)
        await first.save(keeping: [one, two])
        await second.record("two", for: two)
        await second.save(keeping: [one, two])
        #expect(await ScreenshotTextStore(file: file).texts(for: [one, two, gone]) == [one.id: "one", two.id: "two"])
    }

    @Test func aScreenshotThatIsGoneIsDroppedEvenWhenNothingNewWasRead() async {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let one = shot("one", at: 1)
        let gone = shot("gone", at: 2)
        let store = ScreenshotTextStore(file: file)
        await store.record("one", for: one)
        await store.record("gone", for: gone)
        await store.save(keeping: [one, gone])
        let later = ScreenshotTextStore(file: file)
        await later.save(keeping: [one])
        #expect(await ScreenshotTextStore(file: file).texts(for: [one, gone]) == [one.id: "one"])
    }

    @Test func anOlderSearchKeepsAScreenshotFoundSinceWhoseFileIsThere() async throws {
        let file = file()
        let folder = file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fresh = Screenshot(url: folder.appendingPathComponent("fresh.png"), taken: Date(timeIntervalSince1970: 9), modified: Date(timeIntervalSince1970: 9))
        try Data([0]).write(to: fresh.url)
        let one = shot("one", at: 1)
        let older = ScreenshotTextStore(file: file)
        _ = await older.texts(for: [one])
        let newer = ScreenshotTextStore(file: file)
        await newer.record("new", for: fresh)
        await newer.save(keeping: [one, fresh])
        await older.record("one", for: one)
        await older.save(keeping: [one])
        #expect(await ScreenshotTextStore(file: file).texts(for: [one, fresh]) == [one.id: "one", fresh.id: "new"])
    }

    @Test func theFileIsSealedAndOnlyItsOwnerCanReadIt() async throws {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let seal = ClipboardSeal(key: SymmetricKey(size: .bits256))
        let one = shot("one", at: 1)
        let store = ScreenshotTextStore(file: file, seal: seal)
        await store.record("Password: hunter2", for: one)
        await store.save(keeping: [one])
        let data = try Data(contentsOf: file)
        #expect(data.starts(with: ClipboardSeal.marker))
        #expect(!String(decoding: data, as: UTF8.self).contains("hunter2"))
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        #expect(await ScreenshotTextStore(file: file, seal: seal).texts(for: [one]) == [one.id: "Password: hunter2"])
        let otherKey = ClipboardSeal(key: SymmetricKey(size: .bits256))
        #expect(await ScreenshotTextStore(file: file, seal: otherKey).texts(for: [one]).isEmpty, "another key opens nothing")
    }

    @Test func nothingIsWrittenWhileTheKeychainGivesNoKey() async {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let one = shot("one", at: 1)
        let plain = ScreenshotTextStore(file: file, seal: ClipboardSeal(key: nil))
        await plain.record("from before", for: one)
        await plain.save(keeping: [one])
        #expect(FileManager.default.fileExists(atPath: file.path))
        let store = ScreenshotTextStore(file: file, seal: .unavailable)
        await store.record("secret", for: one)
        await store.save(keeping: [one])
        #expect(!FileManager.default.fileExists(atPath: file.path), "and a plain file from before is not left behind")
    }

    @Test func nothingIsWrittenWhenNothingWasRead() async {
        let file = file()
        let store = ScreenshotTextStore(file: file)
        _ = await store.texts(for: [shot("one", at: 1)])
        await store.save(keeping: [])
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func forgettingDeletesWhatWasRead() async {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let one = shot("one", at: 1)
        let store = ScreenshotTextStore(file: file)
        await store.record("secret", for: one)
        await store.save(keeping: [one])
        #expect(FileManager.default.fileExists(atPath: file.path))
        await store.forget()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(await store.texts(for: [one]).isEmpty)
        await store.record("read after", for: one)
        await store.save(keeping: [one])
        #expect(!FileManager.default.fileExists(atPath: file.path), "a search still reading when it was forgotten")
    }
}

@MainActor struct ScreenshotFeatureTests {
    private let one = Screenshot(url: URL(fileURLWithPath: "/Users/me/Desktop/one.png"), taken: Date(timeIntervalSince1970: 1), modified: Date(timeIntervalSince1970: 1))

    private func file() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("floe-text-\(UUID().uuidString)/\(ScreenshotTextStore.fileName)")
    }

    @Test func turningReadingOffDeletesWhatWasReadAndStopsASearchStillReading() async throws {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let settings = AppSettings(defaults: MemoryDefaults())
        let feature = ScreenshotFeature(settings: settings, file: file)
        let reading = try #require(feature.store)
        await reading.record("secret", for: one)
        await reading.save(keeping: [one])

        settings.readsScreenshotText = false
        #expect(feature.store == nil)
        await feature.forgetting?.value
        #expect(!FileManager.default.fileExists(atPath: file.path))
        await reading.record("late", for: one)
        await reading.save(keeping: [one])
        #expect(!FileManager.default.fileExists(atPath: file.path))

        settings.readsScreenshotText = true
        #expect(feature.store.map { $0 !== reading } == true, "a new store, which the old search cannot reach")
    }

    @Test func pasteLatestOnlyCopiesWhenAnotherAppCameToTheFrontOrTheLauncherOpened() async {
        let pasted = CallLog()
        let front = CallLog()
        var said: [String] = []
        var environment = ScreenshotFeature.Environment()
        let shot = one
        environment.latest = { _ in shot }
        environment.pasting.png = { _ in nil }
        environment.pasting.write = { url, _ in
            pasted.note(url.lastPathComponent)
            return true
        }
        environment.pasting.canPasteDirectly = { true }
        environment.pasting.pressPaste = { pasted.note("⌘V") }
        environment.pasting.frontApp = { front.all.isEmpty ? 1 : 2 }
        let feature = ScreenshotFeature(settings: AppSettings(defaults: MemoryDefaults()), file: file(), environment: environment)
        feature.host.showHUD = { said.append($0) }
        feature.host.dismiss = { pasted.note("dismiss") }

        feature.pasteLatest()
        front.note("another app")
        await feature.pasting?.value
        #expect(pasted.all == ["one.png"], "copied, and neither the panel closed nor Command-V pressed")
        #expect(said == ["Copied. Press ⌘V to paste."])

        let opened = ScreenshotFeature(settings: AppSettings(defaults: MemoryDefaults()), file: file(), environment: {
            var same = environment
            same.pasting.frontApp = { 1 }
            return same
        }())
        opened.host.showHUD = { said.append($0) }
        opened.host.dismiss = { pasted.note("dismiss") }
        opened.host.isPanelShown = { true }
        opened.pasteLatest()
        await opened.pasting?.value
        #expect(pasted.all == ["one.png", "one.png"], "the launcher opened since is left as it is")
    }

    @Test func turningReadingOffStopsTheSearchOnScreenAndLetsGoOfWhatItRead() async throws {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let settings = AppSettings(defaults: MemoryDefaults())
        var environment = ScreenshotFeature.Environment()
        let shot = one
        environment.search.find = { _ in [shot] }
        environment.search.readText = { _ in "Total 31.00" }
        environment.search.defaults = MemoryDefaults()
        let feature = ScreenshotFeature(settings: settings, file: file, environment: environment)
        let search = feature.newSearch()
        search.load()
        await search.loading?.value
        await search.reading?.value
        #expect(search.text(of: one) == "Total 31.00")

        settings.readsScreenshotText = false
        #expect(search.text(of: one) == nil)
        #expect(search.unread == 0)
        #expect(!search.actions(for: one).compactMap(\.self).contains { $0.title == "Copy Text in Screenshot" })
        search.query = "total"
        #expect(search.results.isEmpty, "only names are searched now")
        search.query = "one"
        #expect(search.results == [one])
    }

    @Test func aNewSearchLooksInTheFoldersAddedAndKeepsTheTextOnlyWhileReadingIsOn() async throws {
        let file = file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.screenshotFolders = ["/Users/me/Pictures/CleanShot"]
        var environment = ScreenshotFeature.Environment()
        environment.search.find = { folders in
            folders.map { Screenshot(url: $0.appendingPathComponent("one.png"), taken: Date(timeIntervalSince1970: 1), modified: Date(timeIntervalSince1970: 1)) }
        }
        environment.search.readText = { _ in "Total 31.00" }
        let feature = ScreenshotFeature(settings: settings, file: file, environment: environment)

        let reading = feature.newSearch()
        reading.load()
        await reading.loading?.value
        await reading.reading?.value
        let found = try #require(reading.results.first)
        #expect(found.url.path == "/Users/me/Pictures/CleanShot/one.png")
        #expect(reading.text(of: found) == "Total 31.00")

        settings.readsScreenshotText = false
        await feature.forgetting?.value
        let named = feature.newSearch()
        named.load()
        await named.loading?.value
        await named.reading?.value
        #expect(named.results == [found])
        #expect(named.text(of: found) == nil, "with reading off only names are searched")
    }

    @Test func pasteLatestPastesTheNewestOrSaysThereIsNone() async {
        var pasted: [String] = []
        var said: [String] = []
        var environment = ScreenshotFeature.Environment()
        environment.latest = { _ in nil }
        environment.pasting.png = { _ in nil }
        environment.pasting.write = { url, _ in
            pasted.append(url.lastPathComponent)
            return true
        }
        environment.pasting.canPasteDirectly = { true }
        environment.pasting.pressPaste = { pasted.append("⌘V") }
        environment.pasting.frontApp = { 1 }
        let empty = ScreenshotFeature(settings: AppSettings(defaults: MemoryDefaults()), file: file(), environment: environment)
        empty.host.showHUD = { said.append($0) }
        empty.pasteLatest()
        await empty.pasting?.value
        #expect(said == ["No screenshots found"])
        #expect(pasted.isEmpty)

        let shot = one
        environment.latest = { _ in shot }
        let feature = ScreenshotFeature(settings: AppSettings(defaults: MemoryDefaults()), file: file(), environment: environment)
        feature.pasteLatest()
        await feature.pasting?.value
        #expect(pasted == ["one.png", "⌘V"])
    }
}
