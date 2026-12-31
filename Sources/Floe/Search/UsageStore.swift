//
//  UsageStore.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// How often and how recently each root item was opened, for ranking. Kept apart from settings
/// because it changes on every launch.
final class UsageStore {
    static let shared = UsageStore()

    struct Record: Codable {
        var count: Int
        var lastUsed: Date
    }

    private(set) var records: [String: Record]
    /// The searches that ended in something being opened, oldest first, each once. Read from the defaults
    /// each time: the settings window is another process, and clears them there.
    var queries: [String] {
        defaults.stringArray(forKey: Self.queriesKey) ?? []
    }

    /// The completions of a typed path that were opened or gone into, as `records` keeps other rows. They tell which
    /// folders and files the user reached by typing, so they are search history: kept only while searches are
    /// remembered, forgotten with them, and read from the defaults each time for the same reason.
    var pathUses: [String: Record] {
        defaults.data(forKey: Self.pathUsesKey).flatMap { try? JSONDecoder().decode([String: Record].self, from: $0) } ?? [:]
    }

    /// How many of the last few picks from the search typed, in small letters, went to each row. Search history, kept
    /// and forgotten as the searches are. A property list and not JSON, since the search reads it on every key.
    func picks(for query: String) -> [String: Int] {
        guard let search = Self.pickedSearch(query) else { return [:] }
        // Asked of the dictionary as the defaults hold it, so only this search's entry is carried over into Swift.
        return Self.counts(in: (defaults.object(forKey: Self.picksKey) as? NSDictionary)?[search])
    }

    static let queryLimit = 50
    /// The most searches whose picks are kept, the latest used.
    static let pickedSearchLimit = 200
    nonisolated static let longestPickedSearch = 50
    /// The most completions kept, the latest used: the search reads them all on each key typed in a path.
    static let pathUseLimit = 200
    private static let defaultsKey = "usage"
    private static let queriesKey = "queries"
    private static let pathUsesKey = "pathUses"
    private static let picksKey = "picks"
    private static let pickCounts = "rows"
    private static let pickDate = "used"
    /// How long a burst of uses is gathered before the map is written once.
    static let saveDelay: TimeInterval = 1
    private let defaults: UserDefaults
    private let now: () -> Date
    /// Runs a deferred save. `later` is injectable so a test can run the timer by hand.
    private let later: (TimeInterval, DispatchWorkItem) -> Void
    /// The save waiting for its timer. Nil once it has run or been flushed.
    private var pendingSave: DispatchWorkItem?

    /// `now` is injectable so ranking by recency can be tested against a fixed clock.
    init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        later: @escaping (TimeInterval, DispatchWorkItem) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) }
    ) {
        self.defaults = defaults
        self.now = now
        self.later = later
        records = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: Record].self, from: $0) } ?? [:]
    }

    /// Remembers a search for the Up arrow to bring back. One typed again moves to the newest place.
    func recordQuery(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        var queries = queries
        queries.removeAll { $0 == query }
        queries.append(query)
        queries.removeFirst(max(0, queries.count - Self.queryLimit))
        defaults.set(queries, forKey: Self.queriesKey)
    }

    /// Forgets the search history: the searches, what was picked from them, the completions of typed paths and the
    /// folders files were moved to.
    func forgetQueries() {
        defaults.removeObject(forKey: Self.queriesKey)
        defaults.removeObject(forKey: Self.pathUsesKey)
        defaults.removeObject(forKey: Self.picksKey)
        defaults.removeObject(forKey: MoveDestinations.defaultsKey)
    }

    /// Forgets how much a row was used: its uses, as a typed path's completion too, and its picks from every search.
    /// The search then ranks it as a row never opened. What macOS knows of an app's use is not Floe's to forget.
    func forget(_ id: String) {
        records[id] = nil
        flush()
        var paths = pathUses
        if paths.removeValue(forKey: id) != nil {
            write(paths)
        }
        var picks = storedPicks
        var picked = false
        for (search, entry) in picks {
            var counts = Self.counts(in: entry)
            guard counts.removeValue(forKey: id) != nil else { continue }
            picked = true
            picks[search] = counts.isEmpty ? nil : [Self.pickCounts: counts, Self.pickDate: (entry as? [String: Any])?[Self.pickDate] ?? now()]
        }
        if picked {
            defaults.set(picks, forKey: Self.picksKey)
        }
    }

    private var storedPicks: [String: Any] {
        defaults.object(forKey: Self.picksKey) as? [String: Any] ?? [:]
    }

    private static func counts(in stored: Any?) -> [String: Int] {
        (stored as? [String: Any])?[pickCounts] as? [String: Int] ?? [:]
    }

    /// The search a pick is kept under. Nil for none, and for a text too long to be a search someone types twice.
    private static func pickedSearch(_ query: String) -> String? {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return search.isEmpty || search.count > longestPickedSearch ? nil : search
    }

    /// Counts a row as picked from a search, as Ranking weighs the picks. Written at once, as a typed path's uses are.
    func recordPick(of id: String, for query: String) {
        guard let search = Self.pickedSearch(query) else { return }
        var picks = storedPicks
        picks[search] = [Self.pickCounts: Ranking.picks(Self.counts(in: picks[search]), adding: id), Self.pickDate: now()]
        if picks.count > Self.pickedSearchLimit {
            let used: (Any) -> Date = { ($0 as? [String: Any])?[Self.pickDate] as? Date ?? .distantPast }
            picks = Dictionary(uniqueKeysWithValues: picks.sorted { used($0.value) > used($1.value) }.prefix(Self.pickedSearchLimit).map { ($0.key, $0.value) })
        }
        defaults.set(picks, forKey: Self.picksKey)
    }

    /// Counts a completion of a typed path as used. Written at once: there are few, and Settings forgets them in
    /// another process.
    func recordPathUse(of id: String) {
        var uses = pathUses
        var record = uses[id] ?? Record(count: 0, lastUsed: .distantPast)
        record.count += 1
        record.lastUsed = now()
        uses[id] = record
        if uses.count > Self.pathUseLimit {
            uses = Dictionary(uniqueKeysWithValues: uses.sorted { $0.value.lastUsed > $1.value.lastUsed }.prefix(Self.pathUseLimit).map { ($0.key, $0.value) })
        }
        write(uses)
    }

    private func write(_ pathUses: [String: Record]) {
        if let data = try? JSONEncoder().encode(pathUses) {
            defaults.set(data, forKey: Self.pathUsesKey)
        }
    }

    /// Counts the use at once and writes it down later, in one save per burst: recording what was
    /// opened no longer encodes the whole map and carries it through the defaults server at the
    /// very moment the panel is giving way to an app. A burst restarts the timer, so uses keep joining it.
    func recordUse(of id: String) {
        var record = records[id] ?? Record(count: 0, lastUsed: .distantPast)
        record.count += 1
        record.lastUsed = now()
        records[id] = record
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        pendingSave = work
        later(Self.saveDelay, work)
    }

    /// Writes what has not been saved yet: when the burst's timer runs out, and when the app quits.
    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    /// How much the row was used. `pathUses` is the search's own reading of them, taken once for all its rows.
    func frecency(of id: String, pathUses: [String: Record] = [:]) -> Double {
        guard let record = records[id] ?? pathUses[id] else { return 0 }
        return Ranking.frecency(count: record.count, age: now().timeIntervalSince(record.lastUsed))
    }
}
