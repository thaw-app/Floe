//
//  LauncherFeatures.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The launcher's features, each handed what it asks of the launcher. This is the one place that connects them
/// to the model; a feature knows only its host.
final class LauncherFeatures {
    /// Shell commands and running processes. Tests replace parts of its environment.
    let shell: ShellRows
    let checkpoints = CheckpointRows()
    let timers = TimerRows()
    let reminders = ReminderRows()
    let events = EventRows()
    let receipts = ReceiptRows()
    let contacts = ContactRows()
    let focus = FocusRows()
    let music = MusicRemote()
    let emoji = EmojiRows()
    let windows = WindowRows()
    let menuItems = MenuItemRows()
    let brew = BrewRows()
    let sound = SoundRows()
    let moves = MoveRows()
    let places = PlaceRows()
    let qrCodes = QRCodeRows()
    let shortcuts = ShortcutRows()
    let scripts = ScriptRows()
    let system = SystemRows()
    let screenshots: ScreenshotFeature
    let sequentialPaste = SequentialPaste()
    let notes: NoteRows
    let found = FoundRows()
    /// The rows that complete a typed path, and the one that asks for a protected folder.
    let paths = PathRows()
    /// What Return, the Actions menu and keys do on apps, files, folders and links, as the user chose.
    let actions = AlternativeActions()

    /// The features that own rows, asked in turn what a row's Return, actions and keys do.
    let rowOwners: [any RowOwner]

    init(model: LauncherModel) {
        shell = ShellRows(settings: model.settings)
        notes = NoteRows(settings: model.settings)
        screenshots = ScreenshotFeature(settings: model.settings)
        rowOwners = [shell, checkpoints, timers, reminders, events, receipts, contacts, focus, emoji, windows, menuItems, brew, sound, moves, places, qrCodes, shortcuts, scripts, system, notes, found, paths]
        let links = Links(model: model)
        connectShell(links)
        connectKept(links)
        connectReaching(links)
        connectKeywords(links)
        connectSearched(links)
        connectScripts(links)
        connectClipboard(links)
        connectActions(links)
    }

    /// What most features ask of the launcher, each reaching the model without keeping it.
    private struct Links {
        weak var model: LauncherModel?

        var showHUD: (String) -> Void {
            { [weak model] in model?.panelHost.showHUD($0) }
        }

        var hidePanel: () -> Void {
            { [weak model] in model?.panelHost.hidePanel() }
        }

        var leave: () -> Void {
            { [weak model] in model?.leave() }
        }

        var record: (Receipt) -> Void {
            { [weak model] in model?.record($0) }
        }

        var reach: (URL?) -> Void {
            { [weak model] in model?.reach($0) }
        }

        var openLink: (URL) -> Void {
            { [weak model] in model?.openLink($0) }
        }

        /// Everything a row feature asks of the launcher, in one value.
        var row: RowHost {
            RowHost(showHUD: showHUD, hidePanel: hidePanel, leave: leave, reach: reach, record: record) { [weak model] in
                // A refresh leaves a scope with the same query alone, so the scope is let go first.
                model?.activeScope = nil
                model?.refresh()
            }
        }
    }

    private func connectShell(_ links: Links) {
        weak let model = links.model
        shell.host = ShellRows.Host(
            hidePanel: links.hidePanel,
            showHUD: links.showHUD,
            leave: {
                // Before the panel goes back to the root, which empties the search.
                model?.rememberQuery()
                model?.leave()
            },
            record: links.record,
            setQuery: {
                model?.query = $0
                model?.focusToken += 1
            },
            refresh: { model?.rereadScope() },
            scriptsChanged: { model?.catalog.reloadScripts() }
        )
    }

