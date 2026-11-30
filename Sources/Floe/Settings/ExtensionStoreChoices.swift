//
//  ExtensionStoreChoices.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CoreGraphics
import Foundation

/// How the Extension Store shows what it offers: one extension a row, or tiles in a grid.
nonisolated enum ExtensionStoreLayout: String, CaseIterable {
    case list
    case icons

    /// Where the choice is kept, for the store to open as it was left.
    static let storageKey = "extensionStoreLayout"

    /// How many extensions a row holds at this width, which is how far the up and down arrows move.
    func perRow(width: CGFloat, tileWidth: CGFloat, spacing: CGFloat) -> Int {
        switch self {
        case .list: 1
        case .icons: max(1, Int((width + spacing) / (tileWidth + spacing)))
        }
    }
}

/// Which of the store's extensions the page lists: every one, those installed, or those with a newer version.
nonisolated enum ExtensionStoreFilter: String, CaseIterable {
    case all
    case installed
    case updates

    var title: String {
        switch self {
        case .all: String(localized: "All", bundle: .floe, comment: "A choice in the Extension Store that lists every extension.")
        case .installed: String(localized: "Installed", bundle: .floe, comment: "Said of an extension that is already installed.")
        case .updates: String(localized: "Updates", bundle: .floe, comment: "A noun. In Privacy, the label of the line about checking for new versions of Floe. In the Extension Store, a choice that lists only the installed extensions with a newer version.")
        }
    }

    /// The listings this filter keeps, in the order they came.
    func apply(to listings: [StoreListing], installed: Set<String>, updates: Set<String>) -> [StoreListing] {
        switch self {
        case .all: listings
        case .installed: listings.filter { installed.contains($0.name) }
        case .updates: listings.filter { updates.contains($0.name) && installed.contains($0.name) }
        }
    }
}
