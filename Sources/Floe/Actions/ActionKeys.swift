//
//  ActionKeys.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Carbon.HIToolbox
import ThawUI
import UniformTypeIdentifiers

/// The kinds of result whose Actions menu rows have keys of their own.
nonisolated enum SubjectKind: String, CaseIterable, Sendable {
    case app
    case file
    case folder
    case url
    case text

    /// The kind of a result, or nil for one that has none, such as a command. A file is read where it is now with
    /// `read`, unless its row knows its kind: an app found as a file is an app, a link to a folder is a folder, and a
    /// file that is gone is nothing. A text is a clipboard entry that holds one, or a snippet.
    static func of(_ item: RootItem, read: (URL) -> SubjectKind? = { of($0) }) -> SubjectKind? {
        switch item {
        case .app: .app
        case let .file(file): of(file, read: read)
        // A browser's tab is switched to, not opened, so it is not a link.
        case .webAddress, .bookmark: .url
        case let .clipboardEntry(entry): entry.kind == .text && entry.text != nil ? .text : nil
        case .snippet: .text
        default: nil
        }
    }

    /// A file whose kind its row already knows keeps it, and nothing is read: the bottom bar asks on every draw, and a
    /// link its row did not follow may lead to, or sit on, a share that stopped answering. Even looking for the link
    /// itself reads the folder it is in. So one deleted since it was listed keeps its kind while its row is shown, and
    /// an action on it fails as on any file that is gone.
    private static func of(_ file: FileResult, read: (URL) -> SubjectKind?) -> SubjectKind? {
        file.subjectKind ?? read(file.url)
    }

    static func of(_ url: URL) -> SubjectKind? {
        let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .contentTypeKey])
        guard let values else { return nil }
        if values.contentType?.conforms(to: .application) == true {
            return .app
        }
        return values.isDirectory == true && values.isPackage != true ? .folder : .file
    }
}

/// The keys that run rows of an Actions menu while their result is selected, by the row's id. The menu draws them
/// beside the rows, the views run the row whose keys are pressed, and the bottom bars' hints read them here.
struct ActionKeys: Equatable {
    private(set) var keys: [ActionID: KeyCombination]

    /// Floe's own keys on a kind of result, or with nil on a result that has none, such as a command. Files and
    /// folders share theirs, and an app has them too: one found by Search Files has a file's rows. A text keeps the
    /// favorite key a snippet had as a result with no kind. A letter is the key that types it on the layout, as the
    /// main menu's keys are.
    static func floe(for kind: SubjectKind?, on layout: KeyLayout = .current) -> ActionKeys {
        switch kind {
        case .file, .folder: ActionKeys(keys: files(on: layout))
        case .app: ActionKeys(keys: files(on: layout).merging(favorite(on: layout)) { $1 })
        case .url: ActionKeys(keys: [:])
        case nil: ActionKeys(keys: favorite(on: layout).merging(answer(on: layout)) { $1 })
        case .text: ActionKeys(keys: favorite(on: layout))
        }
    }

    /// A calculator answer is a result with no kind, so its keys are among theirs.
    private static func answer(on layout: KeyLayout) -> [ActionID: KeyCombination] {
        [
            .pasteAnswer: KeyCombination(key: .returnKey, modifiers: .command),
            .answerToSearch: KeyCombination(key: .returnKey, modifiers: [.command, .shift]),
            .copyNumber: KeyCombination(key: layout.key(typing: "c"), modifiers: [.command, .option]),
            .copyCalculation: KeyCombination(key: layout.key(typing: "c"), modifiers: [.command, .option, .shift]),
        ]
    }

    private static func favorite(on layout: KeyLayout) -> [ActionID: KeyCombination] {
        [
            .toggleFavorite: KeyCombination(key: layout.key(typing: "f"), modifiers: [.command, .shift]),
            .moveFavoriteUp: KeyCombination(key: .upArrow, modifiers: [.command, .option]),
            .moveFavoriteDown: KeyCombination(key: .downArrow, modifiers: [.command, .option]),
        ]
    }

    private static func files(on layout: KeyLayout) -> [ActionID: KeyCombination] {
        [
            .showInFinder: KeyCombination(key: .returnKey, modifiers: .command),
            .quickLook: KeyCombination(key: layout.key(typing: "y"), modifiers: .command),
            .copyPath: KeyCombination(key: layout.key(typing: "c"), modifiers: [.command, .shift]),
        ]
    }

    func key(for id: ActionID) -> KeyCombination? {
        keys[id]
    }

    /// The keys in force on a kind's rows: Floe's, with the user's choices laid over them, and none of Floe's own
    /// hotkeys, such as the one that opens it. The Mac takes those before a row could have them. `scripts` are the
    /// user's scripts on offer: keys left on any other, one renamed or taken away, never keep keys from a row that is.
    static func inForce(for kind: SubjectKind?, choices: KindActions?, hotkeys: Set<KeyCombination>, scripts: Set<ActionID>) -> ActionKeys {
        let floe = floe(for: kind)
        var result = choices.map { floe.applying($0.keeping(scripts: scripts)) } ?? floe
        if !hotkeys.isEmpty {
            result.keys = result.keys.filter { !hotkeys.contains($0.value) }
        }
        return result
    }

