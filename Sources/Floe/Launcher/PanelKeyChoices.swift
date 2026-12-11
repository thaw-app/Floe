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
    /// Runs the row at this place in the list, counted from 0.
    case quickPick(Int)

    static let quickPickSlots = 0 ..< 9

    static var all: [PanelCommand] {
        [.selectNext, .selectPrevious] + quickPickSlots.map { .quickPick($0) }
    }

    var isQuickPick: Bool {
        if case .quickPick = self {
            return true
        }
        return false
    }

    /// The name it is saved and synced by.
    var rawValue: String {
        switch self {
        case .selectNext: "selectNext"
        case .selectPrevious: "selectPrevious"
        case let .quickPick(slot): "quickPick\(slot + 1)"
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
        case let .quickPick(slot): String(localized: "Run Result \(slot + 1)", bundle: .floe, comment: "A launcher command: run the result at this place in the list, such as Run Result 3.")
        }
    }
}

/// How the quick-pick keys are shown beside the rows they run.
nonisolated enum QuickPickHints: String, Codable, CaseIterable, Sendable {
    case always
    case whileHeld
    case never
}

/// The keys the user gave the panel's commands. Only what differs from Floe's keys is kept, so Floe's can change later.
nonisolated struct PanelKeyChoices: Equatable, Sendable {
    /// Keys in place of Floe's.
    var keys: [PanelCommand: KeyCombination] = [:]
    /// Commands whose keys from Floe the user took off.
    var cleared: Set<PanelCommand> = []
    /// The arrow keys no longer move the selection. Only while both directions have keys of their own.
    var arrowsOff = false
    /// The quick-pick keys also run the rows of extensions' lists and grids. Off, as extensions are made for Raycast,
    /// which has no quick picks.
    var quickPickInExtensions = false

    init() {
        // Nothing chosen.
    }

    /// Floe's keys: Command and a digit for each quick pick. The digit is the key that types it on the layout, or its
    /// key on a US keyboard where none does without Shift.
    @MainActor
    static func defaults(on layout: KeyLayout = .current) -> [PanelCommand: KeyCombination] {
        var keys: [PanelCommand: KeyCombination] = [:]
        for slot in PanelCommand.quickPickSlots {
            keys[.quickPick(slot)] = KeyCombination(key: layout.key(typing: Character("\(slot + 1)")), modifiers: .command)
        }
        return keys
    }

    /// The keys in force for a command: the user's, none when they were taken off, or else Floe's.
    @MainActor
    func key(for command: PanelCommand, on layout: KeyLayout = .current) -> KeyCombination? {
        key(for: command, defaults: Self.defaults(on: layout))
    }

    /// The keys in force for a command, with Floe's already looked up: each lookup reads the Mac's keyboard layout.
    /// Floe's keys give way to keys the user recorded for another command, such as ⌘1 to move the selection from
    /// before quick picks had it.
    func key(for command: PanelCommand, defaults: [PanelCommand: KeyCombination]) -> KeyCombination? {
        if let own = keys[command] {
            return own
        }
        guard !cleared.contains(command), let standard = defaults[command] else { return nil }
        return keys.values.contains(standard) ? nil : standard
    }

    /// Gives a command keys, or takes them off with nil. A direction left without keys brings the arrows back, so
    /// the selection can always move. Settings goes through trySet, which refuses keys another command has, so a
    /// quick pick is never given Floe's keys while they are another command's.
    @MainActor
    mutating func set(_ newKeys: KeyCombination?, for command: PanelCommand, on layout: KeyLayout = .current) {
        let floes = Self.defaults(on: layout)[command]
        if let newKeys {
            keys[command] = newKeys == floes ? nil : newKeys
            cleared.remove(command)
        } else {
            keys[command] = nil
            if floes == nil {
                cleared.remove(command)
            } else {
                cleared.insert(command)
            }
        }
        if !canTurnOffArrows {
            arrowsOff = false
        }
    }

    /// Read as on unless both directions have keys, also when a synced record says otherwise.
    var usesArrows: Bool {
        !arrowsOff || !canTurnOffArrows
    }

    /// The arrows can be switched off only while both directions have other keys. Floe gives them none.
    var canTurnOffArrows: Bool {
        keys[.selectNext] != nil && keys[.selectPrevious] != nil
    }
}

extension PanelKeyChoices: Codable {
    private enum CodingKeys: String, CodingKey {
        case keys, cleared, arrowsOff, quickPickInExtensions
    }

    /// A key that is missing reads as nothing chosen, and a command this version doesn't know is skipped.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let named = try container.decodeIfPresent([String: KeyCombination].self, forKey: .keys) ?? [:]
        keys = Dictionary(uniqueKeysWithValues: named.compactMap { name, keys in PanelCommand(rawValue: name).map { ($0, keys) } })
        cleared = Set(try (container.decodeIfPresent([String].self, forKey: .cleared) ?? []).compactMap(PanelCommand.init(rawValue:)))
        arrowsOff = try container.decodeIfPresent(Bool.self, forKey: .arrowsOff) ?? false
        quickPickInExtensions = try container.decodeIfPresent(Bool.self, forKey: .quickPickInExtensions) ?? false
    }

    /// Cleared commands are written in order, so sync doesn't read a set's changing order as an edit.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Dictionary(uniqueKeysWithValues: keys.map { ($0.key.rawValue, $0.value) }), forKey: .keys)
        try container.encode(cleared.map(\.rawValue).sorted(), forKey: .cleared)
        try container.encode(arrowsOff, forKey: .arrowsOff)
        try container.encode(quickPickInExtensions, forKey: .quickPickInExtensions)
    }
}

extension PanelKeyChoices {
    /// Switches the arrows on, or off while both directions have keys of their own.
    mutating func setUsesArrows(_ isOn: Bool) {
        arrowsOff = !isOn && canTurnOffArrows
    }

    /// Floe's keys again for these commands. Restoring a direction turns the arrows back on.
    mutating func restoreDefaults(_ commands: [PanelCommand]) {
        for command in commands {
            keys[command] = nil
            cleared.remove(command)
        }
        if !canTurnOffArrows {
            arrowsOff = false
        }
    }

    /// Whether these commands are as Floe set them, with no keys of the user's and none taken off, and the arrows on
    /// when a direction is among them. A quick pick whose keys another command has is as Floe set it: Restore
    /// Defaults would change nothing, and the Keyboard page says who has the keys.
    func isDefault(_ commands: [PanelCommand]) -> Bool {
        let moves = commands.contains(.selectNext) || commands.contains(.selectPrevious)
        return commands.allSatisfy { keys[$0] == nil && !cleared.contains($0) } && !(moves && arrowsOff)
    }
}

extension QuickPickHints {
    var title: String {
        switch self {
        case .always: String(localized: "Always", bundle: .floe, comment: "When the quick-pick keys are shown beside the results.")
        case .whileHeld: String(localized: "While Held", bundle: .floe, comment: "When the quick-pick keys are shown beside the results: only while their modifier keys are held.")
        case .never: String(localized: "Never", bundle: .floe, comment: "When the quick-pick keys are shown beside the results.")
        }
    }
}
