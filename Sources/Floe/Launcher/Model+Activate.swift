//
//  Model+Activate.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// Opening a root result.
extension LauncherModel {
    /// Return on a result: the default the user chose for it, or else what Floe does.
    func activate(_ item: RootItem, flags: NSEvent.ModifierFlags = []) {
        if features.actions.open(item, flags: flags) {
            return
        }
        openAsFloeDoes(item, flags: flags)
    }

    /// A scope's row is found just now and gone next time: opening one records no frecency entry. A completion of the
    /// typed path is the exception, as its feature decides.
    private func openFoundJustNow(_ item: RootItem, flags: NSEvent.ModifierFlags) {
        features.paths.opened(item)
        (scopeResultOpener ?? { self.openScopeResult($0, flags: flags) })(item)
    }

    /// Executes the selected root result, including routing Settings rows to their requested page. The keys held
    /// reach the emoji and shell rows, which give them a meaning.
    func openAsFloeDoes(_ item: RootItem, flags: NSEvent.ModifierFlags = []) {
        // An emoji keeps its own count of uses and remembers no query.
        if features.emoji.open(item, flags: flags) {
            return
        }
        if item.isScopeResult {
            openFoundJustNow(item, flags: flags)
            return
        }
        if case let .askAI(question) = item {
            // Nothing about a question is kept: no usage record either.
            openAskAI(question)
            return
        }
        rememberOpening(item)
        if !openByOwner(item, flags: flags) {
            openWithoutOwner(item)
        }
    }

    private func openWithoutOwner(_ item: RootItem) {
        switch item {
        case let .app(app):
            NSWorkspace.shared.openWithoutWaiting(app.url)
            panelHost.hidePanel()
            reset()
        case let .command(command):
            runner.run(command)
        case let .fallbackCommand(command, text):
            runner.run(command, arguments: Fallback.arguments(for: command, text: text), fallbackText: text)
        case .menuBarSearch, .clipboardHistory, .clipboardApp, .screenshotSearch, .noteDesk:
            openView(item)
        case .emojiSearch, .fileSearch, .searchFiles:
            openSearch(item)
        case .settings, .extensionStore:
            panelHost.hidePanel()
            panelHost.openSettings(item.settingsPage)
        case let .quicklink(link, queryText, _, _):
            openQuicklink(link, query: queryText)
        case let .finderSelection(role, app):
            openFinderSelection(in: role, app: app)
        case let .snippet(snippet):
            let expansion = SnippetStore.shared.expanded(snippet, from: runner.pasteboard)
            runner.paste(text: expansion.text, cursorBack: expansion.cursorBack)
        default:
            break
        }
    }

    /// The searches that open with text in the field: the emoji search with its keyword, the file search with what was typed.
    private func openSearch(_ item: RootItem) {
        switch item {
        case .emojiSearch:
            query = EmojiSearchProvider.prefix
            focusToken += 1
        case .fileSearch:
            openFileSearch(with: query)
        case let .searchFiles(text):
            openFileSearch(with: text)
        default:
            break
        }
    }

    private func openQuicklink(_ link: Quicklink, query: String) {
        guard link.fillsOnOpening else {
            if let destination = url(for: link, query: query) {
                openLink(destination, app: link.openWith)
            }
            panelHost.hidePanel()
            reset()
            return
        }
        // The panel goes first, so a Command-C borrowed for the selection reaches the app behind it.
        panelHost.hidePanel()
        reset()
        Task { await openFilled(link, query: query) }
    }

    /// Opens a link with its {selection} and {clipboard} read now. Without a selection to fill it opens nothing and says why.
    func openFilled(_ link: Quicklink, query: String) async {
        var fills = QuicklinkFills()
        var lookups = PlaceholderLookups()
        if link.fillsClipboard {
            fills.clipboard = quicklinkFills.clipboard()
            // Before the selection is read, which may copy it: earlier copies are counted in the history as it is now.
            lookups = quicklinkFills.lookups(fills.clipboard)
        }
        if link.fillsSelection {
            guard let selection = await selectedText() else { return }
            fills.selection = selection
        }
        if let destination = url(for: link, query: query, fills: fills, lookups: lookups) {
            openLink(destination, app: link.openWith)
        }
    }

    /// The text selected in the app in front. Nil once the HUD said why there is none.
    private func selectedText() async -> String? {
        do {
            return try await quicklinkFills.selection()
        } catch SelectionError.accessibilityOff {
            panelHost.showHUD(SelectionError.accessibilityOff.localizedDescription)
        } catch {
            panelHost.showHUD(String(localized: "No text is selected.", bundle: .floe, comment: "A quicklink that fills in the selected text found none."))
        }
        return nil
    }

    /// Translate Selection: types the selected text after the translate keyword and shows the launcher with it.
    func translateSelection() async {
        guard let selection = await selectedText() else { return }
        query = Translate.typing(selection: selection)
        focusToken += 1
        panelHost.showPanel()
    }
}
