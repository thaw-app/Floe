//
//  ActionOptions.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import ThawUI

/// One of Floe's own rows of a kind's Actions menu, as Settings lists it.
struct ActionOption: Identifiable, Equatable {
    let id: ActionID
    let title: String
    /// A submenu does nothing itself: it can be left out of the menu, but takes no keys and is no choice for Return.
    var isSubmenu = false
}

extension ActionOption {
    /// Floe's own rows on a kind of result, in the order its Actions menu has them. A row only some results have,
    /// such as Quit, is listed all the same; one that depends on the result, such as an app in Open With, is left to
    /// its submenu's row. `roleApps` are the roles a file opens in with their apps, as the launcher resolves them.
    /// The user's scripts that act on the kind come after Floe's rows, as the menu has them.
    static func rows(for kind: SubjectKind, roleApps: [RoleApp], scripts: [ScriptCommand] = []) -> [ActionOption] {
        floeRows(for: kind, roleApps: roleApps)
            + scripts.acting(on: kind).map { ActionOption(id: $0.actionID, title: $0.title) }
    }

    /// The rows of a result that is there every time, which end its menu: its alias, its place among the
    /// favorites, and whether the search shows and ranks it. Only an app has a hotkey among these kinds.
    private static func keptRows(for kind: SubjectKind) -> [ActionOption] {
        [
            ActionOption(id: .setAlias, title: ShortcutForm.title(takesHotkey: kind == .app)),
            ActionOption(id: .toggleFavorite, title: String(localized: "Add to or Remove from Favorites", bundle: .floe, comment: "An action on an app, as Settings lists it. The Actions menu shows Add to Favorites or Remove from Favorites, whichever the app needs.")),
            ActionOption(id: .moveFavoriteUp, title: String(localized: "Move Up in Favorites", bundle: .floe)),
            ActionOption(id: .moveFavoriteDown, title: String(localized: "Move Down in Favorites", bundle: .floe)),
            ActionOption(id: .hideFromSearch, title: String(localized: "Hide from Search", bundle: .floe)),
            ActionOption(id: .resetRanking, title: String(localized: "Reset Ranking", bundle: .floe, comment: "An action on a search result: forget how often it was opened, so the search ranks it as new.")),
        ]
    }

    /// The quick edits, each listed once though only the files it is made of have it: a picture has the first five, a PDF two of them, a video the first and the last two. What a submenu offers
    /// depends on the file, so its rows are left to it.
    private static var edits: [ActionOption] {
        [
            ActionOption(id: .makeSmaller, title: FileEditActions.makeSmallerTitle),
            ActionOption(id: .convert, title: FileEditActions.convertTitle, isSubmenu: true),
            ActionOption(id: .resize, title: FileEditActions.resizeTitle, isSubmenu: true),
            ActionOption(id: .removeBackground, title: FileEditActions.removeBackgroundTitle),
            ActionOption(id: .copyText, title: FileEditActions.copyTextTitle),
            ActionOption(id: .extractSound, title: FileEditActions.extractSoundTitle),
            ActionOption(id: .makeGIF, title: FileEditActions.makeGIFTitle),
        ]
    }

