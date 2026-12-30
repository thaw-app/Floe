//
//  SnippetExportTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Compression
@testable import Floe
import Foundation
import Testing
import zlib

/// A zip archive made by hand, so a test can also write what no zip tool would.
private enum ZipFixture {
    struct File {
        var name: String
        var contents: Data
        var isDeflated = false
        var flags = 0
        var method: Int?
        /// Nil for the true one.
        var checksum: Int?
        /// Bytes after the packed ones that the sizes count and nothing reads.
        var padding = 0
        /// How many entries of the directory name the file.
        var entries = 1
    }

    static func archive(_ files: [File], comment: String = "") -> Data {
        var body = Data()
        var directory = Data()
        for file in files {
            let packed = (file.isDeflated ? deflated(file.contents) : file.contents) + Data(count: file.padding)
            let name = Data(file.name.utf8)
            let offset = body.count
            // The version, flags, method, time, date, checksum and sizes, which both records hold.
            let shared = number(20, 2) + number(file.flags, 2) + number(file.method ?? (file.isDeflated ? 8 : 0), 2) + number(0, 4) + number(file.checksum ?? checksum(of: file.contents), 4)
                + number(packed.count, 4) + number(file.contents.count, 4) + number(name.count, 2)
            body += number(0x0403_4B50, 4) + shared + number(0, 2) + name + packed
            for _ in 0 ..< file.entries {
                directory += number(0x0201_4B50, 4) + number(20, 2) + shared + number(0, 12) + number(offset, 4) + name
            }
        }
        let count = files.reduce(0) { $0 + $1.entries }
        let end = number(0x0605_4B50, 4) + number(0, 4) + number(count, 2) + number(count, 2)
            + number(directory.count, 4) + number(body.count, 4) + number(comment.utf8.count, 2) + Data(comment.utf8)
        return body + directory + end
    }

    private static func checksum(of data: Data) -> Int {
        data.withUnsafeBytes { Int(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count))) }
    }

    private static func number(_ value: Int, _ length: Int) -> Data {
        Data((0 ..< length).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
    }

    private static func deflated(_ data: Data) -> Data {
        var output = Data(count: data.count + 1024)
        let count = output.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input in
                compression_encode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, out.count, input.bindMemory(to: UInt8.self).baseAddress!, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        return output.prefix(count)
    }
}

struct SnippetExportTests {
    private func alfredFile(_ snippet: [String: String], name: String = "a.json", isDeflated: Bool = true) throws -> ZipFixture.File {
        try ZipFixture.File(name: name, contents: JSONSerialization.data(withJSONObject: ["alfredsnippet": snippet]), isDeflated: isDeflated)
    }

