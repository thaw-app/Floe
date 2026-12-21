//
//  ClipboardHistory.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import AppKit
import ApplicationServices
import Combine

/// One saved clipboard item: text, a link, an image or a set of files.
nonisolated struct ClipboardEntry: Identifiable, Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case text, link, image, file

        /// The kind the history's filter goes to next: each one in turn after every kind, then every kind again.
        static func next(after kind: Kind?) -> Kind? {
            guard let kind else { return allCases.first }
            return allCases.firstIndex(of: kind).flatMap { allCases.indices.contains($0 + 1) ? allCases[$0 + 1] : nil }
        }
    }

    var id: UUID
    var kind: Kind
    var text: String?
    var filePaths: [String]?
    var imageFile: String?
    /// For an image copied as a file: the file as it was then, so a paste offers it only while it is the same file.
    var fileStamp: String?
    var date: Date
    var pinned: Bool
    var sourceApp: String?
    /// The copy as it was formatted, when it was: a pasteboard type to the file that holds it.
    var formats: [String: String]?
    /// For an image: the text in it, empty when it has none. Nil until it has been read.
    var recognizedText: String?
    /// The bundle identifier of the app in front when it was copied. Nil for a copy saved by an earlier Floe.
    var sourceBundleID: String?

    /// The files Quick Look can show for this copy: those copied, or the file an image was copied as, that are
    /// still there. A copied image itself is not written out for it: the history keeps it sealed.
    func quickLookFiles(exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> [URL] {
        guard namesQuickLookFiles else { return [] }
        return (filePaths ?? []).filter(exists).map { URL(fileURLWithPath: $0) }
    }

    /// Whether the copy names files for Quick Look, without looking at the disk, which may be a slow network drive.
    var namesQuickLookFiles: Bool {
        (kind == .file || kind == .image) && !(filePaths ?? []).isEmpty
    }

    /// Every file in the clipboard folder this entry owns.
    var fileNames: [String] {
        (imageFile.map { [$0] } ?? []) + (formats.map { Array($0.values) } ?? [])
    }

    /// Whether the other entry is the same copy, for merging. Compared in place, so a long text is not copied.
    func hasSameContent(as other: ClipboardEntry) -> Bool {
        guard kind == other.kind else { return false }
        switch kind {
        case .text, .link, .image:
            return (text ?? "") == (other.text ?? "")
        case .file:
            return (filePaths ?? []) == (other.filePaths ?? [])
        }
    }

    var title: String {
        switch kind {
        case .text, .link:
            // The first line with something on it, read from the start: a copy can be megabytes long.
            let head = (text ?? "").drop { $0 == "\n" }.prefix(120)
            return String(head.prefix { $0 != "\n" })
        case .file:
            let paths = filePaths ?? []
            if paths.count == 1 {
                return URL(fileURLWithPath: paths[0]).lastPathComponent
            }
            return String(localized: "\(paths.count) files", bundle: .floe, comment: "How many files were copied together.")
        case .image:
            return String(localized: "Image", bundle: .floe, comment: "A copied picture.")
        }
    }
}

/// Remembers what was on the clipboard, skipping what a password manager or the system marks as private.
/// The list lives here, on the main thread; everything slow is the worker's, which answers in the order asked.
final class ClipboardHistoryStore: ObservableObject {
    /// An empty store that records nothing and writes nothing: for a model with no history to show,
    /// such as one in a test or a mode that draws the panel and exits.
    static func detached() -> ClipboardHistoryStore {
        let nowhere = ClipboardFiles(
            directory: FileManager.default.temporaryDirectory,
            sizes: { [:] },
            read: { _ in nil },
            write: { _, _, _ in
                // A detached store writes nothing.
            },
            remove: { _ in
                // Nor removes anything.
            }
        )
        return ClipboardHistoryStore(files: nowhere, monitorsPasteboard: false)
    }

    static let maxEntries = 300
    static let maxBytes: Int = 200 * 1024 * 1024
    static nonisolated let imageMaxDimension: CGFloat = 1024
    /// The original image data that may wait for the worker: five full 14-inch screenshots as TIFF, or two
    /// 5K ones, and less than the folder may hold. Past it the oldest waiting image goes, see `Queue.shed`.
    static let maxQueuedBytes: Int = 128 * 1024 * 1024

    struct Limits {
        var maxEntries = ClipboardHistoryStore.maxEntries
        var maxBytes = ClipboardHistoryStore.maxBytes
        var maxQueuedBytes = ClipboardHistoryStore.maxQueuedBytes
    }

    @Published private(set) var entries: [ClipboardEntry] = []

    /// What the folder holds once the worker has caught up: counted from disk at load, then kept.
    var storedBytes: Int {
        ledger.total
    }

