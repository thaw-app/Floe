//
//  ScreenshotFeature.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Combine
import Foundation

/// What Search Screenshots keeps between showings, the text read in screenshots, and Paste Latest Screenshot. Floe's
/// own process is the only one that writes the text: Settings only switches reading off, and this deletes it.
final class ScreenshotFeature {
    struct Environment {
        var latest: @concurrent @Sendable ([URL]) async -> Screenshot? = { await ScreenshotLibrary.latest(in: $0) }
        var pasting = ScreenshotPasting()
        /// What each search made by newSearch asks of the system.
        var search = ScreenshotSearchModel.Environment()
    }

    /// For Paste Latest Screenshot, which pastes without showing the panel.
    var host = ModeHost()
    /// Nil while the user has reading off. A new store each time it is turned on, so one still reading when it was
    /// turned off cannot write again.
    private(set) var store: ScreenshotTextStore?
    /// The deleting and the pasting under way, which a test waits for.
    private(set) var forgetting: Task<Void, Never>?
    private(set) var pasting: Task<Void, Never>?
    private let settings: AppSettings
    private let file: URL
    var environment: Environment
    private var observer: AnyCancellable?
    /// The search on screen, told when reading is turned off so it stops and lets go of what it read.
    private weak var current: ScreenshotSearchModel?

    init(settings: AppSettings, file: URL = ScreenshotTextStore.appFile, environment: Environment = Environment()) {
        self.settings = settings
        self.file = file
        self.environment = environment
        // Also at launch, which deletes what was read if reading was turned off while Floe was not running.
        observer = settings.$readsScreenshotText.removeDuplicates().sink { [weak self] reads in
            self?.setReading(reads)
        }
    }

    var folders: [URL] {
        Screenshots.folders(settings.screenshotFolders)
    }

    /// A search for the view, made afresh each time it opens: the folders as they are now, and the text read so far
    /// while reading is on.
    func newSearch() -> ScreenshotSearchModel {
        let search = ScreenshotSearchModel(folders: folders, store: store, environment: environment.search)
        current = search
        return search
    }

    /// Pastes into the app in front when the command ran. Should another app come to the front, or the launcher open,
    /// before the screenshot is ready, it is left on the clipboard instead.
    func pasteLatest() {
        let host = host
        let environment = environment
        let folders = folders
        let target = environment.pasting.frontApp()
        pasting = Task {
            guard let shot = await environment.latest(folders) else {
                host.showHUD(String(localized: "No screenshots found", bundle: .floe))
                return
            }
            await environment.pasting.paste(shot.url, host: host, into: target)
        }
    }

    private func setReading(_ reads: Bool) {
        if reads {
            store = store ?? ScreenshotTextStore(file: file)
        } else {
            let stopped = store ?? ScreenshotTextStore(file: file)
            store = nil
            current?.stopReading()
            forgetting = Task { await stopped.forget() }
        }
    }
}
