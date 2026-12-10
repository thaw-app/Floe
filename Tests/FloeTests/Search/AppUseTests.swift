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
        try await #require(store.refreshIfStale(apps: apps, now: start)).value
        #expect(reader.paths.sorted() == ["/Applications/Never Opened.app", "/Applications/Safari.app"])
        #expect(store.uses == ["/Applications/Safari.app": AppUse(days: 3, lastUsed: Date(timeIntervalSinceReferenceDate: 0))], "an app never opened has no use")
    }

    @Test func theAppsAreReadAgainOnlyOnceTheReadingIsOld() async throws {
        let reader = Reader()
        let store = RecentAppUse(read: reader.read)
        try await #require(store.refreshIfStale(apps: apps, now: start)).value
        #expect(store.refreshIfStale(apps: apps, now: start.addingTimeInterval(RecentAppUse.lifetime - 1)) == nil)
        try await #require(store.refreshIfStale(apps: apps, now: start.addingTimeInterval(RecentAppUse.lifetime))).value
        #expect(reader.paths.count == 4)
    }

    @Test func withNoAppsListedYetTheNextCallReadsAtOnce() async throws {
        let reader = Reader()
        let store = RecentAppUse(read: reader.read)
        #expect(store.refreshIfStale(apps: [], now: start) == nil)
        try await #require(store.refreshIfStale(apps: apps, now: start.addingTimeInterval(1))).value
        #expect(reader.paths.count == 2)
    }

    @Test func aReadingUnderWayIsNotStartedTwice() async throws {
        let store = RecentAppUse(read: Reader().read)
        let first = try #require(store.refreshIfStale(apps: apps, now: start))
        #expect(store.refreshIfStale(apps: apps, now: start.addingTimeInterval(RecentAppUse.lifetime)) == nil)
        await first.value
    }

    @Test func theLaunchersSearchRanksByItsOwnReading() async throws {
        let apps = ["Calendar", "Calculator"].map { AppEntry(name: $0, url: URL(fileURLWithPath: "/Applications/\($0).app")) }
        let store = RecentAppUse { $0.lastPathComponent == "Calculator.app" ? AppUse(days: 9, lastUsed: Date()) : nil }
        let model = LauncherModel(
            settings: AppSettings(defaults: MemoryDefaults()),
            usage: UsageStore(defaults: MemoryDefaults()),
            appUse: store,
            snapshot: CatalogSnapshot(apps: apps, commands: []),
            sources: []
        )
        try await #require(store.refreshIfStale(apps: model.catalog.apps)).value
        model.query = "cal"
        let found = RootSearch.results(for: model.searchContext()).filter(\.item.isApp)
        #expect(found.map(\.item.title) == ["Calculator", "Calendar"])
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
