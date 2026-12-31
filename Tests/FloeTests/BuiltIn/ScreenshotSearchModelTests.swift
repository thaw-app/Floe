//
//  ScreenshotSearchModelTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing
import ThawUI

private nonisolated enum Shots {
    static func shot(_ name: String, at seconds: TimeInterval) -> Screenshot {
        Screenshot(url: URL(fileURLWithPath: "/Users/me/Desktop/\(name).png"), taken: Date(timeIntervalSince1970: seconds), modified: Date(timeIntervalSince1970: seconds))
    }

    static let receipt = shot("Screenshot receipt", at: 30)
    static let error = shot("Screenshot 2", at: 20)
    static let empty = shot("Screenshot 1", at: 10)
    static let all = [receipt, error, empty]
    static let texts = [receipt.url: "Total 31.00\nCafé Luna", error.url: "Fatal error: disk full", empty.url: ""]
}

@MainActor
struct ScreenshotSearchModelTests {
    private let defaults: UserDefaults

    init() throws {
        let suite = "floe-screenshots-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    private func environment(reads: CallLog = CallLog(), copies: CallLog = CallLog(), canPaste: Bool = true) -> ScreenshotSearchModel.Environment {
        var environment = ScreenshotSearchModel.Environment()
        environment.find = { _ in Shots.all }
        environment.readText = { url in
            reads.note(url.lastPathComponent)
            return Shots.texts[url] ?? ""
        }
        environment.pasting.png = { _ in Data([1]) }
        environment.pasting.write = { url, png in
            copies.note("\(url.lastPathComponent) \(png?.count ?? 0)")
            return true
        }
        environment.copyText = { copies.note("text: \($0)") }
        environment.pasting.canPasteDirectly = { canPaste }
        environment.pasting.pressPaste = { copies.note("⌘V") }
        environment.defaults = defaults
        return environment
    }

