//
//  MoveToFolderScope.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import UniformTypeIdentifiers

/// A folder a file can be moved into, as a row of the search.
nonisolated struct MoveTarget: Equatable, Sendable {
    /// What is moved.
    let file: URL
    let folder: FileResult
}

/// "move to invoices": the folders a file can go into, once Move to Folder has named the file. With no file
/// waiting the words are a search like any other.
final class MoveToFolderScope: SearchScope {
    nonisolated static let word = "move to"

    let keyword = MoveToFolderScope.word
    let emptyTitle = String(localized: "No folders match", bundle: .floe)

    private let moving: () -> URL?
    /// The folders files were moved to before, the ones for a kind of file first.
    private let recent: (_ kind: String) -> [String]
    private let home: String
    private let found: FileSearchScope

    init(moving: @escaping () -> URL?, recent: @escaping (String) -> [String], home: String = NSHomeDirectory(), index: FileIndexService = .shared) {
        self.moving = moving
        self.recent = recent
        self.home = home
        found = FileSearchScope(index: index, foldersOnly: true)
    }

    var title: String {
        guard let file = moving() else {
            return String(localized: "Move to Folder", bundle: .floe, comment: "The title of a list of folders a file can be moved into.")
        }
        return String(localized: "Move \(file.lastPathComponent) to", bundle: .floe, comment: "The title of a list of folders. The placeholder is the name of the file that is moved into the one chosen.")
    }

    func text(in context: SearchContext) -> String? {
        moving() == nil ? nil : context.text(afterOrWithSpace: keyword)
    }

    func results(for text: String, context _: SearchContext) -> [RootItem] {
        guard let file = moving() else { return [] }
        return known(for: file, matching: text).map { .moveTarget(MoveTarget(file: file, folder: $0)) }
    }

    func updates(for text: String, context: SearchContext) -> AsyncStream<[RootItem]>? {
        guard let file = moving(), !text.isEmpty, let batches = found.updates(for: text, context: context) else { return nil }
        let first = known(for: file, matching: text)
        let (stream, continuation) = AsyncStream.makeStream(of: [RootItem].self, bufferingPolicy: .bufferingNewest(1))
        let following = Task {
            for await batch in batches {
                let folders = batch.compactMap { if case let .file(folder) = $0 { folder } else { nil } }
                continuation.yield(Self.targets(for: file, first: first, then: folders))
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in following.cancel() }
        return stream
    }

    /// The folders known without a search: the ones files went to before, then the home folder's own. All of them
    /// for no text, else the ones whose name has it. Nothing is read from the disk.
    private func known(for file: URL, matching text: String) -> [FileResult] {
        let standard = Self.standardFolders.map { home + "/" + $0 }
        let folders = (recent(FileMove.kind(of: file)) + standard).uniqued().map { Self.row(for: $0, home: home) }
        let named = text.isEmpty ? folders : folders.filter { $0.name.localizedStandardContains(text) }
        return named.filter { Self.canHold(file, $0.url) }
    }

    /// The folders of a home folder a file is most often filed in, by the names they have on disk.
    static let standardFolders = ["Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music"]

    /// The rows of a search: the known folders, then the found ones that are not among them.
    static func targets(for file: URL, first: [FileResult], then found: [FileResult]) -> [RootItem] {
        let known = Set(first.map(\.url.path))
        let others = found.filter { !known.contains($0.url.path) && canHold(file, $0.url) }
        return (first + others).map { .moveTarget(MoveTarget(file: file, folder: $0)) }
    }

    /// Whether a file can be moved into a folder, going by the paths: not the folder it is in, and for a folder not
    /// itself or one inside it.
    static func canHold(_ file: URL, _ folder: URL) -> Bool {
        let item = file.standardizedFileURL.path
        let target = folder.standardizedFileURL.path
        return target != file.deletingLastPathComponent().standardizedFileURL.path && target != item && !target.hasPrefix(item + "/")
    }

    /// A folder as a row shows it, with the icon every folder has: its own would be read from inside it.
    static func row(for path: String, home: String) -> FileResult {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        return FileResult(
            url: url,
            name: url.lastPathComponent,
            displayPath: FileResult.displayPath(of: url.deletingLastPathComponent().path, home: home),
            contentType: UTType.folder.identifier,
            lastUsed: nil,
            iconKind: UTType.folder.identifier
        )
    }
}
