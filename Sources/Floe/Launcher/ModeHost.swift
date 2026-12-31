//
//  ModeHost.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What a mode's model asks of the launcher around it. The launcher model fills these in;
/// the defaults keep a mode's model usable on its own.
struct ModeHost {
    var showHUD: (String) -> Void = { _ in
        // No HUD.
    }

    var hidePanel: () -> Void = { /* no panel */ }
    /// Hides the panel and returns it to the root, as opening a result does.
    var dismiss: () -> Void = { /* no panel */ }
    /// Puts the keyboard back in the search field.
    var refocus: () -> Void = { /* no field */ }
    /// Backspace in an empty search field can undo the alias that opened this view.
    var openedByAlias = false
    /// Leaves the mode for the root search.
    var close: () -> Void = { /* no root search */ }
    /// Leaves for the root search with a text typed into it.
    var search: (String) -> Void = { _ in
        // No root search.
    }

    /// Leaves for the root search with the folders a file can be moved into.
    var moveToFolder: (URL) -> Void = { _ in
        // No root search.
    }

    /// Opens or closes the Actions menu of the view on screen.
    var showActions: () -> Void = { /* no menu */ }
    /// Whether the launcher is on screen, for work that finishes after the user may have opened it again.
    var isPanelShown: () -> Bool = { false }
    /// Puts text into the app the user came from, as a snippet is pasted.
    var paste: (String) -> Void = { _ in
        // No app to paste into.
    }

    /// The keys that move the selection, as set in Settings. Read on each key press, so a change applies at once.
    var panelKeys: () -> PanelKeyMap = { .standard }

    /// Keeps a receipt of something that changed the Mac.
    var record: (Receipt) -> Void = { _ in
        // No receipts.
    }

    /// Notes that a row of an Actions menu was run, and answers when one last was.
    var usedAction: (ActionID) -> Void = { _ in
        // Nothing remembers it.
    }

    var lastUsedAction: (ActionID) -> Date? = { _ in nil }

    /// What the rows of a file's Actions menu need from the launcher, in a view that lists files.
    func actionHost(preferredApps: [RoleApp]) -> ActionHost {
        ActionHost(showHUD: showHUD, dismiss: dismiss, preferredApps: preferredApps, record: record, search: search, moveToFolder: moveToFolder, used: usedAction, lastUsed: lastUsedAction)
    }
}
