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

    /// Shared by the elements of one reading.
    private final class Answers {
        var isMissingOne = false
    }

    private let element: AXUIElement
    private let answers: Answers

    init(_ element: AXUIElement) {
        self.init(element, answers: Answers())
    }

    private init(_ element: AXUIElement, answers: Answers) {
        self.element = element
        self.answers = answers
        AXUIElementSetMessagingTimeout(element, Self.answerTime)
    }

    func text(_ attribute: String) -> String? {
        let value = value(attribute)
        return value as? String ?? (value as? NSAttributedString)?.string
    }

    var parent: AccessibilityElement? {
        guard let parent = value(kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
        // Safe: its type was just checked, which a conditional cast cannot do for this one.
        return AccessibilityElement(unsafeDowncast(parent, to: AXUIElement.self), answers: answers)
    }

    var children: [AccessibilityElement] {
        (value(kAXChildrenAttribute) as? [AXUIElement] ?? []).map { AccessibilityElement($0, answers: answers) }
    }

    var didNotAnswer: Bool {
        answers.isMissingOne
    }

    private func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        if status == .cannotComplete {
            answers.isMissingOne = true
        }
        return status == .success ? value : nil
    }

    /// Nothing but the app itself is there, so what is seen at the point is behind it.
    var isApplication: Bool {
        text(kAXRoleAttribute) == kAXApplicationRole
    }
}

/// The element Accessibility answers for the whole Mac with. Its time limit is the process's own, so one question at a
/// time sets it and gives it back.
nonisolated enum SystemWideElement {
    private static let lock = NSLock()

    static func ask<Answer>(within limit: Float, _ question: (AXUIElement) -> Answer) -> Answer {
        lock.withLock {
            let element = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(element, limit)
            defer { AXUIElementSetMessagingTimeout(element, 0) }
            return question(element)
        }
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
            let reply = SystemWideElement.ask(within: AccessibilityElement.answerTime) { isOutOfTime() ? .noAnswer : element(at: point, in: $0) }
            guard case let .element(found) = reply else { return nil }
            return found
        }
        return firstElement(in: apps, isRegular: { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular }, ask: { pid in
            guard !isOutOfTime() else { return .noAnswer }
            let application = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(application, AccessibilityElement.answerTime)
            let reply = element(at: point, in: application)
            guard case let .element(found) = reply else { return reply }
            guard !isOutOfTime() else { return .noAnswer }
            return found.isApplication ? .nothing : reply
        })
    }

    private static func element(at point: CGPoint, in root: AXUIElement) -> Reply<AccessibilityElement> {
        var found: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &found)
        guard status == .success, let found else { return status == .cannotComplete ? .noAnswer : .nothing }
        // Floe's own elements would answer on this thread and not on the main one, which their views need.
        var pid: pid_t = 0
        guard AXUIElementGetPid(found, &pid) == .success, pid != ProcessInfo.processInfo.processIdentifier else { return .nothing }
        return .element(AccessibilityElement(found))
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
