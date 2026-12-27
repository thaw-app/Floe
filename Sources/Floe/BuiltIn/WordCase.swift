//
//  WordCase.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// The ways to write several words as one name: helloWorld, HelloWorld, hello_world, hello-world, HELLO_WORLD, and
/// hello-world as the end of a web address.
nonisolated enum WordCase: Sendable {
    case camel, pascal, snake, kebab, constant, slug

    /// Every line is a name of its own. Nil when no line has a word.
    func applied(to text: String) -> String? {
        var hasWords = false
        let names = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            let words = self == .slug ? Self.words(in: Self.plainLatin(line), splitsCase: false) : Self.words(in: String(line), splitsCase: true)
            hasWords = hasWords || !words.isEmpty
            return joined(words)
        }
        return hasWords ? names.joined(separator: "\n") : nil
    }

    private func joined(_ words: [String]) -> String {
        switch self {
        case .camel: (words.prefix(1).map { $0.lowercased() } + words.dropFirst().map(Self.capitalized)).joined()
        case .pascal: words.map(Self.capitalized).joined()
        case .snake: words.map { $0.lowercased() }.joined(separator: "_")
        case .kebab, .slug: words.map { $0.lowercased() }.joined(separator: "-")
        case .constant: words.map { $0.uppercased() }.joined(separator: "_")
        }
    }

    /// Letters and digits make words and anything else parts them, but for an apostrophe: don't is one word.
    /// With splitsCase a capital starts a word after a small letter or before one, so parseHTTPResponse is three.
    static func words(in text: String, splitsCase: Bool) -> [String] {
        let characters = Array(text)
        var words: [String] = []
        var word = ""
        for (index, character) in characters.enumerated() {
            guard isPartOfWord(character) else {
                if !word.isEmpty, isApostrophe(character) {
                    continue
                }
                words.append(word)
                word = ""
                continue
            }
            if splitsCase, character.isUppercase, let last = word.last {
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                if last.isLowercase || next?.isLowercase == true {
                    words.append(word)
                    word = ""
                }
            }
            word.append(character)
        }
        words.append(word)
        return words.filter { !$0.isEmpty }
    }

    /// A digit drawn as an emoji, such as a keycap, is no digit.
    private static func isPartOfWord(_ character: Character) -> Bool {
        (character.isLetter || character.isNumber) && !character.unicodeScalars.contains { $0.properties.isVariationSelector || $0 == "\u{20E3}" }
    }

    private static func isApostrophe(_ character: Character) -> Bool {
        character == "'" || character == "\u{2019}"
    }

    /// The first letter as a title writes it, which for ß is Ss and not SS.
    private static func capitalized(_ word: String) -> String {
        guard let first = word.unicodeScalars.first else { return word }
        return first.properties.titlecaseMapping + String(word.unicodeScalars.dropFirst()).lowercased()
    }

    /// Latin letters without accents, as an address spells them: ß is ss and ø is o. Other scripts stay as they are.
    private static func plainLatin(_ text: Substring) -> String {
        text.applyingTransform(StringTransform("Latin-ASCII"), reverse: false) ?? String(text)
    }
}
