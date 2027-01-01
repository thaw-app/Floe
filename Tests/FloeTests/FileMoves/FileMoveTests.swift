//
//  FileMoveTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

/// A folder of the test's own with folders in it, removed when the test is over.
final class MoveFolder {
    let url: URL

    init() throws {
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("floe-moves-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        // The real path, as a move's result names the folder a file was in.
        url = URL(fileURLWithPath: DirectoryWatcher.real(made.path), isDirectory: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    @discardableResult
    func folder(_ name: String) throws -> URL {
        let folder = url.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @discardableResult
    func file(_ path: String, holding text: String = "x") throws -> URL {
        let file = url.appendingPathComponent(path)
        try Data(text.utf8).write(to: file)
        return file
    }

    func names(in folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.appendingPathComponent(folder).path)) ?? []).sorted()
    }

    func text(of path: String) -> String? {
        try? String(contentsOf: url.appendingPathComponent(path), encoding: .utf8)
    }
}

@MainActor
struct FileMoveTests {
    @Test func aFilesKindIsItsTypeGoingByItsName() {
        #expect(FileMove.kind(of: URL(fileURLWithPath: "/tmp/Shot.PNG")) == "public.png")
        #expect(FileMove.kind(of: URL(fileURLWithPath: "/tmp/a.jpg")) == FileMove.kind(of: URL(fileURLWithPath: "/tmp/b.jpeg")))
        #expect(FileMove.kind(of: URL(fileURLWithPath: "/tmp/a.pdf")) != FileMove.kind(of: URL(fileURLWithPath: "/tmp/a.png")))
        #expect(FileMove.kind(of: URL(fileURLWithPath: "/tmp/Makefile")) == "")
    }

    @Test func aMovedFileIsInTheFolderAndItsReceiptPutsItBack() async throws {
        let home = try MoveFolder()
        try home.folder("Downloads")
        let invoices = try home.folder("Invoices")
        let file = try home.file("Downloads/March.pdf", holding: "march")

        let result = try await FileMove.move(file, to: invoices)

        #expect(result == FileMoveResult(source: file, moved: invoices.appendingPathComponent("March.pdf"), folder: home.url.appendingPathComponent("Downloads").path))
        #expect(home.names(in: "Downloads") == [] && home.names(in: "Invoices") == ["March.pdf"])

        let receipt = Receipt.moved(result)
        #expect(receipt.kind == .fileMove && receipt.canUndo)
        #expect(receipt.title == "Moved March.pdf to Invoices")
        #expect(receipt.detail.hasPrefix("From ") && receipt.detail.hasSuffix("Invoices/March.pdf"))
        #expect(ReceiptRows.undoTitle(for: receipt) == "Put Back")
        #expect(ReceiptUndo.undo(receipt) == .putBack)
        #expect(home.names(in: "Downloads") == ["March.pdf"] && home.names(in: "Invoices") == [])
        #expect(home.text(of: "Downloads/March.pdf") == "march")
        #expect(ReceiptUndo.message(for: .putBack, subject: receipt.subject, kind: .fileMove) == "Put March.pdf back")
    }

    @Test func aNameThatIsTakenIsNumberedAndPutBackUnderItsOwn() async throws {
        let home = try MoveFolder()
        try home.folder("Downloads")
        let invoices = try home.folder("Invoices")
        try home.file("Invoices/March.pdf", holding: "kept")
        let file = try home.file("Downloads/March.pdf", holding: "new")

        let result = try await FileMove.move(file, to: invoices)

        #expect(result.moved.lastPathComponent == "March 2.pdf")
        #expect(home.text(of: "Invoices/March.pdf") == "kept", "what was there is left as it was")
        #expect(home.text(of: "Invoices/March 2.pdf") == "new")
        #expect(MoveRows.moved("March.pdf", to: "Invoices", as: "March 2.pdf") == "Moved March.pdf to Invoices as March 2.pdf")
        #expect(MoveRows.moved("March.pdf", to: "Invoices", as: "March.pdf") == "Moved March.pdf to Invoices")

        #expect(ReceiptUndo.undo(.moved(result)) == .putBack)
        #expect(home.names(in: "Downloads") == ["March.pdf"] && home.names(in: "Invoices") == ["March.pdf"])
        #expect(home.text(of: "Downloads/March.pdf") == "new")
    }

