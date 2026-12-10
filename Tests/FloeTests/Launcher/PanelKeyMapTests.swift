//
//  PanelKeyMapTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Testing
import ThawUI

@MainActor
struct PanelKeyMapTests {
    private let controlJ = KeyCombination(key: .j, modifiers: .control)
    private let controlK = KeyCombination(key: .k, modifiers: .control)
    private let down = KeyCombination(key: .downArrow, modifiers: [])

    private func choices(next: KeyCombination? = nil, previous: KeyCombination? = nil) -> PanelKeyChoices {
        var choices = PanelKeyChoices()
        choices.set(next, for: .selectNext)
        choices.set(previous, for: .selectPrevious)
        return choices
    }

    @Test func recordedKeysMoveTheSelection() {
        let map = PanelKeyMap(choices: choices(next: controlJ, previous: controlK))
        #expect(map.navigationDelta(for: controlJ) == 1)
        #expect(map.navigationDelta(for: controlK) == -1)
        #expect(map.command(for: controlJ) == .selectNext)
        #expect(map.keys(for: .selectPrevious) == controlK)
    }

    /// A built-in switched off lets go of its hotkey, so the keys recorded to move work again.
    @Test func aBuiltInSwitchedOffGivesItsHotkeyBack() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.panelKeys.set(controlJ, for: .selectNext)
        settings.commandHotkeys[try #require(RootItem.emojiSearch.settingsKey)] = controlJ
        #expect(settings.panelKeyMap.command(for: controlJ) == nil, "the Mac takes the hotkey first")
        #expect(settings.panelKeyLostToHotkey(.selectNext) == .hotkey(controlJ))
        settings.setOn(false, .emojiSearch)
        #expect(settings.panelKeyMap.command(for: controlJ) == .selectNext)
        #expect(settings.panelKeyLostToHotkey(.selectNext) == nil)
    }

    @Test func aRecordedKeyNeedsExactlyItsModifiers() {
        let map = PanelKeyMap(choices: choices(next: controlJ))
        #expect(map.navigationDelta(for: KeyCombination(key: .j, modifiers: [.control, .shift])) == nil)
    }

    @Test func arrowsWorkUntilTurnedOff() {
        var keys = choices(next: controlJ, previous: controlK)
        #expect(PanelKeyMap(choices: keys).navigationDelta(for: down) == 1)
        keys.arrowsOff = true
        let map = PanelKeyMap(choices: keys)
        #expect(map.navigationDelta(for: down) == nil)
        #expect(map.navigationDelta(for: KeyCombination(key: .upArrow, modifiers: [])) == nil)
        #expect(map.navigationDelta(for: KeyCombination(key: .pageDown, modifiers: [])) == 9, "Page Down isn't an arrow")
    }

    @Test func anArrowMovesWhateverIsHeld() {
        // As before there were recorded keys: views that give ⌘↓ a meaning of their own ask for it first.
        #expect(PanelKeyMap(choices: PanelKeyChoices()).navigationDelta(for: KeyCombination(key: .downArrow, modifiers: .shift)) == 1)
    }

    @Test func extensionViewsAlwaysMoveWithTheArrows() {
        var keys = choices(next: controlJ, previous: controlK)
        keys.arrowsOff = true
        let map = PanelKeyMap(choices: keys)
        #expect(map.navigationDelta(for: down) == nil)
        #expect(map.navigationDelta(for: down, arrowsAlways: true) == 1)
    }

    /// Floe's hotkeys reach the Mac first, so a key one of them took later no longer moves, and the arrows come
    /// back while a direction has no key that works.
    @Test func aKeyAHotkeyTookNoLongerMovesAndTheArrowsComeBack() {
        var keys = choices(next: controlJ, previous: controlK)
        keys.arrowsOff = true
        let map = PanelKeyMap(choices: keys, hotkeys: [controlJ])
        #expect(map.navigationDelta(for: controlJ) == nil)
        #expect(map.keys(for: .selectNext) == nil)
        #expect(map.navigationDelta(for: controlK) == -1)
        #expect(map.navigationDelta(for: down) == 1)
        #expect(map.usesArrows, "the Keyboard page shows the arrows on")
        #expect(!map.canTurnOffArrows, "and its switch can't turn them off")
        #expect(!PanelKeyMap(choices: keys).usesArrows, "without the hotkey, they are off as chosen")
        #expect(PanelKeyMap(choices: keys).canTurnOffArrows)
    }

    @Test func theSettingsMapLeavesOutFloesHotkeys() {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.panelKeys = choices(next: controlJ, previous: controlK)
        #expect(settings.panelKeyMap.navigationDelta(for: controlJ) == 1)
        settings.toggleHotkey = controlJ
        #expect(settings.panelKeyMap.navigationDelta(for: controlJ) == nil)
        #expect(settings.panelKeyLostToHotkey(.selectNext) == .hotkey(controlJ), "the Keyboard page says why")
        #expect(settings.panelKeyLostToHotkey(.selectPrevious) == nil)
    }
}
