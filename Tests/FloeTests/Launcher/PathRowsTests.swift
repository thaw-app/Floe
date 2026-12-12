//
//  PathRowsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

/// What the access row asked of the environment and the launcher, in order.
private final class Calls {
    var made: [String] = []
}

struct PathRowsTests {
    private func rows(_ calls: Calls) -> PathRows {
        let rows = PathRows()
        rows.environment = PathEnvironment(
            asked: { _ in false },
            request: { calls.made.append("request \($0)") },
            openSettings: { calls.made.append("settings \($0)") }
        )
        rows.relist = { calls.made.append("relist") }
        return rows
    }

    @Test func returnOnTheAccessRowAsksThenListsAgain() {
        let calls = Calls()
        #expect(rows(calls).open(.pathAccess(.homeFolders, refused: false), flags: []))
        #expect(calls.made == ["request homeFolders", "relist"])
    }

    /// macOS asks once: after a refusal only System Settings can allow the folder, so nothing is listed again.
    @Test func returnOnARefusedAreaOpensSystemSettings() {
        let calls = Calls()
        #expect(rows(calls).open(.pathAccess(.homeFolders, refused: true), flags: []))
        #expect(calls.made == ["settings homeFolders"])
    }

    /// A launcher made anywhere but the app's window, a test's or a benchmark's, has asked for nothing and asks for nothing.
    @Test func anEnvironmentNobodyWiredAsksNothing() {
        let environment = PathEnvironment()
        #expect(!environment.asked(.homeFolders))
        environment.request(.homeFolders)
        environment.openSettings(.homeFolders)
    }
}
