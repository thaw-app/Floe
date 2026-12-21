//
//  ClipboardExcludedApps.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import SwiftUI
import ThawUI

/// The apps whose copies Clipboard History leaves out, kept by bundle identifier so a moved or updated app
/// stays left out.
nonisolated enum ClipboardExclusions {
    /// The list with the app added, once however its identifier is cased. An app with no identifier adds nothing.
    static func adding(_ identifier: String?, to list: [String]) -> [String] {
        guard let identifier, !identifier.isEmpty, !CopySource(bundleIdentifier: identifier).isOne(of: list) else { return list }
        return list + [identifier]
    }

    static func removing(_ identifier: String, from list: [String]) -> [String] {
        list.filter { $0.lowercased() != identifier.lowercased() }
    }

    /// What the list calls an app: its name while it is installed, its identifier once it is gone.
    static func name(of identifier: String, appURL: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) -> String {
        appURL(identifier).map { ResolvedApp(url: $0).name } ?? identifier
    }

    static var title: String {
        String(localized: "Excluded apps", bundle: .floe, comment: "A setting: the apps whose copies the clipboard history does not save.")
    }

    static var detail: String {
        String(localized: "What you copy while one of these apps is in front is not saved. Copies from password managers are never saved.", bundle: .floe)
    }
}

/// The excluded apps in Settings, each with Remove, and the button that adds one.
struct ClipboardExcludedAppsRows: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        ForEach(settings.clipboardExcludedApps, id: \.self) { identifier in
            LabeledContent {
                Button("Remove") { settings.clipboardExcludedApps = ClipboardExclusions.removing(identifier, from: settings.clipboardExcludedApps) }
                    .buttonStyle(.settingsGlass)
            } label: {
                Text(verbatim: ClipboardExclusions.name(of: identifier))
            }
        }
        LabeledContent {
            Button("Add App…") {
                guard let path = ModalGuard.chooseApp() else { return }
                let identifier = Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier
                settings.clipboardExcludedApps = ClipboardExclusions.adding(identifier, to: settings.clipboardExcludedApps)
            }
            .buttonStyle(.settingsGlass)
        } label: {
            Text(ClipboardExclusions.title)
            Text(ClipboardExclusions.detail)
        }
    }
}

extension LauncherModel {
    /// A copy's row leaves its app out of the history from then on. Only a copy whose app is known has the row.
    func exclusionActions(for entry: ClipboardEntry) -> [ItemAction?] {
        guard let identifier = entry.sourceBundleID, !CopySource(bundleIdentifier: identifier).isOne(of: settings.clipboardExcludedApps) else { return [] }
        let app = entry.sourceApp ?? ClipboardExclusions.name(of: identifier)
        let title = String(localized: "Stop Saving Copies from \(app)", bundle: .floe, comment: "An action on a copy in the clipboard history. The placeholder is the name of the app it was copied in, such as Safari.")
        let exclude = ItemAction(title: title, symbol: "nosign") { [weak self] in
            guard let self else { return }
            settings.clipboardExcludedApps = ClipboardExclusions.adding(identifier, to: settings.clipboardExcludedApps)
            panelHost.showHUD(String(localized: "Copies from \(app) are no longer saved", bundle: .floe, comment: "Shown briefly after an app was left out of the clipboard history. The placeholder is the app's name, such as Safari."))
        }
        return [nil, exclude]
    }
}

extension SearchIndex {
    static let clipboardExcludedAppsEntry = SearchEntry.on(
        .applications,
        "clipboardExcludedApps",
        ClipboardExclusions.title,
        description: ClipboardExclusions.detail,
        section: String(localized: "Preferred Apps", bundle: .floe),
        keywords: String(
            localized: "clipboard, history, exclude, ignore, disabled applications, private, password, copies",
            bundle: .floe,
            comment: "Words that find the Excluded apps setting in the settings search, separated by commas."
        ).searchTerms
    )
}
