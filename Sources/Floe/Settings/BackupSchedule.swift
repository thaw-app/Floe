//
//  BackupSchedule.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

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

/// How this Mac's backups are named, and which of the files in a folder they are. The Mac's name is part of it, so Macs
/// that share a folder neither wait for each other's backups nor delete them.
nonisolated struct BackupNames {
    /// How many backups stay. An older one goes when a new one is written.
    static let kept = 5
    private static let fileExtension = ".json"

    private let prefix: String

    init(mac: String) {
        let safe = mac.replacing("/", with: "-").replacing(":", with: "-")
        prefix = "Floe Backup \(safe) "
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

    /// The backups past the ones that stay.
    func expired(in names: [String]) -> [String] {
        backups(in: names).dropFirst(Self.kept).map(\.name)
    }
}
