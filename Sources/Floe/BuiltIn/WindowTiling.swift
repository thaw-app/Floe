//
//  WindowTiling.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CoreGraphics
import Foundation

/// A part of the screen a window can be tiled to.
nonisolated enum WindowTile: Sendable {
    case left
    case right
    case top
    case bottom
    case maximized
    case centered

    /// The part of the area this tile covers. Halves are whole points, and the right and bottom ones
    /// take what is left, so two tiles side by side meet with no gap on a screen of odd size.
    /// A centered window keeps its size, shrunk to fit the area when it is larger.
    func frame(in area: CGRect, for window: CGSize) -> CGRect {
        let halfWidth = (area.width / 2).rounded(.down)
        let halfHeight = (area.height / 2).rounded(.down)
        switch self {
        case .left:
            return CGRect(x: area.minX, y: area.minY, width: halfWidth, height: area.height)
        case .right:
            return CGRect(x: area.minX + halfWidth, y: area.minY, width: area.width - halfWidth, height: area.height)
        case .top:
            return CGRect(x: area.minX, y: area.minY, width: area.width, height: halfHeight)
        case .bottom:
            return CGRect(x: area.minX, y: area.minY + halfHeight, width: area.width, height: area.height - halfHeight)
        case .maximized:
            return area
        case .centered:
            let size = CGSize(width: min(window.width, area.width), height: min(window.height, area.height))
            let origin = CGPoint(
                x: area.minX + ((area.width - size.width) / 2).rounded(.down),
                y: area.minY + ((area.height - size.height) / 2).rounded(.down)
            )
            return CGRect(origin: origin, size: size)
        }
    }
}

extension SystemCommand {
    /// The tile a system command moves the window to. Nil for every other one.
    nonisolated var tile: WindowTile? {
        switch self {
        case .tileWindowLeft: .left
        case .tileWindowRight: .right
        case .tileWindowTop: .top
        case .tileWindowBottom: .bottom
        case .maximizeWindow: .maximized
        case .centerWindow: .centered
        default: nil
        }
    }

    /// Which way a system command moves the window between displays. Nil for every other one.
    nonisolated var displayStep: DisplayStep? {
        switch self {
        case .moveWindowToNextDisplay: .next
        case .moveWindowToPreviousDisplay: .previous
        default: nil
        }
    }
}

/// Which way a window moves between displays, which are ordered left to right, then top to bottom.
nonisolated enum DisplayStep: Sendable {
    case next
    case previous

    var offset: Int {
        switch self {
        case .next: 1
        case .previous: -1
        }
    }
}

/// The frames windows had before Floe moved them, for Restore Window to put one back. A window Floe moves again
/// keeps the frame from before the first move, and one the user moved in between starts over.
nonisolated struct WindowFrames<Window: Hashable> {
    /// The most windows remembered, the latest moved: one closed since is never asked for again.
    static var limit: Int {
        64
    }

    private var kept: [Window: (before: CGRect, placed: CGRect)] = [:]
    private var order: [Window] = []

    func before(_ window: Window) -> CGRect? {
        kept[window]?.before
    }

    mutating func moved(_ window: Window, from before: CGRect, to placed: CGRect) {
        let earlier = kept[window].flatMap { $0.placed == before ? $0.before : nil }
        kept[window] = (earlier ?? before, placed)
        order.removeAll { $0 == window }
        order.append(window)
        if order.count > Self.limit {
            kept[order.removeFirst()] = nil
        }
    }

    mutating func forget(_ window: Window) {
        kept[window] = nil
        order.removeAll { $0 == window }
    }
}

/// The window being tiled, as far as tiling needs it. Frames use Accessibility's coordinates: the origin
/// is the top left of the main display and y grows downward.
nonisolated protocol TilableWindow {
    var frame: CGRect? { get }
    var isFullScreen: Bool { get }
    func move(to origin: CGPoint) -> Bool
    func resize(to size: CGSize) -> Bool
}

