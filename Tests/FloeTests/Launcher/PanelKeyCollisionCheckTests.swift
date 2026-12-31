//
//  PanelKeyCollisionCheckTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Testing
import ThawUI

@MainActor
struct PanelKeyCollisionCheckTests {
    private func refusal(_ keys: KeyCombination, for command: PanelCommand = .selectNext, in choices: PanelKeyChoices = PanelKeyChoices(), actionKeys: [KeyCombination: String] = [:], hotkeys: Set<KeyCombination> = []) -> PanelKeyCollisionCheck? {
        PanelKeyCollisionCheck(keys, for: command, in: choices, actionKeys: actionKeys, hotkeys: hotkeys)
    }

    @Test func plainLettersAreRefused() {
        let j = KeyCombination(key: .j, modifiers: [])
        let shiftJ = KeyCombination(key: .j, modifiers: .shift)
        #expect(refusal(j) == .typing(j))
        #expect(refusal(shiftJ) == .typing(shiftJ))
    }

    @Test func controlJIsAccepted() {
        #expect(refusal(KeyCombination(key: .j, modifiers: .control)) == nil)
    }

    @Test func optionLettersAreAccepted() {
        #expect(refusal(KeyCombination(key: .a, modifiers: .option), for: .quickPick(0)) == nil)
    }

    @Test func f5WithoutModifiersIsAccepted() {
        #expect(refusal(KeyCombination(key: .f5, modifiers: [])) == nil)
    }

    @Test(arguments: [
        KeyCombination(key: .k, modifiers: .command),
        KeyCombination(key: .comma, modifiers: .command),
        KeyCombination(key: .returnKey, modifiers: .command),
        KeyCombination(key: .returnKey, modifiers: .shift),
        KeyCombination(key: .escape, modifiers: .control),
        KeyCombination(key: .downArrow, modifiers: .control),
        KeyCombination(key: .e, modifiers: .command),
    ])
    func thePanelsOwnKeysAreReserved(keys: KeyCombination) {
        #expect(refusal(keys) == .reserved(keys))
    }

    @Test func aGlobalHotkeyIsRefused() {
        let toggle = AppSettings.defaultToggleHotkey
        #expect(refusal(toggle, hotkeys: [toggle]) == .hotkey(toggle))
    }

    @Test func twoCommandsCantShareAKey() {
        let commandOne = KeyCombination(key: .one, modifiers: .command)
        #expect(refusal(commandOne, for: .quickPick(1)) == .takenByCommand(commandOne, .quickPick(0)))
        #expect(refusal(commandOne, for: .quickPick(0)) == nil, "a command keeps its own keys")
    }

    @Test func anActionsKeyIsRefused() {
        let copyPath = KeyCombination(key: .c, modifiers: [.command, .shift])
        #expect(refusal(copyPath, actionKeys: [copyPath: "Copy Path"]) == .takenByAction(copyPath, title: "Copy Path"))
    }

    @Test func trySetKeepsOnlyKeysThatAreAccepted() {
        var choices = PanelKeyChoices()
        let j = KeyCombination(key: .j, modifiers: [])
        #expect(choices.trySet(j, for: .selectNext, actionKeys: [:], hotkeys: []) == .typing(j))
        #expect(choices == PanelKeyChoices())
        let controlJ = KeyCombination(key: .j, modifiers: .control)
        #expect(choices.trySet(controlJ, for: .selectNext, actionKeys: [:], hotkeys: []) == nil)
        #expect(choices.key(for: .selectNext) == controlJ)
        #expect(choices.trySet(nil, for: .selectNext, actionKeys: [:], hotkeys: []) == nil)
        #expect(choices.key(for: .selectNext) == nil)
    }

    @Test func everyRefusalSaysWhy() {
        let keys = KeyCombination(key: .j, modifiers: .control)
        let refusals: [PanelKeyCollisionCheck] = [.hotkey(keys), .typing(keys), .reserved(keys), .takenByCommand(keys, .quickPick(0)), .takenByAction(keys, title: "Copy Path")]
        for refusal in refusals {
            #expect(refusal.message.contains(keys.displayValue))
        }
        #expect(PanelKeyCollisionCheck.takenByAction(keys, title: "Copy Path").message.contains("Copy Path"))
    }

    /// The notes' ⌘E, ⌘N and ⌘O come before the keys that move.
    @Test func theNotesCommandsAreReserved() {
        for key in [KeyCode.e, .n, .o] {
            let keys = KeyCombination(key: key, modifiers: .command)
            #expect(refusal(keys) == .reserved(keys))
        }
    }

    /// The notes write with ⌘ and the key in E's place, whatever it types. On a layout where it types a period, that
    /// key is still refused, as well as the one that types e, which renames in the menu bar search.
    @Test func theNotesWriteKeyIsReservedByItsPlace() {
        let us = Dictionary(uniqueKeysWithValues: KeyLayout.us.map { ($0.value, String($0.key)) })
        let swapped = KeyLayout { key in key == .e ? "." : key == .period ? "e" : us[key] ?? "" }
        let write = KeyCombination(key: .e, modifiers: .command)
        let rename = KeyCombination(key: .period, modifiers: .command)
        #expect(PanelKeyCollisionCheck(write, for: .selectNext, in: PanelKeyChoices(), actionKeys: [:], hotkeys: [], layout: swapped) == .reserved(write))
        #expect(PanelKeyCollisionCheck(rename, for: .selectNext, in: PanelKeyChoices(), actionKeys: [:], hotkeys: [], layout: swapped) == .reserved(rename))
    }

    /// Keys a list handles before the keys that move: Copy Text and Pin in Search Screenshots, and Quick Look in
    /// Clipboard History.
    @Test func theListsOwnKeysAreReserved() {
        let copyText = KeyCombination(key: KeyLayout.current.key(typing: "t"), modifiers: [.command, .shift])
        let quickLook = KeyCombination(key: .y, modifiers: .command)
        let pin = KeyCombination(key: KeyLayout.current.key(typing: "p"), modifiers: [.command, .shift])
        #expect(refusal(copyText) == .reserved(copyText))
        #expect(refusal(pin) == .reserved(pin))
        #expect(refusal(quickLook) == .reserved(quickLook))
    }
}
