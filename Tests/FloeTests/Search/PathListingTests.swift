//
//  PathListingTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

/// The folders a listing was asked for, and whether any was asked on the main thread.
private nonisolated final class Calls: Sendable {
    let folders = Mutex<[String]>([])
    let onMain = Mutex(false)

    func record(_ folder: String) {
        folders.withLock { $0.append(folder) }
        if Thread.isMainThread {
            onMain.withLock { $0 = true }
        }
    }
}

@MainActor
struct PathListingTests {
    private let home = "/Users/me"
    private let desktop = PathCompletion.Entry(name: "Desktop", isFolder: true)

    /// The volume's case is the fake disk's too: asking the real one about a made-up path would answer for this Mac.
    private func listing(asked: Bool = true, calls: Calls = Calls(), disk: [String: [PathCompletion.Entry]] = [:], caseSensitive: Bool = true) -> PathListing {
        PathListing(home: { [home] in home }, asked: { _ in asked }, list: { folder in
            calls.record(folder)
            return disk[folder]
        }, caseSensitive: { _ in caseSensitive }, lastUsed: { _, _ in [:] }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) }, now: { Date(timeIntervalSince1970: 0) })
    }

    private func answer(_ late: PathListing, for query: String) async -> PathListing.Answer? {
        late.start(SearchContext(query: query)) {
            // Read once settled.
        }
        await late.settled()
        var context = SearchContext(query: query)
        late.answer(into: &context)
        return context.pathListing
    }

    @Test func aParentAfterALinkListsTheTargetsParent() async throws {
        let disk = FileManager.default
        let root = disk.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let work = root.appendingPathComponent("work", isDirectory: true)
        try disk.createDirectory(at: work.appendingPathComponent("nested"), withIntermediateDirectories: true)
        defer { try? disk.removeItem(at: root) }
        try disk.createSymbolicLink(atPath: root.path + "/alias", withDestinationPath: "work/nested")
        try Data().write(to: work.appendingPathComponent("report"))
        let late = PathListing(home: { root.path }, lastUsed: { _, _ in [:] })
        let found = try #require(await answer(late, for: "~/alias/../rep"))
        let parent = URL(filePath: found.folder, directoryHint: .isDirectory)
        #expect(parent.resolvingSymlinksInPath() == work.resolvingSymlinksInPath())
        var context = SearchContext(query: found.query)
        late.answer(into: &context)
        let row = try #require(PathSearchProvider().contribution(for: context).pinned.first)
        guard case let .file(file) = row.item else {
            Issue.record("Missing file completion")
            return
        }
        let query = try #require(context.pathQuery)
        #expect(PathCompletion.completion(of: query, with: file) == found.folder + "/report")
        let exact = "~/alias/../report"
        _ = await answer(late, for: exact)
        var typed = SearchContext(query: exact)
        late.answer(into: &typed)
        #expect(TypedLocationSearchProvider().contribution(for: typed).pinned.first?.id == row.id)
        #expect(PathSearchProvider().contribution(for: typed).pinned.isEmpty)
        let ordinary = await answer(late, for: "~/work/nested/../rep")
        #expect(ordinary?.folder == found.folder)
        let address = root.absoluteString + "alias/../rep"
        _ = await answer(late, for: address)
        #expect(PathCompletion.completion(of: late.pathQuery(address), with: file) == file.url.absoluteString)
    }

    /// A final `..` leads where `../` does: up from the link's target, not from the folder the link is in.
    @Test func aFinalParentAfterALinkIsTheTargetsParent() async throws {
        let disk = FileManager.default
        let root = disk.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let work = root.appendingPathComponent("work", isDirectory: true)
        try disk.createDirectory(at: work.appendingPathComponent("nested"), withIntermediateDirectories: true)
        defer { try? disk.removeItem(at: root) }
        try disk.createSymbolicLink(atPath: root.path + "/alias", withDestinationPath: "work/nested")
        let late = PathListing(home: { root.path }, lastUsed: { _, _ in [:] })
        let query = "~/alias/.."
        let found = try #require(await answer(late, for: query))
        #expect(URL(filePath: found.folder, directoryHint: .isDirectory).resolvingSymlinksInPath() == work.resolvingSymlinksInPath())
        var context = SearchContext(query: query)
        late.answer(into: &context)
        guard case let .file(file)? = TypedLocationSearchProvider(home: { root.path }).contribution(for: context).pinned.first?.item else {
            Issue.record("no typed row")
            return
        }
        #expect(file.url.resolvingSymlinksInPath() == work.resolvingSymlinksInPath())
    }

    @Test func aParentComponentWaitsForAccessToTheFolderBeforeIt() async {
        let calls = Calls()
        let late = listing(asked: false, calls: calls)
        let query = "~/Desktop/../rep"
        late.start(SearchContext(query: query)) {}
        #expect(late.pathQuery(query).isEmpty)
        await late.settled()
        #expect(late.answer?.state == .needsAccess(.homeFolders, refused: false))
        #expect(late.pathQuery(query).isEmpty)
        #expect(calls.folders.withLock { $0.isEmpty })
    }

    /// A parent the disk cannot resolve, after a folder that is not there, names nothing to open. Removing the component
    /// from the text would make a row for /tmp, which is not what was typed.
    @Test func aParentComponentTheDiskCannotResolveHasNoTypedRow() async {
        let query = "/floe-no-such-folder/../tmp"
        let late = listing()
        late.start(SearchContext(query: query)) {}
        await late.settled()
        #expect(late.answer?.state == .entries([]))
        var context = SearchContext(query: query)
        late.answer(into: &context)
        #expect(context.pathQuery?.isEmpty == true)
        let typed = TypedLocationSearchProvider(home: { "/Users/me" }, kind: { _ in .folder })
        #expect(typed.contribution(for: context).pinned.isEmpty)
    }

    @Test func listsTheFolderAndAnswersForItsQuery() async {
        let late = listing(disk: [home: [desktop]])
        let found = await answer(late, for: "~/De")
        #expect(found == PathListing.Answer(query: "~/De", folder: home, rest: "De", state: .entries([desktop])))
    }

    @Test func aFolderOnACaseInsensitiveVolumeSaysSo() async {
        let found = await answer(listing(disk: [home: [desktop]], caseSensitive: false), for: "~/De")
        #expect(found?.caseSensitive == false)
    }

    @Test func anUnaskedAreaIsNotRead() async {
        let calls = Calls()
        let late = listing(asked: false, calls: calls, disk: ["/Users/me/Desktop": [desktop]])
        let found = await answer(late, for: "~/Desktop/in")
        #expect(found?.state == .needsAccess(.homeFolders, refused: false))
        #expect(calls.folders.withLock { $0 }.isEmpty)
    }

    @Test func anAskedAreaThatCannotBeReadIsRefused() async {
        let found = await answer(listing(), for: "~/Desktop/in")
        #expect(found?.state == .needsAccess(.homeFolders, refused: true))
    }

    @Test func aMissingFolderOutsideAnyAreaAnswersNoEntries() async {
        let found = await answer(listing(), for: "/nope/x")
        #expect(found?.state == .entries([]))
    }

    @Test func listingRunsOffTheMainThreadAndIsCached() async {
        let calls = Calls()
        let late = listing(calls: calls, disk: [home: [desktop]])
        _ = await answer(late, for: "~/De")
        let again = await answer(late, for: "~/Doc")
        #expect(again?.rest == "Doc")
        #expect(calls.folders.withLock { $0 } == [home])
        #expect(!calls.onMain.withLock { $0 })

        late.forget()
        _ = await answer(late, for: "~/D")
        #expect(calls.folders.withLock { $0 } == [home, home])
    }

    @Test func textThatIsNoPathAnswersNothingAndShowsNoProgress() async {
        let late = listing(disk: [home: [desktop]])
        _ = await answer(late, for: "~/De")
        let found = await answer(late, for: "Desk")
        #expect(found == nil)
        #expect(!late.showsProgress)
    }

    @Test func showsProgressWhileListing() async {
        let late = listing(disk: [home: [desktop]])
        late.start(SearchContext(query: "~/De")) {
            // Read below.
        }
        #expect(late.showsProgress)
        await late.settled()
        #expect(!late.showsProgress)
    }

    @Test(arguments: [("/Users/me/Desktop", true), ("/Users/me/Documents/a/b", true), ("/Users/me/Downloads", true), ("/Users/me/Desktops", false), ("/Users/me", false)])
    func homeFoldersArea(path: String, inside: Bool) {
        #expect((ProtectedArea.area(containing: path, home: home) == .homeFolders) == inside)
    }
}

