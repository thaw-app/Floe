//
//  FileEditActionsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CoreGraphics
@testable import Floe
import FloeRust
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import Vision

@MainActor
struct FileEditActionsTests {
    /// What a host was asked for, in the order it was asked.
    private final class Asked {
        var said: [String] = []
        var dismissals = 0
        var receipts: [Receipt] = []
        var used: [ActionID] = []
        var edits: [FileEdit] = []
        var lastUsed: [ActionID: Date] = [:]
    }

    private func host(_ asked: Asked, edit: @escaping (FileEdit, URL) async throws -> FileEditResult = { _, _ in throw FileEditError.unreadable }) -> ActionHost {
        ActionHost(
            showHUD: { asked.said.append($0) },
            dismiss: { asked.dismissals += 1 },
            record: { asked.receipts.append($0) },
            used: { asked.used.append($0) },
            lastUsed: { asked.lastUsed[$0] },
            edit: {
                asked.edits.append($0)
                return try await edit($0, $1)
            }
        )
    }

    private func titles(_ actions: [ItemAction?]) -> [String] {
        actions.map { $0?.title ?? "-" }
    }

    @Test func aPictureHasTheEditsAndAnotherFileHasNone() {
        let asked = Asked()
        let rows = FileEditActions.actions(for: URL(fileURLWithPath: "/tmp/Shot.png"), host: host(asked))
        #expect(rows.map(\.title) == ["Make Smaller", "Convert To", "Resize", "Remove Background", "Copy Text"])
        #expect(rows.map(\.id) == [.makeSmaller, .convert, .resize, .removeBackground, .copyText])
        #expect(rows[1].children.map(\.title) == ["JPEG", "HEIC", "TIFF"])
        #expect(rows[2].children.map(\.title) == ["50%", "25%", "1920 px", "1280 px", "640 px"])
        #expect(FileEditActions.actions(for: URL(fileURLWithPath: "/tmp/notes.txt"), host: host(asked)).isEmpty)
        #expect(FileEditActions.actions(for: URL(fileURLWithPath: "/tmp/Folder"), host: host(asked)).isEmpty)
    }

    @Test func aFolderNamedLikeAPictureHasNoEdits() {
        let asked = Asked()
        let album = URL(fileURLWithPath: "/tmp/floe-no-such-album.png", isDirectory: true)
        #expect(!titles(FileActions.actions(for: album, isFolder: true, host: host(asked))).contains("Make Smaller"))
        #expect(titles(FileActions.actions(for: album, host: host(asked))).contains("Make Smaller"), "its name alone says picture")

        // The index says a hit is a folder in its address, and Spotlight in its type.
        let hit = FileIndex.Hit(path: "/Users/floe/Album.png", isFolder: true, score: 1, matched: [])
        #expect(FileIndexService.result(for: hit, home: "/Users/floe")?.isFolder == true)
        let file = URL(fileURLWithPath: "/Users/floe/Album.png", isDirectory: false)
        #expect(FileResult(url: file, name: "Album.png", displayPath: "~", contentType: UTType.folder.identifier, lastUsed: nil).isFolder)
        #expect(!FileResult(url: file, name: "Album.png", displayPath: "~", contentType: UTType.png.identifier, lastUsed: nil).isFolder)
    }

    @Test func theEditsHaveAGroupOfTheirOwnInAFilesMenu() {
        let asked = Asked()
        let picture = titles(FileActions.actions(for: URL(fileURLWithPath: "/tmp/floe-no-such-shot.png"), host: host(asked)))
        #expect(picture.contains(["Get Info", "-", "Make Smaller", "Convert To", "Resize", "Remove Background", "Copy Text", "-", "Copy Path"]))
        let text = titles(FileActions.actions(for: URL(fileURLWithPath: "/tmp/floe-no-such-notes.txt"), host: host(asked)))
        #expect(text.contains(["Get Info", "-", "Copy Path"]))
    }

    @Test func theEditUsedLastComesFirstAndTheRestKeepTheirOrder() {
        let asked = Asked()
        let file = URL(fileURLWithPath: "/tmp/Shot.png")
        asked.lastUsed = [.resize: Date(timeIntervalSince1970: 100), .removeBackground: Date(timeIntervalSince1970: 200)]
        #expect(FileEditActions.actions(for: file, host: host(asked)).map(\.id) == [.removeBackground, .makeSmaller, .convert, .resize, .copyText])
        asked.lastUsed[.resize] = Date(timeIntervalSince1970: 300)
        #expect(FileEditActions.actions(for: file, host: host(asked)).map(\.id) == [.resize, .makeSmaller, .convert, .removeBackground, .copyText])
    }

