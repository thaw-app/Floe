//
//  Model+CommandLinks.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// A raycast://extensions/<owner>/<extension>/<command> link, which extensions open to start a command.
struct CommandLink {
    let owner: String
    let extensionName: String
    let commandName: String
    /// Nil when the link carries none, so a command that takes arguments asks for them.
    let arguments: [String: Any]?

    /// Nil for every other raycast:// link: those name a feature of Raycast's own.
    init?(_ url: URL) {
        let names = url.pathComponents.filter { $0 != "/" }
        guard url.scheme?.lowercased() == "raycast", url.host() == "extensions", names.count == 3 else { return nil }
        owner = names[0]
        extensionName = names[1]
        commandName = names[2]
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let json = items?.first { $0.name == "arguments" }?.value
        arguments = json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    /// Whether this link is for the command. An extension that names no owner is known by its name alone.
    func names(_ command: ExtensionCommand) -> Bool {
        command.extensionName == extensionName && command.name == commandName
            && (command.owner.map { $0.caseInsensitiveCompare(owner) == .orderedSame } ?? true)
    }

    /// raycast:// alone, which asks for the launcher.
    static func opensLauncher(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "raycast" && (url.host() ?? "").isEmpty && url.path.isEmpty
    }
}

extension LauncherModel {
    /// Runs the command a link names when it is installed and enabled, and shows the launcher for raycast:// alone. Any
    /// other link is left to the system.
    func runCommandLink(_ url: URL) -> Bool {
        // An extension that closed the window for a prompt, as 1Password does, opens raycast:// to bring it back.
        if CommandLink.opensLauncher(url) {
            panelHost.showPanel()
            return true
        }
        guard let link = CommandLink(url), let command = command(for: link) else { return false }
        run(command, from: link)
        return true
    }

    /// A Raycast link from a browser or another app, which comes to Floe when Raycast is not installed. Any web page can
    /// open one, arguments and all, so its command runs only once the user agrees. A link to no command here does nothing.
    func runCommandLinkFromOutside(_ url: URL) async {
        if CommandLink.opensLauncher(url) {
            panelHost.showPanel()
            return
        }
        guard let link = CommandLink(url) else { return }
        // The link may be what started Floe, before its commands were read.
        await catalog.waitForCommands()
        guard let command = command(for: link), confirmsCommandLink(command, link.arguments) else { return }
        run(command, from: link)
    }

    /// Asks the user whether a link from outside Floe may run a command.
    static func askToRun(_ command: ExtensionCommand, arguments: [String: Any]?) -> Bool {
        // The link came from another app, which macOS would keep in front of the question.
        NSApp.activate()
        return question(beforeRunning: command, arguments: arguments).runModal() == .alertFirstButtonReturn
    }

    /// The question, naming the command and every value the link fills in.
    static func question(beforeRunning command: ExtensionCommand, arguments: [String: Any]?) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(
            localized: "Run \(command.title) from \(command.extensionTitle)?",
            bundle: .floe,
            comment: "Asked before a link from a browser or another app runs an extension's command. The placeholders are the command's name and the extension's name."
        )
        let values = (arguments ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        alert.informativeText = values.isEmpty
            ? String(localized: "A link from a web page or another app asks to run this command.", bundle: .floe)
            : String(localized: "A link from a web page or another app asks to run this command with these values:", bundle: .floe) + "\n\n" + values.joined(separator: "\n")
        alert.addButton(withTitle: String(localized: "Run", bundle: .floe, comment: "A verb on a button: run the shortcut or script."))
        alert.addButton(withTitle: String(localized: "Cancel", bundle: .floe))
        return alert
    }

    private func command(for link: CommandLink) -> ExtensionCommand? {
        commands.first { link.names($0) }
    }

    private func run(_ command: ExtensionCommand, from link: CommandLink) {
        // Running a menu-bar command that has its status item would take the item away.
        if command.mode != "menu-bar" || !isInMenuBar(command) {
            runner.run(command, arguments: link.arguments)
        }
    }
}
