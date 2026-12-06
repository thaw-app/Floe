//
//  PanelKeyChoices.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import ThawUI

/// What a key can do in the panel, whichever view is on screen.
nonisolated enum PanelCommand: Hashable, Sendable {
    case selectNext
    case selectPrevious

    static var all: [PanelCommand] {
        [.selectNext, .selectPrevious]
    }

    /// The name it is saved and synced by.
    var rawValue: String {
        switch self {
        case .selectNext: "selectNext"
        case .selectPrevious: "selectPrevious"
        }
    }

    init?(rawValue: String) {
        guard let command = Self.all.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = command
    }

    /// The command's name in Settings.
    var title: String {
        switch self {
        case .selectNext: String(localized: "Select Next", bundle: .floe, comment: "A launcher command: move the selection to the next result.")
        case .selectPrevious: String(localized: "Select Previous", bundle: .floe, comment: "A launcher command: move the selection to the previous result.")
        }
    }
}

/// The keys the user gave the panel's commands.
nonisolated struct PanelKeyChoices: Equatable, Sendable {
    var keys: [PanelCommand: KeyCombination] = [:]
    /// The arrow keys no longer move the selection. Only while both directions have keys of their own.
    var arrowsOff = false

    init() {
        // Nothing chosen.
    }

    func key(for command: PanelCommand) -> KeyCombination? {
        keys[command]
    }

    /// Gives a command keys, or takes them off with nil. A direction left without keys brings the arrows back, so
    /// the selection can always move.
    mutating func set(_ newKeys: KeyCombination?, for command: PanelCommand) {
        keys[command] = newKeys
        if !canTurnOffArrows {
            arrowsOff = false
        }
    }

    /// Read as on unless both directions have keys, also when a synced record says otherwise.
    var usesArrows: Bool {
        !arrowsOff || !canTurnOffArrows
    }

    /// The arrows can be switched off only while both directions have other keys.
    var canTurnOffArrows: Bool {
        keys[.selectNext] != nil && keys[.selectPrevious] != nil
    }
}

extension PanelKeyChoices: Codable {
    private enum CodingKeys: String, CodingKey {
        case keys, arrowsOff
    }

    /// A key that is missing reads as nothing chosen, and a command this version doesn't know is skipped.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let named = try container.decodeIfPresent([String: KeyCombination].self, forKey: .keys) ?? [:]
        keys = Dictionary(uniqueKeysWithValues: named.compactMap { name, keys in PanelCommand(rawValue: name).map { ($0, keys) } })
        arrowsOff = try container.decodeIfPresent(Bool.self, forKey: .arrowsOff) ?? false
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Dictionary(uniqueKeysWithValues: keys.map { ($0.key.rawValue, $0.value) }), forKey: .keys)
        try container.encode(arrowsOff, forKey: .arrowsOff)
    }
}

extension PanelKeyChoices {
    /// Switches the arrows on, or off while both directions have keys of their own.
    mutating func setUsesArrows(_ isOn: Bool) {
        arrowsOff = !isOn && canTurnOffArrows
    }

    /// No keys for these commands again. Taking a direction's keys off turns the arrows back on.
    mutating func restoreDefaults(_ commands: [PanelCommand]) {
        for command in commands {
            keys[command] = nil
        }
        if !canTurnOffArrows {
            arrowsOff = false
        }
    }

    /// Whether these commands have no keys of the user's, and the arrows are on when a direction is among them.
    func isDefault(_ commands: [PanelCommand]) -> Bool {
        let moves = commands.contains(.selectNext) || commands.contains(.selectPrevious)
        return commands.allSatisfy { keys[$0] == nil } && !(moves && arrowsOff)
    }

    /// The keys in force on each command, for the Actions page, which refuses them to rows.
    var inForce: [KeyCombination: PanelCommand] {
        var keys: [KeyCombination: PanelCommand] = [:]
        for command in PanelCommand.all {
            if let key = key(for: command) {
                keys[key] = command
            }
        }
        return keys
    }
}
