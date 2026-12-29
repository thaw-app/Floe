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

    /// Nil when the file is missing or does not hold the value. A file that is there but could not be read is logged,
    /// and the next write moves it aside first.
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

    /// The folder the file sits in is made when it is missing. False when nothing was written.
    @discardableResult
    static func write(_ value: some Encodable, to file: URL) -> Bool {
        guard setAsideUnread(file) else { return false }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? JSONEncoder().encode(value).write(to: file, options: .atomic)) != nil
    }

    /// Deletes the file and the copies set aside from it, for what the user asked to forget.
    static func remove(_ file: URL) {
        try? FileManager.default.removeItem(at: file)
        for name in copies(of: file) {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent().appendingPathComponent(name))
        }
    }

    /// Whether the last read here found the file there and could not read it.
    static func isUnread(_ file: URL) -> Bool {
        unread.withLock { $0.contains(file.path) }
    }

    /// The names of the copies set aside from the file, by this process or the other.
    static func copies(of file: URL) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)) ?? []
        return Set(names.filter { $0.hasPrefix(asidePrefix(of: file)) })
    }

    /// False when the file could not be read and could not be moved either, so it must stay as it is.
    private static func setAsideUnread(_ file: URL) -> Bool {
        unread.withLock { unread in
            guard unread.contains(file.path) else { return true }
            let aside = file.deletingLastPathComponent().appendingPathComponent(asidePrefix(of: file) + UUID().uuidString)
            do {
                try FileManager.default.moveItem(at: file, to: aside)
                Log.app.notice("\(file.lastPathComponent) was kept as \(aside.lastPathComponent)")
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
                // Gone since it was read, so there is nothing to keep.
            } catch {
                Log.app.error("\(file.lastPathComponent) could not be set aside, so nothing was saved: \(error)")
                return false
            }
            unread.remove(file.path)
            return true
        }
    }

    private static func asidePrefix(of file: URL) -> String {
        file.lastPathComponent + ".unreadable-"
    }
}

/// Files and folders that hold what the user copied or ran.
nonisolated enum PrivateStorage {
    static func restrict(_ url: URL, to permissions: Int) {
        try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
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
