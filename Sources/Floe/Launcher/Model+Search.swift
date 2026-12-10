//
//  Model+Search.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension LauncherModel {
    /// An untouched selection follows the new pinned answer, the dictionary's or the calculator's; an explicitly selected row stays selected.
    func showLateAnswers() {
        let followsFirst = selection == 0
        rootAnswer?.update { [lateAnswers] context in
            lateAnswers.forEach { $0.answer(into: &context) }
        }
        showSourceRows()
        if followsFirst {
            selection = 0
        }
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
        context.focusShortcut = settings.focusShortcut
        context.aliases = settings.aliases
        context.notesApp = settings.notesApp
        context.frecency = { [usage] in usage.frecency(of: $0) }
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
