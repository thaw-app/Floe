//
//  Model+Fallbacks.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension Fallback {
    /// The fallback a result is, or the one it would be: a link or a command that takes typed text. A shell row
    /// is one only where it is listed among the fallbacks, since a command line shows up in other places too.
    static func of(_ item: RootItem, listed: Bool) -> Fallback? {
        switch item {
        case .shell: listed ? .shell : nil
        case .searchFiles: .searchFiles
        case .askAI: .askAI
        case let .quicklink(link, _, _, _): accepts(link) ? .quicklink(link.id) : nil
        case let .fallbackCommand(command, _): .command(command.id)
        case let .command(command): accepts(command) && !command.arguments.isEmpty ? .command(command.id) : nil
        default: nil
        }
    }
}

extension LauncherModel {
    /// The fallbacks in their order, as the Fallbacks page writes them out the first time the order changes.
    private var fallbackIDs: [String] {
        settings.fallbacks ?? Fallback.order(chosen: nil, quicklinks: QuicklinkStore.shared.links).map(\.id)
    }

    private func isListedFallback(_ id: String) -> Bool {
        results.contains { $0.id == id && $0.section == FallbackSearchProvider.section }
    }

    /// The fallbacks under this search, in their order. One that cannot answer the search is not among them.
    private var listedFallbacks: [String] {
        results.filter { $0.section == FallbackSearchProvider.section }.compactMap { Fallback.of($0.item, listed: true)?.id }
    }

    /// The rows that manage the fallbacks from a result: one that is a fallback moves among the ones listed and
    /// can be removed, and a link or a command that takes typed text can be added.
    func fallbackActions(for item: RootItem) -> [ItemAction] {
        let listed = isListedFallback(item.id)
        guard let fallback = Fallback.of(item, listed: listed) else { return [] }
        guard fallbackIDs.contains(fallback.id) else {
            let add = ItemAction(title: String(localized: "Add to Fallbacks", bundle: .floe), symbol: "plus.circle") { [weak self] in
                self?.setFallback(fallback, chosen: true)
            }
            return [add]
        }
        var rows: [ItemAction] = []
        let shown = listedFallbacks
        if listed, let index = shown.firstIndex(of: fallback.id) {
            if index > 0 {
                rows.append(ItemAction(title: String(localized: "Move Up in Fallbacks", bundle: .floe), symbol: "arrow.up") { [weak self] in
                    self?.moveFallback(fallback, by: -1, keeping: item)
                })
            }
            if index < shown.count - 1 {
                rows.append(ItemAction(title: String(localized: "Move Down in Fallbacks", bundle: .floe), symbol: "arrow.down") { [weak self] in
                    self?.moveFallback(fallback, by: 1, keeping: item)
                })
            }
        }
        rows.append(ItemAction(title: String(localized: "Remove from Fallbacks", bundle: .floe), symbol: "minus.circle") { [weak self] in
            self?.setFallback(fallback, chosen: false)
        })
        return rows
    }

    /// Swaps a fallback with the one listed before or after it, and keeps the selection on its row.
    func moveFallback(_ fallback: Fallback, by offset: Int, keeping item: RootItem) {
        settings.fallbacks = Fallback.moving(fallback.id, by: offset, in: fallbackIDs, shown: listedFallbacks)
        refresh(keeping: item.id)
    }

    func setFallback(_ fallback: Fallback, chosen: Bool) {
        let others = fallbackIDs.filter { $0 != fallback.id }
        settings.fallbacks = chosen ? others + [fallback.id] : others
        panelHost.showHUD(chosen ? String(localized: "Added to Fallbacks", bundle: .floe) : String(localized: "Removed from Fallbacks", bundle: .floe))
        refresh()
    }
}
