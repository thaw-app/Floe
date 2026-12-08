//
//  AppSettings+Switches.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Combine
import SwiftUI

/// The switches on commands: an extension's, worked out from its extension's and its own, and Floe's own.
extension AppSettings {
    /// Whether a command may be found and run: its extension is on, and so is the command.
    func isEnabled(_ command: ExtensionCommand) -> Bool {
        !disabledExtensions.contains(command.extensionName) && CommandLookup.isOn(command, disabled: disabledCommands, enabled: enabledCommands)
    }

    /// The switch on one command. It reads as off while its extension is off, and keeps its own value underneath.
    func enabledBinding(for command: ExtensionCommand) -> Binding<Bool> {
        Binding(
            get: { self.isEnabled(command) },
            set: { isOn in
                self.setEnabled(isOn, for: command)
            }
        )
    }

    /// Whether a built-in command is on. Anything that is not one is.
    func isOn(_ item: RootItem) -> Bool {
        item.builtInKey.map { !disabledBuiltIns.contains($0) } ?? true
    }

    /// Switches a built-in command. Clipboard History's switch also stops or starts recording what is copied, as Off
    /// in the clipboard picker does, while Floe keeps the history.
    func setOn(_ isOn: Bool, _ item: RootItem) {
        guard let key = item.builtInKey else { return }
        if isOn {
            disabledBuiltIns.remove(key)
        } else {
            disabledBuiltIns.insert(key)
        }
        if key == RootItem.clipboardHistory.settingsKey, clipboardHandler == .floe {
            clipboardHistoryEnabled = isOn
        }
    }

    func builtInBinding(for item: RootItem) -> Binding<Bool> {
        Binding(get: { self.isOn(item) }, set: { self.setOn($0, item) })
    }

    /// Whether Floe keeps its index of file names: its switch in Privacy is on, and so is File Search. The Privacy
    /// switch keeps its value while File Search is off, so switching File Search on again brings the index back.
    var keepsFileIndex: Bool {
        indexesFileNames && isOn(.fileSearch)
    }

    /// keepsFileIndex as it changes, for the index and Spotlight's recent files to follow.
    var keepsFileIndexChanges: AnyPublisher<Bool, Never> {
        $indexesFileNames.combineLatest($disabledBuiltIns) { indexes, off in indexes && !off.contains(RootItem.fileSearchKey) }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }
}

extension RootItem {
    /// The key a built-in command's switch is kept under. The clipboard row opens another app when one is chosen,
    /// and shares Clipboard History's switch.
    var builtInKey: String? {
        switch self {
        case .clipboardApp: RootItem.clipboardHistory.settingsKey
        case .menuBarSearch, .menuItemSearch, .emojiSearch, .clipboardHistory, .fileSearch, .screenshotSearch, .noteDesk, .floatingNote, .system: settingsKey
        default: nil
        }
    }
}

extension SearchContext {
    /// Whether this is a built-in command switched off, or belongs to one.
    func isOff(_ item: RootItem?) -> Bool {
        item?.builtInKey.map(disabledBuiltIns.contains) ?? false
    }
}
