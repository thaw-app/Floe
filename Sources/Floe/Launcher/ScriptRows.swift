//
//  ScriptRows.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The user's script commands, as the launcher runs them and shows what they printed.
final class ScriptRows {
    var host = RowHost()
    /// What is typed in the search field, which holds a script's arguments after its title.
    var typed: () -> String = { "" }
    /// Counts a run as a use of the script, for the ranking.
    var recordUse: (String) -> Void = { _ in
        // Set by LauncherFeatures.
    }

    /// Opens the setup form for a script's arguments before it runs.
    var beginSetup: (SetupRequest) -> Void = { _ in
        // Set by LauncherFeatures.
    }

    /// Asks before a script that declares it needs confirming runs.
    var confirms: (ScriptCommand) -> Bool = { ScriptRows.confirmRun(of: $0) }
    var runScript: @Sendable (ScriptCommand, [String], [String: String]) async throws -> ShellResult = {
        try await ScriptRunner.run($0, arguments: $1, environment: $2)
    }

    var showOutput: (_ title: String, _ output: String) -> Void = { ScriptOutputWindow.show(title: $0, output: $1) }

    /// Runs a script searched for, with the given argv. A script that acts on results runs only on one, from
    /// `run(_:on:)`: started without it, from a link or a Shortcut, it would be told nothing of what to act on.
    func run(_ script: ScriptCommand, argumentStrings: [String] = [], asksForArguments: Bool = true) {
        guard script.subjects.isEmpty else {
            host.showHUD(String(localized: "\(script.title) runs on a result, from its Actions menu", bundle: .floe, comment: "Shown when a link asks for a script that acts on results. The placeholder is the name of the script."))
            return
        }
        let resolved: [String]
        if asksForArguments {
            guard !script.isMissingRequiredArguments(in: argumentStrings),
                  let matched = script.resolvedArguments(argumentStrings)
            else {
                promptForArguments(of: script, provided: argumentStrings)
                return
            }
            resolved = matched
        } else {
            resolved = argumentStrings
        }
        start(script, argumentStrings: script.encodedArguments(resolved)) { [:] }
    }

    /// Starts a script from its hotkey, asking for its arguments in the setup form when it declares any.
    func runFromHotkey(_ script: ScriptCommand) {
        if script.subjects.isEmpty, !script.arguments.isEmpty {
            promptForArguments(of: script)
            return
        }
        run(script)
    }

    /// Opens the setup form for a script that declares arguments, pre-filling any already typed.
    @discardableResult
    func promptForArguments(of script: ScriptCommand, provided: [String] = []) -> Bool {
        guard script.subjects.isEmpty, !script.arguments.isEmpty else { return false }
        let initial = script.argumentValues(from: provided)
        beginSetup(SetupRequest(script: script, arguments: initial.isEmpty ? nil : initial))
        return true
    }

    /// Runs a script on the result it acts on. `environment` says what the result is; it is worked out once the
    /// script is under way, so what it reads from the disk never holds up the launcher. Its error stops the script
    /// before it starts, and shows as the script's failure.
    func run(_ script: ScriptCommand, on environment: @escaping @Sendable () async throws -> [String: String]) {
        start(script, argumentStrings: [], environment: environment)
    }

    /// Output follows the script's mode: a window for fullOutput, a HUD for compact and inline, nothing for silent.
    /// Failures show a HUD with the last stderr line. A run is counted as a use once it is confirmed, unless the
    /// script acts on results: it is never searched for, so its use would rank nothing.
    private func start(_ script: ScriptCommand, argumentStrings: [String], environment: @escaping @Sendable () async throws -> [String: String]) {
        guard !script.needsConfirmation || confirms(script) else { return }
        if script.subjects.isEmpty {
            recordUse(RootItem.script(script).id)
        }
        host.leave()
        Task { [weak self, runScript] in
            let result: ShellResult
            do {
                result = try await runScript(script, argumentStrings, environment())
            } catch {
                Log.app.error("\(script.title) did not run: \((error as NSError).domain) \((error as NSError).code)")
                await MainActor.run { [weak self] in
                    self?.host.showHUD(String(localized: "\(script.title) failed: \(error.localizedDescription)", bundle: .floe, comment: "The first placeholder is the name of a script, the second is the reason."))
                }
                return
            }
            await MainActor.run { [weak self] in self?.show(result, of: script) }
        }
    }

    private func show(_ result: ShellResult, of script: ScriptCommand) {
        guard result.succeeded else {
            let line = result.timedOut ? ShellResult.tookTooLong : ScriptRunner.lastLine(result.errorOutput) ?? ScriptRunner.lastLine(result.output)
                ?? String(localized: "exit code \(result.status)", bundle: .floe, comment: "The reason a script failed, when it printed nothing. The placeholder is a number.")
            host.showHUD(String(localized: "\(script.title) failed: \(line)", bundle: .floe, comment: "The first placeholder is the name of a script, the second is the reason."))
            return
        }
        switch script.mode {
        case .silent:
            break
        case .inline, .compact:
            host.showHUD(ScriptRunner.lastLine(result.output) ?? String(localized: "Done (script finished)", defaultValue: "Done", bundle: .floe, comment: "Shown briefly when a script finished and printed nothing."))
        case .fullOutput:
            showOutput(script.title, result.trimmedOutput)
        }
    }

    private static func confirmRun(of script: ScriptCommand) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Run \(script.title)?", bundle: .floe, comment: "The placeholder is the name of a script.")
        alert.informativeText = script.displayPackage
        alert.addButton(withTitle: String(localized: "Run", bundle: .floe, comment: "A verb on a button: run the shortcut or script."))
        alert.addButton(withTitle: String(localized: "Cancel", bundle: .floe))
        // An app's hotkey can run it while another app is in front, and macOS would keep the question behind it.
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}

extension ScriptRows: RowOwner {
    func returnTitle(for _: RootItem) -> String? {
        nil
    }

    func open(_ item: RootItem, flags _: NSEvent.ModifierFlags) -> Bool {
        guard case let .script(script) = item else { return false }
        run(script, argumentStrings: typedArguments(for: script))
        return true
    }

    func handleKey(_ keyCode: UInt16, flags: NSEvent.ModifierFlags, on item: RootItem) -> Bool {
        guard keyCode == 48, flags.isEmpty, case let .script(script) = item else { return false }
        return promptForArguments(of: script, provided: typedArguments(for: script))
    }

    private func typedArguments(for script: ScriptCommand) -> [String] {
        ScriptRunner.splitArguments(script.argumentsText(in: typed()) ?? "")
    }
}
