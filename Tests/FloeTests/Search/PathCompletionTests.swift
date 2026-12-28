//
//  PathCompletionTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct PathCompletionTests {
    private func entries(_ names: [(String, Bool)]) -> [PathCompletion.Entry] {
        names.map { PathCompletion.Entry(name: $0.0, isFolder: $0.1) }
    }

    /// A new folder for one test, removed when the test is done with it.
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PathCompletionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: The text

    @Test(arguments: [("/Users/me", true), ("~", true), ("File:///x", true), (" ~/x", true), ("Desk", false), ("", false), ("http://x/", false)])
    func aPathStartsWithASlashATildeOrAFileAddress(text: String, shaped: Bool) {
        #expect(PathCompletion.isPathShaped(text) == shaped)
    }

    @Test(arguments: [
        ("~/De", "/Users/me", "De"), ("~/", "/Users/me", ""), ("/", "/", ""),
        ("~/a/../b/x", "/Users/me/b", "x"), ("file:///Users/me/My%20F", "/Users/me", "My F"),
        ("/Applications/Sa", "/Applications", "Sa"),
    ])
    func splitsAtTheLastSlash(text: String, folder: String, rest: String) {
        let split = PathCompletion.split(text, home: "/Users/me")
        #expect(split?.folder == folder)
        #expect(split?.rest == rest)
    }

    /// Kept for the disk, `..` is the folder it ends, as with a slash after it: a link before it decides where it leads.
    @Test(arguments: [("~/a/..", "/Users/me/a/..", ""), ("~/a/../", "/Users/me/a/..", ""), ("~/a/../b", "/Users/me/a/..", "b"), ("~/a/.", "/Users/me/a", "."), ("~/a/..x", "/Users/me/a", "..x")])
    func splitsKeepingParents(text: String, folder: String, rest: String) {
        let split = PathCompletion.split(text, home: "/Users/me", keepingParents: true)
        #expect(split?.folder == folder)
        #expect(split?.rest == rest)
    }

    @Test(arguments: ["~", "Desk", "file://server/x/", ""])
    func noSplitWithoutAFolder(text: String) {
        #expect(PathCompletion.split(text, home: "/Users/me") == nil)
    }

    // MARK: Matching

    @Test func matchesByPrefixIgnoringCaseRankedByScore() {
        let all = entries([("Desktop", true), ("Desk notes.md", false), ("Developer", true), ("desk.txt", false), ("Music", true)])
        let scores = ["Desk notes.md": 5.0]
        let found = PathCompletion.matches(all, rest: "desk", score: { scores[$0.name] ?? 0 }, limit: 8)
        #expect(found.map(\.name) == ["Desk notes.md", "Desktop", "desk.txt"])
    }

    /// The listing keeps a folder's entries by name, so a tie keeps their order and no name is compared on each key.
    @Test func aTieKeepsTheOrderGiven() {
        let all = entries([("b", false), ("a", false), ("c", false), ("d", false)])
        #expect(PathCompletion.matches(all, rest: "", score: { $0.name == "d" ? 1 : 0 }, limit: 3).map(\.name) == ["d", "b", "a"])
    }

    @Test func hiddenEntriesOnlyForADot() {
        let all = entries([("Docs", false), (".zshrc", false), (".config", true)])
        #expect(PathCompletion.matches(all, rest: "", score: { _ in 0 }, limit: 8).map(\.name) == ["Docs"])
        #expect(PathCompletion.matches(all, rest: ".", score: { _ in 0 }, limit: 8).map(\.name) == [".zshrc", ".config"])
    }

    @Test func hiddenEntriesAreAmongTheOthersWhenTheyAreShown() {
        let all = entries([("Docs", false), (".zshrc", false), (".config", true)])
        #expect(PathCompletion.matches(all, rest: "", showsHidden: true, score: { _ in 0 }, limit: 8).map(\.name) == ["Docs", ".zshrc", ".config"])
        #expect(PathCompletion.matches(all, rest: "d", showsHidden: true, score: { _ in 0 }, limit: 8).map(\.name) == ["Docs"])
        #expect(PathCompletion.matches(all, rest: ".z", showsHidden: true, score: { _ in 0 }, limit: 8).map(\.name) == [".zshrc"])
    }

    @Test func theLimitCuts() {
        let all = (1 ... 20).map { PathCompletion.Entry(name: "f\($0)", isFolder: false) }
        #expect(PathCompletion.matches(all, rest: "f", score: { _ in 0 }, limit: 8).count == 8)
    }

    // MARK: The disk

    @Test func aReadErrorDiscardsThePartialListing() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder.appendingPathComponent("first"))
        var sawFile = false
        let result = PathCompletion.list(folder.path, read: { directory in
            if sawFile {
                errno = EIO
                return nil
            }
            let record = readdir(directory)
            sawFile = record?.pointee.d_type == UInt8(DT_REG)
            return record
        })
        #expect(sawFile)
        #expect(result == nil)
    }

    @Test func anUnreadableKindStaysUnknown() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/link", withDestinationPath: "missing")
        for (name, type) in [("link", DT_LNK), ("other", DT_UNKNOWN)] {
            #expect(PathCompletion.entryKind(name, type: UInt8(type), in: folder.path, isProtected: { _ in false }, kind: { _ in nil }) == .unknown)
        }
    }

    @Test func aLinkToAFolderIsAFolder() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let target = folder.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link"), withDestinationURL: target)
        try Data().write(to: folder.appendingPathComponent("f.txt"))

        let listed = try #require(PathCompletion.list(folder.path))
        #expect(Set(listed.map { "\($0.name)|\($0.isFolder)" }) == ["target|true", "link|true", "f.txt|false"])
    }

    @Test func aMissingFolderIsEmptyNotRefused() {
        #expect(PathCompletion.list("/no/such/folder") == [])
    }

    @Test func aFolderThatCannotBeReadIsNil() throws {
        let folder = try temporaryFolder()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.path)
        #expect(PathCompletion.list(folder.path) == nil)
    }

    /// Nothing inside the folder is touched: an entry that is itself a protected folder, such as Desktop in the home folder
    /// or /Network in the root, would make macOS ask.
    @Test func noEntryIsLookedAtOneByOne() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("f.txt").path, contents: nil)
        var looked: [String] = []
        let listed = try #require(PathCompletion.list(folder.path, kind: { looked.append($0); return nil }))
        #expect(Set(listed.map { "\($0.name)|\($0.isFolder)" }) == ["sub|true", "f.txt|false"])
        #expect(looked.isEmpty)
    }

    @Test func aLinkStaysOneWhenLinksAreNotFollowed() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("tmp").path, withDestinationPath: "/tmp")
        var looked: [String] = []
        let listed = try #require(PathCompletion.list(folder.path, followsLinks: false, kind: { looked.append($0); return .folder }))
        #expect(listed.sorted { $0.name < $1.name } == [.init(name: "sub", kind: .folder), .init(name: "tmp", kind: .unknown)])
        #expect(looked.isEmpty)

        // As a disk that does not say what its entries are.
        let unsaid = try #require(PathCompletion.list(folder.path, followsLinks: false, read: { directory in
            let record = readdir(directory)
            record?.pointee.d_type = UInt8(DT_UNKNOWN)
            return record
        }))
        #expect(unsaid.sorted { $0.name < $1.name } == listed.sorted { $0.name < $1.name })
    }

    @Test func aLinkIntoAProtectedFolderIsNotFollowed() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("drive").path, withDestinationPath: "/Volumes/Share/Projects")
        try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("tmp").path, withDestinationPath: "/tmp")
        var looked: [String] = []
        let listed = try #require(PathCompletion.list(folder.path, isProtected: { $0.hasPrefix("/Volumes/") }, kind: { looked.append($0); return .folder }))
        #expect(looked == ["/tmp"])
        // Where the drive's link leads is not looked at, so it may be a file: it gets no slash.
        #expect(Set(listed.map { "\($0.name)|\($0.kind)" }) == ["drive|unknown", "tmp|folder"])
    }
}

