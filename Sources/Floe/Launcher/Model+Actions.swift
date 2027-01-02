//
//  Model+Actions.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The Actions menu of the root search.
extension LauncherModel {
    private var actionHost: ActionHost {
        ActionHost(
            showHUD: { [weak self] in self?.panelHost.showHUD($0) },
            dismiss: { [weak self] in self?.leave() },
            preferredApps: resolvedApps.apps,
            record: { [weak self] in self?.record($0) },
            search: { [weak self] in self?.search(for: $0) },
            moveToFolder: { [weak self] in self?.features.moves.begin($0) },
            used: { [weak self] in self?.usage.recordUse(of: $0.rawValue) },
            lastUsed: { [weak self] in self?.usage.records[$0.rawValue]?.lastUsed }
        )
    }

    var selectedRootItem: RootItem? {
        results.indices.contains(selection) ? results[selection].item : nil
    }

    /// What Return does to a result, as its button and the first row of its menu say it.
    func primaryActionTitle(for item: RootItem) -> String {
        features.actions.returnTitle(for: item) ?? floeActionTitle(for: item)
    }

    /// What Floe's own Return on a result is called.
    func floeActionTitle(for item: RootItem) -> String {
        switch item {
        case let .command(command) where command.mode == "menu-bar":
            if isInMenuBar(command) {
                String(localized: "Remove from Menu Bar", bundle: .floe)
            } else {
                String(localized: "Add to Menu Bar", bundle: .floe)
            }
        case .clipboardEntry: String(localized: "Paste", bundle: .floe, comment: "A verb: insert what is on the clipboard.")
        case .askAI: String(localized: "Ask", bundle: .floe, comment: "A verb on a button: send the question to AI.")
        case .menuBarItem: String(localized: "Click Item", bundle: .floe)
        case .browserTab(.tab): String(localized: "Switch to Tab", bundle: .floe)
        case .webAddress: openInBrowserTitle
        default: ownerReturnTitle(for: item) ?? String(localized: "Open", bundle: .floe, comment: "A verb on a button: open the selected result.")
        }
    }

    /// Opens a scope's row the way its own view does: the file, the pasted entry, the clicked item.
    func openScopeResult(_ item: RootItem, flags: NSEvent.ModifierFlags = []) {
        switch item {
        case let .file(file): fileSearch.open(file)
        case let .clipboardEntry(entry): clipboardHistory.paste(entry)
        case let .menuBarItem(extra, _): menuBarSearch.open(extra)
        case .menuBarAccess: openMenuBarSearch()
        case let .browserTab(.tab(tab)): switchToBrowserTab(tab)
        case let .browserTab(.access(browser)): SystemCommand.askForAutomation(toControl: browser.name)
        case let .webAddress(address): open(address)
        // The keys held reach the row's owner, as they do from activate: a command opens in a terminal with Command.
        default: _ = openByOwner(item, flags: flags)
        }
    }

    /// Brings a tab forward once the panel is gone. A refusal is answered here, where the user asked for the tab.
    private func switchToBrowserTab(_ tab: BrowserTab) {
        panelHost.hidePanel()
        reset()
        BrowserTabs.activate(tab) { [weak self] outcome in
            switch outcome {
            case .text(BrowserTabScripts.switched): break
            case .refused: SystemCommand.askForAutomation(toControl: tab.browser.name)
            case .text, .failed: self?.panelHost.showHUD(String(localized: "That tab is no longer open", bundle: .floe))
            }
        }
    }

    func rootActions(for item: RootItem) -> [ItemAction?] {
        let returnRow = ItemAction(title: primaryActionTitle(for: item), symbol: "return", id: .primary) { [weak self] in self?.activate(item) }
        return features.actions.menu(returnRow, rows: floeActions(for: item), for: item)
    }

    /// The rows of a result's Actions menu after the Return row, with their keys: Floe's own, then the user's
    /// scripts that act on it. The user's choices arrange the menu from them, Return runs a default among them,
    /// and keys run them, a row the menu leaves out included.
    func floeActions(for item: RootItem) -> [ItemAction?] {
        features.actions.rows(ownActions(for: item), for: item)
    }

