//
//  SnippetImport.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Turns the snippets of another app into Floe's. Only decides: the caller adds what it returns.
enum SnippetImport {
    struct Plan {
        var added: [Snippet] = []
        /// How many Floe has already, by their keyword or by their name and text.
        var skipped = 0
        /// How many of those added had a keyword that Floe can't use, and came in without it.
        var withoutKeyword = 0
    }

    static func plan(_ found: [ImportedSnippet], existing: [Snippet]) -> Plan {
        var plan = Plan()
        var keywords = Set(existing.map(\.keyword))
        var seen = Set(existing.map { [$0.name, $0.text] })
        for item in found where !item.text.isEmpty {
            var snippet = Snippet(name: item.name, keyword: item.keyword.trimmingCharacters(in: .whitespacesAndNewlines), text: item.text)
            if snippet.name.trimmingCharacters(in: .whitespaces).isEmpty {
                snippet.name = snippet.firstLine
            }
            let isTaken = !snippet.keyword.isEmpty && keywords.contains(snippet.keyword)
            guard !isTaken, seen.insert([snippet.name, snippet.text]).inserted else {
                plan.skipped += 1
                continue
            }
            // Whether another snippet has the keyword was asked above, of the set.
            if !snippet.keyword.isEmpty, Snippet.keywordProblem(snippet.keyword, id: snippet.id, among: []) != nil {
                snippet.keyword = ""
                plan.withoutKeyword += 1
            }
            keywords.insert(snippet.keyword)
            plan.added.append(snippet)
        }
        return plan
    }
}
