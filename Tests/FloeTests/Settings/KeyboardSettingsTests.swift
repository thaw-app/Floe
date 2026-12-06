//
//  KeyboardSettingsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Testing
import ThawUI

@MainActor
struct KeyboardSettingsTests {
    private let controlJ = KeyCombination(key: .j, modifiers: .control)
    private let controlK = KeyCombination(key: .k, modifiers: .control)

    @Test func theArrowsStayOnWithoutKeysForBothDirections() {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        choices.setUsesArrows(false)
        #expect(choices.usesArrows)
        choices.set(controlK, for: .selectPrevious)
        choices.setUsesArrows(false)
        #expect(!choices.usesArrows)
        choices.setUsesArrows(true)
        #expect(choices.usesArrows)
    }

    @Test func restoreDefaultsClearsTheSectionsKeys() {
        var choices = PanelKeyChoices()
        choices.set(KeyCombination(key: .a, modifiers: .option), for: .quickPick(0))
        choices.set(nil, for: .quickPick(1))
        choices.set(controlJ, for: .selectNext)
        choices.restoreDefaults(PanelCommand.quickPickSlots.map { PanelCommand.quickPick($0) })
        #expect(choices.key(for: .quickPick(0)) == KeyCombination(key: .one, modifiers: .command))
        #expect(choices.key(for: .quickPick(1)) == KeyCombination(key: .two, modifiers: .command))
        #expect(choices.key(for: .selectNext) == controlJ, "the other section keeps its keys")
        #expect(choices.isDefault(PanelCommand.quickPickSlots.map { PanelCommand.quickPick($0) }))
    }

    @Test func restoringNavigationTurnsTheArrowsBackOn() {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        choices.set(controlK, for: .selectPrevious)
        choices.setUsesArrows(false)
        #expect(!choices.isDefault([.selectNext, .selectPrevious]))
        choices.restoreDefaults([.selectNext, .selectPrevious])
        #expect(choices == PanelKeyChoices())
    }

    @Test func everyHintModeHasAName() {
        #expect(Set(QuickPickHints.allCases.map(\.title)).count == QuickPickHints.allCases.count)
    }

    @Test func theKeyboardPageIsOneOfTheBasics() {
        #expect(SettingsPage(id: "keyboard") == .keyboard)
        #expect(SettingsPage.keyboard.id == "keyboard")
        #expect(SearchIndex.entries(for: .keyboard).count >= 4)
    }
}