/// A listing that waits until the test lets it go, as a slow disk or a share that stopped answering would.
private nonisolated final class Gate: Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func wait() {
        semaphore.wait()
    }

    func open() {
        semaphore.signal()
    }
}

@MainActor
struct PathListingRaceTests {
    private let home = "/Users/me"
    private let desktop = PathCompletion.Entry(name: "Desktop", isFolder: true)

    @Test func aListingInFlightNeverReadsAnUnaskedArea() async {
        let calls = Calls()
        let gate = Gate()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in false }, list: { folder in
            calls.record(folder)
            if folder == "/Users/me" {
                gate.wait()
            }
            return []
        }, lastUsed: { _, _ in [:] }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) })
        late.start(SearchContext(query: "~/")) {}
        for _ in 0 ..< 100 where calls.folders.withLock({ $0.isEmpty }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        late.start(SearchContext(query: "~/Desktop/")) {}
        await late.settled()
        #expect(late.answer?.state == .needsAccess(.homeFolders, refused: false))
        gate.open()
        await late.settled(in: home)
        #expect(calls.folders.withLock { $0 } == [home])
        #expect(late.answer?.state == .needsAccess(.homeFolders, refused: false))
    }

    @Test func aHungListingDoesNotHoldUpTheNext() async {
        let gate = Gate()
        let calls = Calls()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { [home, desktop] folder in
            calls.record(folder)
            if folder == "/hung" {
                gate.wait()
            }
            return folder == home ? [desktop] : []
        }, lastUsed: { _, _ in [:] }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) })
        late.start(SearchContext(query: "/hung/x")) {}
        // The share is being read before the next path is typed.
        for _ in 0 ..< 100 where calls.folders.withLock({ $0.isEmpty }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        late.start(SearchContext(query: "~/De")) {}
        await late.settled()
        #expect(late.answer?.state == .entries([desktop]))
        #expect(!late.showsProgress)
        gate.open()
    }

    /// More shares stopped answering than Swift's tasks have threads to share: the next listing still gets one.
    @Test func moreHungListingsThanSharedThreadsDoNotHoldUpTheNext() async {
        let gate = Gate()
        let hung = ProcessInfo.processInfo.activeProcessorCount + 1
        let calls = Calls()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { [home, desktop] folder in
            calls.record(folder)
            if folder.hasPrefix("/hung") {
                gate.wait()
            }
            return folder == home ? [desktop] : []
        }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil })
        for share in 0 ..< hung {
            late.start(SearchContext(query: "/hung\(share)/x")) {}
        }
        for _ in 0 ..< 1000 where calls.folders.withLock({ $0.count }) < hung {
            try? await Task.sleep(for: .milliseconds(5))
        }
        // Every read is stuck before the next listing starts, or the test would show nothing about them: with fewer,
        // it fails and lets the ones that started go.
        let started = calls.folders.withLock { $0.count }
        guard started >= hung else {
            Issue.record("only \(started) of \(hung) reads started")
            for _ in 0 ..< hung {
                gate.open()
            }
            return
        }
        late.start(SearchContext(query: "~/De")) {}
        await late.settled()
        #expect(late.answer?.state == .entries([desktop]))
        for _ in 0 ..< hung {
            gate.open()
        }
    }

    @Test func aListingThatEndsAlwaysTellsTheLauncherSoTheSpinnerStops() async {
        let gate = Gate()
        // The clock stands still, so the home folder's listing stays kept however slow the run is.
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { [home, desktop] folder in
            if folder == "/slow" {
                gate.wait()
            }
            return folder == home ? [desktop] : []
        }, lastUsed: { _, _ in [:] }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) }, now: { Date(timeIntervalSince1970: 0) })
        late.start(SearchContext(query: "~/D")) {}
        await late.settled()
        var changes = 0
        late.start(SearchContext(query: "/slow/x")) { changes += 1 }
        try? await Task.sleep(for: .milliseconds(50))
        late.start(SearchContext(query: "~/De")) { changes += 1 }
        #expect(!late.showsProgress)
        let before = changes
        gate.open()
        for _ in 0 ..< 50 where changes == before {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(changes == before + 1)
    }

    /// A listing forgotten while under way ends after the next one for its folder started: it neither shows its
    /// entries nor stops the progress of the next, whose own entries show once it ends.
    @Test func aListingFromBeforeForgetIsNotKept() async {
        let first = Gate()
        let second = Gate()
        let calls = Calls()
        let old = PathCompletion.Entry(name: "old", isFolder: false)
        let new = PathCompletion.Entry(name: "new", isFolder: false)
        // Each read says it began, so the test waits for the read itself.
        let (reads, began) = AsyncStream.makeStream(of: Void.self)
        var read = reads.makeAsyncIterator()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { folder in
            calls.record(folder)
            began.yield()
            if calls.folders.withLock({ $0.count }) == 1 {
                first.wait()
                return [old]
            }
            second.wait()
            return [new]
        }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil })
        late.start(SearchContext(query: "/x/a")) {}
        // The folder is being read when the listings are forgotten: one forgotten before it reads reads nothing.
        await read.next(isolation: #isolation)
        late.forget()
        late.start(SearchContext(query: "/x/a")) {}
        first.open()
        // The next listing reads once the forgotten one has ended, so its end was dealt with by now.
        await read.next(isolation: #isolation)
        #expect(calls.folders.withLock { $0 } == ["/x", "/x"])
        #expect(late.answer == nil)
        #expect(late.showsProgress)
        second.open()
        await late.settled()
        #expect(late.answer?.state == .entries([new]))
        #expect(!late.showsProgress)
    }

    /// Access given to one area forgets every listing, a share's that stopped answering too. Coming back to the share
    /// waits for its read rather than starting a second one beside it, and reads it again once that one ends.
    @Test func aForgottenReadIsNotStartedAgainWhileItHangs() async {
        let gate = Gate()
        let calls = Calls()
        let (reads, began) = AsyncStream.makeStream(of: Void.self)
        var read = reads.makeAsyncIterator()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { folder in
            calls.record(folder)
            began.yield()
            if calls.folders.withLock({ $0.count }) == 1 {
                gate.wait()
            }
            return []
        }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil })
        late.start(SearchContext(query: "/hung/x")) {}
        // The share is being read when the listings are forgotten.
        await read.next(isolation: #isolation)
        late.forget()
        late.start(SearchContext(query: "/hung/x")) {}
        try? await Task.sleep(for: .milliseconds(50))
        #expect(calls.folders.withLock { $0 } == ["/hung"])
        #expect(late.isListing)
        gate.open()
        await late.settled()
        #expect(calls.folders.withLock { $0 } == ["/hung", "/hung"])
        #expect(late.answer?.state == .entries([]))
    }
}

