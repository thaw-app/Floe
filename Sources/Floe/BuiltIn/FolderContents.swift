//
//  FolderContents.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What a folder holds, for its preview in Search Files. Hidden files are left out, as Finder leaves them out.
nonisolated struct FolderContents: Equatable, Sendable {
    /// How many entries the preview names.
    static let shown = 8
    /// A folder with more than this below it gets no size: the walk would outlast the look at it.
    static let walkLimit = 100_000

    let count: Int
    /// The first entries by name, folders before files.
    let first: [PathCompletion.Entry]

    init(_ entries: [PathCompletion.Entry]) {
        let visible = entries.filter { !$0.name.hasPrefix(".") }
        count = visible.count
        let named = PathSort.name.ordered(visible, in: "")
        first = Array((named.filter(\.isFolder) + named.filter { !$0.isFolder }).prefix(Self.shown))
    }

    /// The protected areas a folder is in, or nil when the user has not asked for one of them from Floe: reading the
    /// folder would then make macOS ask.
    @MainActor static func areas(
        of folder: String,
        asked: (ProtectedArea) -> Bool,
        next: @escaping @Sendable (String, Set<ProtectedArea>) -> ProtectedArea? = nextArea
    ) async -> Set<ProtectedArea>? {
        var allowed: Set<ProtectedArea> = []
        while true {
            // Nil means the task was cancelled, which is not the same as no area.
            guard let found = await offMain(in: folder, { [allowed] in next(folder, allowed) }) else { return nil }
            guard let area = found, !allowed.contains(area) else { return allowed }
            guard !area.asksMacOS || asked(area) else { return nil }
            allowed.insert(area)
        }
    }

    /// The area on the way to a folder, its links followed, that is not among those allowed; the last one when all are.
    @Sendable static func nextArea(_ folder: String, allowed: Set<ProtectedArea>) -> ProtectedArea? {
        ProtectedArea.area(resolving: folder, home: NSHomeDirectory(), allows: { allowed.contains($0) })
    }

    /// Reads a folder off the main thread. Nil when it cannot be read, is only in iCloud, or the task was cancelled.
    @MainActor static func read(_ folder: String) async -> FolderContents? {
        await offMain(in: folder) { withoutDownloading { list(folder) } } ?? nil
    }

    private static func list(_ folder: String) -> FolderContents? {
        PathCompletion.list(folder, followsLinks: false, read: { Task.isCancelled ? nil : readdir($0) }).map(FolderContents.init)
    }

    /// The size of everything in a folder, worked out off the main thread until the task is cancelled.
    @MainActor static func size(of folder: String, in areas: Set<ProtectedArea>) async -> Int64? {
        await offMain(in: folder) { withoutDownloading { measure(folder, in: areas) } } ?? nil
    }

    /// Looking into a folder that is only in iCloud would download it. In here it fails instead.
    private static func withoutDownloading<Value>(_ work: () -> Value) -> Value {
        let policy = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }
        return work()
    }

    /// Nil when the size would not be the whole of it: something could not be read, is in an area the folder is not in,
    /// is still in iCloud, or there is too much to go through.
    static func measure(_ folder: String, in areas: Set<ProtectedArea>, home: String = NSHomeDirectory(), limit: Int = walkLimit) -> Int64? {
        let home = DirectoryWatcher.real(home)
        let volumeKind = ProtectedArea.mountedVolumeKinds()
        var isWhole = true
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .totalFileSizeKey]
        let walk = FileManager.default.enumerator(at: URL(filePath: DirectoryWatcher.real(folder)), includingPropertiesForKeys: Array(keys)) { _, _ in
            isWhole = false
            return false
        }
        guard let walk else { return nil }
        var total: Int64 = 0
        var seen = 0
        for case let url as URL in walk {
            seen += 1
            guard seen <= limit, !Task.isCancelled, let values = try? url.resourceValues(forKeys: keys) else { return nil }
            if values.isDirectory == true {
                // Checked before the walk goes into it.
                if let area = ProtectedArea.area(containing: url.path, home: home, volumeKind: volumeKind), !areas.contains(area) {
                    return nil
                }
            } else if values.isRegularFile == true {
                guard let size = values.totalFileSize else { return nil }
                total += Int64(size)
            }
        }
        return isWhole ? total : nil
    }

    /// The folders that are being read, each with what tells those who wait that the read has ended.
    @MainActor private static var underWay: [String: [UUID: AsyncStream<Never>.Continuation]] = [:]

    /// On the disk's own threads, one read at a time in a folder: a share that stopped answering holds its thread, and
    /// coming back to it must not take another. The work sees the task's cancellation. Nil when that came first, without
    /// waiting for a read that is stuck.
    @MainActor private static func offMain<Value: Sendable>(in folder: String, _ work: @escaping @Sendable () -> Value) async -> Value? {
        while underWay[folder] != nil, !Task.isCancelled {
            await endOfRead(in: folder)
        }
        guard !Task.isCancelled else { return nil }
        underWay[folder] = [:]
        let task = Task.detached(executorPreference: DiskReads.shared, operation: work)
        Task {
            _ = await task.value
            for waiting in (underWay.removeValue(forKey: folder) ?? [:]).values {
                waiting.finish()
            }
        }
        await withTaskCancellationHandler { await endOfRead(in: folder) } onCancel: { task.cancel() }
        return Task.isCancelled ? nil : await task.value
    }

    /// Waits for the read of a folder to end, or for the task that waits to be cancelled, which leaves nothing behind.
    @MainActor private static func endOfRead(in folder: String) async {
        guard underWay[folder] != nil else { return }
        let (end, waiting) = AsyncStream.makeStream(of: Never.self)
        let id = UUID()
        underWay[folder]?[id] = waiting
        for await _ in end {
            // Nothing comes before the end.
        }
        underWay[folder]?[id] = nil
    }

    /// How many wait for the read of a folder. Nil when it is not being read.
    @MainActor static func waiting(for folder: String) -> Int? {
        underWay[folder]?.count
    }
}