    private static func floeRows(for kind: SubjectKind, roleApps: [RoleApp]) -> [ActionOption] {
        let openWith = ActionOption(id: .openWith, title: String(localized: "Open With", bundle: .floe, comment: "The title of a submenu that lists apps."), isSubmenu: true)
        let roles = roleApps.map { entry in
            ActionOption(id: .openIn(entry.role), title: String(localized: "Open in \(entry.app.name)", bundle: .floe, comment: "The placeholder is the name of an app."))
        }
        let showInFinder = ActionOption(id: .showInFinder, title: String(localized: "Show in Finder", bundle: .floe))
        let quickLook = ActionOption(id: .quickLook, title: String(localized: "Quick Look", bundle: .floe, comment: "The name of the macOS feature that previews a file."))
        let getInfo = ActionOption(id: .getInfo, title: String(localized: "Get Info", bundle: .floe, comment: "An action on a file or an app, named as Finder names it: opens Finder's info window for it."))
        let showUsers = ActionOption(id: .showUsers, title: FileActions.showUsersTitle)
        let copies = [
            ActionOption(id: .copyPath, title: String(localized: "Copy Path", bundle: .floe)),
            ActionOption(id: .copyName, title: String(localized: "Copy Name", bundle: .floe)),
        ]
        let copyFile = ActionOption(id: .copyFile, title: String(localized: "Copy File", bundle: .floe))
        let trash = ActionOption(id: .moveToTrash, title: String(localized: "Move to Trash…", bundle: .floe))
        let move = ActionOption(id: .moveToFolder, title: FileActions.moveToFolderTitle)
        switch kind {
        case .app:
            // An app found as a file, such as by its path, has a file's menu, so its rows are an app's too.
            return [
                ActionOption(id: .hide, title: String(localized: "Hide", bundle: .floe, comment: "An action that hides a running app's windows.")),
                ActionOption(id: .quit, title: String(localized: "Quit", bundle: .floe, comment: "An action that quits a running app.")),
                ActionOption(id: .restart, title: String(localized: "Restart", bundle: .floe, comment: "An action that quits a running app and opens it again.")),
                ActionOption(id: .forceQuit, title: String(localized: "Force Quit…", bundle: .floe)),
                openWith,
            ] + roles + [
                showInFinder,
                ActionOption(id: .showPackageContents, title: String(localized: "Show Package Contents", bundle: .floe, comment: "An action on an app, named as Finder names it: opens the folder inside the app.")),
                quickLook,
                getInfo,
                showUsers,
            ] + copies + [
                copyFile,
                ActionOption(id: .copyBundleIdentifier, title: String(localized: "Copy Bundle Identifier", bundle: .floe)),
                move,
                trash,
            ] + keptRows(for: kind)
        case .file:
            return [openWith] + roles + [showInFinder, quickLook, getInfo, showUsers] + edits + copies + [copyFile, move, trash]
        case .folder:
            return [openWith] + roles + [showInFinder, quickLook, getInfo, showUsers] + copies + [copyFile, move, trash]
        case .url:
            return [openWith, ActionOption(id: .copyAddress, title: String(localized: "Copy Address", bundle: .floe))]
        case .text:
            // A clipboard entry has Copy, and one with formatting a paste without it; a snippet keeps its place in the
            // search, so it has the favorite and hide rows.
            return [
                ActionOption(id: .pastePlain, title: ClipboardEntry.pastePlainTitle),
                ActionOption(id: .copy, title: String(localized: "Copy", bundle: .floe, comment: "A verb: put the selection on the clipboard.")),
                ActionOption(id: .saveAsSnippet, title: ClipboardEntry.saveAsSnippetTitle),
            ] + keptRows(for: kind)
        }
    }
}

extension SubjectKind {
    /// The kind's name on the buttons that pick it in Settings.
    var title: String {
        switch self {
        case .app: String(localized: "Apps", bundle: .floe, comment: "Results that are apps, as one of the kinds of result whose actions are chosen in Settings.")
        case .file: String(localized: "Files", bundle: .floe, comment: "Results that are files, as one of the kinds of result whose actions are chosen in Settings.")
        case .folder: String(localized: "Folders", bundle: .floe, comment: "Results that are folders, as one of the kinds of result whose actions are chosen in Settings.")
        case .url: String(localized: "Links", bundle: .floe, comment: "Results that are web addresses or bookmarks, as one of the kinds of result whose actions are chosen in Settings.")
        case .text: String(localized: "Text", bundle: .floe, comment: "Results that are text, such as clipboard entries and snippets, as one of the kinds of result whose actions are chosen in Settings.")
        }
    }