    @Test func anEditLeavesThePanelSaysTheSizesAndKeepsAReceiptThatUndoesIt() async throws {
        let folder = try PictureFolder()
        let shot = try folder.write("Shot.png", as: .png)
        let asked = Asked()
        let host = host(asked) { try await $0.run(on: $1) }
        let row = try #require(FileEditActions.actions(for: shot, host: host).first { $0.id == .makeSmaller })

        row.run()
        #expect(asked.dismissals == 1 && asked.used == [.makeSmaller], "the panel goes before the work is done")
        await FileEditActions.start(.convert(.tiff), as: .convert, on: shot, host: host).value
        try await waitUntil { asked.receipts.count == 2 }

        #expect(asked.edits == [.smaller, .convert(.tiff)])
        #expect(asked.used == [.makeSmaller, .convert], "a format is used as its submenu's row")
        let receipt = try #require(asked.receipts.first { $0.subject == "Shot smaller.jpg" })
        #expect(receipt.kind == .fileEdit && receipt.canUndo)
        #expect(receipt.title == "Made Shot smaller.jpg")
        #expect(receipt.detail.contains("From Shot.png, "))
        #expect(asked.said.contains { $0.hasPrefix("Made Shot smaller.jpg, ") && $0.contains(" → ") })
        #expect(ReceiptRows.undoTitle(for: receipt) == "Move to Trash")
        #expect(receipt.label(now: receipt.date).hasSuffix("can be moved to the Trash"))

        var trashed: [URL] = []
        let outcome = ReceiptUndo.undo(receipt, trash: { file in
            trashed.append(file)
            return Receipt(date: Date(), kind: .trash, subject: file.lastPathComponent, detail: "")
        })
        #expect(trashed.map(\.lastPathComponent) == ["Shot smaller.jpg"])
        #expect(ReceiptUndo.message(for: outcome, subject: receipt.subject, kind: receipt.kind) == "Moved Shot smaller.jpg to the Trash")
    }

    @Test func anEditedFileChangedSinceIsNotTakenBack() async throws {
        let folder = try PictureFolder()
        let shot = try folder.write("Shot.png", as: .png)
        let result = try await FileEdit.convert(.jpeg).run(on: shot)
        let receipt = Receipt.edited(result, from: "Shot.png")
        try Data("drawn over".utf8).write(to: result.output)

        let outcome = ReceiptUndo.undo(receipt, trash: { _ in
            Issue.record("a changed file is left where it is")
            return Receipt(date: Date(), kind: .trash, subject: "", detail: "")
        })
        #expect(outcome == .changed)
        var undone = receipt
        undone.undone = Date()
        #expect(undone.label(now: receipt.date).hasSuffix("moved to the Trash"))
        #expect(undone.text.contains("Moved to the Trash "))
    }

    @Test func anEditThatWritesNothingSaysWhyAndKeepsNoReceipt() async {
        let asked = Asked()
        let file = URL(fileURLWithPath: "/tmp/Shot.png")
        await FileEditActions.start(.smaller, as: .makeSmaller, on: file, host: host(asked) { _, _ in throw FileEditError.notSmaller }).value
        await FileEditActions.start(.smaller, as: .makeSmaller, on: file, host: host(asked) { _, _ in throw FileEditError.unwritable }).value
        // An error that is not Floe's own may have come of anything, so it is not said to be the writing.
        await FileEditActions.start(.smaller, as: .makeSmaller, on: file, host: host(asked) { _, _ in throw CancellationError() }).value
        #expect(asked.said == ["Shot.png is already as small as Floe can make it", "Couldn't save a new file beside Shot.png", "Floe couldn't edit Shot.png"])
        #expect(asked.receipts.isEmpty)
    }

    @Test func theTextOfAPictureIsCopiedAndACodeBeforeTheTextAroundIt() async {
        let asked = Asked()
        let file = URL(fileURLWithPath: "/tmp/Shot.png")
        var copied: [String] = []
        var host = host(asked)
        host.read = { _ in ScreenReading(codes: [], text: "Total 42") }
        await FileEditActions.copyText(in: file, host: host) { copied.append($0) }.value
        host.read = { _ in ScreenReading(codes: ["https://example.com"], text: "Scan me") }
        await FileEditActions.copyText(in: file, host: host) { copied.append($0) }.value
        host.read = { _ in ScreenReading() }
        await FileEditActions.copyText(in: file, host: host) { copied.append($0) }.value
        host.read = { _ in throw FileEditError.unreadable }
        await FileEditActions.copyText(in: file, host: host) { copied.append($0) }.value
        // Nothing is written when text is copied, so an error that is not Floe's own is not said to be a save.
        host.read = { _ in throw CocoaError(.fileReadNoPermission) }
        await FileEditActions.copyText(in: file, host: host) { copied.append($0) }.value

        #expect(copied == ["Total 42", "https://example.com"])
        #expect(asked.said == ["Copied the text", "Copied what the code says", "No text was found there", "Floe couldn't read Shot.png", "Floe couldn't read Shot.png"])
        #expect(asked.used == Array(repeating: .copyText, count: 5) && asked.dismissals == 5)
    }

