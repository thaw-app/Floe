//
//  ExtensionRunner.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ApplicationServices
import Combine

/// Raycast's PopToRootType: default follows the setting, immediate ends the command, suspended keeps it until the launcher shows.
enum PopToRoot: String {
    case followsSetting = "default", immediate, suspended
}

/// The extension command the panel runs: starting it, what it asks the app to do, running it again and ending it.
/// It is handed what it needs from the panel as a Host, and knows nothing of the launcher.
final class ExtensionRunner: ObservableObject {
    /// What the panel does for a command.
    struct Host {
        var showPanel: () -> Void = { /* set by the launcher's model */ }
        var hidePanel: () -> Void = { /* set by the launcher's model */ }
        /// What the hide that follows does with the open command, as closeMainWindow asked.
        var popToRootOnHide: (PopToRoot) -> Void = { _ in
            // Set by the launcher's model.
        }

        var showHUD: (String) -> Void = { _ in
            // Set by the launcher's model.
        }

        /// The search field takes the keys again: the command's view is gone.
        var refocus: () -> Void = { /* set by the launcher's model */ }
        /// The command on screen ended, by itself or replaced.
        var commandEnded: () -> Void = { /* set by the launcher's model */ }
        /// Whether the panel is on screen, so a toast is drawn in the command's footer rather than said as a HUD.
        var isPanelShown: () -> Bool = { false }
        /// Asks for what a command needs before it can run: its required preferences, or its arguments.
        var beginSetup: (SetupRequest) -> Void = { _ in
            // Set by the launcher's model.
        }

        /// Running a menu-bar command is choosing whether it has a status item.
        var toggleMenuBar: (ExtensionCommand) -> Void = { _ in
            // Set by the launcher's model.
        }

        /// Opens a link or a file, in a named app when there is one.
        var open: (_ target: String, _ application: String?) -> Void = { _, _ in
            // Set by the launcher's model.
        }

        /// Opens the command's settings, or asks for the one preference a sign-in needs.
        var showPreferences: ([String: Any], ExtensionSession) -> Void = { _, _ in
            // Set by the launcher's model.
        }

        /// The extension's manifest changed on disk.
        var manifestChanged: () -> Void = { /* set by the launcher's model */ }
        /// Floe's clipboard history, newest first, which the command reads older copies from.
        var clipboardHistory: @MainActor @Sendable () -> [ClipboardEntry] = { [] }
    }

    @Published private(set) var session: ExtensionSession?
    var host = Host()
    /// Where copies go; tests pass a pasteboard of their own.
    var pasteboard = NSPasteboard.general
    /// Whether Floe may press keys in other apps, and the pressing of Command-V, once Floe is out of the way, followed
    /// by as many Left arrows as given. Tests replace both, so no key reaches the Mac they run on.
    var canPressKeys: () -> Bool = { KeySimulation.canPress }
    var pressPaste: (Int) -> Void = { KeySimulation.pasteWhenClear(movingLeft: $0) }

    /// The last toast said as a HUD, so the same one is not said twice.
    private var toastLine: (session: ObjectIdentifier, id: Int, line: String)?
    /// The toast last told to VoiceOver from a footer, kept apart so it holds back no HUD.
    private var spokenToast: (session: ObjectIdentifier, id: Int, line: String)?
    /// Watches the open command's extension while it is one being developed (see HotReload.swift).
    private var sourceWatcher: DirectoryWatcher?
    /// Starts a session's host. A test leaves it unstarted and plays the host's part.
    var startsHost: (ExtensionSession) -> Void = { $0.start() }
    /// The command started again after a save, until it shows something or fails: the one on screen stays meanwhile.
    private var reloading: (session: ExtensionSession, outcome: AnyCancellable)?
    /// No-view commands that left the panel and run on until they exit, crash or reach the limit.
    private(set) var unattended: [ExtensionSession] = []
    /// How long a no-view command may run on after leaving the panel. Tests shorten it.
    var unattendedLimit = ExtensionSession.unattendedLimit

