//
//  Calculator+Result.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import FloeRust
import Foundation
import SwiftUI

nonisolated extension Calculator {
    /// The result as the text Return copies: fend's answer with a sign for "approx.", units as Floe writes them,
    /// and the base below the line when the answer is in another one.
    static func formatResult(spans: [FendSpan], query: String? = nil) -> String {
        CalculatorFormatter.resultPieces(spans: spans, query: query, style: .copied).map(\.text).joined()
    }

    /// The number of an answer that has a unit or a currency after it: 177.8 of "177.8 cm", 1 of "1 second^2".
    /// Nil for a number alone, for one in another base, and for several numbers, such as "5 ft 10 in".
    static func numberAlone(in result: String) -> String? {
        let answer = result.trimmingPrefix("≈ ")
        guard let number = answer.prefixMatch(of: /[-−]?[0-9][0-9.]*(?:[eE][+\-]?[0-9]+)?/)?.output else { return nil }
        let rest = answer[number.endIndex...]
        guard rest.first?.isWhitespace == true, !rest.contains(/\s[-−]?[0-9]/) else { return nil }
        return String(number)
    }
}
