//
//  OpenFilesTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import Testing

@MainActor struct OpenFilesTests {
    private let preview = RunningProcess(pid: 400, path: "/System/Applications/Preview.app/Contents/MacOS/Preview", memory: 1)
    private let helper = RunningProcess(pid: 401, path: "/Applications/Zed.app/Contents/Frameworks/Zed Helper.app/Contents/MacOS/Zed Helper", memory: 1)
    private let shell = RunningProcess(pid: 402, path: "/bin/zsh", memory: 1)

    // MARK: Who has it open

    @Test func aPathIsInsideAFolderByItsWholeName() {
        #expect(OpenFiles.isPath("/Volumes/Backup", in: "/Volumes/Backup"))
        #expect(OpenFiles.isPath("/Volumes/Backup/a.pdf", in: "/Volumes/Backup"))
        #expect(!OpenFiles.isPath("/Volumes/Backup 2/a.pdf", in: "/Volumes/Backup"))
        #expect(!OpenFiles.isPath("/Volumes", in: "/Volumes/Backup"))
        #expect(OpenFiles.isPath("/bin/zsh", in: "/"))
        #expect(OpenFiles.isPath("/Volumes/Cafe\u{301}/a", in: "/Volumes/Café"), "however the accent is written")
    }

    @Test func aLinkOnADiskIsFollowedButTheDiskItselfIsNotLookedAt() throws {
        #expect(OpenFiles.resolved("/tmp") == "/private/tmp")
        let names = try FileManager.default.contentsOfDirectory(atPath: "/Volumes")
        // The startup disk is there as a link to the root.
        let startup = try #require(names.map { "/Volumes/" + $0 }.first { (try? FileManager.default.destinationOfSymbolicLink(atPath: $0)) == "/" })
        #expect(OpenFiles.disk(of: startup) == startup && OpenFiles.disk(of: startup + "/tmp") == startup)
        #expect(OpenFiles.disk(of: "/tmp") == nil && OpenFiles.disk(of: "/Volumes") == nil)
        #expect(OpenFiles.resolved(startup + "/tmp") == "/private/tmp")
    }

