//
//  ComposingTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

/// The root search while an input method composes in its field.
@MainActor
struct ComposingTests {
    private let model: LauncherModel = {
        let apps = ["Safari", "Notes"].map { AppEntry(name: $0, url: URL(fileURLWithPath: "/Applications/\($0).app")) }
        return LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: apps, commands: []))
    }()

    private var apps: [String] {
        model.results.map(\.item).filter(\.isApp).map(\.title)
    }

    @Test(arguments: [
        ("sa fa ri", NSRange(location: 0, length: 8), "", "safari"),
        ("x sa fa ri", NSRange(location: 2, length: 8), "x ", "x safari"),
        ("open ni hao now", NSRange(location: 5, length: 6), "open  now", "open nihao now"),
        ("café さふぁり", NSRange(location: 5, length: 4), "café ", "café さふぁり"),
        ("safari", NSRange(location: NSNotFound, length: 0), "safari", "safari"),
        ("sa", NSRange(location: 1, length: 5), "sa", "sa"),
    ])
    func theLettersBeingComposedAreReadWithoutTheSpacesBetweenTheirSyllables(text: String, marked: NSRange, held: String, composed: String) {
        let read = ComposedText.read(text, marked: marked)
        #expect(read.held == held)
        #expect(read.composed == composed)
    }

    @Test func theSearchAnswersTheLettersBeingComposedAndTheFieldKeepsItsOwnText() {
        model.fieldChanged(to: "sa fa ri", marked: NSRange(location: 0, length: 8))
        #expect(model.query == "safari")
        #expect(apps == ["Safari"])
        #expect(model.fieldText.isEmpty, "the field is not written over while the input method composes in it")

        model.fieldText = "safari"
        #expect(model.query == "safari")
        #expect(model.heldWhileComposing == nil)
        #expect(model.fieldText == "safari", "committed, the field and the search hold the same text")
    }

    @Test func aComposingThatIsCalledOffLeavesWhatWasTypedBefore() {
        model.fieldText = "no"
        model.fieldChanged(to: "notes", marked: NSRange(location: 2, length: 3))
        #expect(model.query == "notes")
        #expect(model.fieldText == "no")

        model.fieldChanged(to: "no", marked: nil)
        #expect(model.query == "no")
        #expect(model.heldWhileComposing == nil)
    }

    @Test func aFieldThatComposesNothingChangesNoSearch() {
        model.fieldText = "notes"
        model.fieldChanged(to: "something else", marked: nil)
        #expect(model.query == "notes", "typing reaches the search through the field's own text")
    }

    @Test func aFieldOverTheRootSearchIsNotSearchedByItsLetters() {
        model.ask(PanelQuestion(title: "Safari", detail: "", button: "Done", goAhead: {}, form: ShortcutForm(key: "app:/Applications/Safari.app", takesHotkey: true)))
        model.fieldChanged(to: "sa fa ri", marked: NSRange(location: 0, length: 8))
        #expect(model.query.isEmpty)
        #expect(model.heldWhileComposing == nil)

        model.question = nil
        model.enter(.clipboardHistory)
        model.fieldChanged(to: "sa fa ri", marked: NSRange(location: 0, length: 8))
        #expect(model.query.isEmpty)
    }

    @Test func closingThePanelEndsWhatWasBeingComposed() {
        model.fieldChanged(to: "sa fa ri", marked: NSRange(location: 0, length: 8))
        model.clearRootSearch()
        #expect(model.query.isEmpty)
        #expect(model.fieldText.isEmpty)
        #expect(model.heldWhileComposing == nil)
    }
}
