//
//  SnippetImportFlow.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Brings the snippets of Alfred and the text replacements of macOS into Floe, then says what came in.
enum SnippetImportFlow {
    enum Source {
        /// A file the user chooses.
        case file
        /// The text replacements in System Settings.
        case textReplacements
    }

    struct Environment {
        /// The chosen file; nil when the user cancelled.
        var chooseFile: () -> URL?
        /// The snippets in the file; nil when it holds none Floe can read.
        var read: @concurrent @Sendable (URL) async -> [ImportedSnippet]?
        var textReplacements: () -> [ImportedSnippet]
        var tell: (_ title: String, _ detail: String) -> Void
    }

    /// Which files can be chosen, said in the panel and again when one was something else.
    static var fileHint: String {
        String(localized: "Choose an .alfredsnippets file from Alfred, or the .plist file macOS makes of text replacements.", bundle: .floe, comment: "Which files snippets can be imported from.")
    }

    /// Starts an import in place of the one before, which is cancelled here and then ends without an alert or a
    /// change, however late its file is read. A run that finishes changes nothing a later one depends on.
    static func start(_ source: Source, inPlaceOf running: Task<Void, Never>?, into store: SnippetStore, environment: Environment) -> Task<Void, Never> {
        running?.cancel()
        return Task { await run(source, into: store, environment: environment) }
    }

    static func run(_ source: Source, into store: SnippetStore, environment: Environment) async {
        // One replaced before it began opens no panel and adds nothing.
        guard !Task.isCancelled else { return }
        guard source == .file else {
            add(environment.textReplacements(), to: store, tell: environment.tell)
            return
        }
        guard let file = environment.chooseFile() else { return }
        let found = await environment.read(file)
        // Leaving the page cancels the import: a slow read then ends without an alert or a change.
        guard !Task.isCancelled else { return }
        guard let found else {
            environment.tell(String(localized: "No snippets found in this file", bundle: .floe), fileHint)
            return
        }
        add(found, to: store, tell: environment.tell)
    }

    private static func add(_ found: [ImportedSnippet], to store: SnippetStore, tell: (String, String) -> Void) {
        let plan = SnippetImport.plan(found, existing: store.snippets)
        if !plan.added.isEmpty {
            store.snippets.append(contentsOf: plan.added)
        }
        tell(String(localized: "Snippets imported: \(plan.added.count)", bundle: .floe, comment: "The placeholder is a number of snippets."), detail(of: plan))
    }

    private static func detail(of plan: SnippetImport.Plan) -> String {
        var lines: [String] = []
        if plan.skipped > 0 {
            lines.append(String(localized: "Skipped, already in Floe: \(plan.skipped)", bundle: .floe, comment: "Under the result of an import. The placeholder is a number of snippets."))
        }
        if plan.withoutKeyword > 0 {
            lines.append(String(localized: "Imported without a keyword Floe can't use: \(plan.withoutKeyword)", bundle: .floe, comment: "Under the result of an import. The placeholder is a number of snippets whose keyword was too short or had a space."))
        }
        return lines.joined(separator: "\n")
    }

    /// The file may be large or on a slow disk, and unpacking it takes a moment: both off the main actor.
    @concurrent
    nonisolated static func read(_ file: URL) async -> [ImportedSnippet]? {
        // Asked before the file is read: a file too large for either kind is not loaded to find that out.
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= SnippetExport.largestFile,
              let data = try? Data(contentsOf: file, options: .mappedIfSafe)
        else { return nil }
        return SnippetExport.read(data)
    }
}