@MainActor
struct PathListingAreaTests {
    @Test func fullDiskAccessIsNeverAskedOnlyRefused() async {
        let late = PathListing(home: { "/Users/me" }, list: { _ in nil }, lastUsed: { _, _ in [:] }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) })
        late.start(SearchContext(query: "~/Library/Mail/x")) {
            // Read once settled.
        }
        await late.settled()
        #expect(late.answer?.state == .needsAccess(.fullDiskAccess, refused: true))
    }
}

@MainActor
struct PathListingSpotlightTests {
    @Test func entriesShowBeforeSpotlightAnswers() async {
        let gate = Gate()
        let day = Date(timeIntervalSince1970: 86400)
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "a", isFolder: false), .init(name: "b", isFolder: false)] }, lastUsed: { _, _ in
            gate.wait()
            return ["a": day]
        }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) })
        var changes = 0
        late.start(SearchContext(query: "~/")) { changes += 1 }
        await late.settled()
        #expect(late.answer?.state == .entries([.init(name: "a", isFolder: false), .init(name: "b", isFolder: false)]))
        #expect(!late.showsProgress, "Spotlight's ranking does not hold the rows back")
        gate.open()
        for _ in 0 ..< 100 where changes < 2 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(late.answer?.state == .entries([.init(name: "a", isFolder: false, lastUsed: day), .init(name: "b", isFolder: false)]))
    }

    @Test func spotlightIsNotAskedForABigFolder() async {
        let asked = Calls()
        let many = (0 ... PathCompletion.spotlightLimit).map { PathCompletion.Entry(name: "f\($0)", isFolder: false) }
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in many }, lastUsed: { folder, _ in
            asked.record(folder)
            return [:]
        }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(asked.folders.withLock { $0 }.isEmpty)
    }

    @Test func spotlightIsAskedOnceForTheFolder() async {
        let asked = Calls()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "a", isFolder: false)] }, lastUsed: { folder, _ in
            asked.record(folder)
            return [:]
        }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) }, now: { Date(timeIntervalSince1970: 0) })
        late.start(SearchContext(query: "~/a")) {}
        await late.settled()
        late.start(SearchContext(query: "~/ab")) {}
        try? await Task.sleep(for: .milliseconds(50))
        #expect(asked.folders.withLock { $0 } == ["/Users/me"])
    }
}