    @Test func aCodeInAPictureFileIsRead() async throws {
        let folder = try PictureFolder()
        let file = folder.url.appendingPathComponent("Code.png")
        try #require(ScreenTools.qrCode(for: "https://example.com/floe").flatMap(ScreenTools.png)).write(to: file)
        let reading = try await ImageEdits.reading(of: file)
        #expect(reading.codes == ["https://example.com/floe"])
    }

    @Test func aSubjectIsLeftOnNothingInAPNGOfTheSameSize() async throws {
        // One of the account pictures macOS comes with: a penguin, which Vision takes for the subject.
        let picture = URL(fileURLWithPath: "/Library/User Pictures/Animals/Penguin.heic")
        guard FileManager.default.fileExists(atPath: picture.path) else {
            try Test.cancel("This Mac has no picture with a subject to try")
        }
        let folder = try PictureFolder()
        let photo = folder.url.appendingPathComponent("Photo.heic")
        // The picture is a link into the system, so what it leads to is copied.
        try FileManager.default.copyItem(at: picture.resolvingSymlinksInPath(), to: photo)
        let size = try #require(PictureFolder.size(of: photo))
        // Vision has no subject model on some machines, such as the virtual ones CI runs on; there is nothing to check there.
        guard await Self.visionFindsASubject(in: photo) else {
            try Test.cancel("Vision finds no subject on this machine")
        }
        let result = try await FileEdit.removeBackground.run(on: photo)
        #expect(result.output.lastPathComponent == "Photo no background.png")
        let made = try #require(PictureFolder.size(of: result.output))
        #expect(made.width == size.width && made.height == size.height && made.type == "public.png")
        let alphas = try Self.alphas(of: result.output)
        #expect(alphas.contains(0), "the background shows what is behind it")
        #expect(alphas.contains(255), "the subject does not")
        #expect(folder.names == ["Photo no background.png", "Photo.heic"])
    }

    /// Whether Vision itself finds a subject in a picture, asked off the main thread as Floe asks it.
    @concurrent
    private static func visionFindsASubject(in file: URL) async -> Bool {
        let found = try? await ImageRequestHandler(file).perform(GenerateForegroundInstanceMaskRequest())
        return found?.allInstances.isEmpty == false
    }

    /// How see-through each pixel of a picture file is, from 0 for wholly to 255 for not at all.
    private static func alphas(of file: URL) throws -> Set<UInt8> {
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let context = try #require(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try #require(context.data).bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        return Set(stride(from: 3, to: image.width * image.height * 4, by: 4).map { pixels[$0] })
    }

    private func waitUntil(_ done: () -> Bool) async throws {
        for _ in 0 ..< 500 where !done() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(done())
    }
}

@MainActor
struct FileEditWiringTests {
    private func model(in folder: URL) -> LauncherModel {
        let defaults = MemoryDefaults()
        let model = LauncherModel(settings: AppSettings(defaults: defaults), usage: UsageStore(defaults: defaults), snapshot: CatalogSnapshot(apps: [], commands: []))
        model.features.receipts.store = ReceiptStore(file: folder.appendingPathComponent("Receipts.json"))
        return model
    }

    @Test func aViewThatListsFilesKeepsReceiptsAndRemembersTheEditUsed() throws {
        let folder = try PictureFolder()
        let model = model(in: folder.url)
        let host = model.modeHost { /* Nothing to close. */ }.actionHost(preferredApps: [])
        #expect(host.lastUsed(.resize) == nil)

        host.used(.resize)
        host.record(Receipt(date: Date(), kind: .fileEdit, subject: "Shot 200px.png", detail: ""))

        #expect(host.lastUsed(.resize) != nil)
        #expect(host.lastUsed(.makeSmaller) == nil)
        #expect(model.features.receipts.store.all.map(\.subject) == ["Shot 200px.png"])
        #expect(host.search != nil)
    }

    @Test func theEditUsedLastLeadsThePicturesMenuInTheRootSearch() {
        let defaults = MemoryDefaults()
        let usage = UsageStore(defaults: defaults)
        let model = LauncherModel(settings: AppSettings(defaults: defaults), usage: usage, snapshot: CatalogSnapshot(apps: [], commands: []))
        let url = URL(fileURLWithPath: "/tmp/floe-wiring-no-such-shot.png")
        let item = RootItem.file(FileResult(url: url, name: url.lastPathComponent, displayPath: "/tmp", contentType: nil, lastUsed: nil, subjectKind: .file))
        let edits: Set<ActionID> = [.makeSmaller, .convert, .resize, .removeBackground, .copyText]
        let listed = { model.floeActions(for: item).compactMap { $0?.id }.filter(edits.contains) }
        #expect(listed() == [.makeSmaller, .convert, .resize, .removeBackground, .copyText])

        usage.recordUse(of: ActionID.removeBackground.rawValue)

        #expect(listed() == [.removeBackground, .makeSmaller, .convert, .resize, .copyText])
    }
}