    private func loaded(_ environment: ScreenshotSearchModel.Environment, reading: Bool = true) async -> (ScreenshotSearchModel, URL) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-text-\(UUID().uuidString).json")
        let model = ScreenshotSearchModel(folders: [], store: reading ? ScreenshotTextStore(file: file) : nil, environment: environment)
        model.load()
        await model.loading?.value
        await model.reading?.value
        return (model, file)
    }

    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code
        ))
    }

    @Test func theScreenshotsAreListedNewestFirstAndTheirTextIsReadOnce() async {
        let reads = CallLog()
        let (model, file) = await loaded(environment(reads: reads))
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(model.results == Shots.all)
        #expect(!model.isLoading)
        #expect(model.unread == 0)
        #expect(reads.all == ["Screenshot receipt.png", "Screenshot 2.png", "Screenshot 1.png"])

        let again = ScreenshotSearchModel(folders: [], store: ScreenshotTextStore(file: file), environment: environment(reads: reads))
        again.load()
        await again.loading?.value
        await again.reading?.value
        #expect(reads.all.count == 3, "the next showing reads nothing again")
        #expect(again.text(of: Shots.error) == "Fatal error: disk full")
    }

    @Test func aQueryFindsScreenshotsByTheTextInThem() async {
        let (model, file) = await loaded(environment())
        defer { try? FileManager.default.removeItem(at: file) }
        model.query = "cafe"
        #expect(model.results == [Shots.receipt])
        #expect(model.excerpt(of: Shots.receipt) == "Café Luna")
        model.query = "screenshot 2"
        #expect(model.results == [Shots.error])
        #expect(model.excerpt(of: Shots.error) == nil, "the name holds every word")
    }

    @Test func aQueryCanAskForTheNameTheTextOrTheDayAlone() async {
        var environment = environment()
        environment.now = { Date(timeIntervalSince1970: 86400 + 25) }
        let (model, file) = await loaded(environment)
        defer { try? FileManager.default.removeItem(at: file) }
        model.query = "name:receipt"
        #expect(model.results == [Shots.receipt])
        model.query = "text:screenshot"
        #expect(model.results.isEmpty, "only their names say screenshot")
        model.query = "screenshot text:fatal"
        #expect(model.results == [Shots.error])
        #expect(model.excerpt(of: Shots.error) == "Fatal error: disk full")
        model.query = "date:yesterday"
        #expect(model.results == Shots.all)
        model.query = "date:yesterday text:error"
        #expect(model.results == [Shots.error])
        model.query = "date:today"
        #expect(model.results.isEmpty)
        #expect(model.emptiness == .noMatch)
        model.query = "date:tod"
        #expect(model.results == Shots.all, "a day still being typed is not held against them")
    }

    @Test func withReadingOffOnlyNamesAreSearched() async {
        let reads = CallLog()
        let (model, _) = await loaded(environment(reads: reads), reading: false)
        #expect(reads.all.isEmpty)
        model.query = "fatal"
        #expect(model.results.isEmpty)
        #expect(!model.actions(for: Shots.error).compactMap(\.self).contains { $0.title == "Copy Text in Screenshot" })
    }

    @Test func anEmptyViewSaysWhetherItIsFindingStillReadingOrFoundNothing() async throws {
        var slow = environment()
        slow.readText = { _ in
            try? await Task.sleep(for: .seconds(30))
            return ""
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-text-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let model = ScreenshotSearchModel(folders: [], store: ScreenshotTextStore(file: file), environment: slow)
        model.load()
        #expect(model.emptiness == .finding)
        await model.loading?.value
        #expect(model.emptiness == nil)
        for _ in 0 ..< 200 where model.unread == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        model.query = "invoice"
        #expect(model.emptiness == .stillReading)
        model.cancel()
        await model.reading?.value
        #expect(model.emptiness == .noMatch)
        model.query = ""
        #expect(model.emptiness == nil)
    }

    @Test func theLayoutIsKeptForTheNextShowing() {
        let model = ScreenshotSearchModel(folders: [], store: nil, environment: environment())
        #expect(model.layout == .grid)
        model.toggleLayout()
        #expect(model.layout == .list)
        #expect(ScreenshotSearchModel(folders: [], store: nil, environment: environment()).layout == .list)
    }

    @Test func commandWithPlusAndMinusResizeTheGridAndTheSizeIsKept() throws {
        let model = ScreenshotSearchModel(folders: [], store: nil, environment: environment())
        #expect(model.tileSize == ScreenshotTileSize.standard)
        #expect(try model.handleKey(key(24, [.command, .shift]), [.command, .shift]), "plus is typed with Shift on most layouts")
        #expect(model.tileSize == 200)
        #expect(try model.handleKey(key(27, .command), .command))
        #expect(try model.handleKey(key(27, .command), .command))
        #expect(model.tileSize == 120)
        #expect(ScreenshotSearchModel(folders: [], store: nil, environment: environment()).tileSize == 120)
        #expect(try model.handleKey(key(29, .command), .command), "zero is the size they start at")
        #expect(model.tileSize == ScreenshotTileSize.standard)
        #expect(try model.handleKey(key(27, .command), .command))
        #expect(try !model.handleKey(key(24), []), "without Command the key is typed into the search")
        model.layout = .list
        #expect(try !model.handleKey(key(24, .command), .command), "the list has no thumbnails to resize")
        #expect(model.tileSize == 120)
    }

    @Test func theSizeStepsBetweenItsChoicesAndStopsAtTheEnds() {
        #expect(ScreenshotTileSize.stepped(from: 160, larger: true) == 200)
        #expect(ScreenshotTileSize.stepped(from: 160, larger: false) == 120)
        #expect(ScreenshotTileSize.stepped(from: 120, larger: false) == 120)
        #expect(ScreenshotTileSize.stepped(from: 260, larger: true) == 260)
        #expect(ScreenshotTileSize.kept(0) == 160, "nothing was kept yet")
        #expect(ScreenshotTileSize.kept(200) == 200)
        #expect(ScreenshotTileSize.kept(173) == 160, "a size that is not a choice")
    }

    @Test func theArrowsMoveAcrossTheGridAndLeftAndRightStayWithTheFieldInTheList() async throws {
        let (model, _) = await loaded(environment(), reading: false)
        model.perRow = 2
        #expect(try model.handleKey(key(124), []))
        #expect(model.selection == 1)
        #expect(try model.handleKey(key(125), []))
        #expect(model.selection == 2)
        model.layout = .list
        #expect(try !model.handleKey(key(123), []), "Left moves the cursor in the search field")
        #expect(try model.handleKey(key(126), []))
        #expect(model.selection == 1)
    }

    @Test func leavingTheViewStopsAPasteNotMadeYet() async throws {
        let copies = CallLog()
        let started = CallLog()
        var slow = environment(copies: copies)
        slow.pasting.png = { _ in
            started.note("converting")
            try? await Task.sleep(for: .seconds(30))
            return Data([1])
        }
        let model = ScreenshotSearchModel(folders: [], store: nil, environment: slow)
        model.host.dismiss = { copies.note("dismiss") }
        model.paste(Shots.receipt)
        let pasting = try #require(model.pasting)
        for _ in 0 ..< 200 where started.all.isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(started.all == ["converting"])
        model.cancel()
        await pasting.value
        #expect(copies.all.isEmpty, "nothing copied, the panel left alone and no Command-V")
    }

    @Test func copyTextGivesUpItsKeyToAFileRowTheUserGaveIt() throws {
        let model = ScreenshotSearchModel(folders: [], store: ScreenshotTextStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("floe-text-\(UUID().uuidString).json")), environment: environment())
        #expect(model.copyTextKeys(for: Shots.receipt) == ScreenshotSearchModel.copyTextKeys)
        var files = KindActions()
        files.shortcuts = [.copyPath: ScreenshotSearchModel.copyTextKeys]
        let actions = AlternativeActions()
        actions.kindOf = { _ in .file }
        actions.host = AlternativeActions.Host(choices: { [SubjectKind.file.rawValue: files] })
        model.alternatives = actions
        #expect(model.copyTextKeys(for: Shots.receipt) == nil)
        let row = try #require(model.actions(for: Shots.receipt).compactMap(\.self).first { $0.title == "Copy Text in Screenshot" })
        #expect(row.shortcut == nil, "the Actions menu shows the key on Copy Path, which it runs")
    }

    /// Settings synced from two Macs can give a row and Select Next the same keys. The row wins, as in the search.
    @Test func aRowsKeysComeBeforeTheSameKeysRecordedToMove() async throws {
        let (model, file) = await loaded(environment())
        defer { try? FileManager.default.removeItem(at: file) }
        let commandShiftJ = KeyCombination(key: .j, modifiers: [.command, .shift])
        let upload = ScriptCommand(
            file: URL(fileURLWithPath: "/tmp/upload.sh"), title: "Upload", packageName: nil, mode: .silent,
            needsConfirmation: false, icon: nil, arguments: [], subjects: [.file]
        )
        var files = KindActions()
        files.shortcuts = [upload.actionID: commandShiftJ]
        let ran = CallLog()
        let actions = AlternativeActions()
        actions.kindOf = { _ in .file }
        actions.host = AlternativeActions.Host(choices: { [SubjectKind.file.rawValue: files] }, scripts: { [upload] }, runScript: { script, _, _ in ran.note(script.title) })
        model.alternatives = actions
        var choices = PanelKeyChoices()
        choices.set(commandShiftJ, for: .selectNext)
        model.host.panelKeys = { PanelKeyMap(choices: choices) }
        #expect(try model.handleKey(key(38, [.command, .shift]), [.command, .shift]))
        #expect(ran.all == ["Upload"])
        #expect(model.selection == 0, "the selection stays on the screenshot the row ran on")
    }

    @Test func spaceShowsTheSelectedScreenshotInQuickLookOnceTheArrowsMoved() async throws {
        let previewed = CallLog()
        var looking = environment()
        looking.preview = { previewed.note($0.lastPathComponent) }
        let (model, _) = await loaded(looking, reading: false)
        model.perRow = 2
        #expect(try !model.handleKey(key(49), []), "Space types in the field until the arrows moved")
        #expect(try model.handleKey(key(124), []))
        #expect(try model.handleKey(key(49), []))
        #expect(previewed.all == ["Screenshot 2.png"])
    }

    @Test func aPasteGoesIntoTheAppInFrontAfterThePanelGoes() async {
        let copies = CallLog()
        var host = ModeHost()
        host.dismiss = { copies.note("dismiss") }
        await environment(copies: copies).pasting.paste(Shots.receipt.url, host: host)
        #expect(copies.all == ["Screenshot receipt.png 1", "dismiss", "⌘V"])
    }

    @Test func withoutAccessibilityThePasteIsLeftOnTheClipboard() async {
        let copies = CallLog()
        var said: [String] = []
        var host = ModeHost()
        host.showHUD = { said.append($0) }
        await environment(copies: copies, canPaste: false).pasting.paste(Shots.receipt.url, host: host)
        #expect(copies.all == ["Screenshot receipt.png 1"])
        #expect(said == ["Copied. Press ⌘V to paste."])
    }

    @Test func copyingTheTextSaysWhenThereIsNone() async {
        let copies = CallLog()
        let (model, file) = await loaded(environment(copies: copies))
        defer { try? FileManager.default.removeItem(at: file) }
        var said: [String] = []
        model.host.showHUD = { said.append($0) }
        model.copyText(of: Shots.error)
        model.copyText(of: Shots.empty)
        model.copyText(of: Shots.shot("never read", at: 0))
        #expect(copies.all == ["text: Fatal error: disk full"])
        #expect(said.count == 3)
        #expect(said[1] == "No text was found in this screenshot")
        #expect(said[2] == "The text in this screenshot hasn't been read yet")
    }

    @Test func escapeClearsTheQueryFirstAndOnlyThenLeaves() throws {
        let model = ScreenshotSearchModel(folders: [], store: nil, environment: environment())
        var closed = 0
        model.host.close = { closed += 1 }
        model.query = "receipt"
        #expect(try model.handleKey(key(53), []))
        #expect(model.query.isEmpty)
        #expect(closed == 0)
        #expect(try model.handleKey(key(53), []))
        #expect(closed == 1)
    }

    @Test func theMenuPastesAndCopiesBeforeTheFileRows() async {
        let (model, file) = await loaded(environment())
        defer { try? FileManager.default.removeItem(at: file) }
        let titles = model.actions(for: Shots.receipt).map { $0?.title }
        #expect(Array(titles.prefix(6)) == ["Paste", "Copy Screenshot", "Copy Text in Screenshot", "Pin Screenshot", "Show as List", nil])
        #expect(titles.contains("Show in Finder"))
    }

    @Test func cancellingStopsTheReadingAndKeepsWhatWasRead() async {
        let reads = CallLog()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-text-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        var environment = environment(reads: reads)
        environment.readText = { url in
            reads.note(url.lastPathComponent)
            try? await Task.sleep(for: .milliseconds(50))
            return "text"
        }
        let model = ScreenshotSearchModel(folders: [], store: ScreenshotTextStore(file: file), environment: environment)
        model.load()
        await model.loading?.value
        model.cancel()
        await model.reading?.value
        #expect(reads.all.count < Shots.all.count)
        #expect(model.unread == 0)
    }

    @Test func searchScreenshotsCanHaveAHotkey() {
        #expect(LauncherModel.hotkeyViews.map(\.id).contains(RootItem.screenshotSearchKey))
        #expect(RootItem.screenshotSearch.settingsKey == RootItem.screenshotSearchKey)
    }
}
