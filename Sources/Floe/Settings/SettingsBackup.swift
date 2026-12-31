//
//  SettingsBackup.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Writes a settings export when one is due, in Floe's own process. It sleeps until then: nothing is looked at in between.
final class SettingsBackup {
    /// What a backup takes from the main actor. The extensions' preferences are read where the file is written.
    struct Contents: Sendable {
        let settings: Data
        let secretKeys: [String: [String]]
    }

    struct Environment {
        var contents: () throws -> Contents
        /// When the newest backup in the folder was made.
        var newest: @concurrent @Sendable (BackupSchedule, Date) async -> Date?
        var write: @concurrent @Sendable (Contents, BackupSchedule, Date) async throws -> Void

        /// Counts the time the Mac is asleep, so a backup that came due meanwhile is written on waking.
        var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0, tolerance: .seconds(60), clock: .continuous) }
        var now: () -> Date = { Date() }
    }

    /// The first look waits until launch is over and the extensions have been listed.
    static let launchDelay = Duration.seconds(60)
    /// How long after a backup that failed the next try is.
    static let retryDelay = Duration.seconds(60 * 60)

    let environment: Environment
    /// When a schedule was first handed over, which is at launch.
    private var launched: Date?
    private(set) var running: Task<Void, Never>?
    /// The last task of each folder. Called off, it may still be writing a backup there, which the next one waits for.
    private var last: [URL: Task<Void, Never>] = [:]

    init(environment: Environment) {
        self.environment = environment
    }

    /// Follows the schedule as it is now, in place of the one before.
    func use(_ schedule: BackupSchedule) {
        let now = environment.now()
        let launched = launched ?? now
        self.launched = launched
        stop()
        guard schedule.isOn else { return }
        // What is left of the wait for launch to end, whether the schedule was on at launch or is switched on right
        // after it. Nothing is left later, and a schedule switched on then is followed at once. Never more than the
        // whole wait: a clock set back since launch puts launch later than now.
        let sinceLaunch = Duration.seconds(now.timeIntervalSince(launched))
        let delay = min(Self.launchDelay, max(.zero, Self.launchDelay - sinceLaunch))
        let folder = schedule.folderURL
        let task = Task { [environment, before = last[folder]] in
            // A backup being written to this folder ends first, so the look at the folder finds it. A task in another
            // folder is not waited for: its disk may have stopped answering, which calling the task off does not end.
            await before?.value
            try? await environment.sleep(delay)
            await Self.follow(schedule, in: environment)
        }
        running = task
        last[folder] = task
    }

    func stop() {
        running?.cancel()
        running = nil
    }

    private static func follow(_ schedule: BackupSchedule, in environment: Environment) async {
        guard !Task.isCancelled else { return }
        var last = await environment.newest(schedule, environment.now())
        while !Task.isCancelled {
            let now = environment.now()
            // The clock went back since the backup was written. The folder is asked again, which leaves out a backup
            // dated later than now, as it does at launch. The schedule may have been called off meanwhile.
            if let written = last, written > now {
                last = await environment.newest(schedule, now)
                continue
            }
            if let due = last.map({ schedule.frequency.due(after: $0) }), due > now {
                try? await environment.sleep(.seconds(due.timeIntervalSince(now)))
                continue
            }
            do {
                try await environment.write(environment.contents(), schedule, now)
                last = now
            } catch {
                Log.app.error("The settings backup was not written: \(error.localizedDescription)")
                try? await environment.sleep(retryDelay)
            }
        }
    }
}

/// The folder backups are written to.
nonisolated struct BackupFolder {
    let url: URL
    /// Whether the folder is Floe's own, which it makes. One the user chose is not made again: its disk may be unplugged.
    let isOwn: Bool
    let names: BackupNames

    init(url: URL, isOwn: Bool, names: BackupNames) {
        self.url = url
        self.isOwn = isOwn
        self.names = names
    }

    init(schedule: BackupSchedule, defaults: UserDefaults) {
        let names = BackupNames(mac: Host.current().localizedName ?? "Mac", owner: BackupNames.owner(in: defaults))
        self.init(url: schedule.folderURL, isOwn: schedule.folder.isEmpty, names: names)
    }

    private func files() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
    }

    func newest(now: Date) -> Date? {
        names.newest(in: files(), now: now)
    }

    /// Writes the backup, then deletes the ones past those that stay.
    func save(_ data: Data, at date: Date) throws {
        if isOwn {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let file = url.appendingPathComponent(names.name(for: date))
        // An extension's plain preferences can hold what nobody else on this Mac should read.
        try PrivateStorage.write(data, to: file)
        for name in names.expired(in: files(), keeping: date) {
            do {
                try FileManager.default.removeItem(at: url.appendingPathComponent(name))
            } catch {
                Log.app.warning("An old settings backup was not deleted: \(error.localizedDescription)")
            }
        }
    }
}

extension SettingsBackup {
    /// Backs up the settings of this process, with the names of the listed commands' password fields.
    static func live(settings: AppSettings, defaults: UserDefaults = .standard, commands: @escaping () -> [ExtensionCommand]) -> SettingsBackup {
        // Safe: UserDefaults is documented as thread-safe, and this never replaces it.
        nonisolated(unsafe) let defaults = defaults
        return SettingsBackup(environment: Environment(
            contents: { try Contents(settings: settings.exportedJSON(), secretKeys: PreferenceStore.secretKeys(for: commands())) },
            newest: { BackupFolder(schedule: $0, defaults: defaults).newest(now: $1) },
            write: { contents, schedule, now in
                let file = try SettingsTransfer.file(settings: contents.settings, secretKeys: contents.secretKeys)
                try BackupFolder(schedule: schedule, defaults: defaults).save(file, at: now)
            }
        ))
    }
}
