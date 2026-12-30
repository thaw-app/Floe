//
//  KeyboardSearchEntries.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension SearchEntry {
    /// An entry on the Keyboard pane.
    static func keyboard(_ id: String, _ title: String, description: String? = nil, section: String? = nil, keywords: [String]) -> SearchEntry {
        on(.keyboard, id, title, description: description, section: section, keywords: keywords)
    }
}

extension SearchIndex {
    static let keyboardEntries: [SearchEntry] = [
        SearchEntry(
            id: "pane.keyboard",
            title: String(localized: "Keyboard", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "Keys that move the selection and run a result by its place.", bundle: .floe),
            pane: .keyboard,
            keywords: String(
                localized: "keyboard, keys, shortcuts, navigation, vim, emacs",
                bundle: .floe,
                comment: "Words that find the Keyboard page in the settings search, separated by commas."
            ).searchTerms
        ),
        .keyboard(
            "selectNext",
            String(localized: "Select Next", bundle: .floe, comment: "A launcher command: move the selection to the next result."),
            section: String(localized: "Navigation", bundle: .floe),
            keywords: String(localized: "next, down, control j, control n, move", bundle: .floe, comment: "Words that find the Select Next keys in the settings search, separated by commas.").searchTerms
        ),
        .keyboard(
            "selectPrevious",
            String(localized: "Select Previous", bundle: .floe, comment: "A launcher command: move the selection to the previous result."),
            section: String(localized: "Navigation", bundle: .floe),
            keywords: String(localized: "previous, up, control k, control p, move", bundle: .floe, comment: "Words that find the Select Previous keys in the settings search, separated by commas.").searchTerms
        ),
        .keyboard(
            "arrows",
            String(localized: "Also use arrow keys", bundle: .floe),
            section: String(localized: "Navigation", bundle: .floe),
            keywords: String(localized: "arrows, up, down", bundle: .floe, comment: "Words that find the arrow keys setting in the settings search, separated by commas.").searchTerms
        ),
        .keyboard(
            "quickPick",
            String(localized: "Quick Pick", bundle: .floe),
            keywords: String(localized: "quick pick, command 1, number, digit, run result", bundle: .floe, comment: "Words that find the quick-pick keys in the settings search, separated by commas.").searchTerms
        ),
        .keyboard(
            "quickPickHints",
            String(localized: "Show keys beside results", bundle: .floe),
            section: String(localized: "Quick Pick", bundle: .floe),
            keywords: String(localized: "hints, labels, show, hide, hold", bundle: .floe, comment: "Words that find the setting that shows quick-pick keys in the settings search, separated by commas.").searchTerms
        ),
        .keyboard(
            "quickPickInExtensions",
            String(localized: "Also use in extensions", bundle: .floe),
            section: String(localized: "Quick Pick", bundle: .floe),
            keywords: String(localized: "extensions, raycast, list, grid, quick pick", bundle: .floe, comment: "Words that find the setting that lets quick-pick keys run extension rows in the settings search, separated by commas.").searchTerms
        ),
        .keyboard(
            "hyperKey",
            String(localized: "Hyper Key", bundle: .floe),
            keywords: String(localized: "hyper, caps lock, modifier, right command, right option, remap", bundle: .floe, comment: "Words that find the hyper key setting in the settings search, separated by commas.").searchTerms
        ),
        .keyboard(
            "switchesToASCIIInput",
            String(localized: "Switch to ASCII when opening Floe", bundle: .floe),
            section: String(localized: "Input Source", bundle: .floe),
            keywords: String(localized: "ascii, ime, input source, keyboard layout, english, latin", bundle: .floe, comment: "Words that find the ASCII input source setting in the settings search, separated by commas.").searchTerms
        ),
    ]
}
