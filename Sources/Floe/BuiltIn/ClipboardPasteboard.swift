//
//  ClipboardPasteboard.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ApplicationServices
import Synchronization

nonisolated extension ClipboardEntry {
    /// Whether the copy is a text with formatting, which a paste can leave behind.
    var hasFormatting: Bool {
        (kind == .text || kind == .link) && !(formats ?? [:]).isEmpty
    }

    /// What pasting a text without its formatting is called, on its button and in the Actions menu.
    static var pastePlainTitle: String {
        String(localized: "Paste as Plain Text", bundle: .floe, comment: "An action on a copied text that has formatting: paste it without the formatting.")
    }
}

nonisolated extension ClipboardHistoryWorker {
    /// Returns once every job asked for so far has run, or the time is up. The wait itself blocks, so it is made on
    /// a thread that is neither the caller's nor one of the task pool's.
    func finished(within timeout: TimeInterval) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                self.wait(timeout: timeout)
                continuation.resume()
            }
        }
    }
}

extension ClipboardHistoryStore {
    /// The texts copied before the text on the clipboard, by how many copies before, for a placeholder. The clipboard
    /// may hold text the history does not have: just copied, or from a password manager. It is then counted as the
    /// last copy. They are counted in the history as it is now, however much later one is asked for: a copy made in
    /// between, such as the Command-C that reads a selection, is none of them.
    func earlierTexts(before current: String) -> (_ offset: Int) -> String? {
        let texts = entries.lazy.filter { $0.kind == .text || $0.kind == .link }.compactMap(\.text)
        // Compared as the history keeps it: a web address without the space around it, any other text as it was copied.
        let saved = ClipboardEntry.text(current, date: .distantPast, sourceApp: nil)?.text
        let isSaved = current.isEmpty || texts.first == saved
        return { texts.dropFirst(isSaved ? $0 : $0 - 1).first }
    }

    /// How long a paste waits for a copy made just before it to be in the list.
    static let latestCopyWait: TimeInterval = 1

    /// The copies, with one made just now among them: one the watcher had not come to yet, and an image or a file
    /// the worker is still making into its entry. One that takes longer than the wait, as a very large image may,
    /// joins the list when it is done.
    func latestEntries(waitingAtMost wait: TimeInterval = ClipboardHistoryStore.latestCopyWait) async -> [ClipboardEntry] {
        let uptime = { ProcessInfo.processInfo.systemUptime }
        let deadline = uptime() + wait
        _ = watcher?.tick()
        await worker.finished(within: wait)
        // Looked at once more: a copy made during the wait is on the pasteboard, which a paste is about to replace.
        // An image or a file among them is the worker's to make too, in what is left of the wait.
        _ = watcher?.tick()
        await worker.finished(within: max(0, deadline - uptime()))
        applyEvents()
        return entries
    }

    /// Puts an entry on the pasteboard and leaves it where it is in the list: the watcher is not to see it, or it
    /// would move the entry to the top. A pasteboard the write left as it was may hold a copy not looked at yet, and
    /// that one the watcher still sees.
    func writeInPlace(_ entry: ClipboardEntry, board: NSPasteboard = .general) -> Bool {
        let before = board.changeCount
        let isWritten = Self.writeToPasteboard(entry, board: board)
        if board.changeCount != before {
            watcher?.skipToNow()
        }
        return isWritten
    }

    /// Writes an entry back to a pasteboard, with its formatting when it has any and with the mark that
    /// tells Floe's own watcher which entry it is. A plain text goes without the formatting, for the app pasted
    /// into to give it its own. False when the pasteboard did not take it.
    @discardableResult
    static func writeToPasteboard(_ entry: ClipboardEntry, plain: Bool = false, board: NSPasteboard = .general, directory: URL = ClipboardHistoryStore.directory) -> Bool {
        // Made before the pasteboard is emptied: an entry with nothing to write, such as an image whose file is gone,
        // leaves there what was there.
        let objects: [any NSPasteboardWriting]
        // A text carries the mark in its own item.
        var isMarked = false
        switch entry.kind {
        case .text, .link:
            guard let text = entry.text else { return false }
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            for (type, name) in entry.formats ?? [:] where !plain {
                if let data = storedFile(name, in: directory) {
                    item.setData(data, forType: NSPasteboard.PasteboardType(type))
                }
            }
            item.setString(entry.id.uuidString, forType: ClipboardCapture.ownEntryType)
            objects = [item]
            isMarked = true
        case .file:
            objects = (entry.filePaths ?? []).map { URL(fileURLWithPath: $0) as NSURL }
        case .image:
            guard let name = entry.imageFile, let data = storedFile(name, in: directory), let image = NSImage(data: data)
            else { return false }
            objects = [picture(image, png: data, of: entry)]
        }
        guard !objects.isEmpty else { return false }
        let before = board.changeCount
        board.clearContents()
        let written = board.writeObjects(objects) && (isMarked || mark(board, as: entry))
        // The count moves when the pasteboard takes the entry: pasting before it has gives the copy before this one.
        return written && board.changeCount != before
    }

    /// A file the history names, read only when it is a plain file right inside the clipboard folder. The names
    /// come from history.json, which anyone who can write the folder can edit, so a link or a path that leaves the
    /// folder is not followed.
    static nonisolated func storedFile(_ name: String, in directory: URL, seal: ClipboardSeal = .app) -> Data? {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { return nil }
        let folder = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard folder >= 0 else { return nil }
        defer { close(folder) }
        let file = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var status = stat()
        guard fstat(file, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { return nil }
        return (try? handle.readToEnd() ?? Data()).flatMap { seal.open($0, name: name) }
    }

    /// The picture, with the file it was copied as while that file is there unchanged, as a screenshot app puts both.
    private static func picture(_ image: NSImage, png: Data, of entry: ClipboardEntry) -> any NSPasteboardWriting {
        guard let file = unchangedFile(of: entry) else { return image }
        let item = NSPasteboardItem()
        item.setString(URL(fileURLWithPath: file).absoluteString, forType: .fileURL)
        item.setData(png, forType: .png)
        if let tiff = image.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        return item
    }

    /// The file an image entry was copied as, while it is the same file. Looked at off the main thread, and nil
    /// past wait, so a network share that does not answer holds up a paste for that long at most.
    static func unchangedFile(
        of entry: ClipboardEntry, wait: TimeInterval = 0.25, stamp look: @escaping @Sendable (String) -> String? = ClipboardEntry.fileStamp(of:)
    ) -> String? {
        guard let file = entry.filePaths?.first, let stamp = entry.fileStamp else { return nil }
        let answer = LookAnswer()
        DispatchQueue.global(qos: .userInitiated).async {
            answer.isSame.withLock { $0 = look(file) == stamp }
            answer.done.signal()
        }
        guard answer.done.wait(timeout: .now() + wait) == .success else { return nil }
        return answer.isSame.withLock { $0 } ? file : nil
    }

    private static func mark(_ board: NSPasteboard, as entry: ClipboardEntry) -> Bool {
        board.addTypes([ClipboardCapture.ownEntryType], owner: nil)
        return board.setString(entry.id.uuidString, forType: ClipboardCapture.ownEntryType)
    }
}

/// What a look at a file found, kept for the paste that may have stopped waiting for it.
private final nonisolated class LookAnswer: Sendable {
    let isSame = Mutex(false)
    let done = DispatchSemaphore(value: 0)
}
