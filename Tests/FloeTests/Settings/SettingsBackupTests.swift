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
    private let names = BackupNames(mac: "Studio", owner: "0A1B2C3D")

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

    @Test func aBackupIsNamedAfterTheMacItsOwnerAndTheMoment() throws {
        #expect(try names.name(for: Self.date(2026, 3, 4, 15)) == "Floe Backup Studio 0A1B2C3D 2026-03-04 15.00.00.json")
        let unsafe = BackupNames(mac: "a/b:c", owner: "0A1B2C3D")
        #expect(try unsafe.name(for: Self.date(2026, 3, 4)) == "Floe Backup a-b-c 0A1B2C3D 2026-03-04 09.00.00.json")
    }

    @Test func theOwnerIsMadeOnceAndKeptOutOfTheSettings() throws {
        let defaults = MemoryDefaults()
        let owner = BackupNames.owner(in: defaults)
        #expect(owner.wholeMatch(of: /[0-9A-F]{8}/) != nil)
        #expect(BackupNames.owner(in: defaults) == owner)
        #expect(defaults.string(forKey: BackupNames.ownerKey) == owner)
        #expect(BackupNames.owner(in: MemoryDefaults()) != owner, "another Mac makes its own")
        let exported = try String(decoding: AppSettings(defaults: defaults, savesAfterEdits: false).exportedJSON(), as: UTF8.self)
        #expect(!exported.contains(owner) && !exported.contains(BackupNames.ownerKey), "an export, and sync with it, carries the settings alone")
        defaults.set("../else", forKey: BackupNames.ownerKey)
        #expect(BackupNames.owner(in: defaults).wholeMatch(of: /[0-9A-F]{8}/) != nil, "what is stored goes into a file name")
    }

    @Test func theNewestBackupIsThisMacsAndNotFromTheFuture() throws {
        let now = try Self.date(2026, 3, 10)
        let files = try [
            names.name(for: Self.date(2026, 3, 1)), names.name(for: Self.date(2026, 3, 4)), names.name(for: Self.date(2027, 1, 1)),
            BackupNames(mac: "Laptop", owner: "0A1B2C3D").name(for: Self.date(2026, 3, 9)), "Floe Backup Studio 0A1B2C3D notes.json", "Floe Settings.json",
        ]
        #expect(try names.newest(in: files, now: now) == Self.date(2026, 3, 4))
        #expect(names.newest(in: ["Floe Settings.json"], now: now) == nil)
    }

    @Test func onlyThisMacsOldestBackupsGo() throws {
        let now = try Self.date(2026, 4, 1)
        let mine = try (1 ... BackupNames.kept + 2).map { try names.name(for: Self.date(2026, 3, $0)) }
        let others = try ["taxes.json", BackupNames(mac: "Laptop", owner: "0A1B2C3D").name(for: Self.date(2020, 1, 1))]
        #expect(names.expired(in: mine.shuffled() + others, keeping: now) == [mine[1], mine[0]])
        #expect(names.expired(in: Array(mine.prefix(BackupNames.kept)) + others, keeping: now).isEmpty)
    }

    /// A file with no owner in its name is not this Mac's either: nothing says which Mac of that name wrote it.
    @Test func aMacOfTheSameNameIsAnotherMac() throws {
        let now = try Self.date(2026, 4, 1)
        let other = BackupNames(mac: "Studio", owner: "FFFFFFFF")
        let theirs = try (1 ... BackupNames.kept + 1).map { try other.name(for: Self.date(2026, 3, $0)) }
            + ["Floe Backup Studio 2026-03-09 09.00.00.json", "Floe Backup Studio 0A1B2C3D FFFFFFFF 2026-03-09 09.00.00.json"]
        let mine = try names.name(for: Self.date(2026, 2, 1))
        #expect(names.newest(in: theirs, now: now) == nil)
        #expect(try names.newest(in: theirs + [mine], now: now) == Self.date(2026, 2, 1))
        #expect(names.expired(in: theirs + [mine], keeping: now).isEmpty)
        #expect(other.expired(in: theirs + [mine], keeping: now) == [theirs[0]])
    }

    @Test func theBackupJustWrittenStaysAmongOnesDatedLaterAndTheOldestOfTheOthersGo() throws {
        let now = try Self.date(2026, 3, 10)
        let later = try (1 ... BackupNames.kept).map { try names.name(for: Self.date(2027, 1, $0)) }
        let written = names.name(for: now)
        let earlier = try names.name(for: Self.date(2026, 3, 9))
        #expect(names.expired(in: later + [written], keeping: now) == [later[0]])
        #expect(names.expired(in: later + [written, earlier], keeping: now) == [later[0], earlier], "the ones dated later are the newest there are")
    }
}

/// The folder on disk, in a scratch folder of the test's own.
final class BackupFolderTests {
    private let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("floe-backup-tests-\(UUID().uuidString)", isDirectory: true)
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let names = BackupNames(mac: "Studio", owner: "0A1B2C3D")

    deinit {
        try? FileManager.default.removeItem(at: scratch)
    }

    @Test func twoMacsOfOneNameKeepTheirOwnBackupsInOneFolder() throws {
        let mine = BackupFolder(url: scratch, isOwn: true, names: names)
        let theirs = BackupFolder(url: scratch, isOwn: true, names: BackupNames(mac: "Studio", owner: "FFFFFFFF"))
        for day in 0 ... BackupNames.kept {
            try theirs.save(Data("{}".utf8), at: start + Double(day) * 86400)
        }
        let newest = start + Double(BackupNames.kept) * 86400
        #expect(mine.newest(now: newest) == nil, "the other Mac's backup is not one to wait out")
        try mine.save(Data("{}".utf8), at: start)
        let left = try FileManager.default.contentsOfDirectory(atPath: scratch.path)
        #expect(left.count == BackupNames.kept + 1, "each keeps its own few")
        #expect(mine.newest(now: newest) == start)
        #expect(theirs.newest(now: newest) == newest)
    }

