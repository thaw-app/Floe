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

    @Test func quickPickKeysResolveToSlots() {
        let map = PanelKeyMap(choices: PanelKeyChoices())
        #expect(map.command(for: KeyCombination(key: .three, modifiers: .command)) == .quickPick(2))
        #expect(map.command(for: KeyCombination(key: .zero, modifiers: .command)) == nil)
        #expect(map.navigationDelta(for: KeyCombination(key: .three, modifiers: .command)) == nil)
    }

    @Test func aClearedSlotResolvesToNothing() {
        var keys = PanelKeyChoices()
        keys.set(nil, for: .quickPick(2))
        #expect(PanelKeyMap(choices: keys).command(for: KeyCombination(key: .three, modifiers: .command)) == nil)
        #expect(PanelKeyMap(choices: keys).keys(for: .quickPick(2)) == nil)
    }

    @Test func recordedLetterMatchesOnAnotherLayout() {
        let us = Dictionary(uniqueKeysWithValues: KeyLayout.us.map { ($0.value, String($0.key)) })
        // AZERTY swaps A and Q.
        let azerty = KeyLayout { key in key == .q ? "a" : key == .a ? "q" : us[key] ?? "" }
        let optionA = KeyCombination(key: azerty.key(typing: "a"), modifiers: .option)
        var keys = PanelKeyChoices()
        keys.set(optionA, for: .quickPick(0))
        let map = PanelKeyMap(choices: keys, layout: azerty)
        #expect(map.command(for: ActionKeys.pressed(UInt16(KeyCode.q.rawValue), .option)) == .quickPick(0))
        #expect(map.command(for: ActionKeys.pressed(UInt16(KeyCode.a.rawValue), .option)) == nil)
    }

    /// Counts how often the layout is asked what a key types, which reads the Mac's input source each time.
    private final class Asked {
        var count = 0
    }

    private func counting(_ asked: Asked, digitsNeedShift: Bool = false) -> KeyLayout {
        let us = Dictionary(uniqueKeysWithValues: KeyLayout.us.map { ($0.value, String($0.key)) })
        return KeyLayout { key in
            asked.count += 1
            let text = us[key] ?? ""
            return digitsNeedShift && Int(text) != nil ? "&" : text
        }
    }

    @Test func buildingAMapAsksTheLayoutOncePerDigit() {
        let asked = Asked()
        _ = PanelKeyMap(choices: PanelKeyChoices(), layout: counting(asked))
        #expect(asked.count <= 9)
    }

    @Test func onAZERTYAMapIsStillCheap() {
        let asked = Asked()
        _ = PanelKeyMap(choices: PanelKeyChoices(), layout: counting(asked, digitsNeedShift: true))
        #expect(asked.count <= 9 * 48, "each digit is looked for once among the keys")
    }

    @Test func theSettingsMapIsBuiltAgainOnlyWhenSomethingChanged() {
        let asked = Asked()
        let cache = PanelKeyMapCache()
        let layout = counting(asked)
        _ = cache.map(choices: PanelKeyChoices(), taken: [], layout: layout)
        let first = asked.count
        #expect(first > 0)
        _ = cache.map(choices: PanelKeyChoices(), taken: [], layout: layout)
        #expect(asked.count == first, "the same keys reuse the map")
        _ = cache.map(choices: choices(next: controlJ), taken: [], layout: layout)
        #expect(asked.count > first, "new keys build it again")
        let second = asked.count
        cache.layoutChanged()
        _ = cache.map(choices: choices(next: controlJ), taken: [], layout: layout)
        #expect(asked.count > second, "another keyboard layout builds it again")
    }

    /// Before quick picks, an action could have ⌘1. It keeps it, and the quick pick Floe gave ⌘1 has none.
    @Test func aDefaultAnActionAlreadyHasIsLeftOut() {
        let commandOne = KeyCombination(key: .one, modifiers: .command)
        let map = PanelKeyMap(choices: PanelKeyChoices(), taken: [commandOne])
        #expect(map.keys(for: .quickPick(0)) == nil)
        #expect(map.command(for: commandOne) == nil)
        #expect(map.keys(for: .quickPick(1)) == KeyCombination(key: .two, modifiers: .command))
    }

    /// Before quick picks, ⌘1 could be recorded to move the selection. It keeps moving it, and the quick pick Floe gave
    /// ⌘1 has none, so the key does one thing and shows on one row.
    @Test func aDefaultTheUserRecordedForAnotherCommandIsLeftOut() {
        let commandOne = KeyCombination(key: .one, modifiers: .command)
        var choices = PanelKeyChoices()
        choices.set(commandOne, for: .selectNext)
        let map = PanelKeyMap(choices: choices)
        #expect(map.command(for: commandOne) == .selectNext)
        #expect(map.keys(for: .quickPick(0)) == nil)
        #expect(choices.key(for: .quickPick(0)) == nil, "the Keyboard page shows it without keys")
        #expect(QuickPickHint.keys(forRow: 0, map: map, mode: .always, held: []) == nil, "and the first result no hint")
        #expect(map.keys(for: .quickPick(1)) == KeyCombination(key: .two, modifiers: .command))
    }

    /// Keys from a settings file edited by hand never went through the recorder's refusals. One that types, or that
    /// the panel keeps for itself, is left out, and the command keeps Floe's keys.
    @Test func storedKeysTheRecorderWouldRefuseAreLeftOut() {
        var choices = PanelKeyChoices()
        choices.keys[.quickPick(0)] = KeyCombination(key: .a, modifiers: [])
        choices.keys[.selectNext] = KeyCombination(key: .returnKey, modifiers: .control)
        let map = PanelKeyMap(choices: choices)
        #expect(map.command(for: KeyCombination(key: .a, modifiers: [])) == nil, "typing a types it")
        #expect(map.keys(for: .quickPick(0)) == KeyCombination(key: .one, modifiers: .command))
        #expect(map.keys(for: .selectNext) == nil)
        #expect(map.usesArrows, "a direction without keys keeps the arrows")
    }

    /// The Actions page refuses the panel's keys that are in force. ⌘1 an action already has is not Run Result 1's, so
    /// recording it again on that action is not refused.
    @Test func theKeysInForceLeaveOutAQuickPickAnActionHas() {
        let settings = AppSettings(defaults: MemoryDefaults())
        let commandOne = KeyCombination(key: .one, modifiers: .command)
        var file = KindActions()
        file.shortcuts[.copyName] = commandOne
        settings.actionChoices[kind: .file] = file
        let inForce = settings.panelKeyMap.inForce
        #expect(inForce[commandOne] == nil)
        #expect(inForce[KeyCombination(key: .two, modifiers: .command)] == .quickPick(1))
        #expect(file.setKeys(commandOne, for: .copyName, of: .file, among: [], panelKeys: inForce) == nil)
    }

    /// Two Macs can record the same keys, one for an action and one for a quick pick, and sync brings both together.
    /// The action keeps them, as with Floe's own quick-pick keys, so a list runs the selected row's action in every view.
    @Test func aRecordedQuickPickAnActionAlsoHasIsLeftOut() {
        let settings = AppSettings(defaults: MemoryDefaults())
        let commandOptionA = KeyCombination(key: .a, modifiers: [.command, .option])
        var file = KindActions()
        file.shortcuts[.copyName] = commandOptionA
        settings.actionChoices[kind: .file] = file
        settings.panelKeys.keys[.quickPick(0)] = commandOptionA
        #expect(settings.panelKeyMap.command(for: commandOptionA) == nil)
        #expect(settings.panelKeyMap.keys(for: .quickPick(0)) == KeyCombination(key: .one, modifiers: .command), "Floe's keys stand")
    }

    @Test func theSettingsMapLeavesOutQuickPicksActionsHave() {
        let settings = AppSettings(defaults: MemoryDefaults())
        var file = KindActions()
        file.shortcuts[.copyName] = KeyCombination(key: .one, modifiers: .command)
        settings.actionChoices[kind: .file] = file
        #expect(settings.panelKeyMap.keys(for: .quickPick(0)) == nil)
    }

    /// A quick pick the user left as it was can still have no keys, when an action or another command has Floe's. The
    /// Keyboard page says which, and looks up the actions' titles only then.
    @Test func theKeyboardPageSaysWhoHasAQuickPicksKeys() {
        let settings = AppSettings(defaults: MemoryDefaults())
        let commandOne = KeyCombination(key: .one, modifiers: .command)
        let commandTwo = KeyCombination(key: .two, modifiers: .command)
        #expect(settings.quickPicksGivenAway {
            Issue.record("every quick pick has its keys, so no title is looked up")
            return [:]
        }.isEmpty)
        var file = KindActions()
        file.shortcuts[.copyName] = commandOne
        settings.actionChoices[kind: .file] = file
        settings.panelKeys.set(commandTwo, for: .selectNext)
        settings.panelKeys.set(nil, for: .quickPick(2))
        #expect(settings.quickPicksGivenAway { [commandOne: "Copy Name"] } == [
            .quickPick(0): .takenByAction(commandOne, title: "Copy Name"),
            .quickPick(1): .takenByCommand(commandTwo, .selectNext),
        ], "Run Result 3, which the user took off, needs no word")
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
