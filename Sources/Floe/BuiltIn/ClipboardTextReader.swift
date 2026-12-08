//
//  ClipboardTextReader.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// Reads the text in copied images, newest first and one at a time. The text goes into the entry, sealed with the list.
///
/// A 1024-pixel image takes about 0.2 s and 85 MiB while it is read, and 17 MiB stays held afterwards. The first read
/// on a Mac can take half a minute while the system prepares its text model.
final class ClipboardTextReader {
    typealias Recognize = @Sendable (CGImage) async -> String

    /// The longer side an original image file is read at. The stored image is smaller, and small text is lost in it.
    nonisolated static let originalMaxPixels = 2048

    private let recognize: Recognize
    /// Whether Floe keeps the history now. Images are not read while another app does or the history is off.
    private let isOn: () -> Bool
    private var running: Task<Void, Never>?
    /// Images that gave no picture this session, such as those a locked history cannot open. Tried again at launch.
    private var unreadable: Set<UUID> = []

    init(recognize: @escaping Recognize = { await ScreenTools.read($0).text }, isOn: @escaping () -> Bool = { AppSettings.shared.recordsClipboardHistory }) {
        self.recognize = recognize
        self.isOn = isOn
    }

    /// Whether an image is being read now.
    var isReading: Bool {
        running != nil
    }

    /// Starts on the newest image with no text yet, unless one is being read. Each read starts the next.
    func readNext(in store: ClipboardHistoryStore) {
        guard running == nil, isOn(),
              let entry = store.entries.first(where: { $0.kind == .image && $0.recognizedText == nil && !unreadable.contains($0.id) })
        else { return }
        let original = Self.unchangedOriginal(of: entry)
        let stamp = entry.fileStamp
        let stored = entry.imageFile
        let read = store.files.read
        running = Task { [weak self, weak store, recognize] in
            let picture = await Self.picture(original: original, stamp: stamp, stored: stored, read: read)
            let text = if let picture { await recognize(picture) } else { String?.none }
            guard let self else { return }
            running = nil
            guard let store else { return }
            if let text {
                store.setRecognizedText(text, of: entry.id)
            } else {
                unreadable.insert(entry.id)
            }
            readNext(in: store)
        }
    }

    /// The file an image was copied as, while it is still the file it was then.
    nonisolated static func unchangedOriginal(
        of entry: ClipboardEntry,
        stamp look: (String) -> String? = ClipboardEntry.fileStamp(of:)
    ) -> URL? {
        guard let path = entry.filePaths?.first, let stamp = entry.fileStamp, look(path) == stamp else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// The image to read: the original file while its stamp still matches once read, else the stored image. Nil when
    /// neither opens.
    @concurrent
    nonisolated static func picture(
        original: URL?,
        stamp: String?,
        stored: String?,
        read: @Sendable (String) -> Data?,
        look: (String) -> String? = ClipboardEntry.fileStamp(of:)
    ) async -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        if let original, let source = CGImageSourceCreateWithURL(original as CFURL, options),
           let image = source.thumbnail(at: 0, maxPixelSize: originalMaxPixels), look(original.path) == stamp
        {
            return image
        }
        guard let data = stored.flatMap(read), let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        return source.thumbnail(at: 0, maxPixelSize: Int(ClipboardHistoryStore.imageMaxDimension))
    }
}
