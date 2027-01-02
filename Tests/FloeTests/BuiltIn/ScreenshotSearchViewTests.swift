//
//  ScreenshotSearchViewTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import SwiftUI
import Testing
import ThawUI

/// Search Screenshots and its Settings section drawn off screen, on screenshots that are not on disk.
@MainActor
struct ScreenshotSearchViewTests {
    private let shots = (1 ... 12).map { index in
        Screenshot(url: URL(fileURLWithPath: "/Users/me/Desktop/Screenshot \(index).png"), taken: Date(timeIntervalSince1970: Double(index)), modified: Date(timeIntervalSince1970: Double(index)))
    }

    private func search(_ found: [Screenshot], layout: ScreenshotLayout = .grid) async -> ScreenshotSearchModel {
        var environment = ScreenshotSearchModel.Environment()
        environment.find = { _ in found }
        environment.defaults = MemoryDefaults()
        let search = ScreenshotSearchModel(folders: [], store: nil, environment: environment)
        search.layout = layout
        search.load()
        await search.loading?.value
        return search
    }

    private func launcher() -> LauncherModel {
        LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
    }

    /// The view laid out at a size, over a few passes: the grid measures its width as it lays out.
    private func drawn(_ view: some View, width: CGFloat, height: CGFloat = 480) async -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: AnyView(view.thawTheme(.floe)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        for _ in 0 ..< 5 {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(5))
        }
        return host
    }

    @Test func theGridTellsTheModelHowManyThumbnailsFitInARow() async {
        let narrow = await search(shots)
        let wide = await search(shots)
        let launcher = launcher()
        let narrowView = await drawn(ScreenshotSearchView(search: narrow, launcher: launcher, focusToken: 0), width: 420)
        let wideView = await drawn(ScreenshotSearchView(search: wide, launcher: launcher, focusToken: 0), width: 900)
        #expect(narrow.perRow >= 2)
        #expect(wide.perRow > narrow.perRow, "Up and Down move by a whole row, which a wider panel makes longer")
        withExtendedLifetime((narrowView, wideView)) {}
    }

    @Test func aPinnedScreenshotIsDrawnWithItsMarkInTheGridAndInTheList() async {
        let launcher = launcher()
        for layout in ScreenshotLayout.allCases {
            let search = await search(shots, layout: layout)
            search.pinned = [shots[0].id, shots[3].id]
            let view = await drawn(ScreenshotSearchView(search: search, launcher: launcher, focusToken: 0), width: 760)
            #expect(search.isPinned(shots[3]) && !search.isPinned(shots[1]))
            #expect(view.fittingSize.width > 0)
        }
    }

    @Test func theListShowsTheSelectedScreenshotBesideIt() async {
        let search = await search(shots, layout: .list)
        search.selection = 3
        let view = await drawn(ScreenshotSearchView(search: search, launcher: launcher(), focusToken: 0), width: 760)
        #expect(search.selectedScreenshot == shots[3])
        #expect(search.perRow == 1, "the list holds one to a row")
        #expect(view.fittingSize.width > 250, "the list and the preview beside it")
    }

    @Test func eachEmptyStateIsDrawn() async {
        let launcher = launcher()
        let none = await search([])
        #expect(none.emptiness == .noScreenshots)
        let matched = await search(shots)
        matched.query = "invoice"
        #expect(matched.emptiness == .noMatch)
        for search in [none, matched] {
            let view = await drawn(ScreenshotSearchView(search: search, launcher: launcher, focusToken: 0), width: 760)
            #expect(view.fittingSize.height > 0)
        }
    }

    @Test func theSettingsSectionHasARowForEachFolderAdded() async {
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        let none = await drawn(Form { ScreenshotsSettingsSection(settings: settings) }.formStyle(.grouped), width: 560, height: 800)
        let before = none.fittingSize.height
        settings.screenshotFolders = ["~/Pictures/CleanShot", "~/Pictures/Shottr"]
        let two = await drawn(Form { ScreenshotsSettingsSection(settings: settings) }.formStyle(.grouped), width: 560, height: 800)
        #expect(two.fittingSize.height > before)
    }
}
