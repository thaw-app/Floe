//
//  PathSearchProviderTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

struct PathSearchProviderTests {
    private let home = "/Users/someone"
    /// A disk with the home folder and Downloads in it, for both path providers.
    private static let disk: @Sendable (String) -> TypedPath.Kind? = { ["/Users/someone/Downloads": .folder, "/Users/someone": .folder][$0] }
    private let provider = PathSearchProvider(home: { "/Users/someone" }, kind: disk)
    private let typed = TypedLocationSearchProvider(home: { "/Users/someone" }, kind: disk)

    private func entry(_ name: String, folder: Bool = false, lastUsed: Date? = nil) -> PathCompletion.Entry {
        PathCompletion.Entry(name: name, isFolder: folder, lastUsed: lastUsed)
    }

    /// A context whose listing answers the query, as the launcher has it once the folder was listed.
    private func context(_ query: String, folder: String, rest: String, _ state: PathListing.State, _ configure: (inout SearchContext) -> Void = { _ in }) -> SearchContext {
        var context = SearchContext(query: query)
        context.pathListing = PathListing.Answer(query: query, folder: folder, rest: rest, state: state)
        configure(&context)
        return context
    }

    /// The rows both path providers pin, as "section|id".
    private func rows(_ context: SearchContext) -> [String] {
        let pinned = RootSearch.results(for: context, providers: [typed, provider]).prefix { $0.section == PathSearchProvider.section }
        return pinned.map { "\($0.section ?? "")|\($0.id)" }
    }

    @Test func theTypedPathLeadsThenCompletions() {
        let found = rows(context("~/Downloads/", folder: "/Users/someone/Downloads", rest: "", .entries([entry("a.pdf"), entry("b", folder: true)])))
        #expect(found == ["Paths|file:/Users/someone/Downloads", "Paths|file:/Users/someone/Downloads/a.pdf", "Paths|file:/Users/someone/Downloads/b"])
    }

    @Test func anIncompletePathStillShowsTheSection() {
        let found = rows(context("~/Down", folder: home, rest: "Down", .entries([entry("Downloads", folder: true), entry("Music", folder: true)])))
        #expect(found == ["Paths|file:/Users/someone/Downloads"])
    }

    @Test func aCompletionIsAFolderOrAFileRow() throws {
        let pinned = provider.contribution(for: context("~/", folder: home, rest: "", .entries([entry("Downloads", folder: true)]))).pinned
        let row = try #require(pinned.first)
        guard case let .file(file) = row.item else {
            Issue.record("not a file row")
            return
        }
        #expect(file.url.hasDirectoryPath && file.name == "Downloads" && file.displayPath == "~")
    }

    /// A completion's icon is its kind's: drawing the entry's own icon would look inside it, and macOS asks about that
    /// for a protected folder such as Music or Pictures.
    @Test func completionsDrawTheirKindsIconNotTheirOwn() {
        let pinned = provider.contribution(for: context("~/", folder: home, rest: "", .entries([entry("a.pdf"), entry("Music", folder: true)]))).pinned
        let kinds = pinned.compactMap { row -> String? in
            guard case let .file(file) = row.item else { return nil }
            return file.iconKind
        }
        #expect(kinds == ["com.adobe.pdf", "public.folder"])
        guard case let .file(typedRow)? = typed.contribution(for: SearchContext(query: "~/Downloads")).pinned.first?.item else {
            Issue.record("no typed row")
            return
        }
        #expect(typedRow.iconKind == nil, "the folder typed in keeps its own icon")
    }

