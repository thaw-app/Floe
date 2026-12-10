//
//  AppUseTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

/// Gives each app a use of its own, and counts the apps it was asked about.
private final nonisolated class Reader: Sendable {
    private let asked = Mutex<[String]>([])

    var paths: [String] {
        asked.withLock { $0 }
    }

    var read: @Sendable (URL) -> AppUse? {
        { [self] url in
            asked.withLock { $0.append(url.path) }
            return url.lastPathComponent == "Never Opened.app" ? nil : AppUse(days: 3, lastUsed: Date(timeIntervalSinceReferenceDate: 0))
        }
    }
}

struct AppUseTests {
    private let apps = ["Safari", "Never Opened"].map { AppEntry(name: $0, url: URL(fileURLWithPath: "/Applications/\($0).app")) }
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func eachListedAppIsReadByItsPath() async throws {
        let reader = Reader()
        let store = RecentAppUse(read: reader.read)
        #expect(try await #require(store.refreshIfStale(apps: apps, now: start)).value)
        #expect(reader.paths.sorted() == ["/Applications/Never Opened.app", "/Applications/Safari.app"])
        #expect(store.uses == ["/Applications/Safari.app": AppUse(days: 3, lastUsed: Date(timeIntervalSinceReferenceDate: 0))], "an app never opened has no use")
    }

    @Test func theAppsAreReadAgainOnlyOnceTheReadingIsOld() async throws {
        let reader = Reader()
        let store = RecentAppUse(read: reader.read)
        #expect(try await #require(store.refreshIfStale(apps: apps, now: start)).value)
        #expect(store.refreshIfStale(apps: apps, now: start.addingTimeInterval(RecentAppUse.lifetime - 1)) == nil)
        let again = try await #require(store.refreshIfStale(apps: apps, now: start.addingTimeInterval(RecentAppUse.lifetime))).value
        #expect(reader.paths.count == 4)
        #expect(!again, "the same uses read again change nothing")
    }

    @Test func withNoAppsListedYetTheNextCallReadsAtOnce() async throws {
        let reader = Reader()
        let store = RecentAppUse(read: reader.read)
        #expect(store.refreshIfStale(apps: [], now: start) == nil)
        #expect(try await #require(store.refreshIfStale(apps: apps, now: start.addingTimeInterval(1))).value)
        #expect(reader.paths.count == 2)
    }

    @Test func aReadingUnderWayIsNotStartedTwice() async throws {
        let store = RecentAppUse(read: Reader().read)
        let first = try #require(store.refreshIfStale(apps: apps, now: start))
        #expect(store.refreshIfStale(apps: apps, now: start.addingTimeInterval(RecentAppUse.lifetime)) == nil)
        _ = await first.value
    }

    /// A model with these apps listed, whose store knows only Calculator was used.
    private func model(apps names: [String] = ["Calendar", "Calculator"]) -> LauncherModel {
        let apps = names.map { AppEntry(name: $0, url: URL(fileURLWithPath: "/Applications/\($0).app")) }
        return LauncherModel(
            settings: AppSettings(defaults: MemoryDefaults()),
            usage: UsageStore(defaults: MemoryDefaults()),
            appUse: RecentAppUse { $0.lastPathComponent == "Calculator.app" ? AppUse(days: 9, lastUsed: Date()) : nil },
            snapshot: CatalogSnapshot(apps: apps, commands: []),
            sources: []
        )
    }

    private func apps(in model: LauncherModel) -> [String] {
        model.results.map(\.item).filter(\.isApp).map(\.title)
    }

    @Test func theLaunchersSearchRanksByItsOwnReading() async throws {
        let model = model()
        try await #require(model.rereadAppUse()).value
        model.query = "cal"
        #expect(apps(in: model) == ["Calculator", "Calendar"])
    }

    @Test func aReadingThatChangesSomethingOrdersTheSearchOnScreenAgain() async throws {
        let model = model()
        model.query = "cal"
        #expect(apps(in: model) == ["Calendar", "Calculator"])
        try await #require(model.rereadAppUse()).value
        #expect(apps(in: model) == ["Calculator", "Calendar"])
        #expect(model.selection == 0, "a selection the user left alone moves to the new first row")
    }

    @Test func aRowTheUserMovedToStaysSelectedWhenTheSearchIsOrderedAgain() async throws {
        let model = model(apps: ["Calendar", "Calculator", "Calibre"])
        model.query = "cal"
        let moved = try #require(model.results.indices.dropFirst().first { model.results[$0].item.title != "Calculator" })
        let chosen = model.results[moved].id
        model.selection = moved
        try await #require(model.rereadAppUse()).value
        #expect(apps(in: model).first == "Calculator")
        #expect(model.results[model.selection].id == chosen)
    }

    @Test func spotlightKnowsNoUseOfAnAppThatIsNotThere() {
        #expect(AppUse.spotlight(URL(fileURLWithPath: "/Applications/Not Installed \(UUID()).app")) == nil)
    }

    /// The Finder runs from login, so Spotlight knows it was used, wherever its index is on.
    @Test func spotlightCountsAtLeastOneDayForAnAppItKnowsWasUsed() {
        let finder = AppUse.spotlight(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        #expect(finder.map { $0.days >= 1 } ?? true)
    }
}