    /// The features that keep something: checkpoints, timers, reminders, events and the receipts of all of them.
    private func connectKept(_ links: Links) {
        weak let model = links.model
        checkpoints.host = CheckpointRows.Host(
            hidePanel: links.hidePanel,
            showHUD: links.showHUD,
            leave: links.leave,
            record: links.record,
            showOutput: { [shell] in shell.environment.showOutput($0, $1) },
            openLink: links.openLink,
            chosenEditor: {
                guard let model else { return nil }
                // Only an editor the user chose: the role's stand-in is the app text files open in anyway.
                return PreferredApps.chosenApp(model.settings.appChoice(for: .editor), installed: model.resolvedApps.lookup)
            }
        )
        timers.host = links.row
        reminders.host = links.row
        events.host = links.row
        events.openLink = links.openLink
        receipts.host = ReceiptRows.Host(
            hidePanel: links.hidePanel,
            showHUD: links.showHUD,
            refresh: { model?.refresh() },
            showOutput: { [shell] in shell.environment.showOutput($0, $1) },
            runCommand: { [shell] in shell.runShellCommand($0, terminal: nil) },
            commandsChanged: { model?.catalog.reloadCommands() },
            keepsReceipts: { model?.settings.keepsReceipts ?? false },
            deleter: { [events, checkpoints, timers, reminders] kind in
                switch kind {
                case .event: events.environment.delete
                case .checkpoint: checkpoints.deleteCheckpoint
                case .timer: timers.stopTimer
                case .reminder: reminders.environment.delete
                case .command, .trash, .process, .extensionRemoved, .note, .noteLine, .fileEdit, .fileMove, .upkeep: nil
                }
            }
        )
    }

    /// The features that reach someone or something outside: contacts, Focus, music and emoji.
    private func connectReaching(_ links: Links) {
        weak let model = links.model
        contacts.host = links.row
        focus.host = links.row
        focus.runShortcut = { name, input, say in
            model?.features.shortcuts.library.run(named: name, input: input, showHUD: say)
        }
        music.say = links.showHUD
        emoji.host = links.row
        emoji.recordUse = { model?.usage.recordUse(of: $0) }
    }

    /// The rows a keyword finds outside the catalog: windows, menu commands, Homebrew packages, sound devices, places and QR codes.
    private func connectKeywords(_ links: Links) {
        weak let model = links.model
        let host = links.row
        windows.host = host
        menuItems.host = host
        menuItems.openSearch = { model?.openMenuItemSearch() }
        brew.host = host
        brew.runInTerminal = { [shell] command in
            let terminal = model?.resolvedApps.apps.app(for: .terminal)
            shell.runShellCommand(command, terminal: terminal, inTerminal: true)
        }
        sound.host = host
        moves.host = host
        moves.search = { model?.search(for: $0) }
        moves.remembers = { model?.settings.remembersSearches ?? false }
        places.host = host
        qrCodes.host = host
    }