    /// A command that first has to ask for preferences or arguments starts without `launchCommand`'s context.
    /// `fallbackText` is what was typed, when the command was chosen as a fallback.
    func run(_ command: ExtensionCommand, arguments: [String: Any]? = nil, context: [String: Any]? = nil, fallbackText: String? = nil) {
        let missing = PreferenceStore.missingRequired(for: command)
        if command.mode == "menu-bar", missing.isEmpty {
            host.toggleMenuBar(command)
            return
        }
        endOpenCommand()
        if !missing.isEmpty {
            // The arguments wait in the form: once the preferences are saved, the command runs with them.
            host.beginSetup(SetupRequest(command: command, kind: .preferences, fields: command.preferences, arguments: arguments))
        } else if !command.arguments.isEmpty, arguments == nil || !PreferenceResolver.missingRequired(command.arguments, values: arguments ?? [:]).isEmpty {
            // A link may fill in only some of them: the form starts on those and asks for the rest.
            host.beginSetup(SetupRequest(command: command, kind: .arguments, fields: command.arguments, arguments: arguments))
        } else {
            if command.mode == "view" {
                host.showPanel()
            }
            launch(command, arguments: arguments ?? [:], context: context, fallbackText: fallbackText)
        }
    }

    /// Runs the open command again, with the same arguments.
    func retry() {
        guard let session else { return }
        let command = session.command
        let arguments = session.arguments
        let context = session.launchContext
        let fallbackText = session.fallbackText
        end(session)
        run(command, arguments: arguments, context: context, fallbackText: fallbackText)
    }

    func copyFailure() {
        guard let session, let failure = session.failure else { return }
        PasteboardContent.write(text: "\(session.command.extensionTitle) › \(session.command.title)\n\(failure.message)\n\n\(failure.details)", html: nil, file: nil, to: pasteboard)
        host.showHUD(String(localized: "Copied error details", bundle: .floe))
    }

    func end(_ session: ExtensionSession) {
        // Trailing messages (a HUD after closeMainWindow, say) still need to be read.
        session.stop(after: 0.5)
        unattended.removeAll { $0 === session }
        release(session)
    }

    /// The panel lets go of its command: the search takes the keys again.
    fileprivate func release(_ session: ExtensionSession) {
        guard self.session === session else { return }
        self.session = nil
        sourceWatcher = nil
        reloading?.session.stop()
        reloading = nil
        host.refocus()
        host.commandEnded()
    }

    /// Ends the open command, if there is one. A no-view command is left to finish.
    func endOpenCommand() {
        guard let session else { return }
        if session.command.mode == "no-view" {
            detach(session)
        } else {
            end(session)
        }
    }

    private func launch(_ command: ExtensionCommand, arguments: [String: Any], context: [String: Any]? = nil, fallbackText: String? = nil) {
        Log.extensions.info("Running \(command.extensionName)/\(command.name) (\(command.mode))")
        let session = makeSession(command, arguments: arguments, context: context, fallbackText: fallbackText)
        self.session = session
        startsHost(session)
        watchSources(of: session)
    }

    private func makeSession(_ command: ExtensionCommand, arguments: [String: Any], context: [String: Any]?, fallbackText: String?) -> ExtensionSession {
        let session = ExtensionSession(command: command, arguments: arguments, launchContext: context, fallbackText: fallbackText)
        session.onMessage = { [weak self, weak session] message in
            guard let self, let session else { return }
            handle(message, from: session)
        }
        session.answer = Self.answer(withHistory: host.clipboardHistory)
        return session
    }

    private func watchSources(of session: ExtensionSession) {
        sourceWatcher = HotReload.watcher(for: session.command) { [weak self, weak session] paths in
            guard let self, let session else { return }
            reload(session, changed: paths)
        }
    }

