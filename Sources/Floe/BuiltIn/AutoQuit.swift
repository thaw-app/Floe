//
//  AutoQuit.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// How long a chosen app stays open once it is no longer in front, in minutes.
nonisolated enum AutoQuitDelay: Int, Codable, CaseIterable, Sendable {
    case one = 1, three = 3, five = 5, ten = 10, fifteen = 15

    static let initial = AutoQuitDelay.three

    var duration: Duration {
        .seconds(rawValue * 60)
    }

    var title: String {
        duration.formatted(.units(allowed: [.minutes], width: .wide))
    }
}

/// The apps that quit by themselves, by bundle identifier.
nonisolated enum AutoQuit {
    static let finder = "com.apple.finder"

    static var title: String {
        String(localized: "Auto Quit", bundle: .floe, comment: "A setting: the apps that quit by themselves after a time in the background.")
    }

    /// Finder is kept running by macOS, and Floe is what does the quitting.
    static func mayQuit(_ identifier: String, floe: String? = Bundle.main.bundleIdentifier) -> Bool {
        !identifier.isEmpty && identifier != finder && identifier != floe
    }

    /// The apps with one more. An app already there keeps its time, and one that must stay open adds nothing.
    static func adding(_ identifier: String?, to apps: [String: AutoQuitDelay]) -> [String: AutoQuitDelay] {
        guard let identifier, mayQuit(identifier), apps[identifier] == nil else { return apps }
        return apps.merging([identifier: .initial]) { kept, _ in kept }
    }
}

/// An app that is open now.
nonisolated struct OpenApp: Equatable, Sendable {
    let processID: pid_t
    let identifier: String
}

/// Since when each chosen app has been in the background, and so when it is due to quit.
nonisolated struct AutoQuitSchedule {
    typealias Instant = SuspendingClock.Instant

    private struct Wait {
        let app: OpenApp
        let delay: AutoQuitDelay
        var since: Instant
        /// It was asked to quit and is still open, so it is left alone until it has been in front again.
        var wasAsked = false

        var deadline: Instant? {
            wasAsked ? nil : since.advanced(by: delay.duration)
        }
    }

    /// In front while the screen is locked. The app under it counts as in front still, so it is there after unlocking.
    static let loginWindow = "com.apple.loginwindow"

    private var waits: [pid_t: Wait] = [:]
    private var front: pid_t?

    /// Takes in what is open and in front now. An app that came to the front, quit or is no longer chosen is forgotten,
    /// and one whose time was changed starts over.
    mutating func update(chosen: [String: AutoQuitDelay], open: [OpenApp], front frontApp: OpenApp?, now: Instant) {
        if frontApp?.identifier != Self.loginWindow {
            front = frontApp?.processID
        }
        var current: [pid_t: Wait] = [:]
        for app in open where app.processID != front && AutoQuit.mayQuit(app.identifier) {
            guard let delay = chosen[app.identifier] else { continue }
            if let wait = waits[app.processID], wait.app == app, wait.delay == delay {
                current[app.processID] = wait
            } else {
                current[app.processID] = Wait(app: app, delay: delay, since: now)
            }
        }
        waits = current
    }

    var nextDeadline: Instant? {
        waits.values.compactMap(\.deadline).min()
    }

    /// The apps to ask now. Each is asked once, and one that is needed starts its time over.
    mutating func takeDue(now: Instant, media: MediaInUse) -> [OpenApp] {
        var due: [OpenApp] = []
        for (processID, wait) in waits {
            guard let deadline = wait.deadline, deadline <= now else { continue }
            if media.needs(wait.app.identifier) {
                waits[processID]?.since = now
            } else {
                waits[processID]?.wasAsked = true
                due.append(wait.app)
            }
        }
        return due
    }
}

/// What a process does with sound. Nil is what could not be read of it.
nonisolated struct AudioUse: Equatable, Sendable {
    let identifier: String?
    var records: Bool? = false
    var plays: Bool? = false

    /// Something it may be doing could not be read. Its name is missed only while it plays: a recording holds every
    /// app whoever makes it, and a silent process holds none.
    var isUnknown: Bool {
        records == nil || plays == nil || (plays == true && identifier == nil)
    }
}

