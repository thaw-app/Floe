//
//  MoveToFolderTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import Testing

@MainActor
struct MoveToFolderScopeTests {
    private let home = "/Users/someone"
    private let shot = URL(fileURLWithPath: "/Users/someone/Desktop/Shot.png")

    private func makeScope(moving file: URL?, recent: [String] = [], index: FileIndexService = .shared) -> MoveToFolderScope {
        MoveToFolderScope(moving: { file }, recent: { _ in recent }, home: home, index: index)
    }

    private func folders(_ rows: [RootItem]) -> [String] {
        rows.compactMap { if case let .moveTarget(target) = $0 { target.folder.url.path } else { nil } }
    }

    @Test func theWordsAreASearchLikeAnyOtherUntilAFileWaits() {
        let idle = makeScope(moving: nil)
        #expect(idle.text(in: SearchContext(query: "move to inv")) == nil)
        #expect(idle.title == "Move to Folder")
        #expect(RootSearch.scope(in: SearchContext(query: "move to inv"), scopes: [idle]) == nil)

        let waiting = makeScope(moving: shot)
        #expect(waiting.text(in: SearchContext(query: "move to ")) == "", "the word and a space list the folders known")
        #expect(waiting.text(in: SearchContext(query: "Move To inv")) == "inv")
        #expect(waiting.text(in: SearchContext(query: "move tomorrow")) == nil)
        #expect(waiting.title == "Move Shot.png to" && waiting.emptyTitle == "No folders match")
        #expect(RootSearch.scope(in: SearchContext(query: "move to inv"), scopes: [waiting])?.text == "inv")
    }

