//
//  ItemActions.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import AppKit
import SwiftUI
import ThawUI

/// One row of an Actions menu. In a list of them, nil is a separator.
struct ItemAction {
    let title: String
    let symbol: String
    /// Drawn instead of the symbol, for a row that stands for an app.
    var icon: NSImage?
    /// A row with children opens a submenu and does nothing itself.
    var children: [ItemAction] = []
    /// What the row is called where it must be named, the same on every Mac and in every language. Nil for a row
    /// that is only ever where Floe puts it.
    var id: ActionID?
    /// The keys that run the row while its result is selected, drawn beside it. `ActionKeys.keyed` sets them.
    var shortcut: KeyCombination?
    var run: () -> Void = { /* a submenu's title */ }
}

/// The name of a row of an Actions menu. Floe's own rows are `floe:`, leaving other prefixes for rows from elsewhere.
struct ActionID: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    private init(floe name: String) {
        rawValue = "floe:" + name
    }

    /// The first row, which does what Return does.
    static let primary = ActionID(floe: "primary")
    /// What Floe's own Return does, listed lower down once a default the user chose took Return.
    static let own = ActionID(floe: "own")
    static let showInFinder = ActionID(floe: "showInFinder")
    static let quickLook = ActionID(floe: "quickLook")
    static let moveToTrash = ActionID(floe: "moveToTrash")
    static let copyPath = ActionID(floe: "copyPath")
    static let copyName = ActionID(floe: "copyName")
    static let copyFile = ActionID(floe: "copyFile")
    static let copyBundleIdentifier = ActionID(floe: "copyBundleIdentifier")
    static let copyAddress = ActionID(floe: "copyAddress")
    static let copy = ActionID(floe: "copy")
    static let hide = ActionID(floe: "hide")
    static let quit = ActionID(floe: "quit")
    static let restart = ActionID(floe: "restart")
    static let forceQuit = ActionID(floe: "forceQuit")
    static let configureExtension = ActionID(floe: "configureExtension")
    static let toggleFavorite = ActionID(floe: "toggleFavorite")
    static let hideFromSearch = ActionID(floe: "hideFromSearch")
    static let pasteAnswer = ActionID(floe: "pasteAnswer")
    static let copyNumber = ActionID(floe: "copyNumber")
    static let copyCalculation = ActionID(floe: "copyCalculation")
    static let answerToSearch = ActionID(floe: "answerToSearch")
    static let resetRanking = ActionID(floe: "resetRanking")
    static let showPackageContents = ActionID(floe: "showPackageContents")
    static let pastePlain = ActionID(floe: "pastePlain")
    static let getInfo = ActionID(floe: "getInfo")
    static let showUsers = ActionID(floe: "showUsers")
    static let moveToFolder = ActionID(floe: "moveToFolder")
    static let setAlias = ActionID(floe: "setAlias")
    static let saveAsSnippet = ActionID(floe: "saveAsSnippet")
    static let moveFavoriteUp = ActionID(floe: "moveFavoriteUp")
    static let moveFavoriteDown = ActionID(floe: "moveFavoriteDown")
    /// The quick edits of a file. One name covers every kind of file the edit is made of.
    static let makeSmaller = ActionID(floe: "edit/makeSmaller")
    static let convert = ActionID(floe: "edit/convert")
    static let resize = ActionID(floe: "edit/resize")
    static let removeBackground = ActionID(floe: "edit/removeBackground")
    static let copyText = ActionID(floe: "edit/copyText")
    static let extractSound = ActionID(floe: "edit/extractSound")
    static let makeGIF = ActionID(floe: "edit/makeGIF")
    /// The Open With submenu itself.
    static let openWith = ActionID(floe: "openWith")

    /// A row of Open With. The copy of an app that macOS opens for its bundle identifier is named by that
    /// identifier, the same on every Mac. Any other copy, such as a development build beside it, shares the
    /// identifier, so it is named by its path. Either way the name is the app's own, whatever else the menu lists.
    static func openWith(_ app: URL, systemCopy: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) -> ActionID {
        let path = app.resolvingSymlinksInPath().path
        guard let identifier = Bundle(url: app)?.bundleIdentifier, systemCopy(identifier)?.resolvingSymlinksInPath().path == path else {
            return ActionID(floe: "openWith/" + path)
        }
        return ActionID(floe: "openWith/" + identifier)
    }

    /// "Open in Ghostty": named after the role, so it stays the same row when the role's app changes.
    static func openIn(_ role: AppRole) -> ActionID {
        ActionID(floe: "openIn/" + role.rawValue)
    }
}

