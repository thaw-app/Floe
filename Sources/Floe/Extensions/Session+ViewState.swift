//
//  Session+ViewState.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// What a session's view shows, derived from the last render (see ViewState.swift).
extension ExtensionSession {
    var screen: Node? {
        ViewState.screen(in: root)
    }

    var view: Node? {
        ViewState.view(in: root)
    }

    var isList: Bool {
        ViewState.isList(view)
    }

    var selectedRow: Row? {
        ViewState.selectedRow(rows, selection: selection)
    }

    var actionPanel: Node? {
        ViewState.actionPanel(view: view, selectedRow: selectedRow)
    }

    var actions: [Node] {
        ViewState.actions(in: actionPanel)
    }

    /// How a Grid lays out the rows on show; nil when the view is no Grid.
    var gridLayout: GridLayout? {
        guard let view, view.type == "Grid" else { return nil }
        return GridLayout(view: view, rows: rows)
    }

    /// ← and → in a Grid step to the item before or after; false when the view is no Grid or the menu is open.
    func stepInGrid(by delta: Int) -> Bool {
        guard !actionMenuOpen, let grid = gridLayout else { return false }
        arrowsMoved(to: grid.moved(from: min(selection, rows.count - 1), across: delta))
        return true
    }

    var menuEntries: [MenuEntry] {
        ViewState.menuEntries(in: actionPath.last ?? actionPanel, query: actionQuery)
    }

    /// Tells the extension which item is selected, by its `id` prop, whenever that changes.
    func reportSelection() {
        guard let view, view.handlers.contains("onSelectionChange") else { return }
        let id = selectedRow?.node.string("id")
        guard id != reportedItemID else { return }
        reportedItemID = id
        event(view, "onSelectionChange", [id.map { $0 as Any } ?? NSNull()])
    }

    /// Moves to the item `selectedItemId` names, once it is there and each time it names another.
    func followSelectedItem() {
        guard let wanted = view?.string("selectedItemId"), wanted != followedItemID,
              let index = rows.firstIndex(where: { $0.node.string("id") == wanted })
        else { return }
        followedItemID = wanted
        selection = index
    }

    /// The last rows came on screen: asks for the next page, once per page, while there is one and none is loading.
    func loadMore() {
        guard let view, view.handlers.contains("onLoadMore"), view.bool("hasMore"), !view.bool("isLoading"), loadMoreAsked != rows.count else { return }
        loadMoreAsked = rows.count
        event(view, "onLoadMore")
    }

    /// Moves within the action menu when it's open, else the list; large steps stop at the ends.
    func moveSelection(by delta: Int) {
        if actionMenuOpen {
            actionSelection = ViewState.clamp(actionSelection + delta, count: menuEntries.count)
        } else if let grid = gridLayout {
            guard !rows.isEmpty else { return }
            arrowsMoved(to: grid.moved(from: max(0, min(selection, rows.count - 1)), lines: delta))
        } else {
            arrowsMoved(to: ViewState.clamp(min(selection, rows.count - 1) + delta, count: rows.count))
        }
    }

    /// A double click: the row is selected, then Return's action runs.
    func runFirstAction(at index: Int) {
        selection = index
        if let action = actions.first {
            run(action)
        }
    }

    /// The arrows chose a row. It is said when they moved, and not at the end of a list, where they could not.
    func arrowsMoved(to index: Int) {
        // The row, not the index: a render that left fewer rows can leave the index past the last one.
        let before = selectedRow?.id
        selection = index
        if let node = selectedRow?.node, node.id != before {
            let title = node.string("title") ?? ""
            let isDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            Spoken.row(title.allSatisfy(\.isWhitespace) ? node.contentName(isDark: isDark) : title, node.string("subtitle"))
        }
    }
}

extension Node {
    /// What a Grid tile with no title shows, in words: its tooltip, or the emoji or two letters drawn in it.
    func contentName(isDark: Bool) -> String? {
        if let tooltip = (props["content"] as? [String: Any])?["tooltip"] as? String, !tooltip.allSatisfy(\.isWhitespace) {
            return tooltip
        }
        return Self.emoji(in: props["content"], isDark: isDark)
    }

    /// The short text under the value, source and light or dark wrappers Raycast allows, which the tile draws as it
    /// is. A longer string names a file or a symbol.
    private static func emoji(in content: Any?, isDark: Bool) -> String? {
        if let wrapped = content as? [String: Any] {
            // The one of a light and dark pair that the tile draws.
            let drawn = isDark ? wrapped["dark"] ?? wrapped["light"] : wrapped["light"] ?? wrapped["dark"]
            return emoji(in: wrapped["source"] ?? wrapped["value"] ?? drawn, isDark: isDark)
        }
        return (content as? String).flatMap { (1 ... 2).contains($0.count) ? $0 : nil }
    }
}
