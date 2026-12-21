//
//  PathSortTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

@MainActor
struct PathSortTests {
    private let folder = "/Users/me/Downloads"
    private let entries = ["notes 10.txt", "Archive", "notes 2.txt", "report.pdf", "Old"].map { PathCompletion.Entry(name: $0, isFolder: !$0.contains(".")) }
    private static let dates: [String: PathSort.Dates] = [
        "Archive": .init(modified: day(5), created: day(1)),
        "notes 2.txt": .init(modified: day(9), created: day(3)),
        "notes 10.txt": .init(modified: day(9), created: day(8)),
        "report.pdf": .init(modified: day(2), created: day(2)),
    ]

    private nonisolated static func day(_ number: Double) -> Date {
        Date(timeIntervalSince1970: number * 86400)
    }

    private func names(_ sort: PathSort, isProtected: @escaping (String) -> Bool = { _ in false }) -> [String] {
        sort.ordered(entries, in: folder, isProtected: isProtected) { Self.dates[($0 as NSString).lastPathComponent] }.map(\.name)
    }

    @Test func byNameAndByUseTheEntriesAreNamedAsFinderSortsThem() {
        let named = ["Archive", "notes 2.txt", "notes 10.txt", "Old", "report.pdf"]
        #expect(names(.name) == named)
        #expect(names(.used) == named, "what was used is ranked on each key, over this order")
    }

    @Test func byADateTheNewestComesFirstAndWhatHasNoneComesLast() {
        #expect(names(.modified) == ["notes 2.txt", "notes 10.txt", "Archive", "report.pdf", "Old"], "two changed on one day stay by name")
        #expect(names(.created) == ["notes 10.txt", "notes 2.txt", "report.pdf", "Archive", "Old"])
    }

    @Test func anEntryInAProtectedAreaIsNotAskedForItsDates() {
        let asked = Mutex<[String]>([])
        let ordered = PathSort.modified.ordered(entries, in: folder, isProtected: { $0.hasSuffix("/Archive") }, dates: { path in
            asked.withLock { $0.append((path as NSString).lastPathComponent) }
            return Self.dates[(path as NSString).lastPathComponent]
        })
        #expect(ordered.map(\.name) == ["notes 2.txt", "notes 10.txt", "report.pdf", "Archive", "Old"])
        #expect(!asked.withLock { $0 }.contains("Archive"))
    }

    @Test func aFolderOfTooManyEntriesIsListedByNameWithoutAskingForDates() {
        let many = (0 ... PathSort.dateLimit).map { PathCompletion.Entry(name: "file \($0)", isFolder: false) }
        let asked = Mutex(0)
        let ordered = PathSort.modified.ordered(many, in: folder, isProtected: { _ in false }, dates: { _ in
            asked.withLock { $0 += 1 }
            return nil
        })
        #expect(ordered.prefix(3).map(\.name) == ["file 0", "file 1", "file 2"])
        #expect(asked.withLock { $0 } == 0)
    }

    @Test func theKeyGoesThroughEveryOrderAndBackToTheFirst() {
        #expect(PathSort.used.next == .name)
        #expect(PathSort.name.next == .modified)
        #expect(PathSort.modified.next == .created)
        #expect(PathSort.created.next == .used)
        #expect(PathSort.allCases.map(\.said) == ["Sorted by what you use", "Sorted by name", "Sorted by date modified", "Sorted by date created"])
    }

    @Test func theDatesAreTheDisksOwnAndALinksNotItsTargets() throws {
        let disk = FileManager.default
        let root = disk.temporaryDirectory.appendingPathComponent("floe-sort-\(UUID().uuidString)", isDirectory: true)
        try disk.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? disk.removeItem(at: root) }
        let file = root.appendingPathComponent("report.txt")
        try Data("x".utf8).write(to: file)
        try disk.setAttributes([.modificationDate: Self.day(400), .creationDate: Self.day(300)], ofItemAtPath: file.path)
        try disk.createSymbolicLink(atPath: root.path + "/link", withDestinationPath: "report.txt")

        let dates = try #require(PathSort.datesOnDisk(file.path))
        #expect(dates.modified == Self.day(400))
        #expect(dates.created == Self.day(300))
        #expect(try #require(PathSort.datesOnDisk(root.path + "/link")).modified > Self.day(400), "the link was made just now")
        #expect(PathSort.datesOnDisk(root.path + "/gone") == nil)

        let listed = PathSort.modified.ordered([.init(name: "link", kind: .file), .init(name: "report.txt", isFolder: false)], in: root.path, isProtected: { _ in false })
        #expect(listed.map(\.name) == ["link", "report.txt"])
    }

    @Test func theOrderIsKeptWithTheSettingsAndSyncs() {
        let defaults = MemoryDefaults()
        let settings = AppSettings(defaults: defaults, savesAfterEdits: false)
        #expect(settings.pathSort == .used)
        settings.pathSort = .modified
        settings.save()
        #expect(AppSettings(defaults: defaults, savesAfterEdits: false).pathSort == .modified)
        #expect(SettingsSync.synced.contains { $0.name == "pathSort" })
    }
}
