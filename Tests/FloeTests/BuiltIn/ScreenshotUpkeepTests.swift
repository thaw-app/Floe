//
//  ScreenshotUpkeepTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

/// A folder of pictures with dates of the test's choosing, and a folder that stands for the Trash.
private nonisolated struct ShotFolder {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: TimeInterval = 24 * 60 * 60

    let root: URL
    let saved: URL
    let added: URL
    let trash: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("floe-upkeep-\(UUID().uuidString)", isDirectory: true)
        saved = root.appendingPathComponent("Desktop", isDirectory: true)
        added = root.appendingPathComponent("CleanShot", isDirectory: true)
        trash = root.appendingPathComponent("Trash", isDirectory: true)
        for folder in [saved, added, trash] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    /// Writes a file that was taken, and last changed, so many days before now.
    @discardableResult
    func write(_ name: String, in folder: URL, daysOld: Double, changedDaysAgo: Double? = nil, capture: Bool = false) throws -> URL {
        let file = folder.appendingPathComponent(name)
        try Data([1]).write(to: file)
        try FileManager.default.setAttributes([
            .creationDate: Self.now.addingTimeInterval(-daysOld * Self.day),
            .modificationDate: Self.now.addingTimeInterval(-(changedDaysAgo ?? daysOld) * Self.day),
        ], ofItemAtPath: file.path)
        if capture {
            try mark(file, as: true)
        }
        return file
    }

    /// Puts on a file the mark macOS puts on a screenshot it takes.
    func mark(_ file: URL, as capture: Bool) throws {
        let value = try PropertyListSerialization.data(fromPropertyList: capture, format: .binary, options: 0)
        let written = value.withUnsafeBytes { setxattr(file.path, ScreenshotUpkeep.captureAttribute, $0.baseAddress, $0.count, 0, 0) }
        try #require(written == 0)
    }

    /// Moves a file into the folder that stands for the Trash, as the pass is told to.
    func moveToTrash(_ file: URL) throws {
        try FileManager.default.moveItem(at: file, to: trash.appendingPathComponent(file.lastPathComponent))
    }

    func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }
}

struct ScreenshotUpkeepTests {
    @Test func aScreenshotStaysForeverUntilATimeIsChosen() {
        #expect(ScreenshotRetention.allCases.map(\.days) == [nil, 7, 30, 90])
        #expect(ScreenshotRetention.allCases.map(\.title) == ["Never", "After 7 days", "After 30 days", "After 90 days"])
        #expect(AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false).screenshotRetention == .forever)
        #expect(ScreenshotRetention.explanation.contains("pin"))
    }

    @Test func aPinStaysWithTheFileThroughARename() throws {
        let folder = try ShotFolder()
        defer { folder.remove() }
        let file = try folder.write("one.png", in: folder.saved, daysOld: 1)
        #expect(!ScreenshotPins.isPinned(file))
        #expect(ScreenshotPins.set(false, on: file), "taking off a pin that is not there changes nothing")

        #expect(ScreenshotPins.set(true, on: file))
        #expect(ScreenshotPins.isPinned(file))
        let renamed = folder.saved.appendingPathComponent("invoice.png")
        try FileManager.default.moveItem(at: file, to: renamed)
        #expect(ScreenshotPins.isPinned(renamed))

        #expect(ScreenshotPins.set(false, on: renamed))
        #expect(!ScreenshotPins.isPinned(renamed))
        #expect(!ScreenshotPins.set(true, on: file), "the file is no longer there")
    }

    @Test func thePinnedOnesAreFoundAmongMany() async throws {
        let folder = try ShotFolder()
        defer { folder.remove() }
        let kept = try folder.write("kept.png", in: folder.saved, daysOld: 1)
        try folder.write("loose.png", in: folder.saved, daysOld: 2)
        #expect(ScreenshotPins.set(true, on: kept))
        let shots = ScreenshotLibrary.pictures(in: folder.saved)
        let pinned = shots.filter { $0.url.lastPathComponent == kept.lastPathComponent }.map(\.id)
        #expect(pinned.count == 1)
        #expect(await ScreenshotPins.pinned(among: shots) == Set(pinned))
    }

