//
//  CalculatorFormatter+Roots.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import FloeRust
import Foundation
import SwiftUI

nonisolated extension CalculatorFormatter {
    /// Determines if a radicand string is simple (e.g. single number or identifier) and does not need outer parentheses.
    private static func isSimpleRadicand(_ s: String) -> Bool {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("("), trimmed.hasSuffix(")") {
            return false
        }
        let forbidden: Set<Character> = ["+", "-", "−", "*", "×", "/", "÷", " "]
        return !trimmed.contains(where: { forbidden.contains($0) })
    }

    /// Finds the degree n if a decimal string corresponds to a known unit fraction 1/n.
    private static func rootDegree(forDecimal decStr: String) -> String? {
        let trimmed = decStr.hasPrefix(".") ? ("0" + decStr) : decStr
        if let ctx = fendContext, let res = try? ctx.evaluate("\(trimmed) to frac") {
            let frac = res.value.trimmingCharacters(in: .whitespaces)
            if frac.range(of: #"^1\/([0-9]+)$"#, options: .regularExpression) != nil {
                let parts = frac.split(separator: "/")
                if parts.count == 2 {
                    return String(parts[1]).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        if let val = Double(trimmed) {
            let candidates: [(Int, Double)] = [
                (2, 0.5),
                (3, 1.0 / 3.0),
                (4, 0.25),
                (5, 0.2),
                (6, 1.0 / 6.0),
                (7, 1.0 / 7.0),
                (8, 0.125),
                (9, 1.0 / 9.0),
                (10, 0.1),
                (16, 0.0625),
                (20, 0.05),
                (25, 0.04),
                (50, 0.02),
                (100, 0.01),
            ]
            for (n, target) in candidates where abs(val - target) < 1e-4 {
                return "\(n)"
            }
        }
        return nil
    }

    /// Formats explicit sqrt(...) and cbrt(...) function calls into proper root symbols.
    static func formatRootFunctions(_ text: String) -> String {
        var s = text
        for (name, symbol) in [("sqrt", "√"), ("cbrt", "∛")] {
            while let call = rootCall(named: name, in: s) {
                s.replaceSubrange(call.range, with: symbol + call.radicand)
                // An unclosed call holds the rest of the text, and a call inside it stays as typed.
                if !call.isClosed {
                    break
                }
            }
        }
        return s
    }

    /// Formats x^(1/n) and x^0.nnn into root symbols.
    static func formatPowerRoots(_ text: String) -> String {
        var s = text
        var searchIndex = s.startIndex
        while let caret = s[searchIndex...].firstIndex(of: "^") {
            guard let exponent = rootExponent(in: s[s.index(after: caret)...]), let base = rootBase(in: s[..<caret]) else {
                searchIndex = s.index(after: caret)
                continue
            }
            let root = rootSymbol(degree: exponent.degree) + base.radicand
            s.replaceSubrange(base.start ..< exponent.end, with: root)
            searchIndex = s.index(base.start, offsetBy: root.count)
        }
        return s
    }

    /// A root written as a function: the text it takes up and what goes under the root's symbol.
    private struct RootCall {
        let range: Range<String.Index>
        let radicand: String
        var isClosed = true
    }

    /// The first call of the function with something after its name: "sqrt(x + 1)", "sqrt 16", or "sqrt(x" while it is typed.
    private static func rootCall(named name: String, in text: String) -> RootCall? {
        guard let found = text.range(of: "\\b\(name)\\b(?= *[(a-zA-Z0-9_.])", options: .regularExpression) else { return nil }
        let argument = text[found.upperBound...].drop { $0 == " " }
        guard argument.first == "(" else {
            guard let word = argument.range(of: "[a-zA-Z0-9_.]+", options: [.regularExpression, .anchored]) else { return nil }
            return RootCall(range: found.lowerBound ..< word.upperBound, radicand: String(argument[word]))
        }
        guard let close = balance(of: argument, along: argument.indices) else {
            let inner = argument.dropFirst().trimmingCharacters(in: .whitespaces)
            return RootCall(range: found.lowerBound ..< text.endIndex, radicand: inner.isEmpty ? "" : grouped(inner), isClosed: false)
        }
        let inner = argument[..<close].dropFirst().trimmingCharacters(in: .whitespaces)
        return RootCall(range: found.lowerBound ..< text.index(after: close), radicand: grouped(inner))
    }

    /// The radicand in parentheses, unless it is simple or already has them.
    private static func grouped(_ radicand: String) -> String {
        let hasParentheses = radicand.hasPrefix("(") && radicand.hasSuffix(")")
        return hasParentheses || isSimpleRadicand(radicand) ? radicand : "(\(radicand))"
    }

    /// Where the parenthesis at the first of the places is matched, walking the places in order. Nil when it is not.
    private static func balance(of text: Substring, along places: some Sequence<String.Index>) -> String.Index? {
        var depth = 0
        return places.first { place in
            if text[place] == "(" {
                depth += 1
            } else if text[place] == ")" {
                depth -= 1
            }
            return depth == 0
        }
    }

    /// The degree of the root an exponent stands for, and where the exponent ends: "(1/3)", "(1/n" or "0.5".
    private static func rootExponent(in text: Substring) -> (degree: String, end: String.Index)? {
        if let fraction = text.prefixMatch(of: Calculator.kept(/\(\s*1\s*\/\s*([a-zA-Z0-9_]+)\s*\)?/)) {
            return (String(fraction.1), fraction.range.upperBound)
        }
        guard let decimal = text.prefixMatch(of: Calculator.kept(/0?\.[0-9]+/)), let degree = rootDegree(forDecimal: String(decimal.0)) else { return nil }
        return (degree, decimal.range.upperBound)
    }

    /// What a power raises: the parentheses, the name or the number that the text before its caret ends with.
    private static func rootBase(in text: Substring) -> (start: String.Index, radicand: String)? {
        guard let last = text.lastIndex(where: { $0 != " " }) else { return nil }
        if text[last] == ")" {
            guard let open = balance(of: text, along: text[...last].indices.reversed()) else { return nil }
            let inner = text[text.index(after: open) ..< last].trimmingCharacters(in: .whitespaces)
            return (open, isSimpleRadicand(inner) ? inner : "(\(inner))")
        }
        let before = text[...last].lastIndex { !($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") }
        let start = before.map(text.index(after:)) ?? text.startIndex
        return start <= last ? (start, String(text[start ... last])) : nil
    }

    private static func rootSymbol(degree: String) -> String {
        ["2": "√", "3": "∛", "4": "∜"][degree] ?? toSuperscript(degree) + "√"
    }
}
