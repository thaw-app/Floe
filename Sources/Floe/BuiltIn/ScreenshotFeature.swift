//
//  ScreenshotFeature.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Combine
import Foundation

/// What Search Screenshots keeps between showings, the text read in screenshots, Paste Latest Screenshot, and the
/// upkeep that moves old screenshots to the Trash. Floe's own process is the only one that writes the text and runs
/// the upkeep: Settings only switches reading off, and this deletes what was read.
final class ScreenshotFeature {
    struct Environment {
        var latest: @concurrent @Sendable ([URL]) async -> Screenshot? = { await ScreenshotLibrary.latest(in: $0) }
        var pasting = ScreenshotPasting()
        /// What each search made by newSearch asks of the system.
        var search = ScreenshotSearchModel.Environment()
        var sweeper = ScreenshotSweeper.Environment()
    }

    /// For Paste Latest Screenshot, which pastes without showing the panel.
    var host = ModeHost()
    /// Moves old screenshots to the Trash while the user has a time chosen for it.
    let sweeper: ScreenshotSweeper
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
    private var upkeep: AnyCancellable?
    /// The search on screen, told when reading is turned off so it stops and lets go of what it read.
    private weak var current: ScreenshotSearchModel?

    init(settings: AppSettings, file: URL = ScreenshotTextStore.appFile, environment: Environment = Environment()) {
        self.settings = settings
        self.file = file
        self.environment = environment
        sweeper = ScreenshotSweeper(environment: environment.sweeper)
        sweeper.record = { [weak self] in self?.host.record($0) }
        upkeep = settings.$screenshotRetention.combineLatest(settings.$screenshotFolders)
            .removeDuplicates { $0 == $1 }
            .sink { [sweeper] retention, folders in sweeper.use(retention, folders: Screenshots.folders(folders)) }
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

/// Putting a screenshot into the app the user came from, for Search Screenshots and Paste Latest Screenshot.
struct ScreenshotPasting {
    var png: @concurrent @Sendable (URL) async -> Data? = ScreenshotLibrary.png(of:)
    var write: (URL, Data?) -> Bool = { ScreenshotLibrary.copy($0, png: $1) }
    var canPasteDirectly: () -> Bool = { KeySimulation.canPress }
    var pressPaste: () -> Void = { KeySimulation.pasteWhenClear() }
    var frontApp: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    /// False when the pasteboard did not take it.
    func copy(_ url: URL) async -> Bool {
        write(url, await png(url))
    }

    /// The panel goes first, so the app the user came from is the one that gets Command-V. Without Accessibility
    /// the screenshot stays on the clipboard and the HUD says so. A paste cancelled while the picture was made writes
    /// nothing. A target is the app in front when a paste was asked for without the panel: should another app be in
    /// front by now, or the launcher be open, the screenshot is only copied.
    func paste(_ url: URL, host: ModeHost, into target: pid_t? = nil) async {
        let png = await png(url)
        guard !Task.isCancelled, write(url, png) else { return }
        let copied = String(localized: "Copied. Press ⌘V to paste.", bundle: .floe)
        if let target, host.isPanelShown() || frontApp() != target {
            host.showHUD(copied)
            return
        }
        host.dismiss()
        if canPasteDirectly() {
            pressPaste()
        } else {
            host.showHUD(copied)
        }
    }
}
