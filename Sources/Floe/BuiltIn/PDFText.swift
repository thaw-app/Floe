//
//  PDFText.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Text copied from a PDF, where every line of the page ends in a line break: the lines of a paragraph are put back
/// together, and paragraphs, headings and lists stay apart.
nonisolated enum PDFText {
    private static let softHyphen: Character = "\u{AD}"
    private static let hyphens: Set<Character> = ["-", "\u{2010}"]
    /// How much of the widest line a line and the next word have to fill for the break to be the page's doing.
    private static let filled = 0.8
    /// A line shorter than this part of the widest one, with no full stop, is a heading or a short item.
    private static let short = 0.5

    static func cleaned(_ text: String) -> String {
        let lines = text
            .replacingOccurrences(of: #"[\u200B\u2060\uFEFF]"#, with: "", options: .regularExpression)
            // The wide space of Chinese and Japanese is part of the text.
            .replacingOccurrences(of: #"[[\p{Zs}\t]--[\u3000]]+"#, with: " ", options: .regularExpression)
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let compounds = compounds(in: lines)
        return lines.split(whereSeparator: \.isEmpty)
            .map { mended(Array($0), compounds: compounds) }
            .joined(separator: "\n\n")
            .replacingOccurrences(of: String(softHyphen), with: "")
    }

    /// The lines between two blank ones, with the breaks the page made taken out.
    private static func mended(_ lines: [String], compounds: Set<String>) -> String {
        let width = lines.map(\.count).max() ?? 0
        let markers = lines.map(marker)
        let counts = markers.reduce(into: [Marker: Int]()) { counts, marker in marker.map { counts[$0, default: 0] += 1 } }
        var text = lines.first ?? ""
        for (index, line) in lines.enumerated().dropFirst() {
            let before = lines[index - 1]
            let startsItem = markers[index].map { $0 == .bullet || counts[$0, default: 0] > 1 || endsSentence(before) } ?? false
            if startsItem || isRealBreak(after: before, before: line, width: width) {
                text += "\n" + line
            } else {
                append(line, after: before, to: &text, compounds: compounds)
            }
        }
        return text
    }

    // MARK: Which breaks are real

    private enum Marker {
        case bullet, dash, number
    }

    /// What a line of a list starts with. A dash or a number may also be a sentence going on, so those two count only
    /// with another one like them or after the end of a sentence.
    private static func marker(of line: String) -> Marker? {
        guard let first = line.first else { return nil }
        if "•‣▪▫◦●○■□⁃∙".contains(first) {
            return .bullet
        }
        if line.prefixMatch(of: #/[-–—*] /#) != nil {
            return .dash
        }
        return line.prefixMatch(of: #/\(?(?:[0-9]{1,3}(?:\.[0-9]{1,3})*[.)]|[A-Za-z]\)) /#) == nil ? nil : .number
    }

    /// The page breaks a line only when the next word does not fit, so a break where it would have is the writer's.
    private static func isRealBreak(after line: String, before next: String, width: Int) -> Bool {
        guard let first = next.first, !first.isLowercase, let last = line.last else { return false }
        if endsSentence(line) {
            let word = TextLines.isWrittenWithoutSpaces(first) ? 1 : next.prefix { $0 != " " }.count + 1
            return Double(line.count + word) < Double(width) * filled
        }
        return (last.isLetter || last.isNumber) && Double(line.count) < Double(width) * short
    }

    private static func endsSentence(_ line: String) -> Bool {
        line.last { !"\"'”’»)]".contains($0) }.map { ".!?:…。！？：؟।".contains($0) } ?? false
    }

    // MARK: Putting lines together

    private static func append(_ line: String, after before: String, to text: inout String, compounds: Set<String>) {
        guard let last = before.last, let first = line.first else {
            text += line
            return
        }
        if last == softHyphen {
            text.removeLast()
        } else if hyphens.contains(last), before.dropLast().last?.isLetter == true, first.isLetter || first.isNumber {
            if splitsWord(before, line, compounds: compounds) {
                text.removeLast()
            }
        } else {
            text += TextLines.separator(between: before, and: line)
        }
        text += line
    }

    /// Whether the hyphen a line ends with only split a word. One before a capital or a digit belongs to it, as does
    /// the second one of a word and one that the same word has elsewhere in the text.
    private static func splitsWord(_ before: String, _ line: String, compounds: Set<String>) -> Bool {
        guard line.first?.isLowercase == true else { return false }
        let start = before.split { !$0.isLetter && !hyphens.contains($0) }.last?.dropLast() ?? ""
        guard !start.contains(where: hyphens.contains) else { return false }
        let word = start + "-" + line.prefix(while: \.isLetter)
        return !compounds.contains(word.lowercased())
    }

    /// The words the text writes with a hyphen inside a line.
    private static func compounds(in lines: [String]) -> Set<String> {
        lines.reduce(into: []) { compounds, line in
            guard line.contains(where: hyphens.contains) else { return }
            for word in line.split(whereSeparator: { !$0.isLetter && !hyphens.contains($0) }) {
                let parts = word.split(omittingEmptySubsequences: false, whereSeparator: hyphens.contains)
                if parts.count == 2, parts.allSatisfy({ !$0.isEmpty }) {
                    compounds.insert(parts.joined(separator: "-").lowercased())
                }
            }
        }
    }
}
