//
//  ClipboardTextReaderTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import Synchronization
import Testing

/// What the stand-in for Vision was asked, and whether the history's files open.
private final nonisolated class Recorder: Sendable {
    private let calls = Mutex<[Int]>([])
    private let closed = Mutex(false)

    var widths: [Int] {
        calls.withLock { $0 }
    }

    var picturesAreClosed: Bool {
        get { closed.withLock { $0 } }
        set { closed.withLock { $0 = newValue } }
    }

    func recognize(_ image: CGImage) -> String {
        calls.withLock { $0.append(image.width) }
        return "Invoice INV-2291 total 1,234.56"
    }
}

/// File stamps handed out in turn, as a file replaced between two looks would give them.
private final nonisolated class Stamps: Sendable {
    private let left: Mutex<[String?]>

    init(_ stamps: [String?]) {
        left = Mutex(stamps)
    }

    func next() -> String? {
        left.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }
}

/// Vision is never run: a stand-in reads every picture as the same invoice.
@MainActor
@Suite("Text read from copied images")
final class ClipboardTextReaderTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("floe-clipboard-text-tests-\(UUID().uuidString)", isDirectory: true)
    private let recorder = Recorder()

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func reader(isOn: @escaping () -> Bool = { true }) -> ClipboardTextReader {
        ClipboardTextReader(recognize: { [recorder] in recorder.recognize($0) }, isOn: isOn)
    }

    /// The real folder, except that the images in it do not open while the recorder says they are closed.
    private func files() -> ClipboardFiles {
        var files = ClipboardFiles.onDisk(directory)
        let read = files.read
        files.read = { [recorder] name in
            name != ClipboardFiles.historyName && recorder.picturesAreClosed ? nil : read(name)
        }
        return files
    }

    private func store(reading: ClipboardTextReader?) -> ClipboardHistoryStore {
        ClipboardHistoryStore(files: files(), monitorsPasteboard: false, textReader: reading)
    }

    private func waitFor(_ label: String, _ condition: () -> Bool) async {
        for _ in 0 ..< 5000 {
            if condition() {
                return
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
        Issue.record("the expected state never arrived: \(label)")
    }

    private func png(width: Int, height: Int) throws -> Data {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32
        ))
        let pixels = try #require(rep.bitmapData)
        for offset in 0 ..< width * height * 4 {
            pixels[offset] = UInt8(truncatingIfNeeded: offset &* 31 &+ height)
        }
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    private func image(_ data: Data, at seconds: TimeInterval) -> ClipboardCapture {
        ClipboardCapture(content: .image(data, fallbackText: nil), date: Date(timeIntervalSince1970: seconds), sourceApp: "Tests")
    }

    @Test func aCopiedImageIsReadOnceAndFoundByItsText() async throws {
        let reader = reader()
        let store = store(reading: reader)
        await waitFor("the list loads") { store.isLoaded }
        store.record(try image(png(width: 64, height: 40), at: 1))
        await waitFor("the text is read") { store.entries.first?.recognizedText != nil }
        #expect(store.entries.first?.recognizedText == "Invoice INV-2291 total 1,234.56")
        #expect(ClipboardSearchScope.matching(store.entries, query: "inv-2291", searchText: ClipboardSearchText()).count == 1)
        #expect(ClipboardSearchScope.matching(store.entries, query: "receipt", searchText: ClipboardSearchText()).isEmpty)
        reader.readNext(in: store)
        #expect(!reader.isReading, "an image read already is not read again")
        #expect(recorder.widths == [64])
    }

    @Test func theTextIsKeptAndImagesFromBeforeAreReadWhenTheListLoads() async throws {
        let before = store(reading: nil)
        await waitFor("the list loads") { before.isLoaded }
        before.record(try image(png(width: 64, height: 41), at: 1))
        await waitFor("the image joins the list") { before.entries.count == 1 }
        before.flush()
        #expect(before.entries.first?.recognizedText == nil, "a store with no reader reads nothing")

        let reading = store(reading: reader())
        await waitFor("the saved image is read") { reading.entries.first?.recognizedText != nil }
        reading.flush()

        let after = store(reading: nil)
        await waitFor("the list loads") { after.isLoaded }
        #expect(after.entries.first?.recognizedText == "Invoice INV-2291 total 1,234.56")
        #expect(recorder.widths.count == 1)
    }

    @Test func anImageThatDoesNotOpenIsLeftForTheNextLaunch() async throws {
        recorder.picturesAreClosed = true
        let reader = reader()
        let store = store(reading: reader)
        await waitFor("the list loads") { store.isLoaded }
        store.record(try image(png(width: 64, height: 42), at: 1))
        await waitFor("the image joins the list") { store.entries.count == 1 }
        await waitFor("the read ends") { !reader.isReading }
        #expect(store.entries.first?.recognizedText == nil)
        #expect(recorder.widths.isEmpty)
        recorder.picturesAreClosed = false
        reader.readNext(in: store)
        #expect(!reader.isReading, "not tried again in the same session")
    }

    @Test func nothingIsReadWhileFloeDoesNotKeepTheHistory() async throws {
        var isOn = false
        let reader = reader { isOn }
        let store = store(reading: reader)
        await waitFor("the list loads") { store.isLoaded }
        store.record(try image(png(width: 64, height: 44), at: 1))
        await waitFor("the image joins the list") { store.entries.count == 1 }
        #expect(!reader.isReading)
        isOn = true
        reader.readNext(in: store)
        await waitFor("the text is read once the history is on") { store.entries.first?.recognizedText != nil }
    }

    @Test func theSameImageCopiedAgainKeepsItsText() async throws {
        let store = store(reading: reader())
        await waitFor("the list loads") { store.isLoaded }
        let data = try png(width: 64, height: 43)
        store.record(image(data, at: 1))
        await waitFor("the text is read") { store.entries.first?.recognizedText != nil }
        store.record(image(data, at: 2))
        await waitFor("the copy moves to the top") { store.entries.first?.date == Date(timeIntervalSince1970: 2) }
        #expect(store.entries.count == 1)
        #expect(store.entries.first?.recognizedText != nil)
        #expect(recorder.widths.count == 1)
    }

    @Test func textForACopyDeletedMeanwhileIsDropped() {
        let store = ClipboardHistoryStore.detached()
        store.setRecognizedText("late", of: UUID())
        #expect(store.entries.isEmpty)
    }

    @Test func switchingTheHistoryOffDuringAReadKeepsNothingAndLeavesTheImageForLater() async throws {
        var answers = [true]
        var isOn = false
        let reader = reader { answers.isEmpty ? isOn : answers.removeFirst() }
        let store = store(reading: nil)
        await waitFor("the list loads") { store.isLoaded }
        store.record(try image(png(width: 64, height: 45), at: 1))
        await waitFor("the image joins the list") { store.entries.count == 1 }
        reader.readNext(in: store)
        #expect(reader.isReading, "the history was on when the read started")
        await waitFor("the read ends") { !reader.isReading }
        #expect(store.entries.first?.recognizedText == nil)
        #expect(recorder.widths.isEmpty, "the picture is not read once the history is off")
        isOn = true
        reader.readNext(in: store)
        await waitFor("the image is read once the history is on again") { store.entries.first?.recognizedText != nil }
    }

    @Test func theOriginalIsReadLargerThanTheStoredImage() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let original = directory.appendingPathComponent("shot.png")
        try png(width: 3000, height: 20).write(to: original)
        let stored = try png(width: 64, height: 20)

        let stamp = ClipboardEntry.fileStamp(of: original.path)
        let large = await ClipboardTextReader.picture(original: original, stamp: stamp, stored: "stored", read: { _ in stored })
        #expect(large?.width == ClipboardTextReader.originalMaxPixels)
        let replaced = await ClipboardTextReader.picture(original: original, stamp: "before", stored: "stored", read: { _ in stored })
        #expect(replaced?.width == 64, "a file that is not the one copied gives way to the stored image")
        let looks = Stamps([stamp, "after"])
        let changed = await ClipboardTextReader.picture(original: original, stamp: stamp, stored: "stored", read: { _ in stored }, look: { _ in looks.next() })
        #expect(changed?.width == 64, "so does one replaced while it is read")
        let unstamped = await ClipboardTextReader.picture(original: original, stamp: nil, stored: "stored", read: { _ in stored })
        #expect(unstamped?.width == 64, "an image with no file stamp is read from the history")
        let gone = await ClipboardTextReader.picture(original: directory.appendingPathComponent("gone.png"), stamp: stamp, stored: "stored", read: { _ in stored })
        #expect(gone?.width == 64)
        let none = await ClipboardTextReader.picture(original: nil, stamp: nil, stored: "stored", read: { _ in nil })
        #expect(none == nil)
        let nothing = await ClipboardTextReader.picture(original: nil, stamp: nil, stored: nil, read: { _ in stored })
        #expect(nothing == nil)
    }

    @Test func quickLookShowsTheCopiedFilesThatAreStillThere() {
        let date = Date()
        let files = ClipboardEntry(id: UUID(), kind: .file, filePaths: ["/a.pdf", "/gone.mov"], date: date, pinned: false)
        #expect(files.quickLookFiles { $0 == "/a.pdf" } == [URL(fileURLWithPath: "/a.pdf")])
        let shot = ClipboardEntry(id: UUID(), kind: .image, filePaths: ["/shot.png"], date: date, pinned: false)
        #expect(shot.quickLookFiles { _ in true } == [URL(fileURLWithPath: "/shot.png")])
        #expect(files.namesQuickLookFiles && shot.namesQuickLookFiles)
        let pasted = ClipboardEntry(id: UUID(), kind: .image, date: date, pinned: false)
        #expect(pasted.quickLookFiles { _ in true }.isEmpty, "a pasted image has no file, and none is written for it")
        #expect(!pasted.namesQuickLookFiles)
        let link = ClipboardEntry(id: UUID(), kind: .link, text: "file:///a.pdf", filePaths: ["/a.pdf"], date: date, pinned: false)
        #expect(link.quickLookFiles { _ in true }.isEmpty)
    }
}