/// The listing asks before reading a protected folder however the path reaches it.
@MainActor
struct PathListingProtectedPathTests {
    private let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// Links are read from the disk only by the test that makes one.
    private func unasked(_ query: String, calls: Calls, readsLinks: Bool = false) async -> PathListing.State? {
        let home = home
        let late = PathListing(home: { home }, asked: { _ in false }, list: { folder in
            calls.record(folder)
            return []
        }, lastUsed: { _, _ in [:] }, area: { path, home, _ in
            readsLinks ? ProtectedArea.area(resolving: path, home: home) : ProtectedArea.area(resolving: path, home: home, volumeKind: { _ in nil }, link: { _ in nil })
        })
        late.start(SearchContext(query: query)) {}
        await late.settled()
        return late.answer?.state
    }

    @Test func aDifferentCaseStillAsks() async {
        let calls = Calls()
        #expect(await unasked("~/documents/x", calls: calls) == .needsAccess(.homeFolders, refused: false))
        #expect(calls.folders.withLock { $0 }.isEmpty)
    }

    /// Only the link is read, never where it leads.
    @Test func aLinkIntoAProtectedFolderStillAsks() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PathListingLink-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("docs").path, withDestinationPath: home + "/Documents")
        let calls = Calls()
        #expect(await unasked(folder.path + "/docs/x", calls: calls, readsLinks: true) == .needsAccess(.homeFolders, refused: false))
        #expect(calls.folders.withLock { $0 }.isEmpty)
    }
}

