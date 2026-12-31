//
//  TextPlaceholder.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// A placeholder in a snippet or a quicklink, written as Raycast writes them: a name, then attributes, then modifiers,
/// as in {date offset="+1d" | uppercase}.
nonisolated struct TextPlaceholder: Equatable {
    /// What is done to the value, in the order written.
    enum Modifier: String {
        case uppercase
        case lowercase
        case trim
        case percentEncode = "percent-encode"
        case jsonStringify = "json-stringify"
        /// Changes nothing itself: it keeps a quicklink from encoding the value.
        case raw

        func changed(_ value: String) -> String {
            switch self {
            case .uppercase: value.uppercased()
            case .lowercase: value.lowercased()
            case .trim: value.trimmingCharacters(in: .whitespacesAndNewlines)
            case .percentEncode: LinkText.escaped(value)
            case .jsonStringify: Self.jsonString(value)
            case .raw: value
            }
        }

        private static func jsonString(_ value: String) -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            return (try? encoder.encode(value)).flatMap { String(bytes: $0, encoding: .utf8) } ?? value
        }
    }

    var name: String
    var attributes: [String: String] = [:]
    var modifiers: [Modifier] = []

    /// Whether the cursor goes here once a snippet is pasted.
    var isCursor: Bool {
        name == "cursor" && attributes.isEmpty
    }

    /// A placeholder and where it is written.
    struct Match {
        let placeholder: TextPlaceholder
        let range: Range<String.Index>
    }

    /// Everything in the text written as a placeholder, whether or not Floe has a value for it. Braces around anything
    /// else, an unknown modifier and an attribute given twice make it text like the rest.
    static func matches(in text: String) -> [Match] {
        var found: [Match] = []
        var rest = text[...]
        while let brace = rest.firstIndex(of: "{") {
            if let match = match(at: brace, in: rest) {
                found.append(match)
                rest = rest[match.range.upperBound...]
            } else {
                rest = rest[rest.index(after: brace)...]
            }
        }
        return found
    }

    /// The text with each placeholder replaced by its value, which is told what comes before it in the result.
    /// One without a value stays as written, and a value is never looked through for placeholders of its own.
    static func filled(_ text: String, value: (_ placeholder: TextPlaceholder, _ before: String) -> String?) -> String {
        var result = ""
        var end = text.startIndex
        for match in matches(in: text) {
            result += text[end ..< match.range.lowerBound]
            result += value(match.placeholder, result) ?? String(text[match.range])
            end = match.range.upperBound
        }
        return result + text[end...]
    }

    /// The quotes may be curly, since a text field may have turned them as they were typed.
    private static func match(at brace: String.Index, in text: Substring) -> Match? {
        let pattern = Calculator.kept(#/\{([a-z]+(?:-[a-z]+)*)((?:\s+[a-z]+=(?:["“”][^"“”]*["“”]|[^\s"“”|{}]+))*)((?:\s*\|\s*[a-z-]+)*)\}/#)
        guard let match = text[brace...].prefixMatch(of: pattern),
              let attributes = attributes(in: match.output.2),
              let modifiers = modifiers(in: match.output.3)
        else { return nil }
        return Match(placeholder: TextPlaceholder(name: String(match.output.1), attributes: attributes, modifiers: modifiers), range: match.range)
    }

    private static func attributes(in text: Substring) -> [String: String]? {
        var attributes: [String: String] = [:]
        for match in text.matches(of: Calculator.kept(#/([a-z]+)=(?:["“”]([^"“”]*)["“”]|([^\s"“”]+))/#)) {
            let name = String(match.output.1)
            guard attributes[name] == nil else { return nil }
            attributes[name] = String(match.output.2 ?? match.output.3 ?? "")
        }
        return attributes
    }

    private static func modifiers(in text: Substring) -> [Modifier]? {
        let names = text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let modifiers = names.compactMap(Modifier.init)
        return modifiers.count == names.count ? modifiers : nil
    }
}
