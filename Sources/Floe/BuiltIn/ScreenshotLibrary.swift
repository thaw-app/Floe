//
//  ScreenshotLibrary.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import CoreServices
import ImageIO
import UniformTypeIdentifiers

/// The screenshots on this Mac: those Spotlight knows macOS took, wherever they were saved, and the pictures in the
/// folders the user added for apps that do not mark theirs. Each call reads them afresh.
nonisolated enum ScreenshotLibrary {
    /// More than anyone scrolls through, and few enough to list in a moment.
    static let limit = 10000

    /// Every screenshot, newest first. Off the main thread: Spotlight and the folders take a moment with thousands.
    /// The tests answer for Spotlight themselves: on a Mac with no index the question is not answered.
    @concurrent
    static func find(in folders: [URL], spotlight: @Sendable () -> [Screenshot] = { marked() }) async -> [Screenshot] {
        Screenshots.merged([spotlight()] + folders.map(pictures(in:)))
    }

    /// The newest screenshot, for Paste Latest Screenshot.
    @concurrent
    static func latest(in folders: [URL], spotlight: @Sendable () -> [Screenshot] = { marked(limit: 1) }) async -> Screenshot? {
        Screenshots.merged([spotlight()] + folders.map(pictures(in:))).first
    }

    /// What Spotlight marks as a screenshot in the home folder, newest first: macOS's own captures, and some apps'
    /// too. The limit counts only those kept, so a newest one in Library still leaves the next. A few more than the
    /// limit are asked for first, and more only when too few of them were kept.
    static func marked(limit: Int = limit) -> [Screenshot] {
        var asked = min(Self.limit, max(limit * 4, 100))
        while true {
            let (found, all) = newestMarked(asking: asked)
            let shots = kept(found, home: NSHomeDirectory(), limit: limit)
            if shots.count >= limit || all || asked >= Self.limit {
                return shots
            }
            asked = min(Self.limit, asked * 10)
        }
    }

    /// Spotlight's newest screenshots, at most asking of them, and whether those are all there are.
    private static func newestMarked(asking: Int) -> ([Screenshot], Bool) {
        let text = "kMDItemIsScreenCapture == 1"
        let attributes = [kMDItemPath, kMDItemContentCreationDate, kMDItemFSContentChangeDate] as CFArray
        guard let query = MDQueryCreate(kCFAllocatorDefault, text as CFString, nil, attributes) else { return ([], true) }
        MDQuerySetSearchScope(query, [kMDQueryScopeHome] as CFArray, 0)
        MDQuerySetSortOrder(query, [kMDItemContentCreationDate] as CFArray)
        MDQuerySetSortOptionFlagsForAttribute(query, kMDItemContentCreationDate, kMDQueryReverseSortOrderFlag.rawValue)
        MDQuerySetMaxCount(query, asking)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return ([], true) }
        let count = MDQueryGetResultCount(query)
        let found = (0 ..< count).compactMap { index -> Screenshot? in
            guard let raw = MDQueryGetResultAtIndex(query, index) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { return nil }
            let taken = MDItemCopyAttribute(item, kMDItemContentCreationDate) as? Date ?? .distantPast
            let modified = MDItemCopyAttribute(item, kMDItemFSContentChangeDate) as? Date ?? taken
            return Screenshot(url: URL(fileURLWithPath: path), taken: taken, modified: modified)
        }
        return (found, count < asking)
    }

    /// The first screenshots up to the limit that are not in Library or a hidden folder, read only as far as needed.
    static func kept(_ found: some Sequence<Screenshot>, home: String, limit: Int) -> [Screenshot] {
        Array(found.lazy.filter { shot in
            !FileResult.isInLibrary(shot.id, home: home) && !shot.id.split(separator: "/").contains { $0.hasPrefix(".") }
        }.prefix(limit))
    }

    /// The pictures right inside a folder, not in the folders within it. Empty for a folder that is gone.
    static func pictures(in folder: URL) -> [Screenshot] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return files.compactMap { url in
            guard Screenshots.isImage(url), let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            let modified = values.contentModificationDate ?? .distantPast
            return Screenshot(url: url, taken: values.creationDate ?? modified, modified: modified)
        }
    }

    /// The text in a screenshot, its codes' text first. Read at no more than 3,072 pixels a side, which keeps a
    /// 6K screenshot's memory down and its text still readable. Empty when there is none or the file won't open.
    @concurrent
    static func text(in url: URL) async -> String {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3072,
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { return "" }
        let reading = await ScreenTools.read(image)
        return (reading.codes + [reading.text]).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The picture as PNG, for apps that take a picture but not a file. A PNG file is used as it is.
    @concurrent
    static func png(of url: URL) async -> Data? {
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .png) == true {
            return try? Data(contentsOf: url)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return ScreenTools.png(image)
    }

    /// Puts the screenshot on the pasteboard as a file and as a picture, as a screenshot app does: Finder and mail
    /// take the file, a chat or a document the picture. False when the pasteboard did not take it.
    @MainActor
    static func copy(_ url: URL, png: Data?, to board: NSPasteboard = .general) -> Bool {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        if let png {
            item.setData(png, forType: .png)
        }
        board.clearContents()
        return board.writeObjects([item])
    }
}

/// Where macOS saves screenshots, which the Screenshot app's Options menu also sets. It is the screen capture's
/// own setting, so Floe reads and writes it instead of keeping a copy.
nonisolated enum ScreenshotLocation {
    /// The screen capture's preferences. Tests pass a domain of their own, so the Mac's setting is never touched.
    static let systemDomain = "com.apple.screencapture"
    private static let key = "location"

    /// The folder screenshots go to: the one chosen, or the Desktop, where macOS puts them until one is.
    static func current(home: String = NSHomeDirectory(), domain: String = systemDomain) -> URL {
        // The Screenshot app writes it from its own process, which this one's cache does not see until synchronized.
        CFPreferencesAppSynchronize(domain as CFString)
        let chosen = CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? String
        return Screenshots.folders([chosen ?? ""], home: home).first ?? URL(fileURLWithPath: home).appendingPathComponent("Desktop")
    }

    /// Saves the next screenshots to the folder.
    static func set(_ folder: URL, domain: String = systemDomain) {
        CFPreferencesSetAppValue(key as CFString, folder.path as CFString, domain as CFString)
        CFPreferencesAppSynchronize(domain as CFString)
    }
}
