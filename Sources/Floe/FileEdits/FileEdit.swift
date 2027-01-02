//
//  FileEdit.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// A quick edit of a file. Each writes a new file beside the one it was asked to edit, which is left as it was.
nonisolated enum FileEdit: Hashable, Sendable {
    case smaller
    case convert(ImageEdits.Format)
    case resize(ImageEdits.Size)
    case removeBackground
    case extractSound
    case makeGIF

    /// Makes the edited file and answers with where it is and what it weighs. It is written in a folder of its
    /// own first, so a file is beside the original only once it is whole.
    @concurrent
    func run(on source: URL, fileManager: FileManager = .default) async throws -> FileEditResult {
        let before = try Self.measure(source, fileManager: fileManager).size
        let folder: URL
        do {
            folder = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: source, create: true)
        } catch {
            throw FileEditError.unwritable
        }
        defer { try? fileManager.removeItem(at: folder) }
        let written = try await write(source, into: folder)
        // Measured before the move, which changes neither: what is beside the original is not read again.
        let made = try Self.measure(written, fileManager: fileManager)
        if self == .smaller, made.size >= before {
            throw FileEditError.notSmaller
        }
        let output = try FileEditOutput.place(written, in: source.deletingLastPathComponent())
        return FileEditResult(output: output, before: before, after: made.size, modified: made.modified)
    }

    /// Writes the edited file into a folder, under the name it is to have beside the original.
    private func write(_ source: URL, into folder: URL) async throws -> URL {
        switch self {
        case .smaller:
            if PDFEdits.isPDF(source) {
                try PDFEdits.smaller(source, into: folder)
            } else if VideoEdits.isVideo(source) {
                try await VideoEdits.smaller(source, into: folder)
            } else {
                try ImageEdits.smaller(source, into: folder)
            }
        case let .convert(format): try ImageEdits.converted(source, to: format, into: folder)
        case let .resize(size): try ImageEdits.resized(source, to: size, into: folder)
        case .removeBackground: try await ImageEdits.withoutBackground(source, into: folder)
        case .extractSound: try await VideoEdits.sound(of: source, into: folder)
        case .makeGIF: try await VideoEdits.gif(of: source, into: folder)
        }
    }

    /// What is read in a file: a picture's text and codes, as Vision finds them, or the text of a PDF.
    @concurrent
    static func reading(of file: URL) async throws -> ScreenReading {
        try await PDFEdits.isPDF(file) ? PDFEdits.reading(of: file) : ImageEdits.reading(of: file)
    }

    /// A link is measured as the file it leads to, which is what an edit reads.
    private static func measure(_ file: URL, fileManager: FileManager) throws -> (size: Int, modified: Date?) {
        guard let attributes = try? fileManager.attributesOfItem(atPath: file.resolvingSymlinksInPath().path), let size = attributes[.size] as? NSNumber else {
            throw FileEditError.unreadable
        }
        return (size.intValue, attributes[.modificationDate] as? Date)
    }
}

/// The file an edit wrote, with the size of the original and its own.
nonisolated struct FileEditResult: Equatable, Sendable {
    let output: URL
    let before: Int
    let after: Int
    /// When the new file was last written, as its receipt needs it to tell later whether it was changed.
    var modified: Date?

    /// "4.2 MB → 1.1 MB".
    var sizes: String {
        let style = ByteCountFormatStyle(style: .file)
        return "\(Int64(before).formatted(style)) → \(Int64(after).formatted(style))"
    }
}

