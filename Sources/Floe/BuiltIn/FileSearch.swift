//
//  FileSearch.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import AsyncAlgorithms
import Combine
import UniformTypeIdentifiers

nonisolated struct FileResult: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    let displayPath: String
    let contentType: String?
    let lastUsed: Date?
    /// The offsets of the letters of the name that the query matched, when the index found the file.
    var matched: [Int] = []
    /// The type whose icon the row shows in place of the file's own, which is read from the file and, for a folder, from
    /// inside it. Set for a typed path's completions, whose entries Floe never looks into.
    var iconKind: String?
    /// The kind its actions are offered for, when it is known without reading the disk. Set for a link a typed path's
    /// listing did not follow: drawing the selected row does not follow it either, as it may lead to a share that
    /// stopped answering.
    var subjectKind: SubjectKind?
    var id: String {
        url.path
    }

    /// Whether it is a folder, as the search that found it says: nothing is read from the disk. A folder can be
    /// named like a file, so its name does not say.
    var isFolder: Bool {
        url.hasDirectoryPath || contentType == UTType.folder.identifier
    }

    /// Whether a search leaves a path out for being in a Library. iCloud Drive's folder is in one, but holds the person's files.
    static func isInLibrary(_ path: String, home: String) -> Bool {
        path.contains("/Library/") && (pathInsideICloudDrive(path, home: home) ?? "").isEmpty
    }

    /// The name of the folder the file is in, as a row shows it.
    func folderName(home: String = NSHomeDirectory()) -> String {
        let folder = url.deletingLastPathComponent()
        return Self.pathInsideICloudDrive(folder.path, home: home) == "" ? Self.iCloudDriveName : folder.lastPathComponent
    }

    /// A path as a row shows it: iCloud Drive by the name Finder gives it, and the home folder as a tilde.
    static func displayPath(of path: String, home: String) -> String {
        if let inside = pathInsideICloudDrive(path, home: home) {
            return iCloudDriveName + inside
        }
        return path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static var iCloudDriveName: String {
        String(localized: "iCloud Drive", bundle: .floe)
    }

    /// What follows iCloud Drive's folder in a path, empty for the folder itself; nil for a path outside it.
    /// The index names paths from the home folder's real path, which a link may hide.
    private static func pathInsideICloudDrive(_ path: String, home: String) -> String? {
        for base in [home, DirectoryWatcher.real(home)] {
            let folder = base + "/Library/Mobile Documents/com~apple~CloudDocs"
            if path == folder {
                return ""
            }
            if path.hasPrefix(folder + "/") {
                return String(path.dropFirst(folder.count))
            }
        }
        return nil
    }
}

final class FileSearch: ObservableObject {
    @Published private(set) var results: [FileResult] = []
    @Published private(set) var isSearching = false

    private var metadataQuery: NSMetadataQuery?
    /// Opens a found file. Tests pass their own: macOS shows an alert for a file that is not there.
    var opener: (URL) -> Void = { NSWorkspace.shared.openWithoutWaiting($0) }
    /// Queries wait here until typing pauses. Each carries the round it was typed in, so one that
    /// settles after `cancel()` is dropped.
    private let queries = AsyncStream.makeStream(of: (round: Int, text: String).self, bufferingPolicy: .bufferingNewest(1))
    private var round = 0
    private var settling: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    /// Whether what Spotlight has found so far is published while it is still gathering.
    private let publishesProgress: Bool
    /// Floe's own index of file names, which answers in place of Spotlight once it is switched on and built.
    private let index: FileIndexService
    private var answering: Task<Void, Never>?

    /// Whether only folders are found, for a file to be moved into one.
    private let foldersOnly: Bool

    init(publishesProgress: Bool = false, foldersOnly: Bool = false, index: FileIndexService = .shared) {
        self.publishesProgress = publishesProgress
        self.foldersOnly = foldersOnly
        self.index = index
        let stream = queries.stream
        settling = Task { @MainActor [weak self] in
            for await query in stream.debounce(for: .milliseconds(150)) {
                guard let self, query.round == round else { continue }
                start(query.text)
            }
        }
    }

    func search(_ query: String) {
        // Every edit moves the round on, the field emptied included, so a query still waiting for its pause is dropped
        // and an index answer to an earlier one does not land late over this one.
        round += 1
        answering?.cancel()
        guard Self.asksIndex(query, isOn: index.isOn) else {
            queries.continuation.yield((round, query))
            return
        }
        let asked = round
        answering = Task { [weak self, index, foldersOnly] in
            let files = await Self.files(matching: query, in: index, foldersOnly: foldersOnly)
            guard let self, asked == round else { return }
            guard let files else {
                // Not built yet, or switched off since: Spotlight answers as before.
                queries.continuation.yield((round, query))
                return
            }
            stopQuery()
            results = files
            isSearching = false
        }
    }