    @Test func onlyAFileMacOSMarkedIsACapture() throws {
        let folder = try ShotFolder()
        defer { folder.remove() }
        let plain = try folder.write("photo.png", in: folder.saved, daysOld: 1)
        let taken = try folder.write("Screenshot.png", in: folder.saved, daysOld: 1, capture: true)
        let unmarked = try folder.write("was.png", in: folder.saved, daysOld: 1)
        try folder.mark(unmarked, as: false)
        #expect(!ScreenshotUpkeep.isCapture(plain))
        #expect(ScreenshotUpkeep.isCapture(taken))
        #expect(!ScreenshotUpkeep.isCapture(unmarked))
        #expect(!ScreenshotUpkeep.isCapture(folder.saved.appendingPathComponent("gone.png")))
    }

    @Test func upkeepLooksOnlyWhereScreenshotsAreSaved() throws {
        let folder = try ShotFolder()
        defer { folder.remove() }
        try folder.write("Screenshot.png", in: folder.saved, daysOld: 3, capture: true)
        try folder.write("holiday.png", in: folder.saved, daysOld: 3)
        try folder.write("notes.txt", in: folder.saved, daysOld: 3, capture: true)
        let filed = folder.saved.appendingPathComponent("Project", isDirectory: true)
        try FileManager.default.createDirectory(at: filed, withIntermediateDirectories: true)
        try folder.write("filed.png", in: filed, daysOld: 3, capture: true)
        try folder.write("CleanShot.png", in: folder.added, daysOld: 2)

        let found = ScreenshotUpkeep.candidates(saved: folder.saved, added: [folder.added])
        #expect(found.map(\.url.lastPathComponent) == ["CleanShot.png", "Screenshot.png"], "a picture beside the screenshots, and one filed in a folder, are left out")
        let both = ScreenshotUpkeep.candidates(saved: folder.saved, added: [folder.saved])
        #expect(both.map(\.url.lastPathComponent).sorted() == ["Screenshot.png", "holiday.png"], "a folder the user added is theirs to name: every picture in it counts, once")
    }

    @Test func aScreenshotIsPastItsTimeWhenNeitherTakenNorChangedWithinTheDays() {
        func shot(_ name: String, taken: Double, changed: Double) -> Screenshot {
            let day: TimeInterval = 24 * 60 * 60
            return Screenshot(url: URL(fileURLWithPath: "/shots/\(name).png"), taken: ShotFolder.now.addingTimeInterval(-taken * day), modified: ShotFolder.now.addingTimeInterval(-changed * day))
        }
        let unknown = Screenshot(url: URL(fileURLWithPath: "/shots/unknown.png"), taken: .distantPast, modified: .distantPast)
        let shots = [shot("old", taken: 31, changed: 31), shot("edge", taken: 30, changed: 30), shot("new", taken: 29, changed: 29), shot("marked up", taken: 60, changed: 2), unknown]
        #expect(ScreenshotUpkeep.expired(shots, days: 30, now: ShotFolder.now).map(\.name) == ["old", "edge"])
        #expect(ScreenshotUpkeep.expired(shots, days: 7, now: ShotFolder.now).map(\.name) == ["old", "edge", "new"])
        #expect(ScreenshotUpkeep.expired(shots, days: 90, now: ShotFolder.now).isEmpty)
    }

