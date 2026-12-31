//
//  SettingsSync.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import FloeSync
import Foundation
import ThawUI

/// Which of Floe's stored settings sync between Macs, and how each becomes records. A setting in neither
/// list here is not synced, and `SettingsSyncTests` fails until it is put in one.
enum SettingsSync {
    /// How one stored setting is cut into records.
    enum Shape {
        /// One record holds the whole value.
        case whole
        /// A dictionary with one record per entry, so two Macs changing different entries both keep theirs.
        /// With `only`, the other entries stay on this Mac.
        case entries(only: Set<String>?)
        /// A list in a chosen order: one record per member, and one more for the order.
        case ordered
    }

    struct Field {
        let name: String
        let shape: Shape
        /// Whether JSON is a value this setting can hold. A record that is not one is refused, not stored.
        let accepts: (Data) -> Bool
    }

    private static func field(_ name: String, _ type: (some Decodable).Type, _ shape: Shape = .whole) -> Field {
        Field(name: name, shape: shape) { (try? JSONDecoder().decode(type, from: $0)) != nil }
    }

    static let synced: [Field] = [
        field("toggleHotkey", KeyCombination.self),
        field("commandHotkeys", KeyCombination.self, .entries(only: nil)),
        field("aliases", String.self, .entries(only: nil)),
        field("favorites", String.self, .ordered),
        field("fallbacks", String.self, .ordered),
        field("hiddenResults", String.self, .entries(only: nil)),
        field("actionChoices", KindActions.self, .entries(only: nil)),
        field("panelKeys", PanelKeyChoices.self),
        field("quickPickHints", QuickPickHints.self),
        field("switchesToASCIIInput", Bool.self),
        field("emojiSkinTone", EmojiSkinTone.self),
        field("popToRootDelay", Int.self),
        field("rememberMenuBarQuery", Bool.self),
        field("notesApp", NotesApp.self),
        field("notesURLTemplate", String.self),
        field("launcherTintIsDynamic", Bool.self),
        field("launcherTintLight", LauncherTint.self),
        field("launcherTintDark", LauncherTint.self),
        field("launcherBorder", LauncherBorder.self),
        field("launcherShowsBorder", Bool.self),
        field("launcherShowsShadow", Bool.self),
        field("launcherGlass", LauncherGlass.self),
        field("definitionKeyword", String.self),
        field("awakeLetsDisplaySleep", Bool.self),
        field("pathSort", PathSort.self),
        field("launcherLayout", LauncherLayout.self),
        field("searchFieldShape", SearchFieldShape.self),
        field("searchFieldCorners", SearchFieldCorners.self),
        field("searchFieldBeam", SearchFieldBeam.self),
        field("searchFieldBeamFrameRate", Double.self),
        field("separatesSearchField", Bool.self),
        // Of the shell settings only the prefix: whether commands run at all is decided on each Mac.
        field("shell", CommandPrefix.self, .entries(only: ["prefix"])),
    ]

    /// What an imported settings file may do to a setting kept on this Mac. A file can come from anyone.
    enum OnImport {
        /// The file's value is taken: it is a choice, not a consent.
        case takesFile
        /// This Mac's value stays, whatever the file holds.
        case keepsThisMac
        /// The file may switch it off or take names out of it, never switch it on or add names.
        case mayOnlyRemove
        /// The file may switch it on or add names, never the other way. For a promise or a list of things switched off.
        case mayOnlyAdd

        /// The value an import keeps. A file that holds none, or one of another kind, leaves this Mac's in place.
        func value(mine: Any?, theirs: Any?) -> Any? {
            switch self {
            case .takesFile: return theirs
            case .keepsThisMac: return mine
            case .mayOnlyRemove, .mayOnlyAdd:
                if let mine = mine as? Bool, let theirs = theirs as? Bool {
                    return self == .mayOnlyAdd ? mine || theirs : mine && theirs
                }
                if let mine = mine as? [String], let theirs = theirs as? [String] {
                    let names = self == .mayOnlyAdd ? Set(mine).union(theirs) : Set(mine).intersection(theirs)
                    return names.sorted()
                }
                return mine
            }
        }
    }

    struct Local {
        let onImport: OnImport
        let why: String

        /// The rule has no default, so a setting added later cannot skip the decision.
        init(_ onImport: OnImport, _ why: String) {
            self.onImport = onImport
            self.why = why
        }
    }

