//
//  FolderContentsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

@MainActor
struct FolderContentsTests {
    /// A folder of its own with a file of 3 bytes, one of 5 inside a folder, and a hidden one of 7.
    private func withFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "floe-folder-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder.appending(path: "zoo"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(count: 3).write(to: folder.appending(path: "a.txt"))
        try Data(count: 5).write(to: folder.appending(path: "zoo/b.txt"))
        try Data(count: 7).write(to: folder.appending(path: ".hidden"))
        try await body(folder)
    }

    @Test func foldersComeFirstThenFilesByNameAndHiddenOnesAreLeftOut() {
        let names = ["file 10", "file 2", ".git", "zoo"]
        let contents = FolderContents(names.map { PathCompletion.Entry(name: $0, isFolder: $0 == "zoo" || $0 == ".git") })
        #expect(contents.count == 3)
        #expect(contents.first.map(\.name) == ["zoo", "file 2", "file 10"])
        let many = FolderContents((0 ..< 50).map { PathCompletion.Entry(name: "\($0)", isFolder: false) })
        #expect(many.count == 50)
        #expect(many.first.count == FolderContents.shown)
    }

    @Test func aFolderIsReadAndMeasuredWithEverythingInIt() async throws {
        try await withFolder { folder in
            #expect(await FolderContents.read(folder.path)?.first.map(\.name) == ["zoo", "a.txt"])
            #expect(await FolderContents.size(of: folder.path, in: []) == 15, "the hidden file takes room too")
            #expect(FolderContents.measure(folder.path, in: [], limit: 3) == nil, "too much to go through")
        }
        #expect(FolderContents.measure("/floe-tests-no-such-folder", in: []) == nil)
    }

    @Test func ofAFolderWithTooMuchInItOnlyTheLeastItHoldsIsKnown() async throws {
        try await withFolder { folder in
            let whole = try #require(FolderContents.list(folder.path, limit: 3))
            #expect(whole.isWhole && whole.count == 2)
            let part = try #require(FolderContents.list(folder.path, limit: 2))
            #expect(!part.isWhole && part.count <= 2 && part.first.isEmpty)
        }
    }

    @Test func aFolderThatCannotBeReadHasNoSize() async throws {
        try await withFolder { folder in
            let closed = folder.appending(path: "zoo").path
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed) }
            #expect(FolderContents.measure(folder.path, in: []) == nil)
            #expect(await FolderContents.read(closed) == nil)
        }
    }

    @Test func theWalkStopsAtAnAreaTheFolderIsNotIn() async throws {
        try await withFolder { home in
            try FileManager.default.createDirectory(at: home.appending(path: "Documents"), withIntermediateDirectories: true)
            #expect(FolderContents.measure(home.path, in: [], home: home.path) == nil)
            #expect(FolderContents.measure(home.path, in: [.homeFolders], home: home.path) == 15)
        }
    }

    @Test func aLinkIsNotFollowedOutOfTheFolder() async throws {
        try await withFolder { outside in
            try await withFolder { folder in
                try FileManager.default.createSymbolicLink(at: folder.appending(path: "link"), withDestinationURL: outside)
                #expect(FolderContents.measure(folder.path, in: []) == 15, "nothing behind the link")
            }
        }
    }

    @Test func aCancelledLookGivesNoSize() async throws {
        try await withFolder { folder in
            let look = Task { () -> Int64? in
                while !Task.isCancelled {
                    await Task.yield()
                }
                return await FolderContents.size(of: folder.path, in: [])
            }
            look.cancel()
            #expect(await look.value == nil)
        }
    }

    @Test func aFolderIsReadOnlyOnceEveryAreaOnTheWayWasAskedFor() async {
        let way: [ProtectedArea] = [.homeFolders, .iCloudDrive]
        let next: @Sendable (String, Set<ProtectedArea>) -> ProtectedArea? = { _, allowed in way.first { !allowed.contains($0) } ?? way.last }
        #expect(await FolderContents.areas(of: "/x", asked: { _ in false }, next: next) == nil)
        #expect(await FolderContents.areas(of: "/x", asked: { $0 == .homeFolders }, next: next) == nil)
        #expect(await FolderContents.areas(of: "/x", asked: { _ in true }, next: next) == [.homeFolders, .iCloudDrive])
        #expect(await FolderContents.areas(of: "/x", asked: { _ in false }, next: { _, _ in nil }) == [])
        #expect(FolderContents.nextArea(NSHomeDirectory() + "/Documents", allowed: []) == .homeFolders)
    }

    @Test func anEntryIsShownWithTheIconOfItsType() {
        #expect(PathCompletion.Entry(name: "a", kind: .folder).iconType == .folder)
        #expect(PathCompletion.Entry(name: "a", kind: .unknown).iconType == .symbolicLink)
        #expect(PathCompletion.Entry(name: "a.pdf", kind: .file).iconType == .pdf)
        #expect(PathCompletion.Entry(name: "a", kind: .file).iconType == .data)
    }

    @Test func aFolderThatDoesNotAnswerIsReadOnceHoweverOftenItIsSelected() async {
        let folder = "/floe-tests-stalled"
        let reads = Mutex(0)
        let answer = DispatchSemaphore(value: 0)
        let next: @Sendable (String, Set<ProtectedArea>) -> ProtectedArea? = { _, _ in
            reads.withLock { $0 += 1 }
            answer.wait()
            return nil
        }
        let first = Task { await FolderContents.areas(of: folder, asked: { _ in true }, next: next) }
        while reads.withLock({ $0 }) == 0 {
            await Task.yield()
        }
        first.cancel()
        #expect(await first.value == nil, "cancelled, it neither waits for the folder nor says that no area is in the way")
        let passed = Task { await FolderContents.areas(of: folder, asked: { _ in true }, next: next) }
        let last = Task { await FolderContents.areas(of: folder, asked: { _ in true }, next: next) }
        #expect(await FolderContents.areas(of: "/floe-tests-other", asked: { _ in true }, next: { _, _ in nil }) == [], "another folder does not wait")
        passed.cancel()
        #expect(await passed.value == nil, "nor does one that waited its turn")
        while await DiskQuestions.shared.waiting(for: folder) != 1 {
            await Task.yield()
        }
        #expect(reads.withLock { $0 } == 1)

        answer.signal()
        answer.signal()
        #expect(await last.value == [])
        #expect(reads.withLock { $0 } == 2)
        #expect(await DiskQuestions.shared.waiting(for: folder) == nil)
    }

    @Test func aCancelledReadHasNoContents() async throws {
        try await withFolder { folder in
            let read = Task { await FolderContents.read(folder.path) }
            read.cancel()
            #expect(await read.value == nil)
            #expect(await FolderContents.read(folder.path)?.count == 2, "and the next one is whole")
        }
    }
}
