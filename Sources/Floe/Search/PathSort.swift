//
//  PathSort.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// The order the folder of a typed path is listed in, which Command-Shift-S changes and the settings keep.
nonisolated enum PathSort: String, Codable, CaseIterable, Sendable {
    /// What was opened most and last comes first, the rest by name.
    case used
    case name
    case modified
    case created

    /// When a file or folder was last changed and when it was made.
    struct Dates: Sendable {
        var modified: Date
        var created: Date
    }

    /// A folder with more entries than this is listed by name: every entry is asked for its dates on its own.
    static let dateLimit = 5000

    /// The order the key goes to from this one.
    var next: PathSort {
        let all = Self.allCases
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }

    /// What the HUD says once the folder is in this order.
    var said: String {
        switch self {
        case .used: String(localized: "Sorted by what you use", bundle: .floe, comment: "Shown briefly after a key put the files of a typed path in order of how much and how lately they were opened.")
        case .name: String(localized: "Sorted by name", bundle: .floe, comment: "Shown briefly after a key put the files of a typed path in order of their names.")
        case .modified: String(localized: "Sorted by date modified", bundle: .floe, comment: "Shown briefly after a key put the files of a typed path in order of when they were last changed, newest first.")
        case .created: String(localized: "Sorted by date created", bundle: .floe, comment: "Shown briefly after a key put the files of a typed path in order of when they were made, newest first.")
        }
    }

    /// By name as Finder sorts, or by a date, newest first, with those that have none after them by name.
    /// An entry in a protected area the folder is not in is not asked for its dates: macOS could ask.
    func ordered(_ entries: [PathCompletion.Entry], in folder: String, isProtected: ((String) -> Bool)? = nil, dates: (String) -> Dates? = datesOnDisk) -> [PathCompletion.Entry] {
        let named = entries.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard self == .modified || self == .created, named.count <= Self.dateLimit else { return named }
        let isProtected = isProtected ?? PathCompletion.protection(listing: folder)
        var dated: [(entry: PathCompletion.Entry, date: Date)] = []
        var undated: [PathCompletion.Entry] = []
        for entry in named {
            let path = (folder as NSString).appendingPathComponent(entry.name)
            if !isProtected(path), let found = dates(path) {
                dated.append((entry, self == .modified ? found.modified : found.created))
            } else {
                undated.append(entry)
            }
        }
        // Two with the same date stay in the order of their names.
        let newestFirst = dated.enumerated().sorted { $0.element.date == $1.element.date ? $0.offset < $1.offset : $0.element.date > $1.element.date }
        return newestFirst.map(\.element.entry) + undated
    }

    /// The dates the disk keeps for what is at a path, a link's own and not its target's. Nil when nothing is there.
    @Sendable static func datesOnDisk(_ path: String) -> Dates? {
        var status = stat()
        guard lstat(path, &status) == 0 else { return nil }
        func date(_ time: timespec) -> Date {
            Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000)
        }
        return Dates(modified: date(status.st_mtimespec), created: date(status.st_birthtimespec))
    }
}