    @Test func aLinkToADiskLeadsToItWithoutLookingAtIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-links-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, target) in [("share", "/Volumes/floe-tests-none/docs"), ("again", "./up/../share/deep"), ("loop", "loop")] {
            try FileManager.default.createSymbolicLink(atPath: folder.path + "/" + name, withDestinationPath: target)
        }
        #expect(OpenFiles.disk(ledToBy: folder.path + "/share/a.txt") == "/Volumes/floe-tests-none")
        #expect(OpenFiles.disk(ledToBy: folder.path + "/again/a.txt") == "/Volumes/floe-tests-none", "a link to a link")
        #expect(OpenFiles.disk(ledToBy: folder.path + "/loop/a.txt") == nil)
        #expect(OpenFiles.disk(ledToBy: folder.path + "/x/../share/../a.txt") == "/Volumes/floe-tests-none")
        #expect(OpenFiles.disk(ledToBy: folder.path) == nil)
    }

    @Test func aProcessIsAskedNoMoreOnceItIsKnownToBeOne() {
        var visited: [String] = []
        let open: [Int32: [String]] = [1: ["/a/x", "/a/y"], 2: ["/b"], 3: ["/b", "/a"]]
        let answer = OpenFiles.users(of: ["/a"], pids: [1, 2, 3], isOutOfTime: { false }, openPaths: { pid, visit in
            for path in open[pid] ?? [] {
                visited.append(path)
                guard visit(path) else { return }
            }
        })
        #expect(answer == .init(pids: [1, 3], isComplete: true))
        #expect(visited == ["/a/x", "/b", "/b", "/a"])
    }

    @Test func whatWasFoundWhenTheTimeRanOutIsTheAnswer() {
        var asked: [Int32] = []
        let answer = OpenFiles.users(of: ["/a"], pids: [1, 2, 3], isOutOfTime: { asked.count == 2 }, openPaths: { pid, visit in
            asked.append(pid)
            _ = visit("/a")
        })
        #expect(answer == .init(pids: [1, 2], isComplete: false))
        #expect(asked == [1, 2])
    }

    @Test func aFileThisProcessHasOpenOrMappedIsFoundThroughItsFolder() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-open-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let kept = folder.appendingPathComponent("kept é.txt")
        let mapped = folder.appendingPathComponent("mapped.txt")
        try Data("x".utf8).write(to: kept)
        try Data(repeating: 1, count: 1 << 16).write(to: mapped)
        // Only this process is asked, so the answer waits on no other.
        let own = [getpid()]
        #expect(await OpenFiles.users(of: [folder.path], among: own).pids.isEmpty)

        let handle = try FileHandle(forReadingFrom: kept)
        #expect(await OpenFiles.users(of: [kept.path], among: own).pids == [getpid()])
        #expect(await OpenFiles.users(of: [folder.path], among: own) == .init(pids: [getpid()], isComplete: true))
        #expect(await OpenFiles.users(of: [mapped.path], among: own).pids.isEmpty)
        try handle.close()

        let data = try Data(contentsOf: mapped, options: .alwaysMapped)
        #expect(await OpenFiles.users(of: [mapped.path], among: own).pids == [getpid()], "closed, and mapped still")
        withExtendedLifetime(data) { /* Mapped until here. */ }
    }

    // MARK: Ejecting

    @Test func aDiskThatStaysNamesTheAppsThatKeepIt() async {
        let threads = ThreadLog()
        let line = await SystemToggle.ejectRefusal("Couldn't eject Backup", disks: ["/Volumes/Backup"], users: { disks in
            threads.note(disks.joined())
            return .init(pids: [400, 401, 999])
        }, running: { [preview, helper, shell] in [preview, helper, shell] })
        #expect(line == "Couldn't eject Backup. In use by Preview and Zed")
        #expect(threads.onMain == ["/Volumes/Backup": false])
    }

    @Test func aDiskNobodySeenKeepsSaysWhoCannotBeSeen() async {
        let none = await SystemToggle.ejectRefusal("Couldn't eject Backup", disks: ["/Volumes/Backup"], users: { _ in .init() }, running: { [] })
        #expect(none == "Couldn't eject Backup. None of your apps is using it, but macOS or another user may be")
        let cutShort = await SystemToggle.ejectRefusal("Couldn't eject Backup", disks: ["/Volumes/Backup"], users: { _ in .init(isComplete: false) }, running: { [] })
        #expect(cutShort == "Couldn't eject Backup")
        let gone = await SystemToggle.ejectRefusal("Couldn't eject Backup", disks: ["/Volumes/Backup"], users: { _ in .init(pids: [999]) }, running: { [] })
        #expect(gone == "Couldn't eject Backup", "something had it open, so none is not the answer")
    }

    @Test func namesAreTheAppsOnceEachAndALongListIsCounted() {
        #expect(OpenFiles.names(of: [shell, helper, preview, helper]) == ["Preview", "Zed", "zsh"])
        #expect(OpenFiles.list(["A", "B", "C"]) == "A, B, and C")
        #expect(OpenFiles.list(["A", "B", "C", "D", "E"]) == "A, B, C, and 2 more")
    }

    // MARK: The list

    @Test func onlyAPathAfterTheWordIsForTheList() {
        let scope = OpenFilesScope()
        #expect(scope.text(in: SearchContext(query: "using /Volumes/My Disk")) == "/Volumes/My Disk")
        #expect(scope.text(in: SearchContext(query: "Using ~")) == "~")
        #expect(scope.text(in: SearchContext(query: "using swift")) == nil)
        #expect(scope.text(in: SearchContext(query: "using")) == nil)
        #expect(OpenFiles.path(typed: "~/a b") == NSHomeDirectory() + "/a b")
        #expect(OpenFiles.path(typed: "~other") == nil)
        #expect(OpenFiles.path(typed: "/tmp/") == "/tmp")
        #expect(OpenFiles.path(typed: "/") == "/")
        let spaced = OpenFiles.query(for: URL(filePath: "/tmp/report.txt "))
        #expect(scope.text(in: SearchContext(query: spaced)).flatMap(OpenFiles.path) == "/tmp/report.txt ")
        #expect(OpenFiles.query(for: URL(fileURLWithPath: NSHomeDirectory() + "/a b")) == "using ~/a b")
    }

    @Test func theListIsOfProcessesToQuitWithFloeLeftOut() async throws {
        let own = RunningProcess(pid: getpid(), path: "/Applications/Floe.app/Contents/MacOS/Floe", memory: 1)
        let log = CallLog()
        let scope = OpenFilesScope(running: { [preview, helper, shell] in [shell, helper, own, preview] }, users: { path in
            log.note(path)
            return .init(pids: [400, 402, getpid()])
        })
        var rows: [RootItem] = []
        for await batch in try #require(scope.updates(for: "/tmp/a", context: SearchContext(query: "using /tmp/a"))) {
            rows = batch
        }
        #expect(log.all == ["/tmp/a"])
        #expect(rows.map(\.id) == ["process:400", "process:402"])
        #expect(rows.first?.shellAction?.title == "Quit", "the same actions as any process")
    }

    @Test func aSearchCutShortDoesNotSayThatNobodyHasItOpen() async throws {
        let cutShort = "Floe ran out of time before it had asked every app"
        for (answer, titles) in [(OpenFiles.Answer(isComplete: false), [cutShort]), (.init(), []), (.init(pids: [400], isComplete: false), ["Preview", cutShort])] {
            let scope = OpenFilesScope(running: { [preview] in [preview] }, users: { _ in answer })
            var rows: [RootItem] = []
            for await batch in try #require(scope.updates(for: "/tmp/a", context: SearchContext(query: "using /tmp/a"))) {
                rows = batch
            }
            #expect(rows.map(\.title) == titles)
        }
    }

    @Test func theActionOnAFileTypesTheSearchForIt() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [], sources: [])
        let url = URL(fileURLWithPath: "/tmp/floe report.txt")
        let file = RootItem.file(FileResult(url: url, name: "floe report.txt", displayPath: "/tmp", contentType: nil, lastUsed: nil))
        model.query = "floe rep"
        let action = try #require(model.rootActions(for: file).compactMap(\.self).first { $0.id == .showUsers })
        #expect(action.title == "Show What's Using It")
        action.run()
        #expect(model.query == "using /tmp/floe report.txt")
    }

    @Test func aFileFoundInFileSearchLeavesItForTheList() throws {
        let search = FileSearchModel()
        var typed: [String] = []
        search.host.search = { typed.append($0) }
        let file = FileResult(url: URL(fileURLWithPath: "/tmp/a.txt"), name: "a.txt", displayPath: "/tmp", contentType: nil, lastUsed: nil)
        try #require(search.actions(for: file).compactMap(\.self).first { $0.id == .showUsers }).run()
        #expect(typed == ["using /tmp/a.txt"])
    }

    @Test func aHostWithNoSearchOffersNoList() {
        let host = ActionHost(showHUD: { _ in }, dismiss: {})
        #expect(!FileActions.actions(for: URL(fileURLWithPath: "/tmp/a.txt"), host: host).contains { $0?.id == .showUsers })
    }
}