nonisolated enum WindowTiling {
    enum Outcome: Equatable {
        case tiled
        case noWindow
        case fullScreen
        case refused
        case oneDisplay
        case notMoved

        /// The line for the HUD. A window that moved says enough by moving.
        var message: String? {
            switch self {
            case .tiled: nil
            case .noWindow: String(localized: "No window to move", bundle: .floe, comment: "Shown when the user asks to tile a window or move it to another display, and the app in front has none.")
            case .fullScreen: String(localized: "A full-screen window can't be moved", bundle: .floe)
            case .refused: String(localized: "This window can't be moved", bundle: .floe)
            case .oneDisplay: String(localized: "There's no other display to move the window to", bundle: .floe, comment: "Shown when the user asks to move a window to another display and only one is connected.")
            case .notMoved: String(localized: "Floe hasn't moved this window", bundle: .floe, comment: "Shown when the user asks to put a window back where it was, and Floe never tiled or moved it.")
            }
        }
    }

    static func tile(_ window: some TilableWindow, to tile: WindowTile, screens: [CGRect]) -> Outcome {
        guard !window.isFullScreen else { return .fullScreen }
        guard let current = window.frame, let area = area(for: current, among: screens) else { return .noWindow }
        return place(window, at: tile.frame(in: area, for: current.size), from: current, in: area)
    }

    /// Puts the window back to the frame it had before Floe moved it, on the screen that holds most of that frame.
    static func restore(_ window: some TilableWindow, to frame: CGRect?, screens: [CGRect]) -> Outcome {
        guard !window.isFullScreen else { return .fullScreen }
        guard let current = window.frame else { return .noWindow }
        guard let frame, let area = area(for: frame, among: screens) else { return .notMoved }
        return place(window, at: frame, from: current, in: area)
    }

    /// Moves the window to the next or previous display, wrapping around at the ends.
    static func move(_ window: some TilableWindow, by step: DisplayStep, screens: [CGRect]) -> Outcome {
        guard !window.isFullScreen else { return .fullScreen }
        guard let current = window.frame, let own = area(for: current, among: screens) else { return .noWindow }
        let ordered = screens.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        guard ordered.count > 1, let index = ordered.firstIndex(of: own) else { return .oneDisplay }
        let destination = ordered[(index + step.offset + ordered.count) % ordered.count]
        let target = frame(of: current, from: own, to: destination)
        let outcome = place(window, at: target, from: current, in: destination)
        guard outcome == .refused, target.size != current.size, let now = window.frame else { return outcome }
        // A window of fixed size keeps it, as near its place on the other display as it fits.
        let kept = CGRect(origin: onScreenOrigin(for: current.size, at: target.origin, in: destination), size: current.size)
        return place(window, at: kept, from: now, in: destination)
    }

    /// Where a window goes on another screen: the same share of its area, with edges on whole points,
    /// so a tile stays that tile and windows that meet still meet.
    static func frame(of window: CGRect, from own: CGRect, to destination: CGRect) -> CGRect {
        let minX = edge(window.minX, from: (own.minX, own.width), to: (destination.minX, destination.width))
        let maxX = edge(window.maxX, from: (own.minX, own.width), to: (destination.minX, destination.width))
        let minY = edge(window.minY, from: (own.minY, own.height), to: (destination.minY, destination.height))
        let maxY = edge(window.maxY, from: (own.minY, own.height), to: (destination.minY, destination.height))
        return CGRect(x: minX, y: minY, width: min(maxX - minX, destination.width), height: min(maxY - minY, destination.height))
    }

    /// Where an edge goes when a side of the screen changes length: each half is scaled on its own, split where WindowTile splits it.
    private static func edge(_ value: CGFloat, from side: (start: CGFloat, length: CGFloat), to other: (start: CGFloat, length: CGFloat)) -> CGFloat {
        let half = (side.length / 2).rounded(.down)
        let otherHalf = (other.length / 2).rounded(.down)
        let offset = value - side.start
        let mapped = offset < half
            ? offset * otherHalf / half
            : otherHalf + (offset - half) * (other.length - otherHalf) / (side.length - half)
        return other.start + mapped.rounded()
    }

    /// Moves and sizes the window from current to target, then keeps it on area.
    static func place(_ window: some TilableWindow, at target: CGRect, from current: CGRect, in area: CGRect) -> Outcome {
        // macOS limits a window's size to the screen it is on, so a window going to a bigger screen
        // is sized again once it is there, and one going to a smaller screen is sized before it leaves.
        // What stays the same isn't written, as a window with a fixed size or place refuses that.
        let resizes = target.size != current.size
        let moves = target.origin != current.origin
        guard !resizes || window.resize(to: target.size) else { return .refused }
        guard !moves || (window.move(to: target.origin) && (!resizes || window.resize(to: target.size))) else {
            // A window that was resized but won't move goes back to its old size and place.
            _ = window.move(to: current.origin)
            if resizes {
                _ = window.resize(to: current.size)
            }
            return .refused
        }
        // A window with a minimum size can end up larger than the tile, so it slides back onto the screen.
        if let settled = window.frame?.size {
            let origin = onScreenOrigin(for: settled, at: target.origin, in: area)
            if origin != target.origin {
                _ = window.move(to: origin)
            }
        }
        return .tiled
    }

    /// The area of the screen that holds the most of the window, or the first one when the window is on none of them.
    static func area(for window: CGRect, among screens: [CGRect]) -> CGRect? {
        let overlap = { (screen: CGRect) -> CGFloat in
            let shared = screen.intersection(window)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        let best = screens.max { overlap($0) < overlap($1) }
        return best.flatMap { overlap($0) > 0 ? $0 : nil } ?? screens.first
    }

    /// A screen's usable area in Accessibility's coordinates, from AppKit's, where y grows upward from the bottom of the main display.
    static func accessibilityArea(visibleFrame: CGRect, mainDisplayHeight: CGFloat) -> CGRect {
        CGRect(x: visibleFrame.minX, y: mainDisplayHeight - visibleFrame.maxY, width: visibleFrame.width, height: visibleFrame.height)
    }

    private static func onScreenOrigin(for size: CGSize, at origin: CGPoint, in area: CGRect) -> CGPoint {
        CGPoint(
            x: max(area.minX, min(origin.x, area.maxX - size.width)),
            y: max(area.minY, min(origin.y, area.maxY - size.height))
        )
    }
}

/// The name, symbol and search words of the command for each tile.
extension WindowTile {
    var title: String {
        switch self {
        case .left: String(localized: "Tile Window Left", bundle: .floe, comment: "A command that moves the window in front to the left half of the screen.")
        case .right: String(localized: "Tile Window Right", bundle: .floe, comment: "A command that moves the window in front to the right half of the screen.")
        case .top: String(localized: "Tile Window Top", bundle: .floe, comment: "A command that moves the window in front to the top half of the screen.")
        case .bottom: String(localized: "Tile Window Bottom", bundle: .floe, comment: "A command that moves the window in front to the bottom half of the screen.")
        case .maximized: String(localized: "Maximize Window", bundle: .floe, comment: "A command that makes the window in front fill the screen, without entering full screen.")
        case .centered: String(localized: "Center Window", bundle: .floe, comment: "A command that moves the window in front to the middle of its screen, keeping its size.")
        }
    }

    var symbol: String {
        switch self {
        case .left: "rectangle.lefthalf.filled"
        case .right: "rectangle.righthalf.filled"
        case .top: "rectangle.tophalf.filled"
        case .bottom: "rectangle.bottomhalf.filled"
        case .maximized: "rectangle.fill"
        case .centered: "rectangle.center.inset.filled"
        }
    }

    var keywordText: String {
        switch self {
        case .left: String(localized: "left half, snap left, window left, window management", bundle: .floe, comment: "Words that find the Tile Window Left command, separated by commas.")
        case .right: String(localized: "right half, snap right, window right, window management", bundle: .floe, comment: "Words that find the Tile Window Right command, separated by commas.")
        case .top: String(localized: "top half, snap top, window top, window management", bundle: .floe, comment: "Words that find the Tile Window Top command, separated by commas.")
        case .bottom: String(localized: "bottom half, snap bottom, window bottom, window management", bundle: .floe, comment: "Words that find the Tile Window Bottom command, separated by commas.")
        case .maximized: String(localized: "maximize, maximise, fullscreen, fill screen, window management", bundle: .floe, comment: "Words that find the Maximize Window command, separated by commas.")
        case .centered: String(localized: "center, centre, middle, window center, window management", bundle: .floe, comment: "Words that find the Center Window command, separated by commas.")
        }
    }
}

/// The name, symbol and search words of the command for each step.
extension DisplayStep {
    var title: String {
        switch self {
        case .next: String(localized: "Move Window to Next Display", bundle: .floe, comment: "A command that moves the window in front to the next display.")
        case .previous: String(localized: "Move Window to Previous Display", bundle: .floe, comment: "A command that moves the window in front to the previous display.")
        }
    }

    var symbol: String {
        switch self {
        case .next: "inset.filled.righthalf.arrow.right.rectangle"
        case .previous: "inset.filled.lefthalf.arrow.left.rectangle"
        }
    }

    var keywordText: String {
        switch self {
        case .next: String(localized: "next display, next screen, other monitor, move to display, window management", bundle: .floe, comment: "Words that find the Move Window to Next Display command, separated by commas.")
        case .previous: String(localized: "previous display, previous screen, other monitor, move to display, window management", bundle: .floe, comment: "Words that find the Move Window to Previous Display command, separated by commas.")
        }
    }
}