    /// The original image data held by copies still waiting for the worker.
    var queuedBytes: Int {
        worker.queuedBytes
    }

    let files: ClipboardFiles
    private let limits: Limits
    private let worker: ClipboardHistoryWorker
    /// Reads the text in images; nil in tests that leave images unread.
    private let textReader: ClipboardTextReader?
    private var ledger = ClipboardByteLedger()
    /// Files the list no longer uses, removed by the worker with the next save.
    private var unusedFiles: [String] = []
    /// Goes up with every Clear, so a copy still being processed when it happened is not kept.
    private var epoch = 0
    private(set) var isLoaded = false
    private var clearsWhenLoaded = false
    private var watcher: ClipboardWatcher?
    private var recordingObserver: AnyCancellable?

    static var directory: URL {
        Paths.support.appendingPathComponent("Clipboard", isDirectory: true)
    }

    init(
        files: ClipboardFiles = .onDisk(ClipboardHistoryStore.directory),
        limits: Limits = Limits(),
        monitorsPasteboard: Bool = true,
        storedPNG: @escaping @Sendable (Data) -> Data? = ClipboardHistoryStore.storedPNG,
        textReader: ClipboardTextReader? = nil
    ) {
        self.files = files
        self.limits = limits
        self.textReader = textReader
        worker = ClipboardHistoryWorker(files: files, maxQueuedBytes: limits.maxQueuedBytes, storedPNG: storedPNG)
        Task { @MainActor [weak self, wakes = worker.wakes] in
            for await _ in wakes {
                self?.applyEvents()
            }
        }
        worker.load()
        if monitorsPasteboard, !ClipboardApps.ownHistoryIsParked {
            startMonitoring()
        }
    }

    // MARK: Monitoring

    /// Makes the watcher over the real pasteboard and has it follow whether copies are kept.
    private func startMonitoring() {
        let board = NSPasteboard.general
        let sources = CopySourceTracker { board.changeCount }
        let watcher = ClipboardWatcher(
            changeCount: { board.changeCount },
            read: { ClipboardCapture.reading(board, from: sources.source, excluding: AppSettings.shared.clipboardExcludedApps) },
            isRecording: { AppSettings.shared.recordsClipboardHistory },
            deliver: { [weak self] in self?.take($0) }
        )
        self.watcher = watcher
        // The pasteboard is looked at only while copies are kept. Copies still waiting when recording stops, or when
        // another app takes the clipboard, are not kept; when it starts again, only what is copied from then on is read.
        let settings = AppSettings.shared
        recordingObserver = settings.$clipboardHandler.combineLatest(settings.$clipboardHistoryEnabled, settings.$disabledBuiltIns)
            .map { ClipboardApps.records(handler: $0, historyEnabled: $1 && !$2.contains(RootItem.clipboardHistoryKey)) }
            .removeDuplicates()
            .sink { [weak self] records in
                if records {
                    self?.watcher?.start()
                    self?.watcher?.skipToNow()
                    // Settings publish before they change: the reader looks once the change is in.
                    Task { @MainActor [weak self] in
                        if let self {
                            textReader?.readNext(in: self)
                        }
                    }
                } else {
                    self?.dropPendingCopies()
                    self?.watcher?.stop()
                }
            }
    }

    /// What the watcher read: a copy to keep, or an entry Floe put back itself, which only moves to the top.
    func take(_ reading: ClipboardCapture.Reading) {
        switch reading {
        case let .copy(capture): record(capture)
        case let .own(id): touch(id)
        case .skipped, .empty: break
        }
    }

    /// Text and files join the list at once, and the worker only writes their formatted copies. An image, or one
    /// file that may be one, is the worker's, and so is anything copied before the saved list is read.
    func record(_ capture: ClipboardCapture) {
        guard isLoaded, capture.imageBytes == 0, !capture.isOneFile else {
            worker.prepare(capture, epoch: epoch)
            return
        }
        guard let made = ClipboardEntry.made(from: capture) else { return }
        worker.store(made.files)
        insert(made.entry, sizes: made.files.mapValues(\.count))
    }

    /// Forgets the copies not in the list yet: the waiting ones now, the one being converted when it returns.
    func dropPendingCopies() {
        epoch += 1
        worker.discardQueuedCopies()
    }

    /// Takes what the worker has finished, in the order it finished it.
    private func applyEvents() {
        for event in worker.takeEvents() {
            switch event {
            case let .loaded(stored, sizes):
                ledger = ClipboardByteLedger(sizes: sizes)
                entries = stored
                isLoaded = true
                if clearsWhenLoaded {
                    clearsWhenLoaded = false
                    removeUnpinned()
                }
                textReader?.readNext(in: self)
            case let .prepared(entry, sizes, epoch):
                if epoch == self.epoch {
                    insert(entry, sizes: sizes)
                    textReader?.readNext(in: self)
                } else {
                    worker.remove(entry.fileNames)
                }
            case let .saved(bytes, _):
                ledger.set(ClipboardFiles.historyName, bytes: bytes)
            case let .unstored(names):
                forget(names)
            }
        }
    }