    /// A file of the open command's extension was saved: the command starts again beside the one on screen,
    /// and takes its place once it shows something. A change that fails to build or load leaves the last
    /// working view up, with a toast that says why. A panel hidden while its command waits stays hidden.
    func reload(_ watched: ExtensionSession, changed paths: [String]) {
        guard session === watched else { return }
        if HotReload.changesManifest(paths) {
            host.manifestChanged()
        }
        reloading?.session.stop()
        let next = makeSession(watched.command, arguments: watched.arguments, context: watched.launchContext, fallbackText: watched.fallbackText)
        let shows = next.$root.compactMap(\.self).map { _ in nil as SessionFailure? }
        let fails = next.$failure.compactMap(\.self).map { $0 as SessionFailure? }
        let outcome = shows.merge(with: fails).first().sink { [weak self, weak next] failure in
            guard let self, let next else { return }
            settleReload(next, failing: failure)
        }
        reloading = (next, outcome)
        startsHost(next)
    }

    private func settleReload(_ next: ExtensionSession, failing failure: SessionFailure?) {
        guard reloading?.session === next else { return }
        reloading = nil
        guard let current = session else { return next.stop() }
        // A view that failed itself gives way to the newer failure, which is the one worth reading.
        if let failure, current.failure == nil {
            next.stop()
            current.toast = ToastState(id: 0, style: "failure", title: String(localized: "The change didn't load", bundle: .floe), message: failure.message)
            return
        }
        current.stop(after: 0.5)
        session = next
        watchSources(of: next)
    }

    /// The app's answers, with `Clipboard.read`'s older copies taken from Floe's history.
    static func answer(withHistory history: @escaping @MainActor @Sendable () -> [ClipboardEntry])
        -> @concurrent @Sendable (HostRequest, @Sendable (String) async -> Void) async throws -> Any
    {
        { request, emit in
            guard case let .clipboardRead(offset) = request, offset > 0 else {
                return try await HostRequest.answer(request, emit: emit)
            }
            return await MainActor.run { PasteboardContent.copy(offset: offset, in: history(), directory: ClipboardHistoryStore.directory) }
        }
    }

    // MARK: What a command asks for

    func handle(_ message: [String: Any], from session: ExtensionSession) {
        if handledOffScreen(message, from: session) {
            return
        }
        switch message["type"] as? String {
        case "exit", "popToRoot":
            leave(session, poppingToRoot: message["type"] as? String == "popToRoot")
        case "crashed" where session.command.mode != "view":
            end(session)
            host.showHUD(String(localized: "\(session.command.title) failed", bundle: .floe, comment: "The placeholder is the name of a command."))
        case "close":
            close(message)
        case "hud":
            host.showHUD(message["title"] as? String ?? "")
            host.hidePanel()
        case "copy":
            copy(message)
        case "paste":
            copy(message, concealed: false)
            pasteCopied()
        case "open":
            host.open(message["target"] as? String ?? "", message["application"] as? String)
        case "openPreferences", "signIn":
            host.showPreferences(message, session)
        default:
            showToastWithoutFooter(message, of: session)
        }
    }

    /// The panel is the on-screen command's. Any other, such as one left running, one that just exited, one being
    /// replaced or a change still starting, has no say over it: what it asks of the panel is handled as a background
    /// run's, and closing it or asking for preferences is ignored. False for the command on screen and other messages.
    private func handledOffScreen(_ message: [String: Any], from session: ExtensionSession) -> Bool {
        guard self.session !== session, let type = message["type"] as? String,
              ["close", "hud", "copy", "paste", "open", "openPreferences", "signIn"].contains(type) else { return false }
        handleBackgroundMessage(message)
        return true
    }

    private func close(_ message: [String: Any]) {
        host.popToRootOnHide(PopToRoot(rawValue: message["popToRootType"] as? String ?? "") ?? .followsSetting)
        host.hidePanel()
    }

