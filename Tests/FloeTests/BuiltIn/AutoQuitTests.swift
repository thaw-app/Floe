//
//  AutoQuitTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

private nonisolated let bank = OpenApp(processID: 10, identifier: "com.example.Bank")
private nonisolated let mail = OpenApp(processID: 20, identifier: "com.example.Mail")
private nonisolated let editor = OpenApp(processID: 30, identifier: "com.example.Editor")

@MainActor
struct AutoQuitScheduleTests {
    private let start = SuspendingClock().now
    private let chosen: [String: AutoQuitDelay] = [bank.identifier: .three, mail.identifier: .one]

    private func minutes(_ count: Int) -> SuspendingClock.Instant {
        start.advanced(by: .seconds(count * 60))
    }

    @Test func anAppIsDueItsOwnTimeAfterItLeftTheFront() {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: chosen, open: [bank, mail], front: bank, now: start)
        #expect(schedule.nextDeadline == minutes(1), "Mail is in the background, Bank is in front")
        schedule.update(chosen: chosen, open: [bank], front: editor, now: minutes(1))
        #expect(schedule.nextDeadline == minutes(4), "Mail has quit, Bank left the front")
        #expect(schedule.takeDue(now: minutes(3), media: MediaInUse()).isEmpty)
        #expect(schedule.takeDue(now: minutes(4), media: MediaInUse()) == [bank])
    }

    @Test func comingToTheFrontStartsTheTimeOver() {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: chosen, open: [bank], front: editor, now: start)
        schedule.update(chosen: chosen, open: [bank], front: bank, now: minutes(2))
        #expect(schedule.nextDeadline == nil)
        schedule.update(chosen: chosen, open: [bank], front: editor, now: minutes(5))
        #expect(schedule.nextDeadline == minutes(8))
        schedule.update(chosen: chosen, open: [bank], front: mail, now: minutes(6))
        #expect(schedule.nextDeadline == minutes(8), "another app coming to the front changes nothing")
    }

    @Test func anAppThatStaysOpenIsAskedAgainOnlyAfterItWasInFront() {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: chosen, open: [bank], front: editor, now: start)
        #expect(schedule.takeDue(now: minutes(3), media: MediaInUse()) == [bank])
        schedule.update(chosen: chosen, open: [bank], front: editor, now: minutes(4))
        #expect(schedule.nextDeadline == nil)
        #expect(schedule.takeDue(now: minutes(60), media: MediaInUse()).isEmpty)
        schedule.update(chosen: chosen, open: [bank], front: bank, now: minutes(61))
        schedule.update(chosen: chosen, open: [bank], front: editor, now: minutes(62))
        #expect(schedule.takeDue(now: minutes(65), media: MediaInUse()) == [bank])
    }

    @Test func aChangedTimeStartsOverAndAnAppNoLongerChosenIsLeftAlone() {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: [bank.identifier: .fifteen], open: [bank], front: editor, now: start)
        schedule.update(chosen: [bank.identifier: .one], open: [bank], front: editor, now: minutes(10))
        #expect(schedule.nextDeadline == minutes(11), "it does not quit the moment the time is shortened")
        schedule.update(chosen: [:], open: [bank], front: editor, now: minutes(10))
        #expect(schedule.nextDeadline == nil)
    }

    @Test func anotherAppWithTheSameProcessIDStartsItsOwnTime() {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: chosen, open: [bank], front: editor, now: start)
        schedule.update(chosen: chosen, open: [OpenApp(processID: bank.processID, identifier: mail.identifier)], front: editor, now: minutes(2))
        #expect(schedule.nextDeadline == minutes(3))
    }

    @Test func finderNeverQuitsWhateverTheSettingsHold() {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: [AutoQuit.finder: .one], open: [OpenApp(processID: 1, identifier: AutoQuit.finder)], front: editor, now: start)
        #expect(schedule.nextDeadline == nil)
    }

    @Test func theAppUnderALockedScreenIsStillInFront() {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: chosen, open: [bank, mail], front: bank, now: start)
        schedule.update(chosen: chosen, open: [bank, mail], front: OpenApp(processID: 5, identifier: AutoQuitSchedule.loginWindow), now: start)
        #expect(schedule.takeDue(now: minutes(30), media: MediaInUse()) == [mail])
    }

    @Test func anAppThatPlaysWaitsItsTimeAgainAndARecordingHoldsEveryApp() {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: chosen, open: [bank, mail], front: editor, now: start)
        let playing = MediaInUse(audio: [AudioUse(identifier: "com.example.Bank.helper", plays: true)])
        #expect(schedule.takeDue(now: minutes(3), media: playing) == [mail])
        #expect(schedule.nextDeadline == minutes(6))
        #expect(schedule.takeDue(now: minutes(6), media: MediaInUse(usesCamera: true)).isEmpty)
        #expect(schedule.takeDue(now: minutes(9), media: MediaInUse()) == [bank])
    }

    @Test func whatPlaysAndWhatRecords() {
        #expect(MediaInUse(audio: [AudioUse(identifier: "org.other", records: true)]).needs(bank.identifier))
        #expect(!MediaInUse(audio: [AudioUse(identifier: "com.apple.CoreSpeech", records: true)]).needs(bank.identifier), "Siri listens all the time")
        #expect(!MediaInUse(audio: [AudioUse(identifier: "com.example.Banking", plays: true)]).needs(bank.identifier))
        #expect(MediaInUse(audio: [AudioUse(identifier: "com.apple.WebKit.GPU", plays: true)]).needs("com.apple.Safari"))
        #expect(!MediaInUse(audio: [AudioUse(identifier: bank.identifier)]).needs(bank.identifier))
        #expect(MediaInUse(audio: nil).needs(bank.identifier), "sound that could not be read is not silence")
    }

    @Test func whatCouldNotBeReadOfAProcessOrACameraMayBeInUse() {
        #expect(MediaInUse(audio: [AudioUse(identifier: "org.other", records: nil)]).needs(bank.identifier))
        #expect(MediaInUse(audio: [AudioUse(identifier: "org.other", plays: nil)]).needs(bank.identifier))
        #expect(MediaInUse(audio: [AudioUse(identifier: nil, plays: true)]).needs(bank.identifier), "the sound may be Bank's")
        #expect(MediaInUse(audio: [AudioUse(identifier: nil, records: true)]).isRecording, "a recording counts whoever makes it")
        #expect(!MediaInUse(audio: [AudioUse(identifier: nil)]).needs(bank.identifier), "a silent process needs no name")
        #expect(MediaInUse(usesCamera: nil).needs(bank.identifier), "a camera that could not be read is not one at rest")
    }

    @Test(arguments: [
        MediaInUse(audio: nil),
        MediaInUse(audio: [AudioUse(identifier: "org.other", records: nil)]),
        MediaInUse(usesCamera: nil),
    ])
    func whileWhatIsInUseCannotBeReadNoAppIsDue(unread: MediaInUse) {
        var schedule = AutoQuitSchedule()
        schedule.update(chosen: chosen, open: [bank, mail], front: editor, now: start)
        #expect(schedule.takeDue(now: minutes(3), media: unread).isEmpty)
        #expect(schedule.nextDeadline == minutes(4), "each waits its time again")
        #expect(schedule.takeDue(now: minutes(6), media: MediaInUse()).sorted { $0.processID < $1.processID } == [bank, mail])
    }
}