    /// Whether a query goes to Floe's index first. The recent files of an empty query are Spotlight's to know:
    /// the index holds names and no dates.
    static nonisolated func asksIndex(_ query: String, isOn: Bool) -> Bool {
        isOn && !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @concurrent
    private static nonisolated func files(matching query: String, in index: FileIndexService, foldersOnly: Bool) async -> [FileResult]? {
        index.files(matching: query, foldersOnly: foldersOnly)
    }

    func cancel() {
        round += 1
        answering?.cancel()
        stopQuery()
        results = []
        isSearching = false
    }

    func open(_ file: FileResult) {
        opener(file.url)
    }

    private func start(_ query: String) {
        stopQuery()
        isSearching = true
        let metadata = NSMetadataQuery()
        metadata.searchScopes = [NSMetadataQueryUserHomeScope]
        let named: NSPredicate
        if query.isEmpty {
            let weekAgo = Date().addingTimeInterval(-7 * 24 * 60 * 60)
            named = NSPredicate(format: "%K >= %@", "kMDItemLastUsedDate", weekAgo as NSDate)
        } else {
            named = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(query)*")
        }
        // A plain folder: a package, such as an app or a library of photos, is a folder on disk and a file to its owner.
        let isFolder = NSPredicate(format: "%K == %@", "kMDItemContentType", UTType.folder.identifier)
        metadata.predicate = foldersOnly ? NSCompoundPredicate(andPredicateWithSubpredicates: [named, isFolder]) : named
        metadata.sortDescriptors = [NSSortDescriptor(key: "kMDItemLastUsedDate", ascending: false)]
        let center = NotificationCenter.default
        observers = [
            center.addMainObserver(forName: .NSMetadataQueryDidFinishGathering, object: metadata) { [weak self] in self?.finish() },
            center.addMainObserver(forName: .NSMetadataQueryDidUpdate, object: metadata) { [weak self] in self?.finish() },
        ]
        if publishesProgress {
            observers.append(center.addMainObserver(forName: .NSMetadataQueryGatheringProgress, object: metadata) { [weak self] in
                self?.publishProgress()
            })
        }
        metadataQuery = metadata
        metadata.start()
    }

    private func finish() {
        guard let metadata = metadataQuery else { return }
        metadata.disableUpdates()
        results = Self.files(in: metadata)
        isSearching = false
        stopQuery()
    }

    private func publishProgress() {
        guard let metadata = metadataQuery else { return }
        metadata.disableUpdates()
        results = Self.files(in: metadata)
        metadata.enableUpdates()
    }

    /// The first files of a query that are worth showing. The query's updates must be off while this reads it.
    private static func files(in metadata: NSMetadataQuery) -> [FileResult] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var files: [FileResult] = []
        for item in metadata.results.prefix(50) {
            guard let metadataItem = item as? NSMetadataItem else { continue }
            let url: URL?
            if let direct = metadataItem.value(forAttribute: NSMetadataItemURLKey) as? URL {
                url = direct
            } else if let path = metadataItem.value(forAttribute: NSMetadataItemPathKey) as? String {
                url = URL(fileURLWithPath: path)
            } else {
                continue
            }
            guard let fileURL = url else { continue }
            let path = fileURL.path
            if FileResult.isInLibrary(path, home: home) {
                continue
            }
            if fileURL.pathComponents.contains(where: { $0.hasPrefix(".") }) {
                continue
            }
            // Apps already have their own scope.
            if fileURL.lastPathComponent.hasSuffix(".app") {
                continue
            }
            let folder = fileURL.deletingLastPathComponent().path
            let displayPath = FileResult.displayPath(of: folder, home: home)
            files.append(FileResult(
                url: fileURL,
                name: (metadataItem.value(forAttribute: NSMetadataItemFSNameKey) as? String) ?? fileURL.lastPathComponent,
                displayPath: displayPath,
                contentType: metadataItem.value(forAttribute: "kMDItemContentType") as? String,
                lastUsed: metadataItem.value(forAttribute: "kMDItemLastUsedDate") as? Date
            ))
        }
        return files
    }

    private func stopQuery() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        metadataQuery?.stop()
        metadataQuery = nil
    }

    isolated deinit {
        answering?.cancel()
        settling?.cancel()
        queries.continuation.finish()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        metadataQuery?.stop()
    }
}
