//
//  MoveDestinations.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import Foundation

/// The folders files were moved to, so the one a kind of file last went to leads the next time. Read from the
/// defaults each time: Settings is another process, and forgets them there.
struct MoveDestinations {
    struct Entry: Codable, Equatable {
        var folder: String
        var kind: String
        var used: Date
    }

    /// The most moves remembered, the latest kept.
    static let limit = 60
    static let defaultsKey = "moveFolders"

    var defaults: UserDefaults = .standard
    var now: () -> Date = Date.init

    /// The moves remembered, the latest first.
    var entries: [Entry] {
        defaults.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    func record(_ folder: URL, for kind: String) {
        let earlier = entries.filter { $0.folder != folder.path || $0.kind != kind }
        write([Entry(folder: folder.path, kind: kind, used: now())] + earlier.prefix(Self.limit - 1))
    }

    /// Forgets a folder, for every kind: it is gone.
    func forget(_ folder: URL) {
        write(entries.filter { $0.folder != folder.path })
    }

    /// The folders, each once: the ones a file of this kind went to, the latest first, then the others the same way.
    func folders(for kind: String) -> [String] {
        let all = entries
        return Array((all.filter { $0.kind == kind } + all.filter { $0.kind != kind }).map(\.folder).uniqued())
    }

    private func write(_ entries: [Entry]) {
        guard !entries.isEmpty, let data = try? JSONEncoder().encode(entries) else {
            defaults.removeObject(forKey: Self.defaultsKey)
            return
        }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