    @Test func theFoldersFilesWentToLeadThenTheHomeFoldersOwnButNotTheOneTheFileIsIn() {
        let scope = makeScope(moving: shot, recent: ["/Users/someone/Work/Screens", "/Users/someone/Documents"])
        let rows = scope.results(for: "", context: SearchContext(query: "move to "))

        #expect(folders(rows) == [
            "/Users/someone/Work/Screens", "/Users/someone/Documents", "/Users/someone/Downloads", "/Users/someone/Pictures", "/Users/someone/Movies", "/Users/someone/Music",
        ], "Desktop is where the file is, and Documents is listed once")
        #expect(rows.map(\.title).prefix(2) == ["Screens", "Documents"])
        #expect(rows.map(\.rowLabel).prefix(2) == ["~/Work", "~"], "where each folder is")
        #expect(rows.first?.id == "move:/Users/someone/Work/Screens" && rows.first?.kind == "Folder")
        #expect(rows.allSatisfy(\.isScopeResult) && rows.allSatisfy { $0.settingsKey == nil })
        #expect(scope.updates(for: "", context: SearchContext(query: "move to ")) == nil, "nothing is searched for with nothing typed")
    }

    @Test func typingKeepsTheKnownFoldersWhoseNameHasIt() {
        let scope = makeScope(moving: shot, recent: ["/Users/someone/Work/Screens", "/Users/someone/Work/Docs"])
        #expect(folders(scope.results(for: "doc", context: SearchContext(query: "move to doc"))) == ["/Users/someone/Work/Docs", "/Users/someone/Documents"])
        #expect(scope.results(for: "zzz", context: SearchContext(query: "move to zzz")).isEmpty)
        #expect(makeScope(moving: nil).results(for: "doc", context: SearchContext(query: "move to doc")).isEmpty)
    }

    @Test func aFileGoesIntoAnyFolderButItsOwnAndAFolderNotIntoItself() {
        let project = URL(fileURLWithPath: "/Users/someone/Desktop/Project", isDirectory: true)
        #expect(!MoveToFolderScope.canHold(shot, URL(fileURLWithPath: "/Users/someone/Desktop", isDirectory: true)))
        #expect(MoveToFolderScope.canHold(shot, URL(fileURLWithPath: "/Users/someone/Desktop/Project", isDirectory: true)))
        #expect(!MoveToFolderScope.canHold(project, project))
        #expect(!MoveToFolderScope.canHold(project, URL(fileURLWithPath: "/Users/someone/Desktop/Project/Inner")))
        #expect(MoveToFolderScope.canHold(project, URL(fileURLWithPath: "/Users/someone/Desktop/Project 2")), "a name that only starts the same")
    }

    @Test func theFoldersFoundComeAfterTheKnownOnesEachOnce() {
        let known = [MoveToFolderScope.row(for: "/Users/someone/Documents", home: home)]
        let found = ["/Users/someone/Documents", "/Users/someone/Desktop", "/Users/someone/Work/Docs"].map { MoveToFolderScope.row(for: $0, home: home) }
        #expect(folders(MoveToFolderScope.targets(for: shot, first: known, then: found)) == ["/Users/someone/Documents", "/Users/someone/Work/Docs"])
        #expect(known[0].iconKind == "public.folder" && known[0].displayPath == "~", "drawn without looking into the folder")
    }

    @Test func aFolderIsFoundBehindAnyNumberOfFilesThatMatchBetter() async throws {
        let files = (0 ..< 60).map { String(format: "note-%02d.txt", $0) }
        let fixture = try IndexFixture(files: files + ["Deep/Er/Notes/inside.txt"])
        let index = FileIndexService(environment: fixture.environment)
        index.set(on: true)
        await index.settled()

        #expect(try #require(index.files(matching: "note", limit: 2)).allSatisfy { $0.name.hasSuffix(".txt") }, "the files are nearer the top")
        #expect(try #require(index.files(matching: "note", limit: 2, foldersOnly: true)).map(\.name) == ["Notes"])
    }

    @Test func aPackageIsNotAFolderToMoveInto() async throws {
        let fixture = try IndexFixture(files: ["Work/Notes/a.txt", "Work/Notes.v2/b.txt", "Pictures/Notes.bundle/inside.txt"])
        let index = FileIndexService(environment: fixture.environment)
        index.set(on: true)
        await index.settled()

        #expect(try Set(#require(index.files(matching: "notes", foldersOnly: true)).map(\.name)) == ["Notes", "Notes.v2"], "a dot in a name makes no package")
        #expect(try #require(index.files(matching: "notes")).contains { $0.name == "Notes.bundle" }, "a search for files still finds it")
    }

    @Test func aFolderInsideAPackageIsNotOneToMoveIntoEither() async throws {
        // The index enters a package whose ending it was not given, such as a text with pictures.
        let fixture = try IndexFixture(files: ["Work/Media/a.mov", "Letters/March.rtfd/Media/b.png"])
        let index = FileIndexService(environment: fixture.environment)
        index.set(on: true)
        await index.settled()

        let found = try #require(index.files(matching: "media", foldersOnly: true))
        #expect(found.map(\.url.path) == [fixture.root.appendingPathComponent("Work/Media").path])
    }

    @Test func aFolderIsFoundBehindAnyNumberOfPackagesThatMatchBetter() async throws {
        let packages = (0 ..< 12).map { "note-\($0).bundle/inside.txt" }
        let fixture = try IndexFixture(files: packages + ["Deep/Er/Notes/inside.txt"])
        let index = FileIndexService(environment: fixture.environment)
        index.set(on: true)
        await index.settled()

        #expect(try #require(index.files(matching: "note", limit: 2)).allSatisfy { $0.name.hasSuffix(".bundle") }, "the packages are nearer the top")
        #expect(try #require(index.files(matching: "note", limit: 2, foldersOnly: true)).map(\.name) == ["Notes"], "asked again for more hits than the packages take")
    }

    @Test func aSearchFindsFoldersOnlyByName() async throws {
        let fixture = try IndexFixture(files: ["Work/Invoices/march.pdf", "Old/invoices.txt", "Taxes/Invoices 2025/a.pdf"])
        let index = FileIndexService(environment: fixture.environment)
        index.set(on: true)
        await index.settled()

        let found = try #require(index.files(matching: "invoices", foldersOnly: true))
        #expect(Set(found.map(\.name)) == ["Invoices", "Invoices 2025"], "the file of that name is left out")
        #expect(try #require(index.files(matching: "invoices")).contains { $0.name == "invoices.txt" })

        let file = fixture.root.appendingPathComponent("Old/invoices.txt")
        let scope = MoveToFolderScope(moving: { file }, recent: { _ in [fixture.root.appendingPathComponent("Taxes/Invoices 2025").path] }, home: fixture.root.path, index: index)
        var last: [RootItem] = []
        for await batch in try #require(scope.updates(for: "invoices", context: SearchContext(query: "move to invoices"))) {
            last = batch
        }
        #expect(last.map(\.title) == ["Invoices 2025", "Invoices"], "the folder files went to before leads")
        #expect(last.first?.rowLabel == "~/Taxes")
        #expect(last.last?.rowLabel.hasSuffix("/Work") == true, "the index names a folder from the real home folder, which the fixture's is not")
    }
}

