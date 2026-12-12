//
//  ProtectedAreaTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct ProtectedAreaTests {
    private let home = "/Users/me"

    private func area(_ path: String) -> ProtectedArea? {
        ProtectedArea.area(containing: path, home: home)
    }

    @Test(arguments: ["/Users/me/Desktop/x", "/Users/me/Documents", "/Users/me/Downloads/a/b"])
    func theHomeFoldersAskForFolders(path: String) {
        #expect(area(path) == .homeFolders)
    }

    @Test(arguments: ["/Users/me", "/Users/me/Library", "/Users/me/Desktopped", "/Users/other/Documents", "/Applications"])
    func listedWithoutAsking(path: String) {
        #expect(area(path) == nil)
    }

    // MARK: Case and links

    /// The startup disk ignores case, so ~/documents is Documents, and opening it would make macOS ask.
    @Test(arguments: ["/Users/me/documents/x", "/Users/me/DESKTOP", "/users/ME/Downloads"])
    func aDifferentCaseIsTheSameFolder(path: String) {
        #expect(area(path) == .homeFolders)
    }

    /// Where each path's links lead, as `readlink` would say; a path missing from it is no link.
    private func resolving(_ path: String, links: [String: String], looked: inout [String]) -> ProtectedArea? {
        var seen: [String] = []
        let found = ProtectedArea.area(resolving: path, home: home, link: { seen.append($0); return links[$0] })
        looked = seen
        return found
    }

    @Test func aLinkIntoAProtectedFolderIsProtected() {
        var looked: [String] = []
        #expect(resolving("/Users/me/link/sub", links: ["/Users/me/link": "/Users/me/Documents"], looked: &looked) == .homeFolders)
        #expect(resolving("/Users/me/rel/sub", links: ["/Users/me/rel": "Documents/Projects"], looked: &looked) == .homeFolders)
        #expect(resolving("/Users/me/a/x", links: ["/Users/me/a": "/Users/me/b", "/Users/me/b": "/Users/me/Desktop"], looked: &looked) == .homeFolders)
        #expect(resolving("/Users/me/tmp/x", links: ["/Users/me/tmp": "/private/tmp"], looked: &looked) == nil)
    }

    /// Asking whether a part of the path is a link looks at it: nothing in a protected area is looked at.
    @Test func nothingInsideAProtectedFolderIsLookedAt() {
        var looked: [String] = []
        #expect(resolving("/Users/me/Documents/a/b", links: [:], looked: &looked) == .homeFolders)
        // The home folder's own parts are asked about too, so it is found when reached through a link.
        #expect(Set(looked) == ["/Users", "/Users/me"])
        #expect(resolving("/Users/me/link/a", links: ["/Users/me/link": "/Users/me/Documents"], looked: &looked) == .homeFolders)
        #expect(!looked.contains { $0.hasPrefix("/Users/me/Documents") })
    }

    /// A home folder reached through a link is still the home folder once the path's links are followed.
    @Test func aHomeFolderBehindALinkIsStillFound() {
        let links = ["/var": "private/var"]
        let found = ProtectedArea.area(resolving: "/var/home/me/Documents/x", home: "/var/home/me", link: { links[$0] })
        #expect(found == .homeFolders)
    }

    /// The disk follows up to 32 links in a path, so the check follows as many: a chain the disk can open is checked.
    @Test func aLongChainOfLinksIsFollowedAsFarAsTheDiskFollowsIt() {
        var links: [String: String] = [:]
        for hop in 0 ..< 30 {
            links["/Users/me/l\(hop)"] = "/Users/me/l\(hop + 1)"
        }
        links["/Users/me/l30"] = "/Users/me/Documents"
        var looked: [String] = []
        #expect(resolving("/Users/me/l0/x", links: links, looked: &looked) == .homeFolders)
    }

    /// macOS mounts /home on demand and asks before an app reaches it, as it does for a share: a path onto a mount off
    /// this Mac is found where it is mounted, and nothing on the mount is looked at.
    @Test func aPathOntoAMountOffThisMacIsFoundWithoutLookingAtTheMount() {
        let kinds: [String: ProtectedArea.VolumeKind] = ["/System/Volumes/Data": .local, "/System/Volumes/Data/home": .network]
        var looked: [String] = []
        let onNetwork = ProtectedArea.isOnNetworkMount("/home/me/x", volumeKind: { kinds[$0] }, link: { path in
            looked.append(path)
            return path == "/home" ? "/System/Volumes/Data/home" : nil
        })
        #expect(onNetwork)
        #expect(!looked.contains { $0.hasPrefix("/System/Volumes/Data/home") }, "nothing on the mount is looked at")
        #expect(!ProtectedArea.isOnNetworkMount("/System/Volumes/Data/x", volumeKind: { kinds[$0] }, link: { _ in nil }))
    }

    /// Inside an area the user allowed, links are followed on; one the user did not allow is not looked into.
    @Test func anAllowedAreaIsLookedThrough() {
        let links = ["/Users/me/Documents/work": "/Users/me/Desktop/work"]
        let path = "/Users/me/Documents/work/x"
        var looked: [String] = []
        #expect(ProtectedArea.areas(resolving: path, home: home, link: { looked.append($0); return links[$0] }) == [.homeFolders])
        #expect(!looked.contains("/Users/me/Documents/work"))
        looked = []
        #expect(ProtectedArea.areas(resolving: path, home: home, link: { looked.append($0); return links[$0] }, allows: { _ in true }) == [.homeFolders])
        #expect(looked.contains("/Users/me/Documents/work"))
    }

    @Test func aLoopOfLinksEnds() {
        var looked: [String] = []
        let found = resolving("/Users/me/a/x", links: ["/Users/me/a": "/Users/me/b", "/Users/me/b": "/Users/me/a"], looked: &looked)
        #expect(found == nil)
        // Each of the disk's 32 links is asked about with the parts before it.
        #expect(looked.count < 200)
    }
}
