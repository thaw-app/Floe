//
//  QuickPickHintTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing
import ThawUI

@MainActor
struct QuickPickHintTests {
    private let optionA = KeyCombination(key: .a, modifiers: .option)

    private var mixed: PanelKeyMap {
        var choices = PanelKeyChoices()
        choices.set(optionA, for: .quickPick(2))
        return PanelKeyMap(choices: choices)
    }

    @Test func alwaysShowsTheFirstNine() {
        let map = PanelKeyMap(choices: PanelKeyChoices())
        #expect(QuickPickHint.keys(forRow: 0, map: map, mode: .always, held: []) == KeyCombination(key: .one, modifiers: .command))
        #expect(QuickPickHint.keys(forRow: 8, map: map, mode: .always, held: []) == KeyCombination(key: .nine, modifiers: .command))
        #expect(QuickPickHint.keys(forRow: 9, map: map, mode: .always, held: []) == nil)
        #expect(QuickPickHint.keys(forRow: -1, map: map, mode: .always, held: []) == nil)
    }

    @Test func neverShowsNothing() {
        #expect(QuickPickHint.keys(forRow: 0, map: PanelKeyMap(choices: PanelKeyChoices()), mode: .never, held: .command) == nil)
    }

    @Test func whileHeldShowsOnlyTheRowsWhoseModifiersAreDown() {
        #expect(QuickPickHint.keys(forRow: 0, map: mixed, mode: .whileHeld, held: []) == nil)
        #expect(QuickPickHint.keys(forRow: 0, map: mixed, mode: .whileHeld, held: .command) != nil)
        #expect(QuickPickHint.keys(forRow: 2, map: mixed, mode: .whileHeld, held: .command) == nil)
        #expect(QuickPickHint.keys(forRow: 2, map: mixed, mode: .whileHeld, held: .option) == optionA)
        #expect(QuickPickHint.keys(forRow: 0, map: mixed, mode: .whileHeld, held: .option) == nil)
        #expect(QuickPickHint.keys(forRow: 0, map: mixed, mode: .whileHeld, held: [.command, .capsLock]) != nil, "Caps Lock isn't a modifier keys are recorded with")
    }

    @Test func aClearedSlotShowsNothing() {
        var choices = PanelKeyChoices()
        choices.set(nil, for: .quickPick(0))
        #expect(QuickPickHint.keys(forRow: 0, map: PanelKeyMap(choices: choices), mode: .always, held: []) == nil)
    }

    @Test func theModelReadsTheSettingAndWhatIsHeld() {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
        #expect(model.quickPickHints()[0] != nil)
        model.settings.quickPickHints = .whileHeld
        #expect(model.quickPickHints()[0] == nil)
        model.heldModifiers = .command
        #expect(model.quickPickHints()[0] != nil)
    }

    /// Opened with ⌘Space and ⌘ still down: the press came before the panel could see it, so the panel reads what
    /// is held as it opens, and drops the keys it no longer counts.
    @Test func modifiersHeldAsThePanelOpensShowTheKeys() {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
        model.settings.quickPickHints = .whileHeld
        model.panelWillShow(held: [.command, .capsLock])
        #expect(model.heldModifiers == .command)
        #expect(model.quickPickHints()[0] != nil)
    }

    /// Each change of what is held draws the panel again, so it is noted only while the keys show while held.
    @Test func modifiersAreNotedOnlyWhileTheKeysShowWhileHeld() {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
        model.hold(.command)
        #expect(model.heldModifiers.isEmpty)
        model.settings.quickPickHints = .whileHeld
        model.hold(.command)
        #expect(model.heldModifiers == .command)
        model.settings.quickPickHints = .never
        model.hold([.command, .shift])
        #expect(model.heldModifiers.isEmpty)
    }
}