    /// What Floe does on Return with nothing chosen, named as the first row of the kind's Actions menu names it: a
    /// link opens in the browser the user chose, and a text is pasted.
    func floeActionTitle(browser: BrowserMenu) -> String {
        switch self {
        case .url: browser.openTitle
        case .app, .file, .folder: String(localized: "Open", bundle: .floe, comment: "A verb on a button: open the selected result.")
        case .text: String(localized: "Paste", bundle: .floe, comment: "A verb: insert what is on the clipboard.")
        }
    }
}

/// What Settings changes in the choices for one kind.
extension KindActions {
    /// What Return does, as Settings shows it: the first default that is a row listed and can run, or nil for what
    /// Floe does. A default not listed, such as the editor's row once no editor is found, is passed over here as the
    /// launcher passes it over.
    func returnChoice(among rows: [ActionOption]) -> ActionID? {
        defaults.first { id in rows.contains { $0.id == id && !$0.isSubmenu } }
    }

    /// Return does this row from now on, or with nil what Floe does.
    mutating func setReturnChoice(_ id: ActionID?) {
        defaults = id.map { [$0] } ?? []
    }

    func shows(_ id: ActionID) -> Bool {
        !hidden.contains(id)
    }

    mutating func setShown(_ isShown: Bool, for id: ActionID) {
        if isShown {
            hidden.remove(id)
        } else {
            hidden.insert(id)
        }
    }

    /// The rows in the order the Actions menu has them.
    func ordered(_ rows: [ActionOption]) -> [ActionOption] {
        AlternativeActionRules.ordered(rows, by: order) { $0.id }
    }

    /// Moves a row up, with -1, or down, with 1, past the next row listed. A row in the order that isn't listed now,
    /// such as the editor's while no editor is found, keeps its place, so it is back there once it is listed again.
    /// Floe's own order is stored as nothing chosen.
    mutating func move(_ id: ActionID, by offset: Int, among rows: [ActionOption]) {
        let listed = rows.map(\.id)
        let shown = ordered(rows).map(\.id)
        guard let from = shown.firstIndex(of: id), shown.indices.contains(from + offset) else { return }
        let unlisted = order.filter { !listed.contains($0) }
        var ids = AlternativeActionRules.ordered(listed + unlisted, by: order) { $0 }
        guard let here = ids.firstIndex(of: id), let there = ids.firstIndex(of: shown[from + offset]) else { return }
        ids.swapAt(here, there)
        order = ids == listed ? [] : ids
    }

    /// The keys that run a row: Floe's for the kind, with the user's laid over them and none of Floe's hotkeys, as
    /// the launcher has them.
    /// `rows` are those listed, the user's scripts among them.
    func keys(for id: ActionID, of kind: SubjectKind, among rows: [ActionOption] = [], hotkeys: Set<KeyCombination> = []) -> KeyCombination? {
        ActionKeys.inForce(for: kind, choices: self, hotkeys: hotkeys, scripts: Set(rows.map(\.id)).union([id])).key(for: id)
    }

    /// Gives a row keys, or with nil takes its keys away, Floe's included. Floe's own keys for the row are stored as
    /// nothing chosen, which is how a row gets them back. Keys refused change nothing, and the refusal says why.
    /// `hotkeys` are Floe's own, which the Mac takes before a row could. Only the rows listed hold keys against
    /// others: a row no longer listed could not be given other keys to free them.
    mutating func setKeys(
        _ keys: KeyCombination?,
        for id: ActionID,
        of kind: SubjectKind,
        among rows: [ActionOption],
        hotkeys: Set<KeyCombination> = [],
        panelKeys: [KeyCombination: PanelCommand] = [:]
    ) -> KeyRefusal? {
        let floes = ActionKeys.floe(for: kind).key(for: id)
        guard let keys else {
            shortcuts[id] = nil
            if floes == nil {
                clearedKeys.remove(id)
            } else {
                clearedKeys.insert(id)
            }
            return nil
        }
        if let refusal = KeyRefusal(keys, for: id, in: self, of: kind, among: rows, hotkeys: hotkeys, panelKeys: panelKeys) {
            return refusal
        }
        shortcuts[id] = keys == floes ? nil : keys
        clearedKeys.remove(id)
        return nil
    }
}