/// Registers a view's Actions rows while the view is on screen: the model's `showActions`, run by ⌘K and the
/// Actions button, opens Floe's action panel on them.
struct ActionsRegistration: NSViewRepresentable {
    let model: LauncherModel
    let actions: (LauncherModel) -> [ItemAction?]

    func makeNSView(context _: Context) -> NSView {
        let view = NSView()
        register(view)
        return view
    }

    func updateNSView(_ nsView: NSView, context _: Context) {
        register(nsView)
    }

    private func register(_ view: NSView) {
        model.panelHost.showActions = { [weak view, weak model, actions] in
            guard view != nil, let model else { return }
            model.actionPanel.toggle(actions(model))
        }
    }
}

/// A question the launcher asks in its own panel before something that cannot be taken back.
struct PanelQuestion {
    let title: String
    let detail: String
    let button: String
    let goAhead: () -> Void
    /// Set for a question that is a form: the panel shows its fields in place of the detail.
    var form: ShortcutForm?
}

enum Confirm {
    /// Shows a question in the launcher's panel, which has the keys where a system alert may not: macOS can keep Floe behind.
    static var inPanel: (PanelQuestion) -> Void = { _ in
        // LauncherWindow sets it; unset, nothing goes ahead.
    }

    /// Asks in the launcher's panel, and goes ahead only when the answer is yes.
    static func destructiveInPanel(_ question: String, detail: String, button: String, then goAhead: @escaping () -> Void) {
        inPanel(PanelQuestion(title: question, detail: detail, button: button, goAhead: goAhead))
    }

    /// Asks Settings' question before something that cannot be taken back, and answers whether to go on.
    /// `show` puts the question on screen and waits for the answer; a test answers it instead.
    static func destructive(
        _ question: String,
        detail: String,
        button: String,
        show: @MainActor (NSAlert) -> NSApplication.ModalResponse = { NSApp.activate(); return $0.runModal() }
    ) -> Bool {
        show(destructiveAlert(question, detail: detail, button: button)) == .alertFirstButtonReturn
    }

    static func destructiveAlert(_ question: String, detail: String, button: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = detail
        let confirm = alert.addButton(withTitle: button)
        confirm.hasDestructiveAction = true
        // AppKit takes Return off a destructive button; the question was asked by a command run from the keyboard.
        confirm.keyEquivalent = "\r"
        alert.addButton(withTitle: String(localized: "Cancel", bundle: .floe))
        return alert
    }
}

extension NSPasteboard {
    /// Replaces what is on the pasteboard with one string.
    func copy(_ text: String) {
        clearContents()
        setString(text, forType: .string)
    }

    /// Copies a password. The marker is the one clipboard managers agreed on for what they should not keep.
    func copySecret(_ text: String) {
        copy(text)
        setString("", forType: .concealed)
    }
}

/// What the HUD says, where many rows say the same thing.
nonisolated enum HUDText {
    static func copied(_ what: String) -> String {
        String(localized: "Copied \(what)", bundle: .floe, comment: "Shown briefly after copying. The placeholder is what was copied, such as a file name.")
    }
}

// MARK: - Files

