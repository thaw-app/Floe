//
//  PanelKeyMap.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ThawUI

/// What the pressed keys do in the panel: the keys the user chose and the keys every list has. Every view that moves
/// a selection asks here, so a key recorded in Settings works in all of them.
@MainActor
struct PanelKeyMap {
    private let commands: [KeyCombination: PanelCommand]
    private let keysByCommand: [PanelCommand: KeyCombination]
    /// Whether the arrows move the selection: as the user chose, or on again while a direction has no key that works.
    let usesArrows: Bool

    /// Keys that are now one of Floe's `hotkeys` are left out: the Mac takes those before the panel sees them. The
    /// arrows come back while a direction has no key left, so the selection can always move.
    init(choices: PanelKeyChoices, hotkeys: Set<KeyCombination> = []) {
        var keysByCommand: [PanelCommand: KeyCombination] = [:]
        for command in PanelCommand.all {
            if let key = choices.key(for: command), !hotkeys.contains(key) {
                keysByCommand[command] = key
            }
        }
        self.keysByCommand = keysByCommand
        commands = Dictionary(keysByCommand.map { ($0.value, $0.key) }) { first, _ in first }
        let bothDirections = keysByCommand[.selectNext] != nil && keysByCommand[.selectPrevious] != nil
        usesArrows = choices.usesArrows || !bothDirections
    }

    /// No keys of the user's, and the arrows on: the map before anything is recorded.
    static let standard = PanelKeyMap(choices: PanelKeyChoices())

    /// The command the keys were recorded for, or nil when they are none.
    func command(for pressed: KeyCombination) -> PanelCommand? {
        commands[pressed]
    }

    func keys(for command: PanelCommand) -> KeyCombination? {
        keysByCommand[command]
    }

    /// The arrows can be switched off only while both directions have keys that work.
    var canTurnOffArrows: Bool {
        keysByCommand[.selectNext] != nil && keysByCommand[.selectPrevious] != nil
    }

    /// How far the keys move a list's selection, or nil when they don't. A recorded key needs exactly its modifiers;
    /// the arrows and their kin move whatever is held, as they always have, unless the arrows were switched off.
    /// `arrowsAlways` keeps them for extension views, whose actions can take a recorded key.
    func navigationDelta(for pressed: KeyCombination, arrowsAlways: Bool = false) -> Int? {
        switch command(for: pressed) {
        case .selectNext: return 1
        case .selectPrevious: return -1
        default: break
        }
        guard let delta = Shortcuts.fixedNavigationDelta(UInt16(pressed.key.rawValue)) else { return nil }
        return usesArrows || arrowsAlways || abs(delta) != 1 ? delta : nil
    }
}

extension PanelKeyMap {
    /// How far a key press moves a list's selection, with only the modifiers keys are recorded with.
    func navigationDelta(for event: NSEvent, arrowsAlways: Bool = false) -> Int? {
        navigationDelta(for: Self.pressed(event), arrowsAlways: arrowsAlways)
    }

    static func pressed(_ event: NSEvent) -> KeyCombination {
        ActionKeys.pressed(event.keyCode, event.modifierFlags.intersection([.command, .shift, .option, .control]))
    }
}

extension AppSettings {
    @MainActor
    var panelKeyMap: PanelKeyMap {
        PanelKeyMap(choices: panelKeys, hotkeys: floeHotkeys)
    }

    /// Why the command's keys no longer work, when one of Floe's hotkeys took them after they were recorded.
    @MainActor
    func panelKeyLostToHotkey(_ command: PanelCommand) -> PanelKeyCollisionCheck? {
        guard let key = panelKeys.key(for: command), floeHotkeys.contains(key) else { return nil }
        return .hotkey(key)
    }
}