    /// These keys with the user's choices for a kind laid over them. Keys the user took off a row are gone. Keys
    /// the user gave a row replace its own and leave any other row that had them. Keys the user cannot choose are
    /// passed over however they were stored, and where two of the user's rows have the same keys, the first by
    /// name keeps them.
    func applying(_ choices: KindActions, on layout: KeyLayout = .current) -> ActionKeys {
        var result = keys.filter { !choices.clearedKeys.contains($0.key) }
        guard !choices.shortcuts.isEmpty else { return ActionKeys(keys: result) }
        let reserved = AlternativeActionRules.reservedKeys(on: layout)
        var given: Set<KeyCombination> = []
        for (id, chosen) in choices.shortcuts.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            guard AlternativeActionRules.canBeChosen(chosen, reserved: reserved), given.insert(chosen).inserted else { continue }
            result = result.filter { $0.value != chosen }
            result[id] = chosen
        }
        return ActionKeys(keys: result)
    }

    /// The rows with their keys set, a submenu's rows included. A row is given keys by its id, so a row without one
    /// has none.
    func keyed(_ rows: [ItemAction?]) -> [ItemAction?] {
        rows.map { $0.map(withKeys) }
    }

    private func withKeys(_ row: ItemAction) -> ItemAction {
        var row = row
        row.shortcut = row.id.flatMap { keys[$0] }
        row.children = row.children.map(withKeys)
        return row
    }

    /// The row the keys run: the first in menu order, a submenu's rows included, whose id has them.
    func row(for pressed: KeyCombination, in rows: [ItemAction?]) -> ItemAction? {
        for case let row? in rows {
            if let id = row.id, keys[id] == pressed {
                return row
            }
            if let child = self.row(for: pressed, in: row.children) {
                return child
            }
        }
        return nil
    }

    /// A view's key as a combination. Enter on the keypad is Return, as the views read it.
    static func pressed(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> KeyCombination {
        KeyCombination(key: keyCode == 76 ? .returnKey : KeyCode(rawValue: Int(keyCode)), modifiers: Modifiers(nsEventFlags: flags))
    }

    /// Runs the row the pressed keys belong to. True when they were a row's keys, whether the row ran or not;
    /// false leaves them to the view. Every row's keys have Command, so what is typed into a search never reads a
    /// file's kind (`keys`) or builds a row (`rows`).
    static func handle(_ pressed: KeyCombination, keys: () -> ActionKeys, rows: () -> [ItemAction?], collapsed: Bool = false) -> Bool {
        guard pressed.modifiers.contains(.command) else { return false }
        let keys = keys()
        guard keys.keys.values.contains(pressed) else { return false }
        // Collapsed, the selected row is not on screen.
        if collapsed {
            return true
        }
        if let row = keys.row(for: pressed, in: rows()) {
            row.run()
            return true
        }
        // A kind's keys are the view's even where the result lacks the row, so they are never typed into the
        // search. Return with them held still does what Return does.
        return pressed.key != .returnKey
    }
}

/// What each key types on a keyboard layout: the one the Mac types with now, or a fixed one in a test. Floe names its
/// letter keys by what they type, so ⌘Y is the key that types y on a German keyboard too, and ⌘Z stays Undo there.
struct KeyLayout {
    let text: (KeyCode) -> String
    /// What each key types with Shift held, which is how a key press with Shift reads.
    let shifted: (KeyCode) -> String

    init(text: @escaping (KeyCode) -> String, shifted: ((KeyCode) -> String)? = nil) {
        self.text = text
        self.shifted = shifted ?? text
    }

    static var current: KeyLayout {
        KeyLayout(text: { $0.keyEquivalent }, shifted: { typedWithShift($0) ?? $0.keyEquivalent })
    }

    /// What the key types with Shift on the Mac's layout, read as AppKit reads charactersIgnoringModifiers.
    private static func typedWithShift(_ key: KeyCode) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        // The layout's bytes belong to the input source, which has to live until the translation is done.
        return withExtendedLifetime(source) {
            let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
            guard let bytes = CFDataGetBytePtr(data) else { return nil }
            var characters = [UniChar](repeating: 0, count: 4)
            var count = 0
            var deadKeys: UInt32 = 0
            let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) {
                UCKeyTranslate(
                    $0,
                    UInt16(truncatingIfNeeded: key.rawValue),
                    UInt16(kUCKeyActionDisplay),
                    UInt32(shiftKey >> 8) & 0xFF,
                    UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysMask),
                    &deadKeys,
                    characters.count,
                    &count,
                    &characters
                )
            }
            return status == noErr && count > 0 ? String(utf16CodeUnits: characters, count: count) : nil
        }
    }

    /// The key that types the character with no modifier held, or its key on a US keyboard where no key does.
    func key(typing character: Character) -> KeyCode {
        let us = Self.us[character] ?? .space
        if text(us) == String(character) {
            return us
        }
        return Self.us.values.sorted { $0.rawValue < $1.rawValue }.first { text($0) == String(character) } ?? us
    }

    /// The keys that type a letter, a digit or a mark on a US keyboard, by what they type there. On other layouts
    /// these same keys type the other letters and marks.
    static let us: [Character: KeyCode] = [
        "a": .a, "b": .b, "c": .c, "d": .d, "e": .e, "f": .f, "g": .g, "h": .h, "i": .i, "j": .j, "k": .k, "l": .l,
        "m": .m, "n": .n, "o": .o, "p": .p, "q": .q, "r": .r, "s": .s, "t": .t, "u": .u, "v": .v, "w": .w, "x": .x,
        "y": .y, "z": .z, "0": .zero, "1": .one, "2": .two, "3": .three, "4": .four, "5": .five, "6": .six,
        "7": .seven, "8": .eight, "9": .nine, "`": .grave, "-": .minus, "=": .equal, "[": .leftBracket,
        "]": .rightBracket, "\\": .backslash, ";": .semicolon, "'": .quote, ",": .comma, ".": .period, "/": .slash,
    ]
}