    @Test func aPassMovesTheOldOnesToTheTrashAndLeavesThePinnedOnes() async throws {
        let folder = try ShotFolder()
        defer { folder.remove() }
        try folder.write("old.png", in: folder.saved, daysOld: 40, capture: true)
        let pinned = try folder.write("pinned.png", in: folder.saved, daysOld: 40, capture: true)
        #expect(ScreenshotPins.set(true, on: pinned))
        try folder.write("new.png", in: folder.saved, daysOld: 3, capture: true)
        try folder.write("photo.png", in: folder.saved, daysOld: 400)
        try folder.write("old shot.png", in: folder.added, daysOld: 31)
        try folder.write("stuck.png", in: folder.added, daysOld: 35)

        let swept = await ScreenshotUpkeep.sweep(saved: folder.saved, added: [folder.added], days: 30, now: ShotFolder.now) { file in
            if file.lastPathComponent == "stuck.png" {
                throw CocoaError(.fileWriteNoPermission)
            }
            try folder.moveToTrash(file)
        }
        #expect(swept == ScreenshotUpkeep.Swept(names: ["old shot.png", "old.png"], days: 30), "newest first, and without the one that would not move")
        #expect(folder.names(in: folder.trash) == ["old shot.png", "old.png"])
        #expect(folder.names(in: folder.saved) == ["new.png", "photo.png", "pinned.png"])
        #expect(folder.names(in: folder.added) == ["stuck.png"])
    }

