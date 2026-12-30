//
//  ZipArchive.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import zlib

/// Reads the files of a zip archive into memory. Nothing is written to disk, so a name in it can reach no folder.
nonisolated struct ZipArchive {
    /// What an archive from outside may ask for. One that asks for more is not read.
    struct Limits {
        var archive = 64 * 1024 * 1024
        var entries = 20000
        var entry = 4 * 1024 * 1024
        /// All the files read, together.
        var total = 64 * 1024 * 1024
    }

    struct Entry {
        let name: String
        fileprivate let isEncrypted: Bool
        fileprivate let method: Int
        fileprivate let compressedSize: Int
        fileprivate let headerOffset: Int
        /// The size and the CRC-32 of the file once it is unpacked, which the archive states.
        fileprivate let size: Int
        fileprivate let checksum: Int
    }

    let entries: [Entry]
    private let bytes: Data
    private let limits: Limits

    private enum Signature {
        static let entry = 0x0403_4B50
        static let directoryEntry = 0x0201_4B50
        static let end = 0x0605_4B50
    }

    /// The sizes of the fixed part of each record, which its names and comments follow.
    private enum Size {
        static let entry = 30
        static let directoryEntry = 46
        static let end = 22
        static let longestComment = 0xFFFF
    }

    private enum Method {
        static let stored = 0
        static let deflated = 8
    }

    /// Nil when the data is no zip archive, is damaged, or goes past the limits.
    init?(_ data: Data, limits: Limits = Limits()) {
        // Asked before a slice is copied: one too large is not copied to find that out.
        guard data.count <= limits.archive else { return nil }
        // A slice keeps the indices of the data it came from.
        let bytes = data.startIndex == 0 ? data : Data(data)
        guard let end = Self.end(of: bytes),
              let count = bytes.number(at: end + 10, bytes: 2), count <= limits.entries,
              let start = bytes.number(at: end + 16, bytes: 4)
        else { return nil }
        var entries: [Entry] = []
        var offset = start
        for _ in 0 ..< count {
            guard let (entry, length) = Self.directoryEntry(at: offset, in: bytes) else { return nil }
            entries.append(entry)
            offset += length
        }
        // The files lie one after another, so packed they take no more than the archive. Only entries that name the
        // same bytes take more, and each of them would have those bytes copied again to be read.
        guard entries.reduce(0, { $0 + $1.compressedSize }) <= bytes.count else { return nil }
        self.bytes = bytes
        self.entries = entries
        self.limits = limits
    }

    /// The contents of the entries the filter takes, by name. Nil when one can't be read or they are too large.
    func contents(where isWanted: (String) -> Bool) -> [(name: String, data: Data)]? {
        var left = limits.total
        var read: [(name: String, data: Data)] = []
        for entry in entries where isWanted(entry.name) {
            guard let data = contents(of: entry, limit: min(left, limits.entry)) else { return nil }
            left -= data.count
            read.append((entry.name, data))
        }
        return read
    }

    private func contents(of entry: Entry, limit: Int) -> Data? {
        let header = entry.headerOffset
        guard !entry.isEncrypted, bytes.number(at: header, bytes: 4) == Signature.entry,
              let nameLength = bytes.number(at: header + 26, bytes: 2), let extraLength = bytes.number(at: header + 28, bytes: 2)
        else { return nil }
        let start = header + Size.entry + nameLength + extraLength
        guard start + entry.compressedSize <= bytes.count else { return nil }
        let packed = bytes[start ..< start + entry.compressedSize]
        guard entry.size <= limit else { return nil }
        let data: Data? = switch entry.method {
        case Method.stored: Data(packed)
        case Method.deflated: Gzip.inflateRaw(packed, limit: limit)
        default: nil
        }
        // A file changed since it was packed is damaged, however well it still reads.
        guard let data, data.count == entry.size, Self.checksum(of: data) == entry.checksum else { return nil }
        return data
    }

    private static func checksum(of data: Data) -> Int {
        data.withUnsafeBytes { Int(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count))) }
    }

    /// The end record is last in the file, before a comment whose length is not known until it is found. The comment
    /// may hold the record's signature itself, so only a record whose comment ends the file is taken.
    private static func end(of bytes: Data) -> Int? {
        let last = bytes.count - Size.end
        guard last >= 0 else { return nil }
        return (max(0, last - Size.longestComment) ... last).last { offset in
            bytes.number(at: offset, bytes: 4) == Signature.end && bytes.number(at: offset + 20, bytes: 2) == last - offset
        }
    }

    private static func directoryEntry(at offset: Int, in bytes: Data) -> (entry: Entry, length: Int)? {
        guard bytes.number(at: offset, bytes: 4) == Signature.directoryEntry,
              let flags = bytes.number(at: offset + 8, bytes: 2), let method = bytes.number(at: offset + 10, bytes: 2),
              let checksum = bytes.number(at: offset + 16, bytes: 4),
              let compressedSize = bytes.number(at: offset + 20, bytes: 4), let size = bytes.number(at: offset + 24, bytes: 4),
              let nameLength = bytes.number(at: offset + 28, bytes: 2), let extraLength = bytes.number(at: offset + 30, bytes: 2),
              let commentLength = bytes.number(at: offset + 32, bytes: 2), let headerOffset = bytes.number(at: offset + 42, bytes: 4)
        else { return nil }
        let nameStart = offset + Size.directoryEntry
        guard nameStart + nameLength <= bytes.count else { return nil }
        let name = bytes[nameStart ..< nameStart + nameLength]
        let entry = Entry(
            name: String(bytes: name, encoding: .utf8) ?? String(bytes: name, encoding: .isoLatin1) ?? "",
            isEncrypted: flags & 1 == 1,
            method: method,
            compressedSize: compressedSize,
            headerOffset: headerOffset,
            size: size,
            checksum: checksum
        )
        return (entry, Size.directoryEntry + nameLength + extraLength + commentLength)
    }
}

private nonisolated extension Data {
    /// A little-endian number, or nil past the end. Only for data whose indices start at 0.
    func number(at offset: Int, bytes length: Int) -> Int? {
        guard offset >= 0, offset + length <= count else { return nil }
        return self[offset ..< offset + length].reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}
