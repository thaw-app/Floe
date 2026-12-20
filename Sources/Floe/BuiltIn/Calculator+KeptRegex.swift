//
//  Calculator+KeptRegex.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import Synchronization

nonisolated extension Calculator {
    private struct Place: Hashable {
        let file: String
        let line: UInt
        let column: UInt
    }

    /// Matching changes nothing in a parsed regex, so the threads that calculate share one.
    private struct Parsed: @unchecked Sendable {
        let regex: Any
    }

    private static let parsed = Mutex<[Place: Parsed]>([:])

    /// A regex literal, parsed once for the place it is written at. Swift parses a literal each time it is reached,
    /// and a calculation reaches thirty of them at every key.
    static func kept<Output>(_ regex: @autoclosure () -> Regex<Output>, file: String = #fileID, line: UInt = #line, column: UInt = #column) -> Regex<Output> {
        let place = Place(file: file, line: line, column: column)
        if let known = parsed.withLock({ $0[place] })?.regex as? Regex<Output> {
            return known
        }
        let made = regex()
        parsed.withLock { $0[place] = Parsed(regex: made) }
        return made
    }
}
