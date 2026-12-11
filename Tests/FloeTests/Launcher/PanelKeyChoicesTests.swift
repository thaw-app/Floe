//
//  PanelKeyChoicesTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing
import ThawUI

@MainActor
struct PanelKeyChoicesTests {
    private let controlJ = KeyCombination(key: .j, modifiers: .control)
    private let controlK = KeyCombination(key: .k, modifiers: .control)

    @Test func defaultsAreCommandDigits() {
        let choices = PanelKeyChoices()
        #expect(choices.key(for: .quickPick(0)) == KeyCombination(key: .one, modifiers: .command))
        #expect(choices.key(for: .quickPick(8)) == KeyCombination(key: .nine, modifiers: .command))
        #expect(choices.key(for: .selectNext) == nil)
        #expect(choices.key(for: .selectPrevious) == nil)
    }

    @Test func settingTheDefaultStoresNothing() {
        var choices = PanelKeyChoices()
        choices.set(KeyCombination(key: .one, modifiers: .command), for: .quickPick(0))
        #expect(choices == PanelKeyChoices())
    }

    @Test func clearingADefaultIsRemembered() {
        var choices = PanelKeyChoices()
        choices.set(nil, for: .quickPick(2))
        #expect(choices.key(for: .quickPick(2)) == nil)
        #expect(choices.cleared == [.quickPick(2)])
    }

    /// Settings refuses a quick pick's own keys while another command has them, so the command keeps them and the
    /// quick pick stays as it was, with none.
    @Test func aQuickPicksKeysAnotherCommandHasAreRefused() {
        let commandOne = KeyCombination(key: .one, modifiers: .command)
        var choices = PanelKeyChoices()
        choices.set(nil, for: .quickPick(0))
        choices.set(commandOne, for: .selectNext)
        #expect(choices.trySet(commandOne, for: .quickPick(0), actionKeys: [:], hotkeys: []) == .takenByCommand(commandOne, .selectNext))
        #expect(choices.key(for: .selectNext) == commandOne)
        #expect(choices.key(for: .quickPick(0)) == nil)
        #expect(choices.cleared == [.quickPick(0)], "refused keys are not kept")
    }

    /// ⌘1 recorded to move the selection before quick picks had it stays there. Run Result 1 is still as Floe set it:
    /// Restore Defaults would change nothing, so it stays off.
    @Test func aQuickPickWhoseKeysAnotherCommandHasIsAsFloeSetIt() {
        let commandOne = KeyCombination(key: .one, modifiers: .command)
        let picks = PanelCommand.quickPickSlots.map(PanelCommand.quickPick)
        var choices = PanelKeyChoices()
        choices.set(commandOne, for: .selectNext)
        #expect(choices.key(for: .quickPick(0)) == nil)
        #expect(choices.isDefault(picks))
        var restored = choices
        restored.restoreDefaults(picks)
        #expect(restored == choices)
    }

    @Test func aKeyOfYourOwnReplacesTheDefault() {
        var choices = PanelKeyChoices()
        let optionA = KeyCombination(key: .a, modifiers: .option)
        choices.set(optionA, for: .quickPick(0))
        #expect(choices.key(for: .quickPick(0)) == optionA)
        choices.set(KeyCombination(key: .one, modifiers: .command), for: .quickPick(0))
        #expect(choices == PanelKeyChoices())
    }

    @Test func arrowsComeBackWhenADirectionLosesItsKey() {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        choices.set(controlK, for: .selectPrevious)
        choices.arrowsOff = true
        choices.set(nil, for: .selectNext)
        #expect(choices.usesArrows)
    }

    @Test func canTurnOffArrowsOnlyWithBothDirections() {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        #expect(!choices.canTurnOffArrows)
        choices.set(controlK, for: .selectPrevious)
        #expect(choices.canTurnOffArrows)
    }

    @Test func roundTripsThroughJSON() throws {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        choices.set(controlK, for: .selectPrevious)
        choices.set(nil, for: .quickPick(4))
        choices.arrowsOff = true
        let data = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode(PanelKeyChoices.self, from: data) == choices)
    }

    @Test func anEmptyObjectReadsAsNothingChosen() throws {
        #expect(try JSONDecoder().decode(PanelKeyChoices.self, from: Data("{}".utf8)) == PanelKeyChoices())
    }

    @Test func defaultsFollowTheLayout() {
        let us = Dictionary(uniqueKeysWithValues: KeyLayout.us.map { ($0.value, String($0.key)) })
        // On AZERTY the digit row types marks without Shift, so the digits stay on the keys they have on US keyboards.
        let azerty = KeyLayout { key in key == .one ? "&" : us[key] ?? "" }
        let choices = PanelKeyChoices()
        #expect(choices.key(for: .quickPick(0), on: azerty) == KeyCombination(key: azerty.key(typing: "1"), modifiers: .command))
    }

    @Test func everyCommandHasAName() {
        #expect(Set(PanelCommand.all.map(\.rawValue)).count == 11)
        for command in PanelCommand.all {
            #expect(PanelCommand(rawValue: command.rawValue) == command)
        }
        #expect(PanelCommand(rawValue: "quickPick10") == nil)
    }

    @Test func arrowsOffWithoutKeysForBothDirectionsReadsAsOn() throws {
        var written = PanelKeyChoices()
        written.set(controlJ, for: .selectNext)
        let json = try #require(String(data: JSONEncoder().encode(written), encoding: .utf8))
        let synced = try JSONDecoder().decode(PanelKeyChoices.self, from: Data(json.replacingOccurrences(of: #""arrowsOff":false"#, with: #""arrowsOff":true"#).utf8))
        #expect(synced.arrowsOff, "the record says off")
        #expect(synced.usesArrows, "a record from elsewhere can't leave the selection without a way to move")
    }

    @Test func nothingIsChosenAtFirst() {
        let choices = PanelKeyChoices()
        #expect(choices.key(for: .selectNext) == nil)
        #expect(choices.key(for: .selectPrevious) == nil)
        #expect(choices.usesArrows)
    }

    @Test func keysAreGivenAndTakenAway() {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        #expect(choices.key(for: .selectNext) == controlJ)
        choices.set(nil, for: .selectNext)
        #expect(choices == PanelKeyChoices())
    }

    /// Off unless chosen, also in a record from before the switch.
    @Test func quickPickInExtensionsIsSavedAndReadsAsOffWhenMissing() throws {
        var choices = PanelKeyChoices()
        #expect(!choices.quickPickInExtensions)
        choices.quickPickInExtensions = true
        let data = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode(PanelKeyChoices.self, from: data).quickPickInExtensions)
        #expect(try !JSONDecoder().decode(PanelKeyChoices.self, from: Data("{}".utf8)).quickPickInExtensions)
    }
}