    /// The settings that never leave this Mac, each with what an import may do to it and why.
    static let thisMacOnly: [String: Local] = [
        "notesFolder": Local(.takesFile, "a path on this Mac"),
        "appSearchFolders": Local(.takesFile, "paths to application folders on this Mac"),
        "launcherScreen": Local(.takesFile, "names a screen connected to this Mac"),
        "terminalApp": Local(.takesFile, "holds the app's path on this Mac"),
        "editorApp": Local(.takesFile, "holds the app's path on this Mac"),
        "browserApp": Local(.takesFile, "holds the app's path on this Mac"),
        "clipboardApp": Local(.takesFile, "holds the app's path on this Mac"),
        "clipboardHandler": Local(.takesFile, "goes with the clipboard app chosen on this Mac"),
        "clipboardURL": Local(.takesFile, "goes with the clipboard app chosen on this Mac"),
        "clipboardHistoryEnabled": Local(.mayOnlyRemove, "whether this Mac records what is copied"),
        "clipboardExcludedApps": Local(.mayOnlyAdd, "taking an app out saves what is copied in it, which is decided on each Mac"),
        "autoQuitApps": Local(.takesFile, "which apps may quit goes with how this Mac is used"),
        "includeRaycastExtensions": Local(.mayOnlyRemove, "reads a folder on this Mac and loads the code in it"),
        "disabledExtensions": Local(.mayOnlyAdd, "switching an extension back on runs its code, which is decided on each Mac"),
        "disabledCommands": Local(.mayOnlyAdd, "switching a command back on runs its code, which is decided on each Mac"),
        "enabledCommands": Local(.mayOnlyRemove, "switching a command on runs its code, which is decided on each Mac"),
        "menuBarCommands": Local(.mayOnlyRemove, "the commands running in this Mac's menu bar"),
        "menuBarItemNames": Local(.takesFile, "keyed by where an item sits in this Mac's menu bar"),
        "searchSources": Local(.keepsThisMac, "each source was switched on here after macOS asked for access"),
        "indexesFileNames": Local(.keepsThisMac, "a permission given on this Mac"),
        "focusShortcut": Local(.takesFile, "names a Shortcut that exists on this Mac"),
        "screenshotFolders": Local(.takesFile, "paths on this Mac"),
        "readsScreenshotText": Local(.mayOnlyRemove, "whether this Mac keeps the text read in its screenshots, and off forgets it here"),
        "screenshotRetention": Local(.keepsThisMac, "moves this Mac's screenshots to the Trash, which is decided on each Mac"),
        "fetchesExchangeRates": Local(.keepsThisMac, "consent to a download, given on this Mac"),
        "lentSignIns": Local(.keepsThisMac, "sign-ins lent to extensions on this Mac"),
        "shellEnvironmentExtensions": Local(.keepsThisMac, "hands an extension this Mac's shell environment, tokens included, so it is decided on each Mac"),
        "aiSource": Local(.takesFile, "what answers depends on what is installed and signed in here"),
        "menuBarApp": Local(.takesFile, "goes with the menu bar apps installed on this Mac"),
        "aiBaseURL": Local(.takesFile, "goes with a key in this Mac's Keychain"),
        "aiModel": Local(.takesFile, "goes with the AI source of this Mac"),
        "aiTool": Local(.takesFile, "a command line tool installed on this Mac"),
        "aiToolModels": Local(.takesFile, "goes with the tools installed on this Mac"),
        "aiSourceByExtension": Local(.takesFile, "goes with the AI source of this Mac"),
        "aiOnThisMacOnly": Local(.mayOnlyAdd, "a promise about this Mac, never loosened from elsewhere"),
        "aiEnabled": Local(.mayOnlyRemove, "whether this Mac asks AI anything, and only switched on here"),
        "disabledBuiltIns": Local(.mayOnlyAdd, "switching Clipboard History back on records what is copied, which is decided on each Mac"),
        "remembersSearches": Local(.mayOnlyRemove, "whether this Mac keeps a history, and off forgets it here"),
        "keepsReceipts": Local(.mayOnlyRemove, "whether this Mac keeps receipts, and off forgets them here"),
        "recordsExtensionAccess": Local(.keepsThisMac, "whether this Mac keeps the access record, and off forgets it here"),
        "followsThawAppearance": Local(.takesFile, "needs Thaw running on this Mac and asks it"),
        "hyperKey": Local(.keepsThisMac, "changes a key on this Mac's keyboards and needs Accessibility here"),
        "showInDock": Local(.takesFile, "how the app sits on this Mac"),
        "showInMenuBar": Local(.takesFile, "how the app sits on this Mac"),
        "settingsTheme": Local(.takesFile, "Black is chosen for this Mac's display"),
        "textSize": Local(.takesFile, "chosen for this Mac's display"),
        "hasSeenOnboarding": Local(.takesFile, "the welcome is shown once on each Mac"),
        "diagnosticLogging": Local(.mayOnlyRemove, "a log file on this Mac"),
        "syncsWithICloud": Local(.keepsThisMac, "the sync switch itself, so each Mac joins by choice"),
        "backups": Local(.keepsThisMac, "writes files to a folder on this Mac, which only its user chooses"),
        "syncsExtensionSettings": Local(.mayOnlyRemove, "whether this Mac shares its extensions' settings, chosen on each Mac"),
    ]

