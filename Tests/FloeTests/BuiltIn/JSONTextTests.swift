//
//  JSONTextTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct JSONTextTests {
    @Test(arguments: [
        (#"{"b":1,"a":[1,2],"b":{}}"#, "{\n  \"b\": 1,\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": {}\n}", #"{"b":1,"a":[1,2],"b":{}}"#),
        ("[ ]", "[]", "[]"),
        ("{ \n }", "{}", "{}"),
        ("[1.0, 1e999, -0, 12345678901234567890.10, 1E+2]", "[\n  1.0,\n  1e999,\n  -0,\n  12345678901234567890.10,\n  1E+2\n]", "[1.0,1e999,-0,12345678901234567890.10,1E+2]"),
        (#" "a  \"b\" \u00e9\/ é 👩‍👩‍👧 {,:" "#, #""a  \"b\" \u00e9\/ é 👩‍👩‍👧 {,:""#, #""a  \"b\" \u00e9\/ é 👩‍👩‍👧 {,:""#),
        ("\u{FEFF}[true,\r\n\tfalse, null]", "[\n  true,\n  false,\n  null\n]", "[true,false,null]"),
        ("[[],[{}]]", "[\n  [],\n  [\n    {}\n  ]\n]", "[[],[{}]]"),
    ])
    func onlyTheSpaceBetweenThePartsChanges(text: String, indented: String, compact: String) throws {
        #expect(try JSONText.written(text, .indented) == indented)
        #expect(try JSONText.written(text, .compact) == compact)
        #expect(try JSONText.written(indented, .compact) == compact)
    }

    @Test(arguments: [
        ("{\"a\":1,}", 1, 8), ("[1,]", 1, 4), ("{a:1}", 1, 2), ("[01]", 1, 3), ("[1.]", 1, 4), ("[+1]", 1, 2), ("[.5]", 1, 2), ("[1e]", 1, 4),
        ("[1] 2", 1, 5), ("[1}", 1, 3), ("{\"a\" 1}", 1, 6), ("{'a':1}", 1, 2), ("[tru]", 1, 5), ("[NaN]", 1, 2), ("[\"a\nb\"]", 1, 4),
        (#"["\x"]"#, 1, 4), (#"["\u12g4"]"#, 1, 7), ("{\n  \"é👩‍👩‍👧\": x\n}", 2, 9), ("hello", 1, 1), ("[1 2]", 1, 4), ("// a\n1", 1, 1), ("]", 1, 1),
    ])
    func aProblemIsFoundWhereItIs(text: String, line: Int, column: Int) {
        #expect(throws: JSONText.Problem(line: line, column: column, isCutShort: false)) { try JSONText.written(text, .indented) }
    }

    @Test(arguments: ["[1", "{", "{\"a\"", "{\"a\":", "[\"a", "[1,", "-", "tru", "\"\\", "\"\\u00", ""])
    func aTextThatEndsTooEarlyIsToldApart(text: String) throws {
        let problem = #expect(throws: JSONText.Problem.self) { try JSONText.written(text, .compact) }
        #expect(problem?.isCutShort == true)
    }

    @Test func whatIsWrittenHasALimit() throws {
        #expect(try JSONText.written("[1,2]", .indented, longest: 12) == "[\n  1,\n  2\n]")
        let problem = #expect(throws: JSONText.Problem.self) { try JSONText.written("[1,2]", .indented, longest: 11) }
        #expect(problem?.isTooLong == true)
        // A hundred kilobytes that would be written as fifty megabytes, nearly all of it spaces.
        let deep = String(repeating: "[", count: 512) + String(repeating: "0,", count: 50000) + "0" + String(repeating: "]", count: 512)
        #expect(TextChange.formatjson.row(for: deep)?.title == "This JSON is too large to format")
        #expect(TextChange.minifyjson.row(for: deep)?.text == deep)
    }

    @Test func nestingHasALimit() throws {
        let nested: (Int) -> String = { String(repeating: "[", count: $0) + String(repeating: "]", count: $0) }
        #expect(try JSONText.written(nested(512), .compact) == nested(512))
        #expect(throws: JSONText.Problem.self) { try JSONText.written(nested(513), .compact) }
    }
}
