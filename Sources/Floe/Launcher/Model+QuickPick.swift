//
//  Model+QuickPick.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import ThawUI

/// ⌘1 to ⌘9, or the keys recorded in their place, run a row of Floe's own lists by its place, as Return on it would.
extension LauncherModel {
    /// True when the keys are a quick pick on a list that has them: the row at that place runs, or, with no row
    /// there, the Mac beeps. Notes and Ask AI leave the keys alone; extension views have `handleQuickPick(_:in:)`.
    func handleQuickPick(_ pressed: KeyCombination, on screen: OnScreen) -> Bool {
        guard case let .quickPick(slot)? = settings.panelKeyMap.command(for: pressed) else { return false }
        let ran: Bool
        switch screen {
        case .rootSearch:
            ran = results.indices.contains(slot)
            if ran {
                activate(results[slot].item, flags: [])
            }
        case .clipboardHistory:
            ran = clipboardHistory.runRow(at: slot)
        case .fileSearch:
            ran = fileSearch.runRow(at: slot)
        case .menuBarSearch:
            // While an item is renamed, every key is its field's.
            guard menuBarSearch.renamingItem == nil else { return false }
            ran = menuBarSearch.runRow(at: slot)
        default:
            return false
        }
        if !ran {
            beep()
        }
        return true
    }
}

extension LauncherModel {
    /// A quick pick in an extension's list or grid, when Settings lets the keys reach extensions: the row at that place
    /// is selected and its main action runs, as Return would. With no row there, the Mac beeps.
    func handleQuickPick(_ pressed: KeyCombination, in session: ExtensionSession) -> Bool {
        guard settings.panelKeys.quickPickInExtensions, session.hasRowsToPick,
              case let .quickPick(slot)? = settings.panelKeyMap.command(for: pressed)
        else { return false }
        guard session.rows.indices.contains(slot) else {
            beep()
            return true
        }
        session.runFirstAction(at: slot)
        return true
    }
}

extension ExtensionSession {
    /// A list or a grid, whose rows a quick pick can run; a detail or a form has none.
    var hasRowsToPick: Bool {
        !actionMenuOpen && (view?.type == "List" || view?.type == "Grid")
    }
}

extension ClipboardHistoryModel {
    /// Pastes the entry at this place, as Return on it would. False when there is none.
    func runRow(at index: Int) -> Bool {
        let entries = filteredEntries()
        guard entries.indices.contains(index) else { return false }
        paste(entries[index])
        return true
    }
}

extension FileSearchModel {
    /// Opens the file at this place, as Return on it would. False when there is none.
    func runRow(at index: Int) -> Bool {
        guard spotlight.results.indices.contains(index) else { return false }
        activate(spotlight.results[index], flags: [])
        return true
    }
}

extension MenuBarSearchModel {
    /// Opens the item at this place, as Return on it would. False when there is none.
    func runRow(at index: Int) -> Bool {
        guard results.indices.contains(index) else { return false }
        open(results[index].extra)
        return true
    }
}

extension OnScreen {
    var isRootSearch: Bool {
        if case .rootSearch = self {
            return true
        }
        return false
    }
}
