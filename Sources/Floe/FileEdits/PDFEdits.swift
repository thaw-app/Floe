//
//  PDFEdits.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import PDFKit
import UniformTypeIdentifiers

/// The edits of a PDF, each PDFKit's own.
nonisolated enum PDFEdits {
    static let fileExtension = "pdf"

    /// Whether a file's name says it is a PDF. Nothing is read from the disk.
    static func isPDF(_ file: URL) -> Bool {
        UTType(filenameExtension: file.pathExtension)?.conforms(to: .pdf) == true
    }

    /// A copy whose pictures are kept as JPEG at the size a screen shows them. Its pages, their text and what the
    /// document says about itself are as they were; its outline is not carried over.
    static func smaller(_ file: URL, into folder: URL) throws -> URL {
        let document = try open(file)
        // PDFKit writes a document it opened as it was, whatever the options: they apply to pages put into a new one.
        let copy = PDFDocument()
        for index in 0 ..< document.pageCount {
            guard let page = document.page(at: index)?.copy() as? PDFPage else { throw FileEditError.unreadable }
            copy.insert(page, at: index)
        }
        copy.documentAttributes = document.documentAttributes
        let output = folder.appendingPathComponent(FileEditOutput.smallerName(for: file)).appendingPathExtension(fileExtension)
        guard copy.write(to: output, withOptions: [.saveImagesAsJPEGOption: true, .optimizeImagesForScreenOption: true]) else {
            throw FileEditError.unwritable
        }
        return output
    }

    /// The text of every page, as a reading with no codes.
    static func reading(of file: URL) throws -> ScreenReading {
        try ScreenReading(text: (open(file).string ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// A PDF opened for an edit. One that is protected is left alone: a copy would lose its protection, or keep
    /// limits its owner set without saying which.
    private static func open(_ file: URL) throws -> PDFDocument {
        guard let document = PDFDocument(url: file) else { throw FileEditError.unreadable }
        guard !document.isEncrypted else { throw FileEditError.protected }
        return document
    }
}