    static let prefix = "s."
    private static let orderSuffix = "#order"

    static func text(_ value: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func value(_ text: String) -> Any? {
        try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)
    }

    /// The records for the stored settings, given as the object their JSON reads to.
    static func records(of settings: [String: Any]) -> [String: String] {
        var records: [String: String] = [:]
        for field in synced {
            guard let stored = settings[field.name] else { continue }
            let key = prefix + field.name
            switch field.shape {
            case .whole:
                records[key] = text(stored)
            case let .entries(only):
                for (name, entry) in stored as? [String: Any] ?? [:] where only?.contains(name) != false {
                    records["\(key)/\(name)"] = text(entry)
                }
            case .ordered:
                let members = stored as? [String] ?? []
                for member in members {
                    records["\(key)/\(member)"] = "true"
                }
                records[key + orderSuffix] = text(members)
            }
        }
        return records
    }

    private static func target(of key: String) -> (field: Field, entry: String?, isOrder: Bool)? {
        guard key.hasPrefix(prefix) else { return nil }
        let rest = key.dropFirst(prefix.count)
        let name = rest.prefix { $0 != "/" && $0 != "#" }
        guard let field = synced.first(where: { $0.name == name }) else { return nil }
        let tail = rest.dropFirst(name.count)
        if tail.isEmpty {
            return (field, nil, false)
        }
        return tail == orderSuffix ? (field, nil, true) : (field, String(tail.dropFirst()), false)
    }

    /// Whether a record is one this version can store: its shape matches the setting, and its value reads.
    private static func isAcceptable(_ text: String, for target: (field: Field, entry: String?, isOrder: Bool)) -> Bool {
        let data = Data(text.utf8)
        switch target.field.shape {
        case .whole:
            return target.entry == nil && !target.isOrder && target.field.accepts(data)
        case let .entries(only):
            guard let entry = target.entry, !target.isOrder else { return false }
            return only?.contains(entry) != false && target.field.accepts(data)
        case .ordered:
            if target.isOrder {
                return (try? JSONDecoder().decode([String].self, from: data)) != nil
            }
            return target.entry != nil && text == "true"
        }
    }

    /// The stored settings with another Mac's records taken in, and the keys that were refused.
    /// A key of a setting this version does not know is left alone, and is not a refusal.
    static func applying(_ changed: [String: String], removed: Set<String>, to settings: [String: Any]) -> (settings: [String: Any], refused: Set<String>) {
        var settings = settings
        var refused: Set<String> = []
        var orders: [String: [String]] = [:]
        for (key, text) in changed {
            guard let target = target(of: key) else { continue }
            guard isAcceptable(text, for: target), let value = value(text) else {
                refused.insert(key)
                continue
            }
            let name = target.field.name
            if target.isOrder {
                orders[name] = value as? [String]
            } else if let entry = target.entry {
                set(.some(value), entry: entry, of: target.field, in: &settings)
            } else {
                settings[name] = value
            }
        }
        for key in removed {
            guard let target = target(of: key), !target.isOrder else { continue }
            if let entry = target.entry {
                set(nil, entry: entry, of: target.field, in: &settings)
            } else {
                settings[target.field.name] = nil
            }
        }
        for (name, order) in orders {
            settings[name] = OrderedSync.arranged(settings[name] as? [String] ?? [], by: order)
        }
        keepCornersInStep(with: changed.filter { !refused.contains($0.key) }, in: &settings)
        return (settings, refused)
    }

