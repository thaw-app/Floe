//
//  JSONFile.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import Synchronization

/// A value kept as one JSON file. The stores read it each time, because Settings is another process and writes it too.
nonisolated enum JSONFile {
    /// Files that are there and could not be read, by path. What was made in their place must not overwrite them.
    private static let unread = Mutex<Set<String>>([])
    /// Files whose last save failed, by path, so a list in memory holds what its file does not.
    private static let unsaved = Mutex<Set<String>>([])
    /// What a copy's name has after the file's: of one never read here, and of one damaged after it was.
    private static let unreadableEnding = ".unreadable-"
    private static let replacedEnding = ".now-unreadable-"

    /// Nil when the file is missing or does not hold the value. A file that is there but could not be read is logged,
    /// and the next write keeps a copy of it.
    static func read<Value: Decodable>(_: Value.Type = Value.self, from file: URL) -> Value? {
        do {
            let value = try JSONDecoder().decode(Value.self, from: Data(contentsOf: file))
            unread.withLock { _ = $0.remove(file.path) }
            return value
        } catch CocoaError.fileReadNoSuchFile {
            unread.withLock { _ = $0.remove(file.path) }
        } catch {
            if unread.withLock({ $0.insert(file.path).inserted }) {
                Log.app.error("\(file.lastPathComponent) could not be read: \(error)")
            }
        }
        return nil
    }

    /// The folder the file sits in is made when it is missing. False when nothing was written, and the file is as it was.
    /// A file that could not be read is kept by a hard link, which a test makes fail as a volume that has none does.
    @discardableResult
    static func write<Value: Codable>(_ value: Value, to file: URL, linking link: (URL, URL) throws -> Void = FileManager.default.linkItem(at:to:)) -> Bool {
        do {
            let data = try JSONEncoder().encode(value)
            // The file may have been damaged since it was read here. One already known to be unread is not read again:
            // the value was made without it, so it is set aside even when it is whole by now.
            let isKnown = !isUnread(file)
            if isKnown {
                _ = read(Value.self, from: file)
            }
            let aside = try setAsideUnread(file, as: isKnown ? replacedEnding : unreadableEnding, link: link)
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file, options: .atomic)
            } catch {
                if let aside {
                    dropCopy(aside, of: file)
                }
                throw error
            }
            unsaved.withLock { _ = $0.remove(file.path) }
            return true
        } catch {
            unsaved.withLock { _ = $0.insert(file.path) }
            Log.app.error("\(file.lastPathComponent) was not saved: \(error)")
            return false
        }
    }

    /// Deletes the file and the copies set aside from it, for what the user asked to forget.
    static func remove(_ file: URL) {
        try? FileManager.default.removeItem(at: file)
        for name in copies(of: file, ending: unreadableEnding).union(copies(of: file, ending: replacedEnding)) {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent().appendingPathComponent(name))
        }
    }

    /// Whether the last read here found the file there and could not read it.
    static func isUnread(_ file: URL) -> Bool {
        unread.withLock { $0.contains(file.path) }
    }

    /// Whether the last save here did not reach the file.
    static func isUnsaved(_ file: URL) -> Bool {
        unsaved.withLock { $0.contains(file.path) }
    }

    /// The names of the copies whose contents are missing from the file, set aside by this process or the other. One
    /// damaged after it was read is not among them: what it held was written again.
    static func copies(of file: URL) -> Set<String> {
        copies(of: file, ending: unreadableEnding)
    }

    private static func copies(of file: URL, ending: String) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)) ?? []
        return Set(names.filter { $0.hasPrefix(file.lastPathComponent + ending) })
    }

    /// Where the file was kept, or nil when there was nothing to keep. Throws when it could not be, so it must stay as it is.
    /// It is a link, or a copy on a volume that has no links, so the file is in its place until the write replaces it:
    /// Sync takes a missing file for deleted items.
    private static func setAsideUnread(_ file: URL, as ending: String, link: (URL, URL) throws -> Void) throws -> URL? {
        try unread.withLock { unread in
            guard unread.contains(file.path) else { return nil }
            let aside = file.deletingLastPathComponent().appendingPathComponent(file.lastPathComponent + ending + UUID().uuidString)
            do {
                try link(file, aside)
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
                // Gone since it was read, so there is nothing to keep.
                unread.remove(file.path)
                return nil
            } catch {
                try FileManager.default.copyItem(at: file, to: aside)
            }
            Log.app.notice("\(file.lastPathComponent) was kept as \(aside.lastPathComponent)")
            unread.remove(file.path)
            return aside
        }
    }

    /// The file was not replaced, so it is still the one that could not be read.
    private static func dropCopy(_ aside: URL, of file: URL) {
        try? FileManager.default.removeItem(at: aside)
        unread.withLock { _ = $0.insert(file.path) }
    }
}

/// Files and folders that hold what the user copied or ran.
nonisolated enum PrivateStorage {
    static func restrict(_ url: URL, to permissions: Int) {
        try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

    /// Writes a file that only its owner can read from the moment it is there, for a folder others can look into.
    /// The data goes into a file of another name beside it, made for its owner alone, which takes the name once it is
    /// whole. Restricting a file after it was written leaves it open to the others in between.
    static func write(_ data: Data, to file: URL) throws {
        let unfinished = file.deletingLastPathComponent().appendingPathComponent(".floe-unfinished-\(UUID().uuidString)")
        let descriptor = open(unfinished.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw posixError() }
        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            guard rename(unfinished.path, file.path) == 0 else { throw posixError() }
        } catch {
            try? FileManager.default.removeItem(at: unfinished)
            throw error
        }
    }

    /// Why the system call before this one failed.
    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// Time Machine skips it. A file replaced by an atomic write loses the mark, so mark it after each write.
    static func excludeFromBackups(_ url: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = url
        try? url.setResourceValues(values)
    }
}

/// Text made safe to sit inside a link.
nonisolated enum LinkText {
    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    /// Everything but letters, digits, four marks and `kept` is escaped, so no character of the text ends the link early.
    static func escaped(_ text: String, keeping kept: String = "") -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved.union(CharacterSet(charactersIn: kept))) ?? ""
    }
}