    @Test func aPassCalledOffMovesNoMore() async throws {
        let folder = try ShotFolder()
        defer { folder.remove() }
        for (index, name) in ["first.png", "second.png", "third.png"].enumerated() {
            try folder.write(name, in: folder.saved, daysOld: 40 + Double(index), capture: true)
        }
        let pass = Task {
            await ScreenshotUpkeep.sweep(saved: folder.saved, added: [], days: 30, now: ShotFolder.now) { file in
                try folder.moveToTrash(file)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        #expect(await pass.value.names == ["first.png"], "called off after the first, which is in the Trash and on the receipt")
        #expect(folder.names(in: folder.trash) == ["first.png"])
        #expect(folder.names(in: folder.saved) == ["second.png", "third.png"])
    }

    @Test func anImportThatAddsAScreenshotFolderDoesNotPutItUnderThisMacsChoice() throws {
        let other = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        other.screenshotFolders = ["/Users/me/Pictures"]
        other.screenshotRetention = .week
        let file = try other.exportedJSON()

        let here = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        here.screenshotFolders = ["/Users/me/Pictures", "/Users/me/Pictures/CleanShot"]
        here.screenshotRetention = .month
        try here.importJSON(file)
        #expect(here.screenshotFolders == ["/Users/me/Pictures"])
        #expect(here.screenshotRetention == .month, "a folder this Mac already named, and this Mac's own time")

        here.screenshotFolders = []
        try here.importJSON(file)
        #expect(here.screenshotFolders == ["/Users/me/Pictures"])
        #expect(here.screenshotRetention == .forever, "a folder from the file is not swept until a time is chosen again")
    }

    @Test func theReceiptNamesWhatWasMovedAndWhereItIs() {
        let few = Receipt.swept(ScreenshotUpkeep.Swept(names: ["a.png", "b.png"], days: 30), now: ShotFolder.now)
        #expect(few.kind == .upkeep)
        #expect(few.title == "Moved old screenshots to the Trash")
        #expect(few.detail == "Older than 30 days:\na.png\nb.png")
        #expect(!few.canUndo)
        #expect(few.text.hasSuffix("To get one back, take it out of the Trash."), "it does not say where they are, as some may be back")
        #expect(!few.text.contains("cannot be undone"))

        let many = Receipt.swept(ScreenshotUpkeep.Swept(names: (1 ... 23).map { "\($0).png" }, days: 7))
        let lines = many.detail.split(separator: "\n")
        #expect(lines.count == Receipt.sweptNamesListed + 2)
        #expect(lines.first == "Older than 7 days:")
        #expect(lines.last == "and 3 more")
    }
}

/// The wait between passes, over a clock that moves only when the sweeper sleeps.
@MainActor
struct ScreenshotSweeperTests {
    private nonisolated final class Clock: Sendable {
        private let slept = Mutex<[Duration]>([])
        let sleepsAllowed: Int

        init(sleepsAllowed: Int) {
            self.sleepsAllowed = sleepsAllowed
        }

        var sleeps: [Duration] {
            slept.withLock { $0 }
        }

        /// Past the sleeps allowed it waits to be cancelled, as a real one would for a day.
        func sleep(_ duration: Duration) async throws {
            let isOver = slept.withLock {
                $0.append(duration)
                return $0.count > sleepsAllowed
            }
            if isOver {
                try await Task.sleep(for: .seconds(600))
            }
        }
    }

    private let log = CallLog()
    private let saved = URL(fileURLWithPath: "/Users/me/Desktop")
    private let added = [URL(fileURLWithPath: "/Users/me/Pictures/CleanShot")]

    private func environment(_ clock: Clock, moving names: [String]) -> ScreenshotSweeper.Environment {
        ScreenshotSweeper.Environment(
            saved: { [saved] in saved },
            sweep: { [log] saved, added, days, _ in
                log.note("\(saved.lastPathComponent) \(added.map(\.lastPathComponent)) \(days)")
                return ScreenshotUpkeep.Swept(names: names, days: days)
            },
            sleep: { try await clock.sleep($0) },
            now: { ShotFolder.now }
        )
    }

    private func wait(until isThere: () -> Bool) async {
        for _ in 0 ..< 5000 where !isThere() {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func aPassRunsAMinuteAfterTheChoiceAndThenOnceADay() async {
        let clock = Clock(sleepsAllowed: 2)
        let sweeper = ScreenshotSweeper(environment: environment(clock, moving: ["old.png"]))
        var receipts: [Receipt] = []
        sweeper.record = { receipts.append($0) }

        sweeper.use(.month, folders: added)
        await wait { clock.sleeps.count == 3 }
        #expect(clock.sleeps == [.seconds(60), .seconds(86400), .seconds(86400)])
        #expect(log.all == ["Desktop [\"CleanShot\"] 30", "Desktop [\"CleanShot\"] 30"])
        #expect(receipts.map(\.detail) == ["Older than 30 days:\nold.png", "Older than 30 days:\nold.png"])
        #expect(receipts.allSatisfy { $0.date == ShotFolder.now })

        sweeper.use(.forever, folders: added)
        #expect(sweeper.running == nil)
    }

    @Test func aPassThatMovedNothingLeavesNoReceipt() async {
        let clock = Clock(sleepsAllowed: 1)
        let sweeper = ScreenshotSweeper(environment: environment(clock, moving: []))
        var receipts: [Receipt] = []
        sweeper.record = { receipts.append($0) }
        sweeper.use(.week, folders: [])
        await wait { clock.sleeps.count == 2 }
        #expect(log.all == ["Desktop [] 7"])
        #expect(receipts.isEmpty)
        sweeper.use(.forever, folders: [])
    }

    @Test func aChoiceChangedBeforeThePassIsFollowedInPlaceOfTheOneBefore() async {
        let clock = Clock(sleepsAllowed: 0)
        let sweeper = ScreenshotSweeper(environment: environment(clock, moving: ["old.png"]))
        sweeper.use(.week, folders: [])
        let first = sweeper.running
        await wait { clock.sleeps.count == 1 }
        sweeper.use(.forever, folders: [])
        await first?.value
        #expect(log.all.isEmpty, "the week chosen by mistake moved nothing")
        #expect(sweeper.running == nil)
    }

    @Test func theFeatureFollowsTheSettingAndKeepsAReceiptOfEachPass() async {
        let clock = Clock(sleepsAllowed: 1)
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        var featureEnvironment = ScreenshotFeature.Environment()
        featureEnvironment.sweeper = environment(clock, moving: ["old.png"])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-text-\(UUID().uuidString)/\(ScreenshotTextStore.fileName)")
        let feature = ScreenshotFeature(settings: settings, file: file, environment: featureEnvironment)
        var receipts: [Receipt] = []
        feature.host.record = { receipts.append($0) }
        #expect(feature.sweeper.running == nil, "nothing is moved until a time is chosen")

        settings.screenshotFolders = ["/Users/me/Pictures/CleanShot"]
        #expect(feature.sweeper.running == nil)
        settings.screenshotRetention = .quarter
        await wait { clock.sleeps.count == 2 }
        #expect(log.all == ["Desktop [\"CleanShot\"] 90"])
        #expect(receipts.map(\.kind) == [.upkeep])

        settings.screenshotRetention = .forever
        #expect(feature.sweeper.running == nil)
    }
}