    /// Stops naming formatted copies whose file was never written: the entry keeps its text.
    private func forget(_ names: [String]) {
        for index in entries.indices {
            entries[index].formats = entries[index].formats?.filter { !names.contains($0.value) }
        }
        names.forEach { ledger.remove($0) }
        save()
    }

    /// Waits for the worker to finish what it was asked, so the disk matches the list. For quitting.
    func flush(timeout: TimeInterval = 5) {
        // Twice: finished copies join the list in the first round and are written in the second.
        for _ in 0 ..< 2 {
            worker.wait(timeout: timeout)
            applyEvents()
        }
    }

    // MARK: Mutations

    /// Adds an entry, merging a duplicate into it and keeping its pin.
    private func insert(_ entry: ClipboardEntry, sizes: [String: Int]) {
        var next = entry
        for (name, bytes) in sizes {
            ledger.set(name, bytes: bytes)
        }
        if let existing = entries.first(where: { $0.hasSameContent(as: next) }) {
            next.pinned = existing.pinned
            next.id = existing.id
            // The same content: its text was read already.
            next.recognizedText = next.recognizedText ?? existing.recognizedText
            existing.fileNames.filter { !next.fileNames.contains($0) }.forEach(removeFile)
            entries.removeAll { $0.id == existing.id }
        }
        place(next)
        enforceEntryCap()
        enforceByteCap()
        save()
    }

    /// Newest first by the time of the copy, so an image that took a while lands under what was copied after it.
    private func place(_ entry: ClipboardEntry) {
        entries.insert(entry, at: entries.partitioningIndex { $0.date <= entry.date })
    }

    /// Moves an entry to the top as copied now: Floe put it back on the clipboard itself.
    func touch(_ id: UUID, date: Date = Date()) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        var entry = entries.remove(at: index)
        entry.date = date
        place(entry)
        save()
    }

    /// Keeps the text read from an image. An entry deleted while it was read is no error.
    func setRecognizedText(_ text: String, of id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].recognizedText = text
        save()
    }

    func togglePin(_ entry: ClipboardEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].pinned.toggle()
        save()
    }

    /// Removes an entry and its image; an entry already gone is no error.
    func delete(_ entry: ClipboardEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].fileNames.forEach(removeFile)
        entries.remove(at: index)
        save()
    }

    /// Removes everything not pinned; pins survive Clear. Copies still being processed are dropped too.
    func clear() {
        dropPendingCopies()
        PasteboardContent.removeReadableCopies()
        // Nothing is written before the load, or an empty list would replace the saved one.
        clearsWhenLoaded = !isLoaded
        if isLoaded {
            removeUnpinned()
        }
    }

    private func removeUnpinned() {
        for entry in entries where !entry.pinned {
            entry.fileNames.forEach(removeFile)
        }
        entries = entries.filter(\.pinned)
        save()
    }

    private func enforceEntryCap() {
        guard entries.count > limits.maxEntries else { return }
        var (unpinned, pinned) = entries.partitioned(by: \.pinned)
        unpinned = Array(unpinned.prefix(max(0, limits.maxEntries - pinned.count)))
        let removed = Set(entries.map(\.id)).subtracting(pinned.map(\.id) + unpinned.map(\.id))
        for entry in entries where removed.contains(entry.id) {
            entry.fileNames.forEach(removeFile)
        }
        entries = pinned + unpinned
        entries.sort { $0.date > $1.date }
    }

    /// Drops the oldest unpinned entries (and their files) until the folder fits the byte cap.
    private func enforceByteCap() {
        guard ledger.total > limits.maxBytes else { return }
        for entry in entries.sorted(by: { $0.date < $1.date }) where !entry.pinned {
            entry.fileNames.forEach(removeFile)
            entries.removeAll { $0.id == entry.id }
            if ledger.total <= limits.maxBytes {
                break
            }
        }
    }

    // MARK: Storage

    /// Has the worker remove the files the list dropped, then write the list as it is now.
    private func save() {
        if !unusedFiles.isEmpty {
            worker.remove(unusedFiles)
            unusedFiles = []
        }
        worker.save(entries)
    }

    private func removeFile(_ name: String) {
        guard !name.isEmpty else { return }
        ledger.remove(name)
        unusedFiles.append(name)
        PasteboardContent.removeReadableCopy(of: name)
    }
}