/// What the listing does on the main thread, what it keeps, and how long it keeps working for a path left behind.
@MainActor
struct PathListingWorkTests {
    private let home = "/Users/me"

    /// A link is read from the disk, and a share that stopped answering would hold up whoever reads it.
    @Test func linksAreFollowedOffTheMainThreadOnceForAKeptListing() async {
        let calls = Calls()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [] }, lastUsed: { _, _ in [:] }, area: { path, _, _ in
            calls.record(path)
            return nil
        }, now: { Date(timeIntervalSince1970: 0) })
        late.start(SearchContext(query: "~/D")) {}
        await late.settled()
        late.start(SearchContext(query: "~/De")) {}
        await late.settled()
        #expect(calls.folders.withLock { $0 } == [home])
        #expect(!calls.onMain.withLock { $0 })
    }

    /// Spotlight is asked about the folder's own entries, not about everything under it.
    @Test func spotlightIsAskedAboutTheListedEntriesOnly() async {
        let asked = Mutex<[String]>([])
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "a", isFolder: false), .init(name: "b", isFolder: true)] }, lastUsed: { _, entries in
            asked.withLock { $0 = entries.map(\.name) }
            return [:]
        }, area: { _, _, _ in nil })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        for _ in 0 ..< 100 where asked.withLock({ $0.isEmpty }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(asked.withLock { $0 } == ["a", "b"])
    }

    @Test func aRankingIsStoppedOnceThePathMovesOn() async {
        let started = Mutex(false)
        let stopped = Mutex(false)
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "a", isFolder: false)] }, lastUsed: { folder, _ in
            guard folder == "/Users/me" else { return [:] }
            started.withLock { $0 = true }
            // Long enough for a busy test run; the ranking is stopped well before.
            let end = Date().addingTimeInterval(60)
            while !Task.isCancelled, Date() < end {
                usleep(1000)
            }
            stopped.withLock { $0 = Task.isCancelled }
            return [:]
        }, area: { _, _, _ in nil })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        for _ in 0 ..< 200 where !started.withLock({ $0 }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        late.start(SearchContext(query: "/tmp/")) {}
        for _ in 0 ..< 12000 where !stopped.withLock({ $0 }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(stopped.withLock { $0 })
    }

    /// The launcher stays running: once no path is typed, as after it closes and is trimmed, no listing is held.
    @Test func noListingIsKeptOnceNoPathIsTyped() async {
        let calls = Calls()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { folder in
            calls.record(folder)
            return (0 ..< 5000).map { .init(name: "f\($0)", isFolder: false) }
        }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil })
        late.start(SearchContext(query: "~/f")) {}
        await late.settled()
        late.start(SearchContext(query: "")) {}
        late.start(SearchContext(query: "~/f1")) {}
        await late.settled()
        #expect(calls.folders.withLock { $0 } == [home, home])
    }

    @Test func aListingThatEndsOnceNoPathIsTypedIsNotKept() async {
        let gate = Gate()
        let calls = Calls()
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { folder in
            calls.record(folder)
            if calls.folders.withLock({ $0.count }) == 1 {
                gate.wait()
            }
            return []
        }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil })
        late.start(SearchContext(query: "~/f")) {}
        for _ in 0 ..< 100 where calls.folders.withLock({ $0.isEmpty }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        late.start(SearchContext(query: "")) {}
        gate.open()
        await late.settled(in: home)
        late.start(SearchContext(query: "~/f")) {}
        await late.settled()
        #expect(calls.folders.withLock { $0 } == [home, home])
    }
}

