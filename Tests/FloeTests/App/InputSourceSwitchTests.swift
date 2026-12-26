//
//  InputSourceSwitchTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Testing

final class InputSourcesStub {
    var current: String?
    private(set) var selected: [String] = []

    init(current: String?) {
        self.current = current
    }

    var system: InputSourceSwitch.System {
        .init(current: { self.current }, ascii: { "abc" }, select: {
            self.current = $0
            self.selected.append($0)
        })
    }
}

struct InputSourceSwitchTests {
    @Test func closingGoesBackToTheInputSourceBefore() {
        let sources = InputSourcesStub(current: "kana")
        let input = InputSourceSwitch(system: sources.system)
        input.switchToASCII()
        #expect(sources.current == "abc")
        input.restore()
        input.restore()
        #expect(sources.selected == ["abc", "kana"], "it goes back once")
    }

    @Test func anInputSourceChosenWhileOpenIsKept() {
        let sources = InputSourcesStub(current: "kana")
        let input = InputSourceSwitch(system: sources.system)
        input.switchToASCII()
        sources.current = "pinyin"
        input.restore()
        #expect(sources.current == "pinyin")
    }

    @Test func showingAgainWhileOpenStillGoesBackToTheFirst() {
        let sources = InputSourcesStub(current: "kana")
        let input = InputSourceSwitch(system: sources.system)
        input.switchToASCII()
        input.switchToASCII()
        sources.current = "pinyin"
        input.switchToASCII()
        input.restore()
        #expect(sources.current == "kana")
    }

    @Test func nothingChangesWhenASCIIIsAlreadyInUse() {
        let sources = InputSourcesStub(current: "abc")
        let input = InputSourceSwitch(system: sources.system)
        input.switchToASCII()
        input.restore()
        #expect(sources.selected.isEmpty)
    }
}
