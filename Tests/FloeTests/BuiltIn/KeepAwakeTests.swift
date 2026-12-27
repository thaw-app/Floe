//
//  KeepAwakeTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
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

        let row = RootItem.awake(.process(build))
        #expect(row.id == "awake:400")
        #expect(row.rowLabel == Processes.label(for: build))
        #expect(row.isScopeResult)
        #expect(row.settingsKey == nil)
        #expect(!LauncherModel.keepsItsPlace(row))
        #expect(RootItem.awake(.after(60)).id == "awake")
        #expect(RootItem.awake(.after(60)).rowLabel == "System")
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
        var refuses = false
        var isGone = false
        var waited: [TimeInterval] = []
        var ends: [() -> Void] = []
        var calledOff = 0

        func environment(now: Date) -> KeepAwakeEnvironment {
            KeepAwakeEnvironment(
                now: { now },
                hold: {
                    guard !self.refuses else { return nil }
                    self.holds += 1
                    return { self.holds -= 1 }
                },
                wait: { seconds, end in
                    self.waited.append(seconds)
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
}
