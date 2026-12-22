//
//  Calculator+Query.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import FloeRust
import Foundation
import SwiftUI

nonisolated extension Calculator {
    /// Determines if a query should activate the calculator UI.
    func looksLikeCalculatorQuery(_ query: String) -> Bool {
        let lower = query.lowercased()

        // Paths starting with / or ~, file:// addresses and web addresses are places, not calculations
        if query.hasPrefix("/") || query.hasPrefix("~") || lower.hasPrefix("file:") || WebAddress(typed: query) != nil {
            return false
        }

        // Trailing '=' forces calculator activation: {expr} =
        if query.hasSuffix("=") {
            let expr = String(query.dropLast()).trimmingCharacters(in: .whitespaces)
            // Reject if the expression itself contains '=' (no variable declarations or repeated '=')
            if expr.contains("=") {
                return false
            }
            return !expr.isEmpty
        }

        // If the query contains '=' anywhere else, reject it (no variable declarations like a=123)
        if query.contains("=") {
            return false
        }

        // Factorial expressions: e.g. 5!, 100!, 10000000!
        if lower.range(of: #"[0-9]+\s*!"#, options: .regularExpression) != nil {
            return true
        }

        // Explicit non-base-10 numbers with digits (e.g. 0xff, 0b101, 0o77)
        if isNonBaseTenNumber(lower) {
            return true
        }

        // Do not activate on just "0x", "0b", "0o" without digits
        if lower == "0x" || lower == "0b" || lower == "0o" {
            return false
        }

        // Common math constants or functions
        let mathPrefixes = [
            "pi", "π", "tau", "τ", "e", "sqrt", "cbrt", "sin", "cos", "tan", "asin", "acos", "atan",
            "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
            "arcsin", "arccos", "arctan", "arcsinh", "arccosh", "arctanh", "ln", "log", "log2", "log10",
            "abs", "floor", "ceil", "round",
        ]
        if mathPrefixes.contains(where: { lower == $0 || lower.hasPrefix($0 + "(") || lower.hasPrefix($0 + " ") }) {
            return true
        }

        // A day on its own answers with its date
        if ["today", "tomorrow", "yesterday"].contains(lower.trimmingCharacters(in: .whitespaces)) {
            return true
        }

        // A conversion keyword anywhere, which also covers one the query ends on: "10 W to"
        if lower.range(of: #"\b(to|in|into|as)\b"#, options: .regularExpression) != nil {
            return true
        }

        // An operator needs a digit or a name beside it
        let hasOperator = query.contains(where: { "+-−*×/÷⁄^%√∛∜".contains($0) }) || query.contains("sqrt") || query.contains("cbrt")
        return hasOperator && query.contains(where: { $0.isNumber || $0.isLetter })
    }

    /// True of text that opens with a number, a sign, a bracket, a root or a currency's symbol: "10 W to", "$5 in".
    /// A conversion word after anything else may be part of a sentence: "how to code in rust".
    static func opensWithAQuantity(_ text: String) -> Bool {
        guard let first = text.first(where: { !$0.isWhitespace }) else { return false }
        return first.isNumber || first.isCurrencySymbol || "+-−.(√∛∜".contains(first)
    }

    /// fend's own words for two units that do not convert, which it also says of units this file has no name for.
    static func isRefusedConversion(_ evaluated: Result<FendResult, Error>) -> Bool {
        guard case let .failure(FendError.evaluationFailed(said)) = evaluated else { return false }
        return said.hasPrefix("cannot convert")
    }

    /// Checks if expression is incomplete and awaiting more input.
    func isIncompleteExpression(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Ends with an operator
        let operatorEndings = ["+", "-", "−", "*", "×", "/", "÷", "⁄", "^", "%", "(", ",", "√", "∛", "∜"]
        for op in operatorEndings where trimmed.hasSuffix(op) {
            return true
        }

        // Unclosed parentheses awaiting more input
        var parenDepth = 0
        for ch in trimmed {
            if ch == "(" {
                parenDepth += 1
            } else if ch == ")" {
                parenDepth = max(0, parenDepth - 1)
            }
        }
        if parenDepth > 0 {
            return true
        }

        // Ends with conversion keyword: "to", "in", "as", "into"
        let conversionEndings = [
            #"\bto$"#,
            #"\bin$"#,
            #"\binto$"#,
            #"\bas$"#,
        ]
        for pattern in conversionEndings where trimmed.range(of: pattern, options: .regularExpression) != nil {
            return Self.opensWithAQuantity(trimmed)
        }

        return false
    }

    /// Generates a friendly error message when a unit conversion fails (e.g. "Cannot convert Power to Temperature.").
    /// Nil for a sentence: text that opens with no quantity and does not name a kind of unit on both sides.
    func unitConversionErrorMessage(_ query: String, refused: Bool) -> String? {
        let lower = query.lowercased()
        guard let toRange = lower.range(of: #"\b(to|in|into|as)\b"#, options: .regularExpression) else {
            return nil
        }

        let leftPart = String(lower[..<toRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        let rightPart = String(lower[toRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !leftPart.isEmpty, !rightPart.isEmpty else { return nil }

        let fromKind = CalculatorUnitKind(ofUnitIn: leftPart)
        let toKind = CalculatorUnitKind(ofUnitIn: rightPart)
        guard Self.opensWithAQuantity(leftPart) || (fromKind != nil && toKind != nil) else { return nil }

        if let from = fromKind, let to = toKind, from != to {
            return String(localized: "Cannot convert \(from.name) to \(to.name).", bundle: .floe, comment: "A calculator error. Both placeholders are kinds of unit, such as Length and Time.")
        }

        if let from = fromKind, toKind == nil {
            return String(localized: "Cannot convert \(from.name) to '\(rightPart)'.", bundle: .floe, comment: "A calculator error. The first placeholder is a kind of unit, such as Length; the second is what was typed.")
        }

        // "2 ways to code in rust" opens with a number and is no conversion: fend did not call it one.
        guard refused || fromKind != nil else { return nil }
        return String(localized: "Incompatible unit conversion.", bundle: .floe, comment: "A calculator error.")
    }

    /// Rejects dice rolls (e.g. `d6`, `2d20`, `roll`) and custom function definitions (`x: x + 1`, `f = ...`).
    func isDiceOrCustomFunction(_ query: String) -> Bool {
        let lower = query.lowercased()

        // Dice patterns: standalone d6, 2d20, roll d6, etc.
        if lower.range(of: #"\b(\d*)d(\d+)\b"#, options: .regularExpression) != nil {
            return true
        }
        if lower.range(of: #"\broll\b"#, options: .regularExpression) != nil {
            return true
        }

        // Custom function patterns: `x: x + 1` or `f = x: x^2`
        if lower.range(of: #"[a-zA-Z_]\s*:\s*[a-zA-Z_]"#, options: .regularExpression) != nil {
            return true
        }

        return false
    }
}
