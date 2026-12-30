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
        var newest: @concurrent @Sendable (BackupSchedule, Date) async -> Date? = { BackupFolder(schedule: $0).newest(now: $1) }
        var write: @concurrent @Sendable (Contents, BackupSchedule, Date) async throws -> Void = { contents, schedule, now in
            try BackupFolder(schedule: schedule).save(SettingsTransfer.file(settings: contents.settings, secretKeys: contents.secretKeys), at: now)
        }

        /// Counts the time the Mac is asleep, so a backup that came due meanwhile is written on waking.
        var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0, tolerance: .seconds(60), clock: .continuous) }
        var now: () -> Date = { Date() }
    }

    /// The first look waits until launch is over and the extensions have been listed.
    static let launchDelay = Duration.seconds(60)
    /// How long after a backup that failed the next try is.
    static let retryDelay = Duration.seconds(60 * 60)

    let environment: Environment
    private var hasStarted = false
    private(set) var running: Task<Void, Never>?
    /// The task before, called off. It may still be writing a backup, which the next one waits for.
    private var ending: Task<Void, Never>?

    init(environment: Environment) {
        self.environment = environment
    }

    /// Follows the schedule as it is now, in place of the one before.
    func use(_ schedule: BackupSchedule) {
        let delay = hasStarted ? Duration.zero : Self.launchDelay
        hasStarted = true
        stop()
        guard schedule.isOn else { return }
        running = Task { [environment, ending] in
            // A backup being written ends first, so the look at the folder finds it.
            await ending?.value
            try? await environment.sleep(delay)
            await Self.follow(schedule, in: environment)
        }
    }

    func stop() {
        guard let running else { return }
        running.cancel()
        ending = running
        self.running = nil
    }

    private static func follow(_ schedule: BackupSchedule, in environment: Environment) async {
        guard !Task.isCancelled else { return }
        var last = await environment.newest(schedule, environment.now())
        while !Task.isCancelled {
            let now = environment.now()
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

    init(url: URL, isOwn: Bool, mac: String) {
        self.url = url
        self.isOwn = isOwn
        names = BackupNames(mac: mac)
    }

    init(schedule: BackupSchedule) {
        self.init(url: schedule.folderURL, isOwn: schedule.folder.isEmpty, mac: Host.current().localizedName ?? "Mac")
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
        try data.write(to: file, options: .atomic)
        // An extension's plain preferences can hold what nobody else on this Mac should read.
        PrivateStorage.restrict(file, to: 0o600)
        for name in names.expired(in: files()) {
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
    static func live(settings: AppSettings, commands: @escaping () -> [ExtensionCommand]) -> SettingsBackup {
        SettingsBackup(environment: Environment(contents: {
            try Contents(settings: settings.exportedJSON(), secretKeys: PreferenceStore.secretKeys(for: commands()))
        }))
    }
}
