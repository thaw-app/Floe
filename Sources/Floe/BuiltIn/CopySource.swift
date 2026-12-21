//
//  CopySource.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The app something was copied in.
nonisolated struct CopySource: Equatable, Sendable {
    var name: String?
    var bundleIdentifier: String?

    static var front: CopySource {
        let app = NSWorkspace.shared.frontmostApplication
        return CopySource(name: app?.localizedName, bundleIdentifier: app?.bundleIdentifier)
    }

    private static let passwordManagerPrefixes = [
        "com.1password",
        "com.bitwarden",
        "org.keepassxc",
        "com.lastpass",
        "com.dashlane",
        "com.enpass",
        "com.roboform",
        "com.strongbox",
    ]

    private static let passwordManagerNames = [
        "1password", "bitwarden", "keepass", "keepassxc", "keepassium", "lastpass", "dashlane", "enpass", "roboform", "strongbox",
    ]

    var isPasswordManager: Bool {
        if let id = bundleIdentifier?.lowercased(), Self.passwordManagerPrefixes.contains(where: { id.hasPrefix($0) }) {
            return true
        }
        // A whole word of the name, so 1Password 7 is found and Enpassant, which only starts with one, is not.
        let words = (name ?? "").lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.contains(where: Self.passwordManagerNames.contains)
    }

    /// Whether the app is among the bundle identifiers, whatever their case.
    func isOne(of identifiers: [String]) -> Bool {
        guard let id = bundleIdentifier?.lowercased() else { return false }
        return identifiers.contains { $0.lowercased() == id }
    }
}

/// Which app a copy was made in: the one in front when it is read, unless another app left the front after the
/// pasteboard changed. The watcher looks up to a second after a copy, time enough to switch apps.
nonisolated struct CopyAttribution {
    private var left: (source: CopySource, changeCount: Int)?

    /// An app left the front with the pasteboard at this count. The first to leave at a count is kept.
    mutating func appLeftFront(_ source: CopySource, changeCount: Int) {
        if left?.changeCount != changeCount {
            left = (source, changeCount)
        }
    }

    func source(at changeCount: Int, front: CopySource) -> CopySource {
        guard let left, left.changeCount == changeCount else { return front }
        return left.source
    }
}

/// Follows the app in front for the pasteboard's watcher, which asks it where a copy was made.
final class CopySourceTracker {
    private var attribution = CopyAttribution()
    private var front: CopySource
    private var observer: NSObjectProtocol?
    private let center: NotificationCenter
    private let changeCount: () -> Int
    private let appInFront: () -> CopySource

    init(changeCount: @escaping () -> Int, appInFront: @escaping () -> CopySource = { .front }, center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.changeCount = changeCount
        self.appInFront = appInFront
        self.center = center
        front = appInFront()
        observer = center.addMainObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil) { [weak self] in
            self?.frontChanged()
        }
    }

    isolated deinit {
        observer.map(center.removeObserver)
    }

    func frontChanged() {
        attribution.appLeftFront(front, changeCount: changeCount())
        front = appInFront()
    }

    /// The app the copy now on the pasteboard was made in.
    var source: CopySource {
        attribution.source(at: changeCount(), front: appInFront())
    }
}
