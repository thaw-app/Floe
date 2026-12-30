//
//  SystemRows.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// What acts on the Mac itself: system commands, panes of System Settings, Thaw's and Punkto's actions and SSH hosts.
final class SystemRows {
    var host = RowHost()
    /// Plays, pauses or skips the music, for the commands that control it.
    var controlMusic: (MusicCommand) -> Void = { _ in
        // Set by LauncherFeatures.
    }

    /// Pastes the newest screenshot into the app in front, which needs the folders the user added.
    var pasteLatestScreenshot: () -> Void = {
        // Set by LauncherFeatures.
    }

    /// Pastes the next copy of the clipboard history into the app in front.
    var pasteSequentially: () -> Void = {
        // Set by LauncherFeatures.
    }

    /// Shows the launcher with the translation of the text selected in the app in front.
    var translateSelection: () -> Void = {
        // Set by LauncherFeatures.
    }

    /// Goes back to the sound output used before this one, and answers with the line for the HUD.
    var switchOutput: () -> String = {
        // Set at launch.
        ""
    }

    /// Keeps the Mac awake for as long as Floe runs, whether or not the launcher is on screen.
    let awake = KeepAwake()

    /// How the text under the pointer is read and copied. Tests replace it, so they read no app.
    var pointerText = PointerText.Environment.live

    /// How a host's connection is opened. Tests replace it, so they open nothing.
    var sshConnector = SSHConnector.system
    /// How a Punkto row asks Punkto. Tests replace it, so no link reaches the Punkto on the Mac they run on.
    var performPunkto: (PunktoAction) -> Punkto.Outcome = { Punkto.perform($0) }

    /// Risky commands ask first, in the panel; the panel goes away before anything runs.
    func run(_ command: SystemCommand) {
        guard let question = command.confirmation else { return perform(command) }
        Confirm.destructiveInPanel(command.title, detail: question, button: command.title) { [weak self] in self?.perform(command) }
    }

    /// Says why when Punkto did not take the link; a link it took needs no word.
    private func askPunkto(_ action: PunktoAction) {
        switch performPunkto(action) {
        case .opened: break
        case .notInstalled: host.showHUD(String(localized: "Punkto isn't installed", bundle: .floe))
        case .notOpened: host.showHUD(String(localized: "Punkto didn't open", bundle: .floe, comment: "Punkto is the name of an app."))
        }
    }

    private func perform(_ command: SystemCommand) {
        host.leave()
        if let flip = command.flip {
            let host = host
            Task { host.showHUD(await flip()) }
            return
        }
        if let control = command.music {
            controlMusic(control)
            return
        }
        if command == .pasteLatestScreenshot {
            pasteLatestScreenshot()
            return
        }
        if command == .pasteSequentially {
            pasteSequentially()
            return
        }
        if command == .previousSoundOutput {
            host.showHUD(switchOutput())
            return
        }
        if command == .toggleKeepAwake {
            host.showHUD(awake.flip())
            return
        }
        if command == .translateSelection {
            translateSelection()
            return
        }
        if command == .copyPointerText {
            PointerText.run(in: pointerText) { [weak self] in self?.host.showHUD($0) }
            return
        }
        command.perform { [weak self] in self?.host.showHUD($0) }
    }
}

extension SystemRows: RowOwner {
    func returnTitle(for item: RootItem) -> String? {
        switch item {
        case .sshHost: String(localized: "Connect", bundle: .floe, comment: "A verb on a button: open an SSH connection to the host.")
        case .awake(.start): AwakeEnd.action
        case .awake(.stop): AwakeRow.stopTitle
        default: nil
        }
    }

    func open(_ item: RootItem, flags _: NSEvent.ModifierFlags) -> Bool {
        switch item {
        case let .system(command):
            run(command)
        case let .awake(.start(end)):
            host.leave()
            host.showHUD(awake.start(until: end))
        case .awake(.stop):
            host.leave()
            host.showHUD(awake.turnOff())
        case let .settingsPane(pane):
            host.leave()
            if let url = pane.url {
                NSWorkspace.shared.openWithoutWaiting(url)
            }
        case let .thaw(action):
            host.leave()
            if !Thaw.perform(action) {
                host.showHUD(String(localized: "Thaw isn't installed", bundle: .floe))
            }
        case let .punkto(action):
            host.leave()
            askPunkto(action)
        case let .sshHost(sshHost, terminal):
            host.leave()
            SSHConnection.connect(to: sshHost, terminal: terminal, using: sshConnector) { [weak self] in self?.host.showHUD($0) }
        default:
            return false
        }
        return true
    }

    func actions(for item: RootItem) -> [ItemAction?]? {
        guard case let .sshHost(sshHost, _) = item else { return nil }
        return SSHHostActions.actions(for: sshHost, host: ActionHost(showHUD: host.showHUD, dismiss: host.leave))
    }
}
