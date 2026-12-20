//
//  Calculator+Shorthand.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What people type that fend reads differently, or not at all, rewritten into what fend does read.
nonisolated extension Calculator {
    func withShorthandExpanded(_ query: String) -> String {
        var s = withDatesNamed(withDecimalCommasRead(query))
        s = Self.withPhrasesRewritten(s)
        s = Self.withTemperatureLetters(s)
        s = Self.withFeetAndInches(s)
        return Self.withPercentOfTheLeftSide(s)
    }

    /// "500 yen" or "$20" and nothing else is asked for in the region's currency, as "500 JPY to MXN".
    /// Nil without rates, for a currency they do not have, and for an amount already in the region's.
    func withMoneyConverted(_ query: String) -> String? {
        let amount: Substring
        let name: Substring
        if let after = query.wholeMatch(of: Self.kept(/([0-9][0-9.,]*)\s*(\D+)/)) {
            (amount, name) = (after.1, after.2)
        } else if let before = query.wholeMatch(of: Self.kept(/([^0-9\s]*\p{Sc})\s*([0-9][0-9.,]*)/)) {
            // Only a symbol goes in front: "euro 2024" is a tournament.
            (amount, name) = (before.2, before.1)
        } else {
            return nil
        }
        guard let currency = currency(called: String(name)), let own = ownCurrency, currency != own else { return nil }
        return "\(amount) \(currency) to \(own)"
    }

    /// The region's currency when the rates have it, and the dollar when they do not.
    private var ownCurrency: String? {
        [locale.currency?.identifier ?? "USD", "USD"].first { !currencies(called: Self.folded($0)).isEmpty }
    }

    /// A name shared by several currencies stands for one of these when the region's own is not among them:
    /// a dollar is the United States' and "¥" is the yen.
    private static let widelyHeld = ["USD", "EUR", "JPY", "GBP"]

    private func currency(called typed: String) -> String? {
        let name = Self.folded(typed)
        let singular = [name, String(name.dropLast(name.hasSuffix("es") ? 2 : 0)), String(name.dropLast(name.hasSuffix("s") ? 1 : 0))]
        guard let candidates = singular.lazy.map(currencies(called:)).first(where: { !$0.isEmpty }) else { return nil }
        if candidates.count == 1 {
            return candidates.first
        }
        if let own = locale.currency?.identifier, candidates.contains(own) {
            return own
        }
        return Self.widelyHeld.first(where: candidates.contains)
    }

    private static func folded(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// What each currency is called: its code, its symbols, its name and the last word of its name, in English
    /// and as the region writes them. A symbol made of letters alone is left out: "Ft" is the forint and a foot.
    static func currencyNames(of codes: Set<String>, locale: Locale) -> [String: Set<String>] {
        let english = Locale(identifier: "en_US")
        var names: [String: Set<String>] = [:]
        for code in codes {
            var called = [code]
            for presentation in [CurrencyFormatStyleConfiguration.Presentation.narrow, .standard] {
                let written = Decimal.zero.formatted(.currency(code: code).presentation(presentation).locale(locale))
                let symbol = written.filter { $0.isLetter || $0.isCurrencySymbol }
                if symbol.contains(where: \.isCurrencySymbol) {
                    called.append(symbol)
                }
            }
            for language in [english, locale] {
                guard let name = language.localizedString(forCurrencyCode: code) else { continue }
                let words = name.split { !$0.isLetter }.filter { $0.count > 2 }.map(String.init)
                // An adjective comes first in English, "New Zealand Dollar", and the currency in Spanish, "yen japonés".
                let isEnglish = language.language.languageCode == english.language.languageCode
                called += [name] + words.suffix(1) + (isEnglish ? [] : words.prefix(1))
            }
            for name in called {
                names[folded(name), default: []].insert(code)
            }
        }
        return names
    }

    /// Where the region writes decimals with a comma, "1,5 + 2" is 17 to fend, which takes a comma for a group.
    /// One comma is the decimal mark, "1.000,5". Two points or more are groups; one stays a decimal, "1.5".
    func withDecimalCommasRead(_ query: String) -> String {
        guard locale.decimalSeparator == "," else { return query }
        return CalculatorFormatter.replacePattern(query, pattern: "[0-9][0-9.,]*[0-9]") { groups in
            let number = groups[0]
            let parts = number.split(separator: ",", omittingEmptySubsequences: false)
            let isGrouped: (Substring) -> Bool = { $0.wholeMatch(of: Self.kept(/[0-9]{1,3}(\.[0-9]{3})+/)) != nil }
            switch parts.count {
            case 1 where number.count(where: { $0 == "." }) > 1 && isGrouped(parts[0]):
                return number.replacing(".", with: "")
            case 2 where parts[1].allSatisfy(\.isNumber) && (parts[0].allSatisfy(\.isNumber) || isGrouped(parts[0])):
                return String(parts[0].replacing(".", with: "") + "." + parts[1])
            default:
                return number
            }
        }
    }

    /// fend 1.5.8 cannot be told what day it is, so "today" is written as the date itself: @2026-10-06.
    private func withDatesNamed(_ query: String) -> String {
        let days = ["today": 0, "tomorrow": 1, "yesterday": -1]
        return CalculatorFormatter.replacePattern(query, pattern: #"(?i)\b(today|tomorrow|yesterday)\b"#) { groups in
            let calendar = Calendar(identifier: .gregorian)
            let day = calendar.date(byAdding: .day, value: days[groups[1].lowercased()] ?? 0, to: now()) ?? now()
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            return String(format: "@%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
    }

    /// "100 f to c": fend knows the scales as F, C and K, and a small f is a prefix to it.
    private static func withTemperatureLetters(_ query: String) -> String {
        CalculatorFormatter.replacePattern(query, pattern: #"^\s*(-?[0-9]+(?:\.[0-9]+)?)\s*°?\s*([fFcCkK])\s+(to|in|as)\s+°?\s*([fFcCkK])\s*$"#) { groups in
            "\(groups[1]) \(groups[2].uppercased()) \(groups[3]) \(groups[4].uppercased())"
        }
    }

    /// "5 ft 10 in to cm": fend reads feet with "inches" after them, and takes a bare "in" there for the word
    /// that starts a conversion. Only that "in" is spelled out, where the line ends or a conversion follows.
    private static func withFeetAndInches(_ query: String) -> String {
        let number = #"([0-9]+(?:\.[0-9]+)?)"#
        let pattern = #"(?i)\b"# + number + #"\s*(ft|feet|foot)\s+"# + number + #"\s*in\b(?=\s*$|\s+(?:to|as|in)\b)"#
        return CalculatorFormatter.replacePattern(query, pattern: pattern) { groups in
            "\(groups[1]) \(groups[2]) \(groups[3]) inches"
        }
    }

    /// "200 + 10%" is 220 to the person typing it and 200.1 to fend, where a percent is a hundredth.
    /// A percentage added, taken off or multiplied in is one of what stands beside it, unless that is a percentage too.
    static func withPercentOfTheLeftSide(_ query: String) -> String {
        let number = #"([0-9]+(?:\.[0-9]+)?)"#
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if let added = trimmed.wholeMatch(of: Self.kept(/(.+?)\s*([+\-−])\s*([0-9]+(?:\.[0-9]+)?)\s*%/)), isAmount(String(added.1)), !takesASign(added.1) {
            return "(\(added.1)) * (1 \(added.2 == "+" ? "+" : "-") \(added.3)/100)"
        }
        if let multiplied = trimmed.wholeMatch(of: Self.kept(/(.+?)\s*[*×]\s*([0-9]+(?:\.[0-9]+)?)\s*%/)), isAmount(String(multiplied.1)) {
            // Multiplying binds before adding: in "100 + 5 * 10%" the percentage is of the 5.
            let left = String(multiplied.1)
            let term = lastTerm(of: left)
            return "\(left[..<term])(\(left[term...])) * (\(multiplied.2)/100)"
        }
        return CalculatorFormatter.replacePattern(trimmed, pattern: "^" + number + #"\s*%\s*[*×]\s*([^%]+)$"#) { groups in
            "(\(groups[1])/100) * (\(groups[2]))"
        }
    }

    /// Where the last term of a sum starts: after the last plus or minus that is outside every bracket and has
    /// an amount to its left. The start of the text when there is none.
    private static func lastTerm(of sum: String) -> String.Index {
        var depth = 0
        for index in sum.indices.reversed() {
            switch sum[index] {
            case ")": depth += 1
            case "(": depth -= 1
            case "+", "-", "−":
                if depth == 0, endsAnAmount(sum[..<index]) {
                    return sum.index(after: index)
                }
            default: break
            }
        }
        return sum.startIndex
    }

    /// A number, a unit, a bracket or a percentage ends an amount, and the sign after it adds or takes away. After
    /// "1e", as in "1e-3", and after a function, as in "cos -1", the sign belongs to the number it stands before.
    private static func endsAnAmount(_ text: Substring) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard let last = text.last, !takesASign(text[...]) else { return false }
        return last.isNumber || last.isLetter || ")%".contains(last)
    }

    /// Whether the sign after this text belongs to the number that follows: after "1e" and after a function.
    private static func takesASign(_ text: Substring) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        let word = String(text.reversed().prefix { $0.isLetter || $0.isNumber }.reversed()).lowercased()
        return word.wholeMatch(of: Self.kept(/[0-9.]*[0-9]e/)) != nil || functions.contains(word)
    }

    private static let functions: Set = [
        "sqrt", "cbrt", "sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
        "ln", "log", "log2", "log10", "exp", "abs", "floor", "ceil", "round",
    ]

    /// Something a percentage can be taken of: no percentage in it, and not cut off at an operator or an open bracket.
    private static func isAmount(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        return !text.contains("%") && !"+-−*×/÷^(".contains(last)
    }
}
