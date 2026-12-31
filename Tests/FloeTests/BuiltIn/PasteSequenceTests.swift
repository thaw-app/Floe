//
//  PasteSequenceTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import Testing

/// Which copy Paste Sequentially takes next, and when it starts over.
struct PasteSequenceTests {
    private static let start = Date(timeIntervalSince1970: 1_000_000)

    /// A copy made that many seconds before the sequence starts.
    private static func entry(_ text: String, age: TimeInterval) -> ClipboardEntry {
        ClipboardEntry(id: UUID(), kind: .text, text: text, date: start - age, pinned: false)
    }

    private let entries = [entry("newest", age: 1), entry("middle", age: 2), entry("oldest", age: 3)]

    @Test func eachRunTakesTheNextOlderCopyFromTheNewestOn() {
        var sequence = PasteSequence()
        let steps = (0 ..< 4).map { sequence.next(in: entries, at: Self.start + Double($0)) }
        #expect(steps == entries.map(PasteSequence.Step.paste) + [.finished])
    }

    @Test func itGoesOnUpToTheTimeoutAndStartsOverPastIt() {
        var sequence = PasteSequence()
        #expect(sequence.next(in: entries, at: Self.start) == .paste(entries[0]))
        let second = Self.start + PasteSequence.timeout
        #expect(sequence.next(in: entries, at: second) == .paste(entries[1]), "each paste gives the next one its own minute")
        #expect(sequence.next(in: entries, at: second + PasteSequence.timeout + 1) == .paste(entries[0]))
    }

    @Test func runningItAtTheEndDoesNotKeepItFromStartingOver() {
        var sequence = PasteSequence()
        let one = [entries[0]]
        #expect(sequence.next(in: one, at: Self.start) == .paste(one[0]))
        #expect(sequence.next(in: one, at: Self.start + 40) == .finished)
        #expect(sequence.next(in: one, at: Self.start + 80) == .paste(one[0]))
    }

    @Test func aNewCopyStartsItOver() {
        var sequence = PasteSequence()
        _ = sequence.next(in: entries, at: Self.start)
        let copied = Self.entry("copied since", age: 0)
        #expect(sequence.next(in: [copied] + entries, at: Self.start + 1) == .paste(copied))
        #expect(sequence.next(in: [copied] + entries, at: Self.start + 2) == .paste(entries[0]))
    }

    @Test func theNewestCopyCopiedAgainStartsItOver() {
        var sequence = PasteSequence()
        _ = sequence.next(in: entries, at: Self.start)
        var again = entries
        again[0].date = Self.start + 1
        #expect(sequence.next(in: again, at: Self.start + 2) == .paste(again[0]))
    }

    @Test func aCopyDeletedOnTheWayIsPassedOver() {
        var sequence = PasteSequence()
        _ = sequence.next(in: entries, at: Self.start)
        _ = sequence.next(in: entries, at: Self.start + 1)
        #expect(sequence.next(in: [entries[0], entries[2]], at: Self.start + 2) == .paste(entries[2]))
    }

    @Test func anEmptyHistoryHasNothingToPaste() {
        var sequence = PasteSequence()
        #expect(sequence.next(in: [], at: Self.start) == .empty)
        #expect(sequence.next(in: entries, at: Self.start + 1) == .paste(entries[0]))
    }
}

/// Paste Sequentially over a pasteboard and keys that only write down what was asked.
@MainActor
struct SequentialPasteTests {
    private let asked = CallLog()
    private let paste = SequentialPaste()

    init() {
        let asked = asked
        let entries = ["newest", "older"].enumerated().map { index, text in
            ClipboardEntry(id: UUID(), kind: .text, text: text, date: Date(timeIntervalSince1970: 10 - Double(index)), pinned: false)
        }
        paste.environment = SequentialPaste.Environment(
            keepsHistory: { true },
            entries: { entries },
            write: {
                asked.note("write \($0.title)")
                return true
            },
            showHUD: { asked.note("hud: \($0)") },
            canPress: { true },
            pressPaste: {
                await Task.yield()
                asked.note("press")
            }
        )
    }

