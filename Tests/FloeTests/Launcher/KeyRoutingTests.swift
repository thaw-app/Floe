//
//  KeyRoutingTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing
import ThawUI

/// The view the panel draws is the one that takes the keys, whatever was open when a command started.
@MainActor
struct KeyRoutingTests {
    /// What a session sent to its extension.
    private final class Recorder {
        var sent: [[String: Any]] = []
    }

    /// A mode that can be open when a command starts from outside the panel.
    enum Mode: CaseIterable {
        case menuBarSearch, menuItemSearch, clipboardHistory, fileSearch, noteDesk
    }

    private let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
    private let recorder = Recorder()

    private func open(_ mode: Mode) {
        switch mode {
        case .menuBarSearch: model.enter(.menuBarSearch)
        // No front app and no Accessibility, so nothing outside the test is read.
        case .menuItemSearch: model.enter(.menuItemSearch(MenuItemSearchModel(environment: .init(frontApp: { nil }, isTrusted: { false }))))
        case .clipboardHistory: model.enter(.clipboardHistory)
        case .fileSearch: model.enter(.fileSearch)
        case .noteDesk: model.enter(.noteDesk(NoteDeskModel(place: .elsewhere("Notes"), store: FolderNoteStore(folder: nil))))
        }
    }

    private func isOpen(_ mode: Mode) -> Bool {
        switch mode {
        case .menuBarSearch: model.mode?.kind == .menuBarSearch
        case .menuItemSearch: model.menuItemSearch != nil
        case .clipboardHistory: model.mode?.kind == .clipboardHistory
        case .fileSearch: model.isSearchingFiles
        case .noteDesk: model.noteDesk != nil
        }
    }

    /// Starts a command as a hotkey or a link does, without an extension process.
    private func start(_ command: ExtensionCommand = Fixture.command("hello")) throws -> ExtensionSession {
        model.runner.startsHost = { _ in }
        model.runner.run(command)
        let session = try #require(model.runner.session)
        session.transport = { [recorder] in recorder.sent.append($0) }
        return session
    }

    private func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    private func escape() throws -> NSEvent {
        try key(53, "\u{1b}")
    }

    private func returnKey() throws -> NSEvent {
        try key(36, "\r")
    }

    private func isCommand(_ screen: OnScreen) -> Bool {
        if case .command = screen { true } else { false }
    }

    private func isSetup(_ screen: OnScreen) -> Bool {
        if case .setup = screen { true } else { false }
    }

    private func isClipboardHistory(_ screen: OnScreen) -> Bool {
        if case .clipboardHistory = screen { true } else { false }
    }

    private func isRootSearch(_ screen: OnScreen) -> Bool {
        if case .rootSearch = screen { true } else { false }
    }

    private func isAskAI(_ screen: OnScreen) -> Bool {
        if case .askAI = screen { true } else { false }
    }

    @Test(arguments: Mode.allCases)
    func aCommandStartedOverAModeTakesTheKeys(_ mode: Mode) throws {
        open(mode)
        _ = try start()
        #expect(isCommand(model.onScreen))
        #expect(model.handleKey(try escape()))
        #expect(recorder.sent.count == 1)
        #expect(recorder.sent.first?["type"] as? String == "pop")
        #expect(isOpen(mode), "the mode waits underneath until the command ends")
    }

    @Test func anAlertTakesReturnOverAMenuBarSearchBehindIt() throws {
        model.enter(.menuBarSearch)
        let session = try start()
        session.alert = AlertState(id: 7, title: "Delete?", message: nil, primaryTitle: "Delete", isDestructive: true, dismissTitle: "Cancel")
        #expect(model.handleKey(try returnKey()))
        #expect(recorder.sent.count == 1)
        #expect(recorder.sent.first?["type"] as? String == "reply")
        #expect(recorder.sent.first?["id"] as? Int == 7)
        #expect(recorder.sent.first?["result"] as? Bool == true)
        #expect(session.alert == nil)
    }

    @Test func aSetupFormIsInFrontOfARunningCommand() throws {
        _ = try start()
        model.enter(.clipboardHistory)
        model.setup = SetupRequest(command: Fixture.command("hello"), kind: .arguments, fields: [])
        #expect(isSetup(model.onScreen))
        #expect(model.handleKey(try escape()))
        #expect(model.setup == nil)
        #expect(recorder.sent.isEmpty)
    }

    @Test func aCommandWithNoViewLeavesTheKeysWhereTheyWere() throws {
        model.enter(.clipboardHistory)
        _ = try start(Fixture.command("tick", mode: "no-view"))
        #expect(isClipboardHistory(model.onScreen))
    }

    @Test func withNothingOpenTheRootSearchIsOnScreen() {
        #expect(isRootSearch(model.onScreen))
        model.enter(.askAI(AskAIModel(question: "q", source: nil, request: { _, _ in "" })))
        #expect(isAskAI(model.onScreen))
    }

