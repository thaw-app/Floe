//
//  BookmarksTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

@MainActor struct BookmarksTests {
    private let file = Data("""
    {"checksum": "x", "version": 1, "roots": {
      "bookmark_bar": {"type": "folder", "name": "Bookmarks Bar", "children": [
        {"type": "url", "name": "Floe on GitHub", "url": "https://github.com/thaw-app/Floe"},
        {"type": "folder", "name": "Work", "children": [
          {"type": "url", "name": "", "url": "https://example.com/invoices"},
          {"type": "url", "name": "A script", "url": "javascript:alert(1)"}
        ]}
      ]},
      "other": {"type": "folder", "name": "Other", "children": [
        {"type": "url", "name": "Tide tables", "url": "https://tides.example.org/today"}
      ]}
    }}
    """.utf8)

    @Test func linksAreReadThroughFoldersAndOnlyWebAddressesAreKept() {
        let found = Bookmarks.parse(file, browser: "Vivaldi")
        #expect(found.map(\.title) == ["Floe on GitHub", "https://example.com/invoices", "Tide tables"])
        #expect(found.map(\.label) == ["github.com", "example.com", "tides.example.org"])
        #expect(found.allSatisfy { $0.browser == "Vivaldi" })
        #expect(Bookmarks.parse(Data("not json".utf8), browser: "Vivaldi").isEmpty)
        #expect(Bookmarks.parse(Data(#"{"roots": 3}"#.utf8), browser: "Vivaldi").isEmpty)
    }

    @Test func everyProfileOfEveryBrowserIsReadAndAnAddressIsListedOnce() throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent("floe-bookmarks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: support) }
        for profile in ["Vivaldi/Default", "Vivaldi/Profile 1", "Vivaldi/System Profile", "net.imput.helium/Default"] {
            let folder = support.appendingPathComponent(profile)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try file.write(to: folder.appendingPathComponent("Bookmarks"))
        }
        let found = Bookmarks.read(support: support)
        #expect(found.count == 3, "the same address in two profiles and two browsers is one row")
        #expect(Set(found.map(\.browser)) == ["Vivaldi"], "the first browser that has it names it")
        #expect(Bookmarks.read(support: support.appendingPathComponent("missing")).isEmpty)
    }

    @Test func theScopeRanksByTitleAndSiteAndOpensTheAddress() async throws {
        let scope = BookmarkSearchScope(read: { [file] in Bookmarks.parse(file, browser: "Vivaldi") })
        let context = SearchContext(query: "bookmarks tide")
        let text = try #require(scope.text(in: context))
        var rows: [RootItem] = []
        for await batch in try #require(scope.updates(for: text, context: context)) {
            rows = batch
        }
        #expect(rows.map(\.title) == ["Tide tables"])
        #expect(rows.first?.rowLabel == "tides.example.org")
        #expect(rows.first?.id == "bookmark:https://tides.example.org/today")
        #expect(rows.first?.isScopeResult == true)
        #expect(BookmarkSearchScope.ranked(Bookmarks.parse(file, browser: "Vivaldi"), query: "github").map(\.title) == ["Floe on GitHub"])
        #expect(scope.text(in: SearchContext(query: "bookmarks")) == nil, "the word alone is an ordinary search")
    }

    /// A support folder with these files, for the length of a test.
    private func withSupport(_ files: [String: Data], _ body: (URL) throws -> Void) throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent("floe-bookmarks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: support) }
        for (path, data) in files {
            let url = support.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        try body(support)
    }

    private func bookmarks(_ links: [String: String]) throws -> Data {
        let children = links.sorted { $0.key < $1.key }.map { ["type": "url", "name": $0.key, "url": $0.value] }
        return try JSONSerialization.data(withJSONObject: ["roots": ["other": ["type": "folder", "children": children]]])
    }

    private let twoProfiles = Data(#"{"profile": {"last_used": "Profile 1", "info_cache": {"Default": {"name": "Home"}, "Profile 1": {"name": "Work"}}}}"#.utf8)

    @Test func aBookmarkKeepsItsProfileAndASharedAddressGoesToTheOneUsedLast() throws {
        try withSupport([
            "Google/Chrome/Local State": twoProfiles,
            "Google/Chrome/Default/Bookmarks": bookmarks(["Mine": "https://example.com/mine", "Shared": "https://example.com/shared"]),
            "Google/Chrome/Profile 1/Bookmarks": bookmarks(["Shared at work": "https://example.com/shared"]),
            // On the disk still, and no longer one of the browser's.
            "Google/Chrome/Profile 2/Bookmarks": bookmarks(["Old": "https://example.com/old"]),
        ]) { support in
            let found = Bookmarks.read(support: support)
            #expect(found.map(\.title) == ["Shared at work", "Mine", "Old"])
            #expect(found.map { $0.profile?.directory } == ["Profile 1", "Default", nil])
            #expect(found.map(\.rowLabel) == ["example.com · Work", "example.com · Home", "example.com"])
            #expect(found.allSatisfy { $0.label == "example.com" })
            #expect(found.first.map { RootItem.bookmark($0).id } == "bookmark:https://example.com/shared", "what was saved under the address still finds it")
        }
    }

    @Test func aBrowserWithOneProfileOrNoWayToChooseKeepsNone() throws {
        let one = Data(#"{"profile": {"info_cache": {"Default": {"name": "Home"}}}}"#.utf8)
        let link = try bookmarks(["A": "https://example.com/a"])
        for files in [
            ["Google/Chrome/Local State": one, "Google/Chrome/Default/Bookmarks": link],
            ["Google/Chrome/Default/Bookmarks": link, "Google/Chrome/Profile 1/Bookmarks": link],
            ["Arc/User Data/Local State": twoProfiles, "Arc/User Data/Default/Bookmarks": link],
            ["Dia/User Data/Local State": twoProfiles, "Dia/User Data/Default/Bookmarks": link],
        ] {
            try withSupport(files) { support in
                let found = Bookmarks.read(support: support)
                #expect(found.count == 1)
                #expect(found.first?.profile == nil)
                #expect(found.first?.rowLabel == "example.com")
            }
        }
    }

    @Test func aBrowsersListOfProfilesIsReadWithNamesLeftOut() {
        let profiles = BrowserProfiles(Data(#"{"profile": {"info_cache": {"Default": {"name": ""}, "Profile 3": {}}}}"#.utf8))
        #expect(profiles.names == ["Default": "Default", "Profile 3": "Profile 3"])
        #expect(profiles.lastUsed == nil)
        #expect(BrowserProfiles(nil) == BrowserProfiles(Data("[]".utf8)))
    }

    @Test func theProfileIsToldAsOneArgumentBeforeTheAddress() throws {
        let profile = BrowserProfile(browser: "com.google.Chrome", directory: "Profile 1", name: "Work")
        #expect(try profile.arguments(for: #require(URL(string: "https://example.com/a?b=c"))) == ["--profile-directory=Profile 1", "https://example.com/a?b=c"])
    }
}