    private func affixes(_ prefix: String, _ suffix: String) throws -> ZipFixture.File {
        let plist = ["snippetkeywordprefix": prefix, "snippetkeywordsuffix": suffix]
        return try ZipFixture.File(name: "info.plist", contents: PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0))
    }

    // MARK: Alfred

    @Test func aCollectionsAffixesGoAroundEachKeyword() throws {
        let file = try ZipFixture.archive([
            alfredFile(["snippet": "221B Baker St.", "uid": "1", "name": "Address", "keyword": "addr"], name: "Address [1].json"),
            alfredFile(["snippet": "¯\\_(ツ)_/¯", "uid": "2", "name": "Shrug", "keyword": ""], isDeflated: false),
            affixes("!", ";"),
            ZipFixture.File(name: "icon.png", contents: Data([1, 2, 3])),
        ], comment: "made by hand")
        #expect(SnippetExport.read(file) == [
            ImportedSnippet(name: "Address", keyword: "!addr;", text: "221B Baker St."),
            ImportedSnippet(name: "Shrug", keyword: "", text: "¯\\_(ツ)_/¯"),
        ])
    }

    /// Made by ditto, which writes the sizes after each file instead of before it.
    @Test func anArchiveTheSystemMadeIsRead() throws {
        let archive = """
        UEsDBBQACAAIAKWTnV0AAAAAAAAAAAAAAAAMABAAV2F5IFsxXS5qc29uVVgMAHZsNGt2bDRr9QEAAKtWSsxJK0pNKc7LLChILVGyqlaCM5X88x
        RyKxXKEysVFbAylXSUSjNTgAoNgay8xNxUIDM8sRLIyU6tLM8vAknl55Yr1dYCAFBLBwiCR9aySAAAAGcAAABQSwECFQMUAAgACAClk51dgkfW
        skgAAABnAAAADAAMAAAAAAAAAABApIEAAAAAV2F5IFsxXS5qc29uVVgIAHZsNGt2bDRrUEsFBgAAAAABAAEARgAAAJIAAAAAAA==
        """
        let file = try #require(Data(base64Encoded: archive, options: .ignoreUnknownCharacters))
        #expect(SnippetExport.read(file) == [ImportedSnippet(name: "Way", keyword: "omw", text: "On my way! On my way! On my way!")])
    }

    @Test func aCollectionNeedsNoAffixesAndAFileThatIsNoSnippetIsPassedOver() throws {
        let file = try ZipFixture.archive([
            alfredFile(["snippet": "Hi", "keyword": "hi"]),
            ZipFixture.File(name: "other.json", contents: Data("[]".utf8)),
        ])
        #expect(SnippetExport.read(file) == [ImportedSnippet(name: "", keyword: "hi", text: "Hi")])
    }

    @Test func alfredsPlaceholdersThatFloeNamesOtherwiseAreRenamed() throws {
        let file = try ZipFixture.archive([alfredFile(["snippet": "{clipboard} {clipboard:0} {clipboard:2} {random:UUID} {date} {cursor} {date:short} {random:1..5}"])])
        #expect(SnippetExport.read(file)?.first?.text == "{clipboard} {clipboard offset=0} {clipboard offset=2} {uuid} {date} {cursor} {date:short} {random:1..5}")
    }

    @Test(arguments: ["../a.json", "/etc/a.json", "in/../../a.json"])
    func anArchiveWithAPathOutOfItsFolderIsRefused(_ name: String) throws {
        #expect(try SnippetExport.read(ZipFixture.archive([alfredFile(["snippet": "Hi"], name: name)])) == nil)
    }

    @Test func anArchiveWithoutSnippetsIsNoCollection() throws {
        #expect(SnippetExport.read(ZipFixture.archive([])) == nil)
        #expect(try SnippetExport.read(ZipFixture.archive([affixes("!", "")])) == nil)
    }

    // MARK: The archive

    @Test func anArchivePastTheLimitsIsNotRead() throws {
        let zeros = ZipFixture.File(name: "zeros.json", contents: Data(count: 100_000), isDeflated: true)
        let archive = ZipFixture.archive([zeros, zeros])
        #expect(archive.count < 5000, "the size is only known once it is unpacked")
        #expect(ZipArchive(archive)?.contents { _ in true }?.map(\.data.count) == [100_000, 100_000])
        #expect(ZipArchive(archive, limits: .init(entry: 99999))?.contents { _ in true } == nil)
        #expect(ZipArchive(archive, limits: .init(total: 150_000))?.contents { _ in true } == nil)
        #expect(ZipArchive(archive, limits: .init(entries: 1)) == nil)
        #expect(ZipArchive(archive, limits: .init(archive: 10)) == nil)
        let stored = ZipFixture.archive([ZipFixture.File(name: "a", contents: Data(count: 100))])
        #expect(ZipArchive(stored, limits: .init(entry: 99))?.contents { _ in true } == nil)
    }

    @Test func entriesThatNameTheSameBytesAreNotRead() {
        var file = ZipFixture.File(name: "a.json", contents: Data("{}".utf8), isDeflated: true, padding: 4096)
        #expect(ZipArchive(ZipFixture.archive([file]))?.contents { _ in true }?.map(\.data) == [file.contents], "what follows the packed bytes inside an entry is not read")
        // Each entry read would copy the padded bytes again, however little comes out of them.
        file.entries = 2
        #expect(ZipArchive(ZipFixture.archive([file])) == nil)
    }

    @Test func anEncryptedOrUnknownEntryIsNotRead() {
        for file in [ZipFixture.File(name: "a", contents: Data([1]), flags: 1), ZipFixture.File(name: "a", contents: Data([1]), method: 12)] {
            #expect(ZipArchive(ZipFixture.archive([file]))?.contents { _ in true } == nil)
        }
    }

    @Test func aFileChangedSinceItWasPackedIsNotRead() {
        let contents = Data("Pay 900".utf8)
        #expect(ZipArchive(ZipFixture.archive([ZipFixture.File(name: "a", contents: contents)]))?.contents { _ in true }?.map(\.data) == [contents])
        for isDeflated in [false, true] {
            let changed = ZipFixture.File(name: "a", contents: contents, isDeflated: isDeflated, checksum: 1)
            #expect(ZipArchive(ZipFixture.archive([changed]))?.contents { _ in true } == nil)
        }
    }

    @Test func aCommentThatHoldsTheEndSignatureIsStillAComment() throws {
        let comment = "PK\u{05}\u{06}" + String(repeating: "A", count: 18)
        let archive = try ZipFixture.archive([alfredFile(["snippet": "Hi", "keyword": "hi"])], comment: comment)
        #expect(SnippetExport.read(archive)?.count == 1)
    }

    @Test func aDamagedArchiveIsRefusedWhereverItWasCut() throws {
        let archive = try ZipFixture.archive([alfredFile(["snippet": "Hi", "keyword": "hi"]), affixes("!", "")])
        for length in 0 ..< archive.count {
            #expect(SnippetExport.read(archive.prefix(length)) == nil)
        }
        for index in archive.indices {
            var damaged = archive
            damaged[index] ^= 0xFF
            // It may still be read, with something else in it: it only must not crash.
            _ = SnippetExport.read(damaged)
        }
        // The archive as a slice of something larger, whose indices do not start at 0.
        #expect(SnippetExport.read((Data([0, 0, 0]) + archive).dropFirst(3))?.count == 1)
    }

    // MARK: Text replacements

    @Test func replacementsThatAreOffStayOut() {
        #expect(SnippetExport.replacements(in: [
            ["on": 1, "replace": "omw", "with": "On my way!"],
            ["on": 0, "replace": "brb", "with": "Be right back"],
            ["replace": "ty", "with": "Thank you"],
            ["on": 1, "replace": "broken"],
        ]) == [ImportedSnippet(name: "omw", keyword: "omw", text: "On my way!"), ImportedSnippet(name: "ty", keyword: "ty", text: "Thank you")])
    }

    @Test func aPropertyListOfSomethingElseIsNotReplacements() throws {
        let other = try PropertyListSerialization.data(fromPropertyList: [["name": "x"]], format: .xml, options: 0)
        #expect(SnippetExport.read(other) == nil)
        #expect(SnippetExport.read(Data("not a list".utf8)) == nil)
    }
}
