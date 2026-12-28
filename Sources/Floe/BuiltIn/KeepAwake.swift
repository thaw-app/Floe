//
//  KeepAwake.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import IOKit.pwr_mgt

/// When Keep Awake turns itself off, as typed after `awake`.
nonisolated enum AwakeEnd: Hashable, Sendable {
    /// Until it is turned off.
    case never
    case after(TimeInterval)
    case at(Date)
    case process(RunningProcess)

    static let keyword = "awake"
    /// The tool that does the same in a terminal, for those who know it by that name.
    static let toolKeyword = "caffeinate"

    /// What Return does on the row, and the section its rows stand under.
    static var action: String {
        String(localized: "Keep Awake", bundle: .floe, comment: "A verb on a button, and a section title: stop the Mac from sleeping for a while.")
    }

    /// `2h` ends after two hours and `until 18:30` at that time, tomorrow when today's has passed. Nil for anything else.
    static func time(in text: String, now: Date = Date(), here: TimeZone = .current) -> AwakeEnd? {
        guard let typed = typedAfterUntil(text) else {
            guard let length = TimeLength.leading(text), length.rest.isEmpty, length.seconds > 0, length.seconds <= TimerDraft.longest else { return nil }
            return .after(length.seconds)
        }
        guard let today = WorldTime.moment(typed, now: now, here: here) else { return nil }
        guard today <= now else { return .at(today) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = here
        return calendar.date(byAdding: .day, value: 1, to: now).flatMap { WorldTime.moment(typed, now: $0, here: here) }.map(AwakeEnd.at)
    }

    /// The name in `until xcodebuild`. A number is a time still being typed, not a name.
    static func processName(in text: String) -> String? {
        typedAfterUntil(text).flatMap { $0.contains(where: \.isLetter) ? $0 : nil }
    }

    private static func typedAfterUntil(_ text: String) -> String? {
        let words = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard words.count == 2, words[0].lowercased() == "until" else { return nil }
        return words[1].trimmingCharacters(in: .whitespaces)
    }

    var id: String {
        switch self {
        case .never, .after, .at: "awake"
        case let .process(process): "awake:\(process.pid)"
        }
    }

    func title(now: Date = Date(), locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        switch self {
        case .never: Self.action
        case let .after(seconds): String(localized: "Keep Awake for \(TimeLength.text(seconds, locale: locale))", bundle: .floe, comment: "The title of a row that stops the Mac from sleeping. The placeholder is how long, such as 2 hr.")
        case let .at(date): String(localized: "Keep Awake until \(Self.clock(date, now: now, locale: locale, timeZone: timeZone))", bundle: .floe, comment: "The title of a row that stops the Mac from sleeping. The placeholder is a time, such as 6:30 PM.")
        case let .process(process): String(localized: "Keep Awake until \(process.name) ends", bundle: .floe, comment: "The title of a row that stops the Mac from sleeping. The placeholder is a running program's name.")
        }
    }

    /// What the HUD says once the Mac is kept awake.
    func line(now: Date = Date(), locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let date: Date
        switch self {
        case .never: return String(localized: "Keeping your Mac awake", bundle: .floe)
        case let .process(process): return String(localized: "Keeping your Mac awake until \(process.name) ends", bundle: .floe, comment: "The placeholder is a running program's name.")
        case let .after(seconds): date = now.addingTimeInterval(seconds)
        case let .at(moment): date = moment
        }
        return String(localized: "Keeping your Mac awake until \(Self.clock(date, now: now, locale: locale, timeZone: timeZone))", bundle: .floe, comment: "The placeholder is a time, such as 6:30 PM.")
    }

    /// Beside the row that turns it off: the time left, the program it waits for, or that there is no end.
    func left(now: Date = Date(), locale: Locale = .current) -> String {
        switch self {
        case .never: return String(localized: "No end set", bundle: .floe, comment: "Beside Stop Keeping Awake, when the Mac is kept awake until the user turns it off.")
        case let .process(process): return String(localized: "Until \(process.name) ends", bundle: .floe, comment: "Beside Stop Keeping Awake. The placeholder is a running program's name.")
        case let .after(seconds): return Self.left(seconds, locale: locale)
        case let .at(date): return Self.left(date.timeIntervalSince(now), locale: locale)
        }
    }

    private static func left(_ seconds: TimeInterval, locale: Locale) -> String {
        let clock = TimeLength.clock(seconds, locale: locale)
        return String(localized: "\(clock) left", bundle: .floe, comment: "Beside a running timer. The placeholder is the time left on its clock, such as 4:12.")
    }

    /// The time of day, with the weekday when it is not today's.
    private static func clock(_ date: Date, now: Date, locale: Locale, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let time = Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute()
        return date.formatted(calendar.isDate(date, inSameDayAs: now) ? time : time.weekday(.abbreviated))
    }
}

/// A row about Keep Awake: the one that turns it on, or the one that turns it off while it is on.
nonisolated enum AwakeRow: Hashable, Sendable {
    case start(AwakeEnd)
    case stop(AwakeEnd)

    static var stopTitle: String {
        String(localized: "Stop Keeping Awake", bundle: .floe, comment: "A row and a menu item: let the Mac sleep again.")
    }

    var id: String {
        switch self {
        case let .start(end): end.id
        case .stop: "awake-stop"
        }
    }

    var title: String {
        switch self {
        case let .start(end): end.title()
        case .stop: Self.stopTitle
        }
    }

    /// Nil when there is nothing to say beside the title.
    var label: String? {
        switch self {
        case let .start(.process(process)): Processes.label(for: process)
        case .start: nil
        case let .stop(end): end.left()
        }
    }
}

/// What Keep Awake reaches the Mac through. Tests replace all of it, so none keeps the Mac they run on awake.
struct KeepAwakeEnvironment {
    var now: () -> Date = { Date() }
    /// The time that passes whatever the clock is set to, also while the Mac sleeps.
    var elapsed: () -> ContinuousClock.Instant = { .now }
    /// Holds the Mac awake, and its display too if asked, and answers with what lets it go. Nil when the system refused.
    var hold: (_ keepsDisplayOn: Bool) -> (() -> Void)? = { KeepAwake.hold(keepsDisplayOn: $0) }
    /// Calls back after that many seconds. What it answers calls the wait off.
    var wait: (TimeInterval, @escaping () -> Void) -> () -> Void = { TimerAlerts.wait($0, then: $1) }
    /// Calls back at that time by the Mac's clock, also when the clock is set again meanwhile.
    var waitUntil: (Date, @escaping @MainActor () -> Void) -> () -> Void = { KeepAwake.wait(until: $0, then: $1) }
    /// Calls back when the process ends. What it answers calls the wait off; nil when the process is gone.
    var whenEnded: (RunningProcess, @escaping @MainActor () -> Void) -> (() -> Void)? = { Processes.whenEnded($0, then: $1) }
}

/// Keeps the Mac awake until it is flipped back, the end it was given comes, or Floe quits: the system drops the
/// assertion with the process.
final class KeepAwake {
    var environment = KeepAwakeEnvironment()
    /// Told after it is turned on or off, or given another end.
    private var observers: [() -> Void] = []
    /// Shows a line when the system refuses a change that has no HUD of its own.
    var showHUD: (String) -> Void = { _ in
        // Set as the app starts.
    }

    /// Whether the display may go dark while the Mac is kept awake. A change reaches the hold it has.
    var letsDisplaySleep = false {
        didSet {
            if !applyDisplayChoice() {
                showHUD(Self.displayRefused)
            }
        }
    }

    /// What the hold in place allows: still the choice before when the system refused the change.
    private(set) var displayMaySleep = false

    private static var displayRefused: String {
        String(localized: "Couldn't change whether the display can sleep", bundle: .floe)
    }

    /// When it turns itself off, with a length of time as the moment it ends. Nil while it is off.
    var end: AwakeEnd? {
        guard let left else { return fixedEnd }
        // Whole seconds, so the same end reads the same each time.
        let date = environment.now().addingTimeInterval(left).timeIntervalSinceReferenceDate.rounded()
        return .at(Date(timeIntervalSinceReferenceDate: date))
    }

    /// An end that is not a length of time.
    private var fixedEnd: AwakeEnd?
    /// When a length of time is over, in the time that passes. Nil for any other end.
    private var elapsedEnd: ContinuousClock.Instant?
    /// The seconds left of a length of time.
    private var left: TimeInterval? {
        elapsedEnd.map { environment.elapsed().duration(to: $0) / .seconds(1) }
    }

    private var letGo: (() -> Void)?
    private var stopWaiting: (() -> Void)?

    var isOn: Bool {
        letGo != nil
    }

    func observe(_ change: @escaping () -> Void) {
        observers.append(change)
    }

    /// Turns it on without an end, or off along with the end it had. Answers with the line for the HUD.
    func flip() -> String {
        isOn ? turnOff() : start(until: .never)
    }

    /// Lets the Mac sleep, whether or not it was kept awake. Answers with the line for the HUD.
    func turnOff() -> String {
        stop()
        return String(localized: "Your Mac can sleep again", bundle: .floe)
    }

    /// Keeps the Mac awake until then, in place of any end it had. Answers with the line for the HUD.
    func start(until end: AwakeEnd) -> String {
        guard let wait = wait(for: end) else {
            return String(localized: "That process has already ended", bundle: .floe)
        }
        guard hold() else {
            wait()
            return String(localized: "Couldn't keep your Mac awake", bundle: .floe)
        }
        stopWaiting?()
        stopWaiting = wait
        let now = environment.now()
        if case let .after(seconds) = end {
            fixedEnd = nil
            elapsedEnd = environment.elapsed() + .seconds(seconds)
        } else {
            fixedEnd = end
            elapsedEnd = nil
        }
        tellObservers()
        return displayMaySleep == letsDisplaySleep ? end.line(now: now) : Self.displayRefused
    }

    /// Moves the time it ends at further away. Without such a time there is nothing to move.
    func extend(by seconds: TimeInterval) {
        guard case let .at(date) = end else { return }
        // A length of time stays one, so setting the clock does not change how long it lasts.
        let line = start(until: left.map { .after($0 + seconds) } ?? .at(date.addingTimeInterval(seconds)))
        if displayMaySleep != letsDisplaySleep {
            showHUD(line)
        }
    }

    private func wait(for end: AwakeEnd) -> (() -> Void)? {
        let stop: @MainActor () -> Void = { [weak self] in self?.stop() }
        return switch end {
        case .never: Self.waitForNothing
        case let .after(seconds): environment.wait(seconds, stop)
        case let .at(date): environment.waitUntil(date, stop)
        case let .process(process): environment.whenEnded(process, stop)
        }
    }

    private static func waitForNothing() {
        // There is no wait to call off.
    }

    private func hold() -> Bool {
        if letGo == nil {
            guard let new = environment.hold(!letsDisplaySleep) else { return false }
            letGo = new
            displayMaySleep = letsDisplaySleep
        } else {
            _ = applyDisplayChoice()
        }
        return isOn
    }

    /// False when the system refused, and the hold it had stays.
    private func applyDisplayChoice() -> Bool {
        guard displayMaySleep != letsDisplaySleep, let old = letGo else { return true }
        guard let new = environment.hold(!letsDisplaySleep) else { return false }
        letGo = new
        displayMaySleep = letsDisplaySleep
        old()
        return true
    }

    private func tellObservers() {
        for change in observers {
            change()
        }
    }

    private func stop() {
        guard isOn else { return }
        stopWaiting?()
        stopWaiting = nil
        letGo?()
        letGo = nil
        fixedEnd = nil
        elapsedEnd = nil
        tellObservers()
    }

    /// Calls back once the Mac's clock shows that time, and answers with what calls the wait off.
    static func wait(until date: Date, then: @escaping @MainActor () -> Void) -> () -> Void {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + max(0, date.timeIntervalSinceNow))
        // Safe: the timer calls back on the main queue, which is the main actor's.
        timer.setEventHandler { MainActor.assumeIsolated(then) }
        timer.resume()
        return { timer.cancel() }
    }

    /// Keeping the display on keeps the Mac awake too.
    static func hold(keepsDisplayOn: Bool) -> (() -> Void)? {
        var assertion: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            (keepsDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep) as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Floe: Keep Awake" as CFString,
            &assertion
        )
        guard status == kIOReturnSuccess else { return nil }
        return { IOPMAssertionRelease(assertion) }
    }
}

