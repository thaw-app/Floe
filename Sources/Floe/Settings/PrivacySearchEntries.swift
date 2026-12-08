//
//  PrivacySearchEntries.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension SearchIndex {
    static let privacyEntries: [SearchEntry] = [
        privacy(
            "permissions",
            tab: .access,
            String(localized: "Permissions", bundle: .floe, comment: "What the app is allowed to do on this Mac."),
            section: String(localized: "Permissions", bundle: .floe, comment: "What the app is allowed to do on this Mac."),
            keywords: String(
                localized: "privacy, security, access, grant, allow, accessibility",
                bundle: .floe,
                comment: "Words that find the Permissions setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "accessibility",
            tab: .access,
            String(localized: "Accessibility", bundle: .floe, comment: "The macOS permission named Accessibility."),
            section: String(localized: "Permissions", bundle: .floe, comment: "What the app is allowed to do on this Mac."),
            keywords: String(
                localized: "permission, privacy, access, grant, trusted, menu bar",
                bundle: .floe,
                comment: "Words that find the Accessibility setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "network",
            tab: .network,
            String(localized: "Network Access", bundle: .floe),
            section: String(localized: "Network Access", bundle: .floe),
            keywords: String(
                localized: "network, internet, updates, github, ai, requests, analytics",
                bundle: .floe,
                comment: "Words that find the Network Access setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "searchSources",
            tab: .access,
            String(localized: "Search Sources", bundle: .floe),
            section: String(localized: "Search Sources", bundle: .floe),
            keywords: String(
                localized: "sources, root search, results, sections",
                bundle: .floe,
                comment: "Words that find the Search Sources setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "searchSources.files",
            tab: .access,
            String(localized: "Files", bundle: .floe, comment: "Files on this Mac, as a source of search results."),
            section: String(localized: "Search Sources", bundle: .floe),
            keywords: String(
                localized: "file search, spotlight, documents, source",
                bundle: .floe,
                comment: "Words that find the Files setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "searchSources.tabs",
            tab: .access,
            String(localized: "Browser Tabs", bundle: .floe),
            section: String(localized: "Search Sources", bundle: .floe),
            keywords: String(
                localized: "tabs, browser, safari, open tabs, automation, applescript, source",
                bundle: .floe,
                comment: "Words that find the Browser Tabs setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "searchSources.shortcuts",
            tab: .access,
            String(localized: "Apple Shortcuts", bundle: .floe),
            section: String(localized: "Search Sources", bundle: .floe),
            keywords: String(
                localized: "shortcuts, shortcut, shortcuts app, run, automation, source",
                bundle: .floe,
                comment: "Words that find the Apple Shortcuts setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "indexesFileNames",
            tab: .access,
            String(localized: "Fast file search", bundle: .floe),
            section: String(localized: "Search Sources", bundle: .floe),
            keywords: String(
                localized: "file search, files, file names, index, fuzzy, spotlight, folder access, desktop, documents, downloads",
                bundle: .floe,
                comment: "Words that find the Fast file search setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "shellCommands",
            tab: .access,
            String(localized: "Shell Commands", bundle: .floe),
            section: String(localized: "Shell Commands", bundle: .floe),
            keywords: String(
                localized: "shell, command, terminal, history, processes, kill, port, finder",
                bundle: .floe,
                comment: "Words that find the Shell Commands section of Privacy in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "recordsExtensionAccess",
            tab: .access,
            String(localized: "Record what extensions reach", bundle: .floe),
            section: String(localized: "Extensions", bundle: .floe),
            keywords: String(
                localized: "extensions, record, access, hosts, folders, programs, network, reached, forget",
                bundle: .floe,
                comment: "Words that find the Record what extensions reach setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "reminders",
            tab: .access,
            String(localized: "Reminders", bundle: .floe, comment: "Apple's Reminders app, as the title of a row in Privacy."),
            section: String(localized: "Reminders and Events", bundle: .floe),
            keywords: String(
                localized: "reminders, remind, reminder, lists, to do, due",
                bundle: .floe,
                comment: "Words that find the Reminders row of Privacy in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "contacts",
            tab: .access,
            String(localized: "Contacts", bundle: .floe, comment: "Apple's Contacts app, as the title of a section in Privacy."),
            section: String(localized: "Contacts", bundle: .floe, comment: "Apple's Contacts app, as the title of a section in Privacy."),
            keywords: String(
                localized: "contacts, contact, people, person, address book, phone, email",
                bundle: .floe,
                comment: "Words that find the Contacts section of Privacy in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "keepsReceipts",
            tab: .kept,
            String(localized: "Keep receipts", bundle: .floe),
            section: String(localized: "Receipts", bundle: .floe),
            keywords: String(
                localized: "receipts, history, log, undo, put back, trash, commands, record",
                bundle: .floe,
                comment: "Words that find the Keep receipts setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "remembersSearches",
            tab: .kept,
            String(localized: "Remember searches", bundle: .floe),
            section: String(localized: "Search History", bundle: .floe),
            keywords: String(
                localized: "history, searches, queries, recent, remember, forget, clear, up arrow",
                bundle: .floe,
                comment: "Words that find the Remember searches setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "fetchesExchangeRates",
            tab: .network,
            String(localized: "Download exchange rates", bundle: .floe),
            section: String(localized: "Network Access", bundle: .floe),
            keywords: String(
                localized: "currency, money, exchange rates, convert, dollars, euros, european central bank, calculator",
                bundle: .floe,
                comment: "Words that find the Download exchange rates setting in the settings search, separated by commas."
            ).searchTerms
        ),
        privacy(
            "aiOnThisMacOnly",
            tab: .network,
            String(localized: "Only use AI that runs on this Mac", bundle: .floe),
            section: String(localized: "Network Access", bundle: .floe),
            keywords: String(
                localized: "ai, local, on device, offline, cloud, private, apple intelligence, ollama, ask",
                bundle: .floe,
                comment: "Words that find the Only use AI that runs on this Mac setting in the settings search, separated by commas."
            ).searchTerms
        ),
    ]

    private static func privacy(_ id: String, tab: PrivacyTab, _ title: String, section: String, keywords: [String]) -> SearchEntry {
        SearchEntry(
            id: "privacy.\(id)",
            title: title,
            pane: .privacy,
            section: section,
            keywords: keywords,
            tab: tab
        )
    }
}
