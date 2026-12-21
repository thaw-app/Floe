//
//  LauncherModeTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Combine
@testable import Floe
import Testing

/// A mode opened over another leaves it underneath, and leaving the one on screen shows the one under it.
@MainActor
struct LauncherModeTests {
    private func desk() -> NoteDeskModel {
        NoteDeskModel(place: .elsewhere("Notes"), store: FolderNoteStore(folder: nil))
    }

    private func asking() -> AskAIModel {
        AskAIModel(question: "q", source: nil, request: { _, _ in "" })
    }

    private func kinds(_ stack: ModeStack) -> [LauncherMode.Kind] {
        stack.modes.map(\.kind)
    }

    @Test func aModeEnteredOverAnotherLeavesItUnderneath() {
        var stack = ModeStack()
        let underneath = stack.enter(.fileSearch)
        let over = stack.enter(.clipboardHistory)
        #expect(underneath == nil && over == nil)
        #expect(stack.top?.kind == .clipboardHistory)
        let left = stack.leave(.clipboardHistory)
        #expect(left?.kind == .clipboardHistory)
        #expect(stack.top?.kind == .fileSearch)
    }

    @Test func aKindAlreadyOpenComesToTheTopAndItsEarlierShowingIsHandedBack() throws {
        var stack = ModeStack()
        let first = desk()
        let second = desk()
        _ = stack.enter(.noteDesk(first))
        _ = stack.enter(.fileSearch)
        let handed = stack.enter(.noteDesk(second))
        let replaced = try #require(handed)
        guard case let .noteDesk(handedBack) = replaced else {
            Issue.record("the earlier desk is handed back")
            return
        }
        #expect(handedBack === first)
        #expect(kinds(stack) == [.fileSearch, .noteDesk])
    }

    @Test func enteringTheModeOnScreenAgainIsNoNewShowing() {
        var stack = ModeStack()
        _ = stack.enter(.fileSearch)
        let again = stack.enter(.fileSearch)
        #expect(again == nil)
        #expect(kinds(stack) == [.fileSearch])
    }

    @Test func leavingAModeUnderneathKeepsTheOneOnScreen() {
        var stack = ModeStack()
        _ = stack.enter(.fileSearch)
        _ = stack.enter(.menuBarSearch)
        _ = stack.leave(.fileSearch)
        #expect(kinds(stack) == [.menuBarSearch])
        let absent = stack.leave(.askAI)
        #expect(absent == nil)
    }

    @Test func leavingAllHandsBackTheModeOnScreenFirst() {
        var stack = ModeStack()
        _ = stack.enter(.fileSearch)
        _ = stack.enter(.clipboardHistory)
        let all = stack.leaveAll()
        #expect(all.map(\.kind) == [.clipboardHistory, .fileSearch])
        #expect(stack.top == nil)
    }

    @Test func anAskAIConversationIsHeldWhileItIsOpenAnywhere() {
        var stack = ModeStack()
        let conversation = asking()
        _ = stack.enter(.askAI(conversation))
        _ = stack.enter(.fileSearch)
        #expect(stack.holds(conversation))
        #expect(!stack.holds(asking()))
        _ = stack.leave(.askAI)
        #expect(!stack.holds(conversation))
    }

