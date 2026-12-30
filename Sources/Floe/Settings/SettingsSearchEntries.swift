//
//  SettingsSearchEntries.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension SearchPaneLabel {
    static let general = SearchPaneLabel(title: String(localized: "General", bundle: .floe, comment: "The name of a settings page."), symbol: "gearshape")
    static let commands = SearchPaneLabel(title: String(localized: "Commands", bundle: .floe, comment: "The name of a settings page."), symbol: "command")
    static let applications = SearchPaneLabel(title: String(localized: "Applications", bundle: .floe, comment: "The name of a settings page."), symbol: "square.grid.2x2")
    static let ai = SearchPaneLabel(title: String(localized: "AI", bundle: .floe, comment: "The name of a settings page."), symbol: AskAI.symbol)
    static let sync = SearchPaneLabel(title: String(localized: "Sync", bundle: .floe, comment: "The name of a settings page."), symbol: "arrow.triangle.2.circlepath")
    static let quicklinks = SearchPaneLabel(title: String(localized: "Quicklinks", bundle: .floe, comment: "The name of a settings page."), symbol: "link")
    static let fallbacks = SearchPaneLabel(title: String(localized: "Fallbacks", bundle: .floe, comment: "The name of a settings page: the rows offered under the results of every search."), symbol: "arrow.turn.down.right")
    static let snippets = SearchPaneLabel(title: String(localized: "Snippets", bundle: .floe, comment: "The name of a settings page."), symbol: "text.quote")
    static let extensionStore = SearchPaneLabel(title: String(localized: "Extension Store", bundle: .floe, comment: "The name of a settings page."), symbol: "bag")
    static let appearance = SearchPaneLabel(title: String(localized: "Appearance", bundle: .floe, comment: "The name of a settings page."), symbol: "paintbrush")
    static let keyboard = SearchPaneLabel(title: String(localized: "Keyboard", bundle: .floe, comment: "The name of a settings page."), symbol: "keyboard")
    static let privacy = SearchPaneLabel(title: String(localized: "Privacy", bundle: .floe, comment: "The name of a settings page."), symbol: "hand.raised")
    static let about = SearchPaneLabel(title: String(localized: "About", bundle: .floe, comment: "The name of a settings page."), symbol: "cube")
}

extension SearchPane {
    static let general = SearchPane(page: .general, label: .general)
    static let commands = SearchPane(page: .commands, label: .commands)
    static let applications = SearchPane(page: .applications, label: .applications)
    static let ai = SearchPane(page: .ai, label: .ai)
    static let sync = SearchPane(page: .sync, label: .sync)
    static let quicklinks = SearchPane(page: .quicklinks, label: .quicklinks)
    static let fallbacks = SearchPane(page: .fallbacks, label: .fallbacks)
    static let snippets = SearchPane(page: .snippets, label: .snippets)
    static let extensionStore = SearchPane(page: .extensionStore, label: .extensionStore)
    static let appearance = SearchPane(page: .appearance, label: .appearance)
    static let keyboard = SearchPane(page: .keyboard, label: .keyboard)
    static let privacy = SearchPane(page: .privacy, label: .privacy)
    static let about = SearchPane(page: .about, label: .about)
}

