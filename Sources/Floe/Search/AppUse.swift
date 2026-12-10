//
//  AppUse.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CoreServices
import Foundation

/// How much an app was used lately, wherever it was opened from: the Dock, the Finder, Spotlight or Floe. macOS keeps
/// the days of about the last month on which each app was opened, and when it last was.
nonisolated struct AppUse: Equatable, Sendable {
    /// How many of those days the app was opened on, at least one.
    let days: Int
    let lastUsed: Date

    /// What Spotlight knows of an app's use. Nil for an app never opened, or one Spotlight does not index.
    @Sendable static func spotlight(_ url: URL) -> AppUse? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL),
              let lastUsed = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        else { return nil }
        // The SDK has no constant for this attribute, so it goes by name.
        let days = MDItemCopyAttribute(item, "kMDItemUsedDates" as CFString) as? [Date] ?? []
        return AppUse(days: max(1, days.count), lastUsed: lastUsed)
    }
}

/// Each listed app's use, by its path, read again when the panel shows and the last reading is a few minutes old.
final class RecentAppUse {
    static let shared = RecentAppUse()

    /// How long one reading is used before the apps are read again.
    static let lifetime: TimeInterval = 300

    private(set) var uses: [String: AppUse] = [:]
    private var taken = Date.distantPast
    private var reading: Task<Bool, Never>?
    private let read: @Sendable (URL) -> AppUse?

    /// A test passes its own read, to give each app a use of its own.
    init(read: @escaping @Sendable (URL) -> AppUse? = AppUse.spotlight) {
        self.read = read
    }

    /// Reads the apps' use again off the main thread, about half a millisecond an app, once the last reading is old.
    /// With no apps listed yet, the next call tries again. The reading answers whether anything changed.
    @discardableResult
    func refreshIfStale(apps: [AppEntry], now: Date = Date()) -> Task<Bool, Never>? {
        guard reading == nil, !apps.isEmpty, now.timeIntervalSince(taken) >= Self.lifetime else { return nil }
        taken = now
        let urls = apps.map(\.url)
        let task = Task { @concurrent [weak self, read] in
            let found = Self.uses(of: urls, read: read)
            return await self?.finish(found) ?? false
        }
        reading = task
        return task
    }

    private func finish(_ found: [String: AppUse]) -> Bool {
        reading = nil
        guard found != uses else { return false }
        uses = found
        return true
    }

    private nonisolated static func uses(of urls: [URL], read: (URL) -> AppUse?) -> [String: AppUse] {
        var found: [String: AppUse] = [:]
        for url in urls {
            found[url.path] = read(url)
        }
        return found
    }
}
