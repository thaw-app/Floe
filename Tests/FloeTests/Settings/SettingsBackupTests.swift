//
//  SettingsBackupTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

/// When a backup is due, what it is called and which ones go.
struct BackupScheduleTests {
    private let names = BackupNames(mac: "Studio")

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }

    @Test func theNextBackupIsADayAWeekOrAMonthLater() throws {
        let last = try Self.date(2026, 1, 31)
        #expect(try BackupSchedule.Frequency.daily.due(after: last) == Self.date(2026, 2, 1))
        #expect(try BackupSchedule.Frequency.weekly.due(after: last) == Self.date(2026, 2, 7))
        #expect(try BackupSchedule.Frequency.monthly.due(after: last) == Self.date(2026, 2, 28), "a shorter month ends sooner")
        #expect(BackupSchedule.Frequency.allCases.map(\.title) == ["Daily", "Weekly", "Monthly"])
    }

    @Test func backupsGoToFloesFolderUntilAnotherIsChosen() {
        #expect(BackupSchedule().folderURL == BackupSchedule.defaultFolder)
        #expect(BackupSchedule(folder: "/Volumes/Disk").folderURL.path == "/Volumes/Disk")
    }

    @Test func aBackupIsNamedAfterTheMacAndTheMoment() throws {
        #expect(try names.name(for: Self.date(2026, 3, 4, 15)) == "Floe Backup Studio 2026-03-04 15.00.00.json")
        #expect(try BackupNames(mac: "a/b:c").name(for: Self.date(2026, 3, 4)) == "Floe Backup a-b-c 2026-03-04 09.00.00.json")
    }

    @Test func theNewestBackupIsThisMacsAndNotFromTheFuture() throws {
        let now = try Self.date(2026, 3, 10)
        let files = try [
            names.name(for: Self.date(2026, 3, 1)), names.name(for: Self.date(2026, 3, 4)), names.name(for: Self.date(2027, 1, 1)),
            BackupNames(mac: "Laptop").name(for: Self.date(2026, 3, 9)), "Floe Backup Studio notes.json", "Floe Settings.json",
        ]
        #expect(try names.newest(in: files, now: now) == Self.date(2026, 3, 4))
        #expect(names.newest(in: ["Floe Settings.json"], now: now) == nil)
    }

    @Test func onlyThisMacsOldestBackupsGo() throws {
        let mine = try (1 ... BackupNames.kept + 2).map { try names.name(for: Self.date(2026, 3, $0)) }
        let others = try ["taxes.json", BackupNames(mac: "Laptop").name(for: Self.date(2020, 1, 1))]
        #expect(names.expired(in: mine.shuffled() + others) == [mine[1], mine[0]])
        #expect(names.expired(in: Array(mine.prefix(BackupNames.kept)) + others).isEmpty)
    }
}

/// The folder on disk, in a scratch folder of the test's own.
final class BackupFolderTests {
    private let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("floe-backup-tests-\(UUID().uuidString)", isDirectory: true)
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    deinit {
        try? FileManager.default.removeItem(at: scratch)
    }

