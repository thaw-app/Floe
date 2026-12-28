//
//  KeepAwakeTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

@MainActor
struct KeepAwakeTests {
    private static let english = Locale(identifier: "en_US")
    private let utc = TimeZone.gmt
    /// 2027-01-15, a Friday, at 08:00 in UTC.
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let build = RunningProcess(pid: 400, path: "/usr/bin/xcodebuild", memory: 1 << 20)

    private func hours(_ count: Double) -> Date {
        now.addingTimeInterval(count * 3600)
    }

    // MARK: What is typed

    @Test(arguments: [("2h", 7200.0), ("45m", 2700), ("1h 30m", 5400), ("90", 5400)])
    func aLengthOfTimeEndsAfterIt(text: String, seconds: TimeInterval) {
        #expect(AwakeEnd.time(in: text, now: now, here: utc) == .after(seconds))
    }

    @Test func aTimeThatPassedTodayIsTomorrows() {
        #expect(AwakeEnd.time(in: "until 18:30", now: now, here: utc) == .at(hours(10.5)))
        #expect(AwakeEnd.time(in: "Until 6:30 pm", now: now, here: utc) == .at(hours(10.5)))
        #expect(AwakeEnd.time(in: "until 7:00", now: now, here: utc) == .at(hours(23)))
        #expect(AwakeEnd.time(in: "until 8:00", now: now, here: utc) == .at(hours(24)), "now is no end")
    }

    @Test func tomorrowsTimeIsTheClocksAcrossAChangeToSummerTime() throws {
        let here = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // 2027-03-13 at 20:00, the evening before the clocks go forward.
        let evening = Date(timeIntervalSince1970: 1_804_996_800)
        #expect(AwakeEnd.time(in: "until 7:00", now: evening, here: here) == .at(evening.addingTimeInterval(10 * 3600)))
    }

    @Test(arguments: ["", "0m", "25h", "2h tea", "until", "until 25:00", "until 18", "untilx 18:30", "in the morning"])
    func whatNamesNoEndIsAnOrdinarySearch(text: String) {
        #expect(AwakeEnd.time(in: text, now: now, here: utc) == nil)
        #expect(AwakeEnd.processName(in: text) == nil)
        #expect(AwakeSearchScope().text(in: SearchContext(query: "awake \(text)")) == nil)
    }

    // MARK: The rows

    @Test func aTimeIsOneRowAndANameListsTheProcessesThatMatch() {
        var scope = AwakeSearchScope()
        scope.now = { [now] in now }
        scope.running = { [build] in [build, RunningProcess(pid: 500, path: "/usr/bin/node", memory: 1)] }
        let titles: (String) -> [String] = { text in
            scope.results(for: text, context: SearchContext(query: "awake " + text)).map(\.title)
        }
        #expect(scope.text(in: SearchContext(query: "Awake 2h")) == "2h")
        #expect(titles("2h") == ["Keep Awake for \(TimeLength.text(7200))"])
        #expect(scope.text(in: SearchContext(query: "awake until xcode")) == "until xcode")
        #expect(titles("until xcode") == ["Keep Awake until xcodebuild ends"])
        #expect(titles("until nothing").isEmpty)
        #expect(titles("nothing").isEmpty)

        let row = RootItem.awake(.start(.process(build)))
        #expect(row.id == "awake:400")
        #expect(row.rowLabel == Processes.label(for: build))
        #expect(row.isScopeResult)
        #expect(row.settingsKey == nil)
        #expect(!LauncherModel.keepsItsPlace(row))
        #expect(RootItem.awake(.start(.after(60))).id == "awake")
        #expect(RootItem.awake(.start(.after(60))).rowLabel == "System")
    }