/// Some disks, such as network shares, do not say in the folder's record what an entry is.
struct PathEntryKindTests {
    @Test func anEntryOfUnknownTypeIsLookedUpUnlessItIsProtected() {
        var looked: [String] = []
        let kind: (String) -> TypedPath.Kind? = { looked.append($0); return $0.hasSuffix("sub") ? .folder : .file }
        #expect(PathCompletion.entryKind("sub", type: UInt8(DT_UNKNOWN), in: "/x", isProtected: { _ in false }, kind: kind) == .folder)
        #expect(PathCompletion.entryKind("f.txt", type: UInt8(DT_UNKNOWN), in: "/x", isProtected: { _ in false }, kind: kind) == .file)
        #expect(PathCompletion.entryKind("Desktop", type: UInt8(DT_UNKNOWN), in: "/x", isProtected: { $0 == "/x/Desktop" }, kind: kind) == .unknown)
        #expect(looked == ["/x/sub", "/x/f.txt"])
    }
}

/// What is protected depends on the folder listed: inside an area the user allowed, its entries are looked at as the
/// folder is; only reaching another area would make macOS ask.
struct PathProtectionTests {
    private let links = [
        "/Users/me/Documents/cloud": "/Users/me/Library/CloudStorage/Dropbox", "/Volumes/NAS/dir/desk": "/Users/me/Desktop",
        "/Users/me/Documents/loop": "/Users/me/Documents/round", "/Users/me/Documents/round": "/Users/me/Documents/loop",
        "/Users/me/Library/CloudStorage/dropbox/work": "/Users/me/Library/CloudStorage/Dropbox/Work",
    ]