@MainActor
struct MoveRowsTests {
    private let shot = URL(fileURLWithPath: "/Users/someone/Desktop/Shot.png")

    private func target(_ path: String = "/Users/someone/Work/Screens") -> MoveTarget {
        MoveTarget(file: shot, folder: MoveToFolderScope.row(for: path, home: "/Users/someone"))
    }

    private func makeRows() -> MoveRows {
        let rows = MoveRows()
        rows.destinations = MoveDestinations(defaults: MemoryDefaults())
        rows.remembers = { true }
        return rows
    }

    @Test func theActionNamesTheFileAndTypesTheWords() {
        let rows = makeRows()
        var typed: [String] = []
        rows.search = { typed.append($0) }

        rows.begin(shot)
        #expect(rows.moving == shot && typed == ["move to "])
        #expect(rows.scope.title == "Move Shot.png to")
        rows.end()
        #expect(rows.moving == nil && rows.scope.text(in: SearchContext(query: "move to x")) == nil)
    }

    @Test func returnMovesTheFileKeepsAReceiptAndRemembersTheFolder() async {
        let rows = makeRows()
        var said: [String] = []
        var kept: [Receipt] = []
        var left = 0
        rows.host = RowHost(showHUD: { said.append($0) }, leave: { left += 1 }, record: { kept.append($0) })
        var asked: [[URL]] = []
        rows.mover = { file, folder in
            asked.append([file, folder])
            return FileMoveResult(source: file, moved: folder.appendingPathComponent("Shot 2.png"), folder: "/Users/someone/Desktop")
        }
        let item = RootItem.moveTarget(target())
        #expect(rows.returnTitle(for: item) == "Move Here" && rows.returnTitle(for: .fileSearch) == nil)
        #expect(!rows.open(.fileSearch, flags: []))

        await rows.move(to: target()).value

        #expect(left == 1 && asked == [[shot, URL(fileURLWithPath: "/Users/someone/Work/Screens", isDirectory: true)]])
        #expect(said == ["Moved Shot.png to Screens as Shot 2.png"])
        #expect(kept.map(\.kind) == [.fileMove] && kept.first?.trashed == "/Users/someone/Work/Screens/Shot 2.png")
        #expect(rows.destinations.folders(for: "public.png") == ["/Users/someone/Work/Screens"])
        #expect(rows.open(item, flags: []))
    }

    @Test func aMoveThatFailsSaysWhyAndAFolderThatIsGoneIsForgotten() async {
        let rows = makeRows()
        var said: [String] = []
        var kept: [Receipt] = []
        rows.host = RowHost(showHUD: { said.append($0) }, record: { kept.append($0) })
        rows.destinations.record(URL(fileURLWithPath: "/Users/someone/Work/Screens", isDirectory: true), for: "public.png")

        rows.mover = { _, _ in throw FileMoveError.otherDisk }
        await rows.move(to: target()).value
        #expect(rows.destinations.folders(for: "public.png") == ["/Users/someone/Work/Screens"])

        rows.mover = { _, _ in throw FileMoveError.noFolder }
        await rows.move(to: target()).value
        rows.mover = { _, _ in throw CocoaError(.fileWriteUnknown) }
        await rows.move(to: target()).value

        #expect(said == ["Screens is on another disk, and Floe moves files only within one", "The folder Screens is no longer there", "Shot.png was not moved"])
        #expect(kept.isEmpty && rows.destinations.entries.isEmpty)
    }

