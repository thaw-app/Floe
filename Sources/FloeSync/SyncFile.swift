//
//  SyncFile.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// The journal and the mirror, each kept as one JSON file in the app's folder.
nonisolated enum SyncFile {
    /// Nil when the file is missing or does not hold the value.
    static func read<Value: Decodable>(_: Value.Type, from file: URL) -> Value? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// Makes the file's folder when it is missing, and leaves the file as it was when the value does not encode.
    static func write(_ value: some Encodable, to file: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

/// Where the journal is kept.
public struct SyncJournalStorage {
    var load: () -> SyncJournal?
    var save: (SyncJournal) -> Void

    public static func file(_ url: URL) -> SyncJournalStorage {
        SyncJournalStorage(
            load: { SyncFile.read(SyncJournal.self, from: url) },
            save: { SyncFile.write($0, to: url) }
        )
    }
}