/// `awake 2h`, `awake until 18:30`, `awake until` and part of a running process's name, `awake on`, and `awake off`
/// while it is on. `caffeinate` in place of `awake` does the same.
struct AwakeSearchScope: SearchScope {
    var keyword = AwakeEnd.keyword
    let title = AwakeEnd.action
    let emptyTitle = String(localized: "No running process matches", bundle: .floe)
    var running: () -> [RunningProcess] = { Processes.running() }
    var now: () -> Date = { Date() }

    /// Any other text stays an ordinary search, which finds Toggle Keep Awake.
    func text(in context: SearchContext) -> String? {
        guard let text = context.text(after: keyword) else { return nil }
        // With the command switched off, what it already started can still be ended.
        guard text.lowercased() == "off" || !context.isOff(.system(.toggleKeepAwake)) else { return nil }
        let isKnown = switch text.lowercased() {
        case "on": true
        case "off": context.awakeEnd != nil
        default: AwakeEnd.time(in: text) != nil || AwakeEnd.processName(in: text) != nil
        }
        return isKnown ? text : nil
    }

    func results(for text: String, context: SearchContext) -> [RootItem] {
        switch text.lowercased() {
        case "on": return [.awake(.start(.never))]
        case "off": return context.awakeEnd.map { [.awake(.stop($0))] } ?? []
        default: break
        }
        if let end = AwakeEnd.time(in: text, now: now()) {
            return [.awake(.start(end))]
        }
        guard let name = AwakeEnd.processName(in: text) else { return [] }
        return Processes.matching(name, in: running()).map { .awake(.start(.process($0))) }
    }
}

/// While the Mac is kept awake, the start of `awake`, `caffeinate` or the command's name leads the results with the
/// row that says how long is left and turns it off.
struct AwakeStatusProvider: SearchProvider {
    /// Fewer letters than this begin too many other things.
    private static let shortest = 3

    func contribution(for context: SearchContext) -> SearchContribution {
        let typed = context.trimmed.lowercased()
        guard let end = context.awakeEnd, typed.count >= Self.shortest else { return SearchContribution() }
        let names = [AwakeEnd.keyword, AwakeEnd.toolKeyword, AwakeEnd.action, SystemCommand.toggleKeepAwake.title, AwakeRow.stopTitle]
        guard names.contains(where: { $0.lowercased().hasPrefix(typed) }) else { return SearchContribution() }
        return SearchContribution(pinned: [RootResult(item: .awake(.stop(end)), section: nil)])
    }
}
