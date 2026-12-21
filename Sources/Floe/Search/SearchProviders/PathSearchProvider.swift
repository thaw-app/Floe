//
//  PathSearchProvider.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import UniformTypeIdentifiers

/// `~/Desk`: the entries of the folder a typed path is in whose name starts as typed, the ones opened most first. They
/// follow the typed path's own row under Paths, and wait on the folder's listing (see `PathListing`).
struct PathSearchProvider: SearchProvider, Sendable {
    var home: @Sendable () -> String = { FileManager.default.homeDirectoryForCurrentUser.path }
    /// How a row names its folder, worked out once for all the rows shown.
    var displayPath: @Sendable (String, String) -> String = { FileResult.displayPath(of: $0, home: $1) }
    /// What is at a path, as the typed path's own row finds it.
    var kind: @Sendable (String) -> TypedPath.Kind? = TypedPath.kindOnDisk

    /// The most entries listed, so the rest of the results are not pushed out of sight.
    static let limit = 8

    static var section: String {
        String(localized: "Paths", bundle: .floe, comment: "The title over the files and folders that complete a typed path.")
    }

    func contribution(for context: SearchContext) -> SearchContribution {
        // A listing for text typed past is not shown: its rows would not match what is in the field.
        guard let listing = context.pathListing, listing.query == context.trimmed, !TypedLocationSearchProvider.keepsTheTop(context)
        else { return SearchContribution() }
        switch listing.state {
        case let .needsAccess(area, refused):
            return SearchContribution(pinned: [RootResult(item: .pathAccess(area, refused: refused), section: Self.section)])
        case let .entries(entries):
            let home = home()
            let now = Date()
            let base = listing.folder == "/" ? "" : listing.folder
            let isTyped = { (entry: PathCompletion.Entry) in
                listing.caseSensitive ? entry.name == listing.rest : entry.name.caseInsensitiveCompare(listing.rest) == .orderedSame
            }
            // The typed path's own row is already there, above, unless the path leads nowhere, as a link whose target
            // is gone does: its completion stays, with its actions.
            let typedRow = entries.contains(where: isTyped) && TypedPath.file(for: context.pathQuery ?? context.trimmed, home: home, kind: kind) != nil
            let candidates = typedRow ? entries.filter { !isTyped($0) } : entries
            // Only the rows shown are made: a folder may hold thousands of entries.
            let found = PathCompletion.matches(candidates, rest: listing.rest, showsHidden: context.showsHiddenFiles, score: { score($0, path: base + "/" + $0.name, context: context, now: now) }, limit: Self.limit)
            let shown = displayPath(listing.folder, home)
            return SearchContribution(pinned: found.map { RootResult(item: .file(row(for: $0, in: listing.folder, shown: shown)), section: Self.section) })
        }
    }

    /// Floe's own use decides; Spotlight's, use elsewhere, only orders entries Floe used as much. In an order the
    /// user chose, every entry ranks alike, so the listing's order stands.
    private struct Rank: Comparable {
        let used: Double
        let elsewhere: Double

        static func < (lhs: Rank, rhs: Rank) -> Bool {
            (lhs.used, lhs.elsewhere) < (rhs.used, rhs.elsewhere)
        }
    }

    private func score(_ entry: PathCompletion.Entry, path: String, context: SearchContext, now: Date) -> Rank {
        guard context.pathSort == .used else { return Rank(used: 0, elsewhere: 0) }
        return Rank(used: context.frecency("file:" + path), elsewhere: entry.lastUsed.map { Ranking.frecency(count: 1, age: now.timeIntervalSince($0)) } ?? 0)
    }

    private func row(for entry: PathCompletion.Entry, in folder: String, shown: String) -> FileResult {
        let url = URL(filePath: folder, directoryHint: .isDirectory).appending(path: entry.name, directoryHint: entry.isFolder ? .isDirectory : .notDirectory)
        var row = FileResult(url: url, name: entry.name, displayPath: shown, contentType: nil, lastUsed: entry.lastUsed)
        row.iconKind = switch entry.kind {
        case .folder: UTType.folder.identifier
        // A link Floe did not follow shows as a link: what it leads to is not known.
        case .unknown: UTType.symbolicLink.identifier
        case .file: (UTType(filenameExtension: url.pathExtension) ?? .data).identifier
        }
        // Its actions are a file's, as its row is: following the link to tell would read where it leads.
        if entry.kind == .unknown {
            row.subjectKind = .file
        }
        return row
    }
}
