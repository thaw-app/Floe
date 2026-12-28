//
//  PointerText.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import ApplicationServices

/// An element of another app's interface, as Copy Text Under Pointer reads it. Tests make their own.
nonisolated protocol PointedElement: SendableMetatype {
    /// The attribute as text. Nil when the element lacks it, or it holds something else, such as a slider's number.
    func text(_ attribute: String) -> String?
    var parent: Self? { get }
    var children: [Self] { get }
    /// Whether a question about this element, or one reached from it, got no answer from its app. What was read as
    /// missing may then be there.
    var didNotAnswer: Bool { get }
}

/// An element whose app is asked nothing more once the time is up. Every question goes through here, and one that was
/// not asked counts as one without an answer.
private nonisolated struct TimedElement<Element: PointedElement>: PointedElement {
    /// Shared by the elements of one reading.
    private final class Time {
        let isOut: () -> Bool
        var hasRefused = false

        init(isOut: @escaping () -> Bool) {
            self.isOut = isOut
        }

        func ask<Value>(_ question: () -> Value?) -> Value? {
            guard !hasRefused, !isOut() else {
                hasRefused = true
                return nil
            }
            return question()
        }
    }

    private let element: Element
    private let time: Time

    init(_ element: Element, isOutOfTime: @escaping () -> Bool) {
        self.init(element, time: Time(isOut: isOutOfTime))
    }

    private init(_ element: Element, time: Time) {
        self.element = element
        self.time = time
    }

    func text(_ attribute: String) -> String? {
        time.ask { element.text(attribute) }
    }

    var parent: Self? {
        time.ask { element.parent }.map { Self($0, time: time) }
    }

    var children: [Self] {
        (time.ask { element.children } ?? []).map { Self($0, time: time) }
    }

    var didNotAnswer: Bool {
        time.hasRefused || element.didNotAnswer
    }
}

