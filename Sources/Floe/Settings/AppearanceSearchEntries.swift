//
//  AppearanceSearchEntries.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension SearchEntry {
    /// An entry on the Appearance pane.
    static func appearance(_ id: String, tab: AppearanceTab, _ title: String, description: String? = nil, section: String? = nil, keywords: [String]) -> SearchEntry {
        on(.appearance, id, title, description: description, section: section, keywords: keywords, tab: tab)
    }
}

extension SearchIndex {
    static let appearanceEntries: [SearchEntry] = [
        .appearance(
            "followThaw",
            tab: .layout,
            String(localized: "Follow Thaw's appearance", bundle: .floe),
            section: String(localized: "Thaw", bundle: .floe, comment: "Thaw is the name of an app."),
            keywords: String(
                localized: "thaw, follow, match, mirror, sync, same look",
                bundle: .floe,
                comment: "Words that find the Follow Thaw's appearance setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "launcherLayout",
            tab: .layout,
            String(localized: "Launcher layout", bundle: .floe),
            section: String(localized: "Layout", bundle: .floe, comment: "The heading over the settings for how the launcher is arranged."),
            keywords: String(
                localized: "layout, compact, extended, size, search bar, list",
                bundle: .floe,
                comment: "Words that find the Launcher layout setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "launcherScreen",
            tab: .layout,
            String(localized: "Opens on", bundle: .floe, comment: "The setting for which screen the launcher opens on."),
            section: String(localized: "Layout", bundle: .floe, comment: "The heading over the settings for how the launcher is arranged."),
            keywords: String(
                localized: "screen, monitor, display, external, second screen, pointer, open on",
                bundle: .floe,
                comment: "Words that find the Opens on setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "searchFieldCorners",
            tab: .layout,
            String(localized: "Search field corners", bundle: .floe, comment: "The setting for how round the launcher's search field is, from square to fully round."),
            section: String(localized: "Layout", bundle: .floe, comment: "The heading over the settings for how the launcher is arranged."),
            keywords: String(
                localized: "shape, rounded, capsule, pill, square, corners, search bar, input",
                bundle: .floe,
                comment: "Words that find the Search field corners setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "searchFieldBeam",
            tab: .layout,
            String(localized: "Search field beam", bundle: .floe),
            section: String(localized: "Layout", bundle: .floe, comment: "The heading over the settings for how the launcher is arranged."),
            keywords: String(
                localized: "beam, glow, light, border, rainbow, animation, search bar, input",
                bundle: .floe,
                comment: "Words that find the Search field beam setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "searchFieldBeamFrameRate",
            tab: .layout,
            String(localized: "Beam frame rate", bundle: .floe),
            section: String(localized: "Layout", bundle: .floe, comment: "The heading over the settings for how the launcher is arranged."),
            keywords: String(
                localized: "fps, frame rate, frames per second, smooth, animation, beam, battery",
                bundle: .floe,
                comment: "Words that find the Beam frame rate setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "separatesSearchField",
            tab: .layout,
            String(localized: "Separate the search field from the results", bundle: .floe),
            section: String(localized: "Layout", bundle: .floe, comment: "The heading over the settings for how the launcher is arranged."),
            keywords: String(
                localized: "separate, split, detached, floating, two pieces, gap, search bar, input, results",
                bundle: .floe,
                comment: "Words that find the Separate the search field from the results setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "glassEffect",
            tab: .glass,
            String(localized: "Effect", bundle: .floe, comment: "The label of the picker that chooses how the glass background looks."),
            section: String(localized: "Glass", bundle: .floe, comment: "The heading over the settings for the launcher's glass material."),
            keywords: String(
                localized: "glass, liquid, dynamic, clear, regular, effect, material",
                bundle: .floe,
                comment: "Words that find the glass Effect setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "tintStyle",
            tab: .glass,
            String(localized: "Tint", bundle: .floe, comment: "The colour laid over the launcher's glass."),
            section: String(localized: "Tint", bundle: .floe, comment: "The colour laid over the launcher's glass."),
            keywords: String(
                localized: "tint, colour, color, style, solid, gradient, none",
                bundle: .floe,
                comment: "Words that find the Tint setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "separateTints",
            tab: .glass,
            String(localized: "Separate light and dark tints", bundle: .floe),
            section: String(localized: "Tint", bundle: .floe, comment: "The colour laid over the launcher's glass."),
            keywords: String(
                localized: "tint, light, dark, separate, two tints",
                bundle: .floe,
                comment: "Words that find the Separate light and dark tints setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "tintColor",
            tab: .glass,
            String(localized: "Color", bundle: .floe, comment: "The label of a color picker."),
            section: String(localized: "Tint", bundle: .floe, comment: "The colour laid over the launcher's glass."),
            keywords: String(
                localized: "tint, colour, color, picker",
                bundle: .floe,
                comment: "Words that find the tint Color setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "tintOpacity",
            tab: .glass,
            String(localized: "Opacity", bundle: .floe, comment: "The label of a slider for how see-through something is."),
            section: String(localized: "Tint", bundle: .floe, comment: "The colour laid over the launcher's glass."),
            keywords: String(
                localized: "tint, opacity, strength, transparency",
                bundle: .floe,
                comment: "Words that find the tint Opacity setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "border",
            tab: .edges,
            String(localized: "Border", bundle: .floe, comment: "The line drawn around the launcher panel."),
            section: String(localized: "Border", bundle: .floe, comment: "The line drawn around the launcher panel."),
            keywords: String(
                localized: "border, outline, stroke, edge, width",
                bundle: .floe,
                comment: "Words that find the Border setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .appearance(
            "shadow",
            tab: .edges,
            String(localized: "Drop shadow", bundle: .floe),
            section: String(localized: "Shadow", bundle: .floe, comment: "The heading over the launcher's shadow setting."),
            keywords: String(
                localized: "shadow, depth, drop",
                bundle: .floe,
                comment: "Words that find the Drop shadow setting in the settings search, separated by commas."
            ).searchTerms
        ),
    ]
}
