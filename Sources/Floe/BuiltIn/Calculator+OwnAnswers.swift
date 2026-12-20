//
//  Calculator+OwnAnswers.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import FloeRust
import Foundation

/// Answers fend cannot give, worked out here from the numbers it can.
nonisolated extension Calculator {
    func ownAnswer(to query: String) -> CalculationPreview? {
        let typed = query.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "=")))
        return leastOrGreatest(typed) ?? commonDivisor(typed) ?? inSeveralUnits(typed) ?? remAndPixels(typed) ?? dateAnswer(to: typed)
    }

    /// The one number fend answers a sum with. Nil for no answer and for one with several numbers. It is asked for
    /// in tens: "16 to base 2" answers 10000, which is not ten thousand.
    private func number(of expression: String) -> Decimal? {
        let numbers = spans(of: "(\(expression)) to base 10").filter { $0.kind == .number }
        return numbers.count == 1 ? Decimal(string: numbers[0].string) : nil
    }

    /// A decimal comma is read first, so "max(1,5; 2,5)" has two numbers where the region writes one. Each
    /// argument's shorthand is written out here: inside the parentheses it gets later, "100 + 100%" would be 101.
    private func arguments(of call: Substring) -> [String] {
        let closed = withDecimalCommasRead(String(call)) + ")"
        return (Self.arguments(in: closed, from: closed.startIndex)?.arguments ?? []).map(withShorthandExpanded)
    }

    /// "max(2 hours 30 min, 200 min)": fend compares nothing, but the sign of a difference says which is more.
    private func leastOrGreatest(_ typed: String) -> CalculationPreview? {
        guard let call = typed.wholeMatch(of: Self.kept(/(?i)(min|max)\((.+)\)/)) else { return nil }
        let wantsMost = call.1.lowercased() == "max"
        let candidates = arguments(of: call.2)
        guard candidates.count > 1, var best = candidates.first else { return nil }
        for candidate in candidates.dropFirst() {
            guard let difference = number(of: "(\(candidate)) - (\(best))") else { return nil }
            if difference != 0, (difference > 0) == wantsMost {
                best = candidate
            }
        }
        let answer = spans(of: best)
        return answer.isEmpty ? nil : Self.shown(answer, for: best)
    }

    /// "gcd(48, 18)" and "lcm(4, 6)", of whole numbers.
    private func commonDivisor(_ typed: String) -> CalculationPreview? {
        guard let call = typed.wholeMatch(of: Self.kept(/(?i)(gcd|lcm)\((.+)\)/)) else { return nil }
        let values = arguments(of: call.2).map { argument -> Int? in
            guard let value = number(of: argument), value == value.rounded(), abs(value) < 1_000_000_000 else { return nil }
            return NSDecimalNumber(decimal: abs(value)).intValue
        }
        guard values.count > 1, let whole = values as? [Int], whole.allSatisfy({ $0 > 0 }) else { return nil }
        let divisor: (Int, Int) -> Int = { first, second in
            var (a, b) = (first, second)
            while b != 0 {
                (a, b) = (b, a % b)
            }
            return a
        }
        // A multiple too large to hold is no answer.
        let multiple: (Int?, Int) -> Int? = { least, next in
            least.flatMap { least in
                let (product, overflowed) = (least / divisor(least, next)).multipliedReportingOverflow(by: next)
                return overflowed ? nil : product
            }
        }
        guard let answer = call.1.lowercased() == "gcd" ? whole.reduce(0, divisor) : whole.reduce(1, multiple) else { return nil }
        // A whole number in tens, whatever base its numbers were typed in.
        return Self.shown([FendSpan(string: "\(answer)", kind: .number)], for: "")
    }

    /// "100 months in years and months", "90 seconds to mixed". Money is left out, since 78 pounds and the rest
    /// in euros is no answer.
    private func inSeveralUnits(_ typed: String) -> CalculationPreview? {
        guard let asked = typed.wholeMatch(of: Self.kept(/(?i)(.+?)\s+(?:to|in|as)\s+(.+)/)), Self.opensWithAQuantity(String(asked.1)) else { return nil }
        // The units stay as typed: to fend GiB is bytes and gib is bits.
        let isTimespan = ["mixed", "timespan"].contains(asked.2.lowercased())
        let units = isTimespan ? ["days", "hours", "minutes", "seconds"] : asked.2.split(separator: /(?i)\s+and\s+/).map { $0.trimmingCharacters(in: .whitespaces) }
        guard units.count > 1, units.allSatisfy({ currencies(called: $0.lowercased()).isEmpty }) else { return nil }
        return parted(String(asked.1), into: units, leavingOutNone: isTimespan).map { Self.shown($0, for: typed) }
    }

    /// A quantity as a whole number of each unit but the last, which takes what is left: 1 minute 30 seconds.
    func parted(_ quantity: String, into units: [String], leavingOutNone: Bool) -> [FendSpan]? {
        guard let smallest = units.last, var rest = number(of: "(\(quantity)) to \(smallest)"), rest >= 0 else { return nil }
        var parts: [[FendSpan]] = []
        for unit in units.dropLast() {
            guard let size = number(of: "1 \(unit) to \(smallest)"), size > 0 else { return nil }
            let whole = (rest / size).rounded(.down)
            rest -= whole * size
            if whole != 0 || !leavingOutNone {
                parts.append(spans(of: "\(whole) \(unit) to \(unit)"))
            }
        }
        if rest != 0 || parts.isEmpty || !leavingOutNone {
            parts.append(spans(of: "\(rest) \(smallest) to \(smallest)"))
        }
        return parts.contains(where: \.isEmpty) ? nil : Array(parts.joined(separator: [FendSpan(string: " ", kind: .whitespace)]))
    }

    /// "2rem in px" and "32 px to rem", at the 16 pixels a browser gives a rem until a page says otherwise.
    /// A decimal comma is read first, as fend's own sums have it read: "1,5 rem in px" where the region writes one.
    private func remAndPixels(_ typed: String) -> CalculationPreview? {
        let read = withDecimalCommasRead(typed)
        guard let asked = read.wholeMatch(of: Self.kept(/(?i)([0-9]+(?:\.[0-9]+)?)\s*(r?em|px)\s+(?:to|in|as)\s+(r?em|px)/)), let amount = Decimal(string: String(asked.1)) else { return nil }
        let (from, to) = (asked.2.lowercased(), asked.3.lowercased())
        guard (from == "px") != (to == "px") else { return nil }
        let answer = from == "px" ? amount / 16 : amount * 16
        return Self.shown([FendSpan(string: "\(answer)", kind: .number), FendSpan(string: " \(to)", kind: .identifier)], for: typed)
    }
}

private nonisolated extension Decimal {
    func rounded(_ mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var (value, result) = (self, Decimal())
        NSDecimalRound(&result, &value, 0, mode)
        return result
    }
}