/// The recording and playback that apps are kept open for.
nonisolated struct MediaInUse: Equatable, Sendable {
    /// Siri's listening is no recording.
    private static let siri = "com.apple.CoreSpeech"
    /// Safari's sound comes from a process of WebKit's.
    private static let webKit = "com.apple.WebKit.GPU"
    private static let safari = "com.apple.Safari"

    let isRecording: Bool
    let players: Set<String>
    /// What is in use could not be read whole, so any app may be needed.
    let isUnknown: Bool

    /// Nil is what could not be read, which is not the same as nothing in use.
    init(audio: [AudioUse]? = [], usesCamera: Bool? = false) {
        let isUnread = audio == nil || usesCamera == nil
        let audio = audio ?? []
        isUnknown = isUnread || audio.contains(where: \.isUnknown)
        isRecording = usesCamera == true || audio.contains { $0.records == true && $0.identifier != Self.siri }
        players = Set(audio.filter { $0.plays == true }.compactMap(\.identifier).map { $0 == Self.webKit ? Self.safari : $0 })
    }

    /// While something records, every app is needed, and so it is while nothing is known: an app is not quit on a
    /// guess. A player may play from a helper, named after the app.
    func needs(_ identifier: String) -> Bool {
        isUnknown || isRecording || players.contains { $0 == identifier || $0.hasPrefix(identifier + ".") }
    }
}

/// Quits the apps chosen in Settings once they have been in the background for their time. With none chosen it
/// follows nothing.
final class AutoQuitController {
    struct System {
        var now: () -> SuspendingClock.Instant
        /// The open apps with a Dock icon among these identifiers.
        var open: ([String]) -> [OpenApp]
        var front: () -> OpenApp?
        var media: @concurrent () async -> MediaInUse
        /// Asks the app to quit. It may ask about unsaved changes and stay open.
        var quit: (OpenApp) -> Void
        /// Calls back after an app opens, quits or comes to the front. Nil ends it.
        var watchApps: ((@MainActor () -> Void)?) -> Void
        /// Calls back once at that moment, in place of the one asked for before. Nil cancels it.
        var wake: (SuspendingClock.Instant?, @escaping () async -> Void) -> Void
    }

    private let system: System
    private var schedule = AutoQuitSchedule()
    private var chosen: [String: AutoQuitDelay] = [:]

    init(system: System) {
        self.system = system
    }

    func use(_ apps: [String: AutoQuitDelay]) {
        let wasIdle = chosen.isEmpty
        chosen = apps
        if apps.isEmpty {
            system.watchApps(nil)
        } else if wasIdle {
            system.watchApps { [weak self] in self?.follow() }
        }
        follow()
    }

    private func follow() {
        update()
        setAlarm()
    }

    private func update() {
        schedule.update(chosen: chosen, open: chosen.isEmpty ? [] : system.open(Array(chosen.keys)), front: system.front(), now: system.now())
    }

    private func setAlarm() {
        system.wake(schedule.nextDeadline) { [weak self] in await self?.quitDue() }
    }

    private func quitDue() async {
        let media = await system.media()
        // An alarm set meanwhile rings by itself, with what plays then.
        guard !Task.isCancelled else { return }
        // Read again: another app may have come to the front meanwhile.
        update()
        for app in schedule.takeDue(now: system.now(), media: media) {
            system.quit(app)
        }
        setAlarm()
    }
}

extension AutoQuit {
    /// Switches Auto Quit for an app from its row.
    @MainActor
    static func actions(for app: AppEntry, settings: AppSettings, host: ActionHost) -> [ItemAction?] {
        guard let identifier = Bundle(url: app.url)?.bundleIdentifier, mayQuit(identifier) else { return [] }
        let isOn = settings.autoQuitApps[identifier] != nil
        let title = isOn
            ? String(localized: "Disable Auto Quit", bundle: .floe, comment: "An action on an app: it no longer quits by itself after a time in the background.")
            : String(localized: "Enable Auto Quit", bundle: .floe, comment: "An action on an app: it quits by itself after a time in the background.")
        let toggle = ItemAction(title: title, symbol: "timer") {
            settings.autoQuitApps = isOn ? settings.autoQuitApps.filter { $0.key != identifier } : adding(identifier, to: settings.autoQuitApps)
            // Read now: the app may have been chosen in Settings since the row was made, and it keeps the time it got there.
            let delay = settings.autoQuitApps[identifier]
            host.showHUD(
                delay.map { String(localized: "\(app.name) quits after \($0.title) in the background", bundle: .floe, comment: "The first placeholder is an app's name, the second a length of time such as 3 minutes.") }
                    ?? String(localized: "\(app.name) no longer quits by itself", bundle: .floe, comment: "The placeholder is an app's name.")
            )
        }
        return [nil, toggle]
    }
}

extension SearchIndex {
    static let autoQuitEntry = SearchEntry.on(
        .applications,
        "autoQuitApps",
        AutoQuit.title,
        description: String(localized: "Quits the apps you choose after a time in the background.", bundle: .floe),
        section: AutoQuit.title,
        keywords: String(
            localized: "auto quit, quit, close, inactive, idle, unused, background, timeout, memory",
            bundle: .floe,
            comment: "Words that find the Auto Quit setting in the settings search, separated by commas."
        ).searchTerms
    )
}
