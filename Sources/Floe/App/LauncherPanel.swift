//
//  LauncherPanel.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

final class LauncherPanel: NSPanel {
    /// The floating, borderless, see-through window the launcher and the picker both draw their glass in.
    convenience init(size: NSSize) {
        self.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        // See LauncherView.margin: the window's own shadow is square.
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool {
        true
    }
}

/// How far the launcher was dragged from where it opens by itself, kept for the next time it opens and across
/// restarts. It goes with this Mac's screens, so it is kept beside the settings and is not one of them.
struct LauncherPlace {
    var defaults: UserDefaults = .standard

    private static let key = "launcherMoved"

    var moved: CGSize {
        get {
            (defaults.object(forKey: Self.key) as? String).map(NSSizeFromString) ?? .zero
        }
        nonmutating set {
            if newValue == .zero {
                defaults.removeObject(forKey: Self.key)
            } else {
                defaults.set(NSStringFromSize(newValue), forKey: Self.key)
            }
        }
    }
}