    private func ownActions(for item: RootItem) -> [ItemAction?] {
        var actions: [ItemAction?] = []
        switch item {
        case let .app(app):
            actions += [nil] + AppActions.actions(for: app, host: actionHost) + AutoQuit.actions(for: app, settings: settings, host: actionHost)
        case let .command(command):
            actions.append(ItemAction(title: String(localized: "Configure Extension…", bundle: .floe), symbol: "gearshape", id: .configureExtension) { [weak self] in
                self?.panelHost.hidePanel()
                self?.panelHost.openSettings(.extensionPage(command.extensionName))
            })
        case let .file(file):
            actions += FileActions.actions(for: file.url, isFolder: file.isFolder, host: actionHost)
        case let .clipboardEntry(entry):
            if entry.hasFormatting {
                actions.append(ItemAction(title: ClipboardEntry.pastePlainTitle, symbol: "textformat", id: .pastePlain) { [weak self] in
                    self?.clipboardHistory.paste(entry, plain: true)
                })
            }
            actions.append(ItemAction(title: String(localized: "Copy", bundle: .floe, comment: "A verb: put the selection on the clipboard."), symbol: "doc.on.doc", id: .copy) { [weak self] in
                self?.clipboardHistory.copy(entry, dismissPanel: false)
            })
            if entry.asSnippet != nil {
                actions.append(ItemAction(title: ClipboardEntry.saveAsSnippetTitle, symbol: "text.badge.plus", id: .saveAsSnippet) { [weak self] in
                    self?.clipboardHistory.saveAsSnippet(entry)
                })
            }
            actions += exclusionActions(for: entry)
        case .webAddress, .quicklink, .bookmark:
            actions += linkActions(for: item)
        default:
            actions += (ownerActions(for: item) ?? []) + emojiWordActions(for: item)
        }
        if Self.keepsItsPlace(item) {
            let favorite = isFavorite(item)
            actions += [nil] + shortcutActions(for: item) + [
                ItemAction(title: favorite ? String(localized: "Remove from Favorites", bundle: .floe) : String(localized: "Add to Favorites", bundle: .floe), symbol: favorite ? "star.slash" : "star", id: .toggleFavorite) { [weak self] in
                    self?.toggleFavorite(item)
                },
            ] + favoriteMoves(for: item)
        }
        if Self.canBeHidden(item) {
            actions.append(ItemAction(title: String(localized: "Hide from Search", bundle: .floe), symbol: "eye.slash", id: .hideFromSearch) { [weak self] in
                self?.hideFromSearch(item)
            })
        }
        let fallbacks = fallbackActions(for: item)
        return actions + (fallbacks.isEmpty ? [] : [nil] + fallbacks) + rankingActions(for: item)
    }

    /// Only a result that is there every time, and was opened, has a ranking of its own to lose: the search weighs
    /// no other row by how often it was opened from here.
    private func rankingActions(for item: RootItem) -> [ItemAction?] {
        guard Self.keepsItsPlace(item), usage.records[item.id] != nil else { return [] }
        let reset = ItemAction(title: String(localized: "Reset Ranking", bundle: .floe, comment: "An action on a search result: forget how often it was opened, so the search ranks it as new."), symbol: "arrow.counterclockwise", id: .resetRanking) { [weak self] in
            self?.resetRanking(of: item)
        }
        return [reset]
    }

    func resetRanking(of item: RootItem) {
        usage.forget(item.id)
        panelHost.showHUD(String(localized: "Reset the ranking of \(item.title)", bundle: .floe, comment: "Shown briefly after the search forgot how often a result was opened. The placeholder is the result's name, such as Safari."))
        refresh()
    }

    /// Keeps the search that just opened something, and the row it opened when one is named, unless the user
    /// switched that off.
    func rememberQuery(opening id: String? = nil) {
        guard settings.remembersSearches else { return }
        usage.recordQuery(query)
        if let id {
            usage.recordPick(of: id, for: query)
        }
    }

    /// Whether the search query holds inline arguments for a script with a password field, so the query stays
    /// out of search history.
    func hidesSearchQuery(opening item: RootItem) -> Bool {
        if case let .script(script) = item {
            return script.hasPasswordArgument && script.argumentsText(in: query) != nil
        }
        return false
    }

    /// Counts a result opened from the search: its use, the search, and the row as picked from it.
    func rememberOpening(_ item: RootItem) {
        if case .searchFiles = item {
            // A transient row for the query text: opening it records no frecency entry, and no pick from the search.
            rememberQuery()
        } else {
            usage.recordUse(of: item.id)
            if !hidesSearchQuery(opening: item) {
                rememberQuery(opening: item.id)
            }
        }
    }

    /// Up at the top of the list brings back the search before this one: from an empty field the newest,
    /// and from a search brought back this way the one before it. Answers whether the key was used.
    func recallOlderQuery() -> Bool {
        guard selection == 0 else { return false }
        let queries = usage.queries
        // Typing over a search that was brought back ends the walk: the field no longer holds it.
        let held = recalledQuery.flatMap { queries.indices.contains($0) && queries[$0] == query ? $0 : nil }
        guard query.isEmpty || held != nil else { return false }
        let older = (held ?? queries.count) - 1
        guard queries.indices.contains(older) else { return held != nil }
        recalledQuery = older
        query = queries[older]
        return true
    }

    /// Takes a result out of the search. It is brought back from Settings, where it is listed by the title it had.
    func hideFromSearch(_ item: RootItem) {
        guard Self.canBeHidden(item) else { return }
        settings.hiddenResults[item.id] = item.title
        settings.favorites.removeAll { $0 == item.id }
        panelHost.showHUD(String(localized: "Hidden from search. Settings › Commands brings it back.", bundle: .floe))
        refresh()
    }

    /// What may be hidden: a result that is there every time, and not the way into Settings, where hiding is undone.
    static func canBeHidden(_ item: RootItem) -> Bool {
        if case .settings = item {
            return false
        }
        return keepsItsPlace(item)
    }

    /// Whether a result is there the next time the launcher opens, so a favorite of it means something.
    static func keepsItsPlace(_ item: RootItem) -> Bool {
        switch item {
        case .calculator, .emoji, .searchFiles, .event, .quicklink: false
        case .file, .clipboardEntry, .menuBarItem, .menuBarAccess, .pathAccess: false
        case .browserTab: false
        case let .focus(request, _): request == .toggle
        case .askAI, .webAddress, .shell, .process, .receipt, .checkpointDraft, .reminderDraft, .eventDraft, .timer, .awake, .contact, .outgoing, .keyword, .definition, .answer, .menuItem, .window, .bookmark, .brew, .soundDevice, .moveTarget, .qrCode, .place: false
        default: true
        }
    }
}
