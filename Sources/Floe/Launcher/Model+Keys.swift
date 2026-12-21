//
//  Model+Keys.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The panel's keys, for whichever view is on screen.
extension LauncherModel {
    /// Return, Tab, the keys that move the selection or pick a row, and anything held with Command or Control.
    static func actsOnResults(_ keyCode: UInt16, flags: NSEvent.ModifierFlags, keys: PanelKeyMap) -> Bool {
        LauncherPanelState.isRowKey(keyCode, flags: flags, keys: keys) || [48, 76].contains(keyCode) || !flags.isDisjoint(with: [.command, .control])
    }

    /// A key that acts on the results acts on those of the text as typed. A typed letter waits with the rest.
    private func settleTyping(before keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        if Self.actsOnResults(keyCode, flags: flags, keys: settings.panelKeyMap) {
            typing.flush()
        }
    }

    /// Returns true when the key was consumed. The view on screen gets the key, and each mode's own keys are its model's.
    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        settleTyping(before: event.keyCode, flags: flags)
        pointerRest.rest()
        let screen = onScreen
        if openSettings(event, flags, over: screen) || quickPickInAList(event, flags, on: screen) {
            return true
        }
        switch screen {
        case .setup:
            return handleSetupKey(event)
        case let .command(session):
            return handleCommandKey(event, flags, session)
        case .rootSearch:
            return handleRootKey(event, flags)
        default:
            return handleViewKey(event, flags, on: screen)
        }
    }

    /// The keys of one of Floe's views, which its model handles.
    private func handleViewKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, on screen: OnScreen) -> Bool {
        switch screen {
        case .menuBarSearch: menuBarSearch.handleKey(event, flags)
        case let .menuItemSearch(search): search.handleKey(event, flags)
        case .clipboardHistory:
            clipboardHistory.handleKey(event, flags, textInput: (event.window ?? NSApp?.keyWindow)?.firstResponder as? NSTextInputClient)
        case .fileSearch: fileSearch.handleKey(event, flags)
        case let .screenshotSearch(search): search.handleKey(event, flags)
        case let .noteDesk(desk): desk.handleKey(event, flags)
        case let .askAI(asking): asking.handleKey(event, flags)
        case .setup, .command, .rootSearch: false
        }
    }

    /// A quick pick in one of Floe's lists. The root search asks its selected row first, so it picks in handleRootKey.
    private func quickPickInAList(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, on screen: OnScreen) -> Bool {
        !screen.isRootSearch && handleQuickPick(ActionKeys.pressed(event.keyCode, flags), on: screen)
    }

    /// Command-Comma opens Settings from any view but a setup form, which keeps every key while it is on screen.
    private func openSettings(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, over screen: OnScreen) -> Bool {
        if case .setup = screen {
            return false
        }
        guard event.keyCode == 43, flags == .command else { return false }
        panelHost.hidePanel()
        panelHost.openSettings(nil)
        return true
    }

    /// An extension's view: its alert first, then its error screen or the view itself.
    private func handleCommandKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, _ session: ExtensionSession) -> Bool {
        if session.alert != nil {
            return handleAlertKey(event, session)
        }
        return session.failure == nil ? handleSessionKey(event, flags, session) : handleFailureKey(event, flags, session)
    }

    /// A setup form: Return submits it and Escape cancels; every other key is a field's.
    private func handleSetupKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: cancelSetup()
        case 36, 76: submitSetup()
        default: return false
        }
        return true
    }

    /// Return goes ahead and Escape does not; any other key is held back, so nothing changes behind the question.
    /// A form's other keys are its field's, and every key is the recorder's while it records a hotkey.
    func answer(_ question: PanelQuestion, with event: NSEvent) -> Bool {
        if question.form != nil, settings.isRecordingHotkey || ![36, 76, 53].contains(event.keyCode) {
            return false
        }
        switch event.keyCode {
        case 36, 76: answer(question, yes: true)
        case 53: answer(question, yes: false)
        default: break
        }
        return true
    }

    func answer(_ question: PanelQuestion, yes: Bool) {
        self.question = nil
        if yes {
            question.goAhead()
        }
        if question.form != nil {
            // The form's field had the keys: they go back to the search.
            settings.isRecordingHotkey = false
            focusToken += 1
        }
    }

    /// Shows a question over whatever the panel shows, bringing the panel up for a command run by its hotkey.
    /// Asked from an app's hotkey, such as Force Quit, it is answered after the hotkey is done: going ahead then
    /// leaves the panel as the hotkey would, so a held command is not ended by the answer.
    func ask(_ question: PanelQuestion) {
        var asked = question
        if isRunningAppHotkey {
            asked = PanelQuestion(title: question.title, detail: question.detail, button: question.button) { [weak self] in
                let running = self?.isRunningAppHotkey ?? false
                self?.isRunningAppHotkey = true
                defer { self?.isRunningAppHotkey = running }
                question.goAhead()
            }
        }
        self.question = asked
        panelHost.showPanel()
    }

    private func handleAlertKey(_ event: NSEvent, _ session: ExtensionSession) -> Bool {
        switch event.keyCode {
        case 36, 76: session.resolveAlert(true)
        case 53: session.resolveAlert(false)
        default: return false
        }
        return true
    }

    /// The error screen of a command that failed.
    private func handleFailureKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, _ session: ExtensionSession) -> Bool {
        switch event.keyCode {
        case 36: runner.retry()
        case 53: runner.end(session)
        case 8 where flags == [.command, .shift]: runner.copyFailure()
        default: return false
        }
        return true
    }

    /// The root search, when nothing else has the panel.
    private func handleRootKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags) -> Bool {
        // With Option the key is a row's own, as the one that moves a favorite up, also on the top row.
        if event.keyCode == 126, !flags.contains(.option), recallOlderQuery() {
            return true
        }
        // The selected row's keys come first: its owner's, its actions', and Tab and Space.
        if handleRowKey(event, flags) {
            return true
        }
        if handleQuickPick(ActionKeys.pressed(event.keyCode, flags), on: .rootSearch) {
            return true
        }
        if let delta = settings.panelKeyMap.navigationDelta(for: event) {
            // Command with an arrow goes a section at a time.
            moveSelection(by: delta, aSection: flags == .command && [125, 126].contains(event.keyCode))
            return true
        }
        switch event.keyCode {
        case 36: activateSelection(flags)
        case 53: if query.isEmpty {
                panelHost.hidePanel()
            } else {
                query = ""
            }
        case 40 where flags == .command:
            panelHost.showActions()
        default: return handlePathKey(event, flags)
        }
        return true
    }

    /// The keys of a typed path: Command-Shift-Period for hidden files, as in Finder, and Command-Shift-S for the next order.
    private func handlePathKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags) -> Bool {
        guard flags == [.command, .shift], PathCompletion.isPathShaped(query) else { return false }
        switch event.keyCode {
        case 47: toggleHiddenFiles()
        case 1: sortPathNext()
        default: return false
        }
        return true
    }

    private func moveSelection(by delta: Int, aSection: Bool) {
        // Browsing is known before the selection moves, so a first row kept with Up holds its place too.
        typing.browsed()
        let before = selection
        selection = aSection ? results.sectionJump(from: selection, down: delta > 0) : max(0, min(selection + delta, results.count - 1))
        if selection != before, results.indices.contains(selection) {
            Spoken.row(results[selection].item.title, results[selection].item.rowLabel)
        }
    }

    private func toggleHiddenFiles() {
        showsHiddenFiles.toggle()
        panelHost.showHUD(showsHiddenFiles
            ? String(localized: "Showing hidden files", bundle: .floe, comment: "Shown briefly after a key made a typed path list hidden files too.")
            : String(localized: "Hiding hidden files", bundle: .floe, comment: "Shown briefly after a key made a typed path leave hidden files out again."))
        refresh()
    }

    private func sortPathNext() {
        settings.pathSort = settings.pathSort.next
        panelHost.showHUD(settings.pathSort.said)
        refresh()
    }

    /// Return on the selected result. With Command an emoji is copied, not pasted, and a shell command opens in a terminal.
    private func activateSelection(_ flags: NSEvent.ModifierFlags) {
        guard results.indices.contains(selection) else {
            refusal.refuse()
            Spoken.change(activeScope?.scope.emptyTitle ?? String(localized: "Nothing matches", bundle: .floe), urgent: true)
            return
        }
        activate(results[selection].item, flags: flags)
    }

    /// The keys of an extension's view, for whichever of its states is on screen. Internal, so the
    /// tests of routing can hand it events the way the key monitor does.
    func handleSessionKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, _ session: ExtensionSession) -> Bool {
        // In a form, arrows and Return belong to the fields; ⌘↵ submits.
        if let formKey = handleFormKey(event, flags, session) {
            return formKey
        }
        if handleSessionKeyFirst(event, flags, session) {
            return true
        }
        if let delta = settings.panelKeyMap.navigationDelta(for: event, arrowsAlways: true) {
            session.moveSelection(by: delta)
            return true
        }
        switch event.keyCode {
        case 123, 124:
            return session.stepInGrid(by: event.keyCode == 123 ? -1 : 1)
        case 53:
            session.send(["type": "pop"])
        case 33 where flags == .command:
            session.send(["type": "pop"])
        case 36:
            runReturnAction(event, flags, session)
        case 40 where flags == .command:
            session.actionMenuOpen = true
        default:
            return false
        }
        return true
    }

    /// The keys that come before the selection moves: an action's own shortcut, the open Actions menu, then a quick
    /// pick when Settings lets one reach extensions.
    private func handleSessionKeyFirst(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, _ session: ExtensionSession) -> Bool {
        // A shortcut an action declared is its own, menu open or not: ⇧↵ with the Actions menu on
        // screen runs the action that declared it, and not the one the menu happens to highlight.
        if !flags.isEmpty, runDeclaredShortcut(event, flags, session) {
            return true
        }
        if session.actionMenuOpen, session.handleActionPanelKey(event, flags, keys: settings.panelKeyMap, arrowsAlways: true) {
            return true
        }
        return handleQuickPick(ActionKeys.pressed(event.keyCode, flags), in: session)
    }

    /// A form's own keys, when the view on screen is one: arrows and Return belong to the fields,
    /// and ⌘↵ submits. Nil when this is no form, or a key the fields have no claim on.
    private func handleFormKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, _ session: ExtensionSession) -> Bool? {
        guard session.view?.type == "Form", !session.actionMenuOpen else { return nil }
        switch event.keyCode {
        case 125, 126: return false
        case 36 where flags != .command: return false
        case 36:
            if let action = session.actions.first {
                session.run(action)
            }
            return true
        default: return nil
        }
    }

    /// Return in a session: the main action, the second one with ⌘, or the action that declared Return
    /// with the modifiers pressed — ⇧↵, ⌃↵ and ⌥↵ belong to it, and not to the main action.
    private func runReturnAction(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, _ session: ExtensionSession) {
        let actions = session.actions
        if let declared = flags.isEmpty ? nil : actions.first(where: { Shortcuts.matches($0.props["shortcut"], key: Shortcuts.pressed(event), flags: flags) }) {
            session.run(declared)
            return
        }
        let index = flags == .command ? 1 : 0
        if actions.indices.contains(index) {
            session.run(actions[index])
        }
    }

    /// A key with modifiers that an action declared as its own shortcut, and false when none did.
    private func runDeclaredShortcut(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, _ session: ExtensionSession) -> Bool {
        guard !flags.isEmpty, let action = session.actions.first(where: { Shortcuts.matches($0.props["shortcut"], key: Shortcuts.pressed(event), flags: flags) }) else { return false }
        session.run(action)
        return true
    }
}