    @Test func withSearchesNotRememberedAFolderIsNeitherKeptNorOffered() async {
        let rows = makeRows()
        let screens = URL(fileURLWithPath: "/Users/someone/Work/Screens", isDirectory: true)
        var remembers = true
        rows.remembers = { remembers }
        rows.mover = { file, folder in
            // Switched off while the file moves.
            remembers = false
            return FileMoveResult(source: file, moved: folder.appendingPathComponent("Shot.png"), folder: "/Users/someone/Desktop")
        }

        await rows.move(to: target()).value
        #expect(rows.destinations.entries.isEmpty)

        rows.destinations.record(screens, for: "public.png")
        #expect(rows.remembered(for: "public.png").isEmpty, "kept from before and not forgotten yet, so not offered")
        remembers = true
        #expect(rows.remembered(for: "public.png") == [screens.path])
    }

    @Test func aFilesMenuHasTheRowWhereThereIsASearchToListFoldersIn() {
        var asked: [URL] = []
        var host = ActionHost(showHUD: { _ in }, dismiss: {})
        #expect(!FileActions.actions(for: shot, host: host).contains { $0?.id == .moveToFolder })

        host.moveToFolder = { asked.append($0) }
        let row = FileActions.actions(for: shot, host: host).compactMap(\.self).first { $0.id == .moveToFolder }
        #expect(row?.title == "Move to Folder…")
        row?.run()
        #expect(asked == [shot])
        #expect(ActionID.moveToFolder.rawValue == "floe:moveToFolder")
    }

    @Test func startedFromSearchFilesTheFileStillWaitsOnceThatViewIsLeft() {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
        model.features.moves.destinations = MoveDestinations(defaults: MemoryDefaults())
        model.openFileSearch(with: "shot")
        #expect(model.isSearchingFiles)

        model.modeHost(close: {}).actionHost(preferredApps: []).moveToFolder?(shot)

        #expect(!model.isSearchingFiles && model.query == "move to ")
        #expect(model.features.moves.moving == shot && model.activeScope?.scope.title == "Move Shot.png to")
        model.reset()
        #expect(model.features.moves.moving == nil)
    }

    @Test func inTheLauncherTheRowListsFoldersAndReturnMovesTheFile() async throws {
        let home = try MoveFolder()
        let screens = try home.folder("Screens")
        let file = try home.file("Shot.png")
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []))
        model.features.receipts.store = ReceiptStore(file: home.url.appendingPathComponent("Receipts.json"))
        var said: [String] = []
        model.panelHost.showHUD = { said.append($0) }
        let moves = model.features.moves
        moves.destinations = MoveDestinations(defaults: MemoryDefaults())
        moves.destinations.record(screens, for: "public.png")

        let menu = model.rootActions(for: .file(FileResult(url: file, name: "Shot.png", displayPath: "~", contentType: "public.png", lastUsed: nil)))
        try #require(menu.compactMap(\.self).first { $0.id == .moveToFolder }).run()

        #expect(model.query == "move to " && moves.moving == file)
        #expect(model.activeScope?.scope.title == "Move Shot.png to")
        #expect(model.results.first?.item.title == "Screens" && model.results.first?.section == "Move Shot.png to")
        let first = try #require(model.results.first?.item)
        #expect(model.primaryActionTitle(for: first) == "Move Here")

        guard case let .moveTarget(target) = first else {
            Issue.record("the first row is not a folder to move into")
            return
        }
        await moves.move(to: target).value
        #expect(said == ["Moved Shot.png to Screens"])
        #expect(home.names(in: "Screens") == ["Shot.png"])
        #expect(model.features.receipts.store.all.map(\.kind) == [.fileMove], "kept in the test's own file")
        #expect(moves.moving == nil && model.query.isEmpty, "the launcher is back at the root with no file waiting")

        model.query = "move to screens"
        #expect(model.activeScope == nil, "the words are a search again")
    }
}
