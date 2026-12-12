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

    /// How a volume is stored, as the mount table says: on this Mac's own disks, or off it.
    enum VolumeKind: Sendable {
        case local, network
    }

    private static let homeFolderNames: Set<String> = ["desktop", "documents", "downloads"]

    /// The area a path is in, or nil when macOS lets Floe list it without asking. Names are compared in any case, as
    /// the startup disk compares them: ~/documents is Documents. Nothing here reads the disk.
    static func area(containing path: String, home: String) -> ProtectedArea? {
        let lower = path.split(separator: "/").map { $0.lowercased() }
        let homeParts = home.split(separator: "/").map { $0.lowercased() }
        guard lower.count > homeParts.count, Array(lower.prefix(homeParts.count)) == homeParts else { return nil }
        return homeFolderNames.contains(lower[homeParts.count]) ? .homeFolders : nil
    }

    /// The area that decides whether a path may be read, once its links are followed: ~/work, a link to
    /// ~/Documents/Work, is in Documents. That is the first area on the way that `allows` does not let through, or the
    /// last one when it lets all through.
    static func area(
        resolving path: String,
        home: String,
        link: (String) -> String? = { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) },
        allows: (ProtectedArea) -> Bool = { _ in false }
    ) -> ProtectedArea? {
        let met = areas(resolving: path, home: home, link: link, allows: allows)
        return met.first { !allows($0) } ?? met.last
    }

    /// The areas a path passes through, in order, once its links are followed. Each part is asked whether it is a link
    /// only while the path so far is in no area, or in one that `allows` lets through, as one the user allowed: nothing
    /// in any other area is looked at, so the list ends with it. A link in an allowed Documents may lead into a cloud
    /// folder that was never asked about. The home folder's own links are followed too, so a home reached through a
    /// link still matches the path.
    static func areas(
        resolving path: String,
        home: String,
        link: (String) -> String? = { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) },
        allows: (ProtectedArea) -> Bool = { _ in false }
    ) -> [ProtectedArea] {
        let home = walk(home, link: link) { _ in false } ?? home
        var met: [ProtectedArea] = []
        _ = walk(path, link: link) { part in
            guard let found = area(containing: part, home: home) else { return false }
            if met.last != found {
                met.append(found)
            }
            return !allows(found)
        }
        return met
    }

    /// Whether a path, its links followed, leads onto a mount that is not on this Mac's own disks, such as a share or
    /// /home, which macOS mounts on demand. macOS asks before an app reaches one, so nothing on it is looked at: the
    /// path is followed only as far as where it is mounted.
    static func isOnNetworkMount(
        _ path: String,
        volumeKind: (String) -> VolumeKind? = mountedVolumeKind,
        link: (String) -> String? = { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) }
    ) -> Bool {
        var found = false
        _ = walk(path, link: link) { part in
            found = volumeKind(part) == .network
            return found
        }
        return found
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

    /// The kind of the volume mounted right at the path, or nil when none is. `MNT_NOWAIT` reads the table the kernel
    /// keeps, so a network share that stopped answering does not hold the search up. The table is copied into a buffer
    /// of this call's own: `getmntinfo` shares one between callers, and a listing may read it while the search does.
    static func mountedVolumeKind(_ path: String) -> VolumeKind? {
        var table: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&table, MNT_NOWAIT)
        guard let table else { return nil }
        defer { free(table) }
        let wanted = path.lowercased()
        for mount in UnsafeBufferPointer(start: table, count: Int(max(0, count))) {
            var name = mount.f_mntonname
            let point = withUnsafeBytes(of: &name) { String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) }
            if point?.lowercased() == wanted {
                return mount.f_flags & UInt32(MNT_LOCAL) != 0 ? .local : .network
            }
        }
        return nil
    }

    /// The area as a sentence names it.
    var name: String {
        switch self {
        case .homeFolders: String(localized: "Desktop, Documents and Downloads", bundle: .floe, comment: "Three folders, in a sentence such as: Allow access to Desktop, Documents and Downloads.")
        }
    }

    /// Set once the user has asked for the area from Floe: from then on a folder that cannot be listed was refused.
    var askedKey: String {
        switch self {
        case .homeFolders: "permissions.folders.asked"
        }
    }
}
