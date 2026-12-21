//
//  Model+Favorites.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension LauncherModel {
    func alias(for item: RootItem) -> String? {
        RootSearch.alias(for: item, aliases: settings.aliases)
    }

    func isFavorite(_ item: RootItem) -> Bool {
        settings.favorites.contains(item.id)
    }

    /// The favorites as the empty search lists them: in their order, without the ones whose result is gone.
    private var listedFavorites: [String] {
        let favorites = Set(settings.favorites)
        return results.map(\.id).filter(favorites.contains)
    }

    /// The rows that move a favorite among the others, each only when there is a favorite that way. Only in the
    /// empty search, where the favorites are listed in their order.
    func favoriteMoves(for item: RootItem) -> [ItemAction] {
        guard query.isEmpty, let index = listedFavorites.firstIndex(of: item.id) else { return [] }
        var moves: [ItemAction] = []
        if index > 0 {
            moves.append(ItemAction(title: String(localized: "Move Up in Favorites", bundle: .floe), symbol: "arrow.up", id: .moveFavoriteUp) { [weak self] in
                self?.moveFavorite(item, by: -1)
            })
        }
        if index < listedFavorites.count - 1 {
            moves.append(ItemAction(title: String(localized: "Move Down in Favorites", bundle: .floe), symbol: "arrow.down", id: .moveFavoriteDown) { [weak self] in
                self?.moveFavorite(item, by: 1)
            })
        }
        return moves
    }

    /// Swaps a favorite with the one listed before or after it, and keeps the selection on it.
    func moveFavorite(_ item: RootItem, by offset: Int) {
        guard query.isEmpty else { return }
        let moved = Fallback.moving(item.id, by: offset, in: settings.favorites, shown: listedFavorites)
        guard moved != settings.favorites else { return }
        settings.favorites = moved
        refresh(keeping: item.id)
    }

    func toggleFavorite(_ item: RootItem) {
        if case .searchFiles = item {
            // The fallback row names a query, not a thing: it has no favorites entry.
            return
        }
        if item.isScopeResult {
            return
        }
        if case .askAI = item {
            return
        }
        if let index = settings.favorites.firstIndex(of: item.id) {
            settings.favorites.remove(at: index)
            panelHost.showHUD(String(localized: "Removed from Favorites", bundle: .floe))
        } else {
            settings.favorites.append(item.id)
            panelHost.showHUD(String(localized: "Added to Favorites", bundle: .floe))
        }
        refresh()
    }
}
