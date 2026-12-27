//
//  Model+Showing.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension LauncherModel {
    /// Reads again what may have changed while the panel was away: scripts, hosts, shortcuts, permissions and
    /// stale search data. Called once the panel is on screen, so none of it holds the shortcut up.
    func panelDidShow() {
        pointerRest.rest()
        catalog.reloadScripts(quietly: true)
        catalog.reloadSSHHosts()
        rereadAppUse()
        features.shortcuts.reload()
        // A grant made in System Settings with no request from Floe is noticed here.
        menuBarSearch.warm()
        ExchangeRateUpdater.shared.refreshIfStale()
        features.checkpoints.reload()
        if FileIndexService.shared.isOn {
            RecentFileUse.shared.refreshIfStale()
        }
    }

    /// Reads the apps' use again when the last reading is old. A reading that changes something orders a search
    /// already on screen again; the list with no query does not rank by it.
    @discardableResult
    func rereadAppUse() -> Task<Void, Never>? {
        guard let reading = appUse.refreshIfStale(apps: catalog.apps) else { return nil }
        return Task { [weak self] in
            guard await reading.value, let self, !query.isEmpty else { return }
            refreshKeepingChoice()
        }
    }

    /// Searches again for an answer that came late. A row the user moved to stays selected, so Return opens what
    /// they chose; otherwise the first row is.
    func refreshKeepingChoice() {
        refresh(keeping: selection > 0 ? selectedRootItem?.id : nil)
    }

    /// Searches again and keeps the selection on a row that is still listed.
    func refresh(keeping id: String?) {
        refresh()
        if let id, let index = results.firstIndex(where: { $0.id == id }) {
            selection = index
        }
    }

    /// Asks the scope on screen again, after something it lists changed. Its rows stay until the new ones are there,
    /// and an ordinary search is left as it is.
    func rereadScope() {
        guard let match = activeScope else { return }
        let context = searchContext()
        followUpdates(of: match, context: context)
        if !isAwaitingResults {
            showScoped(match.rows(match.scope.results(for: match.text, context: context)))
        }
    }

    /// Keep Awake was turned on or off, or given another end. Rows about it are made again; any other search is left alone.
    func awakeChanged() {
        guard results.contains(where: { if case .awake = $0.item { true } else { false } }) else { return }
        let selected = selection == 0 ? nil : selectedRootItem?.id
        activeScope = nil
        refresh(keeping: selected)
    }

    /// Rows that arrived after the query was typed. A selection the user moved stays on its row.
    func showScoped(_ rows: [RootResult]) {
        show(rows, keeping: selection == 0 ? nil : selectedRootItem?.id)
    }
}