/// Spotlight's ranking of a kept listing, across moving to another folder and back.
@MainActor
struct PathListingRankingTests {
    private let day = Date(timeIntervalSince1970: 86400)

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 2000 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func aSlowListingDoesNotEvictTheDisplayedRanking() async {
        let listing = Gate()
        let ranking = Gate()
        var clock = Date(timeIntervalSince1970: 0)
        let late = PathListing(list: { folder in
            if folder == "/slow" {
                listing.wait()
            }
            return [.init(name: "a", isFolder: false)]
        }, lastUsed: { [day] _, _ in
            ranking.wait()
            return ["a": day]
        }, area: { _, _, _ in nil }, now: { clock })
        late.start(SearchContext(query: "/slow/")) {}
        late.start(SearchContext(query: "/current/")) {}
        await late.settled()
        clock += PathListing.cacheLifetime + 1
        listing.open()
        await late.settled(in: "/slow")
        ranking.open()
        let dated = PathListing.State.entries([.init(name: "a", isFolder: false, lastUsed: day)])
        await waitUntil { late.answer?.state == dated }
        #expect(late.answer?.state == dated)
    }

    /// A ranking stopped by moving away starts again on coming back while the listing is kept.
    @Test func aStoppedRankingResumesOnComingBack() async {
        // A clock that stands still: the listing stays kept however slow the run is.
        let clock = Date(timeIntervalSince1970: 0)
        let asked = Mutex(0)
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "a", isFolder: false)] }, lastUsed: { [day] folder, _ in
            guard folder == "/Users/me" else { return [:] }
            let first = asked.withLock { count in
                count += 1
                return count == 1
            }
            if first {
                let end = Date().addingTimeInterval(60)
                while !Task.isCancelled, Date() < end {
                    usleep(1000)
                }
                return [:]
            }
            return ["a": day]
        }, area: { _, _, _ in nil }, now: { clock })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        await waitUntil { asked.withLock { $0 } == 1 }
        late.start(SearchContext(query: "/tmp/")) {}
        await late.settled()
        late.start(SearchContext(query: "~/a")) {}
        await waitUntil { late.answer?.state == .entries([.init(name: "a", isFolder: false, lastUsed: day)]) }
        #expect(late.answer?.state == .entries([.init(name: "a", isFolder: false, lastUsed: day)]))
        #expect(asked.withLock { $0 } == 2)
    }

    /// A ranking that finished is kept with the listing: coming back does not ask Spotlight again.
    @Test func aFinishedRankingIsNotAskedForAgain() async {
        // A clock that stands still: the listing stays kept however slow the run is.
        let clock = Date(timeIntervalSince1970: 0)
        let asked = Mutex(0)
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "a", isFolder: false)] }, lastUsed: { [day] folder, _ in
            guard folder == "/Users/me" else { return [:] }
            asked.withLock { $0 += 1 }
            return ["a": day]
        }, area: { _, _, _ in nil }, now: { clock })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        await waitUntil { late.answer?.state == .entries([.init(name: "a", isFolder: false, lastUsed: day)]) }
        late.start(SearchContext(query: "/tmp/")) {}
        await late.settled()
        late.start(SearchContext(query: "~/a")) {}
        try? await Task.sleep(for: .milliseconds(50))
        #expect(asked.withLock { $0 } == 1)
        #expect(late.answer?.state == .entries([.init(name: "a", isFolder: false, lastUsed: day)]))
    }

    /// An answer for an older listing of the folder leaves the newer ranking where it can still be stopped.
    @Test func anOlderAnswerKeepsTheNewerRankingStoppable() async {
        let stopped = Mutex(false)
        let calls = Mutex(0)
        var clock = Date(timeIntervalSince1970: 0)
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "a", isFolder: false)] }, lastUsed: { folder, _ in
            guard folder == "/Users/me", calls.withLock({ count in
                count += 1
                return count
            }) == 2 else { return [:] }
            let end = Date().addingTimeInterval(60)
            while !Task.isCancelled, Date() < end {
                usleep(1000)
            }
            stopped.withLock { $0 = Task.isCancelled }
            return [:]
        }, area: { _, _, _ in nil }, now: { clock })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        await waitUntil { calls.withLock { $0 } == 1 }
        clock += PathListing.cacheLifetime + 1
        late.start(SearchContext(query: "~/a")) {}
        await late.settled()
        await waitUntil { calls.withLock { $0 } == 2 }
        // The first listing's answer, arriving now, is for listing 1; the ranking under way is listing 2's.
        late.ranked("/Users/me", used: ["a": day], serial: 1)
        late.start(SearchContext(query: "/tmp/")) {}
        await waitUntil { stopped.withLock { $0 } }
        #expect(stopped.withLock { $0 })
    }

    /// A cancelled ranking can already be waiting on the main actor when the same listing is ranked again.
    @Test func aCancelledRankingCannotUpdateTheSameListing() async {
        let gate = Gate()
        defer { gate.open() }
        let late = PathListing(home: { "/Users/me" }, list: { _ in [.init(name: "a", isFolder: false)] }, lastUsed: { _, _ in
            gate.wait()
            return [:]
        }, area: { _, _, _ in nil })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        let previous = Task { late.ranked("/Users/me", used: ["a": day], serial: 1) }
        previous.cancel()
        await previous.value
        #expect(late.answer?.state == .entries([.init(name: "a", isFolder: false)]))
    }

    /// Access was just given: what was shown for the folder before goes, until it is listed again.
    @Test func forgettingDropsTheAnswer() async {
        let late = PathListing(home: { "/Users/me" }, asked: { _ in false }, list: { _ in [] }, lastUsed: { _, _ in [:] }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) })
        late.start(SearchContext(query: "~/Desktop/")) {}
        await late.settled()
        #expect(late.answer?.state == .needsAccess(.homeFolders, refused: false))
        late.forget()
        #expect(late.answer == nil)
    }
}

