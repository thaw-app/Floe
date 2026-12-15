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

    private func area(_ path: String, volume: ProtectedArea.VolumeKind? = nil) -> ProtectedArea? {
        ProtectedArea.area(containing: path, home: home, volumeKind: { _ in volume })
    }

    @Test(arguments: [
        ("/Users/me/Library/Mobile Documents/com~apple~CloudDocs/x", ProtectedArea.iCloudDrive),
        ("/Users/me/Library/Mobile Documents", .iCloudDrive),
        ("/Users/me/Library/CloudStorage/Dropbox/a", .cloudStorage("Dropbox")),
        ("/Users/me/Library/CloudStorage/GoogleDrive-me@example.com/My Drive", .cloudStorage("GoogleDrive-me@example.com")),
        ("/Users/me/Library/Containers/com.x.app/Data", .otherAppsData),
        ("/Users/me/Library/Group Containers/group.com.x.app/Library", .otherAppsData),
        ("/Users/me/library/group containers/group.com.x.app", .otherAppsData),
        ("/Users/me/Library/Mail/V10", .fullDiskAccess),
        ("/Users/me/Library/Messages", .fullDiskAccess),
        ("/Users/me/Library/Safari", .fullDiskAccess),
        ("/Users/me/Desktop/x", .homeFolders),
    ])
    func areasByPath(path: String, expected: ProtectedArea) {
        #expect(area(path) == expected)
    }

    @Test(arguments: ["/Users/me/Library", "/Users/me/Library/CloudStorage", "/Users/me/Library/Containers", "/Users/me/Library/Group Containers", "/Users/me/Library/Mailbox", "/Applications", "/Volumes"])
    func listedWithoutAsking(path: String) {
        #expect(area(path) == nil)
    }

    @Test func volumesByKind() {
        #expect(area("/Volumes/Share/x", volume: .network) == .networkVolume)
        #expect(area("/Volumes/Stick", volume: .local) == .removableVolume)
        #expect(area("/Volumes/Macintosh HD/Users", volume: nil) == nil, "the startup disk is not mounted there")
    }

    @Test func fullDiskAccessIsNeverAskedFor() {
        #expect(!ProtectedArea.fullDiskAccess.asksMacOS)
        let asked: [ProtectedArea] = [.homeFolders, .iCloudDrive, .cloudStorage("Dropbox"), .removableVolume, .networkVolume, .otherAppsData]
        // Worked out before #expect: a key path passed to a call inside it does not compile.
        let allAsk = asked.allSatisfy(\.asksMacOS)
        #expect(allAsk)
    }

    @Test func eachAreaHasItsOwnFlag() {
        let areas: [ProtectedArea] = [.homeFolders, .iCloudDrive, .cloudStorage("Dropbox"), .cloudStorage("Box"), .removableVolume, .networkVolume, .otherAppsData]
        #expect(Set(areas.map(\.askedKey)).count == areas.count)
        #expect(ProtectedArea.homeFolders.askedKey == "permissions.folders.asked")
        #expect(ProtectedArea.iCloudDrive.askedKey == "permissions.paths.iCloudDrive.asked")
    }

    @Test func everyAreaOpensAPageInSystemSettings() {
        let areas: [ProtectedArea] = [.homeFolders, .iCloudDrive, .cloudStorage("Dropbox"), .removableVolume, .networkVolume, .otherAppsData, .fullDiskAccess]
        #expect(areas.allSatisfy { $0.settingsURL?.scheme == "x-apple.systempreferences" })
        #expect(ProtectedArea.fullDiskAccess.settingsURL?.query == "Privacy_AllFiles")
    }

    /// macOS mounts /home on demand and asks before an app reaches it, as it does for a share: a mount that is not on this
    /// Mac's own disks is a network volume wherever it is.
    @Test func aMountOffThisMacIsANetworkVolumeWhereverItIs() {
        let kinds: [String: ProtectedArea.VolumeKind] = ["/System/Volumes/Data": .local, "/System/Volumes/Data/home": .network]
        #expect(ProtectedArea.area(containing: "/System/Volumes/Data/home", home: home, volumeKind: { kinds[$0] }) == .networkVolume)
        #expect(ProtectedArea.area(containing: "/System/Volumes/Data", home: home, volumeKind: { kinds[$0] }) == nil)
        var looked: [String] = []
        let found = ProtectedArea.area(resolving: "/home/me/x", home: home, volumeKind: { kinds[$0] }, link: { path in
            looked.append(path)
            return path == "/home" ? "/System/Volumes/Data/home" : nil
        })
        #expect(found == .networkVolume)
        #expect(!looked.contains { $0.hasPrefix("/System/Volumes/Data/home") }, "nothing on the mount is looked at")
    }

    @Test func theMountTableKnowsTheStartupDiskIsNoVolume() {
        #expect(ProtectedArea.mountedVolumeKind("/Volumes/Floe-no-such-volume") == nil)
    }

    /// One read of the table answers for every part of a path, in any case, as the single lookup does.
    @Test func oneReadOfTheMountTableAnswersForEveryPath() {
        let kinds = ProtectedArea.mountedVolumeKinds()
        #expect(kinds("/") == .local)
        #expect(kinds("/") == ProtectedArea.mountedVolumeKind("/"))
        #expect(kinds("/Volumes/Floe-no-such-volume") == nil)
        #expect(kinds("/Users") == ProtectedArea.mountedVolumeKind("/Users"))
    }

    // MARK: Case and links

    /// The startup disk ignores case, so ~/documents is Documents, and opening it would make macOS ask.
    @Test(arguments: [
        ("/Users/me/documents/x", ProtectedArea.homeFolders),
        ("/Users/me/DESKTOP", .homeFolders),
        ("/users/ME/Library/mobile documents/x", .iCloudDrive),
        ("/Users/me/library/containers/com.x.app", .otherAppsData),
        ("/Users/me/Library/MAIL", .fullDiskAccess),
    ])
    func aDifferentCaseIsTheSameFolder(path: String, expected: ProtectedArea) {
        #expect(area(path) == expected)
    }

    @Test func aVolumeIsFoundWhateverItsCase() {
        var asked: [String] = []
        // The table names the mount as macOS wrote it; the path typed may spell it in another case.
        let found = ProtectedArea.area(containing: "/volumes/share/x", home: home, volumeKind: { asked.append($0); return $0.lowercased() == "/volumes/share" ? .network : nil })
        #expect(found == .networkVolume)
        #expect(asked.map { $0.lowercased() }.contains("/volumes/share"))
    }

    @Test(arguments: ["/Network", "/Network/Servers/nas", "/network/x"])
    func theNetworkFolderIsANetworkVolume(path: String) {
        #expect(area(path) == .networkVolume)
    }

    /// Where each path's links lead, as `readlink` would say; a path missing from it is no link.
    private func resolving(_ path: String, links: [String: String], looked: inout [String]) -> ProtectedArea? {
        var seen: [String] = []
        let found = ProtectedArea.area(resolving: path, home: home, volumeKind: { _ in nil }, link: { seen.append($0); return links[$0] })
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
        let found = ProtectedArea.area(resolving: "/var/home/me/Documents/x", home: "/var/home/me", volumeKind: { _ in nil }, link: { links[$0] })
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

    /// Folder names are compared in any case, so one cloud folder typed two ways is asked about once.
    @Test func aCloudFolderTypedInAnotherCaseSharesItsFlag() {
        #expect(ProtectedArea.cloudStorage("Dropbox").askedKey == ProtectedArea.cloudStorage("dropbox").askedKey)
    }

    /// The flag is the area's identity, so a cloud folder in another case is the same area, and another provider is not.
    @Test func aCloudFolderInAnotherCaseIsTheSameArea() {
        #expect(ProtectedArea.cloudStorage("dropbox") == .cloudStorage("Dropbox"))
        #expect(Set<ProtectedArea>([.cloudStorage("dropbox"), .cloudStorage("Dropbox")]).count == 1)
        #expect(ProtectedArea.cloudStorage("Dropbox") != .cloudStorage("Box"))
        #expect(ProtectedArea.cloudStorage("dropbox").name == "dropbox", "the name keeps the spelling it was found with")
        let links = ["/Users/me/Library/CloudStorage/dropbox/work": "/Users/me/Library/CloudStorage/Dropbox/Work"]
        let met = ProtectedArea.areas(resolving: "/Users/me/Library/CloudStorage/dropbox/work/x", home: home, volumeKind: { _ in nil }, link: { links[$0] }, allows: { $0 == .cloudStorage("dropbox") })
        #expect(met == [.cloudStorage("dropbox")], "the link stays in the folder the listing is in")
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

    /// An area the user allowed is looked through to the next one: a link in Documents may lead into a cloud folder
    /// that was never asked about.
    @Test func anAllowedAreaIsLookedThroughToTheNextOne() {
        let links = ["/Users/me/Documents/work": "/Users/me/Library/CloudStorage/Dropbox"]
        let path = "/Users/me/Documents/work/x"
        #expect(ProtectedArea.area(resolving: path, home: home, volumeKind: { _ in nil }, link: { links[$0] }) == .homeFolders)
        #expect(ProtectedArea.area(resolving: path, home: home, volumeKind: { _ in nil }, link: { links[$0] }, allows: { $0 == .homeFolders }) == .cloudStorage("Dropbox"))
        #expect(ProtectedArea.areas(resolving: path, home: home, volumeKind: { _ in nil }, link: { links[$0] }, allows: { _ in true }) == [.homeFolders, .cloudStorage("Dropbox")])
        // With nothing further along, the area that decides is the allowed one the path is in.
        #expect(ProtectedArea.area(resolving: "/Users/me/Documents/a", home: home, volumeKind: { _ in nil }, link: { _ in nil }, allows: { $0 == .homeFolders }) == .homeFolders)
    }

    @Test func aLoopOfLinksEnds() {
        var looked: [String] = []
        let found = resolving("/Users/me/a/x", links: ["/Users/me/a": "/Users/me/b", "/Users/me/b": "/Users/me/a"], looked: &looked)
        #expect(found == nil)
        // Each of the disk's 32 links is asked about with the parts before it.
        #expect(looked.count < 200)
    }

    /// A loop inside an allowed Documents ends the walk early: the areas met by then are not reported as the path's.
    @Test func aLoopInsideAnAllowedAreaIsInNoArea() {
        let links = ["/Users/me/Documents/a": "/Users/me/Documents/b", "/Users/me/Documents/b": "/Users/me/Documents/a"]
        let path = "/Users/me/Documents/a/x"
        #expect(ProtectedArea.areas(resolving: path, home: home, volumeKind: { _ in nil }, link: { links[$0] }, allows: { _ in true }) == nil)
        #expect(ProtectedArea.area(resolving: path, home: home, volumeKind: { _ in nil }, link: { links[$0] }, allows: { $0 == .homeFolders }) == nil)
        #expect(ProtectedArea.area(resolving: path, home: home, volumeKind: { _ in nil }, link: { links[$0] }) == .homeFolders, "an area not allowed is still asked for first")
    }

    /// `getmntinfo` hands every caller the same buffer; a listing and the search may read the table at once.
    @Test func theMountTableCanBeReadFromManyThreadsAtOnce() {
        DispatchQueue.concurrentPerform(iterations: 200) { index in
            _ = ProtectedArea.mountedVolumeKind("/Volumes/Floe-no-such-volume-\(index)")
        }
        #expect(ProtectedArea.mountedVolumeKind("/Volumes/Floe-no-such-volume") == nil)
    }
}
