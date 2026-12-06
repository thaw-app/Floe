//
//  PanelKeyChoicesTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing
import ThawUI

@MainActor
struct PanelKeyChoicesTests {
    private let controlJ = KeyCombination(key: .j, modifiers: .control)
    private let controlK = KeyCombination(key: .k, modifiers: .control)

    @Test func nothingIsChosenAtFirst() {
        let choices = PanelKeyChoices()
        #expect(choices.key(for: .selectNext) == nil)
        #expect(choices.key(for: .selectPrevious) == nil)
        #expect(choices.usesArrows)
    }

    @Test func keysAreGivenAndTakenAway() {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        #expect(choices.key(for: .selectNext) == controlJ)
        choices.set(nil, for: .selectNext)
        #expect(choices == PanelKeyChoices())
    }

    @Test func arrowsComeBackWhenADirectionLosesItsKey() {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        choices.set(controlK, for: .selectPrevious)
        choices.arrowsOff = true
        choices.set(nil, for: .selectNext)
        #expect(choices.usesArrows)
    }

    @Test func canTurnOffArrowsOnlyWithBothDirections() {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        #expect(!choices.canTurnOffArrows)
        choices.set(controlK, for: .selectPrevious)
        #expect(choices.canTurnOffArrows)
    }

    @Test func roundTripsThroughJSON() throws {
        var choices = PanelKeyChoices()
        choices.set(controlJ, for: .selectNext)
        choices.set(controlK, for: .selectPrevious)
        choices.arrowsOff = true
        let data = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode(PanelKeyChoices.self, from: data) == choices)
    }

    @Test func anEmptyObjectReadsAsNothingChosen() throws {
        #expect(try JSONDecoder().decode(PanelKeyChoices.self, from: Data("{}".utf8)) == PanelKeyChoices())
    }

    @Test func everyCommandHasAName() {
        #expect(Set(PanelCommand.all.map(\.rawValue)).count == 2)
        for command in PanelCommand.all {
            #expect(PanelCommand(rawValue: command.rawValue) == command)
        }
        #expect(PanelCommand(rawValue: "quickPick1") == nil)
    }

    @Test func arrowsOffWithoutKeysForBothDirectionsReadsAsOn() throws {
        var written = PanelKeyChoices()
        written.set(controlJ, for: .selectNext)
        let json = try #require(String(data: JSONEncoder().encode(written), encoding: .utf8))
        let synced = try JSONDecoder().decode(PanelKeyChoices.self, from: Data(json.replacingOccurrences(of: #""arrowsOff":false"#, with: #""arrowsOff":true"#).utf8))
        #expect(synced.arrowsOff, "the record says off")
        #expect(synced.usesArrows, "a record from elsewhere can't leave the selection without a way to move")
    }
}