/// The system in a test: the clock, the apps and the alarm move only when told.
private final class FakeMac {
    var now = SuspendingClock().now
    var open: [OpenApp] = []
    var front: OpenApp?
    var quit: [OpenApp] = []
    var alarm: SuspendingClock.Instant?
    var ring: () async -> Void = {}
    var appsChanged: (@MainActor () -> Void)?

    func controller(media: MediaInUse = MediaInUse()) -> AutoQuitController {
        AutoQuitController(system: AutoQuitController.System(
            now: { self.now },
            open: { identifiers in self.open.filter { identifiers.contains($0.identifier) } },
            front: { self.front },
            media: { media },
            quit: { self.quit.append($0) },
            watchApps: { self.appsChanged = $0 },
            wake: { self.alarm = $0; self.ring = $1 }
        ))
    }
}

@MainActor
struct AutoQuitControllerTests {
    @Test func withNothingChosenNothingIsFollowed() {
        let mac = FakeMac()
        mac.open = [bank]
        let controller = mac.controller()
        controller.use([:])
        #expect(mac.appsChanged == nil)
        #expect(mac.alarm == nil)
        controller.use([bank.identifier: .one])
        #expect(mac.appsChanged != nil)
        #expect(mac.alarm == mac.now.advanced(by: .seconds(60)))
        controller.use([:])
        #expect(mac.appsChanged == nil)
        #expect(mac.alarm == nil)
    }

    @Test func aDueAppIsAskedOnceAndTheAlarmMovesToTheNext() async {
        let mac = FakeMac()
        mac.open = [bank, mail]
        mac.front = editor
        let controller = mac.controller()
        controller.use([bank.identifier: .one, mail.identifier: .three])
        let start = mac.now
        mac.now = start.advanced(by: .seconds(60))
        await mac.ring()
        #expect(mac.quit == [bank])
        #expect(mac.alarm == start.advanced(by: .seconds(180)))
        mac.open = [mail]
        mac.front = mail
        mac.appsChanged?()
        #expect(mac.alarm == nil)
    }

    @Test func anAlarmReplacedWhileItLooksAtTheSoundQuitsNothing() async {
        let mac = FakeMac()
        mac.open = [bank]
        mac.front = editor
        let controller = mac.controller()
        controller.use([bank.identifier: .one])
        mac.now = mac.now.advanced(by: .seconds(60))
        let ring = mac.ring
        let replaced = Task { await ring() }
        replaced.cancel()
        await replaced.value
        #expect(mac.quit.isEmpty)
        await mac.ring()
        #expect(mac.quit == [bank], "the alarm that took its place still quits it")
    }

