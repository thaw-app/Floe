//
//  PointerText+Accessibility.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ApplicationServices

/// An element of another app, read through the public Accessibility API.
nonisolated struct AccessibilityElement: PointedElement {
    /// How long an app has to answer each question, as the other readers of Accessibility give it.
    static let answerTime: Float = 0.25

    private let element: AXUIElement

    init(_ element: AXUIElement) {
        self.element = element
        AXUIElementSetMessagingTimeout(element, Self.answerTime)
    }

    func text(_ attribute: String) -> String? {
        if let text: String = OpenWindows.value(element, attribute) {
            return text
        }
        let styled: NSAttributedString? = OpenWindows.value(element, attribute)
        return styled?.string
    }

    var parent: AccessibilityElement? {
        let parent: AXUIElement? = OpenWindows.value(element, kAXParentAttribute)
        return parent.map(AccessibilityElement.init)
    }

    var children: [AccessibilityElement] {
        let children: [AXUIElement]? = OpenWindows.value(element, kAXChildrenAttribute)
        return (children ?? []).map(AccessibilityElement.init)
    }

    /// Nothing but the app itself is there, so what is seen at the point is behind it.
    var isApplication: Bool {
        text(kAXRoleAttribute) == kAXApplicationRole
    }
}

nonisolated extension PointerText.Environment {
    static let live = Self(
        isTrusted: { SelectedText.isTrusted },
        // An event's place counts from the top left of the main display, over every display, as Accessibility does.
        pointer: { CGEvent(source: nil)?.location },
        read: { PointerText.read(at: $0) },
        copy: { NSPasteboard.general.copy($0) }
    )
}

nonisolated extension PointerText {
    /// How long the whole reading may take, however many questions it asks.
    private static let timeLimit = Duration.seconds(1.5)

    fileprivate static func read(at point: CGPoint) -> Outcome {
        let deadline = ContinuousClock.now + timeLimit
        let isOutOfTime = { ContinuousClock.now > deadline }
        guard let element = element(at: point, isOutOfTime: isOutOfTime) else { return .nothing }
        return read(element, isOutOfTime: isOutOfTime)
    }

    private static func element(at point: CGPoint, isOutOfTime: () -> Bool) -> AccessibilityElement? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let apps = appsBehindFloe(at: point, windows: windowsOnScreen(), ownPID: ownPID) else {
            let systemWide = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(systemWide, AccessibilityElement.answerTime)
            // On the system-wide element the limit is the whole process's, so it is given back.
            defer { AXUIElementSetMessagingTimeout(systemWide, 0) }
            return element(at: point, in: systemWide)
        }
        for pid in apps where !isOutOfTime() {
            let application = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(application, AccessibilityElement.answerTime)
            if let found = element(at: point, in: application), !found.isApplication {
                return found
            }
        }
        return nil
    }

    private static func element(at point: CGPoint, in root: AXUIElement) -> AccessibilityElement? {
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &found) == .success, let found else { return nil }
        // Floe's own elements would answer on this thread and not on the main one, which their views need.
        var pid: pid_t = 0
        guard AXUIElementGetPid(found, &pid) == .success, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        return AccessibilityElement(found)
    }

    /// Whose windows are on the screen and where, front to back. Names and pictures would need Screen Recording; these do not.
    private static func windowsOnScreen() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { window in
            guard let pid = window[kCGWindowOwnerPID] as? pid_t, let bounds = window[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), window[kCGWindowAlpha] as? Double != 0
            else { return nil }
            return ScreenWindow(pid: pid, frame: frame)
        }
    }
}
