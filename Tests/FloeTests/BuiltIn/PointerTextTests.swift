//
//  PointerTextTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import ApplicationServices
@testable import Floe
import Synchronization
import Testing

/// An element of an app that is not there. A child knows what it sits in once that is made around it.
private final class FakeElement: PointedElement {
    private let texts: [String: String]
    let children: [FakeElement]
    private(set) weak var parent: FakeElement?
    /// Every question, in order.
    private(set) var asked: [String] = []
    var didNotAnswer = false
    /// Called with each attribute as it is asked for.
    var whenAsked: (String) -> Void = { _ in }

    init(_ role: String, _ texts: [String: String] = [:], subrole: String? = nil, _ children: [FakeElement] = []) {
        var texts = texts
        texts[kAXRoleAttribute] = role
        texts[kAXSubroleAttribute] = subrole
        self.texts = texts
        self.children = children
        for child in children {
            child.parent = self
        }
    }

    func text(_ attribute: String) -> String? {
        asked.append(attribute)
        whenAsked(attribute)
        return texts[attribute]
    }

    static func label(_ text: String) -> FakeElement {
        FakeElement(kAXStaticTextRole, [kAXValueAttribute: text])
    }
}

@MainActor struct PointerTextTests {
    @Test func theMostSpecificTextOfAnElementIsTaken() {
        let all = [kAXSelectedTextAttribute: "part", kAXValueAttribute: "the whole part", kAXTitleAttribute: "Title", kAXDescriptionAttribute: "about it"]
        #expect(PointerText.read(FakeElement(kAXTextAreaRole, all)) == .found("part"))
        #expect(PointerText.read(FakeElement(kAXTextAreaRole, all.filter { $0.key != kAXSelectedTextAttribute })) == .found("the whole part"))
        #expect(PointerText.read(FakeElement(kAXButtonRole, [kAXSelectedTextAttribute: "", kAXValueAttribute: " \n", kAXTitleAttribute: " Save "])) == .found("Save"))
        #expect(PointerText.read(FakeElement(kAXImageRole, [kAXDescriptionAttribute: "warning"])) == .found("warning"))
        #expect(PointerText.read(FakeElement(kAXApplicationRole, [kAXTitleAttribute: "Finder"])) == .nothing, "an app's name is not on the screen")
    }

    @Test func anElementThatSaysNothingAnswersWithWhatItHolds() {
        let row = FakeElement(kAXRowRole, [:], [
            FakeElement(kAXCellRole, [:], [FakeElement(kAXImageRole, [kAXDescriptionAttribute: "icon"]), .label("Report")]),
            FakeElement(kAXCellRole, [:], [.label("Yesterday")]),
        ])
        #expect(PointerText.read(row) == .found("Report\nYesterday"))
        let page = FakeElement(kAXGroupRole, [:], (0 ... PointerText.elementsInside).map { .label("\($0)") })
        #expect(PointerText.read(page) == .nothing, "more than a label")
        #expect(PointerText.read(FakeElement(kAXScrollAreaRole, [:], [.label("a line")])) == .nothing)
        let holder = FakeElement(kAXGroupRole, [:], [FakeElement(kAXScrollAreaRole, [:], [.label("a line")])])
        #expect(PointerText.read(holder) == .nothing, "nor from a list inside it")
    }

    @Test func anElementThatHoldsNothingAnswersWithWhatItSitsIn() {
        let image = FakeElement(kAXImageRole)
        let button = FakeElement(kAXButtonRole, [kAXTitleAttribute: "Try Again"], [image])
        #expect(PointerText.read(image) == .found("Try Again"))
        withExtendedLifetime(button) { /* A child only knows its parent while it lives. */ }

        let blank = FakeElement(kAXGroupRole)
        let window = FakeElement(kAXWindowRole, [kAXTitleAttribute: "Inbox"], [blank])
        #expect(PointerText.read(blank) == .nothing, "a window's title is not what the pointer is on")
        #expect(PointerText.read(window) == .found("Inbox"), "unless it is on the window itself")
    }