    private func protection(listing folder: String, allows: @escaping (ProtectedArea) -> Bool = { _ in false }) -> (String) -> Bool {
        let links = links
        return PathCompletion.protection(listing: folder, allows: allows) { path, allows in
            ProtectedArea.areas(resolving: path, home: "/Users/me", volumeKind: { $0 == "/Volumes/NAS" ? .network : nil }, link: { links[$0] }, allows: allows)
        }
    }

    @Test func anotherAreaIsProtectedFromWhereverItIsReached() {
        #expect(protection(listing: "/Users/me")("/Users/me/Desktop"))
        #expect(!protection(listing: "/Users/me")("/Users/me/work"))
        #expect(protection(listing: "/Users/me/Documents")("/Users/me/Documents/cloud"))
        #expect(protection(listing: "/Volumes/NAS/dir")("/Volumes/NAS/dir/desk"))
    }

    @Test func entriesInTheListedFolderAreaAreNot() {
        #expect(!protection(listing: "/Users/me/Documents")("/Users/me/Documents/a"))
        #expect(!protection(listing: "/Volumes/NAS/dir")("/Volumes/NAS/dir/sub"))
    }

    /// The folder typed in another case than a link inside it spells it is still the one area it is in.
    @Test func aLinkToTheSameCloudFolderInAnotherCaseIsLookedAt() {
        #expect(!protection(listing: "/Users/me/Library/CloudStorage/dropbox")("/Users/me/Library/CloudStorage/dropbox/work"))
    }

    /// An area macOS asks nothing more about, as one the user asked for from Floe, is looked into from anywhere; the
    /// next area a link in it leads to is still protected.
    @Test func anAreaAlreadyAskedForIsLookedAt() {
        #expect(!protection(listing: "/Users/me", allows: { $0 == .homeFolders })("/Users/me/Desktop"))
        #expect(protection(listing: "/Users/me", allows: { $0 == .homeFolders })("/Users/me/Documents/cloud"))
    }

    /// Links that loop inside the listed folder's own area lead nowhere that can be judged, so they are not looked at.
    @Test func aLinkThatLoopsIsNotLookedAt() {
        #expect(protection(listing: "/Users/me/Documents")("/Users/me/Documents/loop"))
    }

    /// A share that does not say what its entries are still completes its folders with a slash once it was allowed.
    @Test func aFolderOfUnknownTypeOnAnAllowedShareIsAFolder() {
        let kind = PathCompletion.entryKind("sub", type: UInt8(DT_UNKNOWN), in: "/Volumes/NAS/dir", isProtected: protection(listing: "/Volumes/NAS/dir")) { _ in .folder }
        #expect(kind == .folder)
    }
}

/// When a folder's entries were last opened, read entry by entry so the work is only as big as the folder.
struct PathLastUsedTests {
    private let now = Date(timeIntervalSince1970: 100 * 86400)
    /// The protected areas of a home folder at /Users/me, with no disk read.
    private let protected: (String) -> Bool = { ProtectedArea.area(containing: $0, home: "/Users/me", volumeKind: { _ in nil }) != nil }

    @Test func eachEntryIsReadAndOldUseIsLeftOut() {
        var read: [String] = []
        let used = PathCompletion.lastUsed(in: "/Users/me/work", of: [.init(name: "new", isFolder: false), .init(name: "old", isFolder: true), .init(name: "never", isFolder: false)], now: now, isProtected: protected) { url in
            read.append(url.path)
            switch url.lastPathComponent {
            case "new": return now.addingTimeInterval(-86400)
            case "old": return now.addingTimeInterval(-91 * 86400)
            default: return nil
            }
        }
        #expect(used == ["new": now.addingTimeInterval(-86400)])
        #expect(read == ["/Users/me/work/new", "/Users/me/work/old", "/Users/me/work/never"])
    }

    /// Spotlight looks at the entry itself, so one in a protected area, or a link that may lead into one, is not asked about.
    @Test func protectedEntriesAndUnknownLinksAreNotAskedAbout() {
        var read: [String] = []
        _ = PathCompletion.lastUsed(in: "/Users/me", of: [.init(name: "Desktop", isFolder: true), .init(name: "drive", kind: .unknown), .init(name: "notes", isFolder: false)], now: now, isProtected: protected) { url in
            read.append(url.lastPathComponent)
            return nil
        }
        #expect(read == ["notes"])
    }
}