/// Why keys were not given to a row.
enum KeyRefusal: Equatable {
    /// One of Floe's own hotkeys, such as the one that opens it: the Mac takes it before a row could.
    case hotkey(KeyCombination)
    /// Without Command the keys would be typed into the search field.
    case needsCommand(KeyCombination)
    /// The launcher, the search field or the main menu already use them.
    case reserved(KeyCombination)
    /// Another row of the kind has them, named by its title.
    case taken(KeyCombination, by: String)
    /// A launcher command has them, such as running the first result.
    case takenByPanel(KeyCombination, PanelCommand)

    /// Why these keys cannot be the row's, or nil when they can. Floe's hotkeys are never a row's. The launcher's own
    /// rule decides what the user can choose, but Floe's own keys for the row are always the row's. The keys another
    /// row has are those in force on it, Floe's included.
    init?(
        _ keys: KeyCombination,
        for id: ActionID,
        in choices: KindActions,
        of kind: SubjectKind,
        among rows: [ActionOption],
        hotkeys: Set<KeyCombination> = [],
        panelKeys: [KeyCombination: PanelCommand] = [:]
    ) {
        if hotkeys.contains(keys) {
            self = .hotkey(keys)
            return
        }
        if let command = panelKeys[keys] {
            self = .takenByPanel(keys, command)
            return
        }
        if keys != ActionKeys.floe(for: kind).key(for: id), !AlternativeActionRules.canBeChosen(keys) {
            self = keys.modifiers.contains(.command) ? .reserved(keys) : .needsCommand(keys)
            return
        }
        let inForce = ActionKeys.inForce(for: kind, choices: choices, hotkeys: hotkeys, scripts: Set(rows.map(\.id)))
        guard let other = rows.first(where: { $0.id != id && inForce.key(for: $0.id) == keys }) else { return nil }
        self = .taken(keys, by: other.title)
    }

    /// The line Settings shows under the row.
    var message: String {
        switch self {
        case let .hotkey(keys):
            String(localized: "\(keys.displayValue) is one of Floe's hotkeys, so it can't also run an action.", bundle: .floe, comment: "The placeholder is a key combination, such as ⌥ ⇧ Space, that opens Floe or runs a command from anywhere.")
        case let .needsCommand(keys):
            String(localized: "\(keys.displayValue) has no Command key. An action's keys need it, so they never take what you type in the search.", bundle: .floe, comment: "The placeholder is a key combination, such as ⌥ K.")
        case let .reserved(keys):
            String(localized: "\(keys.displayValue) already does something in the launcher.", bundle: .floe, comment: "The placeholder is a key combination, such as ⌘ K.")
        case let .taken(keys, title):
            String(localized: "\(keys.displayValue) is already the keys for \(title).", bundle: .floe, comment: "The first placeholder is a key combination, such as ⌘ K; the second is the name of an action, such as Copy Path.")
        case let .takenByPanel(keys, command):
            String(localized: "\(keys.displayValue) is already the keys for \(command.title).", bundle: .floe, comment: "The first placeholder is a key combination, such as ⌘ 1; the second is the name of a launcher command, such as Run Result 1.")
        }
    }
}

extension [String: KindActions] {
    /// The choices for a kind, or nothing chosen. Choices set back to nothing leave the dictionary, so a kind with
    /// none is neither saved nor synced.
    subscript(kind kind: SubjectKind) -> KindActions {
        get { self[kind.rawValue] ?? KindActions() }
        set { self[kind.rawValue] = newValue == KindActions() ? nil : newValue }
    }
}
