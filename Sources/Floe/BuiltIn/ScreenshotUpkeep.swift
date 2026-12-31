//
//  ScreenshotUpkeep.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// How long a screenshot stays before Floe moves it to the Trash. Forever until the user chooses a time.
nonisolated enum ScreenshotRetention: Int, Codable, CaseIterable, Sendable {
    case forever = 0
    case week = 7
    case month = 30
    case quarter = 90

    /// Nil for forever.
    var days: Int? {
        self == .forever ? nil : rawValue
    }

    var title: String {
        switch self {
        case .forever: String(localized: "Never", bundle: .floe, comment: "A choice for when old screenshots are moved to the Trash.")
        case .week, .month, .quarter:
            String(localized: "After \(rawValue) days", bundle: .floe, comment: "A choice for when old screenshots are moved to the Trash. The placeholder is 7, 30 or 90.")
        }
    }

    /// What Settings says under the choice, and its search beside it.
    static var explanation: String {
        String(
            localized: "Once a day, Floe moves screenshots older than this to the Trash: those macOS took in the folder it saves them to, and every picture in the other screenshot folders. One you pin in Search Screenshots stays.",
            bundle: .floe
        )
    }
}

/// The mark on a screenshot the user pinned, which upkeep leaves where it is. It is kept on the file itself, so it
/// stays with a screenshot that is renamed or moved, and no list of pins can go stale.
nonisolated enum ScreenshotPins {
    /// The S after the hash declares the mark as one a syncing service is to carry along with the file.
    static let attribute = "org.thaw.floe.pinned#S"

    static func isPinned(_ url: URL) -> Bool {
        getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// False when the file did not take the change. Unpinning one that has no pin changes nothing and is true.
    static func set(_ pinned: Bool, on url: URL) -> Bool {
        if pinned {
            return setxattr(url.path, attribute, [UInt8(1)], 1, 0, XATTR_NOFOLLOW) == 0
        }
        return removexattr(url.path, attribute, XATTR_NOFOLLOW) == 0 || errno == ENOATTR
    }

    /// Which of the screenshots are pinned, by their ids. Off the main thread: each one is a look at its file.
    @concurrent
    static func pinned(among shots: [Screenshot]) async -> Set<String> {
        Set(shots.lazy.filter { isPinned($0.url) }.map(\.id))
    }
}

/// Moving screenshots past their time to the Trash. It looks only where screenshots are saved: one the user filed
/// in another folder is theirs to keep, and so is one they pinned.
nonisolated enum ScreenshotUpkeep {
    /// What one pass moved to the Trash, by file name, and the days they were older than.
    struct Swept: Equatable, Sendable {
        var names: [String]
        let days: Int
    }

    /// The mark macOS puts on a screenshot it takes, which is also what Spotlight goes by.
    static let captureAttribute = "com.apple.metadata:kMDItemIsScreenCapture"

    static func isCapture(_ url: URL) -> Bool {
        let size = getxattr(url.path, captureAttribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return false }
        var bytes = [UInt8](repeating: 0, count: size)
        let read = getxattr(url.path, captureAttribute, &bytes, size, 0, XATTR_NOFOLLOW)
        guard read > 0 else { return false }
        return (try? PropertyListSerialization.propertyList(from: Data(bytes.prefix(read)), format: nil)) as? Bool == true
    }

    /// The screenshots upkeep looks after: those macOS took among the pictures right inside the folder it saves
    /// them to, where other pictures may lie, and every picture right inside a folder the user added.
    static func candidates(saved: URL, added: [URL]) -> [Screenshot] {
        let taken = ScreenshotLibrary.pictures(in: saved).filter { isCapture($0.url) }
        return Screenshots.merged([taken] + added.map(ScreenshotLibrary.pictures(in:)))
    }

    /// Those neither taken nor changed within the days. One whose dates are unknown stays.
    static func expired(_ shots: [Screenshot], days: Int, now: Date) -> [Screenshot] {
        let cutoff = now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        return shots.filter { shot in
            let last = max(shot.taken, shot.modified)
            return last > .distantPast && last <= cutoff
        }
    }

    /// Moves the screenshots past their time to the Trash, except the pinned ones. A pin is looked for right before
    /// each move, so one set while the pass runs still counts.
    @concurrent
    static func sweep(
        saved: URL,
        added: [URL],
        days: Int,
        now: Date,
        trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) async -> Swept {
        var swept = Swept(names: [], days: days)
        for shot in expired(candidates(saved: saved, added: added), days: days, now: now) where !ScreenshotPins.isPinned(shot.url) {
            if Task.isCancelled {
                break
            }
            do {
                try trash(shot.url)
                swept.names.append(shot.url.lastPathComponent)
            } catch {
                Log.app.warning("An old screenshot was not moved to the Trash: \(error.localizedDescription)")
            }
        }
        return swept
    }
}

/// Follows the user's choice in Floe's own process: a pass a minute after launch or after the choice changed, then
/// one a day. It sleeps in between.
final class ScreenshotSweeper {
    struct Environment {
        /// The folder macOS saves screenshots to, asked at each pass: the Screenshot app can change it.
        var saved: () -> URL = { ScreenshotLocation.current() }
        var sweep: @concurrent @Sendable (URL, [URL], Int, Date) async -> ScreenshotUpkeep.Swept = {
            await ScreenshotUpkeep.sweep(saved: $0, added: $1, days: $2, now: $3)
        }

        /// Counts the time the Mac is asleep, so a pass that came due meanwhile runs on waking.
        var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0, tolerance: .seconds(60), clock: .continuous) }
        var now: () -> Date = { Date() }
    }

    /// Long enough for launch to end, and for a choice changed by mistake to be changed back.
    static let delay = Duration.seconds(60)
    static let interval = Duration.seconds(24 * 60 * 60)

    /// Told what a pass moved, when it moved anything.
    var record: (Receipt) -> Void = { _ in /* Set by the feature. */ }
    private(set) var running: Task<Void, Never>?
    private let environment: Environment

    init(environment: Environment = Environment()) {
        self.environment = environment
    }

    /// Follows the choice as it is now, in place of the one before.
    func use(_ retention: ScreenshotRetention, folders: [URL]) {
        running?.cancel()
        running = nil
        guard let days = retention.days else { return }
        running = Task { [environment, weak self] in
            var wait = Self.delay
            while true {
                try? await environment.sleep(wait)
                guard !Task.isCancelled else { return }
                let swept = await environment.sweep(environment.saved(), folders, days, environment.now())
                // Also when the pass was called off halfway: what it moved by then is in the Trash.
                if !swept.names.isEmpty {
                    self?.record(.swept(swept, now: environment.now()))
                }
                wait = Self.interval
            }
        }
    }
}

extension Receipt {
    /// How many file names a receipt lists before it only counts the rest.
    nonisolated static let sweptNamesListed = 20

    /// The receipt of a pass that moved screenshots to the Trash: how old they were, and their names.
    nonisolated static func swept(_ swept: ScreenshotUpkeep.Swept, now: Date = Date()) -> Receipt {
        var lines = [String(localized: "Older than \(swept.days) days:", bundle: .floe, comment: "Over a list of screenshots moved to the Trash. The placeholder is 7, 30 or 90.")]
        lines += swept.names.prefix(sweptNamesListed)
        let rest = swept.names.count - sweptNamesListed
        if rest > 0 {
            lines.append(String(localized: "and \(rest) more", bundle: .floe, comment: "Ends a list of file names that was cut short. The placeholder is how many were left out."))
        }
        return Receipt(date: now, kind: .upkeep, subject: "", detail: lines.joined(separator: "\n"))
    }
}
