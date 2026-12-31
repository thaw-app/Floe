//
//  Screenshots+Pins.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import ThawUI

/// Pinning a screenshot in Search Screenshots, which keeps upkeep from moving it to the Trash.
extension ScreenshotSearchModel {
    static var pinKeys: KeyCombination {
        KeyCombination(key: KeyLayout.current.key(typing: "p"), modifiers: [.command, .shift])
    }

    func isPinned(_ shot: Screenshot) -> Bool {
        pinned.contains(shot.id)
    }

    func pinTitle(for shot: Screenshot) -> String {
        isPinned(shot)
            ? String(localized: "Unpin Screenshot", bundle: .floe, comment: "An action that lets a screenshot be moved to the Trash again once it is old.")
            : String(localized: "Pin Screenshot", bundle: .floe, comment: "An action that keeps a screenshot from being moved to the Trash once it is old.")
    }

    /// The pin's key, unless the user gave it to one of a file's rows, which then keeps it.
    func pinKeys(for shot: Screenshot) -> KeyCombination? {
        rowKeys(for: shot).keys.values.contains(Self.pinKeys) ? nil : Self.pinKeys
    }

    func togglePin(_ shot: Screenshot) {
        let pins = !isPinned(shot)
        guard environment.setPinned(pins, shot.url) else {
            host.showHUD(String(localized: "Couldn’t change the pin of \(shot.name)", bundle: .floe, comment: "The placeholder is a screenshot's name."))
            return
        }
        if pins {
            pinned.insert(shot.id)
        } else {
            pinned.remove(shot.id)
        }
        host.showHUD(pins
            ? String(localized: "Pinned", bundle: .floe, comment: "Said after a screenshot was pinned.")
            : String(localized: "Unpinned", bundle: .floe, comment: "Said after a screenshot's pin was taken off."))
    }
}
