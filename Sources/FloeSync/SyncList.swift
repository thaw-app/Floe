//
//  SyncList.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// A list the app keeps in a file of its own. While that file cannot be read, an item missing from the list was not removed.
public struct SyncList {
    var itemPrefix: String
    var orderKey: String
    /// Whether the file is there and cannot be read.
    var isUnread: () -> Bool
    /// The names of the unreadable files that were moved aside for a new one. Each one took its items out of the list.
    var replaced: () -> Set<String>

    public init(itemPrefix: String, orderKey: String, isUnread: @escaping () -> Bool, replaced: @escaping () -> Set<String>) {
        self.itemPrefix = itemPrefix
        self.orderKey = orderKey
        self.isUnread = isUnread
        self.replaced = replaced
    }

    func holds(_ key: String) -> Bool {
        key.hasPrefix(itemPrefix) || key == orderKey
    }
}

extension SyncJournal {
    /// Gives the app back what is known of a list, once for each unreadable file that a new one took the place of.
    /// Answers whether there was one.
    mutating func restore(_ list: SyncList, in client: SyncClient) -> Bool {
        let replaced = list.replaced().subtracting(restored ?? [])
        guard !replaced.isEmpty else { return false }
        restored = (restored ?? []).union(replaced)
        let held = client.snapshot()
        // What was edited since the file was replaced is newer than the journal. The order names only what is left.
        let lost = records.filter { key, _ in
            list.holds(key) && (held[key] == nil || held[key] == client.defaults[key] || key == list.orderKey)
        }
        _ = client.apply(lost.compactMapValues(\.value), Set(lost.filter(\.value.isRemoval).keys))
        let after = client.snapshot()
        // One the app did not take back is forgotten, so it comes from the store and is not sent as removed.
        for (key, record) in lost where !record.isRemoval && after[key] == nil {
            records[key] = nil
            seen[key] = nil
        }
        return true
    }
}
