//
//  BackupSchedule.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import Foundation
import Synchronization

/// Whether Floe backs up its settings by itself, how often, and to where.
nonisolated struct BackupSchedule: Codable, Equatable, Sendable {
    enum Frequency: String, Codable, CaseIterable, Sendable {
        case daily, weekly, monthly

        var title: String {
            switch self {
            case .daily: String(localized: "Daily", bundle: .floe, comment: "How often settings are backed up.")
            case .weekly: String(localized: "Weekly", bundle: .floe, comment: "How often settings are backed up.")
            case .monthly: String(localized: "Monthly", bundle: .floe, comment: "How often settings are backed up.")
            }
        }

        private var step: Calendar.Component {
            switch self {
            case .daily: .day
            case .weekly: .weekOfYear
            case .monthly: .month
            }
        }

        /// When the backup after that one is due.
        func due(after last: Date, calendar: Calendar = .current) -> Date {
            calendar.date(byAdding: step, value: 1, to: last) ?? .distantFuture
        }
    }

    /// In Floe's support folder, for a user who chose no other.
    static let defaultFolder = Paths.support.appendingPathComponent("Backups", isDirectory: true)

    var isOn = false
    var frequency = Frequency.weekly
    /// The folder the user chose. Empty for Floe's own.
    var folder = ""

    var folderURL: URL {
        folder.isEmpty ? Self.defaultFolder : URL(fileURLWithPath: folder, isDirectory: true)
    }
}

/// How this Mac's backups are named, and which of the files in a folder they are. The Mac's name is there for whoever
/// reads the folder. The owner after it tells the files apart, so Macs that share a folder, two of one name too, neither
/// wait for each other's backups nor delete them.
nonisolated struct BackupNames {
    /// How many backups stay. An older one goes when a new one is written.
    static let kept = 5
    static let ownerKey = "backupOwner"
    private static let ownerLength = 8
    private static let fileExtension = ".json"
    /// Two looks at once, before there is an owner, would each make one.
    private static let makingOwner = Mutex(())

    private let prefix: String

    init(mac: String, owner: String) {
        let safe = mac.replacing("/", with: "-").replacing(":", with: "-")
        prefix = "Floe Backup \(safe) \(owner) "
    }

    /// What stands for this copy of Floe in the names of its backups. It is made once and kept in the defaults beside
    /// the settings, not in them: an export, an import and sync carry the settings alone, so it reaches no other Mac.
    static func owner(in defaults: UserDefaults) -> String {
        makingOwner.withLock { _ in
            if let kept = defaults.string(forKey: ownerKey), kept.count == ownerLength, kept.allSatisfy(\.isHexDigit) {
                return kept
            }
            let made = String(UUID().uuidString.prefix(ownerLength))
            defaults.set(made, forKey: ownerKey)
            return made
        }
    }

    /// Made for each use: a formatter is not safe to share between threads.
    private static var stamp: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        formatter.isLenient = false
        return formatter
    }

    func name(for date: Date) -> String {
        prefix + Self.stamp.string(from: date) + Self.fileExtension
    }

    /// This Mac's backups among the names, newest first. Any other file is left out.
    private func backups(in names: [String]) -> [(name: String, date: Date)] {
        let stamp = Self.stamp
        return names.compactMap { name in
            guard name.hasPrefix(prefix), name.hasSuffix(Self.fileExtension) else { return nil }
            return stamp.date(from: String(name.dropFirst(prefix.count).dropLast(Self.fileExtension.count))).map { (name, $0) }
        }
        .sorted { $0.date > $1.date }
    }

    /// When the newest backup was made. One dated later than now, from before the clock was set back, does not count.
    func newest(in names: [String], now: Date) -> Date? {
        backups(in: names).first { $0.date <= now }?.date
    }

    /// The backups past the ones that stay, which are the one just written and the newest of the others. The one just
    /// written stays whatever the others are dated: after the clock went back they are all dated later than it.
    func expired(in names: [String], keeping written: Date) -> [String] {
        let kept = name(for: written)
        let (others, justWritten) = backups(in: names).partitioned { $0.name == kept }
        return (justWritten + others).dropFirst(Self.kept).map(\.name)
    }
}
