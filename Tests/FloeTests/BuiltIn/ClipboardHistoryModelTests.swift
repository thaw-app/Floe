//
//  ClipboardHistoryModelTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing
import ThawUI

@MainActor
@Suite("Clipboard history view state")
final class ClipboardHistoryModelTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("floe-clipboard-model-tests-\(UUID().uuidString)", isDirectory: true)
    private let scratch = MemoryDefaults()
    private lazy var store = ClipboardHistoryStore(files: .onDisk(directory), monitorsPasteboard: false)

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A model over a scratch store that holds the given copies, oldest first.
    private func makeModel(_ copies: [String] = ["alpha", "beta", "gamma"]) async -> ClipboardHistoryModel {
        for (index, copy) in copies.enumerated() {
            store.record(ClipboardCapture(content: .text(copy), date: Date(timeIntervalSince1970: TimeInterval(index + 1)), sourceApp: "Tests"))
        }
        for _ in 0 ..< 5000 where store.entries.count < copies.count {
            try? await Task.sleep(for: .milliseconds(1))
        }
        return ClipboardHistoryModel(usage: UsageStore(defaults: scratch)) { [store] in store }
    }

    private func key(_ code: UInt16, characters: String = "", flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: isRepeat, keyCode: code
        ))
    }

    @Test func theEntriesAreNewestFirstAndAQueryNarrowsThemAndResetsTheSelection() async {
        let model = await makeModel()
        #expect(model.filteredEntries().map(\.text) == ["gamma", "beta", "alpha"])
        model.selection = 2
        #expect(model.selectedEntry?.text == "alpha")
        model.query = "bet"
        #expect(model.filteredEntries().map(\.text) == ["beta"])
        #expect(model.selection == 0)
        #expect(model.selectedEntry?.text == "beta")
    }

    @Test func theListKeptBetweenPassesFollowsTheQueryAndTheCopies() async throws {
        let model = await makeModel()
        model.query = "a"
        #expect(model.filteredEntries().map(\.text) == ["gamma", "beta", "alpha"])
        model.query = "al"
        #expect(model.filteredEntries().map(\.text) == ["alpha"])
        model.query = ""
        #expect(model.filteredEntries().count == 3, "a query typed back is filtered again")
        try model.togglePin(#require(model.filteredEntries().last))
        #expect(model.filteredEntries().first?.text == "alpha", "a pin changes the copies, so the list is made again")
    }

    @Test func anImagePreviewIsDecodedAtThePreviewsSizeWithItsFileSize() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("wide.png")
        let context = try #require(CGContext(
            data: nil, width: 2000, height: 500, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let picture = try #require(context.makeImage())
        let png = try #require(NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]))
        try png.write(to: file)
        let preview = await ClipboardHistoryStore.preview(of: file, maxPixels: 500)
        #expect(preview.image?.width == 500)
        #expect(preview.image?.height == 125)
        #expect(preview.bytes == png.count)
        let missing = await ClipboardHistoryStore.preview(of: directory.appendingPathComponent("gone.png"), maxPixels: 500)
        #expect(missing.image == nil && missing.bytes == nil)
    }

    @Test func theArrowsMoveTheSelectionAndStopAtTheEnds() async throws {
        let model = await makeModel()
        #expect(try model.handleKey(key(126), []))
        #expect(model.selection == 0)
        for _ in 0 ..< 5 {
            #expect(try model.handleKey(key(125), []))
        }
        #expect(model.selection == 2)
        #expect(try !model.handleKey(key(0), []), "a letter goes on to the search field")
    }

    /// The keys come from the launcher through the host, not from the shared settings.
    @Test func theKeysItsHostGivesMoveTheSelection() async throws {
        let model = await makeModel()
        var choices = PanelKeyChoices()
        choices.set(KeyCombination(key: .j, modifiers: .control), for: .selectNext)
        model.host.panelKeys = { PanelKeyMap(choices: choices) }
        let controlJ = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: 0, context: nil,
            characters: "\u{0A}", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38
        ))
        #expect(model.handleKey(controlJ, .control))
        #expect(model.selection == 1)
        model.host.panelKeys = { .standard }
        #expect(!model.handleKey(controlJ, .control), "without the key, ⌃J is left to the field")
    }

    @Test func shiftDeleteRemovesTheSelectedCopyAndKeepsTheSelectionInsideTheList() async throws {
        let model = await makeModel()
        model.selection = 2
        #expect(try model.handleKey(key(51, flags: .shift), .shift))
        #expect(model.filteredEntries().map(\.text) == ["gamma", "beta"])
        #expect(model.selection == 1)
    }

    @Test func holdingShiftDeleteRemovesOneMatchAndLeavesTheSearchAlone() async throws {
        let model = await makeModel(["red", "blue", "redwood"])
        model.query = "red"
        model.selection = 1

        #expect(try model.handleKey(key(51, flags: .shift), .shift))
        #expect(try model.handleKey(key(51, flags: .shift, isRepeat: true), .shift))
        #expect(model.query == "red")
        #expect(model.selectedEntry?.text == "redwood")
        #expect(store.entries.map(\.text) == ["redwood", "blue"])
    }

    @Test func deleteEditsTheSearchEvenAfterMovingTheSelection() async throws {
        let model = await makeModel()
        let backspace = try key(51)
        model.query = "a"

        #expect(!model.handleKey(backspace, []))
        #expect(try model.handleKey(key(125), []))
        #expect(!model.handleKey(backspace, []))
        #expect(store.entries.count == 3)
    }

    @Test func deleteStaysWithTheSearchFieldEvenWhenItIsEmpty() async throws {
        let model = await makeModel()
        model.query = "a"
        model.query = ""

        #expect(try !model.handleKey(key(51), []))
        #expect(try !model.handleKey(key(51, isRepeat: true), []))
        #expect(try !model.handleKey(key(51, flags: .option), .option))
        #expect(try !model.handleKey(key(51, flags: [.shift, .command]), [.shift, .command]))
        #expect(store.entries.count == 3)
    }

    @Test func aCopyArrivingWhileTheListIsOpenLeavesTheSelectionOnTheSameCopy() async {
        let model = await makeModel()
        model.selection = 1
        store.record(ClipboardCapture(content: .text("delta"), date: Date(timeIntervalSince1970: 10), sourceApp: "Tests"))
        model.entriesChanged()
        #expect(model.selectedEntry?.text == "beta")
        if let beta = model.selectedEntry {
            store.delete(beta)
        }
        model.entriesChanged()
        #expect(model.selectedEntry?.text == "alpha", "a copy that is gone leaves the selection in its place")
    }

    @Test func pinningACopyPutsItFirst() async throws {
        let model = await makeModel()
        model.selection = 2
        try model.togglePin(#require(model.selectedEntry))
        #expect(model.filteredEntries().map(\.text) == ["alpha", "gamma", "beta"])
    }

    @Test func escapeClearsAQueryFirstAndOnlyThenLeavesTheHistory() async throws {
        let model = await makeModel([])
        var closed = 0
        model.host.close = { closed += 1 }
        model.query = "bet"
        #expect(try model.handleKey(key(53), []))
        #expect(model.query.isEmpty)
        #expect(closed == 0)
        #expect(try model.handleKey(key(53), []))
        #expect(closed == 1)
    }

    @Test func returnAndShiftDeleteWithNothingSelectedLeaveThePanelAlone() async throws {
        let model = await makeModel([])
        var dismissed = 0
        model.host.dismiss = { dismissed += 1 }
        #expect(try model.handleKey(key(36), []))
        #expect(try model.handleKey(key(51, flags: .shift), .shift))
        #expect(dismissed == 0)
    }

    @Test func commandPGoesThroughTheKindsOfCopyAndTheListFollows() async throws {
        let model = await makeModel(["alpha", "https://example.com/page", "gamma"])
        #expect(model.filteredEntries().map(\.kind) == [.text, .link, .text])
        model.selection = 2
        #expect(try model.handleKey(key(35, characters: "p", flags: .command), .command))
        #expect(model.kind == .text)
        #expect(model.filteredEntries().map(\.text) == ["gamma", "alpha"])
        #expect(model.selection == 0, "another list starts at its top")
        model.query = "alp"
        #expect(model.filteredEntries().map(\.text) == ["alpha"], "the search looks among the kind chosen")
        model.query = ""
        #expect(try model.handleKey(key(35, characters: "p", flags: .command), .command))
        #expect(model.filteredEntries().map(\.text) == ["https://example.com/page"])
        #expect(try model.handleKey(key(35, characters: "p", flags: .command), .command))
        #expect(model.kind == .image && model.filteredEntries().isEmpty)
        #expect(try model.handleKey(key(35, characters: "p", flags: .command), .command))
        #expect(try model.handleKey(key(35, characters: "p", flags: .command), .command))
        #expect(model.kind == nil, "after the last kind, every kind again")
        #expect(model.filteredEntries().count == 3)
        #expect(try !model.handleKey(key(35, characters: "p"), []), "a letter alone is typed into the search")
    }

    @Test func commandSSavesTheSelectedTextAsASnippetNamedAfterItsFirstLineOnce() async throws {
        let long = "\n  A first line that is rather longer than a name should ever be\nand a second"
        let model = await makeModel(["alpha", long])
        var kept: [Snippet] = []
        var said: [String] = []
        model.host.showHUD = { said.append($0) }
        model.saveSnippet = { snippet in
            guard !kept.contains(where: { $0.text == snippet.text }) else { return false }
            kept.append(snippet)
            return true
        }
        #expect(try model.handleKey(key(1, characters: "s", flags: .command), .command))
        #expect(try model.handleKey(key(1, characters: "s", flags: .command), .command))
        #expect(kept.map(\.name) == ["A first line that is rather longer than"], "forty letters at most")
        #expect(kept.first?.text == long && kept.first?.keyword.isEmpty == true)
        #expect(said == ["Saved as a snippet", "This text is already a snippet"])

        var image = try #require(model.selectedEntry)
        image.kind = .image
        image.text = nil
        #expect(image.asSnippet == nil, "only a text is a snippet")
        model.saveAsSnippet(image)
        #expect(kept.count == 1)
    }

    @Test func theFilterListsEveryKindFirstThenEachOne() {
        #expect(ClipboardHistoryModel.kindEntries == [
            .item(title: "All Types", value: ""), .item(title: "Text", value: "text"), .item(title: "Links", value: "link"),
            .item(title: "Images", value: "image"), .item(title: "Files", value: "file"),
        ])
        #expect(ClipboardEntry.Kind(rawValue: "") == nil, "the value of every kind chooses none")
        #expect(ClipboardEntry.Kind.allCases.map(\.name) == ["Text", "Link", "Image", "File"])
    }

    @Test func returnPastesTheEntryWholeAndShiftReturnWithoutItsFormatting() async throws {
        let model = await makeModel()
        var events: [String] = []
        model.writeEntry = { _ in
            events.append("whole")
            return true
        }
        model.writePlain = { _ in
            events.append("plain")
            return true
        }
        var canPress = true
        model.pressPaste = {
            if canPress {
                events.append("paste")
            }
            return canPress
        }
        var dismissals = 0
        var said: [String] = []
        model.host.dismiss = { dismissals += 1 }
        model.host.showHUD = { said.append($0) }

        #expect(try model.handleKey(key(36), []))
        #expect(try model.handleKey(key(36, flags: .shift), .shift))
        #expect(events == ["whole", "paste", "plain", "paste"], "the copy is on the pasteboard before the keys are pressed")
        #expect(dismissals == 2)
        #expect(said.isEmpty)

        canPress = false
        #expect(try model.handleKey(key(36, flags: .shift), .shift))
        #expect(said == ["Copied. Press ⌘V to paste."], "without Accessibility the text waits on the clipboard")

        model.writePlain = { _ in false }
        #expect(try model.handleKey(key(36, flags: .shift), .shift))
        #expect(dismissals == 3, "a write the pasteboard refused leaves the history open")
    }

    @Test func commandCCopiesTheSelectedEntryAndDismissesTheHistory() async throws {
        let model = await makeModel()
        var copied: [ClipboardEntry] = []
        model.writeEntry = {
            copied.append($0)
            return true
        }
        model.query = "a"
        model.selection = 1
        var dismissals = 0
        model.host.dismiss = {
            #expect(copied.count == 1, "the panel closes after the write")
            dismissals += 1
        }

        let commandC = try key(8, characters: "c", flags: .command)
        let selected = try #require(model.selectedEntry)
        #expect(selected.text == "beta")
        #expect(model.handleKey(commandC, .command))
        #expect(copied == [selected])
        #expect(dismissals == 1)
        #expect(model.selection == 1)

        #expect(try !model.handleKey(key(8, characters: "c"), []))
        #expect(try !model.handleKey(key(8, characters: "C", flags: [.command, .shift]), [.command, .shift]))
        model.query = "no matching entry"
        #expect(!model.handleKey(commandC, .command))
        #expect(copied == [selected])
        #expect(dismissals == 1)
    }

    @Test func aFailedCopyLeavesTheHistoryOpen() async throws {
        let model = await makeModel()
        model.writeEntry = { _ in false }
        model.host.dismiss = { Issue.record("A failed copy should leave the history open") }
        model.host.showHUD = { _ in Issue.record("A failed copy should not show a success message") }
        #expect(try model.handleKey(key(8, characters: "c", flags: .command), .command))
    }

    @Test func copyingAHistoryEntryFromRootSearchKeepsTheSearchOpen() async throws {
        let model = await makeModel()
        let entry = try #require(model.selectedEntry)
        let launcher = LauncherModel(
            settings: AppSettings(defaults: scratch), usage: UsageStore(defaults: scratch),
            snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [], sources: [], clipboard: store
        )
        var copied: [ClipboardEntry] = []
        launcher.clipboardHistory.writeEntry = {
            copied.append($0)
            return true
        }
        launcher.panelHost.hidePanel = { Issue.record("Copy in root search should leave the search open") }

        let copy = try #require(launcher.floeActions(for: .clipboardEntry(entry)).compactMap(\.self).first { $0.id == .copy })
        copy.run()
        #expect(copied == [entry])
    }

    @Test func commandCLeavesSelectedTextToTheTextView() async throws {
        let model = await makeModel()
        _ = NSApplication.shared
        let editor = NSTextView(frame: .zero)
        editor.string = "search text"
        editor.setSelectedRange(NSRange(location: 0, length: 6))
        model.writeEntry = { _ in
            Issue.record("Selected text should have first claim on Copy")
            return false
        }

        #expect(try !model.handleKey(key(8, characters: "c", flags: .command), .command, textInput: editor))
    }

    @Test func copyingAnEntryRenumbersTheQuickPickHintsAcrossDays() async throws {
        let model = await makeModel((1 ... 10).map { "Copy \($0)" })
        let digits: [KeyCode] = [.one, .two, .three, .four, .five, .six, .seven, .eight, .nine]
        let hints: [KeyCombination?] = digits.map { KeyCombination(key: $0, modifiers: .command) }
        let before = ClipboardHistoryView.rows(for: model.filteredEntries(), hints: hints)
        let copied = try #require(before.dropFirst(7).first)
        #expect(copied.hint == KeyCombination(key: .eight, modifiers: .command))

        store.take(.own(copied.id))
        let after = ClipboardHistoryView.rows(for: model.filteredEntries(), hints: hints)
        #expect(after.filter { $0.heading != nil }.map(\.index) == [0, 1])
        #expect(after.first?.id == copied.id)
        #expect(after.first?.hint == KeyCombination(key: .one, modifiers: .command))
        #expect(after.dropFirst().first?.id == before.first?.id)
        #expect(after.dropFirst().first?.hint == KeyCombination(key: .two, modifiers: .command))
        #expect(after.map(\.hint) == hints + [nil])
    }

    @Test func spacePreviewsCopiedFilesOnceTheArrowsMovedAndCommandYAlways() async throws {
        let model = await makeModel(["note"])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let paths = ["a.pdf", "b.mov"].map { directory.appendingPathComponent($0).path }
        for path in paths {
            FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
        }
        store.record(ClipboardCapture(content: .files(paths), date: Date(timeIntervalSince1970: 10), sourceApp: "Finder"))
        var shown: [[URL]] = []
        model.quickLook = { shown.append($0) }
        #expect(model.selectedEntry?.kind == .file)

        #expect(try !model.handleKey(key(49), []), "Space types in the search field until the arrows move")
        #expect(try model.handleKey(key(16), .command))
        #expect(shown == [paths.map { URL(fileURLWithPath: $0) }])

        #expect(try model.handleKey(key(126), []))
        #expect(try model.handleKey(key(49), []))
        #expect(shown.count == 2)
        #expect(try !model.handleKey(key(49), .shift))

        #expect(try model.handleKey(key(125), []))
        #expect(model.selectedEntry?.text == "note")
        #expect(try !model.handleKey(key(49), []), "a copy with no file leaves Space to the search field")
        #expect(try model.handleKey(key(16), .command), "⌘Y is taken even with nothing to show")
        #expect(shown.count == 2)

        model.query = "a"
        #expect(try !model.handleKey(key(49), []), "typing again ends the browsing")
    }

    @Test func copyTextCopiesTheTextReadFromAnImage() async {
        let model = await makeModel([])
        var copied: [String] = []
        var said: [String] = []
        model.copyString = { copied.append($0) }
        model.host.showHUD = { said.append($0) }
        var shot = ClipboardEntry(id: UUID(), kind: .image, date: Date(), pinned: false)
        model.copyText(of: shot)
        shot.recognizedText = ""
        model.copyText(of: shot)
        #expect(copied.isEmpty, "nothing to copy before it is read, or when it holds no text")
        shot.recognizedText = "INV-2291"
        model.copyText(of: shot)
        #expect(copied == ["INV-2291"])
        #expect(said.count == 1)
    }

    @Test func theLauncherShowsTheHistoryAndTypingInItDoesNotRepublishTheLauncher() throws {
        let settings = AppSettings(defaults: scratch)
        settings.clipboardHistoryIsParked = false
        let launcher = LauncherModel(
            settings: settings, usage: UsageStore(defaults: scratch),
            snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [], sources: []
        )
        launcher.clipboardHistory.query = "left over"
        launcher.clipboardHistory.selection = 4
        launcher.openClipboardHistory()
        #expect(launcher.mode?.kind == .clipboardHistory)
        #expect(launcher.clipboardHistory.query.isEmpty, "the history opens on everything")
        #expect(launcher.clipboardHistory.selection == 0)

        var changes = 0
        let subscription = launcher.objectWillChange.sink { changes += 1 }
        defer { subscription.cancel() }
        launcher.clipboardHistory.query = "bet"
        launcher.clipboardHistory.selection = 0
        #expect(changes == 0)

        #expect(try launcher.handleKey(key(53)))
        #expect(launcher.clipboardHistory.query.isEmpty)
        #expect(launcher.mode?.kind == .clipboardHistory)
        #expect(try launcher.handleKey(key(53)))
        #expect(launcher.mode?.kind != .clipboardHistory)
    }

    @Test func pinnedCopiesAndNewDaysGetHeadingsWithoutChangingTheRowOrder() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let copy: (String, Int, TimeInterval) -> ClipboardEntry = { text, daysAgo, seconds in
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            return ClipboardEntry(id: UUID(), kind: .text, text: text, date: day.addingTimeInterval(seconds), pinned: false)
        }
        var pinned = copy("pinned", 5, 30)
        pinned.pinned = true
        var pinnedToday = copy("pinned today", 0, 90)
        pinnedToday.pinned = true
        let entries = [pinnedToday, pinned, copy("today, late", 0, 2), copy("today, early", 0, 1), copy("yesterday", 1, 60), copy("five days ago", 5, 90)]
        let rows = ClipboardHistoryView.rows(for: entries, hints: [], calendar: calendar)
        #expect(rows.map(\.entry) == entries)
        #expect(rows.filter { $0.heading != nil }.map(\.index) == [0, 2, 4, 5])
        #expect(rows.compactMap(\.heading).prefix(3) == [String(localized: "Pinned", bundle: .floe), String(localized: "Today", bundle: .floe), String(localized: "Yesterday", bundle: .floe)])
    }
}