/// Which text of the element under the pointer is copied: its own, else what it holds, else what it sits in.
nonisolated enum PointerText {
    enum Outcome: Equatable {
        case found(String)
        case nothing
        /// A password field, which is never read.
        case secure
    }

    /// How far up from the element its text is looked for, and how many elements inside one are looked at.
    /// An element that holds more is a page or a list, and its text is not what the pointer is on.
    static let levelsUp = 3
    static let elementsInside = 40

    /// The selected part before the whole, and what an element says before what it is called.
    private static let attributes = [kAXSelectedTextAttribute, kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute]
    /// What shows text of its own, inside a button, a row or a dialog.
    private static let textRoles: Set = [kAXStaticTextRole, kAXTextFieldRole, kAXTextAreaRole, "AXHeading"]
    /// What holds much more than the pointer is on. Nothing is gathered from inside one, nor borrowed from one.
    private static let largeRoles: Set = [
        kAXApplicationRole, kAXWindowRole, kAXSheetRole, kAXScrollAreaRole, "AXWebArea", kAXTableRole, kAXOutlineRole,
        kAXListRole, kAXBrowserRole, kAXSplitGroupRole, kAXTabGroupRole, kAXToolbarRole, kAXMenuBarRole,
    ]
    private static let dialogSubroles: Set = [kAXDialogSubrole, kAXSystemDialogSubrole]

    /// The text for the element under the pointer. Each question may wait on its app, so it stops asking
    /// once isOutOfTime says so, with what it has.
    static func read(_ element: some PointedElement, isOutOfTime: @escaping () -> Bool = { false }) -> Outcome {
        read(TimedElement(element, isOutOfTime: isOutOfTime))
    }

    private static func read(_ element: TimedElement<some PointedElement>) -> Outcome {
        // The element in front may be a part of the password field, such as the text it draws, so this comes first.
        // It may be any number of levels up.
        let containers = containers(of: element)
        if ([element] + containers).contains(where: { isSecure($0) }) {
            return .secure
        }
        // Not known to be free of a password, so not read.
        guard !element.didNotAnswer else { return .nothing }
        if let text = saying(of: element) {
            return .found(text)
        }
        for container in containers.prefix(levelsUp) {
            if isDialog(container) {
                return saying(of: container).map(Outcome.found) ?? .nothing
            }
            if isLarge(container) {
                break
            }
            if let text = ownText(of: container) {
                return .found(text)
            }
        }
        return .nothing
    }

    /// Everything the element sits in, nearest first.
    private static func containers<Element: PointedElement>(of element: Element) -> [Element] {
        var found: [Element] = []
        while let next = (found.last ?? element).parent {
            found.append(next)
        }
        return found
    }

    /// What an element says by itself or through what it holds. A dialog says its message before its title.
    private static func saying(of element: some PointedElement) -> String? {
        if isDialog(element) {
            return gathered(in: element) ?? ownText(of: element)
        }
        if let text = ownText(of: element) {
            return text
        }
        return isLarge(element) ? nil : gathered(in: element)
    }

    private static func ownText(of element: some PointedElement) -> String? {
        // An app's name is not on the screen under the pointer.
        guard element.text(kAXRoleAttribute) != kAXApplicationRole else { return nil }
        for attribute in attributes {
            if let text = element.text(attribute).flatMap(trimmed) {
                return text
            }
        }
        return nil
    }

    /// The texts inside an element, a line each. Nil when there are none, or too much to look through. Only a dialog's
    /// message is looked for in the large parts inside, as a long one scrolls.
    private static func gathered(in element: some PointedElement) -> String? {
        let entersLarge = isDialog(element)
        var lines: [String] = []
        var waiting = Array(element.children.prefix(elementsInside + 1).reversed())
        var seen = 0
        while let next = waiting.popLast() {
            seen += 1
            guard seen <= elementsInside else { return nil }
            // One that did not say whether it is a password field is not read either.
            if isSecure(next) || next.didNotAnswer {
                continue
            }
            if let role = next.text(kAXRoleAttribute), textRoles.contains(role) {
                if let text = ownText(of: next) {
                    lines.append(text)
                }
            } else if entersLarge || !isLarge(next) {
                waiting += next.children.prefix(elementsInside + 1).reversed()
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func isSecure(_ element: some PointedElement) -> Bool {
        element.text(kAXSubroleAttribute) == kAXSecureTextFieldSubrole
    }

    private static func isLarge(_ element: some PointedElement) -> Bool {
        element.text(kAXRoleAttribute).map(largeRoles.contains) == true
    }

    private static func isDialog(_ element: some PointedElement) -> Bool {
        element.text(kAXRoleAttribute) == kAXSheetRole || element.text(kAXSubroleAttribute).map(dialogSubroles.contains) == true
    }

    private static func trimmed(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    // MARK: Floe's own windows

    /// A window on the screen, front to back in a list of them.
    struct ScreenWindow: Equatable {
        let pid: pid_t
        let frame: CGRect
    }

    /// The apps to ask for the element at a point, front to back, when a window of Floe's is over it, so that Floe
    /// is not the one read. Nil when none is: then macOS, which knows what a click would reach, is asked instead.
    static func appsBehindFloe(at point: CGPoint, windows: [ScreenWindow], ownPID: pid_t) -> [pid_t]? {
        let under = windows.filter { $0.frame.contains(point) }.map(\.pid)
        guard under.contains(ownPID) else { return nil }
        return Array(under.filter { $0 != ownPID }.uniqued())
    }

    /// What an app says is at a point.
    enum Reply<Element> {
        case element(Element)
        /// Nothing but the app itself, so what is seen there is behind it.
        case nothing
        case noAnswer
    }

    /// The element of the first app that has one. A regular app that does not answer ends the search: its window may
    /// cover the ones behind it, whose text is then not on the screen. The system's own windows and those of menu bar
    /// apps can lie over everything unseen, so they do not.
    static func firstElement<Element>(in apps: [pid_t], isRegular: (pid_t) -> Bool, ask: (pid_t) -> Reply<Element>) -> Element? {
        for app in apps {
            switch ask(app) {
            case let .element(element): return element
            case .noAnswer where isRegular(app): return nil
            case .nothing, .noAnswer: continue
            }
        }
        return nil
    }

    // MARK: Running

    /// What the command asks of the Mac. Tests replace it, so they read no app and leave the clipboard alone.
    struct Environment: Sendable {
        var isTrusted: @Sendable () -> Bool
        /// Where the pointer is, in the coordinates Accessibility uses.
        var pointer: @Sendable () -> CGPoint?
        var read: @concurrent @Sendable (CGPoint) async -> Outcome
        var copy: @MainActor @Sendable (String) -> Void
    }

    /// Copies the text under the pointer and says what came of it. The task is for tests to wait on.
    @MainActor
    @discardableResult
    static func run(in environment: Environment = .live, say: @escaping @MainActor (String) -> Void) -> Task<Void, Never> {
        // Taken at once: the hand may move on while the app is asked.
        let point = environment.pointer()
        return Task {
            guard environment.isTrusted() else {
                say(AccessibilityNotice.pointerText.text())
                return
            }
            guard let point else { return say(nothingFound) }
            switch await environment.read(point) {
            case let .found(text):
                environment.copy(text)
                say(String(localized: "Copied the text", bundle: .floe, comment: "Shown after text on the screen was read."))
            case .nothing:
                say(nothingFound)
            case .secure:
                say(String(localized: "That's a password field, so it wasn't read", bundle: .floe, comment: "Shown when the user asked to copy the text under the pointer and it is over a password field."))
            }
        }
    }

    private static var nothingFound: String {
        String(localized: "No text was found there", bundle: .floe)
    }
}
