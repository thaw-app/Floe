//
//  Model+Hotkeys.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ThawUI

/// A result's alias and hotkey, edited in the launcher's panel as its row in Settings edits them.
struct ShortcutForm: Equatable {
    /// The result's key for aliases and hotkeys, as RootItem.settingsKey gives it.
    let key: String
    /// False for a result that is only found by an alias, such as a snippet.
    let takesHotkey: Bool

    /// What the row that opens the form is called, in the Actions menu and in Settings.
    static func title(takesHotkey: Bool) -> String {
        takesHotkey
            ? String(localized: "Set Alias and Hotkey…", bundle: .floe, comment: "An action on a search result: opens a small form for the short name that finds it and the keys that run it.")
            : String(localized: "Set Alias…", bundle: .floe, comment: "An action on a search result: opens a small form for the short name that finds it.")
    }
}

extension LauncherModel {
    /// Whether a hotkey can run the result from anywhere: an app, a command, a script, or one of Floe's own.
    static func takesHotkey(_ item: RootItem) -> Bool {
        switch item {
        case .app, .command, .script, .system: true
        default: hotkeyViews.contains { $0.id == item.id }
        }
    }

    /// The row that opens the form, for a result that can have an alias.
    func shortcutActions(for item: RootItem) -> [ItemAction] {
        guard let key = item.settingsKey else { return [] }
        let form = ShortcutForm(key: key, takesHotkey: Self.takesHotkey(item))
        return [ItemAction(title: ShortcutForm.title(takesHotkey: form.takesHotkey), symbol: "keyboard", id: .setAlias) { [weak self] in self?.editShortcuts(form, of: item) }]
    }

    /// An emoji's alias is the user's own words for it, set from its row as any alias is.
    func emojiWordActions(for item: RootItem) -> [ItemAction] {
        if case .emoji = item {
            return shortcutActions(for: item)
        }
        return []
    }

    func editShortcuts(_ form: ShortcutForm, of item: RootItem) {
        question = PanelQuestion(
            title: item.title,
            detail: "",
            button: String(localized: "Done", bundle: .floe),
            goAhead: {
                // What is typed and recorded is kept at once, so there is nothing to go ahead with.
            },
            form: form
        )
        panelHost.showPanel()
    }
}

/// Floe's own commands that a hotkey can run from anywhere: its views and the system commands.
extension LauncherModel {
    /// The views, in the order Settings lists them.
    static let hotkeyViews: [RootItem] = [.menuBarSearch, .menuItemSearch, .emojiSearch, .clipboardHistory, .fileSearch, .screenshotSearch, .noteDesk, .floatingNote]

    static var hotkeyItems: [RootItem] {
        hotkeyViews + SystemCommand.allCases.map(RootItem.system)
    }

    /// Each built-in command that has a hotkey, with the keys that run it.
    static func assigned(_ hotkeys: [String: KeyCombination]) -> [(item: RootItem, keys: KeyCombination)] {
        hotkeyItems.compactMap { item in item.settingsKey.flatMap { hotkeys[$0] }.map { (item, $0) } }
    }

    /// A view opens the panel on itself, whatever the panel was showing. A system command runs with the panel closed.
    func runFromHotkey(_ item: RootItem) {
        guard settings.isOn(item) else { return }
        switch item {
        case .menuBarSearch, .clipboardHistory:
            openView(item)
        case .menuItemSearch:
            openMenuItemSearch()
        case .emojiSearch:
            reset()
            query = EmojiSearchProvider.prefix
            panelHost.showPanel()
            focusToken += 1
        // These open over the view on screen, which Esc goes back to.
        case .fileSearch:
            clearRootSearch()
            openFileSearch(with: "")
        case .screenshotSearch, .noteDesk:
            clearRootSearch()
            openView(item)
        case .floatingNote:
            openFloatingNote()
        case let .system(command):
            features.system.run(command)
        default:
            break
        }
    }

    /// An app's hotkey runs what Return on apps does, when the user chose it and it is on offer. Otherwise it opens
    /// the app, or hides it if it's already in front, like a per-app hotkey in Thaw.
    func runAppHotkey(_ app: AppEntry) {
        usage.recordUse(of: RootItem.app(app).id)
        isRunningAppHotkey = true
        defer { isRunningAppHotkey = false }
        if features.actions.runFromHotkey(.app(app)) {
            return
        }
        if let running = NSWorkspace.shared.frontmostApplication, running.bundleURL?.standardizedFileURL == app.url.standardizedFileURL {
            running.hide()
        } else {
            NSWorkspace.shared.openWithoutWaiting(app.url)
        }
    }
}