    /// A newer Floe writes searchFieldShape as the roundness's nearest shape, so any other shape came from an older Mac and
    /// moves the slider to its place. The records can arrive one at a time, so a roundness alone brings the shape with it.
    private static func keepCornersInStep(with changed: [String: String], in settings: inout [String: Any]) {
        let corners = (settings["searchFieldCorners"] as? Double).map(SearchFieldCorners.init(roundness:))
        if changed[prefix + "searchFieldShape"] != nil {
            guard let shape = (settings["searchFieldShape"] as? String).flatMap(SearchFieldShape.init(rawValue:)), corners?.nearestShape != shape else { return }
            settings["searchFieldCorners"] = SearchFieldCorners(shape).roundness
        } else if changed[prefix + "searchFieldCorners"] != nil, let corners {
            settings["searchFieldShape"] = corners.nearestShape.rawValue
        }
    }

    private static func set(_ value: Any?, entry: String, of field: Field, in settings: inout [String: Any]) {
        if case .ordered = field.shape {
            var members = settings[field.name] as? [String] ?? []
            members.removeAll { $0 == entry }
            if value != nil {
                members.append(entry)
            }
            settings[field.name] = members
        } else {
            var entries = settings[field.name] as? [String: Any] ?? [:]
            entries[entry] = value
            settings[field.name] = entries
        }
    }
}

/// A list whose members and whose order travel as separate records.
nonisolated enum OrderedSync {
    /// The members in the order given, then those the order does not name, as they stood.
    /// The order may name members that are gone; it never adds or removes one.
    static func arranged<Member: Hashable>(_ members: [Member], by order: [Member]) -> [Member] {
        let held = Set(members)
        return Array((order.filter(held.contains) + members).uniqued())
    }
}

/// A list of items as records: one per item under its id, and one for the order they are listed in.
struct ItemSync<Item> {
    let prefix: String
    let id: (Item) -> String
    let encode: (Item) -> String?
    let decode: (String) -> Item?

    private var orderKey: String {
        prefix + "#order"
    }

    /// The list as sync sees it. A file that could not be read is read again before the answer, as it may be back.
    func list(in file: URL, reload: @escaping () -> Void) -> SyncList {
        SyncList(
            itemPrefix: prefix + "/",
            orderKey: orderKey,
            isUnread: {
                if JSONFile.isUnread(file) {
                    reload()
                }
                return JSONFile.isUnread(file)
            },
            replaced: { JSONFile.copies(of: file) },
            isSaved: { !JSONFile.isUnsaved(file) }
        )
    }

    func records(of items: [Item]) -> [String: String] {
        var records: [String: String] = [:]
        for item in items {
            records["\(prefix)/\(id(item))"] = encode(item)
        }
        records[orderKey] = SettingsSync.text(items.map(id))
        return records
    }

    /// The items with another Mac's records taken in, and the keys that were refused. Other prefixes are not looked at.
    func applying(_ changed: [String: String], removed: Set<String>, to items: [Item]) -> (items: [Item], refused: Set<String>) {
        var items = items
        var refused: Set<String> = []
        var order: [String]?
        for (key, text) in changed where key.hasPrefix(prefix + "/") || key == orderKey {
            if key == orderKey {
                order = try? JSONDecoder().decode([String].self, from: Data(text.utf8))
                if order == nil {
                    refused.insert(key)
                }
            } else if let item = decode(text), key == "\(prefix)/\(id(item))" {
                if let index = items.firstIndex(where: { id($0) == id(item) }) {
                    items[index] = item
                } else {
                    items.append(item)
                }
            } else {
                refused.insert(key)
            }
        }
        let gone = Set(removed.filter { $0.hasPrefix(prefix + "/") }.map { String($0.dropFirst(prefix.count + 1)) })
        items.removeAll { gone.contains(id($0)) }
        if let order {
            let byID = Dictionary(items.map { (id($0), $0) }) { first, _ in first }
            items = OrderedSync.arranged(items.map(id), by: order).compactMap { byID[$0] }
        }
        return (items, refused)
    }
}

extension ItemSync {
    private static func text(_ value: some Encodable) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) }
    }

    static var snippets: ItemSync<Snippet> {
        ItemSync<Snippet>(prefix: "snip", id: \.id.uuidString, encode: { ItemSync<Snippet>.text($0) }, decode: { try? JSONDecoder().decode(Snippet.self, from: Data($0.utf8)) })
    }

    static var quicklinks: ItemSync<Quicklink> {
        ItemSync<Quicklink>(prefix: "ql", id: \.id.uuidString, encode: { ItemSync<Quicklink>.text($0) }, decode: { try? JSONDecoder().decode(Quicklink.self, from: Data($0.utf8)) })
    }
}