@MainActor
struct PathListingAllowedAreaTests {
    /// Documents was allowed; the cloud folder a link in it leads to was not, so it is asked about before it is read.
    @Test func aLinkFromAnAllowedAreaIntoAnotherAsksFirst() async {
        let calls = Calls()
        let links = ["/Users/me/Documents/work": "/Users/me/Library/CloudStorage/Dropbox"]
        let late = PathListing(home: { "/Users/me" }, asked: { $0 == .homeFolders }, list: { folder in
            calls.record(folder)
            return []
        }, lastUsed: { _, _ in [:] }, area: { path, home, allowed in
            ProtectedArea.area(resolving: path, home: home, volumeKind: { _ in nil }, link: { links[$0] }, allows: allowed.contains)
        })
        late.start(SearchContext(query: "~/Documents/work/")) {}
        await late.settled()
        #expect(late.answer?.state == .needsAccess(.cloudStorage("Dropbox"), refused: false))
        #expect(calls.folders.withLock { $0 }.isEmpty)
    }

    /// Links that loop inside an allowed Documents cannot be opened: that is nothing to list, not access refused.
    @Test func aLoopInAnAllowedAreaListsNothingAndIsNotRefused() async {
        let links = ["/Users/me/Documents/a": "/Users/me/Documents/b", "/Users/me/Documents/b": "/Users/me/Documents/a"]
        // Opening the path fails, as it does for a loop.
        let late = PathListing(home: { "/Users/me" }, asked: { $0 == .homeFolders }, list: { _ in nil }, lastUsed: { _, _ in [:] }, area: { path, home, allowed in
            ProtectedArea.area(resolving: path, home: home, volumeKind: { _ in nil }, link: { links[$0] }, allows: allowed.contains)
        })
        late.start(SearchContext(query: "~/Documents/a/")) {}
        await late.settled()
        #expect(late.answer?.state == .entries([]))
    }