    @Test func quickRunsPasteOneCopyEachInTurnAndSayWhenNoneIsLeft() async {
        for _ in 0 ..< 3 {
            paste.run()
        }
        await paste.pasting?.value
        #expect(asked.all == ["write newest", "press", "write older", "press", "hud: No older copies to paste"])
    }

    @Test func aCopyThatCannotBePutBackIsPassedOver() async {
        paste.environment.write = { [asked] in
            asked.note("write \($0.title)")
            return $0.title == "older"
        }
        paste.run()
        await paste.pasting?.value
        #expect(asked.all == ["write newest", "write older", "press"])
    }

    @Test func withoutAccessibilityTheCopyIsLeftOnTheClipboard() async {
        paste.environment.canPress = { false }
        paste.run()
        await paste.pasting?.value
        #expect(asked.all == ["write newest", "hud: Copied. Press ⌘V to paste."])
    }

    @Test func itSaysSoWhenFloeKeepsNoHistoryOrTheHistoryIsEmpty() async {
        paste.environment.entries = { [] }
        paste.run()
        await paste.pasting?.value
        paste.environment.keepsHistory = { false }
        paste.run()
        await paste.pasting?.value
        #expect(asked.all == ["hud: Nothing copied yet", "hud: Choose Floe for Clipboard in Settings › Applications to paste sequentially"])
    }

    @Test func theHistoryTakesACopyMadeJustNowAndKeepsItsOrderAfterAPaste() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardHistoryStore.detached()
        store.watcher = ClipboardWatcher(
            changeCount: { board.changeCount },
            read: { ClipboardCapture.reading(board, from: CopySource(name: "Tests")) },
            isRecording: { true },
            deliver: { [weak store] in store?.take($0) }
        )
        for _ in 0 ..< 5000 where !store.isLoaded {
            try? await Task.sleep(for: .milliseconds(1))
        }
        for text in ["first", "second"] {
            board.clearContents()
            board.setString(text, forType: .string)
            #expect(await store.latestEntries().first?.text == text)
        }
        #expect(try store.writeInPlace(#require(store.entries.last), board: board))
        #expect(board.string(forType: .string) == "first")
        #expect(await store.latestEntries().map(\.text) == ["second", "first"], "the pasted copy is not moved to the top")

        let picture = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 16, bitsPerPixel: 32
        ))
        board.clearContents()
        board.setData(picture.tiffRepresentation, forType: .tiff)
        #expect(await store.latestEntries().map(\.kind) == [.image, .text, .text], "an image is in the list once the worker made its entry")
    }

    @Test func anEntryWithNothingToWriteLeavesACopyNotLookedAtYetToBeSeen() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardHistoryStore.detached()
        store.watcher = ClipboardWatcher(
            changeCount: { board.changeCount },
            read: { ClipboardCapture.reading(board, from: CopySource(name: "Tests")) },
            isRecording: { true },
            deliver: { [weak store] in store?.take($0) }
        )
        for _ in 0 ..< 5000 where !store.isLoaded {
            try? await Task.sleep(for: .milliseconds(1))
        }
        board.clearContents()
        board.setString("fresh", forType: .string)
        #expect(!store.writeInPlace(ClipboardEntry(id: UUID(), kind: .file, date: Date(), pinned: false), board: board))
        #expect(board.string(forType: .string) == "fresh")
        #expect(await store.latestEntries().first?.text == "fresh")
    }

    @Test func theLauncherSaysWhereToTurnTheHistoryOnWhenAnotherAppKeepsIt() async {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.clipboardHandler = .app
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
        model.panelHost.showHUD = { [asked] in asked.note($0) }
        model.runFromHotkey(.system(.pasteSequentially))
        await model.features.sequentialPaste.pasting?.value
        settings.clipboardHandler = .floe
        model.runFromHotkey(.system(.pasteSequentially))
        await model.features.sequentialPaste.pasting?.value
        #expect(asked.all == ["Choose Floe for Clipboard in Settings › Applications to paste sequentially", "Nothing copied yet"])
    }
}
