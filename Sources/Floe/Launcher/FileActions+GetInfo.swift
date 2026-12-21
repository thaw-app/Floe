//
//  FileActions+GetInfo.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

extension FileActions {
    /// Opens Finder's Get Info window for a file, a folder or an app.
    static func getInfoAction(_ url: URL, host: ActionHost) -> ItemAction {
        ItemAction(title: String(localized: "Get Info", bundle: .floe, comment: "An action on a file or an app, named as Finder names it: opens Finder's info window for it."), symbol: "info.circle", id: .getInfo) {
            host.dismiss()
            Task { await getInfo(url, host: host) }
        }
    }

    static func getInfo(_ url: URL, host: ActionHost) async {
        switch await host.runScript(getInfoScript(for: url)) {
        case .text: break
        case .refused: host.askForAutomation("Finder")
        case .failed: host.showHUD(String(localized: "Finder couldn't show the info", bundle: .floe, comment: "Shown when Finder did not open its Get Info window for a file."))
        }
    }

    static func getInfoScript(for url: URL) -> String {
        """
        tell application "Finder"
            activate
            open information window of (POSIX file \(AppleScript.literal(url.path)) as alias)
        end tell
        """
    }
}
