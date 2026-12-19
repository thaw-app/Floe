//
//  SpokenTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Testing

struct SpokenTests {
    @Test(arguments: [
        (["Safari", "Application"], "Safari, Application"),
        (["Safari", nil], "Safari"),
        (["  Notes ", "", "  "], "Notes"),
        ([nil, nil], ""),
    ] as [([String?], String)])
    func theMissingAndEmptyPartsOfARowAreNotRead(parts: [String?], said: String) {
        #expect(Spoken.text(parts) == said)
    }
}
