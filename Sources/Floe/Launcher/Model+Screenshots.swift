//
//  Model+Screenshots.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Showing and leaving Search Screenshots. The search is ScreenshotSearchModel, what it keeps ScreenshotFeature.
extension LauncherModel {
    /// Switches the panel to the screenshots, found afresh each time.
    func openScreenshotSearch() {
        runner.endOpenCommand()
        setup = nil
        let search = ScreenshotSearchModel(folders: features.screenshots.folders, store: features.screenshots.store)
        search.host = modeHost { [weak self] in self?.closeScreenshotSearch() }
        search.preferredApps = { [weak self] in self?.resolvedApps.apps ?? [] }
        search.alternatives = features.actions
        enter(.screenshotSearch(search))
        panelHost.showPanel()
        focusToken += 1
        search.load()
    }

    func closeScreenshotSearch() {
        leave(.screenshotSearch)
        focusToken += 1
    }
}
