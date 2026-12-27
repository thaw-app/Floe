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
    case after(TimeInterval)
    case at(Date)
    case process(RunningProcess)

    static let keyword = "awake"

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
        case .after, .at: "awake"
        case let .process(process): "awake:\(process.pid)"
        }
    }

    func title(now: Date = Date(), locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        switch self {
        case let .after(seconds): String(localized: "Keep Awake for \(TimeLength.text(seconds, locale: locale))", bundle: .floe, comment: "The title of a row that stops the Mac from sleeping. The placeholder is how long, such as 2 hr.")
        case let .at(date): String(localized: "Keep Awake until \(Self.clock(date, now: now, locale: locale, timeZone: timeZone))", bundle: .floe, comment: "The title of a row that stops the Mac from sleeping. The placeholder is a time, such as 6:30 PM.")
        case let .process(process): String(localized: "Keep Awake until \(process.name) ends", bundle: .floe, comment: "The title of a row that stops the Mac from sleeping. The placeholder is a running program's name.")
        }
    }

    /// What the HUD says once the Mac is kept awake.
    func line(now: Date = Date(), locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let date: Date
        switch self {
        case let .process(process): return String(localized: "Keeping your Mac awake until \(process.name) ends", bundle: .floe, comment: "The placeholder is a running program's name.")
        case let .after(seconds): date = now.addingTimeInterval(seconds)
        case let .at(moment): date = moment
        }
        return String(localized: "Keeping your Mac awake until \(Self.clock(date, now: now, locale: locale, timeZone: timeZone))", bundle: .floe, comment: "The placeholder is a time, such as 6:30 PM.")
    }

    /// The time of day, with the weekday when it is not today's.
    private static func clock(_ date: Date, now: Date, locale: Locale, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let time = Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute()
        return date.formatted(calendar.isDate(date, inSameDayAs: now) ? time : time.weekday(.abbreviated))
    }
}

/// What Keep Awake reaches the Mac through. Tests replace all of it, so none keeps the Mac they run on awake.
struct KeepAwakeEnvironment {
    var now: () -> Date = { Date() }
    /// Holds the display awake, and answers with what lets it go. Nil when the system refused.
    var hold: () -> (() -> Void)? = { KeepAwake.holdDisplay() }
    /// Calls back after that many seconds. What it answers calls the wait off.
    var wait: (TimeInterval, @escaping () -> Void) -> () -> Void = { TimerAlerts.wait($0, then: $1) }
    /// Calls back when the process ends. What it answers calls the wait off; nil when the process is gone.
    var whenEnded: (RunningProcess, @escaping @MainActor () -> Void) -> (() -> Void)? = { Processes.whenEnded($0, then: $1) }
}

/// Keeps the Mac awake until it is flipped back, the end it was given comes, or Floe quits: the system drops the
/// assertion with the process.
final class KeepAwake {
    var environment = KeepAwakeEnvironment()
    private var letGo: (() -> Void)?
    private var stopWaiting: (() -> Void)?

    var isOn: Bool {
        letGo != nil
    }

    /// Turns it on without an end, or off along with the end it had. Answers with the line for the HUD.
    func flip() -> String {
        if isOn {
            stop()
            return String(localized: "Your Mac can sleep again", bundle: .floe)
        }
        return hold() ? String(localized: "Keeping your Mac awake", bundle: .floe) : Self.refusal
    }

    /// Keeps the Mac awake until then, in place of any end it had. Answers with the line for the HUD.
    func start(until end: AwakeEnd) -> String {
        guard let wait = wait(for: end) else {
            return String(localized: "That process has already ended", bundle: .floe)
        }
        guard hold() else {
            wait()
            return Self.refusal
        }
        stopWaiting?()
        stopWaiting = wait
        return end.line(now: environment.now())
    }

    private func wait(for end: AwakeEnd) -> (() -> Void)? {
        let stop: @MainActor () -> Void = { [weak self] in self?.stop() }
        return switch end {
        case let .after(seconds): environment.wait(seconds, stop)
        case let .at(date): environment.wait(max(0, date.timeIntervalSince(environment.now())), stop)
        case let .process(process): environment.whenEnded(process, stop)
        }
    }

    private func hold() -> Bool {
        if letGo == nil {
            letGo = environment.hold()
        }
        return isOn
    }

    private func stop() {
        stopWaiting?()
        stopWaiting = nil
        letGo?()
        letGo = nil
    }

    private static var refusal: String {
        String(localized: "Couldn't keep your Mac awake", bundle: .floe)
    }

    static func holdDisplay() -> (() -> Void)? {
        var assertion: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Floe: Keep Awake" as CFString,
            &assertion
        )
        guard status == kIOReturnSuccess else { return nil }
        return { IOPMAssertionRelease(assertion) }
    }
}

/// `awake 2h`, `awake until 18:30`, or `awake until` and part of a running process's name.
struct AwakeSearchScope: SearchScope {
    let keyword = AwakeEnd.keyword
    let title = AwakeEnd.action
    let emptyTitle = String(localized: "No running process matches", bundle: .floe)
    var running: () -> [RunningProcess] = { Processes.running() }
    var now: () -> Date = { Date() }

    /// Text that names no end stays an ordinary search, which finds Toggle Keep Awake.
    func text(in context: SearchContext) -> String? {
        guard let text = context.text(after: keyword), AwakeEnd.time(in: text) != nil || AwakeEnd.processName(in: text) != nil else { return nil }
        return text
    }

    func results(for text: String, context _: SearchContext) -> [RootItem] {
        if let end = AwakeEnd.time(in: text, now: now()) {
            return [.awake(end)]
        }
        guard let name = AwakeEnd.processName(in: text) else { return [] }
        return Processes.matching(name, in: running()).map { .awake(.process($0)) }
    }
}
