//
//  PanelKeyMap.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ThawUI

/// What the pressed keys do in the panel: the keys the user chose, Floe's where they chose none, and the keys every
/// list has. Every view that moves a selection asks here, so a key recorded in Settings works in all of them.
@MainActor
struct PanelKeyMap {
    private let commands: [KeyCombination: PanelCommand]
    private let keysByCommand: [PanelCommand: KeyCombination]
    /// Whether the arrows move the selection: as the user chose, or on again while a direction has no key that works.
    let usesArrows: Bool

    /// taken are keys the user gave actions. Before quick picks, an action could have ⌘1: it keeps it, and the
    /// quick pick Floe gave the same keys has none, in every list alike. Keys that are now one of Floe's hotkeys
    /// are left out: the Mac takes those before the panel sees them. The arrows come back while a direction has no
    /// key left, so the selection can always move.
    init(choices: PanelKeyChoices, layout: KeyLayout = .current, taken: Set<KeyCombination> = [], hotkeys: Set<KeyCombination> = []) {
        let defaults = PanelKeyChoices.defaults(on: layout).filter { !taken.contains($0.value) }
        // Keys from a settings file edited by hand that Settings would have refused are left out, and so are quick picks
        // an action also has, which sync can bring from two Macs: Floe's keys stand.
        var choices = choices
        choices.keys = choices.keys.filter { command, key in
            !PanelKeyCollisionCheck.refuses(key, on: layout) && !(command.isQuickPick && taken.contains(key))
        }
        var keysByCommand: [PanelCommand: KeyCombination] = [:]
        for command in PanelCommand.all {
            if let key = choices.key(for: command, defaults: defaults), !hotkeys.contains(key) {
                keysByCommand[command] = key
            }
        }
        self.keysByCommand = keysByCommand
        commands = Dictionary(keysByCommand.map { ($0.value, $0.key) }) { first, _ in first }
        let bothDirections = keysByCommand[.selectNext] != nil && keysByCommand[.selectPrevious] != nil
        usesArrows = choices.usesArrows || !bothDirections
    }

    /// Floe's own keys and the arrows, before anything is recorded. Built on each use, as Floe's keys follow the layout.
    static var standard: PanelKeyMap {
        PanelKeyMap(choices: PanelKeyChoices())
    }

    /// The command the keys were recorded for, or Floe's for them; nil when they are none.
    func command(for pressed: KeyCombination) -> PanelCommand? {
        commands[pressed]
    }

    /// The keys in force on each command, for the Actions page, which refuses them to rows. A key Floe gave a command
    /// that an action already has is the action's, so it is not among them.
    var inForce: [KeyCombination: PanelCommand] {
        commands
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

/// The settings' map, built again only when the keys, the actions' keys, Floe's hotkeys or the keyboard layout change. Building one
/// reads the layout for every digit, which on some layouts means looking through every key.
@MainActor
final class PanelKeyMapCache {
    private var built: (choices: PanelKeyChoices, taken: Set<KeyCombination>, hotkeys: Set<KeyCombination>, map: PanelKeyMap)?
    private var observer: (any NSObjectProtocol)?

    init() {
        observer = NotificationCenter.default.addObserver(forName: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutChanged() }
        }
    }

    func map(choices: PanelKeyChoices, taken: Set<KeyCombination>, hotkeys: Set<KeyCombination> = [], layout: @autoclosure () -> KeyLayout = .current) -> PanelKeyMap {
        if let built, built.choices == choices, built.taken == taken, built.hotkeys == hotkeys {
            return built.map
        }
        let map = PanelKeyMap(choices: choices, layout: layout(), taken: taken, hotkeys: hotkeys)
        built = (choices, taken, hotkeys, map)
        return map
    }

    func layoutChanged() {
        built = nil
    }
}

extension AppSettings {
    @MainActor
    var panelKeyMap: PanelKeyMap {
        panelKeyCache.map(choices: panelKeys, taken: Set(actionChoices.values.flatMap(\.shortcuts.values)), hotkeys: floeHotkeys)
    }

    /// Why the command's keys no longer work, when one of Floe's hotkeys took them after they were recorded.
    @MainActor
    func panelKeyLostToHotkey(_ command: PanelCommand) -> PanelKeyCollisionCheck? {
        guard let key = panelKeys.key(for: command), floeHotkeys.contains(key) else { return nil }
        return .hotkey(key)
    }

    /// Why quick picks the user left as they were have none of Floe's keys: another command or an action has them.
    /// actionKeys gives the titles of the actions' keys, and is read only when a quick pick has lost its keys.
    @MainActor
    func quickPicksGivenAway(actionKeys: () -> [KeyCombination: String]) -> [PanelCommand: PanelKeyCollisionCheck] {
        let map = panelKeyMap
        let lost = PanelCommand.quickPickSlots.map(PanelCommand.quickPick).filter { map.keys(for: $0) == nil && panelKeys.isDefault([$0]) }
        guard !lost.isEmpty else { return [:] }
        let floes = PanelKeyChoices.defaults()
        let titles = actionKeys()
        var reasons: [PanelCommand: PanelKeyCollisionCheck] = [:]
        // A hotkey that took Floe's keys has its own line, from panelKeyLostToHotkey.
        for pick in lost {
            guard let keys = floes[pick], !floeHotkeys.contains(keys) else { continue }
            if let other = PanelCommand.all.first(where: { map.keys(for: $0) == keys }) {
                reasons[pick] = .takenByCommand(keys, other)
            } else if let title = titles[keys] {
                reasons[pick] = .takenByAction(keys, title: title)
            }
        }
        return reasons
    }
}
