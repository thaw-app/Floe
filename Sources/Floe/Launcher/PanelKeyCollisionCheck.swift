//
//  PanelKeyCollisionCheck.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import ThawUI

/// Checks why a key can't be assigned in the Keyboard settings panel, returning the reason for the collision.
enum PanelKeyCollisionCheck: Equatable {
    /// One of Floe's own hotkeys, such as the one that opens it: the Mac takes it before the panel sees it.
    case hotkey(KeyCombination)
    /// With no modifier, or only Shift, the keys would type into the search field.
    case typing(KeyCombination)
    /// The panel, the search field or the main menu already use them.
    case reserved(KeyCombination)
    /// Another command has them.
    case takenByCommand(KeyCombination, PanelCommand)
    /// A row of the Actions menu has them, named by its title.
    case takenByAction(KeyCombination, title: String)

    /// Why these keys cannot be the command's, or nil when they can. `actionKeys` are the keys in force on the rows
    /// of every kind of result, by the title of the row that has them.
    @MainActor
    init?(
        _ keys: KeyCombination,
        for command: PanelCommand,
        in choices: PanelKeyChoices,
        actionKeys: [KeyCombination: String],
        hotkeys: Set<KeyCombination>,
        layout: KeyLayout = .current
    ) {
        if hotkeys.contains(keys) {
            self = .hotkey(keys)
        } else if Self.isReserved(keys, on: layout) {
            self = .reserved(keys)
        } else if Self.types(keys) {
            self = .typing(keys)
        } else if let other = PanelCommand.all.first(where: { $0 != command && choices.key(for: $0, on: layout) == keys }) {
            self = .takenByCommand(keys, other)
        } else if let title = actionKeys[keys] {
            self = .takenByAction(keys, title: title)
        } else {
            return nil
        }
    }

    private static let functionKeys: Set<KeyCode> = [
        .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12, .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20,
    ]

    /// Keys no command can have whatever else is set: ones that type into the search field, or that the panel keeps.
    /// The key map leaves them out also when they come from a settings file edited by hand.
    static func refuses(_ keys: KeyCombination, on layout: KeyLayout) -> Bool {
        types(keys) || isReserved(keys, on: layout)
    }

    /// Keys that type into the search field: any but a function key, with no modifier or only Shift.
    private static func types(_ keys: KeyCombination) -> Bool {
        keys.modifiers.isSubset(of: .shift) && !functionKeys.contains(keys.key)
    }

    /// The keys an action can't have, Return with any modifier, the keys every list uses whatever is held, ⌘E
    /// that renames in the menu bar search, and the keys some lists handle before the keys that move.
    @MainActor
    private static func isReserved(_ keys: KeyCombination, on layout: KeyLayout) -> Bool {
        if keys.key == .returnKey || AlternativeActionRules.listKeys.contains(keys.key) {
            return true
        }
        let rename = KeyCombination(key: layout.key(typing: "e"), modifiers: .command)
        // Keys lists handle before the keys that move. The notes write with ⌘E, make a note with ⌘N and open it
        // with ⌘O, and Clipboard History shows Quick Look with ⌘Y, all by the key's place, whatever the layout.
        // Search Screenshots copies a screenshot's text with ⌘⇧T and pins it with ⌘⇧P, by the letter.
        let lists: Set<KeyCombination> = [
            KeyCombination(key: .e, modifiers: .command),
            KeyCombination(key: .n, modifiers: .command),
            KeyCombination(key: .o, modifiers: .command),
            KeyCombination(key: .y, modifiers: .command),
            KeyCombination(key: layout.key(typing: "t"), modifiers: [.command, .shift]),
            KeyCombination(key: layout.key(typing: "p"), modifiers: [.command, .shift]),
        ]
        return keys == rename || lists.contains(keys) || AlternativeActionRules.reservedKeys(on: layout).contains(keys)
    }

    /// The line Settings shows under the row.
    var message: String {
        switch self {
        case let .hotkey(keys):
            String(localized: "\(keys.displayValue) is one of Floe's hotkeys, so it can't also work in the launcher.", bundle: .floe, comment: "The placeholder is a key combination, such as ⌥ ⇧ Space, that opens Floe or runs a command from anywhere.")
        case let .typing(keys):
            String(localized: "\(keys.displayValue) types into the search field. Hold ⌘, ⌥ or ⌃ with it.", bundle: .floe, comment: "The placeholder is a key combination, such as J or ⇧ J.")
        case let .reserved(keys):
            String(localized: "\(keys.displayValue) already does something in the launcher.", bundle: .floe, comment: "The placeholder is a key combination, such as ⌘ K.")
        case let .takenByCommand(keys, command):
            String(localized: "\(keys.displayValue) is already the keys for \(command.title).", bundle: .floe, comment: "The first placeholder is a key combination, such as ⌃ J; the second is the name of a launcher command, such as Select Next.")
        case let .takenByAction(keys, title):
            String(localized: "\(keys.displayValue) is already the keys for \(title).", bundle: .floe, comment: "The first placeholder is a key combination, such as ⌘ K; the second is the name of an action, such as Copy Path.")
        }
    }
}

extension PanelKeyChoices {
    /// Gives a command keys, or takes them off with nil, unless they are refused. Refused keys are not kept.
    @MainActor
    mutating func trySet(_ newKeys: KeyCombination?, for command: PanelCommand, actionKeys: [KeyCombination: String], hotkeys: Set<KeyCombination>) -> PanelKeyCollisionCheck? {
        if let newKeys, let refusal = PanelKeyCollisionCheck(newKeys, for: command, in: self, actionKeys: actionKeys, hotkeys: hotkeys) {
            return refusal
        }
        set(newKeys, for: command)
        return nil
    }
}
