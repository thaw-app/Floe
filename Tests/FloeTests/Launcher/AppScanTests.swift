//
//  AppScanTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct AppScanTests {
    /// An Applications folder with the given bundles in it, each a path under the root.
    private func applications(_ bundles: [String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("floe-apps-\(UUID().uuidString)")
        for bundle in bundles {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(bundle), withIntermediateDirectories: true)
        }
        return root
    }

    @Test func aWebAppABrowserInstalledIsFoundInItsFolder() throws {
        let root = try applications([
            "Notes.app",
            "Helium Apps.localized/PairDrop.app",
            "Utilities/Terminal.app",
            "Suite/Deeper/Buried.app",
            ".hidden/Secret.app",
            "Notes.app/Contents/Helpers/Helper.app",
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let folders = AppEntry.folders(in: [root.path])
        #expect(folders.map { ($0 as NSString).lastPathComponent } == [root.lastPathComponent, "Helium Apps.localized", "Suite", "Utilities"])
        let found = AppEntry.scan(in: folders)
        #expect(found.map(\.name) == ["Notes", "PairDrop", "Terminal"], "one folder down and no further, and never inside a bundle or a hidden folder")
        #expect(found.first { $0.name == "PairDrop" }?.url.path.hasSuffix("Helium Apps.localized/PairDrop.app") == true)
    }

    @Test func anAppNamedOnItsOwnIsFoundWhenItIsThere() throws {
        let root = try applications(["Finder.app", "Archive Utility.app"])
        defer { try? FileManager.default.removeItem(at: root) }
        let finder = root.appendingPathComponent("Finder.app").path
        let found = AppEntry.scan(in: [], apps: [finder, root.appendingPathComponent("Gone.app").path])
        #expect(found.map(\.name) == ["Finder"])
    }

    @Test func finderAndArchiveUtilityAreAmongTheApps() {
        let names = Set(AppEntry.scan().map(\.name))
        #expect(names.contains("Finder"))
        #expect(names.contains("Archive Utility"))
    }

    @Test func twoAppsOfOneNameAreBothKeptAndTheSameAppTwiceIsOne() {
        let notes = AppEntry(name: "Notes", url: URL(fileURLWithPath: "/System/Applications/Notes.app"))
        let webNotes = AppEntry(name: "Notes", url: URL(fileURLWithPath: "/Users/me/Applications/Helium Apps.localized/Notes.app"))
        let safari = AppEntry(name: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"))
        let safariAgain = AppEntry(name: "Safari", url: URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications/Safari.app"))
        let chess = AppEntry(name: "Chess", url: URL(fileURLWithPath: "/System/Applications/Chess.app"))
        let identifiers = [notes.url: "com.apple.Notes", webNotes.url: "net.imput.helium.app.abc", safari.url: "com.apple.Safari", safariAgain.url: "com.apple.Safari"]
        var asked: [URL] = []

        let apps = AppEntry.distinct(
            [notes, safari, chess, webNotes, safariAgain],
            identifier: { url in
                asked.append(url)
                return identifiers[url]
            },
            folderName: { $0.deletingLastPathComponent().lastPathComponent.replacingOccurrences(of: ".localized", with: "") }
        )
        #expect(apps.map(\.url) == [notes.url, webNotes.url, safari.url, chess.url])
        #expect(apps.map(\.origin) == ["Applications", "Helium Apps", nil, nil], "only the two that share a name say where they are")
        #expect(!asked.contains(chess.url), "an app with a name of its own is not opened to be told apart")
        #expect(Set(apps.map { RootItem.app($0).id }).count == 4, "each is a row of its own")
        #expect(RootItem.app(apps[1]).rowLabel == "Helium Apps")
        #expect(RootItem.app(apps[3]).rowLabel == "Application")
    }

    @Test func twoAppsShownUnderOneNameInOneFolderAreToldApartByTheirFiles() {
        let siri = AppEntry(name: "Siri", url: URL(fileURLWithPath: "/System/Applications/Siri.app"))
        let siriAI = AppEntry(name: "Siri", url: URL(fileURLWithPath: "/System/Applications/Siri AI.app"))
        let apps = AppEntry.distinct([siri, siriAI], identifier: { $0.lastPathComponent }, folderName: { _ in "Applications" })
        #expect(apps.map(\.origin) == ["Siri", "Siri AI"])
    }

    @Test func appsWithNoIdentifierAreToldApartByWhereTheyAre() {
        let first = AppEntry(name: "Tool", url: URL(fileURLWithPath: "/Applications/Tool.app"))
        let second = AppEntry(name: "Tool", url: URL(fileURLWithPath: "/Applications/Suite/Tool.app"))
        #expect(AppEntry.distinct([first, second], identifier: { _ in nil }, folderName: { _ in "x" }).count == 2)
        #expect(AppEntry.distinct([first, first], identifier: { _ in nil }, folderName: { _ in "x" }).count == 1)
    }

    @MainActor @Test func aFolderMadeLaterIsWatchedWithoutARelaunch() throws {
        let root = try applications(["Notes.app"])
        defer { try? FileManager.default.removeItem(at: root) }
        let watcher = AppFolderWatcher { /* nothing to reload */ }
        let before = watcher.watched
        watcher.watch(AppEntry.folders(in: [root.path]))
        #expect(watcher.watched.subtracting(before) == [root.path])

        try FileManager.default.createDirectory(at: root.appendingPathComponent("Helium Apps.localized/PairDrop.app"), withIntermediateDirectories: true)
        watcher.watch(AppEntry.folders(in: [root.path]))
        #expect(watcher.watched.subtracting(before) == [root.path, root.appendingPathComponent("Helium Apps.localized").path])
        watcher.watch(AppEntry.folders(in: [root.path]))
        #expect(watcher.watched.subtracting(before).count == 2, "a folder already watched is not watched twice")
    }

    @MainActor @Test func aFolderDeletedAndMadeAgainIsWatchedAgain() throws {
        let root = try applications(["Notes.app"])
        defer { try? FileManager.default.removeItem(at: root) }
        let watcher = AppFolderWatcher { /* nothing to reload */ }
        watcher.watch(AppEntry.folders(in: [root.path]))
        let first = try #require(watcher.identity(watching: root.path))

        try FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        watcher.watch(AppEntry.folders(in: [root.path]))
        #expect(watcher.identity(watching: root.path) == FileIdentity(path: root.path))
        #expect(watcher.identity(watching: root.path) != first, "the handle on the deleted folder is let go")
        #expect(watcher.watched.contains(root.path))
    }

    @MainActor @Test func aFolderThatIsGoneIsLetGo() throws {
        let root = try applications(["Helium Apps.localized/PairDrop.app"])
        defer { try? FileManager.default.removeItem(at: root) }
        let subfolder = root.appendingPathComponent("Helium Apps.localized")
        let watcher = AppFolderWatcher { /* nothing to reload */ }
        watcher.watch(AppEntry.folders(in: [root.path]))
        #expect(watcher.watched.contains(subfolder.path))

        try FileManager.default.removeItem(at: subfolder)
        watcher.watch(AppEntry.folders(in: [root.path]))
        #expect(!watcher.watched.contains(subfolder.path))
        #expect(watcher.identity(watching: subfolder.path) == nil)
    }

    @Test func aFolderThatIsNotThereIsNothingToScan() {
        let missing = "/floe-no-such-applications-\(UUID().uuidString)"
        #expect(AppEntry.folders(in: [missing]) == [missing])
        #expect(AppEntry.scan(in: [missing]).isEmpty)
    }

    @Test func thisMacsOwnFoldersIncludeUtilities() {
        #expect(AppEntry.roots.contains("/Applications"))
        #expect(AppEntry.folders().contains("/System/Applications/Utilities"))
        #expect(AppEntry.scan().contains { $0.name == "Terminal" })
    }

    @Test func extraFoldersAndTheirImmediateSubfoldersAreScanned() throws {
        let extra = try applications([
            "CustomTool.app",
            "Nested/SubTool.app",
            "Nested/Deeper/TooDeep.app",
        ])
        defer { try? FileManager.default.removeItem(at: extra) }

        let found = AppEntry.scan(extraFolders: [extra.path])
        let names = Set(found.map(\.name))
        #expect(names.contains("CustomTool"))
        #expect(names.contains("SubTool"))
        #expect(!names.contains("TooDeep"))
    }

    @Test func overlappingRootsAreNotListedTwice() throws {
        let root = try applications(["Suite/Tool.app"])
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = root.appendingPathComponent("Suite").path

        let folders = AppEntry.folders(in: [root.path, suite])
        #expect(folders == [root.path, suite])
    }

    @MainActor @Test func watcherFollowsCustomRootsOnRefresh() throws {
        let first = try applications(["One.app"])
        let second = try applications(["Two.app"])
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }

        @MainActor final class Roots {
            var paths: [String]
            init(_ paths: [String]) {
                self.paths = paths
            }
        }
        let roots = Roots([first.path])
        let watcher = AppFolderWatcher(roots: { roots.paths }, onChange: {})
        #expect(watcher.watched == [first.path])

        roots.paths = [first.path, second.path]
        watcher.refresh()
        #expect(watcher.watched == [first.path, second.path])

        roots.paths = [second.path]
        watcher.refresh()
        #expect(watcher.watched == [second.path])
    }

    @Test func appSearchFoldersNormalizeDeduplicateAndExcludeDefaults() {
        let defaults = ["/Applications", "/System/Applications"]
        let normalized = AppSearchFolders.normalized(
            ["", "  ", "/Applications", "/Applications/", "/tmp/CustomApps/", "/tmp/CustomApps", "/tmp/Other/../CustomApps"],
            defaults: defaults
        )
        #expect(normalized == ["/tmp/CustomApps"])

        let added = AppSearchFolders.adding("/tmp/MoreApps/", to: normalized, defaults: defaults)
        #expect(added == ["/tmp/CustomApps", "/tmp/MoreApps"])
        #expect(AppSearchFolders.adding("/Applications", to: added, defaults: defaults) == added)

        let removed = AppSearchFolders.removing("/tmp/CustomApps/", from: added)
        #expect(removed == ["/tmp/MoreApps"])
        #expect(AppSearchFolders.standardize("/tmp/My Apps ") == "/tmp/My Apps ")
    }

    @MainActor @Test func watcherWatchesAncestorWhenCustomRootIsMissing() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("floe-apps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let missing = parent.appendingPathComponent("Drive/Apps")

        let watcher = AppFolderWatcher(roots: { [missing.path] }, onChange: {})
        #expect(watcher.watched == [parent.path])

        try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: true)
        watcher.refresh()
        #expect(watcher.watched == [missing.path])
    }
}