    @Test func itMakesItsOwnFolderAndKeepsTheNewestFew() throws {
        let folder = BackupFolder(url: scratch, isOwn: true, mac: "Studio")
        #expect(folder.newest(now: start) == nil)
        for day in 0 ... BackupNames.kept {
            try folder.save(Data("{}".utf8), at: start + Double(day) * 86400)
        }
        let left = try FileManager.default.contentsOfDirectory(atPath: scratch.path)
        #expect(left.count == BackupNames.kept)
        #expect(!left.contains(folder.names.name(for: start)))
        let newest = start + Double(BackupNames.kept) * 86400
        #expect(folder.newest(now: newest) == newest)
        let file = scratch.appendingPathComponent(folder.names.name(for: newest)).path
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int == 0o600)
    }

    @Test func aBackupInAChosenFolderIsNeverOpenToOthers() async throws {
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let folder = BackupFolder(url: scratch, isOwn: false, mac: "Studio")
        // A thread of its own looks at every file in the folder over and over, so it sees the backup while it is written.
        let watch = Mutex((seen: Set<Int>(), looks: 0, isOver: false))
        Thread.detachNewThread { [scratch] in
            while !watch.withLock({ $0.isOver }) {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: scratch.path)) ?? []
                let seen = names.compactMap { try? FileManager.default.attributesOfItem(atPath: scratch.appendingPathComponent($0).path)[.posixPermissions] as? Int }
                watch.withLock {
                    $0.seen.formUnion(seen)
                    $0.looks += 1
                }
            }
        }
        defer { watch.withLock { $0.isOver = true } }
        /// Returns once a look that began after the call is over.
        func look() async {
            let whole = watch.withLock { $0.looks } + 2
            while watch.withLock({ $0.looks }) < whole {
                await Task.yield()
            }
        }
        await look()
        // Big enough that writing it takes many looks.
        try folder.save(Data(count: 16 << 20), at: start)
        await look()
        let seen = watch.withLock { $0.seen }
        #expect(seen == [0o600])
        #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.path) == [folder.names.name(for: start)])
    }

    @Test func aChosenFolderThatIsGoneIsNotMadeAgain() {
        let folder = BackupFolder(url: scratch, isOwn: false, mac: "Studio")
        #expect(throws: (any Error).self) { try folder.save(Data("{}".utf8), at: start) }
        #expect(!FileManager.default.fileExists(atPath: scratch.path))
    }

    @MainActor
    @Test func aBackupIsAnExportThatImports() async throws {
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        settings.aliases = ["sample/planets": "pl"]
        settings.backups = BackupSchedule(isOn: true, folder: scratch.path)
        let file = try SettingsTransfer.file(settings: settings.exportedJSON(), secretKeys: ["github": ["token"]], preferences: { [:] })
        try BackupFolder(schedule: settings.backups).save(file, at: start)

        let environment = SettingsBackup.live(settings: settings) { [] }.environment
        #expect(await environment.newest(settings.backups, start) == start)
        let name = try #require(FileManager.default.contentsOfDirectory(atPath: scratch.path).first)
        let archive = try SettingsTransfer.decode(Data(contentsOf: scratch.appendingPathComponent(name)))
        #expect(archive.secretKeys == ["github": ["token"]])
        let restored = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        try restored.importJSON(archive.settings)
        #expect(restored.aliases == ["sample/planets": "pl"])
        #expect(restored.backups == BackupSchedule(), "a file does not choose where this Mac writes")
    }
}

/// The wait for the next backup, over a clock that moves only when the backup sleeps.
@MainActor
struct SettingsBackupTests {
    private nonisolated final class Clock: Sendable {
        private struct State {
            var now = Date(timeIntervalSince1970: 1_800_000_000)
            var sleeps: [Duration] = []
        }

        private let state = Mutex(State())
        let sleepsAllowed: Int

        init(sleepsAllowed: Int) {
            self.sleepsAllowed = sleepsAllowed
        }

        var now: Date {
            state.withLock(\.now)
        }

        var sleeps: [Duration] {
            state.withLock(\.sleeps)
        }

        /// Past the sleeps allowed it waits to be cancelled, as a real one would for days.
        func sleep(_ duration: Duration) async throws {
            let isOver = state.withLock {
                $0.sleeps.append(duration)
                $0.now += duration / .seconds(1)
                return $0.sleeps.count > sleepsAllowed
            }
            if isOver {
                try await Task.sleep(for: .seconds(600))
            }
        }
    }

    private struct DiskFull: Error {}

    private static let day = Duration.seconds(86400)
    private let log = CallLog()
    private let threads = ThreadLog()

    private func makeBackup(_ clock: Clock, newest: Date? = nil, fails: Bool = false) -> SettingsBackup {
        SettingsBackup(environment: SettingsBackup.Environment(
            contents: { SettingsBackup.Contents(settings: Data("{}".utf8), secretKeys: [:]) },
            newest: { [threads] _, _ in
                threads.note("newest")
                return newest
            },
            write: { [threads, log] _, _, _ in
                threads.note("write")
                log.note("write")
                if fails {
                    throw DiskFull()
                }
            },
            sleep: { try await clock.sleep($0) },
            now: { clock.now }
        ))
    }

