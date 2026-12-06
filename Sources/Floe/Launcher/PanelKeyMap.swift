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
    private let usesArrows: Bool

    init(choices: PanelKeyChoices) {
        var keysByCommand: [PanelCommand: KeyCombination] = [:]
        for command in PanelCommand.all {
            keysByCommand[command] = choices.key(for: command)
        }
        self.keysByCommand = keysByCommand
        commands = Dictionary(keysByCommand.map { ($0.value, $0.key) }) { first, _ in first }
        usesArrows = choices.usesArrows
    }

    /// The map of the keys in Settings, read again on each key press.
    static var current: PanelKeyMap {
        AppSettings.shared.panelKeyMap
    }

    /// The command the keys were recorded for, or nil when they are none.
    func command(for pressed: KeyCombination) -> PanelCommand? {
        commands[pressed]
    }

    func keys(for command: PanelCommand) -> KeyCombination? {
        keysByCommand[command]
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
        PanelKeyMap(choices: panelKeys)
    }
}
