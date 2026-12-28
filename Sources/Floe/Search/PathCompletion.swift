//
//  PathCompletion.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CoreServices
import Foundation
import UniformTypeIdentifiers

/// Completing a path typed into the search: `~/Desk` is the home folder and the start of a name in it.
nonisolated enum PathCompletion {
    /// What an entry is. A link that leads into a protected area is not followed, so what it leads to is not known.
    enum Kind: Sendable {
        case file, folder, unknown
    }

    /// One name in a folder, with when it was last opened anywhere, as Spotlight knows it.
    struct Entry: Equatable, Sendable {
        let name: String
        let kind: Kind
        var lastUsed: Date?

        init(name: String, kind: Kind, lastUsed: Date? = nil) {
            self.name = name
            self.kind = kind
            self.lastUsed = lastUsed
        }

        init(name: String, isFolder: Bool, lastUsed: Date? = nil) {
            self.init(name: name, kind: isFolder ? .folder : .file, lastUsed: lastUsed)
        }

        /// Only an entry known to be a folder completes with a slash.
        var isFolder: Bool {
            kind == .folder
        }

        /// The type whose icon stands for the entry, so the entry itself is not looked at.
        var iconType: UTType {
            switch kind {
            case .folder: .folder
            // A link Floe did not follow shows as a link: what it leads to is not known.
            case .unknown: .symbolicLink
            case .file: UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
            }
        }
    }

    /// Spotlight is asked for the entries' last use only in a folder with at most this many: each is asked about on its own.
    static let spotlightLimit = 500

    /// Whether the text is a path as it is typed: from the root, from the home folder, or a `file://` address.
    static func isPathShaped(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.hasPrefix("/") || text.hasPrefix("~") || text.lowercased().hasPrefix("file://")
    }

    /// The folder the text names up to its last slash, and the start of a name after it. Nil for text with no folder
    /// in it, such as `~` alone or a word. `keepingParents` leaves `..` for the disk to work out, a final one too.
    static func split(_ text: String, home: String, keepingParents: Bool = false) -> (folder: String, rest: String)? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The path as typed, the tilde expanded and a file address decoded; `..` is worked out once it is split.
        let raw: String
        if text.hasPrefix("~/") {
            raw = home + text.dropFirst()
        } else if text.hasPrefix("/") {
            raw = text
        } else if let path = TypedPath.fileAddressPath(text) {
            raw = path
        } else {
            return nil
        }
        guard let slash = raw.lastIndex(of: "/") else { return nil }
        let prefix = String(raw[...slash])
        let rest = String(raw[raw.index(after: slash)...])
        // A final `..` goes up as `../` does, from where a link before it leads, so it is the folder with no name after it.
        if keepingParents, rest == ".." {
            return (raw, "")
        }
        if keepingParents, prefix.split(separator: "/").contains("..") {
            return (String(raw[..<slash]), rest)
        }
        guard let folder = TypedPath.standardized(prefix, home: home) else { return nil }
        return (folder, rest)
    }

    /// The text with the name after its last slash in place of what was typed there, and a slash after a folder's, so
    /// typing goes on inside it. A file address is made again from its decoded folder, the whole path percent-encoded.
    static func completed(_ text: String, with name: String, isFolder: Bool, home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String? {
        let suffix = isFolder ? "/" : ""
        // The search trims what is typed, so a file whose name ends in a space keeps it only in an address.
        if text.lowercased().hasPrefix("file://") || (!isFolder && name.last?.isWhitespace == true) {
            // Made again from the folder its decoded path names, where the name was matched: in the text, an encoded
            // slash such as `%2F` is no slash.
            guard let folder = split(text, home: home)?.folder else { return nil }
            let path = (folder == "/" ? "" : folder) + "/" + name + suffix
            return "file://" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path)
        }
        guard let slash = text.lastIndex(of: "/") else {
            // `~` alone is the home folder's own row.
            return text == "~" && isFolder ? "~/" : nil
        }
        return text[...slash] + name + suffix
    }

    /// What Tab puts in the search for a file row while a path is typed: only for a row in the folder typed in, so the
    /// typed folder's own row and a file found elsewhere leave the text alone. Nil when there is nothing to complete.
    static func completion(of text: String, with file: FileResult, home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isPathShaped(text) else { return nil }
        guard let split = split(text, home: home) else {
            // `~` alone: its own row goes into the home folder.
            return text == "~" && file.url.standardizedFileURL.path == home ? "~/" : nil
        }
        guard file.url.deletingLastPathComponent().path == split.folder, file.url.path != split.folder else { return nil }
        return completed(text, with: file.name, isFolder: file.url.hasDirectoryPath, home: home)
    }

    /// The entries whose name starts with the rest, in any case, best first, then in the order given, which the listing
    /// keeps by name. A hidden entry only for a rest that starts with a dot, as the shell completes, or with showsHidden.
    /// Only the best are kept as the entries are gone through, so a folder of thousands is not sorted on each key.
    static func matches<Score: Comparable>(_ entries: [Entry], rest: String, showsHidden: Bool = false, score: (Entry) -> Score, limit: Int) -> [Entry] {
        guard limit > 0 else { return [] }
        let start = rest.lowercased()
        let hidden = rest.hasPrefix(".")
        var best: [(entry: Entry, score: Score)] = []
        for entry in entries where (showsHidden || entry.name.hasPrefix(".") == hidden) && entry.name.lowercased().hasPrefix(start) {
            let value = score(entry)
            if best.count == limit, value <= best[limit - 1].score {
                continue
            }
            // After every entry with the same score or better: a tie keeps the order given.
            best.insert((entry, value), at: best.firstIndex { $0.score < value } ?? best.count)
            if best.count > limit {
                best.removeLast()
            }
        }
        return best.map(\.entry)
    }

    /// The entries of a folder as they are on disk: none when there is no folder, nil when it is there and cannot be read.
    /// Only the folder is read: each entry's kind comes from the folder's own record of it, so no entry is opened or asked
    /// about. An entry that is itself protected, such as Desktop in the home folder or /Network in the root, would make
    /// macOS ask. A link is followed to tell a folder from a file, /tmp being one, unless it leads into a protected area.
    /// Without followsLinks a link stays one, and where it leads is not looked at.
    /// What is protected is judged from the folder: by default, an area other than the ones it is in itself.
    static func list(
        _ folder: String,
        isProtected: ((String) -> Bool)? = nil,
        followsLinks: Bool = true,
        kind: (String) -> TypedPath.Kind? = TypedPath.kindOnDisk,
        read: (UnsafeMutablePointer<DIR>) -> UnsafeMutablePointer<dirent>? = readdir
    ) -> [Entry]? {
        let isProtected = isProtected ?? protection(listing: folder)
        guard let directory = opendir(folder) else {
            // Nothing there is nothing to list; only a folder that is there and cannot be read is refused.
            return errno == ENOENT || errno == ENOTDIR ? [] : nil
        }
        defer { closedir(directory) }
        var found: [(name: String, type: UInt8)] = []
        while true {
            // End of directory and a failed read both return nil. Only the latter sets errno.
            errno = 0
            guard let record = read(directory) else {
                guard errno == 0 else { return nil }
                break
            }
            var raw = record.pointee.d_name
            let name = withUnsafeBytes(of: &raw) { String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) } ?? ""
            if !name.isEmpty, name != ".", name != ".." {
                found.append((name, record.pointee.d_type))
            }
        }
        return found.map { name, type in
            let path = (folder as NSString).appendingPathComponent(name)
            guard followsLinks || !isLink(path, type: type, isProtected: isProtected) else { return Entry(name: name, kind: .unknown) }
            return Entry(name: name, kind: entryKind(name, type: type, in: folder, isProtected: isProtected, kind: kind))
        }
    }

    /// A disk that does not say what its entries are is asked about this one, unless that would make macOS ask.
    private static func isLink(_ path: String, type: UInt8, isProtected: (String) -> Bool) -> Bool {
        guard Int32(type) == DT_UNKNOWN, !isProtected(path) else { return Int32(type) == DT_LNK }
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK
    }

    static func entryKind(_ name: String, type: UInt8, in folder: String, isProtected: (String) -> Bool, kind: (String) -> TypedPath.Kind?) -> Kind {
        let target: String
        switch Int32(type) {
        case DT_DIR: return .folder
        case DT_LNK:
            let path = (folder as NSString).appendingPathComponent(name)
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { return .unknown }
            target = destination.hasPrefix("/") ? destination : (folder as NSString).appendingPathComponent(destination)
        case DT_UNKNOWN:
            // Some disks, network shares among them, do not say: the entry is looked at, unless that would make macOS ask.
            target = (folder as NSString).appendingPathComponent(name)
        default: return .file
        }
        guard !isProtected(target), let found = kind(target) else { return .unknown }
        return found == .folder ? .folder : .file
    }

    /// The areas a path passes through, its links followed, going on only through those `allows` lets through. Nil
    /// when its links loop.
    typealias Areas = (_ path: String, _ allows: (ProtectedArea) -> Bool) -> [ProtectedArea]?

    /// The areas of a path on this Mac, for the user's own home folder.
    static func areasOnDisk(_ path: String, allows: (ProtectedArea) -> Bool) -> [ProtectedArea]? {
        ProtectedArea.areas(resolving: path, home: FileManager.default.homeDirectoryForCurrentUser.path, allows: allows)
    }

    /// Whether looking at a path from inside the folder being listed could make macOS ask: whether its links lead into
    /// an area the folder is not in itself. The folder was allowed, or it would not be listed, so the rest of its own
    /// areas are looked at as it is: every entry of an allowed share or of Documents, but not a link from Documents
    /// into a cloud folder that was never asked about. A path whose links loop is not looked at: where it leads is not
    /// known. An area `allows` lets through, one macOS asks nothing more about, is looked at as the folder's own are.
    static func protection(
        listing folder: String,
        allows: @escaping (ProtectedArea) -> Bool = { _ in false },
        areas: @escaping Areas = areasOnDisk
    ) -> (String) -> Bool {
        let inside = Set(areas(folder) { _ in true } ?? [])
        let open = { (area: ProtectedArea) in inside.contains(area) || allows(area) }
        return { path in areas(path, open)?.contains { !open($0) } ?? true }
    }

    /// Use older than this is left out, as it says little about what the user opens now.
    static let lastUseWindow: TimeInterval = 90 * 86400

    /// When each entry of a folder was last opened, wherever it was opened from, by name. Each entry is asked about on
    /// its own: a query over the folder would also search everything below it, which under / or the home folder is
    /// most of the disk. An entry in a protected area the folder is not in, its links followed, or a link that may lead
    /// into one, is not asked about, since Spotlight looks at the entry itself. Stops early once the task it runs in is
    /// cancelled.
    static func lastUsed(in folder: String, of entries: [Entry], now: Date = Date(), isProtected: ((String) -> Bool)? = nil, read: (URL) -> Date?) -> [String: Date] {
        let isProtected = isProtected ?? protection(listing: folder)
        var used: [String: Date] = [:]
        for entry in entries where entry.kind != .unknown {
            guard !Task.isCancelled else { break }
            let path = (folder as NSString).appendingPathComponent(entry.name)
            guard !isProtected(path),
                  let date = read(URL(fileURLWithPath: path, isDirectory: entry.isFolder)), now.timeIntervalSince(date) <= lastUseWindow
            else { continue }
            used[entry.name] = date
        }
        return used
    }

    /// When the file at the URL was last opened, as Spotlight's index has it; nil when it was never opened or is not indexed.
    @Sendable static func spotlightLastUsed(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