    /// Handles open, copy, paste and hud from sessions the panel doesn't own (menu-bar extras,
    /// background runs). Background runs never open the panel.
    func handleBackgroundMessage(_ message: [String: Any]) {
        switch message["type"] as? String {
        case "hud":
            host.showHUD(message["title"] as? String ?? "")
        case "copy":
            copy(message)
        case "paste":
            // A background run never takes the keyboard from the user; it only copies.
            copy(message, concealed: false)
            host.showHUD(String(localized: "Copied. Press ⌘V to paste.", bundle: .floe))
        case "open":
            host.open(message["target"] as? String ?? "", message["application"] as? String)
        default:
            break
        }
    }

    /// Pastes the text, then moves the cursor back over the last cursorBack characters.
    func paste(text: String, cursorBack: Int = 0) {
        PasteboardContent.write(text: text, html: nil, file: nil, to: pasteboard)
        pasteCopied(cursorBack: cursorBack)
    }

    /// Presses Command-V in the app behind the panel, or says how to when Accessibility is not granted.
    private func pasteCopied(cursorBack: Int = 0) {
        if canPressKeys() {
            host.hidePanel()
            pressPaste(cursorBack)
        } else {
            host.showHUD(String(localized: "Copied. Press ⌘V to paste.", bundle: .floe))
            host.hidePanel()
        }
    }

    /// Writes what a copy or paste message carries. A paste is never concealed: it was meant to be seen.
    private func copy(_ message: [String: Any], concealed: Bool? = nil) {
        PasteboardContent.write(
            text: message["text"] as? String ?? "",
            html: message["html"] as? String,
            file: message["file"] as? String,
            concealed: concealed ?? (message["concealed"] as? Bool ?? false),
            to: pasteboard
        )
    }

    /// A toast is drawn in the footer of its command's view. A command without a view has no footer, and a
    /// hidden panel shows none, so there the toast becomes a HUD, as it does in Raycast.
    private func showToastWithoutFooter(_ message: [String: Any], of session: ExtensionSession) {
        guard message["type"] as? String == "toast", let toast = session.toast, !toast.line.isEmpty else { return }
        // Setting a toast's title and then its message sends it twice.
        let shown = (ObjectIdentifier(session), toast.id, toast.line)
        if session.command.mode == "view", host.isPanelShown() {
            // The footer only draws it, so VoiceOver is told. A HUD says its own text.
            guard spokenToast.map({ $0 == shown }) != true else { return }
            spokenToast = shown
            Spoken.change(toast.line, urgent: toast.style == "failure")
            return
        }
        // A view that is only hidden keeps its progress to itself; what it finished or failed at is said.
        guard session.command.mode != "view" || toast.style != "animated" else { return }
        guard toastLine.map({ $0 == shown }) != true else { return }
        toastLine = shown
        host.showHUD(toast.line)
    }
}

extension ExtensionRunner {
    /// Takes the open no-view command off the panel without stopping it. Its messages still reach handle, which
    /// treats it as a background run.
    func detach(_ session: ExtensionSession) {
        guard self.session === session else { return }
        unattended.append(session)
        release(session)
        DispatchQueue.main.asyncAfter(deadline: .now() + unattendedLimit) { [weak self, weak session] in
            guard let self, let session, unattended.contains(where: { $0 === session }) else { return }
            end(session)
            session.forceStop()
        }
    }

    /// A command that exited or went back to the root search. Going back leaves a no-view command running.
    private func leave(_ session: ExtensionSession, poppingToRoot: Bool) {
        // A command launched in the background by another leaves the panel to the one on screen.
        let wasBackground = session.command.mode != "view" && self.session === session
        if poppingToRoot, session.command.mode == "no-view" {
            detach(session)
        } else {
            end(session)
        }
        if wasBackground {
            host.hidePanel()
        }
    }

    /// Stops every command, open or unattended, when Floe quits.
    func stopAll() {
        session?.forceStop()
        reloading?.session.forceStop()
        reloading = nil
        for session in unattended {
            session.forceStop()
        }
        unattended = []
    }
}