extension String {
    /// The search terms in one translated list. A translator writes as many as the language needs, with commas between them.
    nonisolated var searchTerms: [String] {
        split { ",，、،".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

extension SearchEntry {
    /// An entry on one of Floe's own panes. Its id starts with the pane's, so it names where the control is.
    static func on(
        _ pane: SearchPane,
        _ id: String,
        _ title: String,
        description: String? = nil,
        section: String? = nil,
        keywords: [String],
        tab: (any SettingsTab)? = nil
    ) -> SearchEntry {
        SearchEntry(
            id: "\(pane.page.id).\(id)",
            title: title,
            descriptionText: description,
            pane: pane,
            section: section,
            keywords: keywords,
            tab: tab
        )
    }

    /// An entry on the Quicklinks pane.
    static func quicklinks(_ id: String, _ title: String, description: String? = nil, section: String? = nil, keywords: [String]) -> SearchEntry {
        on(.quicklinks, id, title, description: description, section: section, keywords: keywords)
    }
}

/// What the settings search can find: one entry per control in the settings window.
///
/// Titles, sections and descriptions repeat what the panes in SettingsView.swift show, in the user's
/// language, which is also the language they are matched in. Ids are never translated. A pane
/// that gains a control adds an entry to its list here; a new pane adds a list and appends it
/// to SearchIndex.staticEntries.
extension SearchIndex {
    /// The panes themselves, so typing a pane's name finds it.
    static let paneEntries: [SearchEntry] = [
        SearchEntry(
            id: "pane.appearance",
            title: String(localized: "Appearance", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "Tint, border and shadow for the launcher panel.", bundle: .floe),
            pane: .appearance,
            keywords: String(
                localized: "appearance, glass, tint, colour, color, gradient, border, shadow, theme, style",
                bundle: .floe,
                comment: "Words that find the Appearance page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.privacy",
            title: String(localized: "Privacy", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "Permissions and what Floe contacts.", bundle: .floe),
            pane: .privacy,
            keywords: String(
                localized: "privacy, permissions, network, analytics, tracking, data",
                bundle: .floe,
                comment: "Words that find the Privacy page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.general",
            title: String(localized: "General", bundle: .floe, comment: "The name of a settings page."),
            pane: .general,
            keywords: String(
                localized: "settings, preferences, options",
                bundle: .floe,
                comment: "Words that find the General page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.applications",
            title: String(localized: "Applications", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "Preferred apps, and aliases and hotkeys for apps.", bundle: .floe),
            pane: .applications,
            keywords: String(
                localized: "apps, alias, hotkey, shortcut, keyboard, filter",
                bundle: .floe,
                comment: "Words that find the Applications page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.ai",
            title: String(localized: "AI", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "What answers Ask AI and extensions.", bundle: .floe),
            pane: .ai,
            keywords: String(
                localized: "ai, ask ai, artificial intelligence, assistant, llm",
                bundle: .floe,
                comment: "Words that find the AI page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.sync",
            title: String(localized: "Sync", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "iCloud sync and settings files.", bundle: .floe),
            pane: .sync,
            keywords: String(
                localized: "sync, icloud, export, import, backup",
                bundle: .floe,
                comment: "Words that find the Sync page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.quicklinks",
            title: String(localized: "Quicklinks", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "Keywords for web search.", bundle: .floe),
            pane: .quicklinks,
            keywords: String(
                localized: "quicklink, quicklinks, keyword, search, web, link, url",
                bundle: .floe,
                comment: "Words that find the Quicklinks page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.fallbacks",
            title: String(localized: "Fallbacks", bundle: .floe, comment: "The name of a settings page: the rows offered under the results of every search."),
            descriptionText: String(localized: "What is offered under your results, and in what order.", bundle: .floe),
            pane: .fallbacks,
            keywords: String(
                localized: "fallback, fallbacks, order, reorder, default, results, bottom, search files, ask ai",
                bundle: .floe,
                comment: "Words that find the Fallbacks page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.snippets",
            title: String(localized: "Snippets", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "Text you paste or type by keyword.", bundle: .floe),
            pane: .snippets,
            keywords: String(
                localized: "snippet, snippets, text, expansion, expand, keyword, abbreviation, template",
                bundle: .floe,
                comment: "Words that find the Snippets page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.commands",
            title: String(localized: "Commands", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "Built-in, shell, script and menu bar commands, and where extensions come from.", bundle: .floe),
            pane: .commands,
            keywords: String(
                localized: "commands, built-in, hotkey, alias, shell, script, menu bar, extensions, raycast",
                bundle: .floe,
                comment: "Words that find the Commands page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.extensionStore",
            title: String(localized: "Extension Store", bundle: .floe, comment: "The name of a settings page."),
            descriptionText: String(localized: "Install, update and remove extensions from the Raycast store.", bundle: .floe),
            pane: .extensionStore,
            keywords: String(
                localized: "store, install, update, remove, download, extensions, browse, raycast",
                bundle: .floe,
                comment: "Words that find the Extension Store page in the settings search, separated by commas."
            ).searchTerms
        ),
        SearchEntry(
            id: "pane.about",
            title: String(localized: "About", bundle: .floe, comment: "The name of a settings page."),
            pane: .about,
            keywords: String(
                localized: "version, build, commit, update, what's new, release notes, changelog, license, credits, acknowledgements, source code, github, discord, report a bug, data folder",
                bundle: .floe,
                comment: "Words that find the About page in the settings search, separated by commas."
            ).searchTerms
        ),
    ]

    /// Preferred Apps leads the Applications pane; the list of apps under it has its own filter.
    static let applicationsEntries: [SearchEntry] = [
        .on(
            .applications,
            "terminalApp",
            AppRole.terminal.title,
            description: AppRole.terminal.detail,
            section: String(localized: "Preferred Apps", bundle: .floe),
            keywords: String(
                localized: "terminal, shell, command line, open in terminal, preferred app, default app",
                bundle: .floe,
                comment: "Words that find the Terminal setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .on(
            .applications,
            "editorApp",
            AppRole.editor.title,
            description: AppRole.editor.detail,
            section: String(localized: "Preferred Apps", bundle: .floe),
            keywords: String(
                localized: "editor, text editor, code, open in editor, preferred app, default app",
                bundle: .floe,
                comment: "Words that find the Editor setting in the settings search, separated by commas."
            ).searchTerms
        ),
    ] + browserEntries + [
        .on(
            .applications,
            "notesApp",
            AppRole.notes.title,
            description: AppRole.notes.detail,
            section: String(localized: "Preferred Apps", bundle: .floe),
            keywords: String(
                localized: "notes, notes app, apple notes, antinote, new note, quick note, capture, preferred app",
                bundle: .floe,
                comment: "Words that find the Notes setting in the settings search, separated by commas."
            ).searchTerms
        ),
    ] + clipboardEntries + [
        .on(
            .applications,
            "appSearchFolders",
            String(localized: "Application Folders", bundle: .floe),
            description: String(
                localized: "Extra folders searched for apps alongside the standard Applications folders.",
                bundle: .floe
            ),
            section: String(localized: "Application Folders", bundle: .floe),
            keywords: String(
                localized: "application folders, app folders, search scope, index, indexing, custom folders, applications, directory, path",
                bundle: .floe,
                comment: "Words that find the Application Folders setting in the settings search, separated by commas."
            ).searchTerms
        ),
        autoQuitEntry,
    ]

    /// One group per extension: the extension, its preferences, then each command and the
    /// command's preferences. Extensions follow the sidebar's order, by title.
    static func extensionEntries(for commands: [ExtensionCommand]) -> [SearchEntry] {
        Dictionary(grouping: commands, by: \.extensionName).values
            .sorted { lhs, rhs in
                guard let left = lhs.first, let right = rhs.first else { return false }
                let byTitle = left.extensionTitle.localizedCaseInsensitiveCompare(right.extensionTitle)
                return byTitle == .orderedSame ? left.extensionName < right.extensionName : byTitle == .orderedAscending
            }
            .flatMap(entries(forExtension:))
    }

    /// The words every extension answers to, beside its own name.
    private static let extensionTerms = String(
        localized: "extension, enabled, enable, disable",
        bundle: .floe,
        comment: "Words that find an extension in the settings search, separated by commas."
    ).searchTerms

    private static func entries(forExtension commands: [ExtensionCommand]) -> [SearchEntry] {
        guard let first = commands.first else { return [] }
        let name = first.extensionName
        let pane = SearchPane(
            page: .extensionPage(name),
            label: SearchPaneLabel(title: first.extensionTitle, icon: first.icon ?? "icon:Terminal", assetsPath: first.assetsPath)
        )

        var entries = [
            SearchEntry(
                id: "extension.\(name)",
                title: first.extensionTitle,
                pane: pane,
                keywords: [name] + extensionTerms + (first.source == .raycast ? ["raycast"] : [])
            ),
        ]
        entries += first.extensionPreferences.map { field in
            SearchEntry(
                id: "extension.\(name).preference.\(field.name)",
                title: field.displayTitle,
                descriptionText: field.detail,
                pane: pane,
                section: String(localized: "Preferences", bundle: .floe, comment: "The heading over an extension's own settings."),
                keywords: [field.name]
            )
        }
        for command in commands {
            entries.append(SearchEntry(
                id: "command.\(command.id)",
                title: command.title,
                pane: pane,
                section: String(localized: "Command", bundle: .floe, comment: "The heading a command of an extension is listed under."),
                keywords: [command.name],
                anchor: command.id
            ))
            entries += command.commandPreferences.map { field in
                SearchEntry(
                    id: "command.\(command.id).preference.\(field.name)",
                    title: field.displayTitle,
                    descriptionText: field.detail,
                    pane: pane,
                    section: command.title,
                    keywords: [field.name],
                    anchor: command.id
                )
            }
        }
        return entries
    }
}
