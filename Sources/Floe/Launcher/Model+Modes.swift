//
//  Model+Modes.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// The modes with a model of their own, and what the launcher model lends each of them.
extension LauncherModel {
    // Each is made the first time it is used, not at launch. The hooks are read when they are called,
    // so the app delegate's are the ones used.

    func makeMenuBarSearch() -> MenuBarSearchModel {
        let search = MenuBarSearchModel(settings: settings)
        search.host = modeHost { [weak self] in self?.closeMenuBarSearch() }
        return search
    }

    func makeClipboardHistory() -> ClipboardHistoryModel {
        let history = ClipboardHistoryModel(usage: usage) { [unowned self] in clipboard }
        history.host = modeHost { [weak self] in self?.closeClipboardHistory() }
        history.saveSnippet = { SnippetStore.shared.keep($0) }
        return history
    }

    func makeFileSearch() -> FileSearchModel {
        let search = FileSearchModel()
        search.host = modeHost { [weak self] in self?.closeFileSearch() }
        search.preferredApps = { [weak self] in self?.resolvedApps.apps ?? [] }
        search.alternatives = features.actions
        search.askedArea = { [weak self] in self?.features.paths.environment.asked($0) ?? false }
        return search
    }

    /// Leaves whatever is on screen for the root search, with a text typed into it.
    func search(for text: String) {
        leaveAllModes()
        clearRootSearch()
        query = text
        focusToken += 1
    }

    func modeHost(close: @escaping () -> Void) -> ModeHost {
        ModeHost(
            showHUD: { [weak self] in self?.panelHost.showHUD($0) },
            hidePanel: { [weak self] in self?.panelHost.hidePanel() },
            dismiss: { [weak self] in
                self?.panelHost.hidePanel()
                self?.reset()
            },
            refocus: { [weak self] in self?.focusToken += 1 },
            close: close,
            search: { [weak self] in self?.search(for: $0) },
            moveToFolder: { [weak self] in self?.features.moves.begin($0) },
            showActions: { [weak self] in self?.panelHost.showActions() },
            isPanelShown: { [weak self] in self?.isPanelShown ?? false },
            paste: { [weak self] in self?.runner.paste(text: $0) },
            panelKeys: { [weak self] in self?.settings.panelKeyMap ?? .standard },
            record: { [weak self] in self?.record($0) },
            usedAction: { [weak self] in self?.usage.recordUse(of: $0.rawValue) },
            lastUsedAction: { [weak self] in self?.usage.records[$0.rawValue]?.lastUsed }
        )
    }
}