    /// The rows of what the search holds besides: shortcuts, scripts, system commands, notes and what it worked out.
    private func connectSearched(_ links: Links) {
        weak let model = links.model
        let host = links.row
        shortcuts.host = host
        shortcuts.isOn = { model?.settings.searchSources.contains(SearchSourceInfo.shortcuts.id) ?? false }
        shortcuts.listChanged = {
            // Nothing to redraw without a query: the shortcuts are only searched for.
            guard let model, !model.query.isEmpty else { return }
            model.refresh()
        }
        system.host = host
        system.awake.observe { model?.awakeChanged() }
        system.controlMusic = { [music] in _ = music.controlMusic($0) }
        screenshots.host = model?.modeHost { /* The panel is not shown. */ } ?? ModeHost()
        system.pasteLatestScreenshot = { [screenshots] in screenshots.pasteLatest() }
        system.translateSelection = { Task { await model?.translateSelection() } }
        notes.host = host
        notes.openFloatingNote = { model?.openFloatingNote() }
        found.host = host
        found.showOutput = { [shell] in shell.environment.showOutput($0, $1) }
        found.typeQuery = {
            model?.query = $0
            model?.focusToken += 1
        }
        found.openInProfile = { model?.open($0, in: $1) ?? false }
        found.remember = { expression, result in
            guard let model else { return }
            CalculatorHistory.shared.add(expression, result: result, remembering: model.settings.remembersSearches)
        }
        found.forget = { past in
            if let past {
                CalculatorHistory.shared.remove(past.id)
            } else {
                CalculatorHistory.shared.forget()
            }
        }
        paths.query = {
            guard let model, model.activeScope == nil else { return "" }
            return model.pathListing.pathQuery(model.query.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        paths.complete = found.typeQuery
        // Which folders and files were reached by typing is search history, kept only while searches are remembered.
        paths.recordUse = { id in
            guard let model, model.settings.remembersSearches else { return }
            model.usage.recordPathUse(of: id)
        }
        paths.relist = {
            model?.pathListing.forget()
            model?.refresh()
        }
    }

    /// Script commands and their argument form.
    private func connectScripts(_ links: Links) {
        weak let model = links.model
        scripts.host = links.row
        scripts.typed = { model?.query ?? "" }
        scripts.recordUse = { model?.usage.recordUse(of: $0) }
        scripts.beginSetup = { model?.beginSetup($0) }
    }

    /// Paste Sequentially, which walks the clipboard history.
    private func connectClipboard(_ links: Links) {
        weak let model = links.model
        sequentialPaste.environment.keepsHistory = { model?.settings.recordsClipboardHistory ?? false }
        sequentialPaste.environment.entries = { await model?.clipboard.latestEntries() ?? [] }
        sequentialPaste.environment.write = { model?.clipboard.writeInPlace($0) ?? false }
        sequentialPaste.environment.showHUD = links.showHUD
        system.pasteSequentially = { [sequentialPaste] in sequentialPaste.run() }
    }

    /// The user's choices of actions, which stand in front of what Floe does on a result.
    private func connectActions(_ links: Links) {
        weak let model = links.model
        actions.host = AlternativeActions.Host(
            choices: { model?.settings.actionChoices ?? [:] },
            floeActions: { model?.floeActions(for: $0) ?? [] },
            floeTitle: { model?.floeActionTitle(for: $0) ?? "" },
            openAsFloeDoes: { model?.openAsFloeDoes($0) },
            used: { [paths] item in
                paths.opened(item)
                guard !item.isScopeResult else { return }
                model?.usage.recordUse(of: item.id)
                if model?.hidesSearchQuery(opening: item) != true {
                    model?.rememberQuery(opening: item.id)
                }
            },
            // Hide is on offer only while an app runs and is in sight, and Quit, Restart and Force Quit while it runs.
            // The Favorites row is named after what it will do, and an Open in row after the app chosen for its role.
            // A script chosen for Return can be renamed, or stop acting on the kind, while the result stays selected.
            offerState: { item in
                var state = Hasher()
                state.combine(model?.isFavorite(item) == true)
                if case let .app(app) = item, let running = AppActions.running(app) {
                    state.combine(running.isHidden ? 2 : 1)
                }
                state.combine(model?.resolvedApps.apps)
                state.combine(model?.catalog.scriptsChanges)
                return state.finalize()
            },
            hotkeys: { model?.settings.floeHotkeys ?? [] },
            scripts: { model?.catalog.actionScripts ?? [] },
            // What the disk says about the result is read when the script runs, not each time the menu is built, and
            // off the main actor. The query is the search on screen: File Search has a field of its own. An app's
            // hotkey has none, whatever the closed panel still holds.
            runScript: { [scripts] script, subject, fromHotkey in
                let query = fromHotkey ? "" : model.map { $0.isSearchingFiles ? $0.fileSearch.query : $0.query } ?? ""
                scripts.run(script) { try await SubjectFacts.environment(of: subject, query: query, actingOn: script.subjects) }
            }
        )
    }
}
