//
//  Calculator.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import FloeRust
import Foundation
import SwiftUI

/// Represents the preview state of a calculation query.
nonisolated struct CalculationPreview: Equatable, Sendable {
    let result: String
    let spans: [FendSpan]
    let attributedResult: AttributedString
    let error: String?

    init(
        result: String = "",
        spans: [FendSpan] = [],
        attributedResult: AttributedString? = nil,
        error: String? = nil
    ) {
        self.result = result
        self.spans = spans
        self.attributedResult = attributedResult ?? CalculatorFormatter.formatResult(spans: spans, query: nil)
        self.error = error
    }

    static func == (lhs: CalculationPreview, rhs: CalculationPreview) -> Bool {
        lhs.result == rhs.result && lhs.error == rhs.error
    }
}

/// Wraps FendContext to provide mathematical and unit conversion evaluations.
final nonisolated class Calculator: @unchecked Sendable {
    static let shared = Calculator()

    private let lock = NSLock()
    private var context: FendContext?
    /// The last text asked about and its answer: two search providers ask about the same text on every keystroke.
    /// The day goes with it, since "days until friday" has another answer tomorrow.
    private var remembered: (query: String, preview: CalculationPreview?, day: Date)?
    private let rememberedLock = NSLock()
    /// The currencies the calculator has rates for, what each is called, and the day the rates are from.
    /// Read under rememberedLock.
    private var exchange: (codes: Set<String>, names: [String: Set<String>], date: String?)?
    /// How many times the rates were set, so an answer worked out with the rates before is not remembered.
    /// Read under rememberedLock.
    private var ratesSet = 0

    /// What day it is, which a test sets.
    let now: @Sendable () -> Date
    /// The region, for how it writes numbers and which currency is its own. A test sets it.
    let locale: Locale

    init(now: @escaping @Sendable () -> Date = { Date() }, locale: Locale = .autoupdatingCurrent) {
        self.context = try? FendContext()
        self.now = now
        self.locale = locale
    }

    /// Gives the calculator its exchange rates, by currency code against one base currency, or takes them away
    /// with an empty table. The answer remembered from before is forgotten: it may have been "no rates".
    func setExchangeRates(_ rates: [String: Double], date: String? = nil) {
        lock.withLock { context?.setExchangeRates(rates) }
        let codes = Set(rates.keys)
        let names = Self.currencyNames(of: codes, locale: locale)
        rememberedLock.withLock {
            remembered = nil
            ratesSet += 1
            exchange = rates.isEmpty ? nil : (codes, names, date)
        }
    }

    /// The currencies a name or a symbol stands for, among those the rates have. None without rates.
    func currencies(called name: String) -> Set<String> {
        rememberedLock.withLock { exchange?.names[name] } ?? []
    }

    /// The day the rates are from, when the answer is an amount of money: it names a currency the rates have.
    /// Nil for any other answer, and for rates given without a day.
    func ratesDate(for result: String) -> String? {
        guard let exchange = rememberedLock.withLock({ exchange }), let date = exchange.date else { return nil }
        let words = result.split { !$0.isLetter }.map(String.init)
        return words.contains { exchange.codes.contains($0) } ? date : nil
    }

    /// What fend answers a sum with, piece by piece. Empty when it has no answer.
    func spans(of expression: String) -> [FendSpan] {
        let normalized = normalizeExpressionForEvaluation(expression)
        return lock.withLock {
            guard let context else { return [] }
            let clock = ContinuousClock()
            let started = clock.now
            let quick = context.preview(normalized)
            // A preview says nothing when the answer is what was typed, such as 5: the whole answer is asked for
            // then, unless the preview ran out of time, or the sum would set a variable for the sums after it.
            guard quick.isEmpty, clock.now - started < Self.interruptedPreviewFloor, !normalized.contains("=") else { return quick.spans }
            return (try? context.evaluate(normalized) as FendResult)?.spans ?? []
        }
    }

    /// Evaluates the query for live preview in the search launcher.
    /// Returns `nil` if the query does not appear to be a calculation request or if it fails evaluation.
    /// Returns `CalculationPreview(result: "", error: ...)` for incomplete expressions, invalid unit conversions, or timeouts so the calculator block stays visible.
    func evaluatePreview(_ query: String) -> CalculationPreview? {
        let (last, rates) = rememberedLock.withLock { (remembered, ratesSet) }
        let day = Calendar.current.startOfDay(for: now())
        if let last, last.query == query, last.day == day {
            return last.preview
        }
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // "4:00 PT in UTC" is a clock somewhere else, and four pints to fend.
        let isAClock = WorldTime.rowWithoutKeyword(for: typed) != nil
        let preview = isAClock ? nil : ownAnswer(to: typed) ?? computePreview(withMoneyConverted(typed) ?? typed)
        rememberedLock.withLock {
            if ratesSet == rates {
                remembered = (query, preview, day)
            }
        }
        return preview
    }

    /// Text the patterns do not know is a calculation when it has a number in it and fend answers something else: "2 pi", "1E3".
    /// Words alone stay out, since fend reads "day one" as a day, and so does a lambda, which is how "localhost:3000" reads.
    private func isAnsweredByFend(_ typed: String) -> Bool {
        guard !typed.hasPrefix("/"), !typed.hasPrefix("~"), !typed.contains("="), !typed.contains(":") else { return false }
        guard typed.contains(where: \.isNumber), !Self.readsAsAName(typed) else { return false }
        let answer = lock.withLock { context?.preview(normalizeExpressionForEvaluation(typed)) }
        guard let answer, !answer.isEmpty else { return false }
        let spelled: (String) -> String = { $0.filter { !$0.isWhitespace }.lowercased() }
        return spelled(answer.string) != spelled(typed)
    }

    /// "4k" and "7 eleven" are sums to fend, 4000 and 77, and names to the person searching for them: a number
    /// with a k, or with nothing but numbers spelled out. "5 million" and "2 dozen" stay sums.
    private static func readsAsAName(_ typed: String) -> Bool {
        let spelled: Set = [
            "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
            "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
        ]
        if typed.wholeMatch(of: /[0-9]+\s*[kK]/) != nil {
            return true
        }
        let words = typed.lowercased().split { !$0.isLetter }
        return !words.isEmpty && words.allSatisfy { spelled.contains(String($0)) } && typed.allSatisfy { $0.isLetter || $0.isNumber || $0.isWhitespace }
    }

    /// An answer as the preview holds it: the text to copy and the text to draw, from the same spans.
    static func shown(_ spans: [FendSpan], for query: String) -> CalculationPreview {
        CalculationPreview(
            result: formatResult(spans: spans, query: query),
            spans: spans,
            attributedResult: CalculatorFormatter.formatResult(spans: spans, query: query)
        )
    }

    private static var timedOut: CalculationPreview {
        CalculationPreview(result: "", error: String(localized: "Calculation timed out", bundle: .floe, comment: "Shown in place of a calculator result that would take too long."))
    }

    /// An empty preview that took at least this long was interrupted by fend's 200 ms limit rather
    /// than empty: the fallback is skipped, so one keystroke costs one limit and never two.
    private static let interruptedPreviewFloor: Duration = .milliseconds(150)

    private func computePreview(_ query: String) -> CalculationPreview? {
        guard let expression = expression(in: query) else { return nil }
        if isNonBaseTenNumber(expression) {
            return evaluateNonBaseTenToDecimal(expression).map { Self.shown([FendSpan(string: $0, kind: .number)], for: expression) }
        }
        return lock.withLock {
            context.flatMap { answer(to: expression, from: $0) }
        }
    }

    /// What a query asks to work out, without the equals sign it may end with. Nil for text that is no calculation,
    /// a dice roll or a function of the user's own.
    private func expression(in query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, looksLikeCalculatorQuery(trimmed) || isAnsweredByFend(trimmed) else { return nil }
        let expression = trimmed.hasSuffix("=") ? trimmed.dropLast().trimmingCharacters(in: .whitespaces) : trimmed
        return expression.isEmpty || isDiceOrCustomFunction(expression) ? nil : expression
    }

    /// Asks fend, with the lock held: for its preview, then for its whole answer where a preview comes back empty, as for 10^50.
    private func answer(to expression: String, from context: FendContext) -> CalculationPreview? {
        let normalized = normalizeExpressionForEvaluation(expression)
        guard !Self.hasHugeFactorial(normalized) else { return Self.timedOut }

        // A preview that comes back empty after running as long as fend's own time limit (200 ms; see TIME_LIMIT in
        // FloeRust's fend.rs) was cut off, not empty: the whole answer would pay the same limit again and end the same way.
        let clock = ContinuousClock()
        let previewStarted = clock.now
        let preview = context.preview(normalized)
        if !preview.isEmpty {
            return Self.shown(preview.spans, for: expression)
        }
        if clock.now - previewStarted >= Self.interruptedPreviewFloor {
            return Self.timedOut
        }

        let evaluated = Result { try context.evaluate(normalized) as FendResult }
        if case let .success(result) = evaluated, !result.isEmpty {
            return Self.shown(result.spans, for: expression)
        }
        return explanation(of: evaluated, for: expression)
    }

    /// A factorial this large runs into fend's time limit twice, in the preview and in the whole answer.
    private static func hasHugeFactorial(_ expression: String) -> Bool {
        guard let factorial = expression.range(of: #"([0-9]+)\s*!"#, options: .regularExpression) else { return false }
        let number = expression[factorial].dropLast().trimmingCharacters(in: .whitespaces)
        return Int(number).map { $0 >= 10000 } ?? false
    }

    /// What to show for an expression fend has no answer to. Nil when it says nothing the user can act on.
    private func explanation(of evaluated: Result<FendResult, Error>, for expression: String) -> CalculationPreview? {
        // The word fend's wrapper stops an evaluation with when its time is up.
        if case .failure(FendError.evaluationFailed("interrupted")) = evaluated {
            return Self.timedOut
        }
        // And the sentence it refuses money with: it has no rates to convert by.
        // Only of an amount: "all in one" names the lek to fend and is no question about money.
        if case .failure(FendError.evaluationFailed("exchange rates are not available")) = evaluated, Self.opensWithAQuantity(expression) {
            return CalculationPreview(error: String(localized: "To convert money, switch on exchange rates in Settings, Privacy.", bundle: .floe, comment: "A calculator error."))
        }
        if let unitError = unitConversionErrorMessage(expression, refused: Self.isRefusedConversion(evaluated)) {
            return CalculationPreview(error: unitError)
        }
        // An unfinished expression, like "100 + " or "1 W to ", keeps its block on screen with nothing in it.
        return isIncompleteExpression(expression) ? CalculationPreview() : nil
    }

    /// Normalizes mathematical symbols (like √, ∛, ∜, ×, ÷, −) into standard syntax supported by fend.
    func normalizeExpressionForEvaluation(_ query: String) -> String {
        var s = withShorthandExpanded(query)
        s = s.replacingOccurrences(of: "⁄", with: "/")
        s = s.replacingOccurrences(of: "×", with: "*")
        s = s.replacingOccurrences(of: "÷", with: "/")
        s = s.replacingOccurrences(of: "−", with: "-")
        s = s.replacingOccurrences(of: "π", with: "pi")
        // fend names the inverse functions asin, acos and atan; "arcsin" and the rest are the same, written out.
        s = CalculatorFormatter.replacePattern(s, pattern: #"\b[aA][rR][cC]((?i:sin|cos|tan)[hH]?)\b"#) { groups in
            "a" + groups[1].lowercased()
        }

        // ∛(x) or ∛(x or ∛x -> cbrt(x)
        s = s.replacingOccurrences(of: #"∛\(([^)]+)\)?"#, with: "cbrt($1)", options: .regularExpression)
        s = s.replacingOccurrences(of: #"∛([a-zA-Z0-9_.]+)"#, with: "cbrt($1)", options: .regularExpression)

        // ∜(x) or ∜(x or ∜x -> (x)^(1/4)
        s = s.replacingOccurrences(of: #"∜\(([^)]+)\)?"#, with: "($1)^(1/4)", options: .regularExpression)
        s = s.replacingOccurrences(of: #"∜([a-zA-Z0-9_.]+)"#, with: "($1)^(1/4)", options: .regularExpression)

        // ⁿ√x -> (x)^(1/n)
        let supToAscii = CalculatorFormatter.supToAscii
        s = CalculatorFormatter.replacePattern(s, pattern: #"([⁰¹²³⁴⁵⁶⁷⁸⁹]+)√\(([^)]+)\)?"#) { groups in
            let sup = groups[1]
            let inner = groups[2]
            let asciiDigits = String(sup.map { supToAscii[$0] ?? $0 })
            return "(\(inner))^(1/\(asciiDigits))"
        }
        s = CalculatorFormatter.replacePattern(s, pattern: #"([⁰¹²³⁴⁵⁶⁷⁸⁹]+)√([a-zA-Z0-9_.]+)"#) { groups in
            let sup = groups[1]
            let inner = groups[2]
            let asciiDigits = String(sup.map { supToAscii[$0] ?? $0 })
            return "(\(inner))^(1/\(asciiDigits))"
        }

        // √(x) or √(x or √x -> sqrt(x)
        s = s.replacingOccurrences(of: #"√\(([^)]+)\)?"#, with: "sqrt($1)", options: .regularExpression)
        s = s.replacingOccurrences(of: #"√([a-zA-Z0-9_.]+)"#, with: "sqrt($1)", options: .regularExpression)

        // A run of raised digits is one power: m² -> m^2, 13¹³ -> 13^13
        s = CalculatorFormatter.replacePattern(s, pattern: "[⁰¹²³⁴⁵⁶⁷⁸⁹]+") { groups in
            "^" + String(groups[0].map { CalculatorFormatter.supToAscii[$0] ?? $0 })
        }

        // Normalize any remaining superscripts and subscripts back to ASCII
        s = String(s.map { CalculatorFormatter.supToAscii[$0] ?? CalculatorFormatter.subToAscii[$0] ?? $0 })

        return s
    }

    /// Checks if a query is a non-base-10 literal like `0xff`, `0b1010`, `0o77`.
    func isNonBaseTenNumber(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("0x"), trimmed.count > 2 {
            let hexDigits = trimmed.dropFirst(2).filter { $0 != "_" }
            return !hexDigits.isEmpty && hexDigits.allSatisfy(\.isHexDigit)
        }
        if trimmed.hasPrefix("0b"), trimmed.count > 2 {
            let binDigits = trimmed.dropFirst(2).filter { $0 != "_" }
            return !binDigits.isEmpty && binDigits.allSatisfy { $0 == "0" || $0 == "1" }
        }
        if trimmed.hasPrefix("0o"), trimmed.count > 2 {
            let octDigits = trimmed.dropFirst(2).filter { $0 != "_" }
            return !octDigits.isEmpty && octDigits.allSatisfy { ("0" ... "7").contains($0) }
        }
        return false
    }

    /// The decimal value of a number written in another base, which fend works out however long it is.
    private func evaluateNonBaseTenToDecimal(_ query: String) -> String? {
        let literal = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let answer = lock.withLock { context?.preview("\(literal) to decimal") }
        return answer.flatMap { $0.isEmpty ? nil : $0.string }
    }
}