    private func wait(for clock: Clock) async {
        for _ in 0 ..< 5000 where clock.sleeps.count <= clock.sleepsAllowed {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func switchedOffAndOnDuringAWriteTheNextLookWaitsForIt() async {
        let clock = Clock(sleepsAllowed: 3)
        let backup = SettingsBackup(environment: SettingsBackup.Environment(
            contents: { SettingsBackup.Contents(settings: Data("{}".utf8), secretKeys: [:]) },
            newest: { [log] _, _ in
                log.note("look")
                return nil
            },
            write: { [log] _, _, _ in
                log.note("write starts")
                // Detached, so calling the backup off does not cut the write short: a file being written is not either.
                await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
                log.note("write ends")
            },
            sleep: { try await clock.sleep($0) },
            now: { clock.now }
        ))
        let schedule = BackupSchedule(isOn: true, frequency: .daily)
        backup.use(schedule)
        await wait { log.all.contains("write starts") }
        backup.use(BackupSchedule())
        backup.use(schedule)
        await wait { log.all.count(where: { $0 == "look" }) == 2 }
        #expect(Array(log.all.prefix(4)) == ["look", "write starts", "write ends", "look"])
        backup.stop()
    }

    private func wait(until isThere: () -> Bool) async {
        for _ in 0 ..< 5000 where !isThere() {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func theFirstBackupIsWrittenAfterLaunchAndTheNextWhenItIsDue() async {
        let clock = Clock(sleepsAllowed: 2)
        let backup = makeBackup(clock)
        backup.use(BackupSchedule(isOn: true, frequency: .daily))
        await wait(for: clock)
        #expect(clock.sleeps == [SettingsBackup.launchDelay, Self.day, Self.day])
        #expect(log.all.count == 2)
        #expect(threads.onMain == ["newest": false, "write": false])
        backup.stop()
    }

    @Test func aBackupMadeBeforeIsWaitedOut() async {
        let clock = Clock(sleepsAllowed: 1)
        let backup = makeBackup(clock, newest: clock.now + 60 - 3600)
        backup.use(BackupSchedule(isOn: true, frequency: .daily))
        await wait(for: clock)
        #expect(clock.sleeps.last == Self.day - .seconds(3600))
        #expect(log.all.isEmpty)
        backup.stop()
    }

    @Test func aBackupThatFailsIsTriedAgainLaterAndNotAtOnce() async {
        let clock = Clock(sleepsAllowed: 2)
        let backup = makeBackup(clock, fails: true)
        backup.use(BackupSchedule(isOn: true, frequency: .daily))
        await wait(for: clock)
        #expect(clock.sleeps == [SettingsBackup.launchDelay, SettingsBackup.retryDelay, SettingsBackup.retryDelay])
        #expect(log.all.count == 2)
        backup.stop()
    }

    @Test func switchedOnLaterItBacksUpAtOnceAndSwitchedOffItStops() async {
        let clock = Clock(sleepsAllowed: 1)
        let backup = makeBackup(clock)
        backup.use(BackupSchedule())
        #expect(backup.running == nil)
        backup.use(BackupSchedule(isOn: true, frequency: .weekly))
        await wait(for: clock)
        #expect(clock.sleeps == [.zero, Self.day * 7])
        #expect(log.all.count == 1)
        let running = backup.running
        backup.use(BackupSchedule(isOn: false))
        await running?.value
        #expect(backup.running == nil)
        #expect(log.all.count == 1)
    }

    @Test func theLiveBackupTakesTheSettingsAsTheyAre() throws {
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        settings.aliases = ["a": "x"]
        let backup = SettingsBackup.live(settings: settings) { [] }
        let file = try SettingsTransfer.file(settings: backup.environment.contents().settings, secretKeys: [:], preferences: { ["weather": ["unit": "metric"]] })
        let archive = try SettingsTransfer.decode(file)
        #expect(String(decoding: archive.settings, as: UTF8.self).contains(#""aliases":{"a":"x"}"#))
        #expect(archive.preferences["weather"]?["unit"] as? String == "metric")
    }
}
