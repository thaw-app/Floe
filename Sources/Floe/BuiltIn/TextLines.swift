//
//  TextLines.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What can be done to a text line by line, and to the accents in it.
nonisolated enum TextLines {
    /// In the order Finder lists names: 2 before 10, and capitals beside small letters.
    static func sorted(_ text: String) -> String {
        changing(text) { lines in lines.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    }

    /// Each line once, where it first stood.
    static func unique(_ text: String) -> String {
        changing(text) { lines in
            var seen: Set<Substring> = []
            return lines.filter { seen.insert($0).inserted }
        }
    }

    static func joined(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .reduce(into: "") { joined, line in joined += separator(between: joined, and: line) + line }
    }

    /// Only Latin letters lose their marks: in other scripts a mark can make another letter, as й and が are.
    /// A letter that is no accented one, such as ß, ø or ı, stays.
    static func withoutAccents(_ text: String) -> String {
        guard let accented = try? NSRegularExpression(pattern: #"[a-zA-Z]\p{Mn}+|[\p{Script=Latin}--[a-zA-Z]]\p{Mn}*"#) else { return text }
        var plain = ""
        var end = text.startIndex
        accented.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, _ in
            guard let match, let range = Range(match.range, in: text) else { return }
            plain += text[end ..< range.lowerBound]
            let letters = String(text[range]).decomposedStringWithCanonicalMapping.unicodeScalars
            plain.unicodeScalars.append(contentsOf: letters.filter { $0.properties.generalCategory != .nonspacingMark })
            end = range.upperBound
        }
        return plain + text[end...]
    }

    /// A space, unless a line of a script written without spaces goes on, such as Chinese, Japanese or Thai.
    static func separator(between before: String, and after: String) -> String {
        guard let last = before.last, let first = after.first else { return "" }
        return isWrittenWithoutSpaces(last) && isWrittenWithoutSpaces(first) ? "" : " "
    }

    static func isWrittenWithoutSpaces(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first?.value else { return false }
        return switch scalar {
        // Thai and Lao, Burmese, Khmer, kana with the punctuation of Chinese and Japanese, their characters, and full-width forms.
        case 0x0E00 ... 0x0EFF, 0x1000 ... 0x109F, 0x1780 ... 0x17FF, 0x3000 ... 0x30FF, 0x3400 ... 0x9FFF, 0xF900 ... 0xFAFF, 0xFF00 ... 0xFFEF, 0x20000 ... 0x3FFFF: true
        default: false
        }
    }

    /// Changes the lines and keeps the text's own line break, and the one it ends with.
    private static func changing(_ text: String, _ change: ([Substring]) -> [Substring]) -> String {
        guard let newline = text.first(where: \.isNewline) else { return text }
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let endsWithBreak = lines.last?.isEmpty == true
        if endsWithBreak {
            lines.removeLast()
        }
        return change(lines).joined(separator: String(newline)) + (endsWithBreak ? String(newline) : "")
    }
}