    @Test func aDialogSaysItsMessage() {
        let blank = FakeElement(kAXGroupRole)
        let dialog = FakeElement(kAXWindowRole, [kAXTitleAttribute: "Alert"], subrole: kAXDialogSubrole, [
            blank, .label("The disk wasn't ejected."), .label("Error -47"), FakeElement(kAXButtonRole, [kAXTitleAttribute: "OK"]),
        ])
        #expect(PointerText.read(dialog) == .found("The disk wasn't ejected.\nError -47"))
        #expect(PointerText.read(blank) == .found("The disk wasn't ejected.\nError -47"))
        #expect(PointerText.read(FakeElement(kAXSheetRole, [kAXTitleAttribute: "Sheet"])) == .found("Sheet"))
        let long = FakeElement(kAXSheetRole, [:], [FakeElement(kAXScrollAreaRole, [:], [.label("A long message")])])
        #expect(PointerText.read(long) == .found("A long message"))
        let icon = FakeElement(kAXImageRole)
        let titled = FakeElement(kAXSheetRole, [kAXTitleAttribute: "Sheet"], [icon])
        #expect(PointerText.read(icon) == .found("Sheet"), "as on the sheet itself")
        withExtendedLifetime(titled) { /* As above. */ }
        let empty = FakeElement(kAXGroupRole)
        let sheet = FakeElement(kAXSheetRole, [:], [empty])
        #expect(PointerText.read(empty) == .nothing)
        withExtendedLifetime(sheet) { /* As above. */ }
    }

    @Test func aPasswordFieldIsNeverRead() {
        let secret = [kAXValueAttribute: "hunter2", kAXSelectedTextAttribute: "hunter2", kAXTitleAttribute: "hunter2"]
        let field = FakeElement(kAXTextFieldRole, secret, subrole: kAXSecureTextFieldSubrole)
        #expect(PointerText.read(field) == .secure)
        #expect(field.asked == [kAXSubroleAttribute])

        let drawn = FakeElement.label("hunter2")
        let around = FakeElement(kAXTextFieldRole, secret, subrole: kAXSecureTextFieldSubrole, [FakeElement(kAXGroupRole, [:], [drawn])])
        #expect(PointerText.read(drawn) == .secure)
        #expect(Set(drawn.asked).isDisjoint(with: secret.keys))

        let form = FakeElement(kAXGroupRole, [:], [.label("Password"), around])
        #expect(PointerText.read(form) == .found("Password"))
        #expect(around.asked == [kAXSubroleAttribute, kAXSubroleAttribute], "once by each reading")
    }

    @Test func aPasswordFieldIsFoundHoweverFarUpAndIfItCannotBeNothingIsRead() {
        let drawn = FakeElement.label("hunter2")
        let field = (0 ... PointerText.levelsUp).reduce(drawn) { inner, _ in FakeElement(kAXGroupRole, [:], [inner]) }
        let around = FakeElement(kAXTextFieldRole, subrole: kAXSecureTextFieldSubrole, [field])
        #expect(PointerText.read(drawn) == .secure)
        withExtendedLifetime(around) { /* A child only knows its parent while it lives. */ }

        let label = FakeElement.label("maybe a password")
        let silent = FakeElement(kAXGroupRole, [:], [label])
        silent.whenAsked = { _ in label.didNotAnswer = true }
        #expect(PointerText.read(label) == .nothing)
        #expect(label.asked == [kAXSubroleAttribute], "its text is not asked for")

        let inside = FakeElement.label("maybe a password")
        inside.whenAsked = { _ in inside.didNotAnswer = true }
        #expect(PointerText.read(FakeElement(kAXGroupRole, [:], [inside])) == .nothing)
        #expect(inside.asked == [kAXSubroleAttribute])
    }

    @Test func timeThatRunsOutDuringAQuestionEndsTheReading() {
        let label = FakeElement.label("late")
        #expect(PointerText.read(label) { label.asked.contains(kAXSubroleAttribute) } == .nothing)
        #expect(label.asked == [kAXSubroleAttribute])
    }

    @Test func timeThatRunsOutBetweenTwoQuestionsEndsTheReadingToo() {
        let label = FakeElement.label("late")
        #expect(PointerText.read(label) { label.asked.contains(kAXRoleAttribute) } == .nothing)
        #expect(label.asked == [kAXSubroleAttribute, kAXRoleAttribute], "no text is asked for")
    }

