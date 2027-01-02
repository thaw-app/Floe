//
//  ScreenshotPinTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing
import ThawUI

/// Pinning in Search Screenshots, on screenshots that are not on disk: the pins are the test's own.
@MainActor
struct ScreenshotPinTests {
    private static func shot(_ name: String, at seconds: TimeInterval) -> Screenshot {
        Screenshot(url: URL(fileURLWithPath: "/Users/me/Desktop/\(name).png"), taken: Date(timeIntervalSince1970: seconds), modified: Date(timeIntervalSince1970: seconds))
    }

    private let kept = Self.shot("Kept", at: 20)
    private let loose = Self.shot("Loose", at: 10)
    private let changes = CallLog()

    private func loaded(taking: Bool = true) async -> (ScreenshotSearchModel, said: CallLog) {
        var environment = ScreenshotSearchModel.Environment()
        let shots = [kept, loose]
        environment.find = { _ in shots }
        environment.pinned = { [kept] _ in [kept.id] }
        environment.setPinned = { [changes] pinned, url in
            changes.note("\(pinned ? "pin" : "unpin") \(url.lastPathComponent)")
            return taking
        }
        environment.defaults = MemoryDefaults()
        let model = ScreenshotSearchModel(folders: [], store: nil, environment: environment)
        let said = CallLog()
        model.host.showHUD = { said.note($0) }
        model.load()
        await model.loading?.value
        return (model, said)
    }

    private func row(_ title: String, of shot: Screenshot, in model: ScreenshotSearchModel) -> ItemAction? {
        model.actions(for: shot).compactMap(\.self).first { $0.title == title }
    }

    @Test func thePinsAreFoundWithTheScreenshotsAndTheMenuOffersTheOtherWay() async throws {
        let (model, _) = await loaded()
        #expect(model.pinned == [kept.id])
        #expect(model.isPinned(kept) && !model.isPinned(loose))
        let unpin = try #require(row("Unpin Screenshot", of: kept, in: model))
        let pin = try #require(row("Pin Screenshot", of: loose, in: model))
        #expect(unpin.symbol == "pin.slash" && pin.symbol == "pin")
        #expect(pin.shortcut == ScreenshotSearchModel.pinKeys)
        #expect(row("Pin Screenshot", of: kept, in: model) == nil)
    }

    @Test func pinningMarksTheFileAndSaysSo() async throws {
        let (model, said) = await loaded()
        try #require(row("Pin Screenshot", of: loose, in: model)).run()
        #expect(model.pinned == [kept.id, loose.id])
        try #require(row("Unpin Screenshot", of: kept, in: model)).run()
        #expect(model.pinned == [loose.id])
        #expect(changes.all == ["pin Loose.png", "unpin Kept.png"])
        #expect(said.all == ["Pinned", "Unpinned"])
    }

    @Test func aFileThatDoesNotTakeThePinStaysAsItWas() async {
        let (model, said) = await loaded(taking: false)
        model.togglePin(loose)
        #expect(model.pinned == [kept.id])
        #expect(said.all == ["Couldn’t change the pin of Loose"])
    }

    @Test func thePinKeyPinsTheSelectedScreenshot() async throws {
        let (model, _) = await loaded()
        let flags: NSEvent.ModifierFlags = [.command, .shift]
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(truncatingIfNeeded: ScreenshotSearchModel.pinKeys.key.rawValue)
        ))
        model.selection = 1
        #expect(model.handleKey(event, flags))
        #expect(changes.all == ["pin Loose.png"])
        #expect(model.pinned == [kept.id, loose.id])
    }

    @Test func thePinGivesUpItsKeyToAFileRowTheUserGaveIt() async throws {
        let (model, _) = await loaded()
        var files = KindActions()
        files.shortcuts = [.copyPath: ScreenshotSearchModel.pinKeys]
        let actions = AlternativeActions()
        actions.kindOf = { _ in .file }
        actions.host = AlternativeActions.Host(choices: { [SubjectKind.file.rawValue: files] })
        model.alternatives = actions
        #expect(model.pinKeys(for: loose) == nil)
        #expect(try #require(row("Pin Screenshot", of: loose, in: model)).shortcut == nil, "the Actions menu shows the key on Copy Path, which it runs")
    }
}