    @Test func controlJMovesTheRootSelectionOnceRecorded() throws {
        #expect(model.results.count > 2)
        model.selection = 0
        #expect(!model.handleKey(try key(38, "j", .control)), "⌃J is nothing until it is recorded")
        model.settings.panelKeys.set(KeyCombination(key: .j, modifiers: .control), for: .selectNext)
        #expect(model.handleKey(try key(38, "j", .control)))
        #expect(model.selection == 1)
    }

    @Test(arguments: [
        (0, true, 2), (1, true, 2), (2, true, 3), (3, true, 5), (5, true, 5),
        (5, false, 3), (4, false, 3), (3, false, 2), (1, false, 0), (0, false, 0),
    ])
    func aSectionJumpLandsOnTheFirstRowOfASection(from: Int, down: Bool, to: Int) {
        let sections: [String?] = ["A", "A", "B", nil, nil, "C"]
        let rows = sections.map { RootResult(item: .fileSearch, section: $0) }
        #expect(rows.sectionJump(from: from, down: down) == to)
        #expect([RootResult]().sectionJump(from: 0, down: down) == 0)
    }

    @Test func commandWithAnArrowGoesASectionAtATime() throws {
        // Nothing was used here, so the list has no suggestions between the favorites and the commands.
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
        let commands = model.results.map(\.item)
        #expect(commands.count > 3)
        model.toggleFavorite(commands[1])
        model.toggleFavorite(commands[2])
        model.refresh()
        #expect(model.results.prefix(3).map(\.section) == ["Favorites", "Favorites", "Commands"])
        let last = model.results.count - 1

        model.selection = 0
        #expect(model.handleKey(try key(125, "\u{F701}", .command)))
        #expect(model.selection == 2, "the first command")
        #expect(model.handleKey(try key(125, "\u{F701}", .command)))
        #expect(model.selection == last, "with no section below, the end of the list")
        #expect(model.handleKey(try key(126, "\u{F700}", .command)))
        #expect(model.selection == 2, "the top of its own section first")
        #expect(model.handleKey(try key(126, "\u{F700}", .command)))
        #expect(model.selection == 0)
        #expect(model.handleKey(try key(125, "\u{F701}")))
        #expect(model.selection == 1, "an arrow alone still goes a row at a time")
    }

    @Test func optionCommandWithAnArrowMovesAFavoriteAndTheSelectionGoesWithIt() throws {
        let usage = UsageStore(defaults: MemoryDefaults())
        usage.recordQuery("an older search")
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: usage, snapshot: CatalogSnapshot(apps: [], commands: []))
        let commands = Array(model.results.map(\.item).prefix(3))
        commands.forEach(model.toggleFavorite)
        model.refresh()
        let ids = commands.map(\.id)
        #expect(model.settings.favorites == ids)
        let moves = { (item: RootItem) in model.rootActions(for: item).compactMap { $0?.id }.filter { [.moveFavoriteUp, .moveFavoriteDown].contains($0) } }
        #expect(moves(commands[0]) == [.moveFavoriteDown])
        #expect(moves(commands[1]) == [.moveFavoriteUp, .moveFavoriteDown])
        #expect(moves(commands[2]) == [.moveFavoriteUp])

        model.selection = 0
        #expect(model.handleKey(try key(125, "\u{F701}", [.command, .option])))
        #expect(model.settings.favorites == [ids[1], ids[0], ids[2]])
        #expect(model.selection == 1, "the selection stays on the favorite that moved")
        #expect(model.handleKey(try key(126, "\u{F700}", [.command, .option])))
        #expect(model.settings.favorites == ids)
        #expect(model.selection == 0)
        #expect(model.handleKey(try key(126, "\u{F700}", [.command, .option])))
        #expect(model.settings.favorites == ids, "the first favorite has nowhere to go")
        #expect(model.query.isEmpty, "and Up with Option recalls no older search")

        model.query = "a"
        #expect(model.favoriteMoves(for: commands[0]).isEmpty, "a search lists results by how they match, not the favorites in their order")
        model.moveFavorite(commands[0], by: 1)
        #expect(model.settings.favorites == ids)
    }

    @Test func theArrowsCanBeSwitchedOff() throws {
        model.settings.panelKeys.set(KeyCombination(key: .j, modifiers: .control), for: .selectNext)
        model.settings.panelKeys.set(KeyCombination(key: .k, modifiers: .control), for: .selectPrevious)
        model.settings.panelKeys.arrowsOff = true
        model.selection = 0
        _ = model.handleKey(try key(125, "\u{F701}"))
        #expect(model.selection == 0)
        _ = model.handleKey(try key(125, "\u{F701}", .command))
        #expect(model.selection == 0, "and so is Command with one")
    }
}
