//
//  CommandsSearchEntries.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension SearchEntry {
    /// An entry on the Commands pane.
    static func commands(
        _ id: String,
        tab: CommandsTab,
        _ title: String,
        description: String? = nil,
        section: String? = nil,
        keywords: [String]
    ) -> SearchEntry {
        SearchEntry(
            id: "commands.\(id)",
            title: title,
            descriptionText: description,
            pane: .commands,
            section: section,
            keywords: keywords,
            tab: tab
        )
    }
}

extension SearchIndex {
    /// The Commands pane's controls, in the order the pane shows them.
    static let commandsEntries: [SearchEntry] = [
        .commands(
            "builtInHotkeys",
            tab: .builtIn,
            String(localized: "Built-in Commands", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "hotkey, shortcut, keyboard, alias, emoji, clipboard, file search, system commands, lock, sleep, play, pause",
                bundle: .floe,
                comment: "Words that find the hotkeys and aliases of Floe's own commands in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "menuBarSearchHotkey",
            tab: .builtIn,
            String(localized: "Search Menu Bar Items", bundle: .floe),
            description: String(localized: "Find an item in the menu bar and open its menu.", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "hotkey, shortcut, keyboard, alias, menu bar, status items, icons",
                bundle: .floe,
                comment: "Words that find the Search Menu Bar Items setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "menuItemSearchHotkey",
            tab: .builtIn,
            String(localized: "Search Menu Items", bundle: .floe, comment: "The command that lists the commands in the menus of the app in front."),
            description: String(localized: "Find a command in the menus of the app in front and choose it.", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "hotkey, shortcut, keyboard, alias, menus, menu commands, app menu, file, edit, view",
                bundle: .floe,
                comment: "Words that find the Search Menu Items setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "floatingNoteHotkey",
            tab: .builtIn,
            String(localized: "Floating Note", bundle: .floe, comment: "The command, and the window, that keep a note on top of other apps."),
            description: String(localized: "Keep a note on top of other apps, stored in the notes app you chose.", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "hotkey, shortcut, keyboard, alias, floating note, sticky note, scratch pad, notes, window on top",
                bundle: .floe,
                comment: "Words that find the Floating Note setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "emojiSkinTone",
            tab: .builtIn,
            String(localized: "Emoji skin tone", bundle: .floe),
            description: String(localized: "Used for emoji in search results that come in skin tones.", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "emoji, skin tone, skin colour, skin color, hand, people",
                bundle: .floe,
                comment: "Words that find the Emoji skin tone setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "awakeLetsDisplaySleep",
            tab: .builtIn,
            String(localized: "Let the display sleep while your Mac is kept awake", bundle: .floe),
            description: String(localized: "Keep Awake then stops only the Mac from sleeping, and the display goes dark as usual.", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "keep awake, caffeinate, prevent sleep, screen off, display sleep",
                bundle: .floe,
                comment: "Words that find the Let the display sleep setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "focusShortcut",
            tab: .builtIn,
            String(localized: "Shortcut for Focus", bundle: .floe),
            description: String(localized: "A Shortcut of yours that sets Focus. It receives the number of minutes, or the word off or toggle.", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "focus, do not disturb, dnd, shortcut, shortcuts, notifications, quiet",
                bundle: .floe,
                comment: "Words that find the Shortcut for Focus setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "definitionKeyword",
            tab: .builtIn,
            String(localized: "Dictionary keyword", bundle: .floe),
            description: String(localized: "Type this word, then the word you want to look up.", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "dictionary, define, definition, keyword, alias, word",
                bundle: .floe,
                comment: "Words that find the Dictionary keyword setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "menuBarApp",
            tab: .builtIn,
            String(localized: "Thaw or Punkto", bundle: .floe, comment: "The setting that chooses between two apps, Thaw and Punkto, whose actions the search lists."),
            description: String(localized: "The search lists the actions of this app. Punkto does nothing while Thaw is running.", bundle: .floe),
            section: String(localized: "Built-in Commands", bundle: .floe),
            keywords: String(
                localized: "thaw, punkto, hidden items, thaw bar, menu bar manager",
                bundle: .floe,
                comment: "Words that find the Thaw or Punkto setting in the settings search, separated by commas. Thaw and Punkto are the names of apps."
            ).searchTerms
        ),
        .commands(
            "screenshotLocation",
            tab: .builtIn,
            String(localized: "Save screenshots to", bundle: .floe),
            description: String(localized: "Where macOS saves the screenshots you take. The Screenshot app's Options menu sets the same folder.", bundle: .floe),
            section: String(localized: "Screenshots", bundle: .floe),
            keywords: String(
                localized: "screenshot, screen shot, capture, save location, folder, desktop",
                bundle: .floe,
                comment: "Words that find the Save screenshots to setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "readsScreenshotText",
            tab: .builtIn,
            String(localized: "Search the text in screenshots", bundle: .floe),
            description: String(localized: "Floe reads the text in your screenshots and keeps it on this Mac, so a search can find it. Turning this off deletes what was read.", bundle: .floe),
            section: String(localized: "Screenshots", bundle: .floe),
            keywords: String(
                localized: "screenshot, ocr, text recognition, read text, search screenshots",
                bundle: .floe,
                comment: "Words that find the Search the text in screenshots setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "screenshotRetention",
            tab: .builtIn,
            String(localized: "Move old screenshots to the Trash", bundle: .floe),
            description: ScreenshotRetention.explanation,
            section: String(localized: "Screenshots", bundle: .floe),
            keywords: String(
                localized: "screenshot, old, clean up, delete, trash, pin, keep, 7 days, 30 days, 90 days",
                bundle: .floe,
                comment: "Words that find the Move old screenshots to the Trash setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "screenshotFolders",
            tab: .builtIn,
            String(localized: "Other screenshot folders", bundle: .floe),
            description: String(localized: "Search Screenshots finds the screenshots macOS takes anywhere in your home folder, except in Library and hidden folders. Add those, and the folders other apps such as CleanShot or Shottr save to.", bundle: .floe),
            section: String(localized: "Screenshots", bundle: .floe),
            keywords: String(
                localized: "screenshot, folders, cleanshot, shottr, search screenshots",
                bundle: .floe,
                comment: "Words that find the Other screenshot folders setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "runsShellCommands",
            tab: .builtIn,
            String(localized: "Run shell commands from the search", bundle: .floe),
            section: String(localized: "Shell Commands", bundle: .floe),
            keywords: String(
                localized: "shell, command, terminal, command line, run, prefix, script, bash, zsh",
                bundle: .floe,
                comment: "Words that find the Run shell commands setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "suggestsShellCommands",
            tab: .builtIn,
            String(localized: "Suggest while typing a command", bundle: .floe),
            section: String(localized: "Shell Commands", bundle: .floe),
            keywords: String(
                localized: "history, completion, autocomplete, tab, suggestions, zsh history, programs, paths",
                bundle: .floe,
                comment: "Words that find the Suggest while typing a command setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "recognizesCommands",
            tab: .builtIn,
            String(localized: "Recognize commands without the prefix", bundle: .floe),
            section: String(localized: "Shell Commands", bundle: .floe),
            keywords: String(
                localized: "recognize, detect, prefix, command, automatic, without prefix",
                bundle: .floe,
                comment: "Words that find the Recognize commands without the prefix setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "includeRaycastExtensions",
            tab: .extensions,
            String(localized: "Include extensions installed in Raycast", bundle: .floe),
            description: String(localized: "Reads ~/.config/raycast/extensions. Their Raycast settings don't carry over.", bundle: .floe),
            section: String(localized: "Extensions", bundle: .floe, comment: "The heading over the settings for extensions."),
            keywords: String(
                localized: "raycast, import, store, installed",
                bundle: .floe,
                comment: "Words that find the Include extensions installed in Raycast setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "extensionsFolder",
            tab: .extensions,
            String(localized: "Extensions folder", bundle: .floe),
            section: String(localized: "Extensions", bundle: .floe, comment: "The heading over the settings for extensions."),
            keywords: String(
                localized: "finder, directory, location, path, install, show in finder",
                bundle: .floe,
                comment: "Words that find the Extensions folder setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "runtime",
            tab: .extensions,
            String(localized: "Runtime", bundle: .floe, comment: "The program that runs extensions."),
            section: String(localized: "Extensions", bundle: .floe, comment: "The heading over the settings for extensions."),
            keywords: String(
                localized: "bun, javascript, node, engine",
                bundle: .floe,
                comment: "Words that find the Runtime setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "scriptsFolder",
            tab: .scripts,
            String(localized: "Scripts folder", bundle: .floe),
            section: String(localized: "Script Commands", bundle: .floe),
            keywords: String(
                localized: "script, scripts, script commands, raycast, finder, directory, new script",
                bundle: .floe,
                comment: "Words that find the Scripts folder setting in the settings search, separated by commas."
            ).searchTerms
        ),
        .commands(
            "menuBarCommands",
            tab: .menuBar,
            String(localized: "Extension Commands in the Menu Bar", bundle: .floe),
            description: String(localized: "Which extension commands have an item in the menu bar.", bundle: .floe),
            section: String(localized: "Menu Bar Commands", bundle: .floe),
            keywords: String(
                localized: "status item, extension, show, remove",
                bundle: .floe,
                comment: "Words that find the Extension Commands in the Menu Bar setting in the settings search, separated by commas."
            ).searchTerms
        ),
    ]
}
