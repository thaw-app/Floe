//
//  Model+Search.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension LauncherModel {
    /// What is typed changed: the search waits for the typing to rest.
    func queryChanged() {
        refusal.clear()
        Translate.forgetSelection(unless: query)
        typing.changed { [weak self] in self?.refresh() }
    }

    /// An untouched selection follows the new pinned answer, the dictionary's or the calculator's; an explicitly selected row stays selected.
    func showLateAnswers() {
        // A first row the user moved to with the arrows was picked as surely as any other.
        let followsFirst = selection == 0 && !typing.isBrowsing
        rootAnswer?.update { [lateAnswers] context in
            lateAnswers.forEach { $0.answer(into: &context) }
        }
        showSourceRows()
        if followsFirst {
            selection = 0
        }
    }

    func tellTheSelectedRow() {
        rowSelection.select(results.indices.contains(selection) ? results[selection].id : nil)
    }

    func selectionMoved() {
        tellTheSelectedRow()
        // A picked row stays where it is, the first one too once the arrows moved: a late ranking of the completions
        // waits for the next key. A new query clears both before it resets the selection.
        pathListing.holdsOrder = typing.isBrowsing || selection != 0
    }

    /// Move the query into the view's own field. Once it is empty, Backspace removes the alias
    /// by returning to the empty launcher search. Text an input method is composing stays in its field until it ends.
    func openSearchAlias(in context: SearchContext) -> Bool {
        guard isPanelShown, onScreen.isRootSearch, heldWhileComposing == nil else { return false }
        if let (script, text) = context.scriptArgumentAlias() {
            clearRootSearch()
            typing.flush()
            features.scripts.promptForArguments(of: script, provided: ScriptRunner.splitArguments(text))
            return true
        }
        let notes = context.text(afterAliasOf: .noteDesk)
        guard let text = notes ?? context.text(afterAliasOf: .screenshotSearch),
              !context.isTypingQuicklinkOrScript else { return false }

        clearRootSearch()
        // End the previous scope now, even when the empty query is waiting for the next typing window.
        typing.flush()
        if notes != nil {
            openNoteDesk()
            noteDesk?.host.openedByAlias = true
            noteDesk?.query = text
        } else {
            openScreenshotSearch()
            screenshotSearch?.host.openedByAlias = true
            screenshotSearch?.query = text
        }
        return true
    }

    /// Everything the search providers may know, read once per search.
    func searchContext() -> SearchContext {
        var context = SearchContext(query: query)
        lateAnswers.forEach { $0.answer(into: &context) }
        context.definitionKeyword = WordDefinition.keyword(from: settings.definitionKeyword)
        context.favorites = settings.favorites
        context.hidden = Set(settings.hiddenResults.keys)
        context.emojiSkinTone = settings.emojiSkinTone
        context.shell = settings.shell
        context.searchSources = settings.searchSources
        context.checkpoints = features.checkpoints.checkpoints
        context.reminderLists = context.trimmed.lowercased().hasPrefix(ReminderDraft.keyword + " ") ? features.reminders.environment.lists() : []
        context.timers = features.timers.running.all
        context.awakeEnd = features.system.awake.end
        context.focusShortcut = settings.focusShortcut
        context.aliases = settings.aliases
        context.notesApp = settings.notesApp
        // Only a typed path's completions were counted there, and they are read from the defaults: once per search.
        let pathUses = PathCompletion.isPathShaped(query) ? usage.pathUses : [:]
        context.frecency = { [usage] in usage.frecency(of: $0, pathUses: pathUses) }
        context.picks = usage.picks(for: query)
        context.showsHiddenFiles = showsHiddenFiles
        context.pathSort = settings.pathSort
        context.appUses = appUse.uses
        context.commands = commands
        context.scripts = catalog.searchedScripts
        context.apps = catalog.apps
        let menuBarApp = MenuBarApp.resolved(chosen: settings.menuBarApp)
        context.thawActions = menuBarApp == .thaw ? Thaw.actions() : []
        context.punktoActions = menuBarApp == .punkto ? Punkto.actions() : []
        context.preferredApps = resolvedApps.apps
        context.clipboardDestination = clipboardDestination
        context.disabledBuiltIns = settings.disabledBuiltIns
        context.settingsPanes = catalog.settingsPanes
        context.sshHosts = catalog.sshHosts
        context.shortcuts = features.shortcuts.forSearch
        context.snippets = SnippetStore.shared.snippets
        context.quicklinks = QuicklinkStore.shared.links
        context.fallbacks = settings.fallbacks
        context.menuBarItemNames = settings.menuBarItemNames
        context.canAskAI = !query.isEmpty && canAskAI()
        return context
    }
}
