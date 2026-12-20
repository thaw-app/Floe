//
//  SessionGridTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

/// The arrow keys in a Grid move through its lines and columns; in a List they only go up and down.
@MainActor
struct SessionGridTests {
    private let session = ExtensionSession(command: Fixture.command("icons"))

    private func render(_ type: String, count: Int, props: (Int) -> [String: Any] = { ["title": "Item \($0)"] }) {
        var kept = KeptRender()
        let items = (1 ... count).map { Fixture.node("\(type).Item", props: props($0)) }
        let view = Fixture.node(type, id: 1, props: ["columns": 3], children: items)
        let json: [String: Any] = ["type": "render", "tree": Fixture.node("root", id: 0, children: [Fixture.node("_screen", id: 50, children: [view])])]
        guard let encoded = try? JSONSerialization.data(withJSONObject: json), let message = DecodedHostMessage.decode(encoded, kept: &kept) else {
            Issue.record("the render is not representable")
            return
        }
        session.apply(message)
    }

    @Test func downGoesALineAndRightTheNextItem() {
        render("Grid", count: 7)
        session.moveSelection(by: 1)
        #expect(session.selection == 3)
        #expect(session.stepInGrid(by: 1))
        #expect(session.selection == 4)
        session.moveSelection(by: 1)
        #expect(session.selection == 6, "the last line has one item")
    }

    @Test func theArrowsSayTheItemTheyReachAndNothingAtTheEnd() {
        render("Grid", count: 7)
        #expect(heard { session.moveSelection(by: 1) } == ["Item 4"])
        #expect(heard { session.moveSelection(by: 1) } == ["Item 7"])
        #expect(heard { _ = session.stepInGrid(by: 1) } == [], "the last item again says nothing")
        #expect(heard { session.moveSelection(by: 1) } == [])
        #expect(heard { _ = session.stepInGrid(by: -1) } == ["Item 6"])
    }

    @Test func aTileWithNoTitleIsSaidByItsTooltipOrItsEmoji() {
        let contents: [Any] = [
            "🍎", ["value": "icon:Star", "tooltip": "Favorites"], "icon:Trash", "🍐", ["value": "🍊", "tooltip": ""], ["source": "🍋"],
            ["source": ["light": "🍇", "dark": "🫐"]],
        ]
        render("Grid", count: 7) { ["content": contents[$0 - 1], "title": $0 == 4 ? " " : ""] }
        #expect(heard { _ = session.stepInGrid(by: 1) } == ["Favorites"])
        #expect(heard { _ = session.stepInGrid(by: 1) } == [], "a symbol's name is not words")
        #expect(heard { _ = session.stepInGrid(by: 1) } == ["🍐"])
        #expect(heard { _ = session.stepInGrid(by: 1) } == ["🍊"], "an empty tooltip says nothing, so the emoji is said")
        #expect(heard { _ = session.stepInGrid(by: 1) } == ["🍋"])
        _ = session.stepInGrid(by: 1)
        let paired = session.selectedRow?.node
        #expect(paired?.contentName(isDark: false) == "🍇")
        #expect(paired?.contentName(isDark: true) == "🫐", "a dark window draws the dark one, so that one is said")
    }

    @Test func aRenderThatLeftFewerRowsDoesNotMakeTheLastOneSaidAgain() {
        render("List", count: 5)
        session.selection = 4
        render("List", count: 3)
        #expect(heard { session.moveSelection(by: 1) } == [], "the last row was already the one chosen")
        #expect(heard { session.moveSelection(by: -1) } == ["Item 2"])
    }

    @Test func aListLeavesLeftAndRightToTheSearchField() {
        render("List", count: 7)
        #expect(session.gridLayout == nil)
        #expect(session.stepInGrid(by: 1) == false)
        session.moveSelection(by: 1)
        #expect(session.selection == 1)
    }
}
