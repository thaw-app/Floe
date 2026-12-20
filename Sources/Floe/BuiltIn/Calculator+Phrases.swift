//
//  Calculator+Phrases.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Sums written out in words, and in calls fend does not have, rewritten into what fend does read.
nonisolated extension Calculator {
    static func withPhrasesRewritten(_ query: String) -> String {
        var s = withWordsAsOperators(query)
        s = withHalfTaken(withNearestRounded(s))
        s = withCallsFendLacks(s)
        s = withPaceAsSpeed(s)
        return withPercentPhrases(s)
    }

    /// "2 plus 2", "4 power 6", "square root of 625". A word is an operator only with a number or a call after
    /// it, so "new york times" stays a search. The roots are written first, so "2 plus square root of 9" has its call.
    private static func withWordsAsOperators(_ query: String) -> String {
        var s = query
        for (words, function) in [("square root", "sqrt"), ("cube root", "cbrt")] {
            // The number is taken whole, with its exponent: "square root of 1e6" is sqrt(1e6).
            s = CalculatorFormatter.replacePattern(s, pattern: #"(?i)\b\#(words) of\s+([0-9.]+(?:e[-+]?[0-9]+)?)"#) { "\(function)(\($0[1]))" }
            // Before a bracket the word becomes the call, which ends where the bracket does.
            s = CalculatorFormatter.replacePattern(s, pattern: #"(?i)\b\#(words) of\s*(?=\()"#) { _ in function }
        }
        for (words, sign) in [("plus", "+"), ("minus", "-"), ("times|multiplied by", "*"), ("divided by", "/"), ("to the power of|power", "^")] {
            s = CalculatorFormatter.replacePattern(s, pattern: #"(?i)(?<=[0-9)%\p{L}])\s+(?:\#(words))\s+(?=[-(.0-9]|\p{L}+\()"#) { _ in " \(sign) " }
        }
        return s
    }

    /// "half of 80". It comes after the rounding, which takes the half of "half of 80 to nearest ten" itself.
    private static func withHalfTaken(_ query: String) -> String {
        guard let half = query.wholeMatch(of: kept(/(?i)half of\s+(.+)/)) else { return query }
        return "(\(half.1)) / 2"
    }

    /// What an answer is rounded to by name: "3.14159 to nearest hundredth", "3.3 to nearest quarter".
    private static let steps = [
        "thousandth": "0.001", "hundredth": "0.01", "tenth": "0.1", "quarter": "0.25", "half": "0.5",
        "integer": "1", "whole": "1", "ten": "10", "hundred": "100", "thousand": "1000",
    ]

    private static func withNearestRounded(_ query: String) -> String {
        guard let asked = query.wholeMatch(of: kept(/(?i)(.+?)\s+to\s+(?:the\s+)?nearest\s+(\w+)/)) else { return query }
        // "nearest tens" asks what "nearest ten" does.
        let name = asked.2.lowercased()
        guard let step = steps[name] ?? (name.hasSuffix("s") ? steps[String(name.dropLast())] : nil) else { return query }
        return "round((\(withHalfTaken(String(asked.1)))) / \(step)) * \(step)"
    }

    /// The places to round to are written twice, so a round() nested there doubles the text each time it is
    /// nested again. A longer one is left as typed.
    private static let longestPrecision = 64

    /// fend has no cot, sec or csc, rounds to whole numbers only, and adds with a sign and not with sum().
    /// A percentage in an argument is taken here: the brackets written around it hide it from the later reading.
    private static func withCallsFendLacks(_ query: String) -> String {
        var s = query
        for (name, inverse) in [("cot", "tan"), ("sec", "cos"), ("csc", "sin")] {
            s = rewritingCalls(of: name, in: s) { $0.count == 1 && !$0[0].isEmpty ? "(1 / \(inverse)(\($0[0])))" : nil }
        }
        s = rewritingCalls(of: "round", in: s) {
            $0.count == 2 && $0[1].count <= longestPrecision ? "(round((\(withPercentOfTheLeftSide($0[0]))) * 10^(\($0[1]))) / 10^(\($0[1])))" : nil
        }
        return rewritingCalls(of: "sum", in: s) {
            $0.count > 1 ? "(" + $0.map { "(\(withPercentOfTheLeftSide($0)))" }.joined(separator: " + ") + ")" : nil
        }
    }

    /// Each call of a function, name(a, b), replaced by what the closure makes of its arguments. A call the closure
    /// answers nil for stays as typed around what was rewritten inside it, and one whose bracket is still open as typed.
    static func rewritingCalls(of name: String, in text: String, with rewrite: ([String]) -> String?) -> String {
        guard let call = CalculatorFormatter.firstRange(of: #"(?i)\b\#(name)\("#, in: text),
              let (arguments, end) = arguments(in: text, from: call.upperBound)
        else { return text }
        let inner = arguments.map { rewritingCalls(of: name, in: $0, with: rewrite) }
        let typed = inner == arguments ? String(text[call.lowerBound ..< end]) : text[call] + inner.joined(separator: ", ") + ")"
        let written = rewrite(inner) ?? typed
        return text[..<call.lowerBound] + written + rewritingCalls(of: name, in: String(text[end...]), with: rewrite)
    }

    /// The arguments of a call from just inside its bracket, and where the call ends. A comma or a semicolon
    /// parts them; nil when the bracket never closes.
    static func arguments(in text: String, from start: String.Index) -> (arguments: [String], end: String.Index)? {
        var arguments = [""]
        var depth = 1
        for index in text[start...].indices {
            let character = text[index]
            switch character {
            case "(": depth += 1
            case ")": depth -= 1
            default: break
            }
            if depth == 0 {
                return (arguments.map { $0.trimmingCharacters(in: .whitespaces) }, text.index(after: index))
            }
            if depth == 1, character == "," || character == ";" {
                arguments.append("")
            } else {
                arguments[arguments.count - 1].append(character)
            }
        }
        return nil
    }

    /// "13:24 min/mile in mph": a pace is the time a distance takes, and the speed is the distance over that time.
    private static func withPaceAsSpeed(_ query: String) -> String {
        guard let pace = query.wholeMatch(of: kept(/(?i)([0-9]+):([0-9]{2})\s*(?:min)?\s*\/\s*(mile|mi|km)\s+(?:to|in|as)\s+(.+)/)) else { return query }
        let distance = pace.3.lowercased() == "km" ? "km" : "mile"
        return "1 \(distance) / ((\(pace.1) + \(pace.2)/60) min) to \(pace.4)"
    }

    /// "20% off 80", "15% tip on $80", "5 as % of 20", "1/8 is what %".
    private static func withPercentPhrases(_ query: String) -> String {
        if let change = query.wholeMatch(of: kept(/(?i)([0-9]+(?:\.[0-9]+)?)\s*%\s+(off|decrease from|discount on|less than|increase from|increase on|tip on|more than)\s+(.+)/)) {
            let takesOff = ["off", "decrease from", "discount on", "less than"].contains(change.2.lowercased())
            return "\(change.3) \(takesOff ? "-" : "+") \(change.1)%"
        }
        if let share = query.wholeMatch(of: Self.kept(/(?i)(.+?)\s+(?:as|is what)\s+(?:a\s+)?(?:%|percent|percentage)\s+of\s+(.+)/)) {
            return "(\(share.1)) / (\(share.2)) to %"
        }
        if let share = query.wholeMatch(of: Self.kept(/(?i)(.+?)\s+(?:as|is what)\s+(?:a\s+)?(?:%|percent|percentage)/)) {
            return "(\(share.1)) to %"
        }
        return query
    }
}