/// What Floe can do with a file on disk, an application's bundle included.
enum FileActions {
    /// `isFolder` is for a folder named like a file, which has none of a file's edits.
    static func actions(for url: URL, isFolder: Bool = false, host: ActionHost) -> [ItemAction?] {
        var actions: [ItemAction?] = []
        if let openWith = openWith(url, host: host) {
            actions.append(openWith)
        }
        actions += preferredAppActions(for: url, host: host)
        actions += [
            ItemAction(title: String(localized: "Show in Finder", bundle: .floe), symbol: "folder", id: .showInFinder) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                host.dismiss()
            },
            ItemAction(title: String(localized: "Quick Look", bundle: .floe, comment: "The name of the macOS feature that previews a file."), symbol: "eye", id: .quickLook) { host.quickLook(url) },
            getInfoAction(url, host: host),
        ]
        if let search = host.search {
            actions.append(ItemAction(title: showUsersTitle, symbol: "questionmark.folder", id: .showUsers) { search(OpenFiles.query(for: url)) })
        }
        let edits = isFolder ? [] : FileEditActions.actions(for: url, host: host)
        if !edits.isEmpty {
            actions += [nil] + edits
        }
        actions.append(nil)
        actions += copies(of: url, host: host)
        var moves: [ItemAction?] = []
        if let move = host.moveToFolder {
            moves.append(ItemAction(title: moveToFolderTitle, symbol: "folder.badge.plus", id: .moveToFolder) { move(url) })
        }
        if canTrash(url) {
            moves.append(trashAction(url, host: host))
        }
        return moves.isEmpty ? actions : actions + [nil] + moves
    }

    static var showUsersTitle: String {
        String(localized: "Show What's Using It", bundle: .floe, comment: "An action on a file or folder: lists the apps and programs that have it open.")
    }

    static var moveToFolderTitle: String {
        String(localized: "Move to Folder…", bundle: .floe, comment: "An action on a file or folder: lists folders, and moves it into the one chosen.")
    }

    static func trashAction(_ url: URL, host: ActionHost) -> ItemAction {
        ItemAction(title: String(localized: "Move to Trash…", bundle: .floe), symbol: "trash", id: .moveToTrash) { trash(url, host: host) }
    }

    /// An app is not copied as a file, so its menu leaves that row out.
    static func copies(of url: URL, host: ActionHost, includesFile: Bool = true) -> [ItemAction] {
        let name = FileManager.default.displayName(atPath: url.path)
        let copies = [
            ItemAction(title: String(localized: "Copy Path", bundle: .floe), symbol: "doc.on.doc", id: .copyPath) {
                NSPasteboard.general.copy(url.path)
                host.showHUD(String(localized: "Copied Path", bundle: .floe))
            },
            ItemAction(title: String(localized: "Copy Name", bundle: .floe), symbol: "textformat", id: .copyName) {
                NSPasteboard.general.copy(name)
                host.showHUD(HUDText.copied(name))
            },
            ItemAction(title: String(localized: "Copy File", bundle: .floe), symbol: "doc.on.clipboard", id: .copyFile) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([url as NSURL])
                host.showHUD(HUDText.copied(name))
            },
        ]
        return includesFile ? copies : Array(copies.dropLast())
    }

    /// The apps that can open the file, the one that opens it by default first; nil when there are none.
    private static func openWith(_ url: URL, host: ActionHost) -> ItemAction? {
        let workspace = NSWorkspace.shared
        let preferred = workspace.urlForApplication(toOpen: url)
        let apps = orderedApps(workspace.urlsForApplications(toOpen: url), preferred: preferred)
        guard !apps.isEmpty else { return nil }
        let rows = apps.prefix(12).map { app in
            let icon = workspace.smallIcon(forFile: app.path)
            let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            return ItemAction(title: app == preferred ? String(localized: "\(name) (default)", bundle: .floe, comment: "A row in the Open With menu. The placeholder is the name of the app that opens this kind of file by default.") : name, symbol: "app", icon: icon, id: .openWith(app)) {
                workspace.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                host.dismiss()
            }
        }
        return ItemAction(title: String(localized: "Open With", bundle: .floe, comment: "The title of a submenu that lists apps."), symbol: "arrow.up.forward.app", children: Array(rows), id: .openWith)
    }

    /// The default app first, then the rest by name, one row per app.
    static func orderedApps(_ apps: [URL], preferred: URL?) -> [URL] {
        let rest = apps.uniqued(on: \.standardizedFileURL.path)
            .filter { $0.standardizedFileURL != preferred?.standardizedFileURL }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
        return (preferred.map { [$0] } ?? []) + rest
    }

    /// Nothing under /System can be moved, so the row is left out there instead of failing.
    static func canTrash(_ url: URL) -> Bool {
        !url.standardizedFileURL.path.hasPrefix("/System/") && FileManager.default.isDeletableFile(atPath: url.path)
    }

    /// The panel asks first, like a system command that asks, and goes away once the answer is yes.
    private static func trash(_ url: URL, host: ActionHost) {
        let name = FileManager.default.displayName(atPath: url.path)
        let detail = String(localized: "You can put it back from the Trash until you empty it.", bundle: .floe)
        Confirm.destructiveInPanel(String(localized: "Move “\(name)” to the Trash?", bundle: .floe, comment: "The placeholder is a file name."), detail: detail, button: String(localized: "Move to Trash", bundle: .floe)) {
            host.dismiss()
            do {
                try host.record(ReceiptStore.trash(url))
                host.showHUD(String(localized: "Moved to Trash", bundle: .floe))
            } catch {
                // The system's own description would name the file.
                Log.app.error("An item was not moved to the Trash: \((error as NSError).domain) \((error as NSError).code)")
                host.showHUD(String(localized: "Couldn't move \(name) to the Trash", bundle: .floe, comment: "The placeholder is a file name."))
            }
        }
    }
}

