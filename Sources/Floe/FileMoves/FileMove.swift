//
//  FileMove.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import UniformTypeIdentifiers

/// A file moved into another folder, with what its receipt needs to put it back.
nonisolated struct FileMoveResult: Equatable, Sendable {
    /// Where it was.
    let source: URL
    /// Where it is, under a numbered name when its own was taken there.
    let moved: URL
    /// The folder it was in, with every link resolved.
    let folder: String
}

/// Why a file stayed where it was.
nonisolated enum FileMoveError: Error, Equatable {
    /// The file is not there any more.
    case missing
    /// The folder is not there any more.
    case noFolder
    case sameFolder
    /// A folder cannot go into itself or into a folder inside it.
    case intoItself
    /// The folder is on another disk. A move there is a copy, which a receipt could not take back the same way.
    case otherDisk
    case notAllowed
    case failed

    init(_ code: POSIXErrorCode) {
        self = switch code {
        case .EXDEV: .otherDisk
        case .ENOENT: .missing
        case .EINVAL: .intoItself
        case .EACCES, .EPERM, .EROFS: .notAllowed
        default: .failed
        }
    }

    /// What the HUD says. The placeholders are the file's name and the folder's.
    func message(for name: String, folder: String) -> String {
        switch self {
        case .missing: String(localized: "\(name) is no longer there", bundle: .floe, comment: "Shown when a file was to be moved and is gone. The placeholder is a file name.")
        case .noFolder: String(localized: "The folder \(folder) is no longer there", bundle: .floe, comment: "Shown when a file was to be moved into a folder that is gone. The placeholder is a folder's name.")
        case .sameFolder: String(localized: "\(name) is already in \(folder)", bundle: .floe, comment: "The first placeholder is a file name, the second the name of the folder it is in.")
        case .intoItself: String(localized: "\(name) cannot be moved into itself", bundle: .floe, comment: "The placeholder is the name of a folder.")
        case .otherDisk: String(localized: "\(folder) is on another disk, and Floe moves files only within one", bundle: .floe, comment: "The placeholder is a folder's name.")
        case .notAllowed: String(localized: "Floe may not move \(name) to \(folder)", bundle: .floe, comment: "Shown when macOS refuses the move. The first placeholder is a file name, the second a folder's name.")
        case .failed: String(localized: "\(name) was not moved", bundle: .floe, comment: "The placeholder is a file name.")
        }
    }
}

/// Moving a file or a folder into another folder of the same disk, never over what is there.
nonisolated enum FileMove {
    /// What kind a file is, for remembering where its kind goes: its type, so jpg and jpeg are one. Read from the
    /// name alone, and empty for a name with no ending.
    static func kind(of file: URL) -> String {
        let ending = file.pathExtension.lowercased()
        return UTType(filenameExtension: ending)?.identifier ?? ending
    }

    @concurrent
    static func move(_ file: URL, to folder: URL) async throws -> FileMoveResult {
        guard let from = ReceiptStore.resolvedPath(file.deletingLastPathComponent().path) else { throw FileMoveError.missing }
        guard let into = ReceiptStore.resolvedPath(folder.path) else { throw FileMoveError.noFolder }
        guard from != into else { throw FileMoveError.sameFolder }
        do {
            let moved = try FileEditOutput.move(file, into: URL(fileURLWithPath: into, isDirectory: true))
            return FileMoveResult(source: file, moved: moved, folder: from)
        } catch {
            throw FileMoveError(error.code)
        }
    }
}

extension Receipt {
    /// The receipt of a file moved into another folder, which puts it back under the name it had.
    nonisolated static func moved(_ result: FileMoveResult, now: Date = Date()) -> Receipt {
        let from = (result.source.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        let place = (result.moved.path as NSString).abbreviatingWithTildeInPath
        let detail = String(localized: "From \(from) to \(place)", bundle: .floe, comment: "In the receipt of a moved file. The first placeholder is the folder it was in, the second where it is now, as paths.")
        var receipt = Receipt(date: now, kind: .fileMove, subject: result.source.lastPathComponent, detail: detail, original: result.source.path, trashed: result.moved.path)
        receipt.folder = result.folder
        return receipt
    }
}
