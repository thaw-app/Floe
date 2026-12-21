//
//  PathTabTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Synchronization
import Testing

/// Tab on a row that completes a typed path puts its name in the search, as a shell completes it.
@MainActor
struct PathTabTests {
    /// The home the root search reads, with a listing that stands in for its disk.
    private let home = FileManager.default.homeDirectoryForCurrentUser.path
    private let usage = UsageStore(defaults: MemoryDefaults())

    private func makeModel(_ entries: [PathCompletion.Entry]) -> LauncherModel {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: usage, snapshot: CatalogSnapshot(apps: [], commands: []))
        let home = home
        // The clock stands still: a listing is kept for five seconds, and a slow run takes longer than that between two keys.
        model.pathListing = PathListing(
            home: { home }, asked: { _ in true }, list: { $0 == home ? entries : nil }, lastUsed: { _, _ in [:] },
            area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) },
            now: { Date(timeIntervalSince1970: 0) }
        )
        return model
    }

    @Test func commandShiftPeriodListsHiddenFilesWhileAPathIsTyped() async throws {
        let model = makeModel([.init(name: "Notes", isFolder: true), .init(name: ".zshrc", isFolder: false)])
        var said: [String] = []
        model.panelHost.showHUD = { said.append($0) }
        let period = try commandShift(47, ".")
        #expect(!model.handleKey(period), "no path is typed")
        #expect(!model.showsHiddenFiles)

        await type("~/", in: model)
        let hidden = "file:\(home)/.zshrc"
        #expect(!model.results.contains { $0.id == hidden })
        #expect(model.handleKey(period))
        #expect(model.results.contains { $0.id == hidden })
        #expect(model.results.contains { $0.id == "file:\(home)/Notes" })
        #expect(model.handleKey(period))
        #expect(!model.results.contains { $0.id == hidden })
        #expect(said == ["Showing hidden files", "Hiding hidden files"])
    }

    @Test func commandShiftSListsATypedPathsFolderInTheNextOrderAndKeepsIt() async throws {
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        let model = LauncherModel(settings: settings, usage: usage, snapshot: CatalogSnapshot(apps: [], commands: []))
        let home = home
        let listed = Mutex(0)
        let changed = ["FloeSort b": 3.0, "FloeSort c": 2.0, "FloeSort a": 1.0]
        model.pathListing = PathListing(
            home: { home }, asked: { _ in true },
            list: { folder in
                listed.withLock { $0 += 1 }
                return folder == home ? changed.keys.map { .init(name: $0, isFolder: false) } : nil
            },
            lastUsed: { _, _ in [:] }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) }
        )
        model.pathListing.order = { sort, entries, folder in
            sort.ordered(entries, in: folder, isProtected: { _ in false }) { path in
                changed[(path as NSString).lastPathComponent].map { PathSort.Dates(modified: Date(timeIntervalSince1970: $0), created: Date(timeIntervalSince1970: -$0)) }
            }
        }
        var said: [String] = []
        model.panelHost.showHUD = { said.append($0) }
        let key = try commandShift(1, "s")
        func names() -> [String] {
            model.results.map(\.item.title).filter { $0.hasPrefix("FloeSort") }
        }
        #expect(!model.handleKey(key), "no path is typed")

        await type("~/FloeSort", in: model)
        #expect(names() == ["FloeSort a", "FloeSort b", "FloeSort c"])
        #expect(model.handleKey(key))
        await model.pathListing.settled()
        #expect(settings.pathSort == .name)
        #expect(model.handleKey(key))
        await model.pathListing.settled()
        #expect(names() == ["FloeSort b", "FloeSort c", "FloeSort a"], "the one changed last comes first")
        #expect(model.handleKey(key))
        await model.pathListing.settled()
        #expect(names() == ["FloeSort a", "FloeSort c", "FloeSort b"], "the one made last comes first")
        #expect(said == ["Sorted by name", "Sorted by date modified", "Sorted by date created"])
        #expect(listed.withLock { $0 } == 4, "the folder is listed again for each order")
    }

    private func commandShift(_ code: UInt16, _ character: String) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
            context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code
        ))
    }

    private func tab() throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48
        ))
    }

    /// Types the query and waits for its folder's listing to join the results.
    private func type(_ query: String, in model: LauncherModel) async {
        model.query = query
        await model.pathListing.settled()
    }

    /// Spotlight answers after the rows show and would put "FloeHold 9" first. `pick` chooses a row; the row it chose is
    /// the one selected once Spotlight has answered.
    private func pickThenLetSpotlightAnswer(_ pick: (LauncherModel) throws -> Void) async throws -> (picked: String?, selected: String?) {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: usage, snapshot: CatalogSnapshot(apps: [], commands: []))
        let home = home
        let names = (0 ... 9).map { "FloeHold \($0)" }
        let spotlight = DispatchSemaphore(value: 0)
        let answered = Mutex(false)
        model.pathListing = PathListing(home: { home }, asked: { _ in true }, list: { $0 == home ? names.map { .init(name: $0, isFolder: false) } : nil }, lastUsed: { _, _ in
            spotlight.wait()
            answered.withLock { $0 = true }
            return ["FloeHold 9": Date()]
        }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) })
        await type("~/FloeHold", in: model)
        try pick(model)
        let picked = model.selectedRootItem?.id
        spotlight.signal()
        for _ in 0 ..< 200 where !answered.withLock({ $0 }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        try? await Task.sleep(for: .milliseconds(100))
        return (picked, model.selectedRootItem?.id)
    }

    private func arrow(_ code: UInt16, _ character: String) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code
        ))
    }

    /// Once the selection was moved, Spotlight's answer does not reorder the rows, so Return and Tab still act on the
    /// row the user picked.
    @Test func spotlightDoesNotMoveARowTheUserPicked() async throws {
        let picked = "file:\(home)/FloeHold 7"
        let result = try await pickThenLetSpotlightAnswer { model in
            model.selection = try #require(model.results.firstIndex { $0.id == picked })
        }
        #expect(result.picked == picked)
        #expect(result.selected == picked)
    }

    /// Down then Up picks the first row on purpose: it stays the one selected.
    @Test func spotlightDoesNotReplaceAFirstRowPickedWithTheArrows() async throws {
        let result = try await pickThenLetSpotlightAnswer { model in
            _ = try model.handleKey(arrow(125, "\u{F701}"))
            _ = try model.handleKey(arrow(126, "\u{F700}"))
            #expect(model.selection == 0)
        }
        #expect(result.picked == "file:\(home)/FloeHold 0")
        #expect(result.selected == result.picked)
    }

    /// Up on the first row of a fresh query picks it as surely as Down then Up does.
    @Test func spotlightDoesNotReplaceAFirstRowKeptWithUp() async throws {
        let result = try await pickThenLetSpotlightAnswer { model in
            _ = try model.handleKey(arrow(126, "\u{F700}"))
            #expect(model.selection == 0)
        }
        #expect(result.picked == "file:\(home)/FloeHold 0")
        #expect(result.selected == result.picked)
    }

    /// The first row was picked with the arrows while the folder was still being read: the listing that then arrives
    /// leaves it selected.
    @Test func aListingThatArrivesLeavesAFirstRowPickedWithTheArrows() async throws {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: usage, snapshot: CatalogSnapshot(apps: [], commands: []))
        let home = home
        let gate = DispatchSemaphore(value: 0)
        model.pathListing = PathListing(home: { home }, asked: { _ in true }, list: { folder in
            gate.wait()
            return folder == home ? [.init(name: "FloeSlow 1", isFolder: false)] : nil
        }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil })
        model.query = "~/FloeSlow"
        _ = try model.handleKey(arrow(126, "\u{F700}"))
        let picked = try #require(model.selectedRootItem?.id)
        gate.signal()
        await model.pathListing.settled()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(model.results.contains { $0.id == "file:\(home)/FloeSlow 1" }, "the listing arrived")
        #expect(model.selectedRootItem?.id == picked)
    }

    /// Nobody picked anything: the first row follows the best match, as it does for every late answer.
    @Test func spotlightStillReordersRowsNobodyPicked() async throws {
        let result = try await pickThenLetSpotlightAnswer { _ in
            // Left on the first row.
        }
        #expect(result.selected == "file:\(home)/FloeHold 9")
    }

    /// Opening a completion counts as using it, as Tab into a folder does, so it ranks higher next time.
    @Test func aConfiguredReturnCountsTheCompletion() async throws {
        let model = makeModel([.init(name: "FloeOpened.md", isFolder: false)])
        await type("~/FloeOpe", in: model)
        let row = try #require(model.results.first { $0.id == "file:\(home)/FloeOpened.md" })
        var choices = KindActions()
        choices.defaults = [.quickLook]
        model.settings.actionChoices = [SubjectKind.file.rawValue: choices]
        model.features.actions.kindOf = { _ in .file }
        var opened = false
        model.features.actions.host.floeActions = { _ in
            [ItemAction(title: "Quick Look", symbol: "eye", id: .quickLook) { opened = true }]
        }
        model.scopeResultOpener = { _ in Issue.record("Unexpected fallback") }
        model.activate(row.item)
        #expect(opened)
        #expect(usage.pathUses[row.id]?.count == 1)
    }

    @Test func returnOnACompletionCountsAsUse() async throws {
        let model = makeModel([PathCompletion.Entry(name: "FloeOpened.md", isFolder: false)])
        var opened: [String] = []
        model.scopeResultOpener = { opened.append($0.id) }
        await type("~/FloeOpe", in: model)
        let row = try #require(model.results.first { $0.id == "file:\(home)/FloeOpened.md" })
        model.openAsFloeDoes(row.item)
        #expect(opened == [row.id])
        #expect(usage.frecency(of: row.id, pathUses: usage.pathUses) > 0)
    }

    /// A file found some other way than by completing the typed path is not counted: it is gone next time.
    @Test func returnOnAFileFoundElsewhereCountsNothing() {
        let model = makeModel([])
        model.scopeResultOpener = { _ in }
        model.query = "invoice"
        let file = FileResult(url: URL(fileURLWithPath: "\(home)/FloeElsewhere.pdf"), name: "FloeElsewhere.pdf", displayPath: "~", contentType: nil, lastUsed: nil)
        model.openAsFloeDoes(.file(file))
        #expect(usage.frecency(of: RootItem.file(file).id, pathUses: usage.pathUses) == 0)
    }

    @Test func tabOnAFolderCompletesWithASlashAndCountsAsUse() async throws {
        let model = makeModel([PathCompletion.Entry(name: "FloeTabFolder", isFolder: true)])
        await type("~/FloeTab", in: model)
        let index = try #require(model.results.firstIndex { $0.id == "file:\(home)/FloeTabFolder" })
        model.selection = index
        #expect(try model.handleRowKey(tab(), []))
        #expect(model.query == "~/FloeTabFolder/")
        #expect(usage.frecency(of: "file:\(home)/FloeTabFolder", pathUses: usage.pathUses) > 0)
    }

    /// The folders gone into and files opened from a typed path are search history: forgetting the searches in
    /// Privacy forgets them too, and the next launch reads them from the same place.
    @Test func forgettingTheSearchesForgetsWhereTabWent() async throws {
        let defaults = MemoryDefaults()
        let usage = UsageStore(defaults: defaults)
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: usage, snapshot: CatalogSnapshot(apps: [], commands: []))
        let home = home
        model.pathListing = PathListing(home: { home }, asked: { _ in true }, list: { $0 == home ? [.init(name: "FloeTabFolder", isFolder: true)] : nil }, lastUsed: { _, _ in [:] }, area: { _, _, _ in nil })
        await type("~/FloeTab", in: model)
        model.selection = try #require(model.results.firstIndex { $0.id == "file:\(home)/FloeTabFolder" })
        #expect(try model.handleRowKey(tab(), []))
        #expect(usage.records.isEmpty, "nothing joins the use kept for good")
        #expect(UsageStore(defaults: defaults).pathUses["file:\(home)/FloeTabFolder"]?.count == 1)
        // Settings forgets them in its own process, with its own store.
        UsageStore(defaults: defaults).forgetQueries()
        #expect(usage.pathUses.isEmpty)
        #expect(usage.frecency(of: "file:\(home)/FloeTabFolder", pathUses: usage.pathUses) == 0)
    }

    @Test func nothingIsKeptWhileSearchesAreNotRemembered() async throws {
        let model = makeModel([PathCompletion.Entry(name: "FloeTabFolder", isFolder: true)])
        model.settings.remembersSearches = false
        await type("~/FloeTab", in: model)
        model.selection = try #require(model.results.firstIndex { $0.id == "file:\(home)/FloeTabFolder" })
        #expect(try model.handleRowKey(tab(), []))
        #expect(model.query == "~/FloeTabFolder/")
        #expect(usage.pathUses.isEmpty)
    }

    /// The completions are ranked by their use, read once for the search.
    @Test func aCompletionGoneIntoBeforeRanksFirst() async throws {
        let model = makeModel([.init(name: "FloeRankA", isFolder: true), .init(name: "FloeRankB", isFolder: true)])
        usage.recordPathUse(of: "file:\(home)/FloeRankB")
        await type("~/FloeRank", in: model)
        let completions = model.results.filter { $0.id.hasPrefix("file:\(home)/FloeRank") }.map(\.id)
        #expect(completions == ["file:\(home)/FloeRankB", "file:\(home)/FloeRankA"])
    }

    @Test func tabOnAFileCompletesWithoutASlashAndCountsNothing() async throws {
        let model = makeModel([PathCompletion.Entry(name: "FloeTab notes.md", isFolder: false)])
        await type("~/FloeTab n", in: model)
        model.selection = try #require(model.results.firstIndex { $0.id == "file:\(home)/FloeTab notes.md" })
        #expect(try model.handleRowKey(tab(), []))
        #expect(model.query == "~/FloeTab notes.md")
        #expect(usage.pathUses.isEmpty)
    }

    @Test func tabOnAFileCompletesWithoutASlash() {
        #expect(PathCompletion.completed("~/Desk n", with: "Desk notes.md", isFolder: false) == "~/Desk notes.md")
        #expect(PathCompletion.completed("/", with: "Applications", isFolder: true) == "/Applications/")
    }

    @Test func tabInAFileAddressPercentEncodesTheName() {
        #expect(PathCompletion.completed("file:///Users/me/My", with: "My File%.txt", isFolder: false) == "file:///Users/me/My%20File%25.txt")
    }

    /// The search trims what is typed, so a name that ends in a space is written as a file address, where it is kept.
    @Test func tabOnANameEndingInASpaceKeepsTheSpace() {
        #expect(PathCompletion.completed("~/rep", with: "report ", isFolder: false, home: "/Users/me") == "file:///Users/me/report%20")
        #expect(PathCompletion.completed("~/rep", with: "report ", isFolder: true, home: "/Users/me") == "~/report /")
        #expect(PathCompletion.completed("~/rep", with: "report", isFolder: false, home: "/Users/me") == "~/report")
    }

    /// The address is completed from the folder its decoded path names, as matching read it, not from its text.
    @Test func tabInAFileAddressWithAnEncodedSlashKeepsTheFolderItMatchedIn() {
        let documents = FileResult(url: URL(fileURLWithPath: "/Users/me/Documents", isDirectory: true), name: "Documents", displayPath: "~", contentType: nil, lastUsed: nil)
        #expect(PathCompletion.completion(of: "file:///Users/me%2FDoc", with: documents, home: "/Users/me") == "file:///Users/me/Documents/")
        #expect(PathCompletion.completion(of: "file://localhost/Users/me/../me/Doc", with: documents, home: "/Users/me") == "file:///Users/me/Documents/")
    }

    @Test func tabOnTheTypedFolderItselfNeverDoublesIt() {
        let desktop = FileResult(url: URL(fileURLWithPath: "/Users/me/Desktop", isDirectory: true), name: "Desktop", displayPath: "~", contentType: nil, lastUsed: nil)
        let root = FileResult(url: URL(fileURLWithPath: "/", isDirectory: true), name: "/", displayPath: "", contentType: nil, lastUsed: nil)
        let home = FileResult(url: URL(fileURLWithPath: "/Users/me", isDirectory: true), name: "me", displayPath: "/Users", contentType: nil, lastUsed: nil)
        #expect(PathCompletion.completion(of: "~/Desktop/", with: desktop, home: "/Users/me") == nil)
        #expect(PathCompletion.completion(of: "~/Desktop", with: desktop, home: "/Users/me") == "~/Desktop/")
        #expect(PathCompletion.completion(of: "/", with: root, home: "/Users/me") == nil)
        #expect(PathCompletion.completion(of: "~/", with: home, home: "/Users/me") == nil)
        #expect(PathCompletion.completion(of: "~", with: home, home: "/Users/me") == "~/")
    }

    @Test func aFileFromAnotherFolderIsNotCompleted() {
        let elsewhere = FileResult(url: URL(fileURLWithPath: "/Users/me/Downloads/Deskjet.pdf"), name: "Deskjet.pdf", displayPath: "~/Downloads", contentType: nil, lastUsed: nil)
        #expect(PathCompletion.completion(of: "~/Desk", with: elsewhere, home: "/Users/me") == nil)
    }

    @Test func aFileRowOutsideTypedPathTextIsNotCompleted() {
        let file = FileResult(url: URL(fileURLWithPath: "/Users/me/invoice.pdf"), name: "invoice.pdf", displayPath: "~", contentType: nil, lastUsed: nil)
        #expect(PathCompletion.completion(of: "files invoice", with: file, home: "/Users/me") == nil)
        #expect(PathCompletion.completion(of: "invoice", with: file, home: "/Users/me") == nil)
        #expect(PathCompletion.completion(of: "~/inv", with: file, home: "/Users/me") == "~/invoice.pdf")
    }

    /// The environment `LauncherWindow` hands the launcher, with defaults and System Settings of the test's own.
    private func live(_ defaults: UserDefaults, opened: Opened) -> PathEnvironment {
        .live(folders: nil, defaults: defaults) { opened.urls.append($0) }
    }

    @Test func returnOnTheAccessRowSetsItsFlagThenListsAgain() async {
        let defaults = MemoryDefaults()
        let opened = Opened()
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: usage, snapshot: CatalogSnapshot(apps: [], commands: []))
        model.features.paths.environment = live(defaults, opened: opened)
        let home = home
        let drive = home + "/Library/Mobile Documents"
        let paths = model.features.paths
        model.pathListing = PathListing(home: { home }, asked: { paths.environment.asked($0) }, list: { $0 == drive ? [PathCompletion.Entry(name: "Notes", isFolder: true)] : nil }, lastUsed: { _, _ in [:] }, area: { path, home, _ in ProtectedArea.area(containing: path, home: home, volumeKind: { _ in nil }) })
        await type("~/Library/Mobile Documents/No", in: model)
        #expect(model.results.contains { $0.id == "path-access:iCloudDrive" })

        model.openScopeResult(.pathAccess(.iCloudDrive, refused: false))
        await model.pathListing.settled()
        #expect(defaults.bool(forKey: ProtectedArea.iCloudDrive.askedKey))
        #expect(model.results.contains { $0.id == "file:\(drive)/Notes" })
        #expect(opened.urls.isEmpty)
    }

    @Test func returnOnARefusedAreaOpensItsPageInSystemSettings() {
        let defaults = MemoryDefaults()
        let opened = Opened()
        let model = makeModel([])
        model.features.paths.environment = live(defaults, opened: opened)
        model.openScopeResult(.pathAccess(.networkVolume, refused: true))
        #expect(opened.urls == [ProtectedArea.networkVolume.settingsURL].compactMap(\.self))
        #expect(!defaults.bool(forKey: ProtectedArea.networkVolume.askedKey), "only asking sets the flag")
    }

    /// The home folders are asked for by the Folders permission, which keeps its own flag.
    @Test func theHomeFoldersAreLeftToTheirPermission() {
        let defaults = MemoryDefaults()
        let opened = Opened()
        let environment = live(defaults, opened: opened)
        environment.request(.homeFolders)
        environment.openSettings(.homeFolders)
        #expect(!defaults.bool(forKey: ProtectedArea.homeFolders.askedKey))
        #expect(opened.urls.isEmpty)
    }
}

/// The pages of System Settings a test's environment was asked to open.
private final class Opened {
    var urls: [URL] = []
}