    @Test func aMoveThatCannotBeMadeLeavesEverythingWhereItWas() async throws {
        let home = try MoveFolder()
        let downloads = try home.folder("Downloads")
        let inner = try home.folder("Downloads/Inner")
        let file = try home.file("Downloads/March.pdf")

        await #expect(throws: FileMoveError.sameFolder) { try await FileMove.move(file, to: downloads) }
        await #expect(throws: FileMoveError.noFolder) { try await FileMove.move(file, to: home.url.appendingPathComponent("Gone")) }
        await #expect(throws: FileMoveError.missing) { try await FileMove.move(downloads.appendingPathComponent("Gone.pdf"), to: inner) }
        await #expect(throws: FileMoveError.missing) { try await FileMove.move(home.url.appendingPathComponent("Gone/a.pdf"), to: inner) }
        await #expect(throws: FileMoveError.intoItself) { try await FileMove.move(downloads, to: inner) }
        #expect(home.names(in: "Downloads") == ["Inner", "March.pdf"] && home.names(in: "Downloads/Inner") == [])
    }

    @Test func aFolderMovesWithWhatIsInIt() async throws {
        let home = try MoveFolder()
        let project = try home.folder("Desktop/Project")
        try home.file("Desktop/Project/notes.txt", holding: "notes")
        let documents = try home.folder("Documents")

        let result = try await FileMove.move(project, to: documents)

        #expect(home.text(of: "Documents/Project/notes.txt") == "notes" && home.names(in: "Desktop") == [])
        #expect(ReceiptUndo.undo(.moved(result)) == .putBack)
        #expect(home.text(of: "Desktop/Project/notes.txt") == "notes")
    }

    @Test func whatTheSystemSaysOfAMoveIsSaidInPlainWords() {
        #expect(FileMoveError(.EXDEV) == .otherDisk && FileMoveError(.ENOENT) == .missing && FileMoveError(.EINVAL) == .intoItself)
        #expect([POSIXErrorCode.EACCES, .EPERM, .EROFS].map(FileMoveError.init) == [.notAllowed, .notAllowed, .notAllowed])
        #expect(FileMoveError(.EIO) == .failed)
        let said = [FileMoveError.missing, .noFolder, .sameFolder, .intoItself, .otherDisk, .notAllowed, .failed].map { $0.message(for: "March.pdf", folder: "Invoices") }
        #expect(said == [
            "March.pdf is no longer there", "The folder Invoices is no longer there", "March.pdf is already in Invoices", "March.pdf cannot be moved into itself",
            "Invoices is on another disk, and Floe moves files only within one", "Floe may not move March.pdf to Invoices", "March.pdf was not moved",
        ])
    }

    @Test func aLinkThatLeadsNowhereFromItsNewFolderIsStillPutBack() async throws {
        let home = try MoveFolder()
        let downloads = try home.folder("Downloads")
        let invoices = try home.folder("Invoices")
        try home.file("Downloads/March.pdf")
        let link = downloads.appendingPathComponent("Latest.pdf")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "March.pdf")

        let receipt = try await Receipt.moved(FileMove.move(link, to: invoices))
        #expect(home.names(in: "Invoices") == ["Latest.pdf"] && home.text(of: "Invoices/Latest.pdf") == nil, "the link moved, and March.pdf is not beside it")

        #expect(ReceiptUndo.undo(receipt) == .putBack)
        #expect(home.names(in: "Downloads") == ["Latest.pdf", "March.pdf"] && home.names(in: "Invoices") == [])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "March.pdf")
    }

    @Test func aMovedFileIsNotPutBackOverAnotherOrWhenItIsGone() async throws {
        let home = try MoveFolder()
        try home.folder("Downloads")
        let invoices = try home.folder("Invoices")
        let file = try home.file("Downloads/March.pdf", holding: "moved")
        let receipt = try await Receipt.moved(FileMove.move(file, to: invoices))

        try home.file("Downloads/March.pdf", holding: "newer")
        #expect(ReceiptUndo.undo(receipt) == .inTheWay)
        #expect(home.text(of: "Downloads/March.pdf") == "newer" && home.text(of: "Invoices/March.pdf") == "moved")
        #expect(ReceiptUndo.message(for: .inTheWay, subject: "March.pdf", kind: .fileMove) == "Something else is where March.pdf was, so it stays where it is")
        #expect(ReceiptUndo.message(for: .inTheWay, subject: "March.pdf") == "Something else is where March.pdf was, so it stays in the Trash", "a Trash receipt says its own")

        try FileManager.default.removeItem(at: invoices.appendingPathComponent("March.pdf"))
        #expect(ReceiptUndo.undo(receipt) == .gone)
        #expect(ReceiptUndo.message(for: .gone, subject: "March.pdf", kind: .fileMove) == "March.pdf is no longer where Floe moved it")
        #expect(ReceiptUndo.message(for: .folderChanged, subject: "March.pdf", kind: .fileMove) == "The folder March.pdf was in is not as it was, so it stays where it is")
    }

    @Test func aMoveReceiptGoesThroughTheReceiptsFileAsItIs() throws {
        let result = FileMoveResult(source: URL(fileURLWithPath: "/Users/a/Downloads/March.pdf"), moved: URL(fileURLWithPath: "/Users/a/Invoices/March 2.pdf"), folder: "/Users/a/Downloads")
        let receipt = Receipt.moved(result, now: Date(timeIntervalSince1970: 1000))
        let read = try JSONDecoder().decode(Receipt.self, from: JSONEncoder().encode(receipt))
        #expect(read == receipt && read.canUndo)
        #expect(read.original == "/Users/a/Downloads/March.pdf" && read.trashed == "/Users/a/Invoices/March 2.pdf" && read.folder == "/Users/a/Downloads")
        #expect(read.label(now: Date(timeIntervalSince1970: 1000)).hasSuffix("can be put back"))
    }
}

