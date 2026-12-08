//
//  ScreenshotText.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// The text read in each screenshot, kept in Floe's caches so a screenshot is read once and not at every search.
/// A screenshot whose file changed since is read again, and one that is gone is dropped at the next save.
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
    private var entries: [String: Entry]?
    private var changed = false
    /// Set by forget, after which nothing more is kept: a search still reading may finish after it.
    private var isForgotten = false

    init(file: URL) {
        self.file = file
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

    /// Writes what changed, keeping only the screenshots still there. Nothing is written when neither did. What
    /// the file holds that this store does not is kept: an earlier showing of the view may have saved since.
    func save(keeping shots: [Screenshot]) {
        guard !isForgotten else { return }
        var entries = loaded()
        let kept = Set(shots.map(\.id))
        guard changed || entries.keys.contains(where: { !kept.contains($0) }) else { return }
        entries.merge(Self.read(file)) { mine, _ in mine }
        entries = entries.filter { kept.contains($0.key) }
        self.entries = entries
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic])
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
        let read = Self.read(file)
        entries = read
        return read
    }

    private static func read(_ file: URL) -> [String: Entry] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }
}
