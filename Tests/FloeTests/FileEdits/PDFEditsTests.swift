//
//  PDFEditsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import PDFKit
import Testing

extension PictureFolder {
    /// Writes a PDF with a line of text on each page, and a picture with detail in every pixel when asked for one.
    @discardableResult
    func writePDF(_ name: String, pages: [String], picture: Bool = false) throws -> URL {
        let file = url.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(file as CFURL, mediaBox: &box, nil))
        let image = try picture ? Self.drawing(width: 900, height: 900) : nil
        for text in pages {
            context.beginPDFPage(nil)
            if let image {
                context.draw(image, in: CGRect(x: 56, y: 200, width: 500, height: 500))
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (text as NSString).draw(at: NSPoint(x: 56, y: 100), withAttributes: [.font: NSFont.systemFont(ofSize: 24)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return file
    }
}

@MainActor
struct PDFEditsTests {
    @Test func aPDFIsKnownByItsName() {
        #expect(PDFEdits.isPDF(URL(fileURLWithPath: "/tmp/Report.PDF")))
        #expect(!PDFEdits.isPDF(URL(fileURLWithPath: "/tmp/Report.png")))
        #expect(!PDFEdits.isPDF(URL(fileURLWithPath: "/tmp/Report")))
    }

    @Test func madeSmallerAPDFKeepsItsPagesAndItsTextAndTheOriginalIsLeftAsItWas() async throws {
        let folder = try PictureFolder()
        let report = try folder.writePDF("Report.pdf", pages: ["First page", "Second page"], picture: true)
        let original = try Data(contentsOf: report)

        let result = try await FileEdit.smaller.run(on: report)

        #expect(result.output.lastPathComponent == "Report smaller.pdf")
        #expect(result.before == original.count && result.after < result.before)
        #expect(try Data(contentsOf: report) == original)
        let made = try #require(PDFDocument(url: result.output))
        #expect(made.pageCount == 2)
        #expect(made.string?.contains("Second page") == true)
        #expect(folder.names == ["Report smaller.pdf", "Report.pdf"])
    }

    @Test func aPDFThatComesOutNoSmallerIsNotWritten() async throws {
        let folder = try PictureFolder()
        let note = try folder.writePDF("Note.pdf", pages: ["Only text"])

        await #expect(throws: FileEditError.notSmaller) { try await FileEdit.smaller.run(on: note) }
        #expect(folder.names == ["Note.pdf"])
    }

    @Test func theTextOfEveryPageIsRead() async throws {
        let folder = try PictureFolder()
        let report = try folder.writePDF("Report.pdf", pages: ["First page", "Second page"])
        let blank = try folder.writePDF("Blank.pdf", pages: [""])

        let reading = try await FileEdit.reading(of: report)

        #expect(reading.codes.isEmpty)
        #expect(reading.text.contains("First page") && reading.text.contains("Second page"))
        #expect(reading.text == reading.text.trimmingCharacters(in: .whitespacesAndNewlines))
        #expect(try await FileEdit.reading(of: blank) == ScreenReading(), "a page with no text is one with nothing to copy")
    }

    @Test func aProtectedPDFIsLeftAsItIs() async throws {
        let folder = try PictureFolder()
        let open = try folder.writePDF("Open.pdf", pages: ["Secret"], picture: true)
        let locked = folder.url.appendingPathComponent("Locked.pdf")
        #expect(try #require(PDFDocument(url: open)).write(to: locked, withOptions: [.ownerPasswordOption: "owner", .userPasswordOption: "user"]))

        await #expect(throws: FileEditError.protected) { try await FileEdit.smaller.run(on: locked) }
        await #expect(throws: FileEditError.protected) { try await FileEdit.reading(of: locked) }
        #expect(folder.names == ["Locked.pdf", "Open.pdf"])
        #expect(FileEditError.protected.message(for: "Locked.pdf") == "Locked.pdf is protected, and Floe leaves protected PDFs as they are")
    }

    @Test func aFileThatIsNoPDFIsNotRead() async throws {
        let folder = try PictureFolder()
        let fake = folder.url.appendingPathComponent("Fake.pdf")
        try Data("not a PDF".utf8).write(to: fake)

        await #expect(throws: FileEditError.unreadable) { try await FileEdit.smaller.run(on: fake) }
        await #expect(throws: FileEditError.unreadable) { try await FileEdit.reading(of: fake) }
    }

    @Test func aPDFHasItsOwnEdits() {
        let host = ActionHost(showHUD: { _ in }, dismiss: {})
        let rows = FileEditActions.actions(for: URL(fileURLWithPath: "/tmp/Report.pdf"), host: host)
        #expect(rows.map(\.title) == ["Make Smaller", "Copy Text"])
        #expect(rows.map(\.id) == [.makeSmaller, .copyText])
    }
}