@MainActor
struct MoveDestinationsTests {
    private func makeStore(_ defaults: UserDefaults = MemoryDefaults()) -> MoveDestinations {
        var clock = Date(timeIntervalSince1970: 0)
        return MoveDestinations(defaults: defaults) {
            clock += 1
            return clock
        }
    }

    private func folder(_ name: String) -> URL {
        URL(fileURLWithPath: "/Users/a/\(name)", isDirectory: true)
    }

    @Test func theFolderAKindLastWentToLeadsThenTheOthersEachOnce() {
        let store = makeStore()
        #expect(store.folders(for: "public.png") == [])
        store.record(folder("Screens"), for: "public.png")
        store.record(folder("Invoices"), for: "com.adobe.pdf")
        store.record(folder("Art"), for: "public.png")
        store.record(folder("Invoices"), for: "public.png")
        store.record(folder("Taxes"), for: "com.adobe.pdf")

        #expect(store.folders(for: "public.png") == ["/Users/a/Invoices", "/Users/a/Art", "/Users/a/Screens", "/Users/a/Taxes"])
        #expect(store.folders(for: "com.adobe.pdf") == ["/Users/a/Taxes", "/Users/a/Invoices", "/Users/a/Art", "/Users/a/Screens"])
        #expect(store.folders(for: "public.mpeg-4") == ["/Users/a/Taxes", "/Users/a/Invoices", "/Users/a/Art", "/Users/a/Screens"], "a kind never moved gets them latest first")
    }

    @Test func aFolderUsedAgainIsKeptOnceForItsKind() {
        let store = makeStore()
        store.record(folder("Art"), for: "public.png")
        store.record(folder("Screens"), for: "public.png")
        store.record(folder("Art"), for: "public.png")
        #expect(store.entries.map(\.folder) == ["/Users/a/Art", "/Users/a/Screens"])
        #expect(store.entries.first?.used == Date(timeIntervalSince1970: 3))
    }

    @Test func onlyTheLatestMovesAreKeptAndTheyOutliveTheStore() {
        let defaults = MemoryDefaults()
        let store = makeStore(defaults)
        for number in 0 ..< MoveDestinations.limit + 5 {
            store.record(folder("F\(number)"), for: "public.png")
        }
        let kept = MoveDestinations(defaults: defaults).entries
        #expect(kept.count == MoveDestinations.limit)
        #expect(kept.first?.folder == "/Users/a/F\(MoveDestinations.limit + 4)" && kept.last?.folder == "/Users/a/F5")
    }

    @Test func aFolderThatIsGoneIsForgottenAndSoAreAllWithTheSearches() {
        let defaults = MemoryDefaults()
        let store = makeStore(defaults)
        store.record(folder("Art"), for: "public.png")
        store.record(folder("Art"), for: "com.adobe.pdf")
        store.record(folder("Screens"), for: "public.png")
        store.forget(folder("Art"))
        #expect(store.folders(for: "public.png") == ["/Users/a/Screens"])

        UsageStore(defaults: defaults, later: { _, _ in }).forgetQueries()
        #expect(store.entries.isEmpty)
        store.forget(folder("Screens"))
        #expect(defaults.object(forKey: MoveDestinations.defaultsKey) == nil, "nothing is written for nothing kept")
    }
}
