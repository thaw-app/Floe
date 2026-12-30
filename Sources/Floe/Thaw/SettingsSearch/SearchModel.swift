//
//  SearchModel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//
//  Floe changes © 2026 René Jiménez, under the same license.
//
//  ThawUI's settings search model, with Floe's index: it scores with SearchRanker.diffScore instead of
//  Ifrit's Fuse, adds the installed extensions to the index and caps the result count.

import Foundation
import ThawUI

/// A group of search results that belong to the same settings pane.
typealias SearchGroup = SettingsSearchGroup<SettingsPage, SearchEntry>

extension SettingsSearchGroup where Page == SettingsPage, Entry == SearchEntry {
    /// The pane's name and icon, from its first result: a group has at least one.
    var label: SearchPaneLabel {
        entries[0].pane.label
    }
}

/// The model behind the settings search.
typealias SearchModel = SettingsSearchModel<SettingsPage, SearchEntry>

extension SettingsSearchModel where Page == SettingsPage, Entry == SearchEntry {
    /// More results than this is a sign to type more, not a list to read.
    static var resultLimit: Int {
        50
    }

    /// Starts with Floe's own panes; the extensions join when a search begins.
    convenience init() {
        self.init(entries: SearchIndex.staticEntries, resultLimit: Self.resultLimit, pane: \.pane.page, score: Self.scored)
    }

    /// The entries that match the query, each with its diff score.
    private static func scored(_ query: String, _ entries: [SearchEntry]) -> [(item: SearchEntry, diffScore: Double)] {
        entries.compactMap { entry in
            SearchRanker.diffScore(query: query, title: entry.title, keywords: entry.keywords, description: entry.descriptionText)
                .map { (item: entry, diffScore: $0) }
        }
    }
}