// MARK: - Applications

/// What Floe can do with an application besides opening it.
enum AppActions {
    static func running(_ app: AppEntry) -> NSRunningApplication? {
        let target = app.url.standardizedFileURL
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == target }
    }

    static func actions(for app: AppEntry, host: ActionHost) -> [ItemAction?] {
        var actions: [ItemAction?] = []
        if let running = running(app) {
            actions += processActions(app, running, host: host) + [nil]
        }
        actions += [
            ItemAction(title: String(localized: "Show in Finder", bundle: .floe), symbol: "folder", id: .showInFinder) {
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
                host.dismiss()
            },
            ItemAction(title: String(localized: "Show Package Contents", bundle: .floe, comment: "An action on an app, named as Finder names it: opens the folder inside the app."), symbol: "shippingbox", id: .showPackageContents) {
                // Finder opens the inside of a package when asked to select what is in it.
                NSWorkspace.shared.activateFileViewerSelecting([app.url.appendingPathComponent("Contents")])
                host.dismiss()
            },
            FileActions.getInfoAction(app.url, host: host),
            nil,
        ]
        actions += FileActions.copies(of: app.url, host: host, includesFile: false)
        if let identifier = Bundle(url: app.url)?.bundleIdentifier {
            actions.append(ItemAction(title: String(localized: "Copy Bundle Identifier", bundle: .floe), symbol: "number", id: .copyBundleIdentifier) {
                NSPasteboard.general.copy(identifier)
                host.showHUD(HUDText.copied(identifier))
            })
        }
        // A running app is quit first: the Trash refuses a bundle that is in use.
        if running(app) == nil, FileActions.canTrash(app.url) {
            actions += [nil, FileActions.trashAction(app.url, host: host)]
        }
        return actions
    }

    static func processActions(_ app: AppEntry, _ running: NSRunningApplication, host: ActionHost) -> [ItemAction] {
        var actions: [ItemAction] = []
        if !running.isHidden {
            actions.append(ItemAction(title: String(localized: "Hide", bundle: .floe, comment: "An action that hides a running app's windows."), symbol: "eye.slash", id: .hide) {
                running.hide()
                host.dismiss()
            })
        }
        actions.append(ItemAction(title: String(localized: "Quit", bundle: .floe, comment: "An action that quits a running app."), symbol: "xmark.circle", id: .quit) {
            running.terminate()
            host.showHUD(String(localized: "Quitting \(app.name)", bundle: .floe, comment: "The placeholder is an app's name."))
        })
        actions.append(ItemAction(title: String(localized: "Restart", bundle: .floe, comment: "An action that quits a running app and opens it again."), symbol: "arrow.clockwise", id: .restart) {
            restart(app, running, host: host)
        })
        actions.append(ItemAction(title: String(localized: "Force Quit…", bundle: .floe), symbol: "xmark.octagon", id: .forceQuit) { forceQuit(app, running, host: host) })
        return actions
    }

    private static func restart(_ app: AppEntry, _ running: NSRunningApplication, host: ActionHost) {
        running.terminate()
        host.showHUD(String(localized: "Restarting \(app.name)", bundle: .floe, comment: "The placeholder is an app's name."))
        Task {
            // An app asked to quit may stop to ask about unsaved work. It is opened again once it has gone,
            // and left alone when it is still there after ten seconds: the user is answering it, or said no.
            for _ in 0 ..< 100 where !running.isTerminated {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard running.isTerminated else {
                host.showHUD(String(localized: "\(app.name) is still running, so it was not restarted", bundle: .floe, comment: "The placeholder is an app's name."))
                return
            }
            _ = try? await NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private static func forceQuit(_ app: AppEntry, _ running: NSRunningApplication, host: ActionHost) {
        let detail = String(localized: "You will lose any changes you haven't saved.", bundle: .floe)
        Confirm.destructiveInPanel(String(localized: "Force “\(app.name)” to quit?", bundle: .floe, comment: "The placeholder is an app's name."), detail: detail, button: String(localized: "Force Quit", bundle: .floe)) {
            host.dismiss()
            running.forceTerminate()
            host.showHUD(String(localized: "Forced \(app.name) to quit", bundle: .floe, comment: "The placeholder is an app's name."))
        }
    }
}
