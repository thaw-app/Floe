//
//  Screenshots+Keys.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

extension ScreenshotSearchModel {
    /// Command with plus or minus makes the grid's thumbnails larger or smaller, by the key's place, and Command
    /// with zero the size they start at. Plus is typed with Shift on most layouts, so Shift may be held with it.
    func resizeTiles(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> Bool {
        guard layout == .grid else { return false }
        switch keyCode {
        case 24 where flags.subtracting(.shift) == .command: tileSize = ScreenshotTileSize.stepped(from: tileSize, larger: true)
        case 27 where flags == .command: tileSize = ScreenshotTileSize.stepped(from: tileSize, larger: false)
        case 29 where flags == .command: tileSize = ScreenshotTileSize.standard
        default: return false
        }
        return true
    }
}

extension Screenshots {
    /// The move a key press makes. Select Next and Select Previous act as ↓ and ↑, as in an extension's grid; the
    /// other keys work without ⌘, ⌥ or ⌃, and ↑ and ↓ only while the arrows are on.
    @MainActor
    static func move(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags, keys: PanelKeyMap) -> Move? {
        let pressed = ActionKeys.pressed(keyCode, flags.intersection([.command, .shift, .option, .control]))
        switch keys.command(for: pressed) {
        case .selectNext: return .down
        case .selectPrevious: return .up
        case .quickPick, nil: break
        }
        guard flags.isDisjoint(with: [.command, .option, .control]), let move = move(keyCode) else { return nil }
        return (move == .up || move == .down) && keys.navigationDelta(for: pressed) == nil ? nil : move
    }
}