    private let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [], sources: [])

    private func escape() throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        ))
    }

    @Test func searchScreenshotsReadsOnlyWhileItIsOnScreen() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-text-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        var environment = ScreenshotSearchModel.Environment()
        environment.find = { _ in [Screenshot(url: URL(fileURLWithPath: "/Users/me/Desktop/one.png"), taken: .distantPast, modified: .distantPast)] }
        environment.readText = { _ in
            try? await Task.sleep(for: .seconds(30))
            return ""
        }
        environment.defaults = MemoryDefaults()
        let search = ScreenshotSearchModel(folders: [], store: ScreenshotTextStore(file: file), environment: environment)
        defer { model.leaveAllModes() }
        model.enter(.screenshotSearch(search))
        search.load()
        await search.loading?.value
        let first = try #require(search.reading)

        model.enter(.clipboardHistory)
        #expect(search.isCovered)
        await first.value
        model.leave(.clipboardHistory)
        #expect(!search.isCovered)
        let resumed = try #require(search.reading, "reading goes on where it stopped")
        #expect(resumed != first)
    }

    @Test func escapeInAModeOpenedOverTheFileSearchShowsTheFileSearchAgain() throws {
        model.openFileSearch(with: "invoice")
        model.enter(.clipboardHistory)
        #expect(model.mode?.kind == .clipboardHistory)
        #expect(model.handleKey(try escape()))
        #expect(model.isSearchingFiles)
        #expect(model.fileSearch.query == "invoice", "the file search comes back as it was left")
    }

    @Test func theFileSearchShortcutOpensOverTheViewOnScreenAndEscGoesBackToIt() throws {
        model.enter(.clipboardHistory)
        model.runFromHotkey(.fileSearch)
        #expect(model.isSearchingFiles)
        #expect(model.handleKey(try escape()))
        #expect(model.mode?.kind == .clipboardHistory)
    }

    private func backspace(_ flags: NSEvent.ModifierFlags = []) throws -> Bool {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51
        ))
        return model.handlePanelKey(event, layout: .extended)
    }

    @Test func backspaceLeavesAnEmptyNotesAliasSearch() async throws {
        model.settings.notesApp = .antinote
        model.settings.aliases[RootItem.noteDeskKey] = "#"
        model.panelWillShow()
        model.query = "#"
        let desk = try #require(model.noteDesk)
        desk.query = "meeting"
        while !desk.query.isEmpty {
            try #require(try !backspace(), "the search field deletes the next character")
            desk.query.removeLast()
        }
        desk.isEditing = true
        #expect(try !backspace(), "the note editor keeps Backspace")
        desk.isEditing = false
        #expect(try !backspace(.option))
        #expect(try backspace())
        await desk.pending?.value
        #expect(model.onScreen.isRootSearch)
        #expect(model.query.isEmpty)
    }

    @Test func backspaceLeavesAnEmptyScreenshotAliasSearch() throws {
        model.features.screenshots.environment.search.find = { _ in [] }
        model.settings.shell.prefix = .greaterThan
        model.settings.aliases[RootItem.screenshotSearchKey] = "$"
        model.panelWillShow()
        model.query = "$meeting"
        let search = try #require(model.screenshotSearch)
        #expect(try !backspace())
        search.query = ""
        #expect(try !backspace(.shift))
        #expect(try backspace())
        #expect(model.onScreen.isRootSearch)
        #expect(model.query.isEmpty)
    }

    @Test func backspaceDoesNotCloseSearchesOpenedByHotkey() throws {
        model.settings.notesApp = .antinote
        model.features.screenshots.environment.search.find = { _ in [] }
        defer { model.leaveAllModes() }
        model.runFromHotkey(.noteDesk)
        #expect(model.noteDesk != nil)
        #expect(try !backspace())
        model.runFromHotkey(.screenshotSearch)
        #expect(model.screenshotSearch != nil)
        #expect(try !backspace())
    }

    @Test func theNotesAliasOpensTheDeskWithTheTypedTextAndLeavesAnEmptyRoot() {
        model.settings.notesApp = .antinote
        model.settings.aliases[RootItem.noteDeskKey] = "#"
        model.panelWillShow()
        model.query = "#Trip ideas"
        #expect(model.noteDesk?.query == "Trip ideas")
        model.closeNoteDesk()
        model.refresh()
        #expect(model.mode == nil)
        #expect(model.query.isEmpty)
    }

    @Test func anAliasWaitsForAnInputMethodToFinishComposing() throws {
        model.features.screenshots.environment.search.find = { _ in [] }
        model.features.screenshots.environment.search.defaults = MemoryDefaults()
        model.settings.aliases[RootItem.screenshotSearchKey] = "ss"
        model.panelWillShow()
        model.fieldChanged(to: "ss ni", marked: NSRange(location: 3, length: 2))
        #expect(model.screenshotSearch == nil, "the field is not taken from the input method")
        #expect(model.fieldText == "ss ")

        model.fieldChanged(to: "ss ni", marked: nil)
        let search = try #require(model.screenshotSearch, "the letters committed are the ones already searched")
        defer { model.closeScreenshotSearch() }
        search.stopReading()
        #expect(search.query == "ni")
        #expect(model.query.isEmpty)
    }

    @Test(arguments: ["ss fire", "$fire", "$ fire", "$"])
    func aScreenshotAliasFiltersTheScreenshotsWhenTheyArrive(_ input: String) async throws {
        model.features.screenshots.environment.search.find = { _ in
            ["fire", "water"].map { Screenshot(url: URL(fileURLWithPath: "/screens/\($0).png"), taken: .distantPast, modified: .distantPast) }
        }
        model.features.screenshots.environment.search.defaults = MemoryDefaults()
        model.settings.shell.prefix = .greaterThan
        model.settings.aliases[RootItem.screenshotSearchKey] = input.hasPrefix("$") ? "$" : "ss"
        model.panelWillShow()
        model.query = input
        let search = try #require(model.screenshotSearch)
        defer { model.closeScreenshotSearch() }
        search.stopReading()
        if input == "$" {
            #expect(search.query.isEmpty)
            for letter in "fire" {
                search.query.append(letter)
            }
        }
        await search.loading?.value
        #expect(search.query == "fire")
        #expect(search.results.map(\.url.lastPathComponent) == ["fire.png"])
    }

    @Test(arguments: [LauncherMode.Kind.noteDesk, .screenshotSearch])
    func aViewAliasWaitsForAQuicklinkOrScript(_ kind: LauncherMode.Kind) throws {
        let key = kind == .noteDesk ? RootItem.noteDeskKey : RootItem.screenshotSearchKey
        model.settings.notesApp = .antinote
        model.features.screenshots.environment.search.find = { _ in [] }
        model.panelWillShow()
        defer { model.leaveAllModes() }
        let link = Quicklink(name: "Search", keyword: "#s", url: "https://example.com/?q={query}")
        let script = ScriptCommand(
            file: URL(fileURLWithPath: "/tmp/run.sh"), title: "#Run Task", packageName: nil, mode: .silent,
            needsConfirmation: false, icon: nil, arguments: []
        )
        func context(_ input: String) -> SearchContext {
            var context = SearchContext(query: input)
            context.aliases[key] = "#"
            context.quicklinks = [link]
            context.scripts = [script]
            return context
        }
        for input in ["#s meeting", "#run task meeting"] {
            var typed = ""
            for letter in input {
                typed.append(letter)
                try #require(!model.openSearchAlias(in: context(typed)), "still typing \(typed)")
            }
        }
        #expect(model.openSearchAlias(in: context("#sun")))
        #expect(model.mode?.kind == kind)
        #expect((model.noteDesk?.query ?? model.screenshotSearch?.query) == "sun")
    }

    @Test func aViewAliasCannotOpenOverAnotherModeOrWhenDisabledOrHidden() {
        model.settings.notesApp = .antinote
        model.settings.aliases[RootItem.noteDeskKey] = "#"
        model.query = "#hidden"
        #expect(model.mode == nil)
        model.panelWillShow()
        model.settings.setOn(false, .noteDesk)
        model.query = "#disabled"
        #expect(model.mode == nil)
        model.settings.setOn(true, .noteDesk)
        model.enter(.clipboardHistory)
        model.query = "#covered"
        #expect(model.mode?.kind == .clipboardHistory)
    }

    @Test func theNotesShortcutOpensOverTheViewOnScreen() {
        // A desk with no store of its own, so no other app is asked for notes.
        model.settings.notesApp = .antinote
        model.enter(.clipboardHistory)
        model.runFromHotkey(.noteDesk)
        #expect(model.noteDesk != nil)
        model.closeNoteDesk()
        #expect(model.mode?.kind == .clipboardHistory)
    }

    @Test func aMenuSearchUnderAnotherModeReadsTheMenusOnceAccessIsGranted() {
        var trusted = false
        model.menuItemEnvironment = MenuItemSearchModel.Environment(
            frontApp: { nil }, isTrusted: { trusted }, askForAccess: {}, scan: { _ in [] }, choose: { _, _ in }
        )
        model.openMenuItemSearch()
        let search = model.menuItemSearch
        model.enter(.clipboardHistory)
        trusted = true
        model.accessibilityWasGranted()
        #expect(search?.accessGranted == true, "it shows the menus, not the request for access, when it is back")
    }

    @Test func theModeEnteredLastIsOnScreenWhicheverItIs() {
        model.enter(.menuBarSearch)
        model.openFileSearch(with: "")
        #expect(model.isSearchingFiles, "the file search is drawn over the menu bar search, not hidden under it")
        model.closeFileSearch()
        #expect(model.mode?.kind == .menuBarSearch)
    }

    @Test func anAnswerCoveredByAnotherModeWaitsAndComesBack() {
        model.askAIRequest = { _, _ in "" }
        model.openAskAI("how do tides work")
        let conversation = model.askAI
        model.openFileSearch(with: "")
        // What the answer view does as it goes off screen.
        if let conversation {
            model.leaveAskAI(conversation)
        }
        #expect(conversation?.state != .cancelled)
        model.closeFileSearch()
        #expect(model.askAI === conversation)
    }

    @Test func anAnswerNoLongerOpenStopsAsItsViewGoes() {
        model.askAIRequest = { _, _ in "" }
        model.openAskAI("how do tides work")
        let conversation = model.askAI
        model.closeAskAI()
        #expect(conversation?.state == .cancelled)
        #expect(model.askAI == nil)
    }

    @Test func resetEndsEveryModeAndSavesTheNotesUnderneath() {
        model.enter(.noteDesk(desk()))
        model.openFileSearch(with: "")
        model.noteDeskSave = nil
        model.reset()
        #expect(model.mode == nil)
        #expect(model.modes.modes.isEmpty)
        #expect(model.noteDeskSave != nil, "the desk under the file search is saved as it goes")
    }

    @Test func thePanelSizeFollowsTheModeOnScreen() {
        var sizes: [NSSize] = []
        let subscription = model.panelWindowSizes(settings: model.settings).sink { sizes.append($0) }
        defer { subscription.cancel() }
        let steps: [() -> Void] = [
            { model.openFileSearch(with: "") },
            { model.enter(.clipboardHistory) },
            { model.closeClipboardHistory() },
            { model.enter(.askAI(asking())) },
            { model.reset() },
        ]
        for step in steps {
            step()
            #expect(sizes.last == model.panelState.windowSize(in: model.settings.launcherLayout))
        }
    }
}
