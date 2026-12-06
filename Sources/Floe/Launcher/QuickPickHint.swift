//
//  QuickPickHint.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import SwiftUI
import ThawUI

/// The quick-pick keys a row shows beside it.
enum QuickPickHint {
    /// The keys that run the row at this place, when they are to be shown: always, never, or while exactly their
    /// modifiers are held. Nil past the ninth row and for a place whose keys were taken off.
    @MainActor
    static func keys(forRow index: Int, map: PanelKeyMap, mode: QuickPickHints, held: NSEvent.ModifierFlags) -> KeyCombination? {
        guard PanelCommand.quickPickSlots.contains(index), let keys = map.keys(for: .quickPick(index)) else { return nil }
        switch mode {
        case .always:
            return keys
        case .never:
            return nil
        case .whileHeld:
            let down = Modifiers(nsEventFlags: held.intersection([.command, .shift, .option, .control]))
            return down == keys.modifiers ? keys : nil
        }
    }
}

extension LauncherModel {
    /// The quick-pick keys the row at this place shows, as Settings asks.
    func quickPickHint(forRow index: Int) -> KeyCombination? {
        QuickPickHint.keys(forRow: index, map: settings.panelKeyMap, mode: settings.quickPickHints, held: heldModifiers)
    }

    /// Notes the modifier keys that are down, for the quick-pick keys shown while held. Other flags, such as Caps
    /// Lock, are left out.
    func hold(_ flags: NSEvent.ModifierFlags) {
        let held = flags.intersection([.command, .shift, .option, .control])
        if heldModifiers != held {
            heldModifiers = held
        }
    }

    /// The keys the first nine rows show, by place, for views that draw them as values.
    func quickPickHints() -> [KeyCombination?] {
        let map = settings.panelKeyMap
        return PanelCommand.quickPickSlots.map { QuickPickHint.keys(forRow: $0, map: map, mode: settings.quickPickHints, held: heldModifiers) }
    }
}

extension [KeyCombination?] {
    /// The keys the row at this place shows, nil past the ninth.
    func hint(at index: Int) -> KeyCombination? {
        indices.contains(index) ? self[index] : nil
    }
}

/// A row's quick-pick keys at its trailing edge, or nothing.
struct QuickPickCap: View {
    let keys: KeyCombination?

    var body: some View {
        if let keys {
            KeyCap(keys.displayValue)
        }
    }
}