/// Why an edit wrote nothing.
nonisolated enum FileEditError: Error, Equatable {
    /// The file is gone, or is not what its name says.
    case unreadable
    /// A picture file that holds several pictures, such as an animation.
    case manyPictures
    /// Made smaller, it came out no smaller.
    case notSmaller
    /// It is already as small as the size asked for.
    case alreadySmall
    /// Nothing in the picture stands out from its background.
    case noSubject
    /// The new file could not be written beside the original.
    case unwritable
    /// A PDF with a password or with limits on what may be done with it.
    case protected
    /// A video with no sound to take out of it.
    case noSound
    /// A video too long to make a GIF of.
    case tooLong
    /// The edit stopped for a reason that is none of the others.
    case failed

    /// What the HUD says. `name` is the file that was to be edited.
    func message(for name: String) -> String {
        switch self {
        case .unreadable: String(localized: "Floe couldn't read \(name)", bundle: .floe, comment: "The placeholder is a file name.")
        case .manyPictures: String(localized: "\(name) holds more than one picture, and Floe edits only single ones", bundle: .floe, comment: "Shown for a picture file with several pictures in it, such as an animated GIF. The placeholder is a file name.")
        case .notSmaller: String(localized: "\(name) is already as small as Floe can make it", bundle: .floe, comment: "The placeholder is a file name.")
        case .alreadySmall: String(localized: "\(name) is already that small", bundle: .floe, comment: "Shown when a picture was to be resized to a size it is already under. The placeholder is a file name.")
        case .noSubject: String(localized: "Nothing in \(name) stands out from its background", bundle: .floe, comment: "Shown when the background of a picture was to be removed and no subject was found in it. The placeholder is a file name.")
        case .unwritable: String(localized: "Couldn't save a new file beside \(name)", bundle: .floe, comment: "The placeholder is a file name.")
        case .noSound: String(localized: "\(name) has no sound", bundle: .floe, comment: "Shown when the sound of a video was to be saved and the video is silent. The placeholder is a file name.")
        case .tooLong: String(localized: "\(name) is longer than \(Int(VideoEdits.gifLongest)) seconds, too long for a GIF", bundle: .floe, comment: "The first placeholder is a file name, the second a number of seconds, such as 30.")
        case .protected: String(localized: "\(name) is protected, and Floe leaves protected PDFs as they are", bundle: .floe, comment: "Shown for a PDF that has a password or limits on copying and printing. The placeholder is a file name.")
        case .failed: String(localized: "Floe couldn't edit \(name)", bundle: .floe, comment: "Shown when an edit of a file stopped and Floe has no better reason to give. The placeholder is a file name.")
        }
    }
}

/// Where an edited file goes: beside the original, under a name nothing else has.
nonisolated enum FileEditOutput {
    /// How many names are tried before giving up: the one asked for, then the same with a number.
    static let namesTried = 1000

    /// What a smaller copy of a file is called, without its extension.
    static func smallerName(for file: URL) -> String {
        String(localized: "\(file.deletingPathExtension().lastPathComponent) smaller", bundle: .floe, comment: "The name of a file Floe wrote: a smaller copy of the file the placeholder names.")
    }

    /// Moves a written file into a folder, keeping its name when that is free and numbering it when it is not.
    static func place(_ written: URL, in folder: URL) throws -> URL {
        do {
            return try move(written, into: folder)
        } catch {
            throw FileEditError.unwritable
        }
    }

    /// Moves a file or a folder into a folder of the same disk, under its own name when that is free and a numbered
    /// one when it is not. The move never replaces what is there: a name taken in the meantime is passed over like
    /// any other. Throws what the system said of the move that failed.
    static func move(_ item: URL, into folder: URL) throws(POSIXError) -> URL {
        let stem = item.deletingPathExtension().lastPathComponent
        let ending = item.pathExtension
        for number in 1 ... namesTried {
            let name = number == 1 ? stem : "\(stem) \(number)"
            let target = folder.appendingPathComponent(name).appendingPathExtension(ending)
            if renameatx_np(AT_FDCWD, item.path, AT_FDCWD, target.path, UInt32(RENAME_EXCL)) == 0 {
                return target
            }
            let code = errno
            guard code == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
        }
        throw POSIXError(.EEXIST)
    }
}