    @Test func aBackupWrittenAfterTheClockWentBackStays() throws {
        let folder = BackupFolder(url: scratch, isOwn: true, names: names)
        let later = (1 ... BackupNames.kept).map { start + Double($0) * 86400 }
        for date in later {
            try folder.save(Data("{}".utf8), at: date)
        }
        try folder.save(Data("{}".utf8), at: start)
        let left = try Set(FileManager.default.contentsOfDirectory(atPath: scratch.path))
        #expect(left == Set(([start] + later.dropFirst()).map(names.name(for:))))
        #expect(folder.newest(now: start) == start)
    }

    @Test func itMakesItsOwnFolderAndKeepsTheNewestFew() throws {
        let folder = BackupFolder(url: scratch, isOwn: true, names: names)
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
        let folder = BackupFolder(url: scratch, isOwn: false, names: names)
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
        let folder = BackupFolder(url: scratch, isOwn: false, names: names)
        #expect(throws: (any Error).self) { try folder.save(Data("{}".utf8), at: start) }
        #expect(!FileManager.default.fileExists(atPath: scratch.path))
    }

    @MainActor
    @Test func aBackupIsAnExportThatImports() async throws {
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let defaults = MemoryDefaults()
        let settings = AppSettings(defaults: defaults, savesAfterEdits: false)
        settings.aliases = ["sample/planets": "pl"]
        settings.backups = BackupSchedule(isOn: true, folder: scratch.path)
        let file = try SettingsTransfer.file(settings: settings.exportedJSON(), secretKeys: ["github": ["token"]], preferences: { [:] })
        try BackupFolder(schedule: settings.backups, defaults: defaults).save(file, at: start)

        let environment = SettingsBackup.live(settings: settings, defaults: defaults) { [] }.environment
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

        func advance(by seconds: TimeInterval) {
            state.withLock { $0.now += seconds }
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

    @Test func aChangeOfFolderDoesNotWaitForALookAtTheFolderBefore() async {
        let clock = Clock(sleepsAllowed: 2)
        let (stalled, disk) = AsyncStream.makeStream(of: Void.self)
        let backup = SettingsBackup(environment: SettingsBackup.Environment(
            contents: { SettingsBackup.Contents(settings: Data("{}".utf8), secretKeys: [:]) },
            newest: { [log] schedule, _ in
                log.note("look \(schedule.folder)")
                if schedule.folder == "stalled" {
                    // Detached, so calling the backup off does not end the look: a disk that stopped answering does not either.
                    await Task.detached { for await _ in stalled {} }.value
                }
                return nil
            },
            write: { [log] _, schedule, _ in log.note("write \(schedule.folder)") },
            sleep: { try await clock.sleep($0) },
            now: { clock.now }
        ))
        backup.use(BackupSchedule(isOn: true, frequency: .daily, folder: "stalled"))
        await wait { log.all == ["look stalled"] }
        backup.use(BackupSchedule(isOn: true, frequency: .daily, folder: "other"))
        await wait { log.all.count == 3 }
        #expect(log.all == ["look stalled", "look other", "write other"])
        disk.finish()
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

    @Test func aScheduleSwitchedOnRightAfterLaunchWaitsForLaunchToEndToo() async {
        let clock = Clock(sleepsAllowed: 2)
        let backup = makeBackup(clock)
        backup.use(BackupSchedule(isOn: false, frequency: .daily))
        clock.advance(by: 20)
        backup.use(BackupSchedule(isOn: true, frequency: .daily))
        await wait(for: clock)
        #expect(clock.sleeps == [.seconds(40), Self.day, Self.day], "what is left of the wait for launch to end")
        backup.stop()
    }

    @Test func aClockSetBackSinceLaunchDoesNotMakeTheWaitForLaunchLonger() async {
        let clock = Clock(sleepsAllowed: 0)
        let backup = makeBackup(clock)
        backup.use(BackupSchedule(isOn: false, frequency: .daily))
        clock.advance(by: -30 * 86400)
        backup.use(BackupSchedule(isOn: true, frequency: .daily))
        await wait(for: clock)
        #expect(clock.sleeps.first == SettingsBackup.launchDelay)
        backup.stop()
    }

    @Test func aBackupWrittenBeforeTheClockWentBackIsNotWaitedOut() async {
        let clock = Clock(sleepsAllowed: 1)
        let backup = SettingsBackup(environment: SettingsBackup.Environment(
            contents: { SettingsBackup.Contents(settings: Data("{}".utf8), secretKeys: [:]) },
            newest: { [log] _, _ in
                log.note("look")
                return nil
            },
            write: { [log] _, _, _ in
                if !log.all.contains("write") {
                    clock.advance(by: -30 * 86400)
                }
                log.note("write")
            },
            sleep: { try await clock.sleep($0) },
            now: { clock.now }
        ))
        backup.use(BackupSchedule(isOn: true, frequency: .daily))
        await wait(for: clock)
        #expect(log.all == ["look", "write", "look", "write"], "the folder is asked again, and has no backup dated up to now")
        #expect(clock.sleeps == [SettingsBackup.launchDelay, Self.day])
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
        clock.advance(by: 60)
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