    @Test func anAppThatCameToTheFrontAsItsTimeEndedStaysOpen() async {
        let mac = FakeMac()
        mac.open = [bank]
        mac.front = editor
        let controller = mac.controller()
        controller.use([bank.identifier: .one])
        mac.now = mac.now.advanced(by: .seconds(60))
        mac.front = bank
        await mac.ring()
        #expect(mac.quit.isEmpty)
    }

    @Test func whileTheSoundCannotBeReadADueAppStaysOpen() async {
        let mac = FakeMac()
        mac.open = [bank]
        mac.front = editor
        let controller = mac.controller(media: MediaInUse(audio: nil))
        controller.use([bank.identifier: .one])
        let start = mac.now
        mac.now = start.advanced(by: .seconds(60))
        await mac.ring()
        #expect(mac.quit.isEmpty)
        #expect(mac.alarm == start.advanced(by: .seconds(120)), "it is looked at again once its time went by once more")
    }
}

@MainActor
struct AutoQuitSettingTests {
    @Test func anAppIsAddedOnceAndNeverFinder() {
        let apps = AutoQuit.adding("com.example.Bank", to: [:])
        #expect(apps == ["com.example.Bank": .three])
        #expect(AutoQuit.adding("com.example.Bank", to: ["com.example.Bank": .ten]) == ["com.example.Bank": .ten], "it keeps its time")
        #expect(AutoQuit.adding(AutoQuit.finder, to: [:]).isEmpty)
        #expect(AutoQuit.adding(nil, to: [:]).isEmpty)
        #expect(!AutoQuit.mayQuit("org.thaw.floe", floe: "org.thaw.floe"))
        #expect(AutoQuitDelay.allCases.map(\.rawValue) == [1, 3, 5, 10, 15])
        #expect(AutoQuitDelay.five.title.contains("5"))
    }

    @Test func theChosenAppsAreKeptWithTheSettings() {
        let defaults = MemoryDefaults()
        let settings = AppSettings(defaults: defaults, savesAfterEdits: false)
        #expect(settings.autoQuitApps.isEmpty)
        settings.autoQuitApps = ["com.example.Bank": .ten]
        settings.save()
        #expect(AppSettings(defaults: defaults, savesAfterEdits: false).autoQuitApps == ["com.example.Bank": .ten])
    }

    @Test func anAppsRowSwitchesAutoQuit() throws {
        let row = try BankRow()
        try #require(row.action("Enable Auto Quit")).run()
        #expect(row.settings.autoQuitApps == ["com.example.Bank": .three])
        #expect(row.action("Enable Auto Quit") == nil)
        try #require(row.action("Disable Auto Quit")).run()
        #expect(row.settings.autoQuitApps.isEmpty)
        #expect(row.said == ["Bank quits after \(AutoQuitDelay.three.title) in the background", "Bank no longer quits by itself"])
    }

    @Test func aRowMadeBeforeTheSettingChangedSaysWhatHoldsNow() throws {
        let row = try BankRow()
        let enable = try #require(row.action("Enable Auto Quit"))
        row.settings.autoQuitApps = ["com.example.Bank": .ten]
        enable.run()
        #expect(row.settings.autoQuitApps == ["com.example.Bank": .ten], "enabling an app chosen meanwhile leaves it on, with its time")
        let disable = try #require(row.action("Disable Auto Quit"))
        row.settings.autoQuitApps = [:]
        disable.run()
        #expect(row.settings.autoQuitApps.isEmpty)
        #expect(row.said == ["Bank quits after \(AutoQuitDelay.ten.title) in the background", "Bank no longer quits by itself"])
    }

    @Test func theLauncherPutsAutoQuitInAnAppsActions() throws {
        let row = try BankRow()
        let model = LauncherModel(settings: row.settings, usage: UsageStore(defaults: MemoryDefaults(), later: { _, _ in }), snapshot: CatalogSnapshot(apps: [], commands: []))
        #expect(model.rootActions(for: .app(row.app)).contains { $0?.title == "Enable Auto Quit" })
    }
}

/// The row of one app, Bank, which is a bundle on disk until the test is over.
@MainActor
private final class BankRow {
    let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
    let app: AppEntry
    private(set) var said: [String] = []
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-autoquit-\(UUID().uuidString)")

    init() throws {
        let url = folder.appendingPathComponent("Bank.app")
        let contents = url.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.example.Bank"], format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        app = AppEntry(name: "Bank", url: url)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    func action(_ title: String) -> ItemAction? {
        let host = ActionHost(showHUD: { [weak self] in self?.said.append($0) }, dismiss: {})
        return AutoQuit.actions(for: app, settings: settings, host: host).compactMap(\.self).first { $0.title == title }
    }
}
