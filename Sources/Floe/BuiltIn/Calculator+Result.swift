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

    /// A sum with its answer on one line: "2 + 2 = 4", and "5 km to miles ≈ 3.1 miles" for an answer that is near.
    static func equation(_ typed: String, _ result: String) -> String {
        result.hasPrefix("≈ ") ? "\(typed) \(result)" : "\(typed) = \(result)"
    }

    /// "5 km to miles" answered in miles asks the other way, as "3.1 miles to km". Nil when what was typed is no
    /// conversion of one number with one unit after it.
    func swapped(_ typed: String, result: String) -> String? {
        guard Self.numberAlone(in: result) != nil else { return nil }
        // Money typed alone goes back by its code: "62.5 MXN to JPY" has an answer and "62.5 MXN to yen" has none.
        let asked = withMoneyConverted(typed) ?? typed
        // The last "to", "in" or "as" parts them, so the unit of "1 in to cm" is the inch. In a chain, "1 m to cm
        // to mm", the first does, and the answer goes back to where it began.
        let sources = [asked.wholeMatch(of: Self.kept(/(?i)(.+)\s+(?:to|in|as)\s+.+/))?.1, asked.wholeMatch(of: Self.kept(/(?i)(.+?)\s+(?:to|in|as)\s+.+/))?.1]
        guard let unit = sources.compactMap({ $0.flatMap { Self.unitAlone(in: String($0)) } }).first else { return nil }
        return "\(result.trimmingPrefix("≈ ")) to \(unit)"
    }

    /// The unit of one number with one unit after it, "km" of "5 km" and "m^2" of "1 m^2". Nil for anything else.
    private static func unitAlone(in amount: String) -> String? {
        guard let unit = amount.wholeMatch(of: kept(/\s*[-−]?[0-9][0-9.,]*(?:[eE][+\-]?[0-9]+)?\s*((?:\^[-−]?[0-9]+|\D)+)/))?.1 else { return nil }
        let name = unit.trimmingCharacters(in: .whitespaces)
        return name.contains(/(?i)\s(?:to|in|as)\s/) ? nil : name
    }

    /// The number of an answer that has a unit or a currency after it: 177.8 of "177.8 cm", 1 of "1 second^2".
    /// Nil for a number alone, for one in another base, and for several numbers, such as "5 ft 10 in".
    static func numberAlone(in result: String) -> String? {
        let answer = result.trimmingPrefix("≈ ")
        guard let number = answer.prefixMatch(of: Self.kept(/[-−]?[0-9][0-9.]*(?:[eE][+\-]?[0-9]+)?/))?.output else { return nil }
        let rest = answer[number.endIndex...]
        guard rest.first?.isWhitespace == true, !rest.contains(/\s[-−]?[0-9]/) else { return nil }
        return String(number)
    }

    /// The number Copy Number copies: the one before a unit, or the one after a currency symbol, 92 of "$92".
    static func numberToCopy(in result: String) -> String? {
        if let number = numberAlone(in: result) {
            return number
        }
        let money = result.trimmingPrefix("≈ ").wholeMatch(of: Self.kept(/([-−]?)[^0-9\s]*\p{Sc}\s?([0-9][0-9.]*)/))
        return money.map { String($0.1 + $0.2) }
    }

    /// An answer as the search field takes it, to go on calculating. A number in another base is typed with the
    /// base in front, 100₁₆ as 0x100: the small 16 after it would be read as two more digits.
    static func typed(answer: String) -> String {
        String(answer.trimmingPrefix("≈ ")).replacing(kept(/([0-9A-Za-z][0-9A-Za-z.]*)([₀-₉]+)/)) { number in
            let base = String(number.2.map { CalculatorFormatter.subToAscii[$0] ?? $0 })
            return (["2": "0b", "8": "0o", "16": "0x"][base] ?? "\(base)#") + number.1
        }
    }
}