    @Test func theEndIsSaidWithItsDayWhenItIsNotToday() {
        let say: (AwakeEnd) -> String = { [now, utc] in
            // The space before PM is a narrow one.
            $0.line(now: now, locale: Self.english, timeZone: utc).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        #expect(say(.after(7200)) == "Keeping your Mac awake until 10:00 AM")
        #expect(say(.at(hours(10.5))) == "Keeping your Mac awake until 6:30 PM")
        #expect(say(.at(hours(23))) == "Keeping your Mac awake until Sat 7:00 AM")
        #expect(say(.process(build)) == "Keeping your Mac awake until xcodebuild ends")
        #expect(AwakeEnd.at(hours(10.5)).title(now: now, locale: Self.english, timeZone: utc).hasPrefix("Keep Awake until 6:30"))
    }

    // MARK: The end

    /// A Mac that only counts what holds it awake, and waits that end when the test says so.
    private final class FakeMac {
        var holds = 0
        var displayHolds = 0
        var refuses = false
        var isGone = false
        var waited: [TimeInterval] = []
        var ends: [() -> Void] = []
        var calledOff = 0

        /// How far the clock was set, and how much time has passed.
        var clockSet: TimeInterval = 0
        var passed: TimeInterval = 0

        func environment(now: Date) -> KeepAwakeEnvironment {
            let start = ContinuousClock.now
            return KeepAwakeEnvironment(
                now: { now.addingTimeInterval(self.passed + self.clockSet) },
                elapsed: { start + .seconds(self.passed) },
                hold: { keepsDisplayOn in
                    guard !self.refuses else { return nil }
                    self.holds += 1
                    self.displayHolds += keepsDisplayOn ? 1 : 0
                    return {
                        self.holds -= 1
                        self.displayHolds -= keepsDisplayOn ? 1 : 0
                    }
                },
                wait: { seconds, end in
                    self.waited.append(seconds)
                    self.ends.append(end)
                    return { self.calledOff += 1 }
                },
                waitUntil: { date, end in
                    self.waited.append(date.timeIntervalSince(now))
                    self.ends.append(end)
                    return { self.calledOff += 1 }
                },
                whenEnded: { _, end in
                    guard !self.isGone else { return nil }
                    self.ends.append(end)
                    return { self.calledOff += 1 }
                }
            )
        }
    }

    private func keepAwake(on mac: FakeMac) -> KeepAwake {
        let awake = KeepAwake()
        awake.environment = mac.environment(now: now)
        return awake
    }

    @Test func itHoldsUntilItIsFlippedBack() {
        let mac = FakeMac()
        let awake = keepAwake(on: mac)
        #expect(awake.flip() == "Keeping your Mac awake")
        #expect(awake.isOn && mac.holds == 1)
        #expect(mac.ends.isEmpty, "no end was asked for")
        #expect(awake.flip() == "Your Mac can sleep again")
        #expect(!awake.isOn && mac.holds == 0)
    }

    @Test func itLetsGoWhenTheTimeComesOrTheProcessEnds() {
        let mac = FakeMac()
        let awake = keepAwake(on: mac)
        for end in [AwakeEnd.after(7200), .at(hours(1)), .process(build)] {
            #expect(awake.start(until: end) == end.line(now: now))
            #expect(awake.isOn && mac.holds == 1)
            mac.ends.last?()
            #expect(!awake.isOn && mac.holds == 0)
        }
        #expect(mac.waited == [7200, 3600])
    }

    @Test func turningItOffByHandCallsTheEndOff() {
        let mac = FakeMac()
        let awake = keepAwake(on: mac)
        _ = awake.start(until: .after(60))
        #expect(awake.flip() == "Your Mac can sleep again")
        #expect(mac.calledOff == 1 && mac.holds == 0)
    }

    @Test func aNewEndTakesThePlaceOfTheOneBefore() {
        let mac = FakeMac()
        let awake = keepAwake(on: mac)
        _ = awake.flip()
        _ = awake.start(until: .after(60))
        _ = awake.start(until: .process(build))
        #expect(mac.calledOff == 1)
        #expect(mac.holds == 1, "one hold, however often it is asked")
    }

    @Test func whatCannotBeWaitedForOrHeldChangesNothing() {
        let mac = FakeMac()
        let awake = keepAwake(on: mac)
        _ = awake.start(until: .after(60))
        mac.isGone = true
        #expect(awake.start(until: .process(build)) == "That process has already ended")
        #expect(awake.isOn && mac.calledOff == 0, "the end it had stays")

        let refusing = FakeMac()
        refusing.refuses = true
        let refused = keepAwake(on: refusing)
        #expect(refused.flip() == "Couldn't keep your Mac awake")
        #expect(refused.start(until: .after(60)) == "Couldn't keep your Mac awake")
        #expect(!refused.isOn && refusing.calledOff == 1)
    }

    // MARK: While it is on

    @Test func itKnowsWhenItEndsAndSaysWhenThatChanges() {
        let mac = FakeMac()
        let awake = keepAwake(on: mac)
        var changes = 0
        awake.observe { changes += 1 }
        _ = awake.flip()
        #expect(awake.end == .never)
        _ = awake.start(until: .after(7200))
        #expect(awake.end == .at(hours(2)), "the moment, so the time left can be told later")
        awake.extend(by: 3600)
        #expect(awake.end == .at(hours(3)) && mac.waited == [7200, 10800] && mac.holds == 1)
        mac.ends.last?()
        #expect(awake.end == nil && changes == 4)
        awake.extend(by: 3600)
        _ = awake.turnOff()
        #expect(!awake.isOn && changes == 4, "off, there is nothing to give more time or to end")

        _ = awake.start(until: .process(build))
        awake.extend(by: 3600)
        #expect(awake.end == .process(build), "a process has no time to move")
    }

    @Test func theDisplayMaySleepAndAChangeReachesTheHoldItHas() {
        let mac = FakeMac()
        let awake = keepAwake(on: mac)
        awake.letsDisplaySleep = true
        #expect(mac.holds == 0, "off, it holds nothing")
        mac.refuses = true
        _ = awake.flip()
        #expect(!awake.isOn && !awake.displayMaySleep, "refused, there is no hold to say it of")
        mac.refuses = false
        _ = awake.flip()
        #expect(mac.holds == 1 && mac.displayHolds == 0)
        awake.letsDisplaySleep = false
        #expect(mac.holds == 1 && mac.displayHolds == 1)
        let refused = "Couldn't change whether the display can sleep"
        var said: [String] = []
        awake.showHUD = { said.append($0) }
        mac.refuses = true
        awake.letsDisplaySleep = true
        #expect(awake.isOn && mac.holds == 1, "refused, the hold it had stays")
        #expect(said == [refused])
        #expect(awake.start(until: .after(60)) == refused && said.count == 1, "the caller shows that one")
        awake.extend(by: 60)
        #expect(said == [refused, refused])
        #expect(!awake.displayMaySleep, "and it says what that hold does")
        mac.refuses = false
        _ = awake.start(until: .after(60))
        #expect(awake.displayMaySleep && mac.holds == 1 && mac.displayHolds == 0, "asked again with the next end")
        _ = awake.turnOff()
        #expect(mac.holds == 0 && mac.displayHolds == 0)
    }

    @Test func moreTimeKeepsALengthOfTimeOneWhateverTheClockIsSetTo() {
        let mac = FakeMac()
        let awake = keepAwake(on: mac)
        _ = awake.start(until: .after(7200))
        mac.passed = 600
        mac.clockSet = 10800
        #expect(awake.end == .at(hours(5)), "the clock was set three hours ahead, and so is the end it shows")
        mac.clockSet = -3600
        awake.extend(by: 1800)
        #expect(mac.waited == [7200, 8400], "an hour and fifty minutes are left, and thirty more")
        #expect(awake.end == .at(now.addingTimeInterval(600 - 3600 + 8400)))

        _ = awake.start(until: .at(hours(2)))
        awake.extend(by: 1800)
        #expect(awake.end == .at(hours(2.5)), "a time of the clock stays one too")
    }

    @Test func aTimeOfTheClockIsWaitedForUnlessCalledOff() async {
        let stop = KeepAwake.wait(until: Date(timeIntervalSinceNow: 0.01)) { Issue.record("It was called off") }
        stop()
        var last: (() -> Void)?
        await withCheckedContinuation { came in
            last = KeepAwake.wait(until: Date(timeIntervalSinceNow: 0.05)) { came.resume() }
        }
        last?()
    }

    private func awakeRow(_ item: RootItem) -> AwakeRow? {
        guard case let .awake(row) = item else { return nil }
        return row
    }

    @Test func onAndOffAreTypedAndCaffeinateMeansAwake() throws {
        let scopes = RootSearch.standardScopes { [] }
        let rows: (String, AwakeEnd?) -> [AwakeRow]? = { query, end in
            var context = SearchContext(query: query)
            context.awakeEnd = end
            return RootSearch.scope(in: context, scopes: scopes).map { $0.scope.results(for: $0.text, context: context).compactMap(awakeRow) }
        }
        for word in ["awake", "caffeinate"] {
            #expect(rows("\(word) 2h", nil) == [.start(.after(7200))])
            #expect(rows("\(word) on", nil) == [.start(.never)])
            #expect(rows("\(word) off", .never) == [.stop(.never)])
            #expect(rows("\(word) off", nil) == nil, "it is off already")
            #expect(rows(word, .never) == nil, "the word alone still finds commands and apps by that name")
        }
    }

    @Test func switchedOffItsWordsOnlyEndWhatIsOn() {
        let scopes = RootSearch.standardScopes { [] }
        var context = SearchContext(query: "awake")
        #expect(KeywordHint.offered(in: context).contains { $0.keyword == "caffeinate" })
        context.disabledBuiltIns = Set([RootItem.system(.toggleKeepAwake).builtInKey].compactMap(\.self))
        #expect(!KeywordHint.offered(in: context).contains { ["awake", "caffeinate"].contains($0.keyword) })
        for (query, isKnown) in [("awake on", false), ("caffeinate 2h", false), ("awake off", true)] {
            var typed = SearchContext(query: query)
            typed.disabledBuiltIns = context.disabledBuiltIns
            typed.awakeEnd = .never
            #expect((RootSearch.scope(in: typed, scopes: scopes) != nil) == isKnown, "\(query)")
        }
    }

    @Test func theRowsOnScreenFollowIt() {
        let settings = AppSettings(defaults: MemoryDefaults())
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []), scopes: RootSearch.standardScopes { [] }, sources: [])
        let mac = FakeMac()
        model.features.system.awake.environment = mac.environment(now: now)
        _ = model.features.system.awake.start(until: .after(60))
        model.query = "awake off"
        #expect(model.results.compactMap { awakeRow($0.item) } == [.stop(.at(now.addingTimeInterval(60)))])
        _ = model.features.system.awake.start(until: .never)
        #expect(model.results.compactMap { awakeRow($0.item) } == [.stop(.never)])
        _ = model.features.system.awake.turnOff()
        #expect(!model.results.contains { awakeRow($0.item) != nil })
    }

    @Test(arguments: [("awa", true), ("Caffeinate", true), ("keep aw", true), ("toggle keep", true), ("aw", false), ("awakening", false), ("safari", false)])
    func whileItIsOnItsNameLeadsWithTheRowThatEndsIt(query: String, leads: Bool) {
        var context = SearchContext(query: query)
        #expect(AwakeStatusProvider().contribution(for: context).pinned.isEmpty, "off, there is nothing to end")
        context.awakeEnd = .never
        #expect(AwakeStatusProvider().contribution(for: context).pinned.compactMap { awakeRow($0.item) } == (leads ? [.stop(.never)] : []))
    }

    @Test func theRowThatEndsItSaysHowLongIsLeft() {
        #expect(AwakeEnd.at(hours(1.5)).left(now: now, locale: Self.english) == "1:30:00 left")
        #expect(AwakeEnd.after(90).left(now: now, locale: Self.english) == "1:30 left")
        #expect(AwakeEnd.process(build).left(now: now) == "Until xcodebuild ends")
        let row = RootItem.awake(.stop(.never))
        #expect(row.id == "awake-stop")
        #expect(row.title == "Stop Keeping Awake")
        #expect(row.rowLabel == "No end set")
        #expect(RootItem.awake(.start(.never)).title == "Keep Awake")
    }

    // MARK: The cup in the menu bar

    private final class FakeItem: MenuBarStatusItem {
        let button = FakeStatusButton()
        var menu: NSMenu?
        var statusButton: (any MenuBarStatusButton)? {
            button
        }
    }

    /// The menu as it opens, a separator as a dash.
    private func opened(_ item: FakeItem?) -> [NSMenuItem] {
        guard let menu = item?.menu else { return [] }
        menu.delegate?.menuNeedsUpdate?(menu)
        return menu.items
    }

    private func choose(_ title: String, in item: FakeItem?) throws {
        let choice = try #require(opened(item).first { $0.title == title })
        let target = try #require(choice.target as? NSObject)
        target.perform(choice.action, with: choice)
    }

    @Test func theCupIsThereWhileItIsOnAndItsMenuEndsIt() throws {
        let scratch = try #require(UserDefaults(suiteName: "KeepAwakeTests-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: scratch, savesAfterEdits: false)
        let awake = keepAwake(on: FakeMac())
        var shown: [FakeItem] = []
        let host = MenuBarHost(
            addItem: {
                shown.append(FakeItem())
                return shown[shown.count - 1]
            },
            removeItem: { gone in shown.removeAll { $0 === gone } }
        )
        let cup = AwakeMenuBarItem(awake: awake, settings: settings, host: host)
        #expect(shown.isEmpty)

        _ = awake.flip()
        #expect(shown.count == 1 && shown[0].button.image != nil)
        #expect(opened(shown.first).map(\.title) == ["Keeping your Mac awake", "", "Let the Display Sleep", "", "Stop Keeping Awake"])

        _ = awake.start(until: .after(7200))
        #expect(shown.count == 1, "another end keeps the cup it has")
        #expect(opened(shown.first).map(\.title).contains("\(TimeLength.clock(7200)) left"))
        try choose("Add \(TimeLength.text(1800))", in: shown.first)
        #expect(awake.end == .at(hours(2.5)))

        try choose("Let the Display Sleep", in: shown.first)
        #expect(settings.awakeLetsDisplaySleep)
        #expect(opened(shown.first).first { $0.title == "Let the Display Sleep" }?.state == .on)

        try choose("Stop Keeping Awake", in: shown.first)
        #expect(!awake.isOn && shown.isEmpty)
        withExtendedLifetime(cup) {
            // Held to here, as the app does.
        }
    }
}
