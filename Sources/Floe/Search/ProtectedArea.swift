//
//  ProtectedArea.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Darwin
import Foundation

/// A part of the disk macOS asks the user about before Floe may list it. Whether it may cannot be learned without
/// listing it, and listing it is what asks, so nothing in an area is read until the user has asked for it from Floe.
nonisolated enum ProtectedArea: Hashable, Sendable {
    /// Desktop, Documents and Downloads, which the Folders permission asks for together.
    case homeFolders
    case iCloudDrive
    /// One cloud provider's files, by the name of its folder in ~/Library/CloudStorage, such as `Dropbox`.
    case cloudStorage(String)
    /// A disk plugged into this Mac, mounted in /Volumes.
    case removableVolume
    case networkVolume
    /// The folders other apps keep their data in.
    case otherAppsData
    /// Mail, Messages and Safari's data. macOS never asks for these: only Full Disk Access opens them.
    case fullDiskAccess

    /// How a volume is stored, as the mount table says: on this Mac's own disks, or off it.
    enum VolumeKind: Sendable {
        case local, network
    }

    private static let homeFolderNames: Set<String> = ["desktop", "documents", "downloads"]
    private static let fullDiskAccessNames: Set<String> = ["mail", "messages", "safari"]

    /// The area a path is in, or nil when macOS lets Floe list it without asking. Names are compared in any case, as
    /// the startup disk compares them: ~/documents is Documents. Nothing here reads the disk; a volume's kind comes
    /// from the mount table, which answers without waiting on a share that is out of reach.
    static func area(containing path: String, home: String, volumeKind: (String) -> VolumeKind? = mountedVolumeKinds()) -> ProtectedArea? {
        let parts = path.split(separator: "/").map(String.init)
        let lower = parts.map { $0.lowercased() }
        // The network's servers are mounted under /Network as they are asked for. Any other mount that is not on this
        // Mac's own disks is a network volume too, wherever it is, as /home, which macOS mounts on demand, is. It is
        // found where it is mounted: following a path's links checks each part on the way.
        if lower.first == "network" || volumeKind(path) == .network {
            return .networkVolume
        }
        if parts.count >= 2, lower[0] == "volumes" {
            return volumeKind("/Volumes/" + parts[1]).map { $0 == .network ? .networkVolume : .removableVolume }
        }
        let homeParts = home.split(separator: "/").map { $0.lowercased() }
        guard lower.count > homeParts.count, Array(lower.prefix(homeParts.count)) == homeParts else { return nil }
        let inside = Array(parts.dropFirst(homeParts.count))
        let insideLower = Array(lower.dropFirst(homeParts.count))
        if homeFolderNames.contains(insideLower[0]) {
            return .homeFolders
        }
        guard insideLower[0] == "library", inside.count >= 2 else { return nil }
        switch insideLower[1] {
        case "mobile documents": return .iCloudDrive
        case "cloudstorage": return inside.count >= 3 ? .cloudStorage(inside[2]) : nil
        // An app group's folder is another app's data as much as its container is, and macOS asks the same way.
        case "containers", "group containers": return inside.count >= 3 ? .otherAppsData : nil
        case let name where fullDiskAccessNames.contains(name): return .fullDiskAccess
        default: return nil
        }
    }

    /// The area that decides whether a path may be read, once its links are followed: ~/work, a link to
    /// ~/Documents/Work, is in Documents. That is the first area on the way that `allows` does not let through, or the
    /// last one when it lets all through. A path whose links loop is in none: there is nothing there to read, and
    /// opening it fails as the walk did.
    static func area(
        resolving path: String,
        home: String,
        volumeKind: (String) -> VolumeKind? = mountedVolumeKinds(),
        link: (String) -> String? = { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) },
        allows: (ProtectedArea) -> Bool = { _ in false }
    ) -> ProtectedArea? {
        guard let met = areas(resolving: path, home: home, volumeKind: volumeKind, link: link, allows: allows) else { return nil }
        return met.first { !allows($0) } ?? met.last
    }

    /// The areas a path passes through, in order, once its links are followed. Each part is asked whether it is a link
    /// only while the path so far is in no area, or in one that `allows` lets through, as one the user allowed: nothing
    /// in any other area is looked at, so the list ends with it. A link in an allowed Documents may lead into a cloud
    /// folder that was never asked about. The home folder's own links are followed too, so a home reached through a
    /// link still matches the path. Nil when the links loop before the walk ends: the areas met by then are not all of
    /// the path's.
    static func areas(
        resolving path: String,
        home: String,
        volumeKind: (String) -> VolumeKind? = mountedVolumeKinds(),
        link: (String) -> String? = { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) },
        allows: (ProtectedArea) -> Bool = { _ in false }
    ) -> [ProtectedArea]? {
        let home = walk(home, link: link) { _ in false } ?? home
        var met: [ProtectedArea] = []
        let end = walk(path, link: link) { part in
            guard let found = area(containing: part, home: home, volumeKind: volumeKind) else { return false }
            if met.last != found {
                met.append(found)
            }
            return !allows(found)
        }
        return end == nil ? nil : met
    }

    /// Follows the links in a path part by part, until `stops` holds for the path so far, and answers where it ended.
    /// Nil for a path whose links go on longer than the disk follows them, as a loop does: opening it fails the same way.
    private static func walk(_ path: String, link: (String) -> String?, stops: (String) -> Bool) -> String? {
        var pending = path.split(separator: "/").map(String.init)
        var resolved: [String] = []
        var hops = 0
        while !pending.isEmpty {
            let part = pending.removeFirst()
            if part == "." {
                continue
            }
            if part == ".." {
                _ = resolved.popLast()
                continue
            }
            resolved.append(part)
            let current = "/" + resolved.joined(separator: "/")
            if stops(current) {
                return current
            }
            guard let destination = link(current) else { continue }
            hops += 1
            guard hops <= maxLinkHops else { return nil }
            resolved.removeLast()
            if destination.hasPrefix("/") {
                resolved = []
            }
            pending = destination.split(separator: "/").map(String.init) + pending
        }
        return "/" + resolved.joined(separator: "/")
    }

    /// As many links as the disk follows in one path: a path it can open is followed to its end.
    private static let maxLinkHops = Int(MAXSYMLINKS)

    /// The kind of the volume mounted right at the path, or nil when none is.
    static func mountedVolumeKind(_ path: String) -> VolumeKind? {
        mountedVolumeKinds()(path)
    }

    /// The kind of each volume mounted, by where it is mounted in any case, from one read of the mount table: a path
    /// is checked part by part, and each part would read the whole table again. `MNT_NOWAIT` reads the table the kernel
    /// keeps, so a network share that stopped answering does not hold the search up. The table is copied into a buffer
    /// of this call's own: `getmntinfo` shares one between callers, and a listing may read it while the search does.
    static func mountedVolumeKinds() -> (String) -> VolumeKind? {
        var table: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&table, MNT_NOWAIT)
        guard let table else { return { _ in nil } }
        defer { free(table) }
        var kinds: [String: VolumeKind] = [:]
        for mount in UnsafeBufferPointer(start: table, count: Int(max(0, count))) {
            var name = mount.f_mntonname
            guard let point = withUnsafeBytes(of: &name, { String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) })?.lowercased(),
                  kinds[point] == nil
            else { continue }
            kinds[point] = mount.f_flags & UInt32(MNT_LOCAL) != 0 ? .local : .network
        }
        return { kinds[$0.lowercased()] }
    }

    /// Whether macOS shows a prompt for the area. Full Disk Access is only ever switched on in System Settings.
    var asksMacOS: Bool {
        self != .fullDiskAccess
    }

    /// The area as a sentence names it.
    var name: String {
        switch self {
        case .homeFolders: String(localized: "Desktop, Documents and Downloads", bundle: .floe, comment: "Three folders, in a sentence such as: Allow access to Desktop, Documents and Downloads.")
        case .iCloudDrive: FileResult.iCloudDriveName
        // A provider's folder is its name, then a dash and the account: GoogleDrive-me@example.com.
        case let .cloudStorage(folder): String(folder.prefix { $0 != "-" })
        case .removableVolume: String(localized: "this disk", bundle: .floe, comment: "A disk plugged into the Mac, in a sentence such as: Allow access to this disk.")
        case .networkVolume: String(localized: "this network share", bundle: .floe, comment: "In a sentence such as: Allow access to this network share.")
        case .otherAppsData: String(localized: "other apps' data", bundle: .floe, comment: "In a sentence such as: Allow access to other apps' data.")
        case .fullDiskAccess: String(localized: "this folder without Full Disk Access", bundle: .floe, comment: "Full Disk Access is the name of a permission in System Settings. In a sentence such as: Floe can't read this folder without Full Disk Access.")
        }
    }

    /// Set once the user has asked for the area from Floe: from then on a folder that cannot be listed was refused.
    var askedKey: String {
        switch self {
        case .homeFolders: "permissions.folders.asked"
        case .iCloudDrive: "permissions.paths.iCloudDrive.asked"
        // Folder names are compared in any case, so the flag is too.
        case let .cloudStorage(folder): "permissions.paths.cloudStorage.\(folder.lowercased()).asked"
        case .removableVolume: "permissions.paths.removableVolume.asked"
        case .networkVolume: "permissions.paths.networkVolume.asked"
        case .otherAppsData: "permissions.paths.otherAppsData.asked"
        case .fullDiskAccess: "permissions.paths.fullDiskAccess.asked"
        }
    }

    /// Two areas are one when they share their flag. The startup disk ignores case, so a cloud folder typed as
    /// CloudStorage/dropbox and reached through a link as CloudStorage/Dropbox is one folder; each keeps the spelling it
    /// was found with for its name.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.askedKey == rhs.askedKey
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(askedKey)
    }

    /// The page of Privacy & Security where the user allows the area after refusing it.
    var settingsURL: URL? {
        let pane = switch self {
        case .fullDiskAccess: "Privacy_AllFiles"
        case .otherAppsData: "Privacy"
        default: "Privacy_FilesAndFolders"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")
    }
}