    @Test func aSlowAppIsAskedNoMoreOnceTheTimeIsUp() {
        let image = FakeElement(kAXImageRole, [:], [.label("late")])
        let button = FakeElement(kAXButtonRole, [kAXTitleAttribute: "late too"], [image])
        #expect(PointerText.read(image) { true } == .nothing)
        #expect(image.asked.isEmpty && button.asked.isEmpty)

        // The time runs out before it is known whether the text is a password.
        let drawn = FakeElement.label("hunter2")
        let field = FakeElement(kAXTextFieldRole, subrole: kAXSecureTextFieldSubrole, [drawn])
        var questions = 0
        let outcome = PointerText.read(drawn) {
            questions += 1
            return questions > 3
        }
        #expect(outcome == .nothing)
        withExtendedLifetime(field) { /* As above. */ }
        withExtendedLifetime(button) { /* As above. */ }
    }

    @Test func anElementInsideIsNotAskedForAfterTheTimeIsUp() {
        let inside = FakeElement.label("late")
        let group = FakeElement(kAXGroupRole, [:], [inside])
        #expect(PointerText.read(group) { inside.asked == [kAXSubroleAttribute] } == .nothing)
        #expect(inside.asked == [kAXSubroleAttribute])
    }

    @Test func aRegularAppThatDoesNotAnswerHidesWhatIsBehindIt() {
        let replies: [pid_t: PointerText.Reply<String>] = [1: .nothing, 2: .noAnswer, 3: .element("behind")]
        let first: ([pid_t], Set<pid_t>) -> String? = { apps, regular in
            PointerText.firstElement(in: apps, isRegular: regular.contains) { replies[$0] ?? .nothing }
        }
        #expect(first([1, 2, 3], [1, 3]) == "behind", "the system or a menu bar app may lie over it unseen")
        #expect(first([1, 2, 3], [1, 2, 3]) == nil)
        #expect(first([1], [1]) == nil)
    }

    @Test func aWindowOfFloesOverThePointIsLookedBehind() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let panel = CGRect(x: 300, y: 200, width: 400, height: 300)
        // A display to the left of the main one and above it, where both numbers are below zero.
        let other = CGRect(x: -1200, y: -300, width: 1200, height: 800)
        let windows: [PointerText.ScreenWindow] = [
            .init(pid: 7, frame: panel), .init(pid: 20, frame: screen), .init(pid: 30, frame: screen), .init(pid: 20, frame: panel), .init(pid: 40, frame: other),
        ]
        #expect(PointerText.appsBehindFloe(at: CGPoint(x: 400, y: 300), windows: windows, ownPID: 7) == [20, 30])
        #expect(PointerText.appsBehindFloe(at: CGPoint(x: 10, y: 10), windows: windows, ownPID: 7) == nil, "macOS answers where Floe has no window")
        #expect(PointerText.appsBehindFloe(at: CGPoint(x: -500, y: -100), windows: windows + [.init(pid: 7, frame: other)], ownPID: 7) == [40])
    }

    @Test(arguments: [
        (PointerText.Outcome.found("Save"), ["copy: Save", "Copied the text"]),
        (.nothing, ["No text was found there"]),
        (.secure, ["That's a password field, so it wasn't read"]),
    ])
    func theCommandSaysWhatCameOfIt(outcome: PointerText.Outcome, expected: [String]) async {
        let log = CallLog()
        let threads = ThreadLog()
        let environment = PointerText.Environment(isTrusted: { true }, pointer: { CGPoint(x: 5, y: 6) }, read: { point in
            threads.note("read \(Int(point.x)),\(Int(point.y))")
            return outcome
        }, copy: { log.note("copy: \($0)") })
        await PointerText.run(in: environment) { log.note($0) }.value
        #expect(log.all == expected)
        #expect(threads.onMain == ["read 5,6": false])
    }

    @Test func withoutAccessibilityOrAPointerNothingIsRead() async {
        let log = CallLog()
        var environment = PointerText.Environment(isTrusted: { false }, pointer: { .zero }, read: { _ in
            log.note("read")
            return .nothing
        }, copy: { log.note("copy: \($0)") })
        await PointerText.run(in: environment) { log.note($0) }.value
        environment.isTrusted = { true }
        environment.pointer = { nil }
        await PointerText.run(in: environment) { log.note($0) }.value
        #expect(log.all == [AccessibilityNotice.pointerText.text(), "No text was found there"])
    }

    @Test func theCommandIsNamedAndFound() {
        #expect(SystemCommand.copyPointerText.title == "Copy Text Under Pointer")
        #expect(SystemCommand.copyPointerText.keywords.contains("mouse"))
        #expect(SystemCommand.copyPointerText.confirmation == nil)
        #expect(SystemCommand.copyPointerText.symbol == "cursorarrow.rays")
    }
}
