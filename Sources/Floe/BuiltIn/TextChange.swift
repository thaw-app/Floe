//
//  TextChange.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CryptoKit
import Foundation

/// `base64 hello`: a text in another form. The word alone works on what is on the clipboard.
nonisolated enum TextChange: String, CaseIterable, Sendable {
    case base64, unbase64, urlencode, urldecode, uppercase, lowercase, titlecase, sha256
    case camelcase, pascalcase, snakecase, kebabcase, constantcase, slug
    case sortlines, uniquelines, joinlines, removeaccents, cleanpdf
    case formatjson, minifyjson
    case unixtime, unixms

    /// A text of more UTF-8 bytes than this is left alone.
    static let longest = 5_000_000
    static let longestWord = allCases.map(\.rawValue.count).max() ?? 0

    var kind: String {
        switch self {
        case .base64: "Base64"
        case .unbase64: String(localized: "From Base64", bundle: .floe, comment: "The kind of a result, shown beside its title. Base64 is a way of writing data as text.")
        case .urlencode: String(localized: "URL Encoded", bundle: .floe, comment: "The kind of a result, shown beside its title.")
        case .urldecode: String(localized: "URL Decoded", bundle: .floe, comment: "The kind of a result, shown beside its title.")
        case .uppercase: String(localized: "Uppercase", bundle: .floe, comment: "The kind of a result, shown beside its title.")
        case .lowercase: String(localized: "Lowercase", bundle: .floe, comment: "The kind of a result, shown beside its title.")
        case .titlecase: String(localized: "Title Case", bundle: .floe, comment: "The kind of a result, shown beside its title.")
        case .sha256: "SHA-256"
        case .camelcase: "camelCase"
        case .pascalcase: "PascalCase"
        case .snakecase: "snake_case"
        case .kebabcase: "kebab-case"
        case .constantcase: "CONSTANT_CASE"
        case .slug: String(localized: "URL Slug", bundle: .floe, comment: "The kind of a result, shown beside its title. A slug is the readable end of a web address, such as my-first-post.")
        case .sortlines: String(localized: "Sorted Lines", bundle: .floe, comment: "The kind of a result, shown beside its title. Here a text with its lines in order.")
        case .uniquelines: String(localized: "Unique Lines", bundle: .floe, comment: "The kind of a result, shown beside its title. Here a text without the lines that repeat.")
        case .joinlines: String(localized: "Joined Lines", bundle: .floe, comment: "The kind of a result, shown beside its title. Here a text with its lines made into one.")
        case .removeaccents: String(localized: "Without Accents", bundle: .floe, comment: "The kind of a result, shown beside its title. Here a text with é written as e.")
        case .cleanpdf: String(localized: "Cleaned Text", bundle: .floe, comment: "The kind of a result, shown beside its title. Here text copied from a PDF with its line breaks mended.")
        case .formatjson: String(localized: "Formatted JSON", bundle: .floe, comment: "The kind of a result, shown beside its title. JSON is a format for data.")
        case .minifyjson: String(localized: "Minified JSON", bundle: .floe, comment: "The kind of a result, shown beside its title. Here JSON, a format for data, with the spaces taken out.")
        case .unixtime, .unixms: String(localized: "Unix Time", bundle: .floe, comment: "The kind of a result, shown beside its title. Unix time counts the seconds since 1970, and programmers use it.")
        }
    }

    /// The row for a text. Nil when the text cannot be read that way, such as text that is not Base64.
    func row(for text: String) -> AnswerRow? {
        guard !text.isEmpty, text.utf8.count <= Self.longest else { return nil }
        switch self {
        case .formatjson: return jsonRow(for: text, .indented)
        case .minifyjson: return jsonRow(for: text, .compact)
        case .unixtime: return UnixTime.row(for: text, in: .seconds)
        case .unixms: return UnixTime.row(for: text, in: .milliseconds)
        default: return applied(to: text).flatMap(row(showing:))
        }
    }

    /// Nil for the changes that answer with a row of their own, and as row(for:) says.
    func applied(to text: String) -> String? {
        switch self {
        case .base64: Data(text.utf8).base64EncodedString()
        case .unbase64: Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { String(data: $0, encoding: .utf8) }
        case .urlencode: text.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~")))
        case .urldecode: text.removingPercentEncoding
        case .uppercase: text.uppercased()
        case .lowercase: text.lowercased()
        case .titlecase: text.capitalized
        case .sha256: SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        default: rewritten(text)
        }
    }

    private func rewritten(_ text: String) -> String? {
        switch self {
        case .sortlines: TextLines.sorted(text)
        case .uniquelines: TextLines.unique(text)
        case .joinlines: TextLines.joined(text)
        case .removeaccents: TextLines.withoutAccents(text)
        case .cleanpdf: PDFText.cleaned(text)
        default: wordCase?.applied(to: text)
        }
    }

    private var wordCase: WordCase? {
        switch self {
        case .camelcase: .camel
        case .pascalcase: .pascal
        case .snakecase: .snake
        case .kebabcase: .kebab
        case .constantcase: .constant
        case .slug: .slug
        default: nil
        }
    }

    private func row(showing changed: String) -> AnswerRow? {
        changed.isEmpty ? nil : AnswerRow(id: rawValue, text: changed, kind: kind, symbol: "textformat.alt")
    }

    /// Text that is not JSON gets a row that says where it stops being so, and that Return does not copy.
    private func jsonRow(for text: String, _ style: JSONText.Style) -> AnswerRow? {
        guard !text.allSatisfy(\.isWhitespace) else { return nil }
        do {
            return try row(showing: JSONText.written(text, style))
        } catch where error.isTooLong {
            let size = ByteCountFormatter.string(fromByteCount: Int64(JSONText.longest), countStyle: .file)
            return AnswerRow(
                id: rawValue,
                message: String(localized: "This JSON is too large to format", bundle: .floe, comment: "Shown in place of an answer. JSON is a format for data."),
                subtitle: String(localized: "It would take up more than \(size).", bundle: .floe, comment: "Under This JSON is too large to format. The placeholder is a size, such as 25 MB."),
                kind: kind,
                symbol: "exclamationmark.triangle"
            )
        } catch {
            return AnswerRow(
                id: rawValue,
                message: String(localized: "This is not valid JSON", bundle: .floe, comment: "Shown in place of an answer. JSON is a format for data."),
                subtitle: error.isCutShort
                    ? String(localized: "The text ends too early. A bracket or a quote may be missing.", bundle: .floe, comment: "Under This is not valid JSON.")
                    : String(localized: "Check line \(error.line), column \(error.column).", bundle: .floe, comment: "Under This is not valid JSON: where in the text the problem is."),
                kind: kind,
                symbol: "exclamationmark.triangle"
            )
        }
    }
}