    /// A folder listed again once its listing is old shows nothing from before while it is read.
    @Test(arguments: [false, true])
    func anOldListingIsNotShownWhileTheFolderIsReadAgain(switchFolders: Bool) async {
        let gate = Gate()
        var clock = Date(timeIntervalSince1970: 0)
        let homeListings = Mutex(0)
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { folder in
            // The home folder's second listing waits, as a slow disk would.
            if folder == "/Users/me", homeListings.withLock({ count in
                count += 1
                return count
            }) == 2 {
                gate.wait()
            }
            return [.init(name: "a", isFolder: false)]
        }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil }, now: { clock })
        late.start(SearchContext(query: "~/a")) {}
        await late.settled()
        #expect(late.answer?.query == "~/a")
        clock += PathListing.cacheLifetime + 1
        if switchFolders {
            late.start(SearchContext(query: "/tmp/x")) {}
            await late.settled()
        }
        late.start(SearchContext(query: "~/a")) {}
        #expect(late.answer == nil)
        #expect(late.isListing)
        gate.open()
        await late.settled()
        #expect(homeListings.withLock { $0 } == 2)
    }
}

@MainActor
struct PathListingOrderTests {
    @Test func entriesAreKeptByNameAsFinderSortsThem() async {
        let names = ["b10", "B2", "a", "b1"]
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in names.map { .init(name: $0, isFolder: false) } }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        guard case let .entries(entries)? = late.answer?.state else {
            Issue.record("no entries")
            return
        }
        #expect(entries.map(\.name) == ["a", "b1", "B2", "b10"])
    }

    /// Spotlight's answer waits while the user browses the rows. A space typed then leaves the same query, and lets the
    /// answer show.
    @Test func aRankingHeldWhileBrowsingShowsOnAnEditThatKeepsTheQuery() async {
        let day = Date(timeIntervalSince1970: 86400)
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "Documents", isFolder: true)] }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil }, now: { Date(timeIntervalSince1970: 0) })
        late.start(SearchContext(query: "~/D")) {}
        await late.settled()
        late.holdsOrder = true
        late.ranked("/Users/me", used: ["Documents": day], serial: 1)
        #expect(late.answer?.state == .entries([.init(name: "Documents", isFolder: true)]))
        late.holdsOrder = false
        late.start(SearchContext(query: "~/D ")) {}
        #expect(late.answer?.state == .entries([.init(name: "Documents", isFolder: true, lastUsed: day)]))
    }

    /// A folder listed again once its five seconds are up asks Spotlight again; the older answer, if it comes last, is dropped.
    @Test func anOlderRankingDoesNotReplaceANewerOne() async {
        let gate = Gate()
        let asked = Mutex(0)
        let old = Date(timeIntervalSince1970: 1000)
        let new = Date(timeIntervalSince1970: 2000)
        var clock = Date(timeIntervalSince1970: 0)
        let late = PathListing(home: { "/Users/me" }, asked: { _ in true }, list: { _ in [.init(name: "a", isFolder: false)] }, lastUsed: { _, _ in
            let first = asked.withLock { count in
                count += 1
                return count == 1
            }
            if first {
                gate.wait()
                return ["a": old]
            }
            return ["a": new]
        }, area: { _, _, _ in nil }, now: { clock })
        late.start(SearchContext(query: "~/")) {}
        await late.settled()
        // The first ranking is under way, and waits, before the folder is listed again.
        for _ in 0 ..< 200 where asked.withLock({ $0 }) == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        clock += PathListing.cacheLifetime + 1
        late.start(SearchContext(query: "~/a")) {}
        await late.settled()
        for _ in 0 ..< 200 where late.answer?.state != .entries([.init(name: "a", isFolder: false, lastUsed: new)]) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(late.answer?.state == .entries([.init(name: "a", isFolder: false, lastUsed: new)]))
        gate.open()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(late.answer?.state == .entries([.init(name: "a", isFolder: false, lastUsed: new)]))
    }
}
