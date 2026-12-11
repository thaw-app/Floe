//
//  QuickPickTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import Testing
import ThawUI

/// ⌘1 to ⌘9, or the keys recorded for them, run a row by its place in Floe's own lists.
@MainActor
struct QuickPickTests {
    private let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))

    /// ⌘ and a digit: key codes 18 to 26 type 1 to 9 on a US keyboard, with 22 and 23 swapped.
    private func commandDigit(_ digit: Int) throws -> NSEvent {
        let codes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        return try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0,
            context: nil, characters: "\(digit)", charactersIgnoringModifiers: "\(digit)", isARepeat: false, keyCode: codes[digit - 1]
        ))
    }

    private var isClipboardHistory: Bool {
        if case .clipboardHistory = model.onScreen {
            return true
        }
        return false
    }

    @Test func commandDigitRunsTheRootResultAtThatPlace() throws {
        let place = try #require(model.results.firstIndex { $0.item.id == "builtin:clipboard-history" })
        try #require(place < 9, "Clipboard History is among the first nine built-ins")
        model.selection = 0
        #expect(model.handleKey(try commandDigit(place + 1)))
        #expect(isClipboardHistory, "the row ran, as Return on it would")
    }

    @Test func theSelectionStaysWhereItWas() throws {
        model.query = "zzzz-nothing"
        model.query = ""
        let place = try #require(model.results.firstIndex { $0.item.id == "builtin:clipboard-history" })
        let selected = place == 0 ? 1 : 0
        model.selection = selected
        _ = model.handleKey(try commandDigit(place + 1))
        model.leave(.clipboardHistory)
        #expect(model.selection == selected)
    }

    /// Beeps, and nothing else: the panel doesn't shake and the field isn't marked as refused.
    @Test func aPlacePastTheResultsBeeps() throws {
        var beeps = 0
        model.beep = { beeps += 1 }
        model.query = "planets-that-match-nothing-at-all"
        let before = model.refusal.count
        let count = model.results.count
        try #require(count < 9)
        #expect(model.handleKey(try commandDigit(9)))
        #expect(beeps == 1)
        #expect(model.refusal.count == before)
    }

    @Test func quickPickIsIgnoredWhileTheCompactPanelIsCollapsed() throws {
        model.settings.launcherLayout = .compact
        #expect(model.panelState.isCollapsed(in: .compact))
        #expect(model.handlePanelKey(try commandDigit(1), layout: .compact))
        #expect(!isClipboardHistory)
    }

    @Test func quickPickIsNotTakenInAnExtensionsView() throws {
        model.runner.startsHost = { _ in }
        model.runner.run(Fixture.command("hello"))
        let session = try #require(model.runner.session)
        session.transport = { _ in }
        #expect(!model.handleQuickPick(KeyCombination(key: .one, modifiers: .command), on: model.onScreen))
    }

    @Test func aClearedSlotRunsNothing() throws {
        model.settings.panelKeys.set(nil, for: .quickPick(0))
        #expect(!model.handleQuickPick(KeyCombination(key: .one, modifiers: .command), on: model.onScreen))
    }
}

@MainActor
struct QuickPickListTests {
    private let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))

    @Test(arguments: [LauncherMode.Kind.clipboardHistory, .fileSearch, .menuBarSearch])
    func aPlacePastAListsRowsBeeps(_ kind: LauncherMode.Kind) throws {
        switch kind {
        case .clipboardHistory: model.enter(.clipboardHistory)
        case .fileSearch: model.enter(.fileSearch)
        default: model.enter(.menuBarSearch)
        }
        var beeps = 0
        model.beep = { beeps += 1 }
        #expect(model.handleQuickPick(KeyCombination(key: .nine, modifiers: .command), on: model.onScreen))
        #expect(beeps == 1)
        #expect(model.mode?.kind == kind, "nothing ran, so the list is still on screen")
    }
}

@MainActor
struct QuickPickRenameTests {
    @Test func renamingInTheMenuBarSearchKeepsItsKeys() {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
        model.enter(.menuBarSearch)
        model.menuBarSearch.renamingItem = "com.example.item"
        #expect(!model.handleQuickPick(KeyCombination(key: .one, modifiers: .command), on: model.onScreen))
    }
}
