//
//  GeneralSearchEntries.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension SearchEntry {
    /// An entry on the General pane.
    static func general(_ id: String, _ title: String, description: String? = nil, section: String? = nil, keywords: [String]) -> SearchEntry {
        on(.general, id, title, description: description, section: section, keywords: keywords)
    }
}

extension SearchIndex {
    static let generalEntries: [SearchEntry] = [
        .general(
            "toggleHotkey",
            String(localized: "Open Floe", bundle: .floe),
            section: String(localized: "Floe", bundle: .floe, comment: "Floe is the name of this app."),
            keywords: String(
                localized: "hotkey, shortcut, keyboard, global, toggle, show, launcher, summon",
                bundle: .floe,
                comment: "Words that find the Open Floe setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .general(
            "launchAtLogin",
            String(localized: "Launch at Login", bundle: .floe),
            section: String(localized: "Floe", bundle: .floe, comment: "Floe is the name of this app."),
            keywords: String(
                localized: "startup, start, boot, login item, autostart, open at login",
                bundle: .floe,
                comment: "Words that find the Launch at Login setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .general(
            "showInDock",
            String(localized: "Show in Dock", bundle: .floe),
            section: String(localized: "Floe", bundle: .floe, comment: "Floe is the name of this app."),
            keywords: String(
                localized: "dock, icon, menu bar, hide, app switcher",
                bundle: .floe,
                comment: "Words that find the Show in Dock setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .general(
            "showInMenuBar",
            String(localized: "Show in Menu Bar", bundle: .floe),
            section: String(localized: "Floe", bundle: .floe, comment: "Floe is the name of this app."),
            keywords: String(
                localized: "menu bar, status bar, icon, hide, status item",
                bundle: .floe,
                comment: "Words that find the Show in Menu Bar setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .general(
            "settingsTheme",
            String(localized: "Theme", bundle: .floe),
            description: String(localized: "Applies to Settings and the welcome window. Black suits OLED displays.", bundle: .floe),
            section: String(localized: "Floe", bundle: .floe, comment: "Floe is the name of this app."),
            keywords: String(
                localized: "theme, appearance, match system, automatic, light, dark, dark mode, black, oled, background",
                bundle: .floe,
                comment: "Words that find the Theme setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .general(
            "textSize",
            String(localized: "Text size", bundle: .floe),
            description: String(localized: "Applies to the launcher and every window. The launcher grows with larger text.", bundle: .floe),
            section: String(localized: "Floe", bundle: .floe, comment: "Floe is the name of this app."),
            keywords: String(
                localized: "text size, font size, larger text, bigger, smaller, zoom, small, large, extra large, accessibility",
                bundle: .floe,
                comment: "Words that find the Text size setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .general(
            "checkForUpdates",
            String(localized: "Automatically check for updates", bundle: .floe),
            keywords: String(
                localized: "check for updates, update, updates, automatic, upgrade, new version",
                bundle: .floe,
                comment: "Words that find the Automatically check for updates setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .general(
            "popToRootDelay",
            String(localized: "Return to root search", bundle: .floe),
            description: String(localized: "How long a closed launcher keeps the command you had open.", bundle: .floe),
            section: String(localized: "Floe", bundle: .floe, comment: "Floe is the name of this app."),
            keywords: String(
                localized: "pop to root, delay, timeout, reset, close, immediately, seconds, minutes",
                bundle: .floe,
                comment: "Words that find the Return to root search setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .general(
            "showWelcome",
            String(localized: "Welcome window", bundle: .floe),
            description: String(localized: "The introduction from the first launch.", bundle: .floe),
            keywords: String(
                localized: "welcome, onboarding, introduction, tour, first launch, getting started, show welcome",
                bundle: .floe,
                comment: "Words that find the Welcome window setting in the settings search, separated by commas."
            ).searchTerms
        ),
    ]
}
