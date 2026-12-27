//
//  Bookmarks.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import Foundation

/// A bookmark saved in a browser, read from the file the browser keeps them in.
nonisolated struct WebBookmark: Hashable, Sendable {
    let title: String
    let url: URL
    let browser: String
    /// The profile it is saved in, for a browser that has several and opens links in the one it is told.
    var profile: BrowserProfile?

    /// Beside the title: the site, or the browser when the address has none.
    var label: String {
        url.host(percentEncoded: false) ?? browser
    }

    /// The label, and the profile when there is one to tell apart.
    var rowLabel: String {
        [label, profile?.name].compactMap(\.self).joined(separator: " · ")
    }
}

/// `bookmarks invoice`: the bookmarks of the Chromium browsers on this Mac. Each keeps them as a JSON file
/// in its profile folder, which Floe reads only when the word is typed. Safari's are behind Full Disk Access.
nonisolated enum Bookmarks {
    static let keyword = "bookmarks"
    /// How many rows the scope shows; a browser can hold thousands.
    static let rowLimit = 50

    struct Browser: Sendable {
        let name: String
        /// Its folder under Application Support.
        let folder: String
        /// Its bundle identifier, for a browser that opens a link in the profile it is told. Nothing says that Arc
        /// and Dia do, so their links go where they always went.
        var opensProfiles: String?
    }

    static let browsers = [
        Browser(name: "Chrome", folder: "Google/Chrome", opensProfiles: BrowserApp.chrome.bundleID),
        Browser(name: "Brave", folder: "BraveSoftware/Brave-Browser", opensProfiles: BrowserApp.brave.bundleID),
        Browser(name: "Edge", folder: "Microsoft Edge", opensProfiles: BrowserApp.edge.bundleID),
        Browser(name: "Arc", folder: "Arc/User Data"),
        Browser(name: "Vivaldi", folder: "Vivaldi", opensProfiles: BrowserApp.vivaldi.bundleID),
        Browser(name: "Dia", folder: "Dia/User Data"),
        Browser(name: "Helium", folder: "net.imput.helium", opensProfiles: BrowserApp.helium.bundleID),
        Browser(name: "Chromium", folder: "Chromium", opensProfiles: "org.chromium.Chromium"),
    ]

    /// Every bookmark of every profile of every browser found under `support`, each address once. Of several
    /// profiles with the same address, the one the browser used last has it, or else the first by folder.
    static func read(support: URL = .applicationSupportDirectory) -> [WebBookmark] {
        browsers.flatMap { read($0, in: support.appendingPathComponent($0.folder)) }.uniqued(on: \.url)
    }

    /// The bookmarks of one browser, those of the profile used last first.
    private static func read(_ browser: Browser, in root: URL) -> [WebBookmark] {
        let known = browser.opensProfiles == nil ? nil : BrowserProfiles(try? Data(contentsOf: root.appendingPathComponent("Local State")))
        let folders = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .map(\.lastPathComponent)
            .filter { $0 == "Default" || $0.hasPrefix("Profile ") }
            .sorted()
        let (others, last) = folders.partitioned { $0 == known?.lastUsed }
        return (last + others).flatMap { folder -> [WebBookmark] in
            guard let data = try? Data(contentsOf: root.appendingPathComponent(folder).appendingPathComponent("Bookmarks")) else { return [] }
            let profile = browser.opensProfiles.flatMap { known?.profile(in: folder, of: $0) }
            return parse(data, browser: browser.name, profile: profile)
        }
    }

    private struct File: Decodable {
        let roots: [String: Node]
    }

    private struct Node: Decodable {
        let type: String?
        let name: String?
        let url: String?
        let children: [Node]?

        /// The links under this node, folders walked through.
        func links(browser: String, profile: BrowserProfile?) -> [WebBookmark] {
            if type == "url", let url = url.flatMap(URL.init(string:)), url.scheme?.hasPrefix("http") == true {
                return [WebBookmark(title: name.flatMap { $0.isEmpty ? nil : $0 } ?? url.absoluteString, url: url, browser: browser, profile: profile)]
            }
            return (children ?? []).flatMap { $0.links(browser: browser, profile: profile) }
        }
    }

    /// The links in one browser's file. A file that is not what a Chromium browser writes gives none.
    static func parse(_ data: Data, browser: String, profile: BrowserProfile? = nil) -> [WebBookmark] {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.roots.keys.sorted().flatMap { file.roots[$0]?.links(browser: browser, profile: profile) ?? [] }
    }
}

/// The scope reads the files off the main thread each time it is asked, so a bookmark added a moment ago is there.
struct BookmarkSearchScope: SearchScope {
    let keyword = Bookmarks.keyword
    let title = String(localized: "Bookmarks", bundle: .floe)
    let emptyTitle = String(localized: "No bookmark matches", bundle: .floe)
    var read: @Sendable () -> [WebBookmark] = { Bookmarks.read() }

    func updates(for text: String, context _: SearchContext) -> AsyncStream<[RootItem]>? {
        .once { [read] in Self.ranked(read(), query: text).prefix(Bookmarks.rowLimit).map(RootItem.bookmark) }
    }

    /// Bookmarks whose title or site matches, best first.
    static nonisolated func ranked(_ bookmarks: [WebBookmark], query: String) -> [WebBookmark] {
        bookmarks.ranked { Ranking.menuBarScore(query: query, name: $0.title, owner: $0.label) }
    }
}
