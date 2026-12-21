//
//  WindowTiling+Accessibility.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ApplicationServices
import Synchronization

extension WindowTiling {
    /// Tiles the focused window of the app in front. Moving a window waits on its app, so that happens
    /// off the main thread. What goes wrong is said through say.
    static func tileFrontWindow(to tile: WindowTile, say: @escaping @MainActor (String) -> Void) {
        withFrontWindow(say: say) { window, screens in
            remembering(window) { WindowTiling.tile(window, to: tile, screens: screens) }
        }
    }

    /// Moves the focused window of the app in front to the next or previous display, as tileFrontWindow does.
    static func moveFrontWindow(by step: DisplayStep, say: @escaping @MainActor (String) -> Void) {
        withFrontWindow(say: say) { window, screens in
            remembering(window) { WindowTiling.move(window, by: step, screens: screens) }
        }
    }

    /// Puts the focused window of the app in front back where it was before Floe tiled or moved it.
    static func restoreFrontWindow(say: @escaping @MainActor (String) -> Void) {
        withFrontWindow(say: say) { window, screens in
            let key = WindowKey(element: window.element)
            let outcome = WindowTiling.restore(window, to: frames.withLock { $0.before(key) }, screens: screens)
            if outcome == .tiled {
                frames.withLock { $0.forget(key) }
            }
            return outcome
        }
    }

    private nonisolated static let frames = Mutex(WindowFrames<WindowKey>())

    /// Runs a move and keeps the frame the window had before it, when the window did move.
    private nonisolated static func remembering(_ window: AccessibilityWindow, _ move: () -> Outcome) -> Outcome {
        let before = window.frame
        let outcome = move()
        if outcome == .tiled, let before, let placed = window.frame, placed != before {
            frames.withLock { $0.moved(WindowKey(element: window.element), from: before, to: placed) }
        }
        return outcome
    }

    private static func withFrontWindow(
        say: @escaping @MainActor (String) -> Void,
        _ action: @escaping @Sendable (AccessibilityWindow, [CGRect]) -> Outcome
    ) {
        guard AXIsProcessTrusted() else {
            say(String(localized: "Moving windows needs Accessibility access. Turn it on in System Settings.", bundle: .floe))
            return
        }
        guard let target = MenuItems.frontApp() else {
            say(Outcome.noWindow.message ?? "")
            return
        }
        let mainDisplayHeight = NSScreen.screens.first?.frame.height ?? 0
        let screens = NSScreen.screens.map { accessibilityArea(visibleFrame: $0.visibleFrame, mainDisplayHeight: mainDisplayHeight) }
        let pid = target.pid
        AccessibilityWindow.queue.async {
            if let message = AccessibilityWindow.withFocusedWindow(of: pid, { action($0, screens) }).message {
                Task { @MainActor in say(message) }
            }
        }
    }
}

/// A window as Accessibility names it, to remember it by: two elements for one window are the same window.
nonisolated struct WindowKey: Hashable, @unchecked Sendable {
    let element: AXUIElement

    static func == (lhs: WindowKey, rhs: WindowKey) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(element))
    }
}

/// A window of another app, moved through the public Accessibility API.
nonisolated struct AccessibilityWindow: TilableWindow {
    private static let enhancedInterfaceAttribute = "AXEnhancedUserInterface"

    /// One move at a time, in the order they were asked for, so a quick second tile isn't undone by the first.
    static let queue = DispatchQueue(label: "floe.window-tiling", qos: .userInitiated)

    let element: AXUIElement

    /// Runs action on the app's focused window, or says there is none.
    static func withFocusedWindow(of pid: pid_t, _ action: (AccessibilityWindow) -> WindowTiling.Outcome) -> WindowTiling.Outcome {
        withApplication(pid) { application in
            guard let element: AXUIElement = OpenWindows.value(application, kAXFocusedWindowAttribute) else { return .noWindow }
            AXUIElementSetMessagingTimeout(element, 1)
            return action(AccessibilityWindow(element: element))
        }
    }

    /// Runs body with the app's element, which answers within a second, while its enhanced interface is off.
    static func withApplication<T>(_ pid: pid_t, _ body: (AXUIElement) -> T) -> T {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 1)
        // While this is on, as it is for assistive tools, some apps animate a change of frame and
        // lose the second half of it, so it is off for the move.
        let enhanced: Bool = OpenWindows.value(application, enhancedInterfaceAttribute) ?? false
        if enhanced {
            AXUIElementSetAttributeValue(application, enhancedInterfaceAttribute as CFString, kCFBooleanFalse)
        }
        defer {
            // Screen readers rely on it in apps such as Chrome, so a write that fails is tried once more.
            if enhanced, !restoreEnhancedInterface(of: application) {
                _ = restoreEnhancedInterface(of: application)
            }
        }
        return body(application)
    }

    private static func restoreEnhancedInterface(of application: AXUIElement) -> Bool {
        AXUIElementSetAttributeValue(application, enhancedInterfaceAttribute as CFString, kCFBooleanTrue) == .success
    }

    var frame: CGRect? {
        guard let position: AXValue = OpenWindows.value(element, kAXPositionAttribute),
              let size: AXValue = OpenWindows.value(element, kAXSizeAttribute)
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(size, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    var isFullScreen: Bool {
        OpenWindows.value(element, "AXFullScreen") ?? false
    }

    func move(to origin: CGPoint) -> Bool {
        var origin = origin
        return set(kAXPositionAttribute, to: AXValueCreate(.cgPoint, &origin))
    }

    func resize(to size: CGSize) -> Bool {
        var size = size
        return set(kAXSizeAttribute, to: AXValueCreate(.cgSize, &size))
    }

    private func set(_ attribute: String, to value: AXValue?) -> Bool {
        guard let value else { return false }
        return AXUIElementSetAttributeValue(element, attribute as CFString, value) == .success
    }
}
