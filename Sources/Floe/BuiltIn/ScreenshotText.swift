//
//  ScreenshotText.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// The text read in each screenshot, kept in Floe's caches so a screenshot is read once and not at every search.
/// A screenshot whose file changed since is read again, and one that is gone is dropped at the next save.
/// Screenshots hold passwords and codes, so the file is sealed as the clipboard history is, and only its owner can
/// read it.
actor ScreenshotTextStore {
    struct Entry: Codable, Equatable {
        var modified: Date
        var text: String
    }

    static let fileName = "ScreenshotText.json"

    /// The store in Floe's caches folder, beside the file index.
    static var appFile: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Floe/\(fileName)")
    }

    private let file: URL
    private let seal: @Sendable () -> ClipboardSeal
    private let exists: @Sendable (String) -> Bool
    private var entries: [String: Entry]?
    private var changed = false
    /// Set by forget, after which nothing more is kept: a search still reading may finish after it.
    private var isForgotten = false

    init(
        file: URL,
        seal: @autoclosure @escaping @Sendable () -> ClipboardSeal = .app,
        exists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        self.file = file
        self.seal = seal
        self.exists = exists
    }

    /// What was read from each screenshot that has not changed since, by path.
    func texts(for shots: [Screenshot]) -> [String: String] {
        let entries = loaded()
        var texts: [String: String] = [:]
        for shot in shots {
            if let entry = entries[shot.id], entry.modified == shot.modified {
                texts[shot.id] = entry.text
            }
        }
        return texts
    }

    /// The screenshots still to read, in the order given: those never read, and those changed since.
    func unread(_ shots: [Screenshot]) -> [Screenshot] {
        let entries = loaded()
        return shots.filter { entries[$0.id]?.modified != $0.modified }
    }

    func record(_ text: String, for shot: Screenshot) {
        guard !isForgotten else { return }
        _ = loaded()
        entries?[shot.id] = Entry(modified: shot.modified, text: text)
        changed = true
    }

    /// Writes what changed, dropping the screenshots that are gone: those not among the ones found whose file is
    /// not there either. A screenshot another showing of the view found since is kept, as its file is there. Nothing
    /// is written when nothing changed or went. What the file holds that this store does not is kept too.
    func save(keeping shots: [Screenshot]) {
        guard !isForgotten else { return }
        var entries = loaded()
        let found = Set(shots.map(\.id))
        let isKept = { (path: String) in found.contains(path) || self.exists(path) }
        guard changed || entries.keys.contains(where: { !isKept($0) }) else { return }
        entries.merge(read()) { mine, _ in mine }
        entries = entries.filter { isKept($0.key) }
        self.entries = entries
        write(entries)
        changed = false
    }

    /// Deletes everything read, for when the user turns reading off.
    func forget() {
        isForgotten = true
        entries = [:]
        changed = false
        try? FileManager.default.removeItem(at: file)
    }

    private func loaded() -> [String: Entry] {
        if let entries {
            return entries
        }
        let read = read()
        entries = read
        return read
    }

    /// Empty when the file is missing, or sealed with a key the keychain does not give now: it is only a cache.
    private func read() -> [String: Entry] {
        guard let data = try? Data(contentsOf: file), let opened = seal().open(data, name: Self.fileName) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: opened)) ?? [:]
    }

    /// Nothing is written while the keychain gives no key, and the file there is deleted, so no text is left plain:
    /// it is only a cache, read again later.
    private func write(_ entries: [String: Entry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        guard let sealed = try? seal().seal(data, name: Self.fileName) else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? sealed.write(to: file, options: [.atomic])) != nil else { return }
        PrivateStorage.restrict(file, to: 0o600)
        PrivateStorage.excludeFromBackups(file)
    }
}