    /// A folder holding a link to a folder beside it, as a share would be, and the link's completion row, as the
    /// listing leaves a link it did not follow.
    private func unfollowedLink() throws -> (folder: String, row: RootItem) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "floe-unfollowed-\(UUID().uuidString)", directoryHint: .notDirectory).path(percentEncoded: false)
        try FileManager.default.createDirectory(atPath: folder + "/target", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: folder + "/share", withDestinationPath: "target")
        let pinned = provider.contribution(for: context(folder + "/", folder: folder, rest: "", .entries([PathCompletion.Entry(name: "share", kind: .unknown)]))).pinned
        return try (folder, #require(pinned.first).item)
    }

    /// A link Floe did not follow has a file's actions without a look at where it leads: drawing the selected row asks
    /// for its kind, and the link may lead to a share that stopped answering.
    @Test func aLinkNotFollowedHasAFilesActionsWithoutALook() throws {
        let (folder, row) = try unfollowedLink()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        var looked: [URL] = []
        #expect(SubjectKind.of(row) { looked.append($0); return .folder } == .file)
        #expect(looked.isEmpty, "where the link leads is not looked at")
        #expect(SubjectKind.of(row) == .file, "a look would find the folder it leads to")
    }

    /// A link gone since it was listed keeps its kind: looking for it would read the folder it is in, which may be a
    /// share that stopped answering, on every draw of the selected row.
    @Test func aLinkNotFollowedIsNotLookedForOnceGone() throws {
        let (folder, row) = try unfollowedLink()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try FileManager.default.removeItem(atPath: folder + "/share")
        var looked: [URL] = []
        #expect(SubjectKind.of(row) { looked.append($0); return nil } == .file, "a look for the link would find it gone")
        #expect(looked.isEmpty)
    }

    /// Only the rows shown are made: a folder of thousands would otherwise be gone through on each key.
    @Test func onlyTheRowsShownAreMade() {
        let asked = Mutex(0)
        var provider = provider
        provider.displayPath = { folder, home in
            asked.withLock { $0 += 1 }
            return FileResult.displayPath(of: folder, home: home)
        }
        let state = PathListing.State.entries((1 ... 2000).map { entry("f\($0)") })
        let pinned = provider.contribution(for: context("/x/f1", folder: "/x", rest: "f1", state)).pinned
        #expect(pinned.count == PathSearchProvider.limit)
        #expect(asked.withLock { $0 } == 1)
    }

    @Test(arguments: [true, false])
    func aDifferentCaseOnlyCountsAsAnotherNameOnCaseSensitiveDisks(caseSensitive: Bool) {
        var query = context("~/Downloads", folder: home, rest: "Downloads", .entries([entry("downloads", folder: true), entry("Downloads old", folder: true)]))
        query.pathListing?.caseSensitive = caseSensitive
        let found = rows(query)
        #expect(found.contains("Paths|file:/Users/someone/downloads") == caseSensitive)
        #expect(found.contains("Paths|file:/Users/someone/Downloads old"))
    }

    /// A link whose target is gone has no typed row, so typing its whole name keeps its completion, in any case the disk
    /// ignores.
    @Test(arguments: [("Li", true), ("li", false), ("Li", false)])
    func aBrokenLinkTypedInFullKeepsItsCompletion(typed text: String, caseSensitive: Bool) {
        var query = context("~/" + text, folder: home, rest: text, .entries([PathCompletion.Entry(name: "Li", kind: .unknown)]))
        query.pathListing?.caseSensitive = caseSensitive
        #expect(rows(query) == ["Paths|file:/Users/someone/Li"])
    }

    @Test func theTypedPathIsNotListedTwice() {
        let found = rows(context("~/Downloads", folder: home, rest: "Downloads", .entries([entry("Downloads", folder: true), entry("Downloads old", folder: true)])))
        #expect(found == ["Paths|file:/Users/someone/Downloads", "Paths|file:/Users/someone/Downloads old"])
    }

    @Test func completionsRankByFloeUseThenSpotlightThenName() {
        let yesterday = Date().addingTimeInterval(-86400)
        let state = PathListing.State.entries([entry("a.txt"), entry("b.txt"), entry("c.txt", lastUsed: yesterday)])
        let found = rows(context("~/", folder: home, rest: "", state) { context in
            context.frecency = { $0 == "file:/Users/someone/b.txt" ? 3 : 0 }
        })
        #expect(found == ["Paths|file:/Users/someone", "Paths|file:/Users/someone/b.txt", "Paths|file:/Users/someone/c.txt", "Paths|file:/Users/someone/a.txt"])
    }

    /// Any use in Floe comes before use elsewhere, however lately the other was opened.
    @Test func aLittleFloeUseBeatsRecentUseElsewhere() {
        let state = PathListing.State.entries([entry("a.txt", lastUsed: Date()), entry("b.txt")])
        let found = rows(context("~/", folder: home, rest: "", state) { context in
            context.frecency = { $0 == "file:/Users/someone/b.txt" ? 0.25 : 0 }
        })
        #expect(found == ["Paths|file:/Users/someone", "Paths|file:/Users/someone/b.txt", "Paths|file:/Users/someone/a.txt"])
    }

    @Test func atMostEightCompletions() {
        let state = PathListing.State.entries((1 ... 20).map { entry("f\($0)") })
        #expect(provider.contribution(for: context("/x/f", folder: "/x", rest: "f", state)).pinned.count == PathSearchProvider.limit)
    }

    @Test func aListingForAnotherQueryIsIgnored() {
        var context = SearchContext(query: "~/Doc")
        context.pathListing = PathListing.Answer(query: "~/De", folder: home, rest: "De", state: .entries([entry("Desktop", folder: true), entry("Documents", folder: true)]))
        #expect(provider.contribution(for: context).pinned.isEmpty)
    }

    @Test(arguments: [false, true])
    func anAreaWithoutAccessShowsOneRow(refused: Bool) throws {
        let pinned = provider.contribution(for: context("~/Desktop/in", folder: "/Users/someone/Desktop", rest: "in", .needsAccess(.homeFolders, refused: refused))).pinned
        #expect(pinned.map(\.id) == ["path-access:homeFolders"])
        let row = try #require(pinned.first)
        #expect(row.section == PathSearchProvider.section)
        #expect(row.item.title == (refused
                ? "Floe can't read Desktop, Documents and Downloads. Allow it in System Settings"
                : "Allow access to Desktop, Documents and Downloads to complete paths here"))
    }

    @Test(arguments: ["gh ~/x", "1+1"])
    func aKeywordOrCalculationKeepsTheTop(query: String) {
        let github = Quicklink(name: "GitHub", keyword: "gh", url: "https://github.com/search?q={query}")
        var context = context(query, folder: home, rest: "x", .entries([entry("x")])) { $0.quicklinks = [github] }
        context.calculation = Calculator.shared.evaluatePreview(query).map { CalculatorRow(expression: query, preview: $0) }
        #expect(provider.contribution(for: context).pinned.isEmpty)
    }

    @Test func aScriptThatTakesTheTextKeepsTheTop() {
        let script = ScriptCommand(
            file: URL(fileURLWithPath: "/tmp/home.sh"), title: "/Users/someone/x", packageName: nil, mode: .silent,
            needsConfirmation: false, icon: nil, arguments: []
        )
        let context = context("/Users/someone/x y", folder: home, rest: "x y", .entries([entry("x y.txt")])) { $0.scripts = [script] }
        #expect(provider.contribution(for: context).pinned.isEmpty)
    }

    @Test func theTypedPathRowIsUnderPaths() {
        let pinned = typed.contribution(for: SearchContext(query: "~/Downloads")).pinned
        #expect(pinned.map(\.section) == [PathSearchProvider.section])
    }

    @Test func theRootSearchAsksThePathProviderOnceAfterTheTypedPath() throws {
        #expect(RootSearch.providers.count { $0 is PathSearchProvider } == 1)
        let path = try #require(RootSearch.providers.firstIndex { $0 is PathSearchProvider })
        let typed = try #require(RootSearch.providers.firstIndex { $0 is TypedLocationSearchProvider })
        #expect(path == typed + 1)
        #expect(RootSearch.providers[path] is any LateSearchProvider)
    }
}
