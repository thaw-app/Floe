//
//  ChangelogDocumentTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//  Floe changes © 2026 René Jiménez, under the same license.

@testable import Floe
import Foundation
import Testing
import ThawUI

@MainActor
@Suite("ChangelogDocument shown releases")
struct ChangelogDocumentShownReleasesTests {
    @Test("displayReleases keeps every release with content, in file order")
    func keepsEveryReleaseWithContent() {
        let document = ChangelogDocument.parse("""
        ## [Unreleased]

        ### Added

        - Not out yet.

        ## [0.2.0] - 2026-10-01

        ### Added

        - Newer.

        ## [0.1.0] - 2026-09-03
        """)

        #expect(ChangelogDocument.displayReleases(in: document).map(\.version) == ["Unreleased", "0.2.0"])
    }

    @Test("Floe's own changelog parses into a release with sections")
    func theRepositoryChangelogParses() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CHANGELOG.md")
        let document = try ChangelogDocument.parse(String(contentsOf: file, encoding: .utf8))
        // What is waiting for the next release comes first, ahead of the newest one.
        let releases = ChangelogDocument.displayReleases(in: document).drop { $0.version == "Unreleased" }
        #expect(releases.first?.version == "0.9.0")
        #expect(releases.dropFirst().first?.version == "0.8.0")
        let released = try #require(releases.first { $0.version == "0.2.0" })
        #expect(released.sections.first?.title == "New")
        let newest = try #require(releases.first { $0.version == "0.2.1" })
        #expect(newest.facts != nil)
        #expect(newest.sections.map(\.title).prefix(2) == ["Changed", "Fixed"])
        #expect(newest.sections.dropFirst().first?.themes.compactMap(\.title).contains("Security") == true)
        #expect(newest.sections.allSatisfy { !$0.themes.isEmpty })
        let first = try #require(releases.first { $0.version == "0.1.0" })
        #expect(first.sections.map(\.title).prefix(2) == ["New", "Known issues"])
        #expect(first.sections.first?.themes.compactMap(\.title).contains("Search") == true)
    }
}
