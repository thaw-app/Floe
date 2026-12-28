//
//  JSONText.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// JSON laid out again as text. Foundation would read it into values and lose the order of the keys, the ones that
/// repeat, and how a number was written, so only the space between the parts is changed here.
nonisolated struct JSONText {
    enum Style: Sendable {
        case indented, compact
    }

    /// Where the text stops being JSON, both counted from one.
    struct Problem: Error, Equatable {
        var line: Int
        var column: Int
        /// Nothing in the text is wrong, but it ends too early.
        var isCutShort: Bool
        /// The text may be right, but what would be written is longer than allowed.
        var isTooLong = false
    }

    private enum Expected {
        case value, firstValue, key, firstKey, colon, commaOrEnd, end
    }

    /// As deep as Foundation reads. Each level costs two spaces on every line inside it.
    private static let deepest = 512
    private static let indent = 2
    /// The most bytes written. Deep brackets around many values would turn a few megabytes into gigabytes of spaces.
    static let longest = 25_000_000

    private let input: [UInt8]
    private let style: Style
    private let longest: Int
    private var position = 0
    private var output: [UInt8] = []
    /// The brackets that have to close, innermost last.
    private var open: [UInt8] = []

    static func written(_ text: String, _ style: Style, longest: Int = longest) throws(Problem) -> String {
        var json = JSONText(input: text, style: style, longest: longest)
        try json.write()
        return String(bytes: json.output, encoding: .utf8) ?? text
    }

    private init(input: String, style: Style, longest: Int) {
        let bytes = Array(input.utf8)
        self.input = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? Array(bytes.dropFirst(3)) : bytes
        self.style = style
        self.longest = longest
        output.reserveCapacity(bytes.count)
    }

    // MARK: The parts

    private mutating func write() throws(Problem) {
        var expected = Expected.value
        while true {
            while let byte = peek, [0x20, 0x09, 0x0A, 0x0D].contains(byte) {
                position += 1
            }
            if expected == .end, peek == nil {
                return
            }
            expected = try part(expected)
            guard output.count <= longest else {
                throw Problem(line: 1, column: 1, isCutShort: false, isTooLong: true)
            }
        }
    }

    /// Writes the part at the position and answers with what has to follow it.
    private mutating func part(_ expected: Expected) throws(Problem) -> Expected {
        switch (expected, peek) {
        case (.firstValue, UInt8(ascii: "]")), (.firstKey, UInt8(ascii: "}")):
            return close(isEmpty: true)
        case (.firstValue, _), (.value, _):
            if expected == .firstValue {
                breakLine()
            }
            return try value()
        case (.firstKey, UInt8(ascii: "\"")), (.key, UInt8(ascii: "\"")):
            if expected == .firstKey {
                breakLine()
            }
            try string()
            return .colon
        case (.colon, UInt8(ascii: ":")):
            copy()
            if style == .indented {
                output.append(0x20)
            }
            return .value
        case (.commaOrEnd, UInt8(ascii: ",")):
            copy()
            breakLine()
            return open.last == UInt8(ascii: "}") ? .key : .value
        case let (.commaOrEnd, byte?) where byte == open.last:
            return close(isEmpty: false)
        default:
            throw problem()
        }
    }

    private mutating func value() throws(Problem) -> Expected {
        switch peek {
        case UInt8(ascii: "{"):
            return try begin(closing: UInt8(ascii: "}"), then: .firstKey)
        case UInt8(ascii: "["):
            return try begin(closing: UInt8(ascii: "]"), then: .firstValue)
        case UInt8(ascii: "\""):
            try string()
        case UInt8(ascii: "t"):
            try word("true")
        case UInt8(ascii: "f"):
            try word("false")
        case UInt8(ascii: "n"):
            try word("null")
        default:
            try number()
        }
        return afterValue
    }

    private var afterValue: Expected {
        open.isEmpty ? .end : .commaOrEnd
    }

    private mutating func begin(closing bracket: UInt8, then expected: Expected) throws(Problem) -> Expected {
        guard open.count < Self.deepest else { throw problem() }
        copy()
        open.append(bracket)
        return expected
    }

    private mutating func close(isEmpty: Bool) -> Expected {
        open.removeLast()
        if !isEmpty {
            breakLine()
        }
        copy()
        return afterValue
    }

    private mutating func string() throws(Problem) {
        copy()
        while let byte = peek {
            guard byte >= 0x20 else { break }
            copy()
            if byte == UInt8(ascii: "\"") {
                return
            }
            if byte == UInt8(ascii: "\\") {
                try escape()
            }
        }
        throw problem()
    }

    private mutating func escape() throws(Problem) {
        guard let byte = peek, "\"\\/bfnrtu".utf8.contains(byte) else { throw problem() }
        copy()
        guard byte == UInt8(ascii: "u") else { return }
        for _ in 0 ..< 4 {
            guard let digit = peek, "0123456789abcdefABCDEF".utf8.contains(digit) else { throw problem() }
            copy()
        }
    }

    private mutating func word(_ word: StaticString) throws(Problem) {
        for byte in "\(word)".utf8 {
            guard peek == byte else { throw problem() }
            copy()
        }
    }

    private mutating func number() throws(Problem) {
        if peek == UInt8(ascii: "-") {
            copy()
        }
        // Nothing follows a leading zero but a fraction or an exponent.
        if peek == UInt8(ascii: "0") {
            copy()
        } else {
            try digits()
        }
        if peek == UInt8(ascii: ".") {
            copy()
            try digits()
        }
        if peek == UInt8(ascii: "e") || peek == UInt8(ascii: "E") {
            copy()
            if peek == UInt8(ascii: "+") || peek == UInt8(ascii: "-") {
                copy()
            }
            try digits()
        }
    }

    private mutating func digits() throws(Problem) {
        let start = position
        while let byte = peek, (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte) {
            copy()
        }
        guard position > start else { throw problem() }
    }

    // MARK: Reading and writing

    private var peek: UInt8? {
        position < input.count ? input[position] : nil
    }

    private mutating func copy() {
        output.append(input[position])
        position += 1
    }

    private mutating func breakLine() {
        guard style == .indented else { return }
        output.append(0x0A)
        output.append(contentsOf: repeatElement(0x20, count: open.count * Self.indent))
    }

    private func problem() -> Problem {
        let read = String(bytes: input[..<position], encoding: .utf8) ?? ""
        let lines = read.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return Problem(line: lines.count, column: (lines.last?.count ?? 0) + 1, isCutShort: position == input.count)
    }
}
